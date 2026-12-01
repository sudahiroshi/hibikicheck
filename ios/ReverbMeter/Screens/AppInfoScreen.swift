import SwiftUI

/// アプリ情報（spec 6.14）。
///
/// 不具合の問い合わせのときに、どの版を使っているかを伝えられるようにする。
struct AppInfoScreen: View {
  /// いま有効な設定。
  let config: AppConfig

  var body: some View {
    Form {
      Section("アプリ") {
        LabeledContent("バージョン", value: BuildEnvironment.appVersion)
        LabeledContent("ビルド番号", value: BuildEnvironment.buildNumber)
      }

      Section {
        LabeledContent("設定のバージョン", value: config.configVersion)
        VStack(alignment: .leading, spacing: 4) {
          Text("送信先").font(.subheadline)
          Text(config.apiURL?.absoluteString ?? "未設定")
            .font(.caption)
            .foregroundStyle(.secondary)
            .textSelection(.enabled)
        }
      } header: {
        Text("設定")
      } footer: {
        Text("設定は起動時に取得します。取得できないときは前回の内容を使います。")
      }

      #if DEV_TOOLS
        Section {
          Label("開発者向けのビルドです（DEV_TOOLS 有効）", systemImage: "hammer")
            .foregroundStyle(.orange)
        }
      #endif
    }
    .navigationTitle("アプリ情報")
  }
}

/// ヘルプ・問い合わせ（spec 6.14）。
///
/// 問い合わせ先は設定 JSON から取る。決まっていなければ項目を出さない（todo.md 段階 9）。
struct HelpScreen: View {
  /// いま有効な設定。
  let config: AppConfig

  var body: some View {
    Form {
      Section("困ったときは") {
        helpItem(
          "音が小さいと言われる",
          "本体の音量を最大にしてください。おやすみモードや消音スイッチも確認してください。")
        helpItem(
          "「静かにしてください」と出る",
          "窓を閉め、換気扇やエアコンを止めてから測り直してください。")
        helpItem(
          "2台目が見つからない",
          "両方の端末で Wi‑Fi と Bluetooth を入れ、近づけてください。"
            + "初回は「ローカルネットワーク」の確認が出るので許可してください。")
        helpItem(
          "送信が終わらない",
          "Wi‑Fi につなぐと確実です。通信できないときは、あとで自動的に送り直します。"
            + "アプリを閉じても送信は続きます。")
      }

      if let contact = config.contact, !contact.isEmpty {
        Section {
          Text(contact).textSelection(.enabled)
        } header: {
          Text("問い合わせ先")
        }
      }
    }
    .navigationTitle("ヘルプ・問い合わせ")
  }

  private func helpItem(_ title: String, _ body: String) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(title).font(.subheadline.bold())
      Text(body).font(.footnote).foregroundStyle(.secondary)
    }
    .padding(.vertical, 2)
  }
}
