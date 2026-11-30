/**
 * 受信サーバーの入口（spec 9.3、10.3）。
 *
 * すべての要求は POST、本文は JSON、`action` で処理を振り分ける。
 * 応答も JSON で、`status` は "ok" / "duplicate" / "error" のいずれか。
 */

/**
 * action 名と処理の対応（spec 9.3）。
 *
 * Apps Script はファイルを 1 つのグローバル空間に順に読み込むので、
 * トップレベルの `const` からほかのファイルの関数は参照できない。
 * そのため対応表は呼ばれたときに組み立てる。
 *
 * @returns {Object} action 名から処理への対応
 */
function actionHandlers() {
  return {
    verifyCode: verifyCode,
    uploadFile: uploadFile,
    uploadSession: uploadSession,
    requestDeletion: requestDeletion,
    getDeletionStatus: getDeletionStatus,
  };
}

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
    return jsonResponse(errorResult(ERROR_CODES.invalidJson, String(error)));
  }
  return jsonResponse(handleRequest(request));
}

/**
 * 要求を処理して応答の中身を作る。
 *
 * 例外はここで応答に変える。`errorCode` を持つ例外は利用者に伝える失敗、
 * それ以外は想定外の失敗として `internal_error` にする（spec 10.3）。
 *
 * @param {Object} request 要求
 * @returns {Object} 応答の中身
 */
function handleRequest(request) {
  const action = request && request.action;
  const handlers = actionHandlers();
  if (!Object.prototype.hasOwnProperty.call(handlers, action)) {
    const result = errorResult(ERROR_CODES.unknownAction, 'action が不明です');
    logEvent(String(action), '', result.status, result.message);
    return result;
  }

  const code = (request && request.code) || '';
  try {
    const result = handlers[action](request);
    logEvent(action, code, result.status, '');
    return result;
  } catch (error) {
    const errorCode = error && error.errorCode ? error.errorCode : ERROR_CODES.internalError;
    const message = String((error && error.message) || error);
    if (errorCode === ERROR_CODES.internalError) {
      console.error(`${action} で例外: ${(error && error.stack) || error}`);
    }
    const result = errorResult(errorCode, message);
    logEvent(action, code, result.status, `${errorCode}: ${message}`);
    return result;
  }
}
