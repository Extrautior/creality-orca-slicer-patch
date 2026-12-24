#!/usr/bin/env bash
# Turns the AppImage of a patched OrcaSlicer build into the release files.
# Usage: scripts/package-linux.sh ORCA_SOURCE OUTPUT_DIRECTORY TAG
set -euo pipefail
repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
build="$(cd -- "$1/build" && pwd)"
mkdir -p "$2"
output="$(cd -- "$2" && pwd)"
tag="$3"
version="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["Version"])' "$repo/config/orca-2.5.4.json")"
name="Creality-OrcaSlicer-${version}-x86_64.AppImage"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cp "$build/OrcaSlicer_Linux_V${version}.AppImage" "$work/orca.AppImage"
chmod +x "$work/orca.AppImage"
(cd "$work" && ./orca.AppImage --appimage-extract >/dev/null)
app="$work/squashfs-root"
[ -f "$app/resources/web/deviceMgr/index.html" ] || { echo "The build has no Creality device page." >&2; exit 1; }
python3 "$repo/scripts/split-linux-presets.py" --appdir "$app"
chmod -R a+rX "$app"
# AppImage updates would replace this build with the unpatched one, so no update information is embedded.
tool="$(find "$build" -name appimagetool.AppImage | head -1)"
ARCH=x86_64 "$tool" --appimage-extract-and-run "$app" "$output/$name"
chmod +x "$output/$name"

"$repo/scripts/stamp-linux-installer.sh" "$output" "$tag"
