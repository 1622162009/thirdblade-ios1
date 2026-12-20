#!/usr/bin/env bash
# 在 macOS 上生成 Xcode 工程并打出 ipa
# 依赖：Xcode 15+、xcodegen（brew install xcodegen）
set -euo pipefail
cd "$(dirname "$0")"

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "[err] 缺少 xcodegen，先执行: brew install xcodegen"
  exit 1
fi

echo "[1/4] 生成 ThirdBlade.xcodeproj"
xcodegen generate

echo "[2/4] 模拟器构建自检（不签名）"
xcodebuild -project ThirdBlade.xcodeproj -scheme ThirdBlade \
  -sdk iphonesimulator -configuration Debug \
  -destination 'generic/platform=iOS Simulator' \
  build CODE_SIGNING_ALLOWED=NO | tail -5

if [[ "${1:-}" != "--with-ipa" ]]; then
  echo "[ok] 模拟器构建通过。要出 ipa 再执行: ./build-ipa.sh --with-ipa"
  echo "     需要环境变量 TEAM_ID（Apple 开发者团队 ID）"
  exit 0
fi

: "${TEAM_ID:?请设置 TEAM_ID，例如 TEAM_ID=ABCDE12345 ./build-ipa.sh --with-ipa}"

echo "[3/4] Archive"
xcodebuild -project ThirdBlade.xcodeproj -scheme ThirdBlade \
  -configuration Release -sdk iphoneos \
  -archivePath build/ThirdBlade.xcarchive \
  archive DEVELOPMENT_TEAM="$TEAM_ID" \
  CODE_SIGN_STYLE=Automatic

echo "[4/4] 导出 ipa"
mkdir -p build/ipa
xcodebuild -exportArchive \
  -archivePath build/ThirdBlade.xcarchive \
  -exportPath build/ipa \
  -exportOptionsPlist exportOptions.plist \
  -allowProvisioningUpdates

echo "[done] build/ipa/ThirdBlade.ipa"