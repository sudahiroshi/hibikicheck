import Foundation

/// 受信サーバーへ JSON を送って JSON を受け取る処理（spec 9.1、16.1）。
///
/// 通信の実体（前面 / バックグラウンド転送）を `HTTPUploadClient` から切り離すための窓口。
/// テストではスタブに差し替える。
protocol UploadTransport: Sendable {
  /// JSON の本文を送り、応答の JSON を返す。
  ///
  /// Apps Script は 302 で転送先を返すため、実装はリダイレクトを追って
  /// 最終的な本文を返す必要がある（spec 9.1）。
  func send(_ body: Data, to url: URL) async throws -> Data
}

/// 前面で送る実装。応答をすぐ使う `verifyCode` や削除依頼に使う（spec 6.2、11）。
struct ForegroundUploadTransport: UploadTransport {
  /// 応答を待つ上限 [s]。
  let timeoutS: TimeInterval
  /// 通信に使う `URLSession`。テストでは差し替える。
  let session: URLSession

  /// 実機で使う組み合わせを作る。
  ///
  /// - Parameter allowsCellular: モバイル回線でも送るか
  ///   （spec 6.13。Wi‑Fi 限定にするかは todo.md 段階 8）。
  init(allowsCellular: Bool = true, timeoutS: TimeInterval = 60) {
    self.init(
      session: URLSession(configuration: Self.configuration(allowsCellular: allowsCellular)),
      timeoutS: timeoutS)
  }

  /// 通信を指定して作る。
  init(session: URLSession, timeoutS: TimeInterval = 60) {
    self.session = session
    self.timeoutS = timeoutS
  }

  func send(_ body: Data, to url: URL) async throws -> Data {
    do {
      // `httpMethod` を直に指定したまま `URLSession` にリダイレクトを追わせると、
      // 転送先にも POST してしまい Apps Script は 405 を返す。`URLSession` は
      // 302 のあとメソッドを GET に落とすので、こちらでは何もしない（spec 9.1）。
      let (data, response) = try await session.data(
        for: Self.makeRequest(url: url, body: body, timeoutS: timeoutS))
      try Self.checkStatus(response)
      return data
    } catch let error as UploadError {
      throw error
    } catch {
      throw UploadError.transport(reason: String(describing: error))
    }
  }

  /// 送信に使う要求を組み立てる（バックグラウンド転送とも共通）。
  ///
  /// 本文は `httpBody` に入れず、呼び出し側が本文の載せ方を決める。
  /// バックグラウンド転送では `httpBody` を使えないため（ファイルから送る）。
  static func makeRequest(url: URL, body: Data?, timeoutS: TimeInterval) -> URLRequest {
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.timeoutInterval = timeoutS
    request.httpBody = body
    return request
  }

  /// 通信の設定。
  static func configuration(allowsCellular: Bool) -> URLSessionConfiguration {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.allowsCellularAccess = allowsCellular
    return configuration
  }

  /// HTTP の状態を確かめる。2xx 以外は再試行の対象として扱う。
  static func checkStatus(_ response: URLResponse) throws {
    guard let http = response as? HTTPURLResponse else { return }
    guard (200..<300).contains(http.statusCode) else {
      throw UploadError.transport(reason: "HTTP \(http.statusCode)")
    }
  }
}
