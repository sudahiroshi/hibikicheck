/**
 * 台帳スプレッドシート（spec 10.2）の読み書き。
 *
 * `SpreadsheetApp` に触れるのはこのファイルだけにして、ほかの処理は
 * シート名と列名だけを知っていればよいようにする（spec 16.1）。
 */

/** シート名（spec 10.2）。 */
const SHEETS = {
  codes: '参加コード',
  files: '受信ファイル',
  sessions: 'セッション',
  deletions: '削除依頼',
  logs: 'ログ',
};

/** シートごとの列見出し（spec 10.2）。並びがそのまま列の順になる。 */
const SHEET_HEADERS = {
  参加コード: ['code', 'facility_name', 'prefecture', 'city', 'active', 'note'],
  受信ファイル: [
    'received_at',
    'upload_id',
    'code',
    'session_id',
    'file_name',
    'size',
    'sha256',
    'drive_file_id',
  ],
  セッション: [
    'received_at',
    'session_id',
    'code',
    'facility_name',
    'room_id',
    'room_name',
    'usage',
    'mode',
    'volume_m3',
    'T20_mid',
    'complete',
    'practice',
  ],
  削除依頼: [
    'received_at',
    'request_id',
    'code',
    'scope',
    'session_ids',
    'reason',
    'status',
    'handled_at',
    'handled_by',
  ],
  ログ: ['timestamp', 'action', 'code', 'status', 'message'],
};

/**
 * 台帳スプレッドシートを開く。
 *
 * @returns {GoogleAppsScript.Spreadsheet.Spreadsheet} スプレッドシート
 */
function ledgerSpreadsheet() {
  return SpreadsheetApp.openById(spreadsheetId());
}

/**
 * 名前でシートを取る。
 *
 * @param {string} name シート名
 * @returns {GoogleAppsScript.Spreadsheet.Sheet} シート
 * @throws {Error} シートが無い場合（初期化がまだ）
 */
function ledgerSheet(name) {
  const sheet = ledgerSpreadsheet().getSheetByName(name);
  if (!sheet) {
    throw new Error(`シート「${name}」がありません。initializeLedger を実行してください`);
  }
  return sheet;
}

/**
 * シートの中身を、列見出しをキーにしたオブジェクトの配列で返す。
 *
 * @param {string} name シート名
 * @returns {Object[]} 行ごとのオブジェクト（`_row` は 1 始まりの行番号）
 */
function readLedgerRows(name) {
  const sheet = ledgerSheet(name);
  const lastRow = sheet.getLastRow();
  const headers = SHEET_HEADERS[name];
  if (lastRow < 2) {
    return [];
  }
  const values = sheet.getRange(2, 1, lastRow - 1, headers.length).getValues();
  return values.map((row, index) => {
    const record = { _row: index + 2 };
    headers.forEach((header, column) => {
      record[header] = row[column];
    });
    return record;
  });
}

/**
 * 条件に合う最初の行を返す。
 *
 * @param {string} name シート名
 * @param {string} column 列見出し
 * @param {*} value 探す値
 * @returns {Object|null} 行のオブジェクト。無ければ null
 */
function findLedgerRow(name, column, value) {
  const rows = readLedgerRows(name);
  for (let index = 0; index < rows.length; index += 1) {
    if (String(rows[index][column]) === String(value)) {
      return rows[index];
    }
  }
  return null;
}

/**
 * 行を 1 つ足す。
 *
 * @param {string} name シート名
 * @param {Object} record 列見出しをキーにした値
 */
function appendLedgerRow(name, record) {
  const headers = SHEET_HEADERS[name];
  ledgerSheet(name).appendRow(headers.map((header) => valueFor(record, header)));
}

/**
 * 行を書き換える。
 *
 * @param {string} name シート名
 * @param {number} row 1 始まりの行番号
 * @param {Object} record 列見出しをキーにした値
 */
function updateLedgerRow(name, row, record) {
  const headers = SHEET_HEADERS[name];
  const values = headers.map((header) => valueFor(record, header));
  ledgerSheet(name).getRange(row, 1, 1, headers.length).setValues([values]);
}

/**
 * 記録に無い列は空欄にする。
 *
 * @param {Object} record 列見出しをキーにした値
 * @param {string} header 列見出し
 * @returns {*} 書き込む値
 */
function valueFor(record, header) {
  const value = record[header];
  return value === undefined || value === null ? '' : value;
}

/**
 * 台帳に書く時刻の文字列（ISO 8601、日本時間）。
 *
 * @param {Date} [date] 時刻。省略すると現在時刻
 * @returns {string} 時刻の文字列
 */
function timestamp(date) {
  return Utilities.formatDate(date || new Date(), 'Asia/Tokyo', "yyyy-MM-dd'T'HH:mm:ssXXX");
}
