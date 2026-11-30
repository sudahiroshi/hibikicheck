/**
 * ファイルとセッションの受け取り（spec 9.3、10.3）。
 */

/**
 * ファイルを 1 つ受け取る（`uploadFile`）。
 *
 * Base64 を復号して SHA-256 を照合し、共有ドライブへ保存して受信ファイルシートに
 * 1 行足す。同じ `upload_id` を受け取り済みなら `duplicate` を返す。
 *
 * @param {Object} request 要求
 * @returns {Object} 応答
 */
function uploadFile(request) {
  requireFields(request, [
    'code',
    'session_id',
    'room_id',
    'room_name',
    'upload_id',
    'file_name',
    'sha256',
    'data_base64',
  ]);
  requireActiveCode(request.code);

  const bytes = decodeBase64(request.data_base64);
  if (bytes.length > MAX_FILE_BYTES) {
    throw requestError(ERROR_CODES.fileTooLarge, `ファイルが大きすぎます（${bytes.length} byte）`);
  }
  const digest = sha256Hex(bytes);
  if (digest !== String(request.sha256).toLowerCase()) {
    throw requestError(ERROR_CODES.checksumMismatch, 'SHA-256 が一致しません');
  }

  // 重複判定・保存・追記をまとめて守る。分けると同じ要求が同時に来たときに
  // 二重に保存されうる（spec 10.3）。
  return withLock(() => {
    const received = findLedgerRow(SHEETS.files, 'upload_id', request.upload_id);
    if (received) {
      return duplicateResult({ file_id: String(received.drive_file_id || '') });
    }

    const folder = sessionFolder(
      request.code,
      request.room_id,
      request.room_name,
      request.session_id
    );
    const fileId = saveFile(folder, request.file_name, bytes, request.content_type);

    appendLedgerRow(SHEETS.files, {
      received_at: timestamp(),
      upload_id: request.upload_id,
      code: request.code,
      session_id: request.session_id,
      file_name: request.file_name,
      size: bytes.length,
      sha256: digest,
      drive_file_id: fileId,
    });
    return okResult({ file_id: fileId });
  });
}

/**
 * セッションのメタデータを受け取って完了させる（`uploadSession`）。
 *
 * `session.json` として保存し、セッションシートを更新する。`files` のすべてを
 * 受信済みなら `complete` を true にする。
 *
 * @param {Object} request 要求
 * @returns {Object} 応答
 */
function uploadSession(request) {
  requireFields(request, ['code', 'session_id', 'upload_id', 'metadata']);
  const codeRecord = requireActiveCode(request.code);

  const metadata = request.metadata;
  const room = metadata.room || {};
  const roomId = room.room_id || request.room_id;
  const roomName = room.name || request.room_name;
  if (!roomId || !roomName) {
    throw invalidRequest('metadata.room に room_id と name がありません');
  }

  return withLock(() => {
    const received = findLedgerRow(SHEETS.files, 'upload_id', request.upload_id);
    if (received) {
      return duplicateResult({ complete: isSessionComplete(request) });
    }

    const folder = sessionFolder(request.code, roomId, roomName, request.session_id);
    const name = sessionMetadataFileName(request.code, request.session_id);
    const json = JSON.stringify(metadata);
    const fileId = saveJsonFile(folder, name, json);
    // 日本語が入るので、文字数ではなくバイト数を記録する。
    const bytes = Utilities.newBlob(json).getBytes();

    appendLedgerRow(SHEETS.files, {
      received_at: timestamp(),
      upload_id: request.upload_id,
      code: request.code,
      session_id: request.session_id,
      file_name: name,
      size: bytes.length,
      sha256: sha256Hex(bytes),
      drive_file_id: fileId,
    });

    const complete = isSessionComplete(request);
    writeSessionRow(request, metadata, codeRecord, roomId, roomName, complete);
    return okResult({ complete: complete });
  });
}

/**
 * `files` のすべてを受信済みか（spec 9.3 の `complete`）。
 *
 * @param {Object} request 要求
 * @returns {boolean} すべて受信済みか
 */
function isSessionComplete(request) {
  const expected = request.files || [];
  if (expected.length === 0) {
    return false;
  }
  const rows = readLedgerRows(SHEETS.files).filter(
    (row) => String(row.session_id) === String(request.session_id)
  );
  const names = rows.map((row) => String(row.file_name));
  return expected.every((name) => names.indexOf(String(name)) >= 0);
}

/**
 * セッションシートの行を作るか書き換える（spec 10.2）。
 *
 * @param {Object} request 要求
 * @param {Object} metadata `session.json` の内容（spec 7.3）
 * @param {Object} codeRecord 参加コードの記録
 * @param {string} roomId 部屋の識別子
 * @param {string} roomName 部屋の名前
 * @param {boolean} complete すべて受信済みか
 */
function writeSessionRow(request, metadata, codeRecord, roomId, roomName, complete) {
  const room = metadata.room || {};
  const summary = metadata.summary || {};
  const conditions = metadata.conditions || {};
  const facility = metadata.facility || {};
  const record = {
    received_at: timestamp(),
    session_id: request.session_id,
    code: request.code,
    // 台帳に登録された施設名を正とし、無ければ入力された名前を使う。
    facility_name: codeRecord.facilityName || facility.name || '',
    room_id: roomId,
    room_name: roomName,
    usage: room.usage || '',
    mode: conditions.mode || '',
    volume_m3: room.volume_m3 === undefined ? '' : room.volume_m3,
    T20_mid: summary.T20_mid === undefined ? '' : summary.T20_mid,
    complete: complete,
    practice: metadata.practice === true,
  };

  const existing = findLedgerRow(SHEETS.sessions, 'session_id', request.session_id);
  if (existing) {
    updateLedgerRow(SHEETS.sessions, existing._row, record);
  } else {
    appendLedgerRow(SHEETS.sessions, record);
  }
}

/**
 * `session.json` の保存名（spec 7.2 の接頭辞の規則に合わせる）。
 *
 * @param {string} code 参加コード
 * @param {string} sessionId セッションの識別子
 * @returns {string} ファイル名
 */
function sessionMetadataFileName(code, sessionId) {
  const prefix = String(sessionId).replace(/-/g, '').slice(0, 8);
  return `${code}_${prefix}_session.json`;
}

/**
 * Base64 を復号する。
 *
 * @param {string} data Base64 の文字列
 * @returns {number[]} バイト列
 * @throws {Error} 復号できない場合
 */
function decodeBase64(data) {
  try {
    return Utilities.base64Decode(data);
  } catch (error) {
    throw invalidRequest(`data_base64 を復号できません: ${error}`);
  }
}

/**
 * SHA-256 を 16 進の小文字で返す。
 *
 * `computeDigest` は符号付きのバイトを返すので、0〜255 に直してから 16 進にする。
 *
 * @param {number[]} bytes バイト列
 * @returns {string} 16 進のハッシュ
 */
function sha256Hex(bytes) {
  const digest = Utilities.computeDigest(Utilities.DigestAlgorithm.SHA_256, bytes);
  return digest.map((byte) => ((byte + 256) % 256).toString(16).padStart(2, '0')).join('');
}
