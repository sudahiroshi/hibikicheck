#if DEV_TOOLS

  import AcousticsCore
  import SwiftUI

  /// 1テイクの結果を表示する（spec 5.5、5.6、15.5）。
  struct TakeResultView: View {
    let record: TakeRecord
    let systemVolume: Float?
    let deviceInformation: DeviceInformation?

    var body: some View {
      Section("品質チェック（spec 5.5）") {
        LabeledContent("判定", value: Self.verdictText(record.analysis.quality.verdict))
        ForEach(Self.qualityNotes(record.analysis.quality), id: \.self) { note in
          Text(note)
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
      }

      Section("残響時間（端末での参考値）") {
        ForEach(record.analysis.bands, id: \.band) { band in
          LabeledContent(band.band.key + " Hz") {
            if band.isExcited {
              Text(Self.metricsText(band))
                .monospacedDigit()
            } else {
              Text("—（励振帯域外）")
                .foregroundStyle(.secondary)
            }
          }
        }
        Text("この値は端末で計算した参考値です。正式な値は研究者が解析します。")
          .font(.footnote)
          .foregroundStyle(.secondary)
      }

      if let comparison = record.analysis.verification?.methodComparison {
        Section("方法 1 と方法 2 の比較（spec 15.5）") {
          ForEach(comparison.differencePct.keys.sorted(), id: \.self) { band in
            LabeledContent(band.key + " Hz") {
              Text(Self.differenceText(comparison.differencePct[band]?[.t20]))
                .monospacedDigit()
                .foregroundStyle(Self.exceeds(comparison, band: band) ? .red : .primary)
            }
          }
          LabeledContent(
            "波形の差", value: String(format: "%.1f dB", comparison.waveformDifferenceDb))
          if comparison.exceedsTolerance {
            Text("T20 の差が許容値（\(String(format: "%.1f", comparison.tolerancePct))%）を超えています。")
              .font(.footnote)
              .foregroundStyle(.red)
          }
        }
      }

      Section("測定の条件") {
        LabeledContent("モード", value: record.analysis.mode.rawValue)
        LabeledContent("設置方法", value: record.analysis.mounting.rawValue)
        LabeledContent(
          "直接音の除去",
          value: record.analysis.directRemovalMs.map { String(format: "%.1f ms", $0) } ?? "なし")
        LabeledContent("入力", value: record.device.inputDataSource ?? "不明")
        LabeledContent("指向特性", value: record.device.polarPattern ?? "不明")
        LabeledContent("サンプリング周波数", value: "\(Int(record.device.sampleRateHz)) Hz")
        LabeledContent(
          "録音長",
          value: String(
            format: "%.1f s", Double(record.recording.samples.count) / record.device.sampleRateHz))
        if let systemVolume {
          LabeledContent("システム音量", value: String(format: "%.0f%%", systemVolume * 100))
        }
        if let deviceInformation {
          LabeledContent("機種", value: deviceInformation.model)
          LabeledContent("iOS", value: deviceInformation.systemVersion)
          if let battery = deviceInformation.batteryLevel {
            LabeledContent("電池", value: String(format: "%.0f%%", battery * 100))
          }
        }
      }
    }

    // MARK: - 表示用の文面

    static func verdictText(_ verdict: QualityCheckResult.Verdict) -> String {
      switch verdict {
      case .pass: "合格"
      case .warn: "注意"
      case .fail: "不合格"
      }
    }

    /// 注意・不合格の理由。
    static func qualityNotes(_ result: QualityCheckResult) -> [String] {
      var notes: [String] = []
      if result.clipping { notes.append("録音に音割れがあります。") }
      if !result.insufficientDecayBands.isEmpty {
        let bands = result.insufficientDecayBands.map(\.key).joined(separator: ", ")
        notes.append("減衰レンジが足りません（\(bands) Hz）。")
      }
      if !result.excessiveVariationBands.isEmpty {
        let bands = result.excessiveVariationBands.map(\.key).joined(separator: ", ")
        notes.append("3 本のばらつきが大きいです（\(bands) Hz）。")
      }
      if let index = result.impulsiveNoiseSweepIndex {
        notes.append("\(index + 1) 本目に突発的な雑音が疑われます。")
      }
      return notes
    }

    static func metricsText(_ band: BandAnalysis) -> String {
      let values = ReverberationTimeMetric.allCases.map { metric -> String in
        guard let value = band.value(of: metric) else { return "\(metric.rawValue) —" }
        return String(format: "%@ %.3f", metric.rawValue, value)
      }
      return values.joined(separator: " / ")
    }

    static func differenceText(_ value: Double?) -> String {
      guard let value else { return "—" }
      return String(format: "%+.2f%%", value)
    }

    private static func exceeds(_ comparison: MethodComparison, band: OctaveBand) -> Bool {
      guard let difference = comparison.differencePct[band]?[.t20] else { return false }
      return abs(difference) > comparison.tolerancePct
    }
  }

#endif
