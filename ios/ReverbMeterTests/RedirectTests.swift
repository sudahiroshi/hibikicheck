import Foundation
import Testing

@testable import ReverbMeter

/// Apps Script のリダイレクト応答を読めること（spec 9.1、plan 段階 8）。
///
/// Apps Script は POST に 302 を返し、本文は転送先の `script.googleusercontent.com` が返す。
/// 転送先にも POST してしまうと 405 になるため、GET に切り替わることを確かめる。
// スタブは静的な状態を持つので、並列に走らせると取り違える。
@Suite("リダイレクト応答の読み取り", .serialized)
struct RedirectTests {
  private static let origin = URL(string: "https://script.example.org/macros/s/AAA/exec")!
  private static let echo = URL(string: "https://content.example.org/macros/echo?key=1")!

  @Test("302 を追って転送先の JSON を読める")
  func followsRedirect() async throws {
    let transport = ForegroundUploadTransport(session: StubURLProtocol.makeSession())
    StubURLProtocol.reset()

    let data = try await transport.send(
      Data(#"{"action":"verifyCode","code":"ABC123"}"#.utf8), to: Self.origin)

    #expect(String(decoding: data, as: UTF8.self) == #"{"status":"ok","valid":true}"#)
    #expect(StubURLProtocol.requestedURLs == [Self.origin, Self.echo])
  }

  @Test("転送先へは POST ではなく GET で行く（405 を避ける）")
  func downgradesToGetOnRedirect() async throws {
    let transport = ForegroundUploadTransport(session: StubURLProtocol.makeSession())
    StubURLProtocol.reset()

    _ = try await transport.send(Data(#"{"action":"verifyCode"}"#.utf8), to: Self.origin)

    #expect(StubURLProtocol.methods == ["POST", "GET"])
    // 本文も転送先へは持っていかない。
    #expect(StubURLProtocol.hasBodies == [true, false])
  }

  @Test("2xx 以外は通信の失敗として扱う（再試行の対象）")
  func treatsErrorStatusAsFailure() async throws {
    let transport = ForegroundUploadTransport(session: StubURLProtocol.makeSession())
    StubURLProtocol.reset()
    StubURLProtocol.redirects = false
    StubURLProtocol.finalStatusCode = 405
    defer {
      StubURLProtocol.redirects = true
      StubURLProtocol.finalStatusCode = 200
    }

    await #expect(throws: UploadError.transport(reason: "HTTP 405")) {
      _ = try await transport.send(Data("{}".utf8), to: Self.origin)
    }
  }
}

/// `URLSession` の通信を横取りして、Apps Script と同じ形の応答を返す（テスト用）。
final class StubURLProtocol: URLProtocol, @unchecked Sendable {
  private static let lock = NSLock()
  nonisolated(unsafe) private static var urls: [URL] = []
  nonisolated(unsafe) private static var httpMethods: [String] = []
  nonisolated(unsafe) private static var bodyPresence: [Bool] = []
  /// 302 を返すか。
  nonisolated(unsafe) static var redirects = true
  /// 転送先が返す状態コード。
  nonisolated(unsafe) static var finalStatusCode = 200

  /// 受け取った URL の並び。
  static var requestedURLs: [URL] { lock.withLock { urls } }
  /// 受け取った HTTP メソッドの並び。
  static var methods: [String] { lock.withLock { httpMethods } }
  /// 本文が付いていたか（`URLSession` は本文を `httpBodyStream` として渡すことがある）。
  static var hasBodies: [Bool] { lock.withLock { bodyPresence } }

  /// 記録を消す。
  static func reset() {
    lock.withLock {
      urls = []
      httpMethods = []
      bodyPresence = []
    }
  }

  /// このスタブを差し込んだ `URLSession` を作る。
  static func makeSession() -> URLSession {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [StubURLProtocol.self]
    return URLSession(configuration: configuration)
  }

  override class func canInit(with request: URLRequest) -> Bool { true }

  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

  override func startLoading() {
    guard let url = request.url else { return }
    Self.lock.withLock {
      Self.urls.append(url)
      Self.httpMethods.append(request.httpMethod ?? "")
      Self.bodyPresence.append(request.httpBody != nil || request.httpBodyStream != nil)
    }

    if Self.redirects, url.path.hasSuffix("/exec") {
      // Apps Script と同じく 302 で転送先を知らせる。
      let response = HTTPURLResponse(
        url: url, statusCode: 302, httpVersion: "HTTP/1.1",
        headerFields: ["Location": RedirectTests.echoURLString])!
      let next = URLRequest(url: URL(string: RedirectTests.echoURLString)!)
      client?.urlProtocol(self, wasRedirectedTo: next, redirectResponse: response)
      return
    }

    let response = HTTPURLResponse(
      url: url, statusCode: Self.finalStatusCode, httpVersion: "HTTP/1.1",
      headerFields: ["Content-Type": "application/json"])!
    client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: Data(#"{"status":"ok","valid":true}"#.utf8))
    client?.urlProtocolDidFinishLoading(self)
  }

  override func stopLoading() {}
}

extension RedirectTests {
  /// スタブが返す転送先。
  fileprivate static let echoURLString = "https://content.example.org/macros/echo?key=1"
}
