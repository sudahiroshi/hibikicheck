# 配布の手順（TestFlight）

保育士さんへ配るまでの手順。`plan.md` 段階 10 の完了条件に対応する。

> **先に決めること**（`todo.md` 段階 0、10）
>
> - Apple Developer Program の登録区分（個人 / 組織）と登録
> - バンドル ID（いまは仮の `jp.example.reverbmeter`）
> - アプリの表示名（いまは仮の「響きチェック」）
> - アプリアイコンの絵柄（いまは仮のものが入っている）
>
> **これらが決まるまで TestFlight には上げられない。**コードの作業は値に依存しないので、
> 先に進めてよい。

---

## 1. 仮の値を確定した値へ差し替える

| 場所 | 設定 | いまの値 |
|---|---|---|
| `ios/ReverbMeter.xcodeproj/project.pbxproj` | `PRODUCT_BUNDLE_IDENTIFIER` | `jp.example.reverbmeter` |
| 同上 | `DEVELOPMENT_TEAM` | **未設定** |
| 同上 | `MARKETING_VERSION` | `0.1.0` |
| `ios/Config/Base.xcconfig` | `APP_DISPLAY_NAME` | `響きチェック` |
| `ios/ReverbMeter/Assets.xcassets/AppIcon.appiconset/AppIcon.png` | アイコン | 仮（`tools/bin/make-icon.mjs` で生成） |

バンドル ID はテスト用ターゲット（`...tests`）にもあるので、あわせて変える。

アイコンを差し替えるときは **1024×1024 の PNG、透明なし**。角丸は iOS が付けるので、
四角いまま用意する。

## 2. 署名の設定

1. Xcode で `ios/ReverbMeter.xcodeproj` を開く。
2. ターゲット `ReverbMeter` → **Signing & Capabilities**。
3. **Team** に組織のチームを選ぶ。
4. **Automatically manage signing** を有効にする。

`ReverbMeterTests` ターゲットにも同じチームを設定する。

## 3. Release 構成の確認（spec 15.1）

**開発者向けの機能が配布版に入らないこと**を確かめる。

```sh
bash tools/bin/check-release-build.sh
```

`DeveloperMenuView` などの型が実行ファイルに含まれていないことと、Release 構成で
`DEV_TOOLS` が定義されていないことを確かめる。終了コード 0 なら問題なし。

**配布用のビルドを作る前に必ず実行すること。**

## 4. 設定 JSON の確認（spec 9.1）

配布版は `ios/Config/Base.xcconfig` の `CONFIG_URL` から設定を取る。

<https://sudahiroshi.github.io/hibikicheck/config.json>

- `api_url` が**本番の**ウェブアプリを指しているか
- `min_app_version` がこれから配る版以下になっているか
  （大きいと、配った直後に「更新してください」と出てしまう）
- `privacy_policy_url` と `contact` が入っているか（`todo.md` 段階 9）

`ios/Config/Local.xcconfig` を作ってあると**そちらが優先される**。配布用のビルドの前に
消すか、中身が正しいか確かめること。

## 5. アーカイブ

```sh
xcodebuild -project ios/ReverbMeter.xcodeproj -scheme ReverbMeter \
  -configuration Release -destination 'generic/platform=iOS' \
  -archivePath build/ReverbMeter.xcarchive archive
```

Xcode から行う場合は、上部の実行先を **Any iOS Device** にしてから
**Product → Archive**。

> スキームは `ReverbMeter`（`ReverbMeter-Dev` ではない）。
> `ReverbMeter-Dev` は `DEV_TOOLS` が有効な開発者向けのスキーム。

## 6. App Store Connect へ上げる

1. Xcode の **Window → Organizer** でアーカイブを選ぶ。
2. **Distribute App** → **TestFlight & App Store** → **Upload**。
3. 署名は **Automatically manage signing** のまま進める。

初回は App Store Connect にアプリのレコードを作る必要がある。
<https://appstoreconnect.apple.com> → マイ App → 新規 App。
バンドル ID は手順 1 で確定したものを選ぶ。

## 7. 輸出コンプライアンス

アップロード後、App Store Connect で暗号化についての質問に答える。

このアプリは **HTTPS を使うだけ**で、独自の暗号化は実装していない。
通常は「App は暗号化を使用していますか？」→ はい →
「標準の暗号化のみ（HTTPS など）」→ 免除に該当、となる。

毎回聞かれるのを避けるには、`Info.plist` に
`ITSAppUsesNonExemptEncryption = NO` を足す。

## 8. 外部テストグループ

1. App Store Connect → TestFlight → **グループ** を作る（例：パイロット施設）。
2. ビルドをグループに追加する。
3. **ベータ版の審査**に出す（外部テスターへ配るには審査が要る。1〜2 日）。
4. 審査が通ったら、**公開リンク**を有効にする。

公開リンクを使うと、テスターの Apple ID を 1 件ずつ登録せずに済む。
保育士さんへは**リンクの QR コード**を配るのが確実（`todo.md` 段階 10）。

> **ベータ版の審査でつまずきやすい点**
>
> - **マイクを使う理由**が審査員に伝わること。`NSMicrophoneUsageDescription` は
>   設定済みだが、「テスト時の注意」欄にも測定の流れを書いておく
> - **参加コードが要る**こと。審査員が試せるよう、**審査用の参加コードを 1 つ用意して
>   「テスト時の注意」に書く**。これが無いと先へ進めず差し戻される
> - 研究目的であることと、データの送り先（組織の共有ドライブ）を書く

## 9. 配布の前に確かめること

- [ ] `bash tools/bin/check-release-build.sh` が通る
- [ ] ホーム画面のアイコンと名前が正しい
- [ ] 開始画面の「アプリ情報」で、設定のバージョンと送信先が正しい
- [ ] **開発者メニューが出ない**（Release 構成）
- [ ] 審査用の参加コードが台帳に登録されていて `active = TRUE`
- [ ] プライバシーポリシーの URL が開ける
- [ ] `docs/device-testing.md` の段階 5・6・8・9 の確認が済んでいる

## 10. 更新するとき

1. `MARKETING_VERSION` を上げる（`CURRENT_PROJECT_VERSION` も）。
2. 手順 3 → 5 → 6 を繰り返す。
3. 同じ外部テストグループに新しいビルドを追加する。

**送信先を変えるだけなら、アプリを配り直す必要はない。**
`docs/config.json` を直して push するだけでよい（spec 9.1）。
