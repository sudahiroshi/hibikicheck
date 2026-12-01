#!/bin/bash
# 画面のスクリーンショットをまとめて撮る（plan.md 段階 10 の C と G）。
#
# 用途は 2 つ。
#   1. Dynamic Type を大きくしたときと、小さい画面での崩れを目で確かめる
#   2. 保育士向けの説明資料に貼る画像を用意する
#
#   bash tools/bin/capture-screens.sh [出力先]
#
# 既定の出力先は build/screens/。端末と文字サイズの組み合わせごとに保存する。
# アプリの起動後は手で画面を進める。撮りたい画面で Enter を押すと 1 枚撮る。

set -uo pipefail
cd "$(dirname "$0")/../.."

OUTPUT="${1:-build/screens}"
DERIVED="${DERIVED_DATA:-build/dd-screens}"
BUNDLE_ID=$(xcodebuild -project ios/ReverbMeter.xcodeproj -target ReverbMeter \
  -showBuildSettings 2>/dev/null | awk '/PRODUCT_BUNDLE_IDENTIFIER/ {print $3; exit}')

# 確かめる組み合わせ（spec 12：大きい文字サイズで崩れないこと）。
# 名前 / シミュレータ / 文字サイズ
# 文字サイズの名前は `xcrun simctl ui <udid> content_size` が受け付ける短い名前。
# UICTContentSizeCategory... の形は受け付けないので注意。
COMBINATIONS=(
  "normal|iPhone 17|large"
  "xxxl|iPhone 17|accessibility-extra-extra-extra-large"
  "small-screen|iPhone SE (3rd generation)|large"
)

mkdir -p "$OUTPUT"
echo "バンドル ID: $BUNDLE_ID"
echo "出力先: $OUTPUT"

for combination in "${COMBINATIONS[@]}"; do
  IFS='|' read -r name device category <<< "$combination"
  udid=$(xcrun simctl list devices available | grep "^    $device (" | head -1 |
    sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/')
  if [ -z "$udid" ]; then
    echo "✘ $device が見つかりません。飛ばします。"
    echo "  （小さい画面の端末は Xcode の Settings → Components から古い"
    echo "    シミュレータを入れると使えるようになる）"
    continue
  fi

  echo
  echo "=== $name（$device / $category）==="
  xcrun simctl shutdown all > /dev/null 2>&1
  xcrun simctl boot "$udid"
  xcrun simctl bootstatus "$udid" -b > /dev/null 2>&1

  echo "ビルドして入れます…"
  xcodebuild -project ios/ReverbMeter.xcodeproj -scheme ReverbMeter \
    -destination "id=$udid" -derivedDataPath "$DERIVED" build > /dev/null 2>&1 || {
    echo "✘ ビルドに失敗しました"
    continue
  }
  app=$(find "$DERIVED/Build/Products" -name 'ReverbMeter.app' -maxdepth 3 | head -1)
  xcrun simctl install "$udid" "$app"

  # 文字サイズを変える。アプリの起動前に設定する必要がある。
  if ! xcrun simctl ui "$udid" content_size "$category"; then
    echo "  ✘ 文字サイズを $category にできませんでした"
  fi

  xcrun simctl launch "$udid" "$BUNDLE_ID" > /dev/null
  mkdir -p "$OUTPUT/$name"

  index=1
  echo "画面を進めながら Enter で撮影。q で次の組み合わせへ。"
  while true; do
    read -r -p "  [$name] $(printf '%02d' $index) > " answer
    [ "$answer" = "q" ] && break
    file="$OUTPUT/$name/$(printf '%02d' $index).png"
    xcrun simctl io "$udid" screenshot "$file" > /dev/null 2>&1 &&
      echo "    保存: $file"
    index=$((index + 1))
  done
done

xcrun simctl shutdown all > /dev/null 2>&1
echo
echo "撮影した画像: $OUTPUT"
echo "大きい文字サイズ（large）で、文字の切れや重なりが無いかを見ること。"
