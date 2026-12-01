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

アプリ名 `ReverbMeter` とバンドル ID `jp.example.reverbmeter` は**仮**（todo.md 段階 0）。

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
  （取得の実装は段階 8。いまは同梱の既定値だけを読む）
- `CONFIG_URL` はビルド設定で渡す（Info.plist の `ConfigURL` 経由）。空なら取得しない。
  **このリポジトリは公開なので、`CONFIG_URL` と送信先 URL はリポジトリに書かない。**
  ビルド時に外から与える（仕組みは段階 8 で作る）。置き場所は未定（todo.md 段階 0）。
- 設定 JSON の `params` は**変更したい項目だけ**を書けばよい。書かれていない項目は
  コード上の既定値（spec の初期値）のまま残る。
  - 信号処理のパラメータ：`ios/Packages/AcousticsCore/Sources/AcousticsCore/MeasurementParameters.swift`
  - 測定の進め方のパラメータ：`ios/ReverbMeter/Config/ConfigParameters.swift`

## 受信サーバー・検証プログラム

それぞれ [`server/apps-script/README.md`](server/apps-script/README.md)、
[`tools/README.md`](tools/README.md) を参照。

## 作業の進め方

`plan.md` の段階の順に進める。1回の依頼では原則1つの段階だけを扱い、終わったら該当する
チェックボックスを `[x]` にする。詳しくは [`docs/coding-rules.md`](docs/coding-rules.md)。
