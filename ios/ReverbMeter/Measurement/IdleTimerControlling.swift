import Foundation
import UIKit

/// 画面の自動ロックの制御（spec 4.10）。
///
/// 測定中は無効にする。テストで UIKit に触れないよう protocol にしておく。
protocol IdleTimerControlling: Sendable {
  /// 自動ロックを無効にするか。
  func setDisabled(_ disabled: Bool) async
}

/// 実機の実装。
struct SystemIdleTimer: IdleTimerControlling {
  func setDisabled(_ disabled: Bool) async {
    await MainActor.run {
      UIApplication.shared.isIdleTimerDisabled = disabled
    }
  }
}
