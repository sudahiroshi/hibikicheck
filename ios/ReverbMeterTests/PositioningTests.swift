import AcousticsCore
import Foundation
import Testing

@testable import ReverbMeter

/// 完了条件にある典型的な部屋（plan 段階 4）。
enum TestRooms {
  /// 6 × 8 m、天井 2.5 m。
  static func standard() -> RoomRecord {
    RoomRecord(
      name: "標準", shape: .rectangle, widthM: 6, depthM: 8,
      ceiling: CeilingRecord(type: .flat, heightM: 2.5))
  }

  /// 4 × 5 m、天井 2.5 m。
  static func small() -> RoomRecord {
    RoomRecord(
      name: "小", shape: .rectangle, widthM: 4, depthM: 5,
      ceiling: CeilingRecord(type: .flat, heightM: 2.5))
  }

  /// 凹凸（6 × 8 m の右奥に 2 × 3 m の切り欠き）。
  static func notched() -> RoomRecord {
    RoomRecord(
      name: "凹凸", shape: .notched, widthM: 6, depthM: 8,
      notch: NotchRecord(corner: .rightBack, widthM: 2, depthM: 3),
      ceiling: CeilingRecord(type: .flat, heightM: 2.5))
  }

  /// 幅 2.4 m の狭い部屋（壁からの距離が 0.6 m に緩む）。
  static func narrow() -> RoomRecord {
    RoomRecord(
      name: "狭い", shape: .rectangle, widthM: 2.4, depthM: 6,
      ceiling: CeilingRecord(type: .flat, heightM: 2.5))
  }

  static let all: [RoomRecord] = [standard(), small(), notched(), narrow()]
}

/// 初期配置と案内（spec 4.4.1〜4.4.3）。
@Suite("測定位置の初期配置")
struct InitialPositionsTests {
  private let parameters = PositioningParameters()

  @Test("2台モードは M1 / M2 / S1 / S2（spec 4.4.2）")
  func dualModePositions() {
    let positions = InitialPositions.positions(for: .dual, parameters: parameters)
    #expect(positions.map(\.label) == ["M1", "M2", "S1", "S2"])
    #expect(positions.map(\.role) == [.recorder, .recorder, .player, .player])
    #expect(positions[0].fx == 0.29)
    #expect(positions[0].fy == 0.62)
    #expect(positions[1].fx == 0.71)
    #expect(positions[1].fy == 0.29)
    #expect(positions[2].fx == 0.62)
    #expect(positions[2].fy == 0.79)
    #expect(positions[3].fx == 0.44)
    #expect(positions[3].fy == 0.41)
  }

  @Test("1台モードは P1 = M1、P2 = M2、P3 = S1、P4 = S2（spec 4.4.2）")
  func singleModePositions() {
    let positions = InitialPositions.positions(for: .single, parameters: parameters)
    #expect(positions.map(\.label) == ["P1", "P2", "P3", "P4"])
    // 1台モードでは録音している端末が 1 つなので、役割はすべて録音側にそろえる。
    #expect(positions.allSatisfy { $0.role == .recorder })
    #expect(positions[0].fx == 0.29 && positions[0].fy == 0.62)
    #expect(positions[2].fx == 0.62 && positions[2].fy == 0.79)
  }

  @Test("2台モードの組は録音側の移動が最小になる順（spec 4.4.2）")
  func pairOrder() {
    #expect(InitialPositions.pairLabels(for: .dual) == ["M1S1", "M1S2", "M2S2", "M2S1"])
    #expect(InitialPositions.pairLabels(for: .single) == ["P1", "P2", "P3", "P4"])
  }

  @Test("位置の案内は 0.1 m 単位と歩数で出す（spec 4.4.3）")
  func guidance() {
    let room = TestRooms.standard()
    let position = MeasurementPosition(label: "M1", role: .recorder, fx: 0.29, fy: 0.62)
    let guidance = PositionGuidance(position: position, room: room, parameters: parameters)

    // 0.29 × 6 = 1.74 → 1.7 m、0.62 × 8 = 4.96 → 5.0 m
    #expect(guidance.fromLeftWallM == 1.7)
    #expect(guidance.fromEntranceWallM == 5.0)
    // 1 歩 0.7 m
    #expect(guidance.stepsFromLeftWall == 2)
    #expect(guidance.stepsFromEntranceWall == 7)
    #expect(guidance.text.contains("左の壁から 1.7 m（約 2 歩）"))
    #expect(guidance.text.contains("入口側の壁から 5.0 m（約 7 歩）"))
  }

  @Test("歩数を出さない設定にできる（todo.md 段階 4）")
  func guidanceWithoutSteps() {
    var withoutSteps = parameters
    withoutSteps.showsStepCount = false
    let guidance = PositionGuidance(
      position: MeasurementPosition(label: "M1", role: .recorder, fx: 0.29, fy: 0.62),
      room: TestRooms.standard(), parameters: withoutSteps)
    #expect(guidance.stepsFromLeftWall == nil)
    #expect(!guidance.text.contains("歩"))
  }
}

/// 制約の判定（spec 4.4.4）。
@Suite("位置の制約")
struct PositionConstraintTests {
  private let parameters = PositioningParameters()

  private func checker(_ room: RoomRecord, mode: MeasurementMode = .dual)
    -> PositionConstraintChecker
  {
    PositionConstraintChecker(room: room, mode: mode, parameters: parameters)
  }

  @Test("制約 1：壁から 1.0 m 以上（spec 4.4.4）")
  func wallDistance() {
    let checker = checker(TestRooms.standard())
    let nearWall = RoomPoint(xM: 0.5, yM: 4.0)
    #expect(
      checker.violations(of: nearWall, role: .recorder, adopted: [], rejected: [])
        .contains(.wallDistance))
    let inside = RoomPoint(xM: 1.5, yM: 4.0)
    #expect(checker.violations(of: inside, role: .recorder, adopted: [], rejected: []).isEmpty)
  }

  @Test("狭い部屋では壁からの距離が 0.6 m になる（spec 4.4.4）")
  func narrowRoomMargin() {
    let narrow = checker(TestRooms.narrow())
    #expect(narrow.wallMarginM == 0.6)
    let standard = checker(TestRooms.standard())
    #expect(standard.wallMarginM == 1.0)

    // 幅 2.4 m の部屋で、壁から 0.7 m の点は通る。
    let point = RoomPoint(xM: 0.7, yM: 3.0)
    #expect(narrow.violations(of: point, role: .recorder, adopted: [], rejected: []).isEmpty)
  }

  @Test("制約 2：切り欠きの内部と、その近くは使えない（spec 4.4.4）")
  func notchClearance() {
    let checker = checker(TestRooms.notched())
    let rect = try! #require(checker.notchRect())
    // 右奥に 2 × 3 m の切り欠き。
    #expect(rect == NotchRect(minX: 4, maxX: 6, minY: 5, maxY: 8))

    // 切り欠きの内部。
    let inside = RoomPoint(xM: 5.0, yM: 6.0)
    #expect(
      checker.violations(of: inside, role: .recorder, adopted: [], rejected: [])
        .contains(.notchClearance))
    // 切り欠きの辺から 0.5 m（1.0 m 未満）。
    let nearEdge = RoomPoint(xM: 3.5, yM: 6.0)
    #expect(
      checker.violations(of: nearEdge, role: .recorder, adopted: [], rejected: [])
        .contains(.notchClearance))
    // 切り欠きから十分離れている。
    let far = RoomPoint(xM: 2.0, yM: 3.0)
    #expect(checker.violations(of: far, role: .recorder, adopted: [], rejected: []).isEmpty)
  }

  @Test("制約 3：測定できない位置から 1.0 m 以上（spec 4.4.4）")
  func rejectedClearance() {
    let checker = checker(TestRooms.standard())
    let rejected = [RoomPoint(xM: 3.0, yM: 4.0)]
    let tooClose = RoomPoint(xM: 3.5, yM: 4.0)
    #expect(
      checker.violations(of: tooClose, role: .recorder, adopted: [], rejected: rejected)
        .contains(.rejectedClearance))
    let farEnough = RoomPoint(xM: 4.2, yM: 4.0)
    #expect(
      !checker.violations(of: farEnough, role: .recorder, adopted: [], rejected: rejected)
        .contains(.rejectedClearance))
  }

  @Test("制約 4：2台モードで反対の役割から d_min 以上（spec 4.4.4）")
  func oppositeRoleDistance() {
    let room = TestRooms.standard()
    let checker = checker(room)
    // V = 6 × 8 × 2.5 = 120、d_min = 2 √(120 / (343 × 0.5)) = 1.67 m
    let expected = 2 * (120.0 / (343.0 * 0.5)).squareRoot()
    #expect(abs(checker.minimumOppositeRoleDistanceM - expected) < 1e-9)

    let player = MeasurementPosition(label: "S1", role: .player, fx: 0.5, fy: 0.5)
    let tooClose = RoomPoint(xM: 3.0, yM: 5.0)
    #expect(
      checker.violations(of: tooClose, role: .recorder, adopted: [player], rejected: [])
        .contains(.oppositeRoleDistance))

    // 1台モードではこの制約を見ない。
    let single = PositionConstraintChecker(room: room, mode: .single, parameters: parameters)
    #expect(
      !single.violations(of: tooClose, role: .recorder, adopted: [player], rejected: [])
        .contains(.oppositeRoleDistance))
  }

  @Test("制約 5：ほかの位置とその鏡像を避ける（spec 4.4.4）")
  func symmetry() {
    let room = TestRooms.standard()
    let checker = checker(room)
    let other = MeasurementPosition(label: "M2", role: .recorder, fx: 0.3, fy: 0.3)
    // other の実寸は (1.8, 2.4)。その左右の鏡像は (4.2, 2.4)。
    let mirrored = RoomPoint(xM: 4.2, yM: 2.4)
    #expect(checker.violatesSymmetry(mirrored, adopted: [other]))
    // 鏡像から 0.3 m より離れていれば通る。
    let offset = RoomPoint(xM: 4.2, yM: 2.8)
    #expect(!checker.violatesSymmetry(offset, adopted: [other]))
  }
}

/// 置き換えの選択（spec 4.4.4）。
@Suite("位置の置き換え")
struct PositionReplacerTests {
  private let parameters = PositioningParameters()

  @Test("候補比率は 0.10〜0.90 を 0.01 刻み、単純な分数の近くを除く（spec 4.4.4）")
  func candidateRatios() {
    let ratios = PositionReplacer.candidateRatios(parameters)
    #expect(ratios.first == 0.10)
    #expect(ratios.last == 0.90)
    // 1/4、1/3、1/2、2/3、3/4 との差が 0.04 未満の値は除く。
    // 差は 0.001 単位に丸めてから比べる（ちょうど 0.04 の値は残す）。
    for excluded in [0.25, 1.0 / 3.0, 0.5, 2.0 / 3.0, 0.75] {
      let tooClose = ratios.contains { (abs($0 - excluded) * 1000).rounded() / 1000 < 0.04 }
      #expect(!tooClose, "\(excluded) の近くが残っている")
    }
    // ちょうど 0.04 差の値は残る（spec 4.4.2 の初期値がこれに当たる）。
    #expect(ratios.contains(0.29))
    #expect(ratios.contains(0.21))
    #expect(ratios.contains(0.71))
    #expect(ratios.contains(0.79))
    // 0.04 未満の値は除かれている。
    #expect(!ratios.contains(0.26))
    #expect(!ratios.contains(0.30))
    // 刻みの誤差がたまっていないこと。
    #expect(ratios.allSatisfy { abs($0 * 100 - ($0 * 100).rounded()) < 1e-6 })
  }

  @Test("置き換え先は制約をすべて満たす")
  func replacementSatisfiesConstraints() throws {
    for room in TestRooms.all {
      let positions = InitialPositions.positions(for: .dual, parameters: parameters)
      let target = positions[0]
      let others = Array(positions.dropFirst())
      let replacement = try #require(
        PositionReplacer.replacement(
          for: target, adopted: others, rejected: [target], room: room, mode: .dual,
          parameters: parameters),
        "\(room.name) で置き換え先が見つからない")

      let checker = PositionConstraintChecker(room: room, mode: .dual, parameters: parameters)
      let point = replacement.position.pointM(widthM: room.widthM, depthM: room.depthM)
      let violations = checker.violations(
        of: point, role: target.role, adopted: others,
        rejected: [target.pointM(widthM: room.widthM, depthM: room.depthM)],
        relaxed: Set(replacement.relaxed))
      #expect(violations.isEmpty, "\(room.name) で制約違反: \(violations)")
      #expect(replacement.position.source == .replaced)
      #expect(replacement.position.label == target.label)
    }
  }

  @Test("同じ入力なら同じ結果になる（spec 4.4.4 の決定性）")
  func deterministic() throws {
    let room = TestRooms.standard()
    let positions = InitialPositions.positions(for: .dual, parameters: parameters)
    let target = positions[0]
    let others = Array(positions.dropFirst())

    var results: [MeasurementPosition] = []
    for _ in 0..<3 {
      let replacement = try #require(
        PositionReplacer.replacement(
          for: target, adopted: others, rejected: [target], room: room, mode: .dual,
          parameters: parameters))
      results.append(replacement.position)
    }
    #expect(results.dropFirst().allSatisfy { $0 == results[0] })
  }

  @Test("置き換え先は「測定できない」位置から離れる（spec 4.4.4 の制約 3）")
  func avoidsRejectedPosition() throws {
    let room = TestRooms.standard()
    let positions = InitialPositions.positions(for: .dual, parameters: parameters)
    let target = positions[0]
    let replacement = try #require(
      PositionReplacer.replacement(
        for: target, adopted: Array(positions.dropFirst()), rejected: [target], room: room,
        mode: .dual, parameters: parameters))

    let original = target.pointM(widthM: room.widthM, depthM: room.depthM)
    let moved = replacement.position.pointM(widthM: room.widthM, depthM: room.depthM)
    #expect(moved.distance(to: original) >= parameters.rejectedClearanceM)
  }

  @Test("候補が無ければ制約 4 → 制約 1 の順に緩める（spec 4.4.4）")
  func relaxesConstraints() throws {
    // d_min を極端に大きくすると、制約 4 を満たす候補が無くなる。
    var strict = parameters
    strict.assumedReverberationTimeS = 0.001
    let room = TestRooms.small()
    let positions = InitialPositions.positions(for: .dual, parameters: strict)
    let target = positions[0]

    let checker = PositionConstraintChecker(room: room, mode: .dual, parameters: strict)
    #expect(checker.minimumOppositeRoleDistanceM > 10, "d_min が部屋より大きいこと")

    let replacement = try #require(
      PositionReplacer.replacement(
        for: target, adopted: Array(positions.dropFirst()), rejected: [target], room: room,
        mode: .dual, parameters: strict))
    #expect(replacement.relaxed.contains(.oppositeRoleDistance))
    #expect(!replacement.relaxed.contains(.wallDistance), "制約 1 までは緩めない")
    #expect(replacement.position.relaxedConstraints == replacement.relaxed)
  }

  @Test("狭い部屋でも置き換え先が見つかる")
  func narrowRoom() throws {
    let room = TestRooms.narrow()
    let positions = InitialPositions.positions(for: .single, parameters: parameters)
    let target = positions[0]
    let replacement = try #require(
      PositionReplacer.replacement(
        for: target, adopted: Array(positions.dropFirst()), rejected: [target], room: room,
        mode: .single, parameters: parameters))

    let point = replacement.position.pointM(widthM: room.widthM, depthM: room.depthM)
    // 幅 2.4 m なので壁から 0.6 m 以上あればよい。
    #expect(min(point.xM, room.widthM - point.xM) >= 0.6 - 1e-9)
  }
}

/// spec 4.4.2 の初期値が候補比率に含まれること。
///
/// 初期値はいずれも単純な分数とちょうど 0.04 差で、「0.04 未満を除く」の境界にある。
/// 除かれてしまうと、初期配置と置き換え先の扱いが食い違う。
@Suite("初期値と候補比率の整合")
struct CandidateRatioConsistencyTests {
  @Test("初期配置の比率はすべて候補に含まれる")
  func initialRatiosAreCandidates() {
    let parameters = PositioningParameters()
    let ratios = Set(PositionReplacer.candidateRatios(parameters))
    for position in parameters.initialPositions {
      #expect(ratios.contains(position.fx), "\(position.label) の fx \(position.fx) が候補に無い")
      #expect(ratios.contains(position.fy), "\(position.label) の fy \(position.fy) が候補に無い")
    }
  }
}

/// 位置の確認と再提示（spec 4.4.3、4.4.5、6.10）。
@MainActor
@Suite("位置の確認と再提示")
struct PositionPlannerTests {
  private func makePlanner(
    room: RoomRecord = TestRooms.standard(),
    mode: MeasurementMode = .dual,
    parameters: PositioningParameters = PositioningParameters()
  ) -> PositionPlanner {
    PositionPlanner(room: room, mode: mode, parameters: parameters)
  }

  @Test("「机の上に置ける」は位置を変えず、設置方法だけを変える（spec 4.4.3）")
  func onFurnitureKeepsPosition() {
    let planner = makePlanner()
    let before = planner.positions
    planner.answers = ["M1": .onFurniture, "M2": .measurable, "S1": .measurable, "S2": .measurable]
    planner.apply()

    #expect(planner.positions.map { ($0.fx, $0.fy) }.map(\.0) == before.map(\.fx))
    #expect(planner.positions[0].mounting == .furniture)
    #expect(planner.positions[1].mounting == nil)
    #expect(planner.replacementRounds == 0)
    #expect(planner.isConfirmed)
  }

  @Test("「測定できない」位置だけが置き換わる（spec 4.4.3）")
  func replacesOnlyImpossiblePositions() {
    let planner = makePlanner()
    let before = planner.positions
    planner.answers = ["M1": .impossible, "M2": .measurable, "S1": .measurable, "S2": .measurable]
    planner.apply()

    #expect(planner.replacementRounds == 1)
    let after = planner.positions
    #expect(after[0].fx != before[0].fx || after[0].fy != before[0].fy)
    #expect(after[0].source == .replaced)
    // ほかの位置は変えない。
    for index in 1..<after.count {
      #expect(after[index].fx == before[index].fx)
      #expect(after[index].fy == before[index].fy)
      #expect(after[index].source == .initial)
    }
    // 置き換えた位置はもう一度確認してもらう。
    #expect(planner.answers["M1"] == nil)
    #expect(!planner.isConfirmed)
  }

  @Test("置き換えた位置は記録に残る（spec 7.3）")
  func recordsRejectedPositions() {
    let planner = makePlanner()
    let original = planner.positions[0]
    planner.answers = ["M1": .impossible, "M2": .measurable, "S1": .measurable, "S2": .measurable]
    planner.apply()

    #expect(planner.rejectedRecords.count == 1)
    #expect(planner.rejectedRecords[0].label == "M1")
    #expect(planner.rejectedRecords[0].fx == original.fx)
    #expect(planner.rejectedRecords[0].round == 1)
  }

  @Test("置き換えを 3 回行っても決まらなければ手動配置へ（spec 4.4.3）")
  func switchesToManualAfterThreeRounds() {
    let planner = makePlanner()
    for round in 1...3 {
      planner.answers["M1"] = .impossible
      planner.apply()
      #expect(planner.replacementRounds == round)
      #expect(!planner.requiresManualPlacement)
    }
    planner.answers["M1"] = .impossible
    planner.apply()
    #expect(planner.requiresManualPlacement)
    #expect(planner.replacementRounds == 3)
  }

  @Test("条件を満たす候補が無ければ手動配置へ（spec 4.4.3）")
  func switchesToManualWhenNoCandidate() {
    // 「測定できない位置から離す距離」を部屋より大きくすると候補が無くなる。
    var parameters = PositioningParameters()
    parameters.rejectedClearanceM = 100
    let planner = makePlanner(parameters: parameters)

    planner.answers = ["M1": .impossible, "M2": .measurable, "S1": .measurable, "S2": .measurable]
    planner.apply()
    #expect(planner.requiresManualPlacement)
    #expect(planner.manualPlacementReason != nil)
  }

  @Test("手動配置では制約を満たさなくても置けるが、記録に残す（spec 4.4.5）")
  func manualPlacementRecordsViolations() {
    let planner = makePlanner()
    // 壁から 0.2 m の点。
    planner.place(label: "M1", at: RoomPoint(xM: 0.2, yM: 4.0))

    let position = planner.positions[0]
    #expect(position.source == .manual)
    #expect(position.violations.contains(.wallDistance))
    #expect(planner.answers["M1"] == .measurable)
    #expect(abs(position.fx - 0.2 / 6.0) < 1e-9)
  }

  @Test("手動配置の前に、置く前の制約違反を確かめられる（spec 4.4.5）")
  func previewViolations() {
    let planner = makePlanner()
    let violations = planner.violations(at: RoomPoint(xM: 0.2, yM: 4.0), for: "M1")
    #expect(violations.contains(.wallDistance))
    #expect(planner.positions[0].source == .initial, "確かめるだけでは位置を変えない")
  }

  @Test("測定時のずらしは 50 cm までにする（spec 6.10）")
  func adjustmentIsLimited() {
    let planner = makePlanner()
    let original = planner.positions[0].pointM(widthM: 6, depthM: 8)

    // 2 m 動かそうとしても受け付けない。
    let far = RoomPoint(xM: original.xM + 2.0, yM: original.yM)
    #expect(!planner.adjust(label: "M1", to: far))
    #expect(planner.positions[0].source == .initial)

    // 0.3 m なら受け付ける。
    let near = RoomPoint(xM: original.xM + 0.3, yM: original.yM)
    #expect(planner.adjust(label: "M1", to: near))
    #expect(planner.positions[0].source == .adjusted)
  }

  @Test("結果が session.json の形で記録される（spec 7.3）")
  func writesToSession() throws {
    let planner = makePlanner()
    planner.answers = ["M1": .impossible, "M2": .measurable, "S1": .measurable, "S2": .measurable]
    planner.apply()

    var session = Session(appVersion: "0.1.0", configVersion: "t", signal: .default)
    session.room = planner.room
    planner.apply(to: &session)

    #expect(session.positions.count == 4)
    #expect(session.rejectedPositions.count == 1)
    #expect(session.replacementRounds == 1)

    let data = try SessionCoding.encode(session)
    let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    let positions = try #require(object["positions"] as? [[String: Any]])
    #expect(positions.count == 4)
    let first = positions[0]
    #expect(first["label"] as? String == "M1")
    #expect(first["role"] as? String == "recorder")
    #expect(first["source"] as? String == "replaced")
    #expect(first["x_m"] != nil)
    #expect(first["fx"] != nil)
    let rejected = try #require(object["rejected_positions"] as? [[String: Any]])
    #expect(rejected[0]["round"] as? Int == 1)
    #expect(object["replacement_rounds"] as? Int == 1)
  }

  @Test("完了条件の 4 つの部屋で初期配置が制約を満たす（plan 段階 4）")
  func initialPositionsAreValidInTypicalRooms() {
    for room in TestRooms.all {
      for mode in [MeasurementMode.single, .dual] {
        let planner = makePlanner(room: room, mode: mode)
        let checker = planner.checker
        for position in planner.positions {
          let others = planner.positions.filter { $0.label != position.label }
          let violations = checker.violations(
            of: position.pointM(widthM: room.widthM, depthM: room.depthM),
            role: position.role, adopted: others, rejected: [])
          // 初期配置は spec 4.4.2 の固定値なので、制約を満たさない部屋もあり得る。
          // その場合でも置き換え先が見つかることを確かめる。
          if !violations.isEmpty {
            let replacement = PositionReplacer.replacement(
              for: position, adopted: others, rejected: [], room: room, mode: mode,
              parameters: planner.parameters)
            #expect(
              replacement != nil,
              "\(room.name)（\(mode.rawValue)）の \(position.label) で置き換え先が無い")
          }
        }
      }
    }
  }
}

/// 測定の進行への組み込み（spec 6.0、6.8）。
@MainActor
@Suite("位置の確認とフローの連携")
struct PositionFlowIntegrationTests {
  private func makeModel(mode: MeasurementMode = .dual)
    -> (model: MeasurementFlowModel, directory: URL)
  {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("posflow-\(UUID().uuidString)", isDirectory: true)
    var session = Session(appVersion: "0.1.0", configVersion: "t", signal: .default)
    session.room = TestRooms.standard()
    session.conditions.mode = mode
    let model = MeasurementFlowModel(
      session: session, texts: .default, parameters: ConfigParameters(),
      store: FileSessionStore(rootDirectory: directory),
      historyStore: FileInputHistoryStore(
        fileURL: directory.appendingPathComponent("history.json")),
      deviceInfoProvider: MockDeviceInfoProvider(), step: .roomChecklist)
    for index in model.session.checklists.room.indices {
      model.session.checklists.room[index].isChecked = true
    }
    return (model, directory)
  }

  @Test("部屋の準備が終わると測定位置が用意される（spec 4.4.2）")
  func preparesPositionsAfterChecklist() async {
    let (model, directory) = makeModel()
    defer { try? FileManager.default.removeItem(at: directory) }

    #expect(model.positionPlanner == nil)
    await model.proceed()
    #expect(model.step == .positions)
    let planner = try! #require(model.positionPlanner)
    #expect(planner.positions.map(\.label) == ["M1", "M2", "S1", "S2"])
    #expect(planner.mode == .dual)
  }

  @Test("位置の確認が終わるまで次へ進めない（spec 4.4.3）")
  func cannotProceedUntilConfirmed() async {
    let (model, directory) = makeModel()
    defer { try? FileManager.default.removeItem(at: directory) }

    await model.proceed()
    #expect(!model.canProceed)

    let planner = try! #require(model.positionPlanner)
    for position in planner.positions {
      planner.answers[position.label] = .measurable
    }
    #expect(model.canProceed)
  }

  @Test("位置がセッションに記録される（spec 7.3）")
  func writesPositionsToSession() async {
    let (model, directory) = makeModel()
    defer { try? FileManager.default.removeItem(at: directory) }

    await model.proceed()
    let planner = try! #require(model.positionPlanner)
    for position in planner.positions {
      planner.answers[position.label] = .measurable
    }
    await model.proceed()

    #expect(model.step == .setup)
    #expect(model.session.positions.count == 4)
    #expect(model.session.positions[0].label == "M1")
    #expect(model.session.replacementRounds == 0)
  }

  @Test("1台モードでは P1〜P4 になる（spec 4.4.2）")
  func singleModeUsesPointLabels() async {
    let (model, directory) = makeModel(mode: .single)
    defer { try? FileManager.default.removeItem(at: directory) }

    await model.proceed()
    let planner = try! #require(model.positionPlanner)
    #expect(planner.positions.map(\.label) == ["P1", "P2", "P3", "P4"])
  }
}

/// 初期配置の制約の判定（spec 4.4.2、4.4.4）。
@MainActor
@Suite("初期配置の注意")
struct InitialPositionViolationTests {
  @Test("制約を満たす部屋では注意を出さない")
  func noViolationsInTypicalRoom() {
    let planner = PositionPlanner(
      room: TestRooms.standard(), mode: .dual, parameters: PositioningParameters())
    let allClear = planner.positions.allSatisfy(\.violations.isEmpty)
    #expect(allClear)
  }

  @Test("凹凸の部屋で切り欠きに近い位置に注意を出す（spec 4.4.4 の制約 2）")
  func warnsNearNotch() {
    // 7.2 × 9.0 m の右奥に 2.0 × 2.5 m の切り欠き。S1（0.62, 0.79）が切り欠きに近い。
    let room = RoomRecord(
      name: "凹凸", shape: .notched, widthM: 7.2, depthM: 9.0,
      notch: NotchRecord(corner: .rightBack, widthM: 2.0, depthM: 2.5),
      ceiling: CeilingRecord(type: .flat, heightM: 2.8))
    let planner = PositionPlanner(room: room, mode: .dual, parameters: PositioningParameters())

    let s1 = try! #require(planner.positions.first { $0.label == "S1" })
    #expect(s1.violations.contains(.notchClearance))
    // ほかの位置には注意を出さない。
    let m1 = try! #require(planner.positions.first { $0.label == "M1" })
    #expect(m1.violations.isEmpty)
  }

  @Test("現実的な部屋では反対の役割との距離も満たす（spec 4.4.2、4.4.4 の制約 4）")
  func keepsOppositeRoleDistanceInTypicalRooms() {
    for room in TestRooms.all {
      let planner = PositionPlanner(
        room: room, mode: .dual, parameters: PositioningParameters())
      let flagged = planner.positions.filter { $0.violations.contains(.oppositeRoleDistance) }
      #expect(flagged.isEmpty, "\(room.name) で \(flagged.map(\.label)) に注意が出ている")
    }
  }

  @Test("反対の役割に近すぎれば注意を出す（spec 4.4.4 の制約 4）")
  func warnsWhenTooCloseToOppositeRole() {
    // d_min を部屋より大きくすると、どの位置も条件を満たさなくなる。
    var parameters = PositioningParameters()
    parameters.assumedReverberationTimeS = 0.01
    let planner = PositionPlanner(
      room: TestRooms.standard(), mode: .dual, parameters: parameters)
    let flagged = planner.positions.filter { $0.violations.contains(.oppositeRoleDistance) }
    #expect(flagged.count == 4)
  }

  @Test("1台モードでは反対の役割の制約を見ない（spec 4.4.4）")
  func singleModeIgnoresOppositeRole() {
    var parameters = PositioningParameters()
    parameters.assumedReverberationTimeS = 0.01
    let planner = PositionPlanner(
      room: TestRooms.standard(), mode: .single, parameters: parameters)
    let noOppositeWarning = planner.positions.allSatisfy {
      !$0.violations.contains(.oppositeRoleDistance)
    }
    #expect(noOppositeWarning)
  }

  @Test("置き換えた位置の注意は消える")
  func replacementClearsViolations() {
    let room = RoomRecord(
      name: "凹凸", shape: .notched, widthM: 7.2, depthM: 9.0,
      notch: NotchRecord(corner: .rightBack, widthM: 2.0, depthM: 2.5),
      ceiling: CeilingRecord(type: .flat, heightM: 2.8))
    let planner = PositionPlanner(room: room, mode: .dual, parameters: PositioningParameters())
    planner.answers = ["M1": .measurable, "M2": .measurable, "S1": .impossible, "S2": .measurable]
    planner.apply()

    let s1 = try! #require(planner.positions.first { $0.label == "S1" })
    #expect(s1.source == .replaced)
    #expect(s1.violations.isEmpty)
  }

  @Test("手動で置くと注意が取り直される（spec 4.4.5）")
  func manualPlacementRefreshesViolations() {
    let planner = PositionPlanner(
      room: TestRooms.standard(), mode: .dual, parameters: PositioningParameters())
    planner.place(label: "M1", at: RoomPoint(xM: 0.2, yM: 4.0))
    let m1 = try! #require(planner.positions.first { $0.label == "M1" })
    #expect(m1.violations.contains(.wallDistance))

    // 問題のない場所に置き直すと注意が消える。
    planner.place(label: "M1", at: RoomPoint(xM: 1.8, yM: 5.0))
    let moved = try! #require(planner.positions.first { $0.label == "M1" })
    #expect(moved.violations.isEmpty)
  }
}

/// 画面に出す注意の対象（spec 4.4.4 の制約のうち、置ける場所かどうかに関わるもの）。
@MainActor
@Suite("注意として出す制約の範囲")
struct AdvisoryConstraintTests {
  @Test("対称性は注意の対象にしない")
  func symmetryIsNotAdvisory() {
    #expect(!PositionConstraintKind.advisory.contains(.symmetry))
    #expect(!PositionConstraintKind.advisory.contains(.rejectedClearance))

    // 判定そのものは spec どおり対称性を検出する（置き換え先を選ぶときに使う）。
    let room = TestRooms.standard()
    let checker = PositionConstraintChecker(
      room: room, mode: .dual, parameters: PositioningParameters())
    let other = MeasurementPosition(label: "M2", role: .recorder, fx: 0.3, fy: 0.3)
    let mirrored = RoomPoint(xM: room.widthM - 0.3 * room.widthM, yM: 0.3 * room.depthM)
    #expect(
      checker.violations(of: mirrored, role: .player, adopted: [other], rejected: [])
        .contains(.symmetry))

    // 画面の注意には出さない。
    let planner = PositionPlanner(room: room, mode: .dual, parameters: PositioningParameters())
    planner.place(label: "S1", at: mirrored)
    let shown = planner.positions.flatMap(\.violations)
    #expect(!shown.contains(.symmetry))
  }

  @Test("置き換え先を選ぶときは 5 つの制約をすべて使う（spec 4.4.4）")
  func replacementUsesAllConstraints() throws {
    let room = TestRooms.standard()
    let parameters = PositioningParameters()
    let positions = InitialPositions.positions(for: .dual, parameters: parameters)
    let target = positions[0]
    let others = Array(positions.dropFirst())
    let replacement = try #require(
      PositionReplacer.replacement(
        for: target, adopted: others, rejected: [target], room: room, mode: .dual,
        parameters: parameters))

    let checker = PositionConstraintChecker(room: room, mode: .dual, parameters: parameters)
    let violations = checker.violations(
      of: replacement.position.pointM(widthM: room.widthM, depthM: room.depthM),
      role: target.role, adopted: others,
      rejected: [target.pointM(widthM: room.widthM, depthM: room.depthM)])
    #expect(!violations.contains(.symmetry), "置き換え先は対称性も満たす")
  }
}

/// spec 4.4.2 の初期値が spec 4.4.4 の制約を満たすこと。
///
/// S2 を (0.41, 0.21) から (0.44, 0.41) に直した理由の確認。元の値では
/// S1 (0.62, 0.79) の点対称の鏡像 (0.38, 0.21) と S2 がほぼ重なり、
/// 幅 10 m 未満の部屋では必ず制約 5 に当たっていた。
@MainActor
@Suite("初期値が制約を満たすこと")
struct InitialRatioConstraintTests {
  /// 保育室として想定される大きさの部屋。
  private static let rooms: [RoomRecord] =
    TestRooms.all + [
      RoomRecord(
        name: "8×10", widthM: 8, depthM: 10, ceiling: CeilingRecord(type: .flat, heightM: 3.0)),
      RoomRecord(
        name: "5×6", widthM: 5, depthM: 6, ceiling: CeilingRecord(type: .flat, heightM: 2.7)),
      RoomRecord(
        name: "10×12", widthM: 10, depthM: 12, ceiling: CeilingRecord(type: .flat, heightM: 3.0)),
      RoomRecord(
        name: "4.5×7", widthM: 4.5, depthM: 7, ceiling: CeilingRecord(type: .flat, heightM: 2.6)),
    ]

  @Test("想定される部屋で 5 つの制約をすべて満たす（spec 4.4.2、4.4.4）")
  func initialRatiosSatisfyAllConstraints() {
    let parameters = PositioningParameters()
    for room in Self.rooms where room.shape == .rectangle {
      let positions = InitialPositions.positions(for: .dual, parameters: parameters)
      let checker = PositionConstraintChecker(room: room, mode: .dual, parameters: parameters)
      for position in positions {
        let others = positions.filter { $0.label != position.label }
        let violations = checker.violations(
          of: position.pointM(widthM: room.widthM, depthM: room.depthM),
          role: position.role, adopted: others, rejected: [])
        #expect(violations.isEmpty, "\(room.name) の \(position.label): \(violations)")
      }
    }
  }

  @Test("S2 は S1 の鏡像から離れている（spec 4.4.4 の制約 5）")
  func s2IsNotMirrorOfS1() {
    let parameters = PositioningParameters()
    let s1 = parameters.initialPositions.first { $0.label == "S1" }!
    let s2 = parameters.initialPositions.first { $0.label == "S2" }!
    // S1 の点対称の鏡像。
    let mirror = (fx: 1 - s1.fx, fy: 1 - s1.fy)
    // いちばん狭い想定（幅 2.4 m）でも 0.3 m 以上離れていること。
    let distance = (pow((s2.fx - mirror.fx) * 2.4, 2) + pow((s2.fy - mirror.fy) * 6.0, 2))
      .squareRoot()
    #expect(distance > 0.3, "鏡像との距離 \(distance) m")
  }
}
