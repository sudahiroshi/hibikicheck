/**
 * 受信サーバーのテスト（spec 13.3）。
 *
 * 各 action の正常系と異常系（無効なコード、チェックサム不一致、重複）を確かめる。
 */

const test = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');

const { createEnvironment, createReadyEnvironment, rowsOf, fileRequest } = require('./harness');

/**
 * `doPost` を通して応答の中身を取る（本番と同じ経路を通す）。
 *
 * @param {Object} environment 実行環境
 * @param {Object} request 要求
 * @returns {Object} 応答の中身
 */
function post(environment, request) {
  const output = environment.context.doPost({
    postData: { contents: JSON.stringify(request) },
  });
  assert.equal(output.mimeType, 'application/json');
  return JSON.parse(output.getContent());
}

test('台帳の初期化で spec 10.2 のシートと列見出しができる', () => {
  const environment = createEnvironment();
  environment.context.initializeLedger();

  const names = [...environment.spreadsheet.sheets.keys()];
  assert.deepEqual(
    names.sort(),
    ['セッション', 'ログ', '削除依頼', '参加コード', '受信ファイル'].sort()
  );
  assert.deepEqual(environment.spreadsheet.getSheetByName('受信ファイル').rows[0], [
    'received_at',
    'upload_id',
    'code',
    'session_id',
    'file_name',
    'size',
    'sha256',
    'drive_file_id',
  ]);

  // 2 度実行しても行は増えない。
  environment.context.initializeLedger();
  assert.equal(environment.spreadsheet.getSheetByName('受信ファイル').rows.length, 1);
});

test('不明な action と壊れた JSON は error を返す', () => {
  const environment = createReadyEnvironment();

  const unknown = post(environment, { action: 'doSomething' });
  assert.equal(unknown.status, 'error');
  assert.equal(unknown.error_code, 'unknown_action');

  const output = environment.context.doPost({ postData: { contents: '{' } });
  const broken = JSON.parse(output.getContent());
  assert.equal(broken.status, 'error');
  assert.equal(broken.error_code, 'invalid_json');
});

test('verifyCode は登録済みなら施設名を返し、未登録なら valid: false', () => {
  const environment = createReadyEnvironment();

  const valid = post(environment, { action: 'verifyCode', code: 'ABC123' });
  assert.equal(valid.status, 'ok');
  assert.equal(valid.valid, true);
  assert.equal(valid.facility_name, 'テスト保育園');

  const unknown = post(environment, { action: 'verifyCode', code: 'ZZZ999' });
  assert.equal(unknown.status, 'ok');
  assert.equal(unknown.valid, false);

  // 無効にしたコードは valid: false（キャッシュを跨ぐので別の環境で確かめる）。
  const disabled = createReadyEnvironment([
    { code: 'OLD123', facilityName: '過去の園', active: false },
  ]);
  const result = post(disabled, { action: 'verifyCode', code: 'OLD123' });
  assert.equal(result.valid, false);
});

test('uploadFile は spec 10.3 の場所に保存し、受信ファイルシートに記録する', () => {
  const environment = createReadyEnvironment();
  const content = 'RIFFxxxxWAVE';

  const result = post(environment, fileRequest({}, content));
  assert.equal(result.status, 'ok');
  assert.ok(result.file_id);

  // ROOT/{code}/{room_id}_{room_name}/{session_id}/
  const codeFolder = environment.root.folders.get('ABC123');
  const roomFolder = codeFolder.folders.get('99999999-8888-7777-6666-555555555555_さくら組');
  const sessionFolder = roomFolder.folders.get('11111111-2222-3333-4444-555555555555');
  const file = sessionFolder.files.get('ABC123_11111111_noise.wav');
  assert.ok(file, '保存先にファイルが無い');
  assert.equal(Buffer.from(file.bytes.map((b) => (b + 256) % 256)).toString('utf8'), content);

  const rows = rowsOf(environment, '受信ファイル');
  assert.equal(rows.length, 1);
  assert.equal(rows[0].upload_id, 'upload-1');
  assert.equal(rows[0].size, content.length);
  assert.equal(rows[0].sha256, crypto.createHash('sha256').update(content).digest('hex'));
  assert.equal(rows[0].drive_file_id, result.file_id);
});

test('uploadFile は無効なコードを断る', () => {
  const environment = createReadyEnvironment();

  const result = post(environment, fileRequest({ code: 'ZZZ999' }, 'data'));
  assert.equal(result.status, 'error');
  assert.equal(result.error_code, 'invalid_code');
  assert.equal(rowsOf(environment, '受信ファイル').length, 0);
});

test('uploadFile は SHA-256 が一致しなければ断る', () => {
  const environment = createReadyEnvironment();

  const result = post(environment, fileRequest({ sha256: 'a'.repeat(64) }, 'data'));
  assert.equal(result.status, 'error');
  assert.equal(result.error_code, 'checksum_mismatch');
  assert.equal(rowsOf(environment, '受信ファイル').length, 0);
});

test('uploadFile は項目が足りなければ断る', () => {
  const environment = createReadyEnvironment();
  const request = fileRequest({}, 'data');
  delete request.room_id;

  const result = post(environment, request);
  assert.equal(result.status, 'error');
  assert.equal(result.error_code, 'invalid_request');
});

test('同じ upload_id を 2 度送ると duplicate になり、二重に保存しない', () => {
  const environment = createReadyEnvironment();

  const first = post(environment, fileRequest({}, 'data'));
  const second = post(environment, fileRequest({}, 'data'));

  assert.equal(first.status, 'ok');
  assert.equal(second.status, 'duplicate');
  assert.equal(second.file_id, first.file_id);
  assert.equal(rowsOf(environment, '受信ファイル').length, 1);
});

test('uploadSession は session.json を保存し、セッションシートに 1 行書く', () => {
  const environment = createReadyEnvironment();
  post(environment, fileRequest({}, 'data'));

  const metadata = {
    session_id: '11111111-2222-3333-4444-555555555555',
    practice: false,
    facility: { name: '入力された名前' },
    room: {
      room_id: '99999999-8888-7777-6666-555555555555',
      name: 'さくら組',
      usage: 'nursery_room',
      volume_m3: 180.5,
    },
    conditions: { mode: 'single' },
    summary: { T20_mid: 0.58 },
  };
  const result = post(environment, {
    action: 'uploadSession',
    code: 'ABC123',
    session_id: metadata.session_id,
    upload_id: 'upload-session',
    files: ['ABC123_11111111_noise.wav'],
    metadata: metadata,
  });

  assert.equal(result.status, 'ok');
  assert.equal(result.complete, true, 'すべて受信済みなら complete');

  const sessionFolder = environment.root.folders
    .get('ABC123')
    .folders.get('99999999-8888-7777-6666-555555555555_さくら組')
    .folders.get('11111111-2222-3333-4444-555555555555');
  const saved = sessionFolder.files.get('ABC123_11111111_session.json');
  assert.ok(saved, 'session.json が保存されていない');
  assert.equal(JSON.parse(Buffer.from(saved.bytes).toString('utf8')).summary.T20_mid, 0.58);

  const rows = rowsOf(environment, 'セッション');
  assert.equal(rows.length, 1);
  assert.equal(rows[0].session_id, metadata.session_id);
  assert.equal(rows[0].facility_name, 'テスト保育園', '台帳に登録された施設名を使う');
  assert.equal(rows[0].room_name, 'さくら組');
  assert.equal(rows[0].usage, 'nursery_room');
  assert.equal(rows[0].mode, 'single');
  assert.equal(rows[0].volume_m3, 180.5);
  assert.equal(rows[0].T20_mid, 0.58);
  assert.equal(rows[0].complete, true);
  assert.equal(rows[0].practice, false);
});

test('ファイルが足りなければ complete は false になる', () => {
  const environment = createReadyEnvironment();
  post(environment, fileRequest({}, 'data'));

  const result = post(environment, {
    action: 'uploadSession',
    code: 'ABC123',
    session_id: '11111111-2222-3333-4444-555555555555',
    upload_id: 'upload-session',
    files: ['ABC123_11111111_noise.wav', 'ABC123_11111111_rec_P1_t1.wav'],
    metadata: {
      room: { room_id: '99999999-8888-7777-6666-555555555555', name: 'さくら組' },
    },
  });

  assert.equal(result.status, 'ok');
  assert.equal(result.complete, false);
  assert.equal(rowsOf(environment, 'セッション')[0].complete, false);
});

test('同じセッションを送り直すとセッションシートの行を書き換える', () => {
  const environment = createReadyEnvironment();
  const base = {
    action: 'uploadSession',
    code: 'ABC123',
    session_id: '11111111-2222-3333-4444-555555555555',
    files: ['ABC123_11111111_noise.wav'],
    metadata: {
      room: { room_id: '99999999-8888-7777-6666-555555555555', name: 'さくら組' },
      summary: { T20_mid: 0.5 },
    },
  };

  post(environment, Object.assign({}, base, { upload_id: 'session-1' }));
  post(environment, fileRequest({}, 'data'));
  post(environment, Object.assign({}, base, { upload_id: 'session-2' }));

  const rows = rowsOf(environment, 'セッション');
  assert.equal(rows.length, 1, 'セッションは 1 行のまま');
  assert.equal(rows[0].complete, true, '2 度目は全ファイル受信済み');
});

test('requestDeletion は受付済みで台帳に残し、自動では削除しない', () => {
  const environment = createReadyEnvironment();
  post(environment, fileRequest({}, 'data'));

  const result = post(environment, {
    action: 'requestDeletion',
    code: 'ABC123',
    request_id: 'request-1',
    scope: 'session',
    session_ids: ['11111111-2222-3333-4444-555555555555'],
    reason: '保護者からの申し出',
  });

  assert.equal(result.status, 'ok');
  assert.ok(result.received_at);

  const rows = rowsOf(environment, '削除依頼');
  assert.equal(rows.length, 1);
  assert.equal(rows[0].request_id, 'request-1');
  assert.equal(rows[0].scope, 'session');
  assert.equal(rows[0].session_ids, '11111111-2222-3333-4444-555555555555');
  assert.equal(rows[0].reason, '保護者からの申し出');
  assert.equal(rows[0].status, '受付済み');

  // ファイルは残ったまま（spec 10.3：自動では削除しない）。
  assert.equal(rowsOf(environment, '受信ファイル').length, 1);
  assert.equal(
    environment.root.folders
      .get('ABC123')
      .folders.get('99999999-8888-7777-6666-555555555555_さくら組')
      .folders.get('11111111-2222-3333-4444-555555555555').files.size,
    1
  );
});

test('requestDeletion は scope と session_ids を検査し、重複を弾く', () => {
  const environment = createReadyEnvironment();

  const badScope = post(environment, {
    action: 'requestDeletion',
    code: 'ABC123',
    request_id: 'request-1',
    scope: 'everything',
  });
  assert.equal(badScope.error_code, 'invalid_request');

  const noSessions = post(environment, {
    action: 'requestDeletion',
    code: 'ABC123',
    request_id: 'request-1',
    scope: 'session',
    session_ids: [],
  });
  assert.equal(noSessions.error_code, 'invalid_request');

  const request = {
    action: 'requestDeletion',
    code: 'ABC123',
    request_id: 'request-1',
    scope: 'facility',
  };
  assert.equal(post(environment, request).status, 'ok');
  assert.equal(post(environment, request).status, 'duplicate');
  assert.equal(rowsOf(environment, '削除依頼').length, 1);
});

test('getDeletionStatus は依頼ごとの状態を返す', () => {
  const environment = createReadyEnvironment();
  post(environment, {
    action: 'requestDeletion',
    code: 'ABC123',
    request_id: 'request-1',
    scope: 'facility',
  });
  post(environment, {
    action: 'requestDeletion',
    code: 'ABC123',
    request_id: 'request-2',
    scope: 'facility',
  });

  // 研究者が対応すると、シートの status が「対応済み」になる。
  const sheet = environment.spreadsheet.getSheetByName('削除依頼');
  sheet.rows[1][6] = '対応済み';

  const all = post(environment, { action: 'getDeletionStatus', code: 'ABC123' });
  assert.deepEqual(all.statuses, { 'request-1': 'handled', 'request-2': 'received' });

  const some = post(environment, {
    action: 'getDeletionStatus',
    code: 'ABC123',
    request_ids: ['request-2'],
  });
  assert.deepEqual(some.statuses, { 'request-2': 'received' });
});

test('ログシートには失敗と要所の成功だけを残す', () => {
  const environment = createReadyEnvironment();

  post(environment, { action: 'verifyCode', code: 'ABC123' });
  post(environment, fileRequest({}, 'data'));
  post(environment, fileRequest({ upload_id: 'upload-2', sha256: 'b'.repeat(64) }, 'data'));

  const rows = rowsOf(environment, 'ログ');
  const actions = rows.map((row) => `${row.action}:${row.status}`);
  assert.deepEqual(actions, ['verifyCode:ok', 'uploadFile:error']);
  assert.ok(String(rows[1].message).includes('checksum_mismatch'));
});

test('シートへの書き込みは排他制御の中で行う（spec 10.3）', () => {
  const environment = createReadyEnvironment();
  const before = environment.lock.acquired;

  post(environment, fileRequest({}, 'data'));

  assert.ok(environment.lock.acquired > before, 'ロックを取っていない');
  assert.equal(environment.lock.held, false, 'ロックを離していない');
});

test('想定外の例外は internal_error にしてログへ残す', () => {
  const environment = createEnvironment();
  // 台帳を初期化していないので、シートが無くて例外になる。
  const result = post(environment, { action: 'verifyCode', code: 'ABC123' });

  assert.equal(result.status, 'error');
  assert.equal(result.error_code, 'internal_error');
  assert.ok(result.message.includes('シート'));
});

test('session.json を送り直すと中身が新しくなる', () => {
  const environment = createReadyEnvironment();
  const base = {
    action: 'uploadSession',
    code: 'ABC123',
    session_id: '11111111-2222-3333-4444-555555555555',
    files: ['ABC123_11111111_noise.wav'],
  };
  const room = { room_id: '99999999-8888-7777-6666-555555555555', name: 'さくら組' };

  post(
    environment,
    Object.assign({}, base, {
      upload_id: 'session-1',
      metadata: { room: room, summary: { T20_mid: 0.5 } },
    })
  );
  post(
    environment,
    Object.assign({}, base, {
      upload_id: 'session-2',
      metadata: { room: room, summary: { T20_mid: 0.61 } },
    })
  );

  const saved = environment.root.folders
    .get('ABC123')
    .folders.get('99999999-8888-7777-6666-555555555555_さくら組')
    .folders.get('11111111-2222-3333-4444-555555555555')
    .files.get('ABC123_11111111_session.json');
  assert.equal(JSON.parse(Buffer.from(saved.bytes).toString('utf8')).summary.T20_mid, 0.61);
});
