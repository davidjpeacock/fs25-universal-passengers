#!/usr/bin/env bash
# Package the mod as FS25_UniversalPassengers.zip into the FS25 mods folder.
set -euo pipefail

if [[ -z "${FS25_MODS_DIR:-}" ]]; then
    echo "FS25_MODS_DIR is not set. Set it to your Farming Simulator 2025 mods folder." >&2
    exit 1
fi

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MODS_DIR="$FS25_MODS_DIR"
ZIP_PATH="$MODS_DIR/FS25_UniversalPassengers.zip"

mkdir -p "$MODS_DIR"
rm -f "$ZIP_PATH"

(
    cd "$REPO_DIR"
    zip -qr "$ZIP_PATH" modDesc.xml icon_UniversalPassengers.dds src config
)

echo "Packaged: $ZIP_PATH"
unzip -l "$ZIP_PATH"
