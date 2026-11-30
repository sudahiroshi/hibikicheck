import AcousticsCore
import SwiftUI

/// 6.9 設置と音量テスト、暗騒音（spec 4.5、4.7、4.8）。
struct SetupScreen: View {
  /// 測定の進行。
  @Bindable var runner: MeasurementRunner
  /// 設置の案内に使うパラメータ。
  let mountingParameters: MountingParameters
  /// 位置の案内。
  let guidance: (MeasurementPosition) -> PositionGuidance

  var body: some View {
    Form {
      if let target = runner.targets.first {
        ForEach([target.recorder, target.player].compactMap { $0 }) { position in
          Section {
            Text(guidance(position).text).font(.callout)
            Text(MountingGuidance.orientation)
              .font(.footnote)
              .foregroundStyle(.secondary)
            MountingFormView(
              label: position.label, role: position.role,
              mounting: mountingBinding(for: position.label),
              parameters: mountingParameters, isEditable: !runner.isBusy)
          } header: {
            Text(header(for: position))
          }
        }
      }

      Section {
        if let volumeTest = runner.volumeTest {
          LabeledContent(
            "決まった音量", value: String(format: "%.0f dBFS", volumeTest.amplitudeDbfs))
          LabeledContent(
            "本体の音量", value: String(format: "%.0f%%", volumeTest.systemVolume * 100))
          ForEach(volumeTest.advice, id: \.self) { advice in
            Label(advice.message, systemImage: "exclamationmark.triangle")
              .font(.footnote)
              .foregroundStyle(.orange)
          }
        }
        Button(runner.volumeTest == nil ? "音量テストを行う" : "もう一度テストする") {
          runner.runVolumeTest()
        }
        .disabled(runner.isBusy)
      } header: {
        Text("音量テスト")
      } footer: {
        Text("短い音を 1 回鳴らして、録音の大きさを確かめます。本体の音量は最大にしてください。")
      }

      Section {
        if let noise = runner.noise {
          LabeledContent("暗騒音", value: String(format: "%.1f dBFS", noise.levelDbfs))
        }
        Button(runner.noise == nil ? "暗騒音を測る（30 秒）" : "もう一度測る") {
          runner.recordBackgroundNoise()
        }
        .disabled(runner.isBusy || runner.volumeTest == nil)
      } header: {
        Text("部屋の静かさ")
      } footer: {
        Text("測っている間は、話さず動かないでください。")
      }

      if runner.isBusy {
        Section {
          statusRow
          Button("中止", role: .destructive) { runner.cancel() }
        }
      }

      if case .failed(let message) = runner.stage {
        Section { Text(message).foregroundStyle(.red) }
      }
    }
  }

  @ViewBuilder
  private var statusRow: some View {
    switch runner.stage {
    case .preparing: ProgressView("準備中…")
    case .volumeTesting: ProgressView("音量テスト中…")
    case .recordingNoise: ProgressView("暗騒音を測っています（話さず動かないでください）")
    default: EmptyView()
    }
  }

  /// 位置ごとの見出し（2台モードはどちらの端末かが分かるようにする）。
  private func header(for position: MeasurementPosition) -> String {
    guard runner.mode == .dual else { return "最初の位置（\(position.label)）に置く" }
    let role = position.role == .player ? "再生側" : "録音側"
    return "\(role)を \(position.label) に置く"
  }

  private func mountingBinding(for label: String) -> Binding<MountingRecord> {
    Binding(
      get: { runner.mountings[label] ?? MountingRecord(method: .tripod) },
      set: { runner.mountings[label] = $0 })
  }
}
