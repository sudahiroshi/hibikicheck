#if DEV_TOOLS

  import SwiftUI

  /// 開発者メニュー（spec 15.2）。
  ///
  /// `DEV_TOOLS` が有効なビルドでのみ表示・動作する。Release 構成ではコードごと
  /// 除外される（spec 15.1）。
  struct DeveloperMenuView: View {
    let factory: DeveloperToolsFactory

    var body: some View {
      List {
        Section {
          NavigationLink("単発測定") {
            SingleMeasurementView(viewModel: factory.makeSingleMeasurementViewModel())
          }
          NavigationLink("ファイル入力モード") {
            FileInputView(factory: factory)
          }
        } footer: {
          Text(
            "検証データの書き出し（spec 15.3）と方法比較の表示（spec 15.5）は、"
              + "測定または解析のあとに結果の画面から行えます。")
        }

        Section("ビルド") {
          LabeledContent("アプリのバージョン", value: BuildEnvironment.appVersion)
          LabeledContent("ビルド番号", value: BuildEnvironment.buildNumber)
          LabeledContent("設定のバージョン", value: factory.config.configVersion)
          LabeledContent("DEV_TOOLS", value: BuildEnvironment.isDevToolsEnabled ? "有効" : "無効")
        }
      }
      .navigationTitle("開発者メニュー")
      .navigationBarTitleDisplayMode(.inline)
    }
  }

#endif
