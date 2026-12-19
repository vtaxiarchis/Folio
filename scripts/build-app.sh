#!/bin/bash
# Builds Folio and assembles a self-contained macOS app bundle at build/Folio.app.
# Usage: ./scripts/build-app.sh [debug|release]   (default: release)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

CONFIG="${1:-release}"
swift build -c "$CONFIG" --product Folio
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"

APP="$ROOT/build/Folio.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$BIN_DIR/Folio" "$APP/Contents/MacOS/Folio"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"

if [ -f "$ROOT/Resources/AppIcon.icns" ]; then
    cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi

# Ad-hoc signature with a stable designated requirement (bundle identifier only).
# Without an explicit requirement, ad-hoc signed apps get a cdhash-only designated
# requirement, so every rebuild invalidates macOS Full Disk Access / TCC grants.
# With this requirement the TCC grant persists across rebuilds.
codesign --force --sign - --timestamp=none \
    --identifier dev.folio.Folio \
    --requirements '=designated => identifier "dev.folio.Folio"' "$APP" >/dev/null 2>&1 || \
    echo "warning: ad-hoc codesign failed (the app will still run)"

echo "$APP"
