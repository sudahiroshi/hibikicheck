/**
 * 参加コードの照合（spec 9.3、10.3）。
 *
 * すべての action で有効かどうかを確かめる。毎回シートを読むと、1 セッションで
 * 数十回の読み込みになるので、結果を `CacheService` に少しの間だけ持っておく。
 * 無効にしてから効くまで最大 `CODE_CACHE_SECONDS` かかる（手順書に明記する）。
 */

/**
 * 参加コードを台帳から探す。
 *
 * @param {string} code 参加コード
 * @returns {Object|null} `{ code, facilityName, active }`。登録が無ければ null
 */
function findParticipationCode(code) {
  const cache = CacheService.getScriptCache();
  const key = `code:${code}`;
  const cached = cache.get(key);
  if (cached) {
    const value = JSON.parse(cached);
    return value.found ? value.record : null;
  }

  const row = findLedgerRow(SHEETS.codes, 'code', code);
  const record = row
    ? {
        code: String(row.code),
        facilityName: String(row.facility_name || ''),
        active: isTruthy(row.active),
      }
    : null;
  cache.put(key, JSON.stringify({ found: !!record, record: record }), CODE_CACHE_SECONDS);
  return record;
}

/**
 * 参加コードが有効であることを確かめる。
 *
 * @param {string} code 参加コード
 * @returns {Object} 参加コードの記録
 * @throws {Error} 無効な場合（`invalid_code`）
 */
function requireActiveCode(code) {
  const record = findParticipationCode(code);
  if (!record || !record.active) {
    throw requestError(ERROR_CODES.invalidCode, '参加コードが無効です');
  }
  return record;
}

/**
 * シートの値を真偽にする。
 *
 * チェックボックスなら真偽値、手入力なら「TRUE」「有効」「1」などが来る。
 *
 * @param {*} value シートの値
 * @returns {boolean} 有効か
 */
function isTruthy(value) {
  if (typeof value === 'boolean') {
    return value;
  }
  const text = String(value).trim().toLowerCase();
  return text === 'true' || text === '1' || text === 'yes' || text === '有効' || text === 'o';
}

/**
 * 参加コードを照合する（`verifyCode`、spec 9.3）。
 *
 * 無効なコードでも `error` ではなく `valid: false` を返す。アプリは入力の途中で
 * 呼ぶため、失敗ではなく判定として扱う。
 *
 * @param {Object} request 要求
 * @returns {Object} 応答
 */
function verifyCode(request) {
  requireFields(request, ['code']);
  const record = findParticipationCode(request.code);
  if (!record || !record.active) {
    return okResult({ valid: false });
  }
  return okResult({ valid: true, facility_name: record.facilityName });
}
