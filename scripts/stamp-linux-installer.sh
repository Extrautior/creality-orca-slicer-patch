#!/usr/bin/env bash
# Writes install-linux.sh and the checksums for the AppImage in OUTPUT_DIRECTORY.
# Usage: scripts/stamp-linux-installer.sh OUTPUT_DIRECTORY TAG
set -euo pipefail
repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd -- "$1"
version="$(sed -n 's/^ *"Version": *"\([^"]*\)".*/\1/p' "$repo/config/orca-2.5.4.json" | head -1)"
name="Creality-OrcaSlicer-${version}-x86_64.AppImage"
sum="$(sha256sum "$name" | cut -d' ' -f1)"
sed -e "s/@VERSION@/$version/" -e "s/@TAG@/$2/" -e "s/@APPIMAGE_SHA256@/$sum/" \
    -e "/^@CAMERA_HELPER@\$/{r $repo/linux/creality-camera.py" -e "d}" "$repo/linux/install.sh" >install-linux.sh
chmod +x install-linux.sh
if grep -n '@[A-Z0-9_]*@' install-linux.sh; then echo "Unfilled placeholder." >&2; exit 1; fi
sha256sum "$name" install-linux.sh >SHA256SUMS-linux.txt
