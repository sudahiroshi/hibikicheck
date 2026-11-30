import SwiftUI

/// 測定の画面をまとめる入れ物（spec 6.0）。
///
/// 上に進行状況と見出し、下に「戻る」「次へ」を置き、間に各画面を表示する。
struct MeasurementFlowView: View {
  @State var model: MeasurementFlowModel
  /// 最後まで進んだとき、または中断したときに呼ぶ。
  let onExit: () -> Void

  var body: some View {
    VStack(spacing: 0) {
      header
      Divider()
      currentScreen
      Divider()
      footer
    }
    .task { await model.load() }
    .onChange(of: model.isFinished) { _, finished in
      if finished { onExit() }
    }
  }

  private var header: some View {
    VStack(spacing: 4) {
      HStack {
        Text(model.step.progressText)
          .font(.footnote)
          .monospacedDigit()
          .foregroundStyle(.secondary)
        Spacer()
        if model.isPractice {
          Text("練習モード")
            .font(.footnote.bold())
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(Color.orange.opacity(0.2), in: Capsule())
        }
        Button("中断") { onExit() }
          .font(.footnote)
      }
      Text(model.step.title)
        .font(.title3.bold())
        .frame(maxWidth: .infinity, alignment: .leading)
      ProgressView(value: Double(model.step.rawValue), total: Double(FlowStep.total))
    }
    .padding(.horizontal)
    .padding(.vertical, 8)
  }

  @ViewBuilder
  private var currentScreen: some View {
    switch model.step {
    case .overview: OverviewScreen(model: model)
    case .consent: ConsentScreen(model: model)
    case .facility: FacilityScreen(model: model)
    case .room: RoomScreen(model: model)
    case .conditions: ConditionsScreen(model: model)
    case .phoneChecklist:
      ChecklistScreen(
        model: model, items: $model.session.checklists.phone,
        note: model.isBatteryLow ? "充電が 20% を切っています。充電してから測定してください。" : nil)
    case .roomChecklist:
      ChecklistScreen(model: model, items: $model.session.checklists.room, note: nil)
    case .positions:
      if let planner = model.positionPlanner {
        PositionsScreen(planner: planner)
      } else {
        ProgressView()
      }
    default:
      PlaceholderScreen(step: model.step)
    }
  }

  private var footer: some View {
    VStack(spacing: 8) {
      if let saveError = model.saveError {
        Text(saveError).font(.footnote).foregroundStyle(.red)
      }
      HStack {
        Button("戻る") { model.goBack() }
          .buttonStyle(.bordered)
          .disabled(!model.canGoBack)
        Spacer()
        Button("次へ") { Task { await model.proceed() } }
          .buttonStyle(.borderedProminent)
          .disabled(!model.canProceed)
      }
    }
    .padding()
  }
}

/// まだ作っていない画面（段階 4・5 で置き換える）。
struct PlaceholderScreen: View {
  /// 対象の画面。
  let step: FlowStep

  var body: some View {
    ContentUnavailableView {
      Label(step.title, systemImage: "hammer")
    } description: {
      Text("この画面は\(step.plannedStage)で作ります。")
    }
  }
}
