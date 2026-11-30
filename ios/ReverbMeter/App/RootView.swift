import SwiftUI

/// 起動直後の画面。
///
/// 段階 3 で spec 6.0 の画面フローに置き換える。いまは設定が読めていることの確認と、
/// 開発者メニュー（`DEV_TOOLS` 有効時のみ、spec 15.2）への入口を置く。
struct RootView: View {
  let configProvider: any ConfigProvider

  @State private var config: AppConfig?

  var body: some View {
    NavigationStack {
      List {
        Section {
          Text("保育施設 残響時間測定")
            .font(.title3)
          Text("測定の画面は段階 3 で作ります。")
            .font(.footnote)
            .foregroundStyle(.secondary)
        }

        if let config {
          Section("設定") {
            LabeledContent("アプリのバージョン", value: BuildEnvironment.appVersion)
            LabeledContent("設定のバージョン", value: config.configVersion)
            LabeledContent("送信先", value: config.apiURL?.absoluteString ?? "未設定")
          }

          #if DEV_TOOLS
            Section {
              NavigationLink("開発者メニュー") {
                DeveloperMenuView(factory: DeveloperToolsFactory(config: config))
              }
            } footer: {
              Text("このビルドは開発者向けです（DEV_TOOLS 有効）。")
            }
          #endif
        } else {
          ProgressView()
        }
      }
      .navigationTitle("ReverbMeter")
    }
    .task {
      config = await configProvider.refresh()
    }
  }
}

#Preview {
  RootView(configProvider: BundledConfigProvider())
}
