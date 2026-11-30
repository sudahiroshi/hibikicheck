import AcousticsCore
import SwiftUI

/// 6.10 測定（spec 4.6）。
///
/// 位置ごとに設置を案内し、カウントダウンののち測定する。
/// 解析と品質チェックのあと、雑音の有無を尋ねて再測定を選べるようにする。
struct MeasurementScreen: View {
  /// 測定の進行。
  @Bindable var runner: MeasurementRunner
  /// 設置の案内に使うパラメータ。
  let mountingParameters: MountingParameters
  /// 位置の案内。
  let guidance: (MeasurementPosition) -> PositionGuidance
  /// 結果に添える注記（spec 5.6）。
  let resultDisclaimer: String

  var body: some View {
    Form {
      if let target = runner.currentTarget {
        Section {
          Text(target.movementText(from: runner.previousTarget))
            .font(.callout)
            .fontWeight(.medium)
          Text(MountingGuidance.orientation)
            .font(.footnote)
            .foregroundStyle(.secondary)
        } header: {
          Text(
            "\(target.label)（\(runner.currentIndex + 1) / \(runner.targets.count) か所目）")
        }

        ForEach([target.recorder, target.player].compactMap { $0 }) { position in
          Section {
            Text(guidance(position).text).font(.callout)
            MountingFormView(
              label: position.label, role: position.role,
              mounting: mountingBinding(for: position.label),
              parameters: mountingParameters, isEditable: !runner.isBusy)
          } header: {
            Text(positionHeader(position))
          }
        }
      }

      Section {
        statusRow
        if runner.isBusy {
          Button("中止", role: .destructive) { runner.cancel() }
        } else if runner.lastTake == nil {
          Button("測定を開始する") { runner.startTake() }
        }
      }

      if let take = runner.lastTake {
        Section("測定の結果") {
          LabeledContent(
            "品質チェック", value: Self.verdictText(take.analysis.quality.verdict))
          ForEach(Self.qualityNotes(take.analysis.quality), id: \.self) { note in
            Text(note).font(.footnote).foregroundStyle(.orange)
          }
          ForEach(take.analysis.bands, id: \.band) { band in
            if band.isExcited {
              LabeledContent(band.band.key + " Hz") {
                Text(band.value(of: .t20).map { String(format: "T20 %.2f s", $0) } ?? "—")
                  .monospacedDigit()
              }
            }
          }
          Text(resultDisclaimer).font(.footnote).foregroundStyle(.secondary)
        }

        Section {
          Picker("雑音がありましたか", selection: noiseBinding) {
            Text("選んでください").tag(Bool?.none)
            Text("いいえ").tag(Bool?.some(false))
            Text("はい").tag(Bool?.some(true))
          }
          .pickerStyle(.inline)
          .labelsHidden()
        } header: {
          Text("測定中に目立った雑音（話し声、物音、外の音など）がありましたか？")
        }

        if runner.userReportedNoise != nil {
          Section {
            if runner.shouldSuggestRetake {
              Text("もう一度測ることをお勧めします。前の測定も残ります。")
                .font(.footnote)
                .foregroundStyle(.orange)
            }
            Button("もう一度測る") { runner.retake() }
            Button(isLastPosition ? "測定を終える" : "次の位置へ進む") { runner.acceptTake() }
              .buttonStyle(.borderedProminent)
          }
        }

        #if DEV_TOOLS
          Section("検証データ（spec 15.2）") {
            Button("ZIP を書き出す") { runner.exportVerificationData() }
            if let url = runner.exportedArchive {
              ShareLink(item: url) {
                Label("共有する（\(url.lastPathComponent)）", systemImage: "square.and.arrow.up")
              }
            }
            if let error = runner.exportError {
              Text(error).font(.footnote).foregroundStyle(.red)
            }
          }
        #endif
      }

      if case .failed(let message) = runner.stage {
        Section {
          Text(message).foregroundStyle(.red)
          Button("もう一度測る") { runner.startTake() }
        }
      }
    }
  }

  private var isLastPosition: Bool {
    runner.currentIndex + 1 >= runner.targets.count
  }

  /// 位置ごとの見出し（2台モードはどちらの端末かが分かるようにする）。
  private func positionHeader(_ position: MeasurementPosition) -> String {
    guard runner.mode == .dual else { return "\(position.label) の設置" }
    let role = position.role == .player ? "再生側" : "録音側"
    return "\(role)（\(position.label)）の設置"
  }

  @ViewBuilder
  private var statusRow: some View {
    switch runner.stage {
    case .countdown(let remaining):
      VStack(alignment: .leading, spacing: 4) {
        Text("\(remaining)")
          .font(.system(size: 48, weight: .semibold, design: .rounded))
          .monospacedDigit()
        Text(countdownGuidance)
          .font(.footnote)
          .foregroundStyle(.secondary)
      }
    case .measuring:
      ProgressView("測定中（動かず、話さないでください）")
    case .analyzing:
      ProgressView("解析中…")
    case .preparing:
      ProgressView("準備中…")
    case .takeFinished:
      Label("測定が終わりました", systemImage: "checkmark.circle").foregroundStyle(.green)
    case .finished:
      Label("すべての位置が終わりました", systemImage: "checkmark.circle").foregroundStyle(.green)
    default:
      Text("準備ができたら「測定を開始する」を押してください。")
        .font(.footnote)
        .foregroundStyle(.secondary)
    }
  }

  /// カウントダウン中の案内（spec 4.6 の 2）。
  private var countdownGuidance: String {
    let method = runner.currentPosition.flatMap { runner.mountings[$0.label]?.method }
    return method == .handheld
      ? "動かず、静かにしてください。" : "入口側の壁際へ移動し、静かにしてください。"
  }

  private func mountingBinding(for label: String) -> Binding<MountingRecord> {
    Binding(
      get: { runner.mountings[label] ?? MountingRecord(method: .tripod) },
      set: { runner.mountings[label] = $0 })
  }

  private var noiseBinding: Binding<Bool?> {
    Binding(
      get: { runner.userReportedNoise },
      set: { value in
        guard let value else { return }
        runner.setUserReportedNoise(value)
      })
  }

  static func verdictText(_ verdict: QualityCheckResult.Verdict) -> String {
    switch verdict {
    case .pass: "合格"
    case .warn: "注意"
    case .fail: "不合格"
    }
  }

  /// 注意・不合格の理由（spec 5.5）。
  static func qualityNotes(_ result: QualityCheckResult) -> [String] {
    var notes: [String] = []
    if result.clipping { notes.append("録音に音割れがあります。") }
    if !result.insufficientDecayBands.isEmpty {
      notes.append("部屋が静かでないか、音が小さすぎます（減衰の幅が足りません）。")
    }
    if !result.excessiveVariationBands.isEmpty {
      notes.append("3 回の測定のばらつきが大きいです。")
    }
    if result.impulsiveNoise { notes.append("測定中に物音が入った可能性があります。") }
    return notes
  }
}
