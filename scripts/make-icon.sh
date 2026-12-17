#!/bin/bash
# Regenerates Resources/AppIcon.icns from scripts/make-icon.swift.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/folio-icon.XXXXXX")"
trap 'rm -rf "$TMP_DIR"' EXIT

swift scripts/make-icon.swift "$TMP_DIR/AppIcon.iconset"
iconutil -c icns "$TMP_DIR/AppIcon.iconset" -o Resources/AppIcon.icns
echo "Wrote Resources/AppIcon.icns"
