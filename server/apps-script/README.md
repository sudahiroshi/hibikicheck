# 受信サーバー（Google Apps Script）

仕様は `docs/spec.md` 9 章（API）と 10 章（サーバー）。

## 構成

```
src/appsscript.json   Apps Script のマニフェスト（ウェブアプリの設定、OAuth スコープ）
src/config.js         スクリプトプロパティと排他制御
src/responses.js      応答の組み立てとエラーコード
src/ledger.js         台帳スプレッドシートの読み書き（spec 10.2）
src/log.js            ログシートへの記録
src/codes.js          参加コードの照合と verifyCode
src/storage.js        共有ドライブへの保存
src/upload.js         uploadFile / uploadSession
src/deletion.js       requestDeletion / getDeletionStatus
src/setup.js          台帳スプレッドシートの初期化
src/main.js           doPost の振り分けと例外の扱い
test/harness.js       Apps Script のグローバルの偽物（テスト用）
test/server.test.js   各 action のテスト（spec 13.3）
.clasp.json.example   clasp の設定の見本。コピーして .clasp.json を作る（Git には入れない）
```

**Apps Script は `src/*.js` を 1 つのグローバル空間へ順に読み込みます。** `require` や
`import` は使えません。トップレベルの `const` から**ほかのファイルの関数は参照できない**
ので（読み込み順の問題）、関数の対応表は呼ばれたときに組み立てています（`main.js` の
`actionHandlers`）。

## 手元でのテスト

Apps Script の実行環境が無くてもテストできます。`test/harness.js` が `SpreadsheetApp`・
`DriveApp`・`Utilities`・`LockService`・`CacheService`・`PropertiesService` を
メモリ上の偽物に差し替え、`src/*.js` を本番と同じ順で読み込みます。

```sh
npm install
npm test      # node --test
npm run lint  # Prettier の体裁チェック
npm run format
```

テストで確かめているのは、各 action の正常系・異常系（無効なコード、チェックサム不一致、
重複、不明な action、壊れた JSON）、保存先のパスとファイル名、台帳の各シートに入る行、
`complete` の判定、排他制御です。Drive と Spreadsheet の本物の挙動、デプロイ、
Apps Script のリダイレクト応答は実物でしか確かめられません（下の「動作確認」）。

## 準備

1. 組織の Google Workspace のアカウントで Apps Script プロジェクトを作る（todo.md 段階 0）。
2. 共有ドライブに保存先フォルダと台帳スプレッドシートを作る（todo.md 段階 7）。
3. `cp .clasp.json.example .clasp.json` して `scriptId` を書く。
4. `npm install`
5. `npx clasp login`
6. `npm run push`

## スクリプトプロパティ

Apps Script のエディタ →「プロジェクトの設定」→「スクリプト プロパティ」で設定する。
**ID はリポジトリに入れない。**

| キー             | 内容                            |
| ---------------- | ------------------------------- |
| `ROOT_FOLDER_ID` | 共有ドライブの保存先フォルダ ID |
| `SPREADSHEET_ID` | 台帳スプレッドシートの ID       |

## 台帳の初期化

スクリプトプロパティを設定したあと、エディタで **`initializeLedger` を 1 度実行**する。
spec 10.2 の 5 つのシート（参加コード・受信ファイル・セッション・削除依頼・ログ）と
列見出しができる。既にあるシートの中身は消さない。

そのあと**参加コードシートに施設を登録**する。

| 列              | 内容                                      |
| --------------- | ----------------------------------------- |
| `code`          | 参加コード（英数字 6〜12 文字、spec 7.1） |
| `facility_name` | 施設名。`verifyCode` でアプリに返す       |
| `prefecture`    | 都道府県                                  |
| `city`          | 市区町村                                  |
| `active`        | 有効なら `TRUE`（チェックボックスでも可） |
| `note`          | 備考                                      |

## デプロイの設定（spec 10.1）

- 種類：ウェブアプリ
- 実行ユーザー：自分
- アクセス：全員
- 更新するときは**既存のデプロイを更新**して URL を変えない。

デプロイで得たウェブアプリの URL を、設定 JSON の `api_url` に書く（spec 9.1）。

## 動作確認（実物でしかできないこと）

デプロイ後、`curl` で確かめられる。`<URL>` はウェブアプリの URL。
Apps Script はリダイレクトを返すので `-L` を付ける。

```sh
curl -L -X POST '<URL>' \
  -H 'Content-Type: application/json' \
  -d '{"action":"verifyCode","code":"ABC123"}'
# => {"status":"ok","valid":true,"facility_name":"..."}
```

確認すること（`plan.md` 段階 7 の完了条件）

- [ ] `verifyCode` が登録した施設名を返す
- [ ] `uploadFile` でファイルが `ROOT/{code}/{room_id}_{room_name}/{session_id}/` に入る
- [ ] 受信ファイルシートに 1 行増える
- [ ] 同じ `upload_id` を送り直すと `duplicate` が返り、ファイルが増えない
- [ ] `sha256` を変えて送ると `checksum_mismatch` が返る
- [ ] 登録していないコードで送ると `invalid_code` が返る
- [ ] `uploadSession` でセッションシートに行ができ、`complete` が正しい
- [ ] 例外のときにログシートに記録が残る

## 知っておくこと

- **参加コードの判定は 5 分間保持される**（`CODE_CACHE_SECONDS`）。シートで `active` を
  `FALSE` にしても、効くまで最大 5 分かかる。急ぐ場合はデプロイを更新するとキャッシュも消える。
- **アクセスは「全員」**なので、URL を知っていれば誰でも POST できる（spec 10.1 の決定）。
  参加コードが唯一の関門になる。コードは関係者だけに配る。
- **`uploadFile` は排他制御の中で Drive への保存まで行う**ので、同時に送られた要求は順番に
  処理される。重複を確実に防ぐための割り切り（spec 10.3）。
- **削除依頼では何も消えない**（spec 10.3、11章）。研究者がシートを見て対応し、
  `status` を「対応済み」に書き換える。アプリはそれを `getDeletionStatus` で読む。
