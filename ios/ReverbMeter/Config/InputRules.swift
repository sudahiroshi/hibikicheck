import Foundation

/// 部屋の寸法の入力範囲（spec 6.4）。
struct RoomInputLimits: Equatable, Sendable {
  /// 幅・奥行きの範囲 [m]。
  var dimensionRangeM: ClosedRange<Double>
  /// 天井の高さの範囲 [m]。
  var ceilingHeightRangeM: ClosedRange<Double>
  /// 入力の刻み [m]。
  var stepM: Double

  /// 各項目を指定して作る。
  init(
    dimensionRangeM: ClosedRange<Double> = 1.5...30.0,
    ceilingHeightRangeM: ClosedRange<Double> = 2.0...10.0,
    stepM: Double = 0.1
  ) {
    self.dimensionRangeM = dimensionRangeM
    self.ceilingHeightRangeM = ceilingHeightRangeM
    self.stepM = stepM
  }

  /// 幅・奥行きが範囲内か。
  func isValidDimension(_ value: Double) -> Bool { dimensionRangeM.contains(value) }
  /// 天井の高さが範囲内か。
  func isValidCeilingHeight(_ value: Double) -> Bool { ceilingHeightRangeM.contains(value) }
}

extension RoomInputLimits: Codable {
  private enum CodingKeys: String, CodingKey {
    case dimensionRangeM = "dimension_range_m"
    case ceilingHeightRangeM = "ceiling_height_range_m"
    case stepM = "step_m"
  }

  /// 指定された項目だけを上書きし、ほかは既定値のまま読み込む。
  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let fallback = RoomInputLimits()
    func range(_ key: CodingKeys, _ fallback: ClosedRange<Double>) throws -> ClosedRange<Double> {
      guard let bounds = try container.decodeIfPresent([Double].self, forKey: key) else {
        return fallback
      }
      guard bounds.count == 2, bounds[0] <= bounds[1] else {
        throw DecodingError.dataCorruptedError(
          forKey: key, in: container, debugDescription: "範囲は [下限, 上限] の 2 要素で指定する")
      }
      return bounds[0]...bounds[1]
    }
    self.init(
      dimensionRangeM: try range(.dimensionRangeM, fallback.dimensionRangeM),
      ceilingHeightRangeM: try range(.ceilingHeightRangeM, fallback.ceilingHeightRangeM),
      stepM: try container.decodeIfPresent(Double.self, forKey: .stepM) ?? fallback.stepM)
  }

  func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(
      [dimensionRangeM.lowerBound, dimensionRangeM.upperBound], forKey: .dimensionRangeM)
    try container.encode(
      [ceilingHeightRangeM.lowerBound, ceilingHeightRangeM.upperBound],
      forKey: .ceilingHeightRangeM)
    try container.encode(stepM, forKey: .stepM)
  }
}

/// 参加コードの形式（spec 7.1。形式は todo.md 段階 3 で確定する）。
///
/// 初期値は spec 7.1 の想定どおり英数字 6〜12 文字。照合はサーバー側で行う（段階 8）。
struct ParticipationCodeRules: Equatable, Sendable {
  /// 最短の長さ。
  var minimumLength: Int
  /// 最長の長さ。
  var maximumLength: Int

  /// 各項目を指定して作る。
  init(minimumLength: Int = 6, maximumLength: Int = 12) {
    self.minimumLength = minimumLength
    self.maximumLength = maximumLength
  }

  /// 形式として正しいか（英数字のみ、長さが範囲内）。
  func isValidFormat(_ code: String) -> Bool {
    let trimmed = code.trimmed
    guard (minimumLength...maximumLength).contains(trimmed.count) else { return false }
    return trimmed.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
  }
}

extension ParticipationCodeRules: Codable {
  private enum CodingKeys: String, CodingKey {
    case minimumLength = "min_length"
    case maximumLength = "max_length"
  }

  /// 指定された項目だけを上書きし、ほかは既定値のまま読み込む。
  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let fallback = ParticipationCodeRules()
    self.init(
      minimumLength: try container.decodeIfPresent(Int.self, forKey: .minimumLength)
        ?? fallback.minimumLength,
      maximumLength: try container.decodeIfPresent(Int.self, forKey: .maximumLength)
        ?? fallback.maximumLength)
  }
}
