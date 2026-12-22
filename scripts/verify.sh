#!/usr/bin/env bash
# Verify bhpan-for-mac: module boundaries + build + tests.
#
# BHPanCore must stay Foundation-only (Security/Darwin are allowed) so the engine
# is unit-testable without AppKit; only BHPanApp may import AppKit/SwiftUI.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

fail() { echo "FAIL: $*" >&2; exit 1; }

# --- module boundaries ------------------------------------------------------
if grep -rEn '^(import|@_exported[[:space:]]+import)[[:space:]]+(AppKit|SwiftUI|Cocoa)$' Sources/BHPanCore >/dev/null 2>&1; then
  grep -rEn '^(import|@_exported[[:space:]]+import)[[:space:]]+(AppKit|SwiftUI|Cocoa)$' Sources/BHPanCore >&2
  fail "BHPanCore must not import AppKit/SwiftUI"
fi
if grep -rEn '^import[[:space:]]+(AppKit|SwiftUI)$' Sources/BHPanCLI >/dev/null 2>&1; then
  fail "BHPanCLI must not import AppKit/SwiftUI"
fi
if grep -rEn '^import[[:space:]]+(FileProvider|UniformTypeIdentifiers)$' Sources/BHPanCore >/dev/null 2>&1; then
  fail "BHPanCore must stay free of FileProvider/UTType (the extension owns those)"
fi
if grep -rEn '^(import|@_exported[[:space:]]+import)[[:space:]]+(AppKit|SwiftUI|Cocoa)$' Sources/BHPanFileProvider >/dev/null 2>&1; then
  fail "BHPanFileProvider must not import AppKit/SwiftUI"
fi
grep -q '^import FileProvider' Sources/BHPanFileProvider/FileProviderExtension.swift || fail "extension must import FileProvider"
grep -q 'NSExtensionMain' Package.swift || fail "extension entry point must be NSExtensionMain"
echo "module boundaries: ok"

# --- build + tests (retry only on the known CLT macro-plugin flake) ---------
run_with_retry() {
  local log
  log="$(mktemp -t bhpan-verify)"
  for attempt in 1 2 3; do
    if "$@" >"$log" 2>&1; then
      grep -E 'Test run with|Build complete' "$log" || true
      rm -f "$log"
      return 0
    fi
    if grep -q 'could not be found for macro' "$log" && [ "$attempt" -lt 3 ]; then
      echo "note: CLT macro-plugin flake (attempt $attempt) — retrying"
      continue
    fi
    cat "$log" >&2
    rm -f "$log"
    return 1
  done
  rm -f "$log"
  return 1
}

run_with_retry swift build
run_with_retry swift test
