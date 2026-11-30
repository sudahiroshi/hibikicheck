# 受信サーバー（Google Apps Script）

仕様は `docs/spec.md` 9 章（API）と 10 章（サーバー）。中身の実装は `plan.md` 段階 7 で行う。

## 構成

```
src/appsscript.json   Apps Script のマニフェスト（ウェブアプリの設定、OAuth スコープ）
src/main.js           doPost の振り分けと JSON 応答（段階 0 の骨組み）
.clasp.json.example   clasp の設定の見本。コピーして .clasp.json を作る（Git には入れない）
```

## 準備

1. 組織の Google Workspace のアカウントで Apps Script プロジェクトを作る（todo.md 段階 0）。
2. `cp .clasp.json.example .clasp.json` して `scriptId` を書く。
3. `npm install`
4. `npx clasp login`

## よく使うコマンド

```sh
npm run push     # ローカルの src を Apps Script へ送る
npm run pull     # Apps Script の内容を取り込む
npm run open     # ブラウザでエディタを開く
npm run deploy   # デプロイ（既存のデプロイを更新して URL を保つ、spec 10.1）
```

## スクリプトプロパティ（段階 7 で設定）

| キー | 内容 |
|---|---|
| `ROOT_FOLDER_ID` | 共有ドライブの保存先フォルダ ID |
| `SPREADSHEET_ID` | 台帳スプレッドシートの ID |

## デプロイの設定（spec 10.1）

- 種類：ウェブアプリ
- 実行ユーザー：自分
- アクセス：全員
- 更新するときは**既存のデプロイを更新**して URL を変えない。
