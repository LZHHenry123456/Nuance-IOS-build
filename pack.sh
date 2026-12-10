#!/bin/bash
# 把一个已编译的 Nuance.app 打成你要的各种格式。
# 用法：
#   ./pack.sh /path/to/Nuance.app              # 出 ipa + deb + zip
#   ./pack.sh /path/to/Nuance.app --rootless   # 越狱 rootless 布局（/var/jb/Applications）
# 依赖：zip、dpkg-deb（可选，没有就跳过 deb）、ldid（可选，有就伪签名）
set -e
cd "$(dirname "$0")"

APP="$1"
ROOTLESS=0
[ "$2" = "--rootless" ] && ROOTLESS=1

if [ -z "$APP" ] || [ ! -d "$APP" ]; then
  echo "用法：./pack.sh /path/to/Nuance.app [--rootless]"
  exit 1
fi

NAME=$(basename "$APP" .app)
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Info.plist" 2>/dev/null \
  || plutil -extract CFBundleShortVersionString raw "$APP/Info.plist" 2>/dev/null || echo "1.6.0")
BUNDLE_ID=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$APP/Info.plist" 2>/dev/null \
  || plutil -extract CFBundleIdentifier raw "$APP/Info.plist" 2>/dev/null || echo "ai.nuancelabs.app")

OUT="dist"
rm -rf "$OUT"
mkdir -p "$OUT"

# 可选：ldid 伪签名，TrollStore / 越狱环境需要
if command -v ldid >/dev/null 2>&1; then
  echo "==> ldid 伪签名"
  ldid -S "$APP/$NAME" || true
fi

echo "==> IPA（未签名，Payload 结构）"
rm -rf "$OUT/Payload"; mkdir -p "$OUT/Payload"
cp -R "$APP" "$OUT/Payload/"
( cd "$OUT" && zip -qry "$NAME-$VERSION-unsigned.ipa" Payload )
rm -rf "$OUT/Payload"

echo "==> ZIP（直接拿 .app）"
( cd "$(dirname "$APP")" && zip -qry "$OLDPWD/$OUT/$NAME-$VERSION-app.zip" "$(basename "$APP")" )

if command -v dpkg-deb >/dev/null 2>&1; then
  echo "==> DEB（越狱安装）"
  DEB="$OUT/deb"
  if [ "$ROOTLESS" = "1" ]; then
    APPDIR="$DEB/var/jb/Applications"
  else
    APPDIR="$DEB/Applications"
  fi
  mkdir -p "$APPDIR" "$DEB/DEBIAN"
  cp -R "$APP" "$APPDIR/"
  SIZE=$(du -sk "$DEB" | cut -f1)
  cat > "$DEB/DEBIAN/control" <<EOF
Package: $BUNDLE_ID
Name: $NAME
Version: $VERSION
Architecture: iphoneos-arm64
Description: Nuance 网页应用外壳（非官方）
Maintainer: local
Author: local
Section: Applications
Depends: firmware (>= 14.0)
Installed-Size: $SIZE
EOF
  dpkg-deb -Zgzip -b "$DEB" "$OUT/$NAME-$VERSION-iphoneos-arm64.deb" >/dev/null
  rm -rf "$DEB"
else
  echo "!! 没有 dpkg-deb，跳过 deb（Debian/Ubuntu: apt install dpkg）"
fi

echo
echo "产物："
ls -lh "$OUT"