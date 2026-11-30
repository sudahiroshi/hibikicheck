import SwiftUI

/// 6.13 保存・アップロード（spec 6.13）。
///
/// 送信の処理は段階 8 で作る。ここでは保存の結果と、次の操作を示す。
struct UploadScreen: View {
  /// 測定の進行。
  let model: MeasurementFlowModel
  /// 「続けて別の部屋を測定する」を選んだとき。
  let onMeasureAnotherRoom: () -> Void
  /// 「終了」を選んだとき。
  let onFinish: () -> Void

  var body: some View {
    Form {
      Section {
        if model.isPractice {
          Label("練習モードのため、保存も送信もしません。", systemImage: "info.circle")
            .foregroundStyle(.secondary)
        } else {
          LabeledContent("保存", value: model.saveError == nil ? "完了" : "失敗")
          if let saveError = model.saveError {
            Text(saveError).font(.footnote).foregroundStyle(.red)
          }
          LabeledContent("送信", value: "未送信")
        }
      } header: {
        Text("この部屋のデータ")
      } footer: {
        Text(
          model.isPractice
            ? "練習で測ったデータは端末にも残りません。"
            : "送信は段階 8 で作ります。いまは端末に保存するところまでです。")
      }

      Section {
        Button("続けて別の部屋を測定する") { onMeasureAnotherRoom() }
        Button("終了する") { onFinish() }
      } footer: {
        Text("続ける場合は、施設の情報と参加コードを引き継ぎます。")
      }
    }
  }
}
