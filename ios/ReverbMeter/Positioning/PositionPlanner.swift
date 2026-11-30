import AcousticsCore
import Foundation
import Observation

/// 位置の確認と再提示（spec 4.4.3）。
///
/// 保育士が各位置について 3 択で答え、「測定できない」とされた位置だけを置き換える。
/// 置き換えを決められた回数行っても決まらない場合、または候補が無い場合は
/// 手動配置（spec 4.4.5）に切り替える。
@MainActor
@Observable
final class PositionPlanner {
  /// 位置についての回答（spec 4.4.3）。
  enum Answer: String, Equatable, Sendable, CaseIterable {
    /// 測定できる。
    case measurable
    /// 近くに机などがあり、その上に置ける。
    case onFurniture
    /// 測定できない。
    case impossible

    /// 画面に出す文面。
    var label: String {
      switch self {
      case .measurable: "測定できる"
      case .onFurniture: "近くの机や椅子の上に置ける"
      case .impossible: "測定できない"
      }
    }
  }

  /// いま提示している位置。
  private(set) var positions: [MeasurementPosition]
  /// 位置ごとの回答。
  var answers: [String: Answer] = [:]
  /// 置き換えを行った回数（spec 7.3 の `replacement_rounds`）。
  private(set) var replacementRounds = 0
  /// 置き換えられた位置の記録（spec 7.3 の `rejected_positions`）。
  private(set) var rejectedRecords: [RejectedPositionRecord] = []
  /// 手動配置に切り替えるか（spec 4.4.5）。
  private(set) var requiresManualPlacement = false
  /// 手動配置に切り替えた理由。
  private(set) var manualPlacementReason: String?

  /// 対象の部屋。
  let room: RoomRecord
  /// 測定モード。
  let mode: MeasurementMode
  /// パラメータ。
  let parameters: PositioningParameters

  /// 制約の判定に使う「測定できない」とされた位置。
  private var rejectedPositions: [MeasurementPosition] = []

  /// 部屋と測定モードから初期配置で作る（spec 4.4.2）。
  init(room: RoomRecord, mode: MeasurementMode, parameters: PositioningParameters) {
    self.room = room
    self.mode = mode
    self.parameters = parameters
    self.positions = InitialPositions.positions(for: mode, parameters: parameters)
    refreshViolations()
  }

  /// すべての位置について、満たしていない制約を取り直す。
  ///
  /// 初期配置（spec 4.4.2）は部屋の形によらない固定の比率なので、凹凸や狭い部屋では
  /// 制約を満たさないことがある。進行は止めず、画面で注意を出すために記録する。
  ///
  /// 記録するのは `PositionConstraintKind.advisory` の 3 つだけ。置き換えで意図的に
  /// 緩めた制約（spec 4.4.4）は違反として扱わない。
  func refreshViolations() {
    let checker = self.checker
    let rejectedPoints = rejectedPositions.map {
      $0.pointM(widthM: room.widthM, depthM: room.depthM)
    }
    for index in positions.indices {
      let others = positions.enumerated().filter { $0.offset != index }.map(\.element)
      let found = checker.violations(
        of: positions[index].pointM(widthM: room.widthM, depthM: room.depthM),
        role: positions[index].role, adopted: others, rejected: rejectedPoints,
        relaxed: Set(positions[index].relaxedConstraints))
      positions[index].violations = found.filter(PositionConstraintKind.advisory.contains)
    }
  }

  /// 制約の判定。
  var checker: PositionConstraintChecker {
    PositionConstraintChecker(room: room, mode: mode, parameters: parameters)
  }

  /// 位置の案内（spec 4.4.3）。
  func guidance(for position: MeasurementPosition) -> PositionGuidance {
    PositionGuidance(position: position, room: room, parameters: parameters)
  }

  /// すべての位置に回答があり、「測定できない」が無いか。
  var isConfirmed: Bool {
    positions.allSatisfy { position in
      guard let answer = answers[position.label] else { return false }
      return answer != .impossible
    }
  }

  /// 「測定できない」と答えられた位置があるか。
  var hasImpossible: Bool {
    positions.contains { answers[$0.label] == .impossible }
  }

  /// 回答を反映する（spec 4.4.3 の 2〜4）。
  ///
  /// 「机の上に置ける」は位置を変えず、その位置の設置方法を「椅子や机の上」にする。
  /// 「測定できない」位置だけを置き換え、ほかは変えない。
  func apply() {
    // 「机の上に置ける」→ 位置はそのまま、設置方法だけ変える。
    for index in positions.indices where answers[positions[index].label] == .onFurniture {
      positions[index].mounting = .furniture
    }

    let impossible = positions.filter { answers[$0.label] == .impossible }
    guard !impossible.isEmpty else { return }

    guard replacementRounds < parameters.maximumReplacementRounds else {
      requiresManualPlacement = true
      manualPlacementReason =
        "置き換えを \(parameters.maximumReplacementRounds) 回行っても決まりませんでした。"
      return
    }
    replacementRounds += 1

    var failed = false
    for target in impossible {
      guard let index = positions.firstIndex(where: { $0.label == target.label }) else { continue }
      rejectedRecords.append(
        RejectedPositionRecord(
          label: target.label, fx: target.fx, fy: target.fy, round: replacementRounds))
      rejectedPositions.append(target)

      let others = positions.enumerated().filter { $0.offset != index }.map(\.element)
      if let replacement = PositionReplacer.replacement(
        for: target, adopted: others, rejected: rejectedPositions, room: room, mode: mode,
        parameters: parameters)
      {
        positions[index] = replacement.position
        // 置き換えた位置はもう一度確認してもらう。
        answers[target.label] = nil
      } else {
        failed = true
      }
    }

    refreshViolations()

    if failed {
      requiresManualPlacement = true
      manualPlacementReason = "条件を満たす置き換え先が見つかりませんでした。"
    }
  }

  // MARK: - 手動配置（spec 4.4.5）

  /// 手動配置に切り替える。
  func switchToManualPlacement(reason: String? = nil) {
    requiresManualPlacement = true
    manualPlacementReason = reason ?? manualPlacementReason
  }

  /// 指定した点に位置を置く。制約を満たさなくても確定できるが、満たさない制約を記録する。
  func place(label: String, at point: RoomPoint) {
    guard let index = positions.firstIndex(where: { $0.label == label }) else { return }
    positions[index].fx = clampedFraction(point.xM / max(room.widthM, 0.001))
    positions[index].fy = clampedFraction(point.yM / max(room.depthM, 0.001))
    positions[index].source = .manual
    positions[index].relaxedConstraints = []
    // 動かすとほかの位置との関係も変わるので、全体を取り直す。
    refreshViolations()
    answers[label] = .measurable
  }

  /// 測定時に位置をずらす（spec 6.10）。上限を超える場合は何もしない。
  ///
  /// - Returns: ずらせたか。
  @discardableResult
  func adjust(label: String, to point: RoomPoint) -> Bool {
    guard let index = positions.firstIndex(where: { $0.label == label }) else { return false }
    let original = positions[index].pointM(widthM: room.widthM, depthM: room.depthM)
    guard original.distance(to: point) <= parameters.maximumAdjustmentM else { return false }
    positions[index].fx = clampedFraction(point.xM / max(room.widthM, 0.001))
    positions[index].fy = clampedFraction(point.yM / max(room.depthM, 0.001))
    positions[index].source = .adjusted
    refreshViolations()
    return true
  }

  /// 指定した点に置いた場合に満たさない制約（手動配置の注意に使う）。
  func violations(at point: RoomPoint, for label: String) -> [PositionConstraintKind] {
    guard let index = positions.firstIndex(where: { $0.label == label }) else { return [] }
    let others = positions.enumerated().filter { $0.offset != index }.map(\.element)
    return checker.violations(
      of: point, role: positions[index].role, adopted: others,
      rejected: rejectedPositions.map { $0.pointM(widthM: room.widthM, depthM: room.depthM) })
  }

  private func clampedFraction(_ value: Double) -> Double {
    min(max(value, 0), 1)
  }

  // MARK: - 記録（spec 7.3）

  /// `session.json` に書く位置の一覧。
  var positionRecords: [PositionRecord] {
    positions.map { $0.record(widthM: room.widthM, depthM: room.depthM) }
  }

  /// セッションに結果を書き込む。
  func apply(to session: inout Session) {
    session.positions = positionRecords
    session.rejectedPositions = rejectedRecords
    session.replacementRounds = replacementRounds
  }
}
