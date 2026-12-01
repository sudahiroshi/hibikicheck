import AcousticsCore
import Foundation
import Observation

/// アプリ全体の状態（spec 6.0、8.2）。
///
/// 起動時に設定を読み、未完了のセッションがあれば「続きから再開」を出せるようにする。
@MainActor
@Observable
final class AppModel {
  /// 読み込んだ設定。
  private(set) var config: AppConfig?
  /// 未完了のセッション（spec 8.2）。
  private(set) var unfinished: (session: Session, progress: SessionProgress)?
  /// 進行中の測定。`nil` なら開始画面を出す。
  private(set) var flow: MeasurementFlowModel?
  /// 2台モードの再生側として参加しているとき、その進行（spec 4.9）。
  private(set) var player: PlayerModel?
  /// 読み込みや保存の失敗。
  private(set) var errorMessage: String?
  /// 送信のまとめ役（spec 6.13）。設定を読んでから作る。
  private(set) var uploadCenter: UploadCenter?
  /// アプリが `min_app_version` より古いか（spec 9.1）。
  private(set) var requiresUpdate = false
  /// 測定履歴に出す概要（spec 6.14）。
  private(set) var summaries: [SessionSummary] = []
  /// 削除依頼のまとめ役（spec 11）。設定を読んでから作る。
  private(set) var deletionCenter: DeletionCenter?
  /// 削除依頼の画面の状態。画面が開き直されても選択が残るよう、ここで持つ。
  private(set) var deletionRequestModel: DeletionRequestModel?

  private let configProvider: any ConfigProvider
  private let makeUploadCenter: @MainActor (_ apiURL: URL?) -> UploadCenter
  private let makeDeletionCenter: @MainActor (_ apiURL: URL?) -> DeletionCenter
  private let store: any SessionStore
  private let historyStore: any InputHistoryStoring
  private let deviceInfoProvider: any DeviceInfoProviding

  /// 依存を指定して作る。
  init(
    configProvider: any ConfigProvider,
    store: any SessionStore = FileSessionStore(),
    historyStore: any InputHistoryStoring = FileInputHistoryStore(),
    deviceInfoProvider: any DeviceInfoProviding = SystemDeviceInfoProvider(),
    makeUploadCenter: (@MainActor (_ apiURL: URL?) -> UploadCenter)? = nil,
    makeDeletionCenter: (@MainActor (_ apiURL: URL?) -> DeletionCenter)? = nil
  ) {
    self.configProvider = configProvider
    self.makeUploadCenter =
      makeUploadCenter ?? { apiURL in UploadCenter.make(store: store, apiURL: apiURL) }
    self.makeDeletionCenter =
      makeDeletionCenter
      ?? { apiURL in
        DeletionCenter(
          store: FileDeletionRequestStore(), client: HTTPUploadClient(apiURL: apiURL))
      }
    self.store = store
    self.historyStore = historyStore
    self.deviceInfoProvider = deviceInfoProvider
  }

  /// 起動時の読み込み。
  func load() async {
    config = await configProvider.refresh()
    // 前回の練習モードが残っていれば片付ける（spec 6.14）。
    // 測定の途中でアプリが終わると、終了時の破棄が間に合わないため。
    PracticeData.removeAll()
    await refreshUnfinished()
    await prepareUpload()
  }

  /// 送信を始め、古い音声を片付ける（spec 8.1、9.2）。
  ///
  /// `api_url` は起動時の設定で固定する。測定の途中で送信先が変わると、
  /// 同じセッションのファイルが別の場所へ散らばるため（spec 10.3 の保存先）。
  /// 変更は次回の起動で反映される。
  private func prepareUpload() async {
    guard let config else { return }
    requiresUpdate = config.requiresUpdate(appVersion: BuildEnvironment.appVersion)
    let center = uploadCenter ?? makeUploadCenter(config.apiURL)
    uploadCenter = center
    await center.cleanUpAudio(retentionDays: config.params.audioRetentionDays)
    await center.start()

    let deletions = deletionCenter ?? makeDeletionCenter(config.apiURL)
    deletionCenter = deletions
    deletionRequestModel =
      deletionRequestModel ?? DeletionRequestModel(store: store, center: deletions)
    await deletions.start()
  }

  /// 測定履歴を読み直す（spec 6.14）。
  func refreshSummaries() async {
    summaries = (try? await store.summaries()) ?? []
  }

  /// 未完了のセッションを取り直す。
  func refreshUnfinished() async {
    do {
      unfinished = try await store.unfinished()
    } catch {
      unfinished = nil
      errorMessage = UserFacingMessages.message(
        forUnknown: error, while: "保存されたデータの読み込み")
    }
  }

  /// 新しい測定を始める。
  func start(practice: Bool) {
    guard let config else { return }
    let session = Session(
      appVersion: BuildEnvironment.appVersion,
      configVersion: config.configVersion,
      signal: config.params.measurement.signal,
      practice: practice)
    flow = makeFlow(session: session, step: .overview)
  }

  /// 続けて別の部屋を測定する（spec 6.13）。
  ///
  /// 施設の情報と参加コードを引き継ぎ、部屋の情報の画面から始める。
  func startAnotherRoom(from previous: Session) {
    guard let config else { return }
    var session = Session(
      appVersion: BuildEnvironment.appVersion,
      configVersion: config.configVersion,
      signal: config.params.measurement.signal,
      participationCode: previous.participationCode,
      practice: previous.practice)
    session.facility = previous.facility
    session.conditions.defaultMounting = previous.conditions.defaultMounting
    // 部屋ごとに接続をやり直す（spec 4.9）。古い接続は片付ける。
    let previousFlow = flow
    flow = makeFlow(session: session, step: .room)
    Task { await previousFlow?.stopPeerSession() }
  }

  /// 未完了のセッションの続きから始める（spec 8.2）。
  func resume() {
    guard let unfinished else { return }
    flow = makeFlow(session: unfinished.session, step: unfinished.progress.step)
  }

  /// 未完了のセッションを破棄する（spec 8.2）。
  func discardUnfinished() async {
    guard let unfinished else { return }
    do {
      try await store.discard(sessionID: unfinished.session.sessionID)
    } catch {
      errorMessage = UserFacingMessages.message(forUnknown: error, while: "破棄")
    }
    await refreshUnfinished()
  }

  /// 2台モードの再生側として参加する（spec 4.9）。
  func startPlayer() async {
    let information = await deviceInfoProvider.current()
    let timeouts = config?.params.peer ?? PeerTimeouts()
    let link = MultipeerLink(
      role: .player, device: information, displayName: await deviceInfoProvider.displayName())
    player = PlayerModel(
      session: PeerSession(link: link, timeouts: timeouts),
      playback: DeviceAudioPlayback(),
      device: information)
  }

  /// 再生側の画面を閉じる。
  func exitPlayer() {
    player = nil
  }

  /// 測定の画面を閉じる。
  func exitFlow() async {
    // 2台モードの接続は画面を閉じるときに終える（spec 4.9）。
    await flow?.stopPeerSession()
    // 練習モードのデータは端末に残さない（spec 6.14）。
    flow?.discardPracticeData()
    flow = nil
    await refreshUnfinished()
  }

  private func makeFlow(session: Session, step: FlowStep) -> MeasurementFlowModel? {
    guard let config else { return nil }
    return MeasurementFlowModel(
      session: session,
      texts: config.texts,
      parameters: config.params,
      store: store,
      historyStore: historyStore,
      deviceInfoProvider: deviceInfoProvider,
      uploadCenter: uploadCenter,
      step: step)
  }
}
