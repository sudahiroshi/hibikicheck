import Foundation
import Testing

@testable import ReverbMeter

/// 受信サーバーとのやり取り（spec 9.3）。
///
/// 応答の文字列は、段階 7 で実際にデプロイしたサーバーから受け取ったものをそのまま使う。
@Suite("受信サーバーとのやり取り")
struct UploadClientTests {
  private let apiURL = URL(string: "https://example.org/exec")!

  private func makeClient(_ transport: StubUploadTransport) -> HTTPUploadClient {
    HTTPUploadClient(apiURL: apiURL, transport: transport)
  }

  private func makeFileRequest(url: URL) -> FileUploadRequest {
    FileUploadRequest(
      code: "ABC123",
      sessionID: UUID(),
      roomID: UUID(),
      roomName: "さくら組",
      uploadID: UUID(),
      fileName: "ABC123_00000000_noise.wav",
      fileURL: url,
      sha256: String(repeating: "0", count: 64),
      contentType: "audio/wav")
  }

  private func makeTemporaryFile() throws -> URL {
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent("upload-test-\(UUID().uuidString).bin")
    try Data([1, 2, 3, 4]).write(to: url)
    return url
  }

  // MARK: - verifyCode

  @Test("登録されたコードなら施設名が返る（spec 6.2）")
  func verifiesRegisteredCode() async throws {
    let transport = StubUploadTransport()
    transport.respond(
      to: "verifyCode", with: #"{"status":"ok","valid":true,"facility_name":"◯◯保育園"}"#)

    let result = try await makeClient(transport).verifyCode("ABC123")
    #expect(result.isValid)
    #expect(result.facilityName == "◯◯保育園")
    #expect(transport.requests.first?["code"] as? String == "ABC123")
  }

  @Test("登録されていないコードは valid: false になる")
  func rejectsUnknownCode() async throws {
    let transport = StubUploadTransport()
    transport.respond(to: "verifyCode", with: #"{"status":"ok","valid":false}"#)

    let result = try await makeClient(transport).verifyCode("ZZZ999")
    #expect(!result.isValid)
    #expect(result.facilityName == nil)
  }

  // MARK: - uploadFile

  @Test("ファイルを送ると file_id が返る（spec 9.3）")
  func uploadsFile() async throws {
    let url = try makeTemporaryFile()
    defer { try? FileManager.default.removeItem(at: url) }
    let transport = StubUploadTransport()
    transport.respond(to: "uploadFile", with: #"{"status":"ok","file_id":"1NU8WGl"}"#)

    let request = makeFileRequest(url: url)
    let outcome = try await makeClient(transport).uploadFile(request)
    #expect(outcome == .accepted(fileID: "1NU8WGl"))

    let sent = try #require(transport.requests.first)
    #expect(sent["room_id"] as? String == request.roomID.uuidString)
    #expect(sent["room_name"] as? String == "さくら組")
    #expect(sent["file_name"] as? String == "ABC123_00000000_noise.wav")
    #expect(sent["size"] as? Int == 4)
    // 本文は Base64 で載せる（spec 9.3）。
    #expect(sent["data_base64"] as? String == Data([1, 2, 3, 4]).base64EncodedString())
  }

  @Test("同じ upload_id の再送は duplicate として成功扱いになる（spec 9.2）")
  func treatsDuplicateAsSuccess() async throws {
    let url = try makeTemporaryFile()
    defer { try? FileManager.default.removeItem(at: url) }
    let transport = StubUploadTransport()
    transport.respond(to: "uploadFile", with: #"{"status":"duplicate","file_id":"1NU8WGl"}"#)

    let outcome = try await makeClient(transport).uploadFile(makeFileRequest(url: url))
    #expect(outcome == .duplicate)
  }

  // MARK: - エラーの対応付け（spec 9.1）

  @Test("invalid_code は参加コードの失敗になる")
  func mapsInvalidCode() async throws {
    let transport = StubUploadTransport()
    transport.respond(
      to: "verifyCode",
      with: #"{"status":"error","error_code":"invalid_code","message":"参加コードが無効です"}"#)

    await #expect(throws: UploadError.invalidCode) {
      _ = try await makeClient(transport).verifyCode("ABC123")
    }
  }

  @Test("checksum_mismatch はチェックサムの失敗になる")
  func mapsChecksumMismatch() async throws {
    let url = try makeTemporaryFile()
    defer { try? FileManager.default.removeItem(at: url) }
    let transport = StubUploadTransport()
    transport.respond(
      to: "uploadFile",
      with: #"{"status":"error","error_code":"checksum_mismatch","message":"SHA-256 が一致しません"}"#)

    await #expect(throws: UploadError.checksumMismatch) {
      _ = try await makeClient(transport).uploadFile(makeFileRequest(url: url))
    }
  }

  @Test("知らない error_code はサーバーの失敗として残る")
  func mapsOtherErrors() async throws {
    let transport = StubUploadTransport()
    transport.respond(
      to: "verifyCode",
      with: #"{"status":"error","error_code":"internal_error","message":"困りました"}"#)

    await #expect(throws: UploadError.server(code: "internal_error", message: "困りました")) {
      _ = try await makeClient(transport).verifyCode("ABC123")
    }
  }

  @Test("JSON でない応答は通信の失敗として扱う（再試行の対象）")
  func treatsHTMLAsTransportFailure() async throws {
    // デプロイの設定が誤っていると Apps Script は HTML のエラーページを返す。
    let transport = StubUploadTransport()
    transport.respond(to: "verifyCode", with: "<!DOCTYPE html><html><body>エラー</body></html>")

    await #expect(throws: UploadError.self) {
      _ = try await makeClient(transport).verifyCode("ABC123")
    }
  }

  @Test("送信先が未設定なら送らない（spec 9.1）")
  func doesNotSendWithoutAPIURL() async throws {
    let transport = StubUploadTransport()
    let client = HTTPUploadClient(apiURL: nil, transport: transport)

    await #expect(throws: UploadError.apiURLNotConfigured) {
      _ = try await client.verifyCode("ABC123")
    }
    #expect(transport.requests.isEmpty)
  }

  // MARK: - uploadSession

  @Test("session.json は入れ子の metadata として送る（spec 9.3）")
  func uploadsSessionMetadata() async throws {
    let transport = StubUploadTransport()
    transport.respond(to: "uploadSession", with: #"{"status":"ok","complete":true}"#)

    let metadata = Data(#"{"session_id":"abc","room":{"name":"さくら組"}}"#.utf8)
    let outcome = try await makeClient(transport).uploadSession(
      code: "ABC123", sessionID: UUID(), uploadID: UUID(),
      fileNames: ["ABC123_00000000_noise.wav"], metadata: metadata)
    #expect(outcome.isComplete)

    let sent = try #require(transport.requests.first)
    #expect(sent["files"] as? [String] == ["ABC123_00000000_noise.wav"])
    let nested = try #require(sent["metadata"] as? [String: Any])
    #expect(nested["session_id"] as? String == "abc")
  }

  // MARK: - 削除依頼（spec 11）

  @Test("削除依頼の受付時刻を読み取る")
  func parsesDeletionTimestamp() async throws {
    let transport = StubUploadTransport()
    transport.respond(
      to: "requestDeletion", with: #"{"status":"ok","received_at":"2026-12-01T14:36:48+09:00"}"#)

    let sessionID = UUID()
    let date = try await makeClient(transport).requestDeletion(
      DeletionRequest(
        code: "ABC123", requestID: UUID(), scope: .session, sessionIDs: [sessionID],
        reason: "確認"))
    #expect(abs(date.timeIntervalSince1970 - 1_796_103_408) < 1)

    let sent = try #require(transport.requests.first)
    #expect(sent["scope"] as? String == "session")
    #expect(sent["session_ids"] as? [String] == [sessionID.uuidString])
    #expect(sent["reason"] as? String == "確認")
  }

  @Test("削除依頼の状態を読み取る")
  func parsesDeletionStatuses() async throws {
    let requested = UUID()
    let transport = StubUploadTransport()
    transport.respond(
      to: "getDeletionStatus",
      with: #"{"status":"ok","statuses":{"\#(requested.uuidString)":"handled"}}"#)

    let statuses = try await makeClient(transport).deletionStatus(
      code: "ABC123", requestIDs: [requested])
    #expect(statuses == [requested: .handled])
  }
}
