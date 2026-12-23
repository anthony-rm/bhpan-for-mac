#!/usr/bin/env bash
# Regenerate Resources/BHPanSymbol.car (custom SF Symbol `custom.bhpan` for the
# Finder sidebar icon) from the simple "北航" wordmark, without Xcode/actool.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
WORK="$(mktemp -d -t bhpan-symbol)"
trap 'rm -rf "${WORK}"' EXIT

swift "${ROOT}/scripts/make_wordmark_template.swift" "${WORK}/custom.bhpan.svg" custom.bhpan "北航"
clang -isysroot "$(xcrun --show-sdk-path)" -fobjc-arc -framework Cocoa \
  -o "${WORK}/carcompile" "${ROOT}/scripts/make_symbol_car.m"
"${WORK}/carcompile" "${WORK}/work" "${ROOT}/Resources/BHPanSymbol.car" \
  custom.bhpan "${WORK}/custom.bhpan.svg"
echo "wrote ${ROOT}/Resources/BHPanSymbol.car"
