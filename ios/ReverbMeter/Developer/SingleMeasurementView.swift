#if DEV_TOOLS

  import AcousticsCore
  import SwiftUI

  /// 単発測定の画面（spec 15.2）。
  ///
  /// 1台モードで 1 テイクを測定し、残響時間・品質チェック・方法比較を表示する。
  /// ファイル入力モード（spec 15.4）でも同じ画面を使う。
  struct SingleMeasurementView: View {
    @State var viewModel: SingleMeasurementViewModel

    var body: some View {
      Form {
        Section("測定") {
          Picker("設置方法", selection: $viewModel.mounting) {
            Text("三脚").tag(MountingMethod.tripod)
            Text("椅子や机の上").tag(MountingMethod.furniture)
            Text("手持ち").tag(MountingMethod.handheld)
          }
          .disabled(isRunning)

          statusRow

          if isRunning {
            Button("中止", role: .destructive) { viewModel.cancel() }
          } else {
            Button(viewModel.record == nil ? "開始" : "もう一度測定") { viewModel.start() }
          }
        }

        if case .failed(let message) = viewModel.state {
          Section {
            Text(message).foregroundStyle(.red)
          }
        }

        if let record = viewModel.record {
          TakeResultView(
            record: record, systemVolume: viewModel.systemVolume,
            deviceInformation: viewModel.deviceInformation)

          Section("検証データ（spec 15.3）") {
            Button("ZIP を書き出す") { viewModel.exportVerificationData() }
            if let url = viewModel.exportedArchive {
              ShareLink(item: url) {
                Label("共有する（\(url.lastPathComponent)）", systemImage: "square.and.arrow.up")
              }
            }
            if let error = viewModel.exportError {
              Text(error).foregroundStyle(.red).font(.footnote)
            }
          }
        }
      }
      .navigationTitle(viewModel.title)
      .navigationBarTitleDisplayMode(.inline)
      // 画面を離れたら測定を止める（録音を続けたままにしない）。
      .onDisappear { viewModel.cancel() }
    }

    private var isRunning: Bool {
      switch viewModel.state {
      case .preparing, .countdown, .measuring, .analyzing: true
      case .idle, .finished, .failed: false
      }
    }

    @ViewBuilder
    private var statusRow: some View {
      switch viewModel.state {
      case .idle:
        Text("「開始」を押すと測定を始めます。")
          .font(.footnote)
          .foregroundStyle(.secondary)
      case .preparing:
        ProgressView("準備中…")
      case .countdown(let remaining):
        VStack(alignment: .leading, spacing: 4) {
          Text("\(remaining)")
            .font(.system(size: 48, weight: .semibold, design: .rounded))
            .monospacedDigit()
          Text("入口側の壁際へ移動し、静かにしてください。")
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
      case .measuring:
        ProgressView("測定中（動かず、話さないでください）")
      case .analyzing:
        ProgressView("解析中…")
      case .finished:
        Label("完了", systemImage: "checkmark.circle")
          .foregroundStyle(.green)
      case .failed:
        Label("中止", systemImage: "xmark.circle")
          .foregroundStyle(.red)
      }
    }
  }

#endif
