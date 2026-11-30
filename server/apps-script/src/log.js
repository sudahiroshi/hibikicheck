/**
 * ログシートへの記録（spec 10.3）。
 *
 * 失敗と `duplicate` は必ず残す。成功は `verifyCode` / `uploadSession` /
 * `requestDeletion` / `getDeletionStatus` だけにする。`uploadFile` の成功まで
 * 残すと 1 セッションで数十行になり、受信ファイルシートと内容も重なるため。
 */

/** 成功も記録する action（spec 10.3）。 */
const LOGGED_SUCCESS_ACTIONS = [
  'verifyCode',
  'uploadSession',
  'requestDeletion',
  'getDeletionStatus',
];

/**
 * 処理の結果をログシートに残す。
 *
 * 記録に失敗しても応答は返したいので、例外は外に出さない。
 *
 * @param {string} action action 名
 * @param {string} code 参加コード
 * @param {string} status 結果（ok / duplicate / error）
 * @param {string} message 説明
 */
function logEvent(action, code, status, message) {
  if (status === 'ok' && LOGGED_SUCCESS_ACTIONS.indexOf(action) < 0) {
    return;
  }
  try {
    appendLedgerRow(SHEETS.logs, {
      timestamp: timestamp(),
      action: action,
      code: code,
      status: status,
      message: message,
    });
  } catch (error) {
    // ログに残せないこと自体は応答に影響させない。
    console.error(`ログを記録できません: ${error}`);
  }
}
