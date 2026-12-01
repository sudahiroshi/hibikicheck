import Foundation
import os

/// バックグラウンド転送で送る実装（spec 9.2）。
///
/// アプリが前面に無くても転送が続き、通信が無い間は OS が待ってくれる（機内モードの確認）。
/// 本文は `httpBody` に載せられないので、いったんファイルへ書いてから送る。
///
/// アプリが完全に終了させられた場合、その転送の応答はここでは受け取れない。
/// 次の起動時にキューが同じ `upload_id` で送り直し、サーバーが `duplicate` を返すので
/// 二重には保存されない（spec 9.2、10.3）。
final class BackgroundUploadTransport: NSObject, UploadTransport, @unchecked Sendable {
  /// バックグラウンド転送の識別子。アプリ内で一意にする。
  static let sessionIdentifier = "jp.reverbmeter.upload"

  /// アプリ内で共有する 1 つだけの実体。
  ///
  /// 同じ識別子の `URLSession` を 2 つ作ると動作が決まらないため、必ずこれを使う。
  static let shared = BackgroundUploadTransport()

  /// OS がアプリを起こしたときに呼ぶ完了通知（`handleEventsForBackgroundURLSession`）。
  var backgroundCompletionHandler: (@Sendable () -> Void)?

  private let logger: Logger
  private let lock = NSLock()
  private var waiting: [Int: Waiter] = [:]
  private lazy var session: URLSession = {
    let configuration = URLSessionConfiguration.background(withIdentifier: Self.sessionIdentifier)
    // 研究の現場では「送信を押したのに進まない」が困るので、OS の都合での先送りはさせない。
    configuration.isDiscretionary = false
    configuration.sessionSendsLaunchEvents = true
    configuration.allowsCellularAccess = allowsCellular
    return URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
  }()

  /// モバイル回線でも送るか（spec 6.13）。
  private let allowsCellular: Bool

  /// 作る。アプリ内で 1 つだけ作ること（同じ識別子の `URLSession` は 1 つだけ）。
  init(
    allowsCellular: Bool = true,
    logger: Logger = Logger(subsystem: "ReverbMeter", category: "upload")
  ) {
    self.allowsCellular = allowsCellular
    self.logger = logger
    super.init()
  }

  /// 保留中の転送を OS から引き継ぐ。起動時に 1 度呼ぶ。
  func reconnect() {
    _ = session
  }

  func send(_ body: Data, to url: URL) async throws -> Data {
    let bodyURL = FileManager.default.temporaryDirectory
      .appendingPathComponent("upload-\(UUID().uuidString).json")
    do {
      try body.write(to: bodyURL, options: .atomic)
    } catch {
      throw UploadError.transport(reason: "送信用の一時ファイルを作れません: \(error)")
    }

    let request = ForegroundUploadTransport.makeRequest(url: url, body: nil, timeoutS: 300)
    let task = session.uploadTask(with: request, fromFile: bodyURL)
    return try await withCheckedThrowingContinuation { continuation in
      lock.withLock {
        waiting[task.taskIdentifier] = Waiter(continuation: continuation, bodyURL: bodyURL)
      }
      task.resume()
    }
  }

  // MARK: - 応答の組み立て

  private struct Waiter {
    let continuation: CheckedContinuation<Data, any Error>
    let bodyURL: URL
    var received = Data()
  }

  private func append(_ data: Data, for identifier: Int) {
    lock.withLock { waiting[identifier]?.received.append(data) }
  }

  private func complete(_ identifier: Int, response: URLResponse?, error: (any Error)?) {
    guard let waiter = lock.withLock({ waiting.removeValue(forKey: identifier) }) else {
      // アプリが起こされる前に終わった転送。次の起動でキューが送り直す。
      logger.notice("待ち手のいない転送が終わりました")
      return
    }
    try? FileManager.default.removeItem(at: waiter.bodyURL)
    if let error {
      waiter.continuation.resume(
        throwing: UploadError.transport(reason: String(describing: error)))
      return
    }
    do {
      if let response { try ForegroundUploadTransport.checkStatus(response) }
      waiter.continuation.resume(returning: waiter.received)
    } catch {
      waiter.continuation.resume(throwing: error)
    }
  }
}

extension BackgroundUploadTransport: URLSessionDataDelegate {
  func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
    append(data, for: dataTask.taskIdentifier)
  }

  func urlSession(
    _ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?
  ) {
    complete(task.taskIdentifier, response: task.response, error: error)
  }

  func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
    let handler = backgroundCompletionHandler
    backgroundCompletionHandler = nil
    DispatchQueue.main.async { handler?() }
  }
}
