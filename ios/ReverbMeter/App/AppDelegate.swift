import UIKit

/// バックグラウンド転送の完了を受け取るためだけのデリゲート（spec 9.2）。
///
/// 転送が終わると OS がアプリを起こしてここを呼ぶ。`URLSession` を作り直して
/// デリゲートの通知を受け取り、終わったら `completionHandler` を呼ぶ決まりになっている。
final class AppDelegate: NSObject, UIApplicationDelegate {
  func application(
    _ application: UIApplication,
    handleEventsForBackgroundURLSession identifier: String,
    completionHandler: @escaping @Sendable () -> Void
  ) {
    guard identifier == BackgroundUploadTransport.sessionIdentifier else {
      completionHandler()
      return
    }
    BackgroundUploadTransport.shared.backgroundCompletionHandler = completionHandler
    BackgroundUploadTransport.shared.reconnect()
  }
}
