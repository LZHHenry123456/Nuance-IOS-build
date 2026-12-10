#!/bin/bash
# 在 Mac 上生成 IPA。需要 Xcode（含命令行工具）。
#   ./build_ipa.sh              自动签名，直接出可安装 IPA
#   ./build_ipa.sh --unsigned   只编译不签名，出未签名 IPA（交给 Sideloadly 等签名）
#   ./build_ipa.sh "Apple Development: 名字 (TEAMID)"
set -e
cd "$(dirname "$0")"

SIGN_ID="${1:-}"
UNSIGNED=0
if [ "$SIGN_ID" = "--unsigned" ]; then UNSIGNED=1; SIGN_ID=""; fi
SCHEME="NuanceApp"
PROJECT="NuanceApp.xcodeproj"
BUILD_DIR="build"
ARCHIVE="$BUILD_DIR/Nuance.xcarchive"
EXPORT_DIR="$BUILD_DIR/export"
OUT="Nuance-1.6.0.ipa"

if ! command -v xcodebuild >/dev/null 2>&1; then
  echo "找不到 xcodebuild，请先安装 Xcode 并在 Xcode > Settings > Locations 里选中命令行工具。"
  exit 1
fi

rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"

if [ "$UNSIGNED" = "1" ]; then
  echo "==> 编译（不签名）"
  xcodebuild -project "$PROJECT" -scheme "$SCHEME" -configuration Release \
    -sdk iphoneos -derivedDataPath "$BUILD_DIR/dd" \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
    build
  APP=$(find "$BUILD_DIR/dd/Build/Products/Release-iphoneos" -maxdepth 1 -name "*.app" | head -1)
  if [ -z "$APP" ]; then echo "编译失败：没有 .app"; exit 1; fi
  rm -rf "$BUILD_DIR/Payload"; mkdir -p "$BUILD_DIR/Payload"
  cp -R "$APP" "$BUILD_DIR/Payload/"
  ( cd "$BUILD_DIR" && zip -qry "../Nuance-unsigned.ipa" Payload )
  echo "==> 完成：$(pwd)/Nuance-unsigned.ipa（未签名）"
  exit 0
fi

echo "==> 归档（未签名时使用自动签名）"
if [ -n "$SIGN_ID" ]; then
  xcodebuild -project "$PROJECT" -scheme "$SCHEME" -configuration Release \
    -sdk iphoneos -archivePath "$ARCHIVE" \
    CODE_SIGN_IDENTITY="$SIGN_ID" DEVELOPMENT_TEAM="$(echo "$SIGN_ID" | sed -n 's/.*(\(.*\))/\1/p')" \
    archive
else
  xcodebuild -project "$PROJECT" -scheme "$SCHEME" -configuration Release \
    -sdk iphoneos -archivePath "$ARCHIVE" \
    -allowProvisioningUpdates archive
fi

echo "==> 导出 IPA"
cat > "$BUILD_DIR/ExportOptions.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key>
    <string>development</string>
    <key>signingStyle</key>
    <string>automatic</string>
    <key>stripSwiftSymbols</key>
    <true/>
    <key>compileBitcode</key>
    <false/>
</dict>
</plist>
PLIST

xcodebuild -exportArchive -archivePath "$ARCHIVE" \
  -exportPath "$EXPORT_DIR" \
  -exportOptionsPlist "$BUILD_DIR/ExportOptions.plist" \
  -allowProvisioningUpdates

IPA=$(find "$EXPORT_DIR" -name "*.ipa" | head -1)
if [ -z "$IPA" ]; then
  echo "导出失败：没有生成 .ipa"
  exit 1
fi
cp "$IPA" "$OUT"
echo "==> 完成：$(pwd)/$OUT"