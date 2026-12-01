import AcousticsCore
import Foundation
import Testing

@testable import ReverbMeter

/// 練習モード（spec 6.14）。
///
/// データを送信も保存もせず、終了時に破棄する。
// removeAllPracticeData() は一時ディレクトリ全体を見るので、
// 並列に走らせると互いの練習データを消してしまう。
@Suite("練習モード", .serialized)
@MainActor
struct PracticeModeTests {
  private func makeModel(practice: Bool, store: FileSessionStore) -> MeasurementFlowModel {
    MeasurementFlowModel(
      session: Session(
        appVersion: "0.1.0", configVersion: "t", signal: .default, practice: practice),
      texts: .default,
      parameters: ConfigParameters(),
      store: store,
      historyStore: FileInputHistoryStore(
        fileURL: FileManager.default.temporaryDirectory
          .appendingPathComponent("history-\(UUID().uuidString).json")),
      deviceInfoProvider: MockDeviceInfoProvider())
  }

  private func makeStore() -> (store: FileSessionStore, directory: URL) {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("sessions-\(UUID().uuidString)", isDirectory: true)
    return (FileSessionStore(rootDirectory: directory), directory)
  }

  @Test("練習モードの録音は終了時に破棄される（spec 6.14）")
  func discardsPracticeDataOnExit() async throws {
    let (store, directory) = makeStore()
    defer { try? FileManager.default.removeItem(at: directory) }
    let model = makeModel(practice: true, store: store)

    // 測定で作られるのと同じ場所にファイルを置く。
    let practiceDirectory = MeasurementFlowModel.practiceDirectory(for: model.session.sessionID)
    try FileManager.default.createDirectory(
      at: practiceDirectory, withIntermediateDirectories: true)
    let wav = practiceDirectory.appendingPathComponent("noise.wav")
    try Data([0, 1, 2]).write(to: wav)
    #expect(FileManager.default.fileExists(atPath: wav.path))

    model.discardPracticeData()
    #expect(!FileManager.default.fileExists(atPath: practiceDirectory.path))
  }

  @Test("練習モードでなければ何も消さない")
  func keepsRealData() async throws {
    let (store, directory) = makeStore()
    defer { try? FileManager.default.removeItem(at: directory) }
    let model = makeModel(practice: false, store: store)

    let sessionDirectory = try store.directory(for: model.session.sessionID)
    let wav = sessionDirectory.appendingPathComponent("noise.wav")
    try Data([0, 1, 2]).write(to: wav)

    model.discardPracticeData()
    #expect(FileManager.default.fileExists(atPath: wav.path))
  }

  @Test("途中で終了した練習モードのデータは次の起動で片付く")
  func removesLeftoverPracticeData() throws {
    let leftover = MeasurementFlowModel.practiceDirectory(for: UUID())
    try FileManager.default.createDirectory(at: leftover, withIntermediateDirectories: true)
    try Data([0]).write(to: leftover.appendingPathComponent("rec_P1_t1.wav"))
    #expect(FileManager.default.fileExists(atPath: leftover.path))

    MeasurementFlowModel.removeAllPracticeData()
    #expect(!FileManager.default.fileExists(atPath: leftover.path))
  }

  @Test("練習モードでは端末に保存しない（spec 6.14）")
  func doesNotSaveSession() async throws {
    let (store, directory) = makeStore()
    defer { try? FileManager.default.removeItem(at: directory) }
    let model = makeModel(practice: true, store: store)

    model.facilityApproved = true
    model.dataHandlingUnderstood = true
    model.session.participationCode = "ABC123"
    await model.proceed()  // overview → consent
    await model.proceed()  // consent → facility

    let summaries = try await store.summaries()
    #expect(summaries.isEmpty)
  }
}
