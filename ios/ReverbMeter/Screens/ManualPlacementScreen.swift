import SwiftUI

/// 手動配置（spec 4.4.5）。
///
/// 見取り図をタップして位置を指定する。壁ぎわ・中心線・切り欠きは色付けして示す。
/// 制約を満たさない位置でも確定できるが、満たさない制約を記録する。
struct ManualPlacementScreen: View {
  /// 位置の進行。
  @Bindable var planner: PositionPlanner

  @Environment(\.dismiss) private var dismiss
  @State private var selectedLabel: String = ""
  @State private var candidate: RoomPoint?

  var body: some View {
    Form {
      Section {
        Picker("動かす場所", selection: $selectedLabel) {
          ForEach(planner.positions) { position in
            Text("\(position.label)（\(position.role.label)）").tag(position.label)
          }
        }
      }

      Section {
        FloorPlanView(
          room: planner.room,
          positions: previewPositions,
          highlightedLabel: selectedLabel,
          forbiddenZones: ForbiddenZones(
            wallMarginM: planner.checker.wallMarginM,
            centerBandFraction: planner.parameters.centerBandFraction),
          onTap: { candidate = $0 }
        )
        .frame(height: 260)
        .listRowInsets(EdgeInsets())
      } header: {
        Text("見取り図")
      } footer: {
        Text("赤い帯は、測定に向かない場所です（壁ぎわ、部屋の中心線）。オレンジは出っ張りです。")
      }

      if let candidate {
        Section {
          Text(guidanceText(for: candidate)).font(.callout)
          let violations = planner.violations(at: candidate, for: selectedLabel)
          if violations.isEmpty {
            Label("ここに置けます。", systemImage: "checkmark.circle")
              .foregroundStyle(.green)
              .font(.footnote)
          } else {
            ForEach(violations, id: \.self) { violation in
              Label(violation.label, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.orange)
                .font(.footnote)
            }
            Text("この場所でも確定できますが、測定の精度が落ちることがあります。")
              .font(.footnote)
              .foregroundStyle(.secondary)
          }
          Button("この場所にする") {
            planner.place(label: selectedLabel, at: candidate)
            self.candidate = nil
          }
        } header: {
          Text("選んだ場所")
        }
      }
    }
    .navigationTitle("自分で位置を決める")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .confirmationAction) {
        Button("閉じる") { dismiss() }
      }
    }
    .onAppear {
      if selectedLabel.isEmpty { selectedLabel = planner.positions.first?.label ?? "" }
    }
  }

  /// タップした場所を仮に反映した位置の一覧。
  private var previewPositions: [MeasurementPosition] {
    guard let candidate else { return planner.positions }
    return planner.positions.map { position in
      guard position.label == selectedLabel else { return position }
      var moved = position
      moved.fx = min(max(candidate.xM / max(planner.room.widthM, 0.001), 0), 1)
      moved.fy = min(max(candidate.yM / max(planner.room.depthM, 0.001), 0), 1)
      return moved
    }
  }

  private func guidanceText(for point: RoomPoint) -> String {
    var position =
      planner.positions.first { $0.label == selectedLabel }
      ?? MeasurementPosition(label: selectedLabel, role: .recorder, fx: 0, fy: 0)
    position.fx = point.xM / max(planner.room.widthM, 0.001)
    position.fy = point.yM / max(planner.room.depthM, 0.001)
    return planner.guidance(for: position).text
  }
}
