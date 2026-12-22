#!/usr/bin/env bash
# Build dist/BHPan.app from the Swift package.
#
# Universal release build (arm64 + x86_64), hand-assembled .app with the menu-bar
# app and the `bhpan` CLI inside Contents/MacOS, ad-hoc codesign, zip for release.
# No Developer ID, no notarization — the script is the distribution format.
#
# Usage: scripts/build_app.sh [--launch]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
DIST="${ROOT}/dist"
APP="${DIST}/BHPan.app"
SWIFT_FLAGS=(-c release --arch arm64 --arch x86_64)
VERSION="${VERSION:-0.1.0}"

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

BIN_DIR="$( cd "${ROOT}" && swift build "${SWIFT_FLAGS[@]}" --show-bin-path )"
APP_BIN="${BIN_DIR}/BHPanApp"
CLI_BIN="${BIN_DIR}/bhpan"
[ -x "${APP_BIN}" ] || fail "app binary missing at ${APP_BIN}"
[ -x "${CLI_BIN}" ] || fail "cli binary missing at ${CLI_BIN}"

rm -rf "${APP}"
mkdir -p "${APP}/Contents/MacOS" "${APP}/Contents/Resources"
cp "${APP_BIN}" "${APP}/Contents/MacOS/BHPanApp"
cp "${CLI_BIN}" "${APP}/Contents/MacOS/bhpan"

cat > "${APP}/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>BHPanApp</string>
  <key>CFBundleIdentifier</key><string>com.anthonyrm.bhpan</string>
  <key>CFBundleName</key><string>bhpan</string>
  <key>CFBundleDisplayName</key><string>bhpan</string>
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

codesign --force --deep --sign - "${APP}"

ZIP="${DIST}/BHPan-${VERSION}.zip"
rm -f "${ZIP}"
( cd "${DIST}" && ditto -c -k --keepParent "BHPan.app" "${ZIP}" )

echo "built ${APP} ($(lipo -archs "${APP}/Contents/MacOS/BHPan"))"
echo "zip: ${ZIP}"
echo "install: cp -R ${APP} /Applications/ && xattr -dr com.apple.quarantine /Applications/BHPan.app"
echo "cli:     ln -sf /Applications/BHPan.app/Contents/MacOS/bhpan /usr/local/bin/bhpan"

if [ "${1:-}" = "--launch" ]; then
  open "${APP}"
fi
