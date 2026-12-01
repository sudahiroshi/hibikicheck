#!/bin/bash
# Release 構成から開発者向けの機能が消えていることを確かめる（spec 15.1）。
#
# `DEV_TOOLS` は Debug と DevRelease でだけ定義する。Release ではコードごと
# コンパイル対象から外れるので、ビルドした実行ファイルに型名が残らないはず。
#
#   bash tools/bin/check-release-build.sh
#
# 署名なしでビルドするため、Apple Developer の登録が無くても動く。

set -uo pipefail
cd "$(dirname "$0")/../.."

DERIVED="${DERIVED_DATA:-$(mktemp -d)/release-check}"
PROJECT=ios/ReverbMeter.xcodeproj

# Release でだけ消えるべき型（spec 15.1、15.2）。
FORBIDDEN=(
  DeveloperMenuView
  DeveloperToolsFactory
  SingleMeasurementView
  SingleMeasurementViewModel
  FileInputView
  TakeResultView
  VerificationBundleBuilder
)

# VerificationArchive は case を持たない enum（名前空間）なので Swift が型メタデータを
# 出さず、strings では DEV_TOOLS 有効時でも検出できない。常に「含まれていません」と
# 表示されて検査の意味が無いため、代わりに同じ経路でしか使われない
# VerificationBundleBuilder（struct）を見る。

echo "Release 構成でビルドします（署名なし）…"
xcodebuild -project "$PROJECT" -scheme ReverbMeter -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath "$DERIVED" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY= \
  build > "$DERIVED.log" 2>&1
status=$?
if [ $status -ne 0 ]; then
  echo "ビルドに失敗しました。記録: $DERIVED.log"
  grep -E 'error:' "$DERIVED.log" | head -10
  exit 1
fi

BINARY=$(find "$DERIVED/Build/Products" -path '*Release-iphoneos*' -name ReverbMeter -type f | head -1)
if [ -z "$BINARY" ]; then
  echo "実行ファイルが見つかりません。記録: $DERIVED.log"
  exit 1
fi
echo "実行ファイル: $BINARY"

failed=0
for name in "${FORBIDDEN[@]}"; do
  # Swift の型名はマングルされた形で入るので、部分一致で探す。
  if strings "$BINARY" | grep -q "$name"; then
    echo "  ✘ $name が残っています"
    failed=1
  else
    echo "  ✔ $name は含まれていません"
  fi
done

# 念のため、DEV_TOOLS が Release で定義されていないことも設定から確かめる。
if xcodebuild -project "$PROJECT" -target ReverbMeter -configuration Release \
  -showBuildSettings 2>/dev/null | grep -q 'SWIFT_ACTIVE_COMPILATION_CONDITIONS.*DEV_TOOLS'; then
  echo "  ✘ Release 構成で DEV_TOOLS が定義されています"
  failed=1
else
  echo "  ✔ Release 構成で DEV_TOOLS は定義されていません"
fi

if [ $failed -ne 0 ]; then
  echo "spec 15.1 を満たしていません。"
  exit 1
fi
echo "spec 15.1 のとおり、開発者向けの機能は Release に含まれていません。"
