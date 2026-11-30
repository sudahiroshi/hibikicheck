import Foundation
import Testing

@testable import AcousticsCore

/// WAV の読み書き（spec 7.2、15.3、15.4）。
@Suite("WAV の読み書き")
struct WaveFileTests {
  private func ramp(count: Int) -> [Float] {
    (0..<count).map { Float($0) / Float(count) * 2 - 1 }
  }

  @Test("24 bit 整数モノラルの往復で誤差が量子化幅に収まる")
  func int24RoundTrip() throws {
    let samples = ramp(count: 512)
    let signal = MultichannelSignal(mono: samples, sampleRateHz: 48_000)
    let decoded = try WaveFile.decode(try WaveFile.encode(signal, format: .int24))

    #expect(decoded.channelCount == 1)
    #expect(decoded.frameCount == samples.count)
    #expect(decoded.sampleRateHz == 48_000)
    for index in 0..<samples.count {
      #expect(abs(decoded.monoSamples[index] - samples[index]) < 1.0 / 8_388_608 * 2)
    }
  }

  @Test("32 bit 浮動小数点 4ch の往復で値が完全に一致する（spec 7.2 のインパルス応答）")
  func float32FourChannelRoundTrip() throws {
    let channels = (0..<4).map { channel in
      (0..<128).map { Float($0) * 0.01 + Float(channel) }
    }
    let signal = MultichannelSignal(channels: channels, sampleRateHz: 48_000)
    let decoded = try WaveFile.decode(try WaveFile.encode(signal, format: .float32))

    #expect(decoded.channelCount == 4)
    #expect(decoded.channels == channels)
  }

  @Test("16 bit 整数も読み込める（spec 15.4 のファイル入力）")
  func int16RoundTrip() throws {
    let samples = ramp(count: 64)
    let signal = MultichannelSignal(mono: samples, sampleRateHz: 44_100)
    let decoded = try WaveFile.decode(try WaveFile.encode(signal, format: .int16))
    #expect(decoded.sampleRateHz == 44_100)
    for index in 0..<samples.count {
      #expect(abs(decoded.monoSamples[index] - samples[index]) < 1.0 / 32_768 * 2)
    }
  }

  @Test("範囲を超える値は切り詰められる")
  func clipsOutOfRangeValues() throws {
    let signal = MultichannelSignal(mono: [2.0, -2.0], sampleRateHz: 48_000)
    let decoded = try WaveFile.decode(try WaveFile.encode(signal, format: .int24))
    #expect(decoded.monoSamples[0] <= 1.0)
    #expect(decoded.monoSamples[1] >= -1.0)
    #expect(decoded.monoSamples[0] > 0.999)
    #expect(decoded.monoSamples[1] < -0.999)
  }

  @Test("ファイルに書いて読み戻せる")
  func fileRoundTrip() throws {
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent("wave-test-\(UUID().uuidString).wav")
    defer { try? FileManager.default.removeItem(at: url) }

    let signal = MultichannelSignal(mono: ramp(count: 256), sampleRateHz: 48_000)
    try WaveFile.write(signal, format: .int24, to: url)
    let decoded = try WaveFile.read(contentsOf: url)
    #expect(decoded.frameCount == 256)
  }

  @Test("WAV でないデータは読めない")
  func rejectsNonWave() {
    #expect(throws: AcousticsError.self) {
      try WaveFile.decode(Data("これは WAV ではありません".utf8))
    }
  }

  @Test("チャンネルの長さがそろっていないと書き出せない")
  func rejectsRaggedChannels() {
    let signal = MultichannelSignal(channels: [[1, 2, 3], [1, 2]], sampleRateHz: 48_000)
    #expect(throws: AcousticsError.self) { try WaveFile.encode(signal, format: .float32) }
  }
}
