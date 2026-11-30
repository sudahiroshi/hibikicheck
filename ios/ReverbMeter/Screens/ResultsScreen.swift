import AcousticsCore
import SwiftUI

/// 6.12 結果の表示（spec 5.6、6.12）。
///
/// 各位置の採用テイクの T20 を帯域ごとに平均して表示する。
/// 端末で計算した参考値であることを必ず併記する。
struct ResultsScreen: View {
  /// 表示する結果。
  let summary: SummaryRecord
  /// 結果に添える注記。
  let disclaimer: String
  /// 採用したテイクの数。
  let adoptedTakeCount: Int

  var body: some View {
    Form {
      Section {
        ForEach(SessionResultSummary.displayFrequenciesHz, id: \.self) { frequency in
          LabeledContent("\(Int(frequency)) Hz") {
            Text(valueText(for: frequency))
              .monospacedDigit()
          }
        }
        LabeledContent("中音域平均（500・1000 Hz）") {
          Text(summary.t20Mid.map { String(format: "%.2f s", $0) } ?? "—")
            .monospacedDigit()
            .bold()
        }
      } header: {
        Text("残響時間 T20")
      } footer: {
        Text(disclaimer)
      }

      Section {
        LabeledContent("測定した位置", value: "\(adoptedTakeCount) か所")
        if summary.t20Mean.isEmpty {
          Text("有効な結果が得られませんでした。")
            .font(.footnote)
            .foregroundStyle(.orange)
        }
      } header: {
        Text("測定のまとめ")
      }
    }
  }

  /// 帯域の値。無効な帯域は「—」と表示する（spec 5.6）。
  private func valueText(for frequency: Double) -> String {
    let key = String(Int(frequency))
    guard let value = summary.t20Mean[key] else { return "—" }
    return String(format: "%.2f s", value)
  }
}
