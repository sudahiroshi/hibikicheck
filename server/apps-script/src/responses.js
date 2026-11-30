/**
 * 応答の組み立て（spec 9.1）。
 *
 * `status` は "ok" / "duplicate" / "error" のいずれか。失敗のときは `error_code` で
 * 種類を示す。アプリ側は `error_code` を見て再試行するかどうかを決める。
 */

/** 失敗の種類（spec 9.1、10.3）。 */
const ERROR_CODES = {
  invalidJson: 'invalid_json',
  unknownAction: 'unknown_action',
  invalidRequest: 'invalid_request',
  invalidCode: 'invalid_code',
  checksumMismatch: 'checksum_mismatch',
  fileTooLarge: 'file_too_large',
  internalError: 'internal_error',
};

/** 1回の要求で受け取れるファイルの上限 [byte]（spec 9.3）。 */
const MAX_FILE_BYTES = 10 * 1024 * 1024;

/**
 * 要求が受け付けられたことを表す応答。
 *
 * @param {Object} [extra] 追加の項目
 * @returns {Object} 応答
 */
function okResult(extra) {
  return Object.assign({ status: 'ok' }, extra || {});
}

/**
 * 同じものを受け取り済みであることを表す応答（spec 9.2：成功として扱う）。
 *
 * @param {Object} [extra] 追加の項目
 * @returns {Object} 応答
 */
function duplicateResult(extra) {
  return Object.assign({ status: 'duplicate' }, extra || {});
}

/**
 * 失敗の応答。
 *
 * @param {string} errorCode 失敗の種類（`ERROR_CODES`）
 * @param {string} message 説明
 * @returns {Object} 応答
 */
function errorResult(errorCode, message) {
  return { status: 'error', error_code: errorCode, message: message };
}

/**
 * 利用者の入力が足りない・おかしいことを表す失敗。
 *
 * `doPost` がこれを捕まえて `invalid_request` の応答にする。
 *
 * @param {string} message 説明
 * @returns {Error} 投げる例外
 */
function invalidRequest(message) {
  const error = new Error(message);
  error.errorCode = ERROR_CODES.invalidRequest;
  return error;
}

/**
 * 失敗の種類を持つ例外を作る。
 *
 * @param {string} errorCode 失敗の種類（`ERROR_CODES`）
 * @param {string} message 説明
 * @returns {Error} 投げる例外
 */
function requestError(errorCode, message) {
  const error = new Error(message);
  error.errorCode = errorCode;
  return error;
}

/**
 * 要求に必須の項目があることを確かめる。
 *
 * @param {Object} request 要求
 * @param {string[]} names 必須の項目名
 * @throws {Error} 足りない場合
 */
function requireFields(request, names) {
  const missing = names.filter((name) => {
    const value = request[name];
    return value === undefined || value === null || value === '';
  });
  if (missing.length > 0) {
    throw invalidRequest(`${missing.join(', ')} がありません`);
  }
}

/**
 * オブジェクトを JSON の応答に変換する。
 *
 * @param {Object} body 応答の中身
 * @returns {GoogleAppsScript.Content.TextOutput} 応答
 */
function jsonResponse(body) {
  return ContentService.createTextOutput(JSON.stringify(body)).setMimeType(
    ContentService.MimeType.JSON
  );
}
