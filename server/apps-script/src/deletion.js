/**
 * 削除依頼（spec 9.3、10.3、11章）。
 *
 * **自動では削除しない。** 依頼を台帳に残すだけで、実際の削除は研究者が確認して
 * 行い、シートの `status` を「対応済み」にする。
 */

/** 削除依頼シートに書く状態。研究者が読む列なので日本語にする。 */
const DELETION_STATUS = {
  received: '受付済み',
  handled: '対応済み',
};

/**
 * 削除依頼を受け付ける（`requestDeletion`）。
 *
 * @param {Object} request 要求
 * @returns {Object} 応答
 */
function requestDeletion(request) {
  requireFields(request, ['code', 'request_id', 'scope']);
  requireActiveCode(request.code);
  if (request.scope !== 'session' && request.scope !== 'facility') {
    throw invalidRequest('scope は session か facility です');
  }
  const sessionIds = request.session_ids || [];
  if (request.scope === 'session' && sessionIds.length === 0) {
    throw invalidRequest('scope が session のときは session_ids が要ります');
  }

  return withLock(() => {
    const existing = findLedgerRow(SHEETS.deletions, 'request_id', request.request_id);
    if (existing) {
      return duplicateResult({ received_at: String(existing.received_at) });
    }
    const receivedAt = timestamp();
    appendLedgerRow(SHEETS.deletions, {
      received_at: receivedAt,
      request_id: request.request_id,
      code: request.code,
      scope: request.scope,
      session_ids: sessionIds.join(','),
      reason: request.reason || '',
      status: DELETION_STATUS.received,
    });
    return okResult({ received_at: receivedAt });
  });
}

/**
 * 削除依頼の状態を返す（`getDeletionStatus`）。
 *
 * 台帳に無い `request_id` は結果に含めない。アプリ側は届いていないものとして扱う。
 *
 * @param {Object} request 要求
 * @returns {Object} 応答
 */
function getDeletionStatus(request) {
  requireFields(request, ['code']);
  requireActiveCode(request.code);
  const requested = request.request_ids || [];

  const statuses = {};
  readLedgerRows(SHEETS.deletions)
    .filter((row) => String(row.code) === String(request.code))
    .forEach((row) => {
      const id = String(row.request_id);
      if (requested.length > 0 && requested.indexOf(id) < 0) {
        return;
      }
      statuses[id] = String(row.status) === DELETION_STATUS.handled ? 'handled' : 'received';
    });
  return okResult({ statuses: statuses });
}
