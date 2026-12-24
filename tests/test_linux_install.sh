#!/usr/bin/env bash
# Runs the released installer as a normal user on CachyOS, then starts or slices with the installed program.
set -euo pipefail
mkdir -p test-output
installed="$HOME/.local/share/orca-slicer-creality"
launcher="$HOME/.local/bin/orca-slicer-creality"
profiles="$installed/resources/profiles"
program="^$installed/bin/orca-slicer"
count() { find "$profiles/Creality" -name 'Extrautior *.json' | wc -l; }
expect() { [ "$1" = "$2" ] || { echo "FAIL: $3 (got $1, expected $2)" >&2; exit 1; }; }

if [ "$CHECK" = slice ]; then
    ./dist/install-linux.sh --yes --with-presets
    expect "$(count)" 11 "optional presets installed"
    python3 tests/test_gcode_export.py --binary "$launcher" --profiles "$profiles" --work test-output/gcode
    exit 0
fi

# A damaged download must be refused and leave nothing behind.
mkdir damaged && cp dist/install-linux.sh damaged/ && echo broken >damaged/Creality-OrcaSlicer-2.5.4-x86_64.AppImage
if ./damaged/install-linux.sh --yes; then echo "FAIL: damaged AppImage accepted" >&2; exit 1; fi
[ ! -e "$installed" ]
./dist/install-linux.sh --yes
expect "$(count)" 0 "presets are off by default"
./dist/install-linux.sh --yes --skip-packages --with-presets
expect "$(count)" 11 "presets added"
./dist/install-linux.sh --yes --skip-packages
expect "$(count)" 11 "an update keeps the preset choice"
missing="$(LD_LIBRARY_PATH="$installed/lib/orca-runtime" ldd "$installed/bin/orca-slicer" | grep 'not found' || true)"
expect "$missing" "" "all libraries are available on CachyOS"

export LIBGL_ALWAYS_SOFTWARE=1 GDK_BACKEND=x11 DISPLAY=:99
Xvfb :99 -screen 0 1600x1000x24 >/dev/null 2>&1 &
sleep 2
dbus-run-session "$launcher" --datadir "$PWD/test-output/datadir" >test-output/start.log 2>&1 &
sleep 40
import -window root test-output/start.png
pgrep -f "$program" >/dev/null || { tail -50 test-output/start.log; echo "FAIL: OrcaSlicer did not stay open" >&2; exit 1; }
if ./dist/install-linux.sh --yes --skip-packages; then echo "FAIL: installed over a running program" >&2; exit 1; fi
pkill -f "$program"; sleep 3; pkill -9 -f "$program" || true
rm -rf test-output/datadir
./dist/install-linux.sh --uninstall
[ ! -e "$installed" ] && [ ! -e "$launcher" ]
echo "PASS: install, presets, update, start and uninstall on CachyOS."
