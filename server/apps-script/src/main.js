/**
 * 受信サーバーの入口（spec 9.3、10.3）。
 *
 * すべての要求は POST、本文は JSON、`action` で処理を振り分ける。
 * 応答も JSON で、`status` は "ok" / "duplicate" / "error" のいずれか。
 *
 * 各 action の中身は段階 7 で実装する。ここでは振り分けと応答の形だけを決めている。
 */

/** action 名と処理の対応（spec 9.3）。 */
const ACTIONS = {
  verifyCode: notImplemented,
  uploadFile: notImplemented,
  uploadSession: notImplemented,
  requestDeletion: notImplemented,
  getDeletionStatus: notImplemented,
};

/**
 * ウェブアプリの POST を受ける。
 *
 * @param {GoogleAppsScript.Events.DoPost} e 要求
 * @returns {GoogleAppsScript.Content.TextOutput} JSON の応答
 */
function doPost(e) {
  let request;
  try {
    request = JSON.parse((e && e.postData && e.postData.contents) || '{}');
  } catch (error) {
    return jsonResponse({ status: 'error', error_code: 'invalid_json', message: String(error) });
  }

  const handler = Object.prototype.hasOwnProperty.call(ACTIONS, request.action)
    ? ACTIONS[request.action]
    : null;
  if (!handler) {
    return jsonResponse({
      status: 'error',
      error_code: 'unknown_action',
      message: 'action が不明です',
    });
  }

  try {
    return jsonResponse(handler(request));
  } catch (error) {
    // 例外はログシートに記録する（段階 7 で実装）。
    return jsonResponse({
      status: 'error',
      error_code: 'internal_error',
      message: String(error),
    });
  }
}

/**
 * 未実装の action。
 *
 * @param {Object} request 要求
 * @returns {Object} 応答
 */
function notImplemented(request) {
  return {
    status: 'error',
    error_code: 'not_implemented',
    message: `${request.action} は段階 7 で実装します`,
  };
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
