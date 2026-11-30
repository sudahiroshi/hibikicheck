import Foundation

/// 非圧縮 WAV（RIFF）の読み書き（spec 7.2、15.3、15.4）。
///
/// 外部ライブラリを使わずに必要な範囲だけを扱う（spec 12）。
/// 書き出しは 24 bit 整数（録音）と 32 bit 浮動小数点（インパルス応答）。
/// 読み込みは 16 / 24 / 32 bit 整数と 32 bit 浮動小数点に対応する。
public enum WaveFile {
  /// サンプルの形式。
  public enum SampleFormat: Equatable, Sendable {
    /// 16 bit 整数。
    case int16
    /// 24 bit 整数（録音の保存形式、spec 4.1）。
    case int24
    /// 32 bit 浮動小数点（インパルス応答の保存形式、spec 7.2）。
    case float32

    /// 1サンプルのバイト数。
    var bytesPerSample: Int {
      switch self {
      case .int16: 2
      case .int24: 3
      case .float32: 4
      }
    }
  }

  // MARK: - 書き出し

  /// WAV のデータを組み立てる。
  public static func encode(_ signal: MultichannelSignal, format: SampleFormat) throws -> Data {
    guard signal.channelCount > 0, signal.hasUniformChannelLengths else {
      throw AcousticsError.unsupportedAudioFormat(
        description: "チャンネルが無いか、長さがそろっていない")
    }
    guard signal.sampleRateHz > 0 else {
      throw AcousticsError.invalidParameter(name: "sampleRateHz", reason: "正の値にする")
    }

    let channelCount = signal.channelCount
    let frameCount = signal.frameCount
    let blockAlign = channelCount * format.bytesPerSample
    let dataSize = frameCount * blockAlign

    var samples = Data(capacity: dataSize)
    for frame in 0..<frameCount {
      for channel in 0..<channelCount {
        appendSample(signal.channels[channel][frame], format: format, to: &samples)
      }
    }

    var fmt = Data()
    let isFloat = format == .float32
    fmt.appendUInt16(isFloat ? 3 : 1)  // 1 = 整数 PCM、3 = IEEE 浮動小数点
    fmt.appendUInt16(UInt16(channelCount))
    fmt.appendUInt32(UInt32(signal.sampleRateHz.rounded()))
    fmt.appendUInt32(UInt32(signal.sampleRateHz.rounded()) * UInt32(blockAlign))
    fmt.appendUInt16(UInt16(blockAlign))
    fmt.appendUInt16(UInt16(format.bytesPerSample * 8))
    if isFloat {
      // 非 PCM の形式では拡張領域の大きさ（0）を書く決まりになっている。
      fmt.appendUInt16(0)
    }

    var chunks = Data()
    chunks.appendChunk(id: "fmt ", payload: fmt)
    if isFloat {
      var fact = Data()
      fact.appendUInt32(UInt32(frameCount))
      chunks.appendChunk(id: "fact", payload: fact)
    }
    chunks.appendChunk(id: "data", payload: samples)

    var file = Data()
    file.append(contentsOf: Array("RIFF".utf8))
    file.appendUInt32(UInt32(4 + chunks.count))
    file.append(contentsOf: Array("WAVE".utf8))
    file.append(chunks)
    return file
  }

  /// WAV ファイルとして書き出す。
  public static func write(
    _ signal: MultichannelSignal, format: SampleFormat, to url: URL
  ) throws {
    let data = try encode(signal, format: format)
    do {
      try data.write(to: url, options: .atomic)
    } catch {
      throw AcousticsError.audioFileIO(path: url.path, reason: String(describing: error))
    }
  }

  // MARK: - 読み込み

  /// WAV ファイルを読み込む。
  public static func read(contentsOf url: URL) throws -> MultichannelSignal {
    let data: Data
    do {
      data = try Data(contentsOf: url)
    } catch {
      throw AcousticsError.audioFileIO(path: url.path, reason: String(describing: error))
    }
    return try decode(data)
  }

  /// WAV のデータを読み込む。
  public static func decode(_ data: Data) throws -> MultichannelSignal {
    let bytes = [UInt8](data)
    guard bytes.count >= 12, readASCII(bytes, at: 0, count: 4) == "RIFF",
      readASCII(bytes, at: 8, count: 4) == "WAVE"
    else {
      throw AcousticsError.unsupportedAudioFormat(description: "RIFF/WAVE ではない")
    }

    var format: (sampleFormat: SampleFormat, channels: Int, sampleRate: Double)?
    var samples: ArraySlice<UInt8>?

    var offset = 12
    while offset + 8 <= bytes.count {
      let id = readASCII(bytes, at: offset, count: 4)
      let size = Int(readUInt32(bytes, at: offset + 4))
      let payload = offset + 8
      guard payload + size <= bytes.count else { break }
      switch id {
      case "fmt ":
        format = try parseFormat(bytes, at: payload, size: size)
      case "data":
        samples = bytes[payload..<(payload + size)]
      default:
        break
      }
      // チャンクの大きさは偶数に合わせる決まりになっている。
      offset = payload + size + (size % 2)
    }

    guard let format else {
      throw AcousticsError.unsupportedAudioFormat(description: "fmt チャンクが無い")
    }
    guard let samples else {
      throw AcousticsError.unsupportedAudioFormat(description: "data チャンクが無い")
    }

    let bytesPerSample = format.sampleFormat.bytesPerSample
    let blockAlign = bytesPerSample * format.channels
    guard blockAlign > 0 else {
      throw AcousticsError.unsupportedAudioFormat(description: "チャンネル数が 0")
    }
    let frameCount = samples.count / blockAlign
    var channels = [[Float]](
      repeating: [Float](repeating: 0, count: frameCount), count: format.channels)
    let base = samples.startIndex
    for frame in 0..<frameCount {
      for channel in 0..<format.channels {
        let position = base + frame * blockAlign + channel * bytesPerSample
        channels[channel][frame] = readSample(bytes, at: position, format: format.sampleFormat)
      }
    }
    return MultichannelSignal(channels: channels, sampleRateHz: format.sampleRate)
  }

  private static func parseFormat(
    _ bytes: [UInt8], at offset: Int, size: Int
  ) throws -> (SampleFormat, Int, Double) {
    guard size >= 16 else {
      throw AcousticsError.unsupportedAudioFormat(description: "fmt チャンクが短い")
    }
    var tag = Int(readUInt16(bytes, at: offset))
    let channels = Int(readUInt16(bytes, at: offset + 2))
    let sampleRate = Double(readUInt32(bytes, at: offset + 4))
    let bits = Int(readUInt16(bytes, at: offset + 14))
    if tag == 0xFFFE {
      // 拡張形式では、実際の形式が拡張領域の先頭 2 バイトに入っている。
      guard size >= 26 else {
        throw AcousticsError.unsupportedAudioFormat(description: "拡張 fmt チャンクが短い")
      }
      tag = Int(readUInt16(bytes, at: offset + 24))
    }
    let sampleFormat: SampleFormat
    switch (tag, bits) {
    case (1, 16): sampleFormat = .int16
    case (1, 24): sampleFormat = .int24
    case (3, 32): sampleFormat = .float32
    default:
      throw AcousticsError.unsupportedAudioFormat(
        description: "対応していない形式（tag \(tag)、\(bits) bit）")
    }
    return (sampleFormat, channels, sampleRate)
  }

  // MARK: - サンプルの変換

  private static func appendSample(_ value: Float, format: SampleFormat, to data: inout Data) {
    switch format {
    case .int16:
      let scaled = (Double(value) * 32768).rounded()
      data.appendUInt16(UInt16(bitPattern: Int16(min(max(scaled, -32768), 32767))))
    case .int24:
      let scaled = (Double(value) * 8_388_608).rounded()
      let clamped = Int32(min(max(scaled, -8_388_608), 8_388_607))
      let unsigned = UInt32(bitPattern: clamped)
      data.append(UInt8(unsigned & 0xFF))
      data.append(UInt8((unsigned >> 8) & 0xFF))
      data.append(UInt8((unsigned >> 16) & 0xFF))
    case .float32:
      data.appendUInt32(value.bitPattern)
    }
  }

  private static func readSample(_ bytes: [UInt8], at offset: Int, format: SampleFormat) -> Float {
    switch format {
    case .int16:
      return Float(Int16(bitPattern: readUInt16(bytes, at: offset))) / 32768
    case .int24:
      var raw =
        Int32(bytes[offset]) | (Int32(bytes[offset + 1]) << 8)
        | (Int32(bytes[offset + 2]) << 16)
      if raw >= 0x80_0000 { raw -= 0x100_0000 }
      return Float(raw) / 8_388_608
    case .float32:
      return Float(bitPattern: readUInt32(bytes, at: offset))
    }
  }

  // MARK: - バイト列の読み取り

  private static func readASCII(_ bytes: [UInt8], at offset: Int, count: Int) -> String {
    String(decoding: bytes[offset..<(offset + count)], as: UTF8.self)
  }

  private static func readUInt16(_ bytes: [UInt8], at offset: Int) -> UInt16 {
    UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
  }

  private static func readUInt32(_ bytes: [UInt8], at offset: Int) -> UInt32 {
    UInt32(bytes[offset]) | (UInt32(bytes[offset + 1]) << 8) | (UInt32(bytes[offset + 2]) << 16)
      | (UInt32(bytes[offset + 3]) << 24)
  }
}

extension Data {
  fileprivate mutating func appendUInt16(_ value: UInt16) {
    append(UInt8(value & 0xFF))
    append(UInt8((value >> 8) & 0xFF))
  }

  fileprivate mutating func appendUInt32(_ value: UInt32) {
    append(UInt8(value & 0xFF))
    append(UInt8((value >> 8) & 0xFF))
    append(UInt8((value >> 16) & 0xFF))
    append(UInt8((value >> 24) & 0xFF))
  }

  fileprivate mutating func appendChunk(id: String, payload: Data) {
    append(contentsOf: Array(id.utf8))
    appendUInt32(UInt32(payload.count))
    append(payload)
    if payload.count % 2 == 1 { append(0) }
  }
}
