import AcousticsCore
import Foundation
import Testing

@testable import ReverbMeter

/// 検証データの ZIP 書き出し（spec 15.3）。
@Suite("検証データの ZIP")
struct VerificationArchiveTests {
  @Test("ZIP に spec 15.3 のファイルがそろう")
  func archiveContainsExpectedFiles() async throws {
    let parameters = SyntheticRecording.parameters()
    let synthetic = try SyntheticRecording.make(
      parameters: parameters, reverberationTimes: [1000: 0.55])
    let audioIO = FileAudioIO(
      signal: MultichannelSignal(
        mono: synthetic.recording, sampleRateHz: parameters.signal.sampleRateHz),
      fileName: "synthetic.wav")
    let runner = TakeRunner(
      parameters: parameters,
      analysisOptions: TakeAnalysisOptions(retainsVerificationData: true))
    let record = try await runner.run(audioIO: audioIO, mode: .dual, mounting: .tripod)

    let report = AnalysisReport(
      takeAnalysis: record.analysis, recordingSampleCount: record.recording.samples.count,
      parameters: parameters,
      versions: AnalysisReport.Versions(app: "test", config: "test"))
    let bundle = try VerificationBundleBuilder.build(
      takeAnalysis: record.analysis, excitation: record.excitation,
      recording: record.recording.samples, report: report)

    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    let zip = try VerificationArchive.makeZip(
      bundle: bundle, named: "verification-test", in: directory)
    #expect(FileManager.default.fileExists(atPath: zip.path))
    #expect(zip.lastPathComponent == "verification-test.zip")

    // ZIP の中のファイル名を読み取って確かめる。
    let names = try Self.entryNames(of: zip)
    for expected in [
      "excitation.wav", "inverse_filter.wav", "rec.wav", "ir.wav", "ir_spectral.wav",
      "analysis.json", "ir_band_1000.wav", "decay_1000.csv",
    ] {
      #expect(names.contains { $0.hasSuffix(expected) }, "\(expected) が無い（\(names.sorted())）")
    }

    // 展開前に使った作業ディレクトリは残さない。
    let workFolder = directory.appendingPathComponent("verification-test")
    #expect(!FileManager.default.fileExists(atPath: workFolder.path))
  }

  /// ZIP に入っているファイル名を読み取る。
  ///
  /// iOS では `Process` が使えないため、ローカルファイルヘッダ（PK\u{0003}\u{0004}）を
  /// たどって名前だけを取り出す。
  static func entryNames(of archive: URL) throws -> [String] {
    let data = [UInt8](try Data(contentsOf: archive))
    var names: [String] = []
    var index = 0
    while index + 30 <= data.count {
      guard data[index] == 0x50, data[index + 1] == 0x4B, data[index + 2] == 0x03,
        data[index + 3] == 0x04
      else {
        index += 1
        continue
      }
      let nameLength = Int(data[index + 26]) | (Int(data[index + 27]) << 8)
      let extraLength = Int(data[index + 28]) | (Int(data[index + 29]) << 8)
      let start = index + 30
      guard start + nameLength <= data.count else { break }
      names.append(String(decoding: data[start..<(start + nameLength)], as: UTF8.self))
      index = start + nameLength + extraLength
    }
    return names
  }
}
