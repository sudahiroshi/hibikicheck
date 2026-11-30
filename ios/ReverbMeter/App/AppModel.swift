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

  private let configProvider: any ConfigProvider
  private let store: any SessionStore
  private let historyStore: any InputHistoryStoring
  private let deviceInfoProvider: any DeviceInfoProviding

  /// 依存を指定して作る。
  init(
    configProvider: any ConfigProvider,
    store: any SessionStore = FileSessionStore(),
    historyStore: any InputHistoryStoring = FileInputHistoryStore(),
    deviceInfoProvider: any DeviceInfoProviding = SystemDeviceInfoProvider()
  ) {
    self.configProvider = configProvider
    self.store = store
    self.historyStore = historyStore
    self.deviceInfoProvider = deviceInfoProvider
  }

  /// 起動時の読み込み。
  func load() async {
    config = await configProvider.refresh()
    await refreshUnfinished()
  }

  /// 未完了のセッションを取り直す。
  func refreshUnfinished() async {
    do {
      unfinished = try await store.unfinished()
    } catch {
      unfinished = nil
      errorMessage = "保存されたデータを読めませんでした。(\(error))"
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
      errorMessage = "破棄できませんでした。(\(error))"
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
      step: step)
  }
}
