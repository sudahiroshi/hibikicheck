/**
 * 共有ドライブへの保存（spec 10.3）。
 *
 * `DriveApp` に触れるのはこのファイルだけにする（spec 16.1）。
 * 保存先は `ROOT/{code}/{room_id}_{room_name}/{session_id}/`。
 */

/**
 * セッションの保存先フォルダを用意する。
 *
 * @param {string} code 参加コード
 * @param {string} roomId 部屋の識別子
 * @param {string} roomName 部屋の名前
 * @param {string} sessionId セッションの識別子
 * @returns {GoogleAppsScript.Drive.Folder} 保存先フォルダ
 */
function sessionFolder(code, roomId, roomName, sessionId) {
  const root = DriveApp.getFolderById(rootFolderId());
  const codeFolder = getOrCreateFolder(root, safeFolderName(code));
  const roomFolder = getOrCreateFolder(codeFolder, safeFolderName(`${roomId}_${roomName}`));
  return getOrCreateFolder(roomFolder, safeFolderName(sessionId));
}

/**
 * 名前の子フォルダを取る。無ければ作る。
 *
 * @param {GoogleAppsScript.Drive.Folder} parent 親フォルダ
 * @param {string} name フォルダ名
 * @returns {GoogleAppsScript.Drive.Folder} 子フォルダ
 */
function getOrCreateFolder(parent, name) {
  const existing = parent.getFoldersByName(name);
  if (existing.hasNext()) {
    return existing.next();
  }
  return parent.createFolder(name);
}

/**
 * 録音などのファイルを保存する。
 *
 * 同じ名前が既にあれば置き換えずにその ID を返す。録音は同じ名前なら同じ中身で、
 * 再送は取りこぼしの埋め合わせだけだから（spec 9.2）。
 *
 * @param {GoogleAppsScript.Drive.Folder} folder 保存先
 * @param {string} name ファイル名
 * @param {number[]} bytes 中身
 * @param {string} contentType MIME タイプ
 * @returns {string} Drive のファイル ID
 */
function saveFile(folder, name, bytes, contentType) {
  const existing = folder.getFilesByName(name);
  if (existing.hasNext()) {
    return existing.next().getId();
  }
  const blob = Utilities.newBlob(bytes, contentType || 'application/octet-stream', name);
  return folder.createFile(blob).getId();
}

/**
 * `session.json` を保存する。既にあれば中身を新しいものに書き換える。
 *
 * セッションは測定の途中でも送り直されうるので、最後に届いた内容を残す。
 *
 * @param {GoogleAppsScript.Drive.Folder} folder 保存先
 * @param {string} name ファイル名
 * @param {string} text JSON の文字列
 * @returns {string} Drive のファイル ID
 */
function saveJsonFile(folder, name, text) {
  const existing = folder.getFilesByName(name);
  if (existing.hasNext()) {
    const file = existing.next();
    file.setContent(text);
    return file.getId();
  }
  const blob = Utilities.newBlob(text, 'application/json', name);
  return folder.createFile(blob).getId();
}
/**
 * フォルダ名・ファイル名に使えない文字を置き換える。
 *
 * Drive 自体はほとんどの文字を許すが、取り出した後の扱いが面倒になるため、
 * パス区切りと制御文字を `_` にする。
 *
 * @param {string} name もとの名前
 * @returns {string} 安全な名前
 */
function safeFolderName(name) {
  const replaced = String(name)
    // eslint-disable-next-line no-control-regex
    .replace(/[\\/:*?"<>|\u0000-\u001f]/g, '_')
    .trim();
  return replaced === '' ? '_' : replaced;
}
