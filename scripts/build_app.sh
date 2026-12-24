#!/usr/bin/env bash
# Build dist/BHPan.app from the Swift package.
#
# Universal release build (arm64 + x86_64), hand-assembled .app containing:
#   Contents/MacOS/BHPanApp                  menu-bar app
#   Contents/MacOS/bhpan                     CLI
#   Contents/PlugIns/BHPanFileProvider.appex Finder FileProvider extension
# Ad-hoc signed with app-group entitlements (so the app and the extension share
# one container for session.json / config.json / metadata.json). No Developer ID.
#
# Usage: scripts/build_app.sh [--launch]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
DIST="${ROOT}/dist"
APP="${DIST}/BHPan.app"
APPEX="${APP}/Contents/PlugIns/BHPanFileProvider.appex"
SWIFT_FLAGS=(-c release --arch arm64 --arch x86_64)
VERSION="${VERSION:-0.11.0}"
APP_GROUP="group.com.anthonyrm.bhpan"

fail() { echo "error: $*" >&2; exit 1; }

build_product() {
  local product="$1" log
  log="$(mktemp -t bhpan-build)"
  for attempt in 1 2 3; do
    if ( cd "${ROOT}" && swift build "${SWIFT_FLAGS[@]}" --product "${product}" ) >"${log}" 2>&1; then
      rm -f "${log}"
      return 0
    fi
    if grep -q 'could not be found for macro' "${log}" && [ "${attempt}" -lt 3 ]; then
      echo "note: CLT macro-plugin flake (attempt ${attempt}) — retrying"
      continue
    fi
    cat "${log}" >&2
    rm -f "${log}"
    fail "swift build --product ${product} failed"
  done
  rm -f "${log}"
  fail "swift build --product ${product} failed"
}

build_product BHPanApp
build_product bhpan
build_product BHPanFileProvider

BIN_DIR="$( cd "${ROOT}" && swift build "${SWIFT_FLAGS[@]}" --show-bin-path )"
APP_BIN="${BIN_DIR}/BHPanApp"
CLI_BIN="${BIN_DIR}/bhpan"
EXT_BIN="${BIN_DIR}/BHPanFileProvider"
[ -x "${APP_BIN}" ] || fail "app binary missing at ${APP_BIN}"
[ -x "${CLI_BIN}" ] || fail "cli binary missing at ${CLI_BIN}"
[ -x "${EXT_BIN}" ] || fail "extension binary missing at ${EXT_BIN}"

rm -rf "${APP}"
mkdir -p "${APP}/Contents/MacOS" "${APP}/Contents/Resources"
mkdir -p "${APPEX}/Contents/MacOS" "${APPEX}/Contents/Resources/en.lproj" "${APPEX}/Contents/Resources/zh-Hans.lproj"
cp "${APP_BIN}" "${APP}/Contents/MacOS/BHPanApp"
cp "${CLI_BIN}" "${APP}/Contents/MacOS/bhpan"
cp "${EXT_BIN}" "${APPEX}/Contents/MacOS/BHPanFileProvider"
cp "${ROOT}/Resources/AppIcon.icns" "${APP}/Contents/Resources/AppIcon.icns"
cp "${ROOT}/Resources/AppIcon.icns" "${APPEX}/Contents/Resources/AppIcon.icns"
cp "${ROOT}/Resources/BHPanSymbol.car" "${APPEX}/Contents/Resources/Assets.car"

cat > "${APP}/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>BHPanApp</string>
  <key>CFBundleIdentifier</key><string>com.anthonyrm.bhpan</string>
  <key>CFBundleName</key><string>bhpan</string>
  <key>CFBundleDisplayName</key><string>bhpan</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST
printf 'APPL????' > "${APP}/Contents/PkgInfo"

cat > "${APPEX}/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>BHPanFileProvider</string>
  <key>CFBundleIdentifier</key><string>com.anthonyrm.bhpan.fileprovider</string>
  <key>CFBundleName</key><string>BHPanFileProvider</string>
  <key>CFBundleDisplayName</key><string>bhpan</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>XPC!</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>CFBundleIcons</key>
  <dict>
    <key>CFBundlePrimaryIcon</key>
    <dict>
      <key>CFBundleSymbolName</key><string>custom.bhpan</string>
    </dict>
  </dict>
  <key>NSExtension</key>
  <dict>
    <key>NSExtensionPointIdentifier</key><string>com.apple.fileprovider-nonui</string>
    <key>NSExtensionPrincipalClass</key><string>FileProviderExtension</string>
    <key>NSExtensionFileProviderDocumentGroup</key><string>${APP_GROUP}</string>
    <key>NSExtensionFileProviderSupportsEnumeration</key><true/>
    <key>NSExtensionFileProviderDownloadPipelineDepth</key><integer>4</integer>
    <key>NSExtensionFileProviderActions</key>
    <array>
      <dict>
        <key>NSExtensionFileProviderActionIdentifier</key><string>com.anthonyrm.bhpan.action.download</string>
        <key>NSExtensionFileProviderActionName</key><string>ACTION_DOWNLOAD</string>
        <key>NSExtensionFileProviderActionActivationRule</key>
        <string>SUBQUERY ( fileproviderItems, \$item, \$item.userInfo.canDownload == YES ).@count == 1 &amp;&amp; SUBQUERY ( fileproviderItems, \$item, \$item != nil ).@count == 1</string>
      </dict>
      <dict>
        <key>NSExtensionFileProviderActionIdentifier</key><string>com.anthonyrm.bhpan.action.evict</string>
        <key>NSExtensionFileProviderActionName</key><string>ACTION_EVICT</string>
        <key>NSExtensionFileProviderActionActivationRule</key>
        <string>SUBQUERY ( fileproviderItems, \$item, \$item.userInfo.canEvict == YES ).@count == 1 &amp;&amp; SUBQUERY ( fileproviderItems, \$item, \$item != nil ).@count == 1</string>
      </dict>
      <dict>
        <key>NSExtensionFileProviderActionIdentifier</key><string>com.anthonyrm.bhpan.action.pin</string>
        <key>NSExtensionFileProviderActionName</key><string>ACTION_PIN</string>
        <key>NSExtensionFileProviderActionActivationRule</key>
        <string>SUBQUERY ( fileproviderItems, \$item, \$item.userInfo.canPin == YES ).@count == 1 &amp;&amp; SUBQUERY ( fileproviderItems, \$item, \$item != nil ).@count == 1</string>
      </dict>
      <dict>
        <key>NSExtensionFileProviderActionIdentifier</key><string>com.anthonyrm.bhpan.action.unpin</string>
        <key>NSExtensionFileProviderActionName</key><string>ACTION_UNPIN</string>
        <key>NSExtensionFileProviderActionActivationRule</key>
        <string>SUBQUERY ( fileproviderItems, \$item, \$item.userInfo.canUnpin == YES ).@count == 1 &amp;&amp; SUBQUERY ( fileproviderItems, \$item, \$item != nil ).@count == 1</string>
      </dict>
      <dict>
        <key>NSExtensionFileProviderActionIdentifier</key><string>com.anthonyrm.bhpan.action.favoriteAdd</string>
        <key>NSExtensionFileProviderActionName</key><string>ACTION_FAVORITE_ADD</string>
        <key>NSExtensionFileProviderActionActivationRule</key>
        <string>SUBQUERY ( fileproviderItems, \$item, \$item.userInfo.canFavorite == YES ).@count == 1 &amp;&amp; SUBQUERY ( fileproviderItems, \$item, \$item != nil ).@count == 1</string>
      </dict>
      <dict>
        <key>NSExtensionFileProviderActionIdentifier</key><string>com.anthonyrm.bhpan.action.favoriteRemove</string>
        <key>NSExtensionFileProviderActionName</key><string>ACTION_FAVORITE_REMOVE</string>
        <key>NSExtensionFileProviderActionActivationRule</key>
        <string>SUBQUERY ( fileproviderItems, \$item, \$item.userInfo.canFavorite == YES ).@count == 1 &amp;&amp; SUBQUERY ( fileproviderItems, \$item, \$item != nil ).@count == 1</string>
      </dict>
      <dict>
        <key>NSExtensionFileProviderActionIdentifier</key><string>com.anthonyrm.bhpan.action.openWeb</string>
        <key>NSExtensionFileProviderActionName</key><string>ACTION_OPEN_WEB</string>
        <key>NSExtensionFileProviderActionActivationRule</key>
        <string>SUBQUERY ( fileproviderItems, \$item, \$item.userInfo.canOpenWeb == YES ).@count == 1 &amp;&amp; SUBQUERY ( fileproviderItems, \$item, \$item != nil ).@count == 1</string>
      </dict>
      <dict>
        <key>NSExtensionFileProviderActionIdentifier</key><string>com.anthonyrm.bhpan.action.copyLink</string>
        <key>NSExtensionFileProviderActionName</key><string>ACTION_COPY_LINK</string>
        <key>NSExtensionFileProviderActionActivationRule</key>
        <string>SUBQUERY ( fileproviderItems, \$item, \$item.userInfo.canCopyLink == YES ).@count == 1 &amp;&amp; SUBQUERY ( fileproviderItems, \$item, \$item != nil ).@count == 1</string>
      </dict>
      <dict>
        <key>NSExtensionFileProviderActionIdentifier</key><string>com.anthonyrm.bhpan.action.refresh</string>
        <key>NSExtensionFileProviderActionName</key><string>ACTION_REFRESH</string>
        <key>NSExtensionFileProviderActionActivationRule</key>
        <string>SUBQUERY ( fileproviderItems, \$item, \$item.userInfo.canRefresh == YES ).@count == 1 &amp;&amp; SUBQUERY ( fileproviderItems, \$item, \$item != nil ).@count == 1</string>
      </dict>
      <dict>
        <key>NSExtensionFileProviderActionIdentifier</key><string>com.anthonyrm.bhpan.action.share</string>
        <key>NSExtensionFileProviderActionName</key><string>ACTION_SHARE</string>
        <key>NSExtensionFileProviderActionActivationRule</key>
        <string>SUBQUERY ( fileproviderItems, \$item, \$item.userInfo.canShare == YES ).@count == 1 &amp;&amp; SUBQUERY ( fileproviderItems, \$item, \$item != nil ).@count == 1</string>
      </dict>
      <dict>
        <key>NSExtensionFileProviderActionIdentifier</key><string>com.anthonyrm.bhpan.action.versions</string>
        <key>NSExtensionFileProviderActionName</key><string>ACTION_VERSIONS</string>
        <key>NSExtensionFileProviderActionActivationRule</key>
        <string>SUBQUERY ( fileproviderItems, \$item, \$item.userInfo.canVersions == YES ).@count == 1 &amp;&amp; SUBQUERY ( fileproviderItems, \$item, \$item != nil ).@count == 1</string>
      </dict>
    </array>
  </dict>
</dict>
</plist>
PLIST
printf 'XPC!????' > "${APPEX}/Contents/PkgInfo"

cat > "${APPEX}/Contents/Resources/en.lproj/Localizable.strings" <<'STRINGS'
"ACTION_DOWNLOAD" = "Download Now";
"ACTION_EVICT" = "Remove Download";
"ACTION_PIN" = "Keep Offline";
"ACTION_UNPIN" = "Remove Offline";
"ACTION_FAVORITE_ADD" = "Add to Favorites";
"ACTION_FAVORITE_REMOVE" = "Remove from Favorites";
"ACTION_OPEN_WEB" = "Open in Web";
"ACTION_COPY_LINK" = "Copy Link";
"ACTION_REFRESH" = "Refresh";
"ACTION_VERSIONS" = "Version History";
"ACTION_SHARE" = "Share…";
STRINGS
cat > "${APPEX}/Contents/Resources/zh-Hans.lproj/Localizable.strings" <<'STRINGS'
"ACTION_DOWNLOAD" = "下载到本机";
"ACTION_EVICT" = "移除本地副本";
"ACTION_PIN" = "离线可用";
"ACTION_UNPIN" = "取消离线";
"ACTION_FAVORITE_ADD" = "添加到收藏";
"ACTION_FAVORITE_REMOVE" = "从收藏移除";
"ACTION_OPEN_WEB" = "在网页中打开";
"ACTION_COPY_LINK" = "复制链接";
"ACTION_REFRESH" = "刷新";
"ACTION_VERSIONS" = "版本历史";
"ACTION_SHARE" = "分享…";
STRINGS

WORK="$(mktemp -d -t bhpan-sign)"
trap 'rm -rf "${WORK}"' EXIT

cat > "${WORK}/app.entitlements" <<ENT
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>com.apple.security.application-groups</key><array><string>${APP_GROUP}</string></array>
</dict></plist>
ENT
cat > "${WORK}/ext.entitlements" <<ENT
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>com.apple.security.app-sandbox</key><true/>
<key>com.apple.security.application-groups</key><array><string>${APP_GROUP}</string></array>
<key>com.apple.security.network.client</key><true/>
<key>com.apple.security.temporary-exception.files.home-relative-path.read-write</key>
<array><string>/Library/Application Support/BHPan/</string></array>
</dict></plist>
ENT

# Sign inside out: CLI + extension (with its sandbox entitlements) first, then the app.
# Never use --deep here: it would re-sign the appex and drop its entitlements.
codesign --force --sign - "${APP}/Contents/MacOS/bhpan"
codesign --force --sign - --entitlements "${WORK}/ext.entitlements" "${APPEX}"
codesign --force --sign - --entitlements "${WORK}/app.entitlements" "${APP}"

ZIP="${DIST}/BHPan-${VERSION}.zip"
rm -f "${ZIP}"
( cd "${DIST}" && ditto -c -k --keepParent "BHPan.app" "${ZIP}" )

echo "built ${APP} ($(lipo -archs "${APP}/Contents/MacOS/BHPanApp"))"
echo "zip: ${ZIP}"
echo "install: cp -R ${APP} /Applications/ && xattr -dr com.apple.quarantine /Applications/BHPan.app"
echo "cli:     ln -sf /Applications/BHPan.app/Contents/MacOS/bhpan /usr/local/bin/bhpan"

if [ "${1:-}" = "--launch" ]; then
  open "${APP}"
fi
