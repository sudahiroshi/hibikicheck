import SwiftUI

/// アプリの入口。
///
/// 外部とのやり取りを行う実装はここで作り、画面には protocol として渡す（spec 16.1）。
@main
struct ReverbMeterApp: App {
  /// バックグラウンド転送の完了を OS から受け取るために使う（spec 9.2）。
  @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

  /// 設定 JSON を `CONFIG_URL` から取る（spec 9.1）。
  /// 取れない場合は前回取得分、それも無ければ同梱の既定値を使う。
  private let configProvider: any ConfigProvider = RemoteConfigProvider(
    url: BuildEnvironment.configURL)

  var body: some Scene {
    WindowGroup {
      RootView(configProvider: configProvider)
    }
  }
}
