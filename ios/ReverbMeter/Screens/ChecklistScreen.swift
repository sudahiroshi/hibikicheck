import SwiftUI

/// 6.6 / 6.7 準備チェック（spec 6.6、6.7）。
///
/// すべてにチェックが入るまで次へ進めない。
struct ChecklistScreen: View {
  /// 測定の進行。
  let model: MeasurementFlowModel
  /// チェック項目。
  @Binding var items: [ChecklistItem]
  /// 追加で出す注意（電池残量など）。
  let note: String?

  var body: some View {
    Form {
      if let note {
        Section {
          Label(note, systemImage: "exclamationmark.triangle")
            .foregroundStyle(.orange)
        }
      }
      Section {
        ForEach($items) { $item in
          Toggle(item.text, isOn: $item.isChecked)
        }
      } footer: {
        Text("すべて確認できたら「次へ」を押してください。")
      }
    }
  }
}
