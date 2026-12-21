#!/usr/bin/env bash
# Package the mod as FS25_UniversalPassengers.zip into the FS25 mods folder.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MODS_DIR="${FS25_MODS_DIR:-/games/SteamLibrary/steamapps/compatdata/2300320/pfx/drive_c/users/steamuser/Documents/My Games/FarmingSimulator2025/mods}"
ZIP_PATH="$MODS_DIR/FS25_UniversalPassengers.zip"

mkdir -p "$MODS_DIR"
rm -f "$ZIP_PATH"

(
    cd "$REPO_DIR"
    zip -qr "$ZIP_PATH" modDesc.xml icon.dds src config translations
)

echo "Packaged: $ZIP_PATH"
unzip -l "$ZIP_PATH"
