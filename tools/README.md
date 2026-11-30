# 検証用プログラム（Julia）

パソコン上で動かす検証・データ生成のプログラムを置く。中身は `plan.md` 段階 1.5 で実装する。
仕様は `docs/spec.md` 15.6 節。

**パソコン上で動かすプログラムに Python は使わない**（spec 16.2）。信号処理・数値計算は Julia。

## 準備

1. Julia をインストールする（todo.md 段階 1.5。Apple Silicon の Mac では **arm64 版**を入れる）。
   ```sh
   julia --version
   ```
2. 依存パッケージを入れる（`Project.toml` と `Manifest.toml` に記録される）。
   ```sh
   cd tools
   julia --project=. -e 'using Pkg; Pkg.add(["DSP", "FFTW", "WAV", "JSON3", "Plots"])'
   ```
   `Manifest.toml` は Git に入れない（`.gitignore` 済み）。環境を揃えたい場合は `Pkg.status()` の出力を共有する。
3. 動作確認
   ```sh
   julia --project=. -e 'using DSP, FFTW, WAV, JSON3; println("ok")'
   ```

## 作るもの（段階 1.5）

| 用途 | 内容 |
|---|---|
| 合成データ生成 | 帯域ごとに既知の残響時間で減衰するインパルス応答（直接音・暗騒音・非線形ひずみを含む）を、アプリと同じ再生系列に畳み込んだ WAV と、真値の JSON を出力する |
| 独立検証 | アプリが書き出した検証データの ZIP（spec 15.3）を読み、`rec.wav` と `excitation.wav` から独立に逆畳み込みと残響時間を計算して `analysis.json` と比べる |
| 図と表 | 比較結果の表と、減衰曲線（アプリの値と Julia の値を重ねた図）を出力する |

独立検証は**本番の Swift 実装とコードを共有しない**（spec 16.1）。同じ誤りが両方に入ることを防ぐため。

## 既存ソフトとの比較

`ir.wav` を REW などの音響ソフトに読み込んで残響時間を比べる手順は、段階 1.5 でここに追記する。
