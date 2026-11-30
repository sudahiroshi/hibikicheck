import SwiftUI

/// 6.8 位置の確認（spec 4.4.3）。
///
/// 見取り図に 4 つの位置を示し、それぞれについて 3 択で答えてもらう。
/// 「測定できない」位置だけを置き換えて再提示する。
struct PositionsScreen: View {
  /// 位置の進行。
  @Bindable var planner: PositionPlanner

  @State private var isPlacingManually = false

  var body: some View {
    Form {
      Section {
        FloorPlanView(room: planner.room, positions: planner.positions)
          .frame(height: 220)
          .listRowInsets(EdgeInsets())
      } footer: {
        Text(
          planner.mode == .dual
            ? "青が録音側（M1・M2）、紫が再生側（S1・S2）です。"
            : "P1 から順に測定します。")
      }

      ForEach(planner.positions) { position in
        Section {
          Text(planner.guidance(for: position).text)
            .font(.callout)
          if !position.violations.isEmpty {
            // 初期配置は部屋の形によらない固定の比率なので、凹凸や狭い部屋では
            // 条件を満たさないことがある（spec 4.4.2、4.4.4）。進行は止めない。
            ForEach(position.violations, id: \.self) { violation in
              Label(violation.label, systemImage: "exclamationmark.triangle")
                .font(.footnote)
                .foregroundStyle(.orange)
            }
            Text("この場所でも測定できますが、置ける場所がほかにあれば「測定できない」を選んでください。")
              .font(.caption)
              .foregroundStyle(.secondary)
          }
          if !position.relaxedConstraints.isEmpty {
            Label(
              "条件を緩めて選んだ場所です（"
                + position.relaxedConstraints.map(\.label)
                .joined(separator: "、") + "）。",
              systemImage: "info.circle"
            )
            .font(.caption)
            .foregroundStyle(.secondary)
          }
          Picker("この場所は", selection: answerBinding(for: position)) {
            Text("選んでください").tag(PositionPlanner.Answer?.none)
            ForEach(PositionPlanner.Answer.allCases, id: \.self) { answer in
              Text(answer.label).tag(PositionPlanner.Answer?.some(answer))
            }
          }
          .pickerStyle(.inline)
          .labelsHidden()
        } header: {
          HStack {
            Text("\(position.label)（\(position.role.label)）")
            if position.source == .replaced {
              Text("置き換え済み").font(.caption).foregroundStyle(.secondary)
            }
            if position.source == .manual {
              Text("手動で配置").font(.caption).foregroundStyle(.secondary)
            }
          }
        }
      }

      if planner.hasImpossible {
        Section {
          Button("測定できない場所を置き換える") { planner.apply() }
        } footer: {
          Text("「測定できない」と答えた場所だけを別の場所に置き換えます。ほかの場所は変わりません。")
        }
      }

      if planner.requiresManualPlacement {
        Section {
          if let reason = planner.manualPlacementReason {
            Text(reason).font(.footnote).foregroundStyle(.orange)
          }
          Button("見取り図をタップして自分で決める") { isPlacingManually = true }
        } header: {
          Text("自動で決められませんでした")
        }
      } else {
        Section {
          Button("見取り図をタップして自分で決める") { isPlacingManually = true }
            .font(.footnote)
        }
      }
    }
    .sheet(isPresented: $isPlacingManually) {
      NavigationStack {
        ManualPlacementScreen(planner: planner)
      }
    }
  }

  private func answerBinding(for position: MeasurementPosition) -> Binding<PositionPlanner.Answer?>
  {
    Binding(
      get: { planner.answers[position.label] },
      set: { planner.answers[position.label] = $0 })
  }
}
