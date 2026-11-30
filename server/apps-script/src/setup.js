/**
 * 台帳スプレッドシートの初期化（spec 10.2）。
 *
 * Apps Script のエディタから `initializeLedger` を 1 度実行する。
 * 既にあるシートはそのままにして、足りないシートと列見出しだけを作る。
 */

/**
 * 台帳のシートと列見出しを用意する。
 *
 * @returns {string} 何をしたかの説明（エディタの実行ログに出る）
 */
function initializeLedger() {
  const spreadsheet = ledgerSpreadsheet();
  const created = [];
  const updated = [];

  Object.keys(SHEET_HEADERS).forEach((name) => {
    let sheet = spreadsheet.getSheetByName(name);
    if (!sheet) {
      sheet = spreadsheet.insertSheet(name);
      created.push(name);
    }
    const headers = SHEET_HEADERS[name];
    const current =
      sheet.getLastRow() > 0 ? sheet.getRange(1, 1, 1, headers.length).getValues()[0] : [];
    if (headers.join('\t') !== current.join('\t')) {
      sheet.getRange(1, 1, 1, headers.length).setValues([headers]);
      sheet.setFrozenRows(1);
      if (created.indexOf(name) < 0) {
        updated.push(name);
      }
    }
  });

  const message = `作成: ${created.join(', ') || 'なし'} / 見出しを更新: ${
    updated.join(', ') || 'なし'
  }`;
  console.log(message);
  return message;
}
