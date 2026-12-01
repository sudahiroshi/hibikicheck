# 保育施設 残響時間測定アプリ

保育施設の部屋の残響特性を、保育士が iPhone で測定し、施設間で比較できるデータを集めるための
アプリと受信サーバー。

| 文書 | 内容 |
|---|---|
| [`docs/spec.md`](docs/spec.md) | 仕様書 |
| [`docs/plan.md`](docs/plan.md) | 実装プラン（段階の順に進める） |
| [`docs/todo.md`](docs/todo.md) | 人が決めること・行うこと |
| [`docs/coding-rules.md`](docs/coding-rules.md) | 開発ルール（spec 16 章の要約と運用） |

## リポジトリ構成

```
docs/                          仕様・プラン・開発ルール
ios/ReverbMeter.xcodeproj      Xcode プロジェクト
ios/ReverbMeter/               アプリ本体（App / Config / Infrastructure / Resources）
ios/Packages/AcousticsCore/    信号処理の Swift パッケージ（UI に依存しない）
server/apps-script/            受信サーバー（Google Apps Script、clasp で管理）
tools/                         パソコン上で動かす検証用プログラム（Julia）
analysis/                      将来の解析（Julia / Google Colab）
```

バンドル ID は `net.sudalab.hibikicheck`、ホーム画面の表示名は「響きチェック」。
`ReverbMeter` は内部の識別子（ターゲット名・モジュール名）で、利用者には見えない。

## 開発環境

| 必要なもの | 版 | 備考 |
|---|---|---|
| Xcode | 27 以降 | iOS 17.0 以上を対象にする |
| Swift | 6.x（Xcode 同梱） | `swift-format` も Xcode に同梱 |
| Julia | 1.9 以降 | `tools/` 用。Apple Silicon では **arm64 版**を入れる |
| Node.js | 20 以降 | `server/apps-script/` の clasp 用 |

シミュレータで動かすには、Xcode の Settings → Components から **iOS のシミュレータランタイム**を
入れておく（Xcode を入れただけでは含まれない）。

## ビルドと実行

Xcode で `ios/ReverbMeter.xcodeproj` を開き、スキームを選んで実行する。コマンドラインからは：

```sh
# シミュレータ向けにビルド
xcodebuild -project ios/ReverbMeter.xcodeproj -scheme ReverbMeter \
  -configuration Debug -destination 'generic/platform=iOS Simulator' build
```

### スキームとビルド構成

| スキーム | 実行 | アーカイブ | 検証機能（`DEV_TOOLS`） |
|---|---|---|---|
| `ReverbMeter` | Debug | Release | 実行時のみ有効。Release では**コードごと除外** |
| `ReverbMeter-Dev` | Debug | DevRelease | 常に有効（開発者向けの配布用） |

検証機能（spec 15 章）は `#if DEV_TOOLS` で囲む。

## テスト

```sh
# 信号処理のテスト（macOS で実行できる）
cd ios/Packages/AcousticsCore && swift test
```

## 整形と確認

```sh
# 整形（書き換える）
xcrun swift-format format -i --configuration .swift-format -r ios

# 確認のみ
xcrun swift-format lint --configuration .swift-format -r -s ios
```

## 設定の仕組み（spec 9.1）

- アプリは起動時に `CONFIG_URL` から設定 JSON を取得する。取得できない場合は前回取得分、
  それも無ければ**同梱の既定値** `ios/ReverbMeter/Resources/default-config.json` を使う。
  取得に失敗してもアプリは止まらない（通信の無い現場でも測定を始められるようにするため）。
- 公開している設定 JSON は `docs/config.json`。GitHub Pages で次の URL に出ている。

  <https://sudahiroshi.github.io/hibikicheck/config.json>

  **送信先を変えるときは、このファイルを直して push するだけでよい**（アプリの配り直しは不要）。
- `CONFIG_URL` は `ios/Config/Base.xcconfig` に書いてある。
  **URL は公開してよいものとして扱う**（todo.md 段階 7 の決定）。無関係な接続は
  参加コードで弾く。手元だけ別の設定で試したいときは `Local.xcconfig` で上書きする（下記）。
- 設定 JSON の `params` は**変更したい項目だけ**を書けばよい。書かれていない項目は
  コード上の既定値（spec の初期値）のまま残る。
  - 信号処理のパラメータ：`ios/Packages/AcousticsCore/Sources/AcousticsCore/MeasurementParameters.swift`
  - 測定の進め方のパラメータ：`ios/ReverbMeter/Config/ConfigParameters.swift`
- `min_app_version` より古い場合は開始画面で更新を促す。測定も送信もできる（todo.md 段階 8）。

### 手元だけ別の設定を使う

```sh
cp ios/Config/Local.xcconfig.example ios/Config/Local.xcconfig
```

`Local.xcconfig` の `CONFIG_URL` を書き換える。`Base.xcconfig` が `#include?` で
読み込むので、ここに書いた値が優先される。`Local.xcconfig` は `.gitignore` 済み。

xcconfig では `//` がコメントの開始になるため、URL は `$(SLASH)` 経由で書く。

```
CONFIG_URL = https:$(SLASH)$(SLASH)example.org$(SLASH)hibikicheck$(SLASH)config.json
```

環境変数（`export CONFIG_URL=...`）は効かない。Xcode のビルド設定とシェルの環境変数は
別の仕組みで、Xcode.app はシェルの環境を引き継がないため。

## 送信（spec 9.2）

測定が終わると、セッション単位のキューがバックグラウンド転送で送る。

- 送信順は **WAV を 1 つずつ → 最後に `session.json`**
- 途中経過は `Sessions/{session_id}/upload.json` に残す。アプリが終了しても続きから送れる
- ファイルごとの `upload_id` は一度決めたら変えない。再送はサーバーが `duplicate` を返す
- 失敗は指数バックオフで再試行（初回 30 s、上限 1 時間）
- 参加コードが無効だった場合だけは自動の再試行を止め、画面で知らせる
- 送信が完了してから `audio_retention_days`（初期値 7）日で、端末の音声を消す（spec 8.1）

## 受信サーバー・検証プログラム

それぞれ [`server/apps-script/README.md`](server/apps-script/README.md)、
[`tools/README.md`](tools/README.md) を参照。

## 作業の進め方

`plan.md` の段階の順に進める。1回の依頼では原則1つの段階だけを扱い、終わったら該当する
チェックボックスを `[x]` にする。詳しくは [`docs/coding-rules.md`](docs/coding-rules.md)。
