/**
 * スクリプトプロパティの読み出し（spec 10.1）。
 *
 * 共有ドライブのフォルダ ID と台帳スプレッドシートの ID は環境ごとに違うので、
 * コードには書かずスクリプトプロパティに置く。
 */

/** 参加コードの照合結果を持っておく長さ [s]（spec 10.3）。 */
const CODE_CACHE_SECONDS = 300;

/** シートへの書き込みを待つ上限 [ms]（spec 10.3）。 */
const LOCK_WAIT_MS = 30000;

/**
 * スクリプトプロパティを読む。
 *
 * @param {string} key キー
 * @returns {string} 値
 * @throws {Error} 設定されていない場合
 */
function requiredProperty(key) {
  const value = PropertiesService.getScriptProperties().getProperty(key);
  if (!value) {
    throw new Error(`スクリプトプロパティ ${key} が設定されていません`);
  }
  return value;
}

/**
 * 共有ドライブの保存先フォルダ ID。
 *
 * @returns {string} フォルダ ID
 */
function rootFolderId() {
  return requiredProperty('ROOT_FOLDER_ID');
}

/**
 * 台帳スプレッドシートの ID。
 *
 * @returns {string} スプレッドシート ID
 */
function spreadsheetId() {
  return requiredProperty('SPREADSHEET_ID');
}

/**
 * シートへの書き込みを排他制御しながら処理を行う（spec 10.3）。
 *
 * `uploadFile` では重複判定・Drive への保存・台帳への追記をまとめて守る。
 * 分けると、同じ `upload_id` の要求が同時に来たときに二重に保存されうる。
 *
 * @param {function(): T} body 排他制御の中で行う処理
 * @returns {T} 処理の戻り値
 * @template T
 */
function withLock(body) {
  const lock = LockService.getScriptLock();
  lock.waitLock(LOCK_WAIT_MS);
  try {
    return body();
  } finally {
    lock.releaseLock();
  }
}
