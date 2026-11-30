# 開発ルール（coding-rules.md）

- 正本は `spec.md` 16 章。ここは**日々の作業で参照する要約**と、段階 0 で決めた具体的な運用を書く。
- ルールの内容が食い違う場合は `spec.md` 16 章が優先する。変更したい場合は `spec.md` を直す。

---

## 1. 設計

| 守ること | 具体的にどうするか |
|---|---|
| 責務を分ける | 画面（View）／画面の状態と操作（ViewModel）／業務ロジック／信号処理（`AcousticsCore`）／外部とのやり取り（`Infrastructure`）を別の型・別のファイルに置く。View に業務ロジックと信号処理を書かない |
| 1つの型・1つのメソッドは1つの責務 | 目安：メソッド 40 行、型 300 行を超えたら分割を検討する |
| 差し替え可能にする | 外部とのやり取りは protocol（`AudioIO`、`UploadClient`、`SessionStore`、`PeerLink`、`ConfigProvider`）で抽象化し、依存性注入で渡す |
| 値の直書きをしない | 周波数・時間・しきい値は `MeasurementParameters`（`AcousticsCore`）か `ConfigParameters`（アプリ）に置き、設定 JSON で変更できるようにする |
| データは値型 | `struct` / `enum` を基本にし、測定の進行は状態機械（enum）で表す |
| エラーは型で表す | 種類ごとに enum を定義する。利用者向けの案内文への変換は表示層で行い、エラー型に文面を持たせない |
| 非同期処理 | Swift Concurrency（async/await、actor）を使う。オーディオスレッドではメモリ確保とロックを避ける |
| 重複を避ける | ただし検証用の方法 2（spec 5.1.2）と `/tools` の独立検証（spec 15.6）は、検証の独立性のため本番の実装と共有しない |

## 2. 命名とコメント

- 型・メソッド・変数は役割が分かる英語名。略語は一般的なもの（IR、FFT、RT、ESS、EDT）に限る。
- 回答・コミットメッセージ・ドキュメント・コードコメントは日本語。技術用語とコード識別子は原語のまま。
- 公開する型・メソッドにはドキュメンテーションコメントを付ける（`swift-format` の `AllPublicDeclarationsHaveDocumentation` で確認する）。
- 信号処理には式と、参照した文献・規格（ISO 3382-2、IEC 61260 など）をコメントで示す。
- 仕様に対応する箇所には `spec 5.4` のように節番号を書く。未決の値には `todo.md 段階 N` を添える。

## 3. 配置

```
ios/ReverbMeter/App              アプリの入口と画面
ios/ReverbMeter/Config          設定の読み込み（spec 9.1）
ios/ReverbMeter/Infrastructure  外部とのやり取りの protocol と実装
ios/Packages/AcousticsCore      信号処理（UI に依存しない。macOS でテストできる）
server/apps-script              受信サーバー（spec 10）
tools                           パソコン上で動かす検証用プログラム（Julia）
analysis                        将来の解析（Julia）
```

- `ios/ReverbMeter` はフォルダ同期グループ（Xcode 16 以降）。**ファイルを置くだけでターゲットに入る**ので、`project.pbxproj` を編集する必要はない。
- 例外は `Info.plist` のみ（ビルド設定から参照するため、同期グループの対象から外してある）。

## 4. ビルド構成

| 構成 | 最適化 | `DEV_TOOLS` | 用途 |
|---|---|---|---|
| `Debug` | なし | 有効 | 日常の開発 |
| `DevRelease` | あり | 有効 | 開発者向けの配布（検証機能つき） |
| `Release` | あり | **無効** | TestFlight・App Store |

- 検証機能（spec 15）は `#if DEV_TOOLS` で囲み、Release 構成ではコードごと除外する。
- ビルド設定・条件コンパイルの判定は `BuildEnvironment` に集約し、各所に散らさない。

## 5. テスト

- 業務ロジックと信号処理には自動テストを書く。機能を追加するときはテストも追加する。
- `AcousticsCore` のテストは macOS で実行できること（実機・シミュレータを必要としない）。
- 期待値には spec の節番号を書き、仕様が変わったときにどのテストを直すか分かるようにする。

## 6. 使用言語

- iOS アプリ：Swift。受信サーバー：Google Apps Script（JavaScript）。
- **パソコン上で動かすプログラムに Python を使わない。** 信号処理・数値計算・解析は Julia、ファイル操作やビルド補助は Node.js または Ruby。

## 7. 作業の進め方

- `plan.md` の段階の順に進め、1回の依頼では原則1つの段階だけを扱う。終わったらチェックボックスを `[x]` にする。
- 人の判断が必要な点は `spec.md` の初期値で実装を進め、`todo.md` の該当項目を示して報告する。
- 仕様と実装が食い違う場合は、勝手に仕様を変えず、報告して確認を求める。
- 機能単位でコミットし、無関係な変更を混ぜない。コミット前に差分を読み、秘匿情報が無いことを確認する。
