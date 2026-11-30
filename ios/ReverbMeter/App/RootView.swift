import SwiftUI

/// 起動直後の画面。
///
/// 段階 3 で spec 6.0 の画面フローに置き換える。いまは設定が読めていることの確認だけを行う。
struct RootView: View {
  let configProvider: any ConfigProvider

  @State private var config: AppConfig?

  var body: some View {
    VStack(spacing: 16) {
      Text("保育施設 残響時間測定")
        .font(.title2)
        .multilineTextAlignment(.center)
      Text("測定の画面は段階 3 で作ります。")
        .font(.footnote)
        .foregroundStyle(.secondary)
      if let config {
        LabeledContent("アプリのバージョン", value: BuildEnvironment.appVersion)
        LabeledContent("設定のバージョン", value: config.configVersion)
        LabeledContent("送信先", value: config.apiURL?.absoluteString ?? "未設定")
        if BuildEnvironment.isDevToolsEnabled {
          Text("開発者向けビルド（DEV_TOOLS 有効）")
            .font(.footnote)
            .foregroundStyle(.orange)
        }
      } else {
        ProgressView()
      }
    }
    .padding()
    .task {
      config = await configProvider.refresh()
    }
  }
}

#Preview {
  RootView(configProvider: BundledConfigProvider())
}
