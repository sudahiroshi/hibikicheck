# 検証用プログラム（Julia）

アプリの信号処理（Swift の `AcousticsCore`）が正しいことを、**別実装・別言語**で独立に
確かめるためのプログラム。仕様は `docs/spec.md` 15.6 節、段階は `docs/plan.md` 段階 1.5。

**パソコン上で動かすプログラムに Python は使わない**（spec 16.2）。

## 考え方

```
① Julia      既知の残響時間の部屋を合成 → rec.wav ＋ truth.json
② Swift CLI  rec.wav を AcousticsCore で解析 → 検証データ一式（spec 15.3）
③ Julia      検証データの rec.wav から独立に再計算
             → analysis.json（アプリの値）・truth.json（真値）と比較、表と図を出力
```

③ は spec 4.2・5 章から Julia で書き直したもので、**Swift の実装とはコードを共有しません**
（spec 16.1）。帯域フィルタは `DSP.jl`、FFT は `FFTW.jl` の実装を使い、独立性を高めています。
解析のパラメータは Julia 側に直書きせず、`analysis.json` に記録された値を読んで使います。

## 準備

1. Julia をインストールする（[juliaup](https://github.com/JuliaLang/juliaup) を推奨）。
   Apple Silicon の Mac では **arm64 版**を入れること。開発環境で確認したのは **1.13.4**。
   ```sh
   julia --version
   ```
2. 依存パッケージを入れる。
   ```sh
   julia --project=tools -e 'using Pkg; Pkg.instantiate()'
   ```
   `Manifest.toml` は Git に入れていないので、環境ごとに解決されます。
   初回は `Plots` のプリコンパイルに数分かかります。
3. 自己テスト（約 5 秒）。
   ```sh
   julia --project=tools tools/test/runtests.jl
   ```

## 使い方

### ① 合成データを作る

```sh
julia --project=tools tools/bin/generate.jl --out work/synth --mode dual
```

| オプション | 既定 | 内容 |
|---|---|---|
| `--out` | （必須） | 出力先 |
| `--mode` | `dual` | `single` では強い直接音と近接反射を入れる（spec 5.2 の確認用） |
| `--content` | `tone` | `tone` は減衰曲線が指数関数そのものになり真値と厳密に比べられる。`noise` は実際の部屋と同じくゆらぐ |
| `--seed` | `20261130` | 乱数の種 |
| `--noise-dbfs` | `-80` | 暗騒音のレベル |
| `--distortion` | なし | 非線形ひずみ（2 次の係数。3 次はその半分） |

出力：`rec.wav`（24 bit 整数・モノラル）、`truth.json`（帯域ごとの真の残響時間と条件）。

### ② アプリ側で解析する（Swift）

```sh
cd ios/Packages/AcousticsCore
swift run -c release acoustics-verify \
  --recording ../../../work/synth/rec.wav \
  --out ../../../work/bundle --mode dual --mounting tripod
```

`acoustics-verify` は `AcousticsCore` パッケージの開発用コマンドです（アプリのビルドには
含まれません）。`spec.md` 15.3 の検証データ一式（`rec.wav`、`ir.wav`、`ir_spectral.wav`、
`ir_band_{fc}.wav`、`decay_{fc}.csv`、`analysis.json` ほか）をディレクトリに書き出します。

実機で測定した検証データ（段階 2 以降の ZIP）を調べるときは、このステップは不要です。

### ③ 独立検証する

```sh
julia --project=tools tools/bin/verify.jl \
  --bundle work/bundle --truth work/synth/truth.json --out work/report
```

`--bundle` にはディレクトリでも ZIP でも渡せます（ZIP はシステムの `unzip` で展開）。
`--truth` は合成データのときだけ指定します（実機の測定には真値がありません）。

出力：

| ファイル | 内容 |
|---|---|
| `comparison.md` | 帯域ごとの T20・T30・EDT の表（真値／アプリ／Julia と相対差） |
| `comparison.csv` | 同じ内容の機械可読版 |
| `decay_{fc}.png` | アプリと Julia の減衰曲線を重ねた図 |

**終了コード**：基準を外れると 1 を返します（既定はアプリと Julia の T20 の差 2% 以内）。

### 合否の基準

| 比較 | 基準 | 備考 |
|---|---|---|
| アプリ vs Julia | T20 の差 ≤ 2% | 同じ録音を解析するので、差は実装の違いだけ。常に合否に使う |
| Julia vs 真値 | ±3% | `--content tone` のときだけ合否に使う |
| Julia vs 真値（`noise`） | 参考値 | 1 回分の雑音の実現ごとに減衰曲線がゆらぐため。帯域幅 × 残響時間が小さいほど大きく、250 Hz 帯では標準偏差 8% 程度になる |

## 既存ソフト（REW など）での確認

アプリの計算が妥当かを、広く使われている音響ソフトでも見ておくと安心です。

1. [REW（Room EQ Wizard）](https://www.roomeqwizard.com/) をインストールする（無償、Java が必要）。
2. 検証データの `ir.wav` を開く：メニューの **File → Import → Import Impulse Response**。
   4 チャンネル（スイープ 1〜3、平均）のうち **4 番目（平均）**を選ぶ。
   サンプリング周波数は 48 kHz。
3. **RT60** タブを開き、トポロジを **Octave**、指標を **T20** にする。
4. 125〜4000 Hz の値を `comparison.md` の表と見比べる。

注意点：

- REW は既定で独自の窓かけと打ち切りを行うため、数 % の違いは出ます。**傾向が一致すること**を見ます。
- `ir.wav` には直接音の除去を適用していません（spec 5.2、7.2）。1台モードのデータでは
  REW の値がアプリより小さく出ることがあります。
- 125 Hz 帯は励振信号の帯域外（f1 = 150 Hz）なので、REW が値を出しても参考になりません（spec 5.3）。

結果は `docs/todo.md` 段階 1.5 の該当項目に記録してください。

## ファイル構成

```
Project.toml        依存パッケージ
src/ReverbMeterTools.jl  モジュール
src/dsp.jl          FFT・線形畳み込み
src/excitation.jl   ESS・逆フィルタ・再生系列（spec 4.2）
src/room.jl         合成する部屋と録音（spec 15.6）
src/waveio.jl       WAV の読み書き
src/analysis.jl     逆畳み込み・帯域分割・シュレーダー積分・Lundeby・回帰（spec 5 章）
src/bundle.jl       検証データの読み込み（spec 15.3）
src/compare.jl      アプリ・Julia・真値の比較
src/report.jl       表と図の出力
bin/generate.jl     ① 合成データ生成
bin/verify.jl       ③ 独立検証
test/runtests.jl    自己テスト
```

Julia を使わない補助も同じ場所に置いている（spec 16.2：パソコン側は Julia / Node.js /
Ruby を使う）。

```
bin/make-icon.mjs          仮のアプリアイコンを作る（Node.js）
bin/check-release-build.sh Release に開発者向けの機能が入っていないか確かめる
bin/capture-screens.sh     画面のスクリーンショットをまとめて撮る
```

## 配布前の確認（段階 10）

### Release 構成の確認（spec 15.1）

```sh
bash tools/bin/check-release-build.sh
```

署名なしで Release をビルドし、`DeveloperMenuView` などの型が実行ファイルに
残っていないことと、`DEV_TOOLS` が定義されていないことを確かめる。
Apple Developer の登録が無くても動く。終了コード 0 なら問題なし。

### 画面の撮影（spec 12、説明資料の素材）

```sh
bash tools/bin/capture-screens.sh build/screens
```

端末と文字サイズの組み合わせごとにアプリを入れ直し、画面を進めながら Enter で
1 枚ずつ撮る。**大きい文字サイズでの崩れの確認**と、保育士向け資料の素材づくりに使う。

### 仮アイコンの作り直し

```sh
node tools/bin/make-icon.mjs ios/ReverbMeter/Assets.xcassets/AppIcon.appiconset/AppIcon.png
```

絵柄が決まるまでのつなぎ。確定したら 1024×1024・透明なしの PNG を直接置けばよい。
