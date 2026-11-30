import SwiftUI

/// 測定の画面をまとめる入れ物（spec 6.0）。
///
/// 上に進行状況と見出し、下に「戻る」「次へ」を置き、間に各画面を表示する。
struct MeasurementFlowView: View {
  @State var model: MeasurementFlowModel
  /// 最後まで進んだとき、または中断したときに呼ぶ。
  let onExit: () -> Void
  /// 「続けて別の部屋を測定する」を選んだときに呼ぶ（spec 6.13）。
  let onMeasureAnotherRoom: () -> Void

  @State private var isReconnectingPeer = false

  var body: some View {
    VStack(spacing: 0) {
      header
      Divider()
      if showsPeerWarning { peerWarning }
      currentScreen
      Divider()
      footer
    }
    .task { await model.load() }
    .onChange(of: model.isFinished) { _, finished in
      if finished { onExit() }
    }
    .sheet(isPresented: $isReconnectingPeer) {
      PeerConnectView(model: model) { isReconnectingPeer = false }
    }
  }

  /// 2台モードで接続が切れていることを知らせるか（spec 4.9）。
  private var showsPeerWarning: Bool {
    model.session.conditions.mode == .dual && !model.isPeerConnected
      && [.setup, .measurement].contains(model.step)
  }

  /// 接続が切れたときの案内。つなぎ直してから測り直す（spec 4.9）。
  private var peerWarning: some View {
    HStack {
      Label("2台目とつながっていません", systemImage: "wifi.slash")
        .font(.footnote)
        .foregroundStyle(.orange)
      Spacer()
      Button("つなぎ直す") { isReconnectingPeer = true }
        .font(.footnote)
    }
    .padding(.horizontal)
    .padding(.vertical, 8)
    .background(Color.orange.opacity(0.12))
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
    case .setup:
      if let runner = model.measurementRunner {
        SetupScreen(
          runner: runner, mountingParameters: model.parameters.mounting,
          guidance: model.guidance(for:))
      } else {
        ProgressView()
      }
    case .measurement:
      if let runner = model.measurementRunner {
        MeasurementScreen(
          runner: runner, mountingParameters: model.parameters.mounting,
          guidance: model.guidance(for:), resultDisclaimer: model.texts.resultDisclaimer)
      } else {
        ProgressView()
      }
    case .postCheck:
      PostCheckScreen(model: model)
    case .results:
      // 結果は測定を終えた時点でセッションに書き込まれる（spec 6.12）。
      // 途中再開した場合も保存済みの値をそのまま出せる。
      ResultsScreen(
        summary: model.session.summary ?? SummaryRecord(),
        disclaimer: model.texts.resultDisclaimer,
        adoptedTakeCount: model.session.takes.filter(\.adopted).count)
    case .upload:
      UploadScreen(
        model: model, onMeasureAnotherRoom: onMeasureAnotherRoom, onFinish: onExit)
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
        if model.step != .upload {
          Button("次へ") { Task { await model.proceed() } }
            .buttonStyle(.borderedProminent)
            .disabled(!model.canProceed)
        }
      }
    }
    .padding()
  }
}
