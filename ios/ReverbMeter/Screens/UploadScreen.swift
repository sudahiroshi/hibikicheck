import SwiftUI

/// 6.13 保存・アップロード（spec 6.13）。
///
/// 送信はバックグラウンドで続くので（spec 9.2）、この画面を閉じても止まらない。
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
          LabeledContent("送信", value: stateText)
          if let progress = model.uploadProgress, progress.totalCount > 0 {
            ProgressView(value: Double(progress.sentCount), total: Double(progress.totalCount))
            Text("\(progress.sentCount) / \(progress.totalCount) ファイル")
              .font(.footnote)
              .foregroundStyle(.secondary)
          }
          if let failure = model.uploadProgress?.failureMessage {
            Label(failure, systemImage: "exclamationmark.triangle")
              .font(.footnote)
              .foregroundStyle(.red)
          }
        }
      } header: {
        Text("この部屋のデータ")
      } footer: {
        Text(footerText)
      }

      Section {
        Button("続けて別の部屋を測定する") { onMeasureAnotherRoom() }
        Button("終了する") { onFinish() }
      } footer: {
        Text("続ける場合は、施設の情報と参加コードを引き継ぎます。")
      }
    }
  }

  /// 送信状態の文面（spec 6.13 の 3 つの状態）。
  private var stateText: String {
    guard let progress = model.uploadProgress else { return "未送信" }
    if progress.failureMessage != nil { return "送信できません" }
    return switch progress.state {
    case .uploading: "送信中"
    case .completed: "完了"
    case .pending: "未送信"
    }
  }

  private var footerText: String {
    if model.isPractice {
      return "練習で測ったデータは端末にも残りません。"
    }
    if model.uploadProgress?.state == .completed {
      return "送信が完了しました。音声は \(model.parameters.audioRetentionDays) 日後に端末から消えます。"
    }
    if model.uploadProgress?.failureMessage != nil {
      return "自動の再送を止めています。参加コードをご確認ください。"
    }
    return "送信はこの画面を閉じても続きます。通信できないときは、あとで自動的に送り直します。"
      + "\nWi‑Fi につないでおくと確実です。"
  }
}
