#!/usr/bin/env bash
# Installs OrcaSlicer with the Creality Hi / CFS patch for the current user. Nothing outside your home
# folder changes, except missing system packages, which are installed with sudo after asking.
set -euo pipefail

VERSION="@VERSION@"
TAG="@TAG@"
APPIMAGE_SHA256="@APPIMAGE_SHA256@"
APPIMAGE_NAME="Creality-OrcaSlicer-${VERSION}-x86_64.AppImage"
DOWNLOAD_URL="https://github.com/Extrautior/creality-orca-slicer-patch/releases/download/${TAG}/${APPIMAGE_NAME}"

DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
INSTALL_DIR="$DATA_HOME/orca-slicer-creality"
LAUNCHER="$HOME/.local/bin/orca-slicer-creality"
DESKTOP_FILE="$DATA_HOME/applications/orca-slicer-creality.desktop"
ICON_FILE="$DATA_HOME/icons/hicolor/192x192/apps/orca-slicer-creality.png"
PRESET_MARK="$INSTALL_DIR/.with-presets"

usage() {
    cat <<EOF
Usage: ./install.sh [options]
  --with-presets   also install the Extrautior Hi printer, filament and print presets
  --no-presets     install without them (default; an update keeps your earlier choice)
  --appimage FILE  use an AppImage you already downloaded
  --skip-packages  do not check or install system packages
  --yes            do not ask questions
  --uninstall      remove this build; your OrcaSlicer settings and projects stay
EOF
}
die() { echo "Error: $*" >&2; exit 1; }

presets="" appimage="" skip_packages=0 assume_yes=0 uninstall=0
while [ $# -gt 0 ]; do
    case "$1" in
        --with-presets) presets=1 ;;
        --no-presets) presets=0 ;;
        --appimage) [ $# -ge 2 ] || die "--appimage needs a file"; appimage="$2"; shift ;;
        --skip-packages) skip_packages=1 ;;
        --yes) assume_yes=1 ;;
        --uninstall) uninstall=1 ;;
        -h|--help) usage; exit 0 ;;
        *) usage >&2; die "unknown option $1" ;;
    esac
    shift
done

[ "$(id -u)" -ne 0 ] || die "run this as your normal user, not with sudo"
# The program renames its main thread, so look for its path rather than its process name.
if pgrep -u "$(id -u)" -f "^$INSTALL_DIR/bin/orca-slicer" >/dev/null 2>&1; then
    die "OrcaSlicer is running; close it first"
fi

if [ "$uninstall" = 1 ]; then
    rm -rf "$INSTALL_DIR"
    rm -f "$LAUNCHER" "$DESKTOP_FILE" "$ICON_FILE"
    echo "Removed. Your settings are still in ${XDG_CONFIG_HOME:-$HOME/.config}/OrcaSlicer."
    exit 0
fi

[ "$(uname -m)" = x86_64 ] || die "this build is for x86_64 computers"

if [ "$skip_packages" = 0 ]; then
    if command -v pacman >/dev/null 2>&1; then
        # CachyOS and Arch. WebKitGTK shows the Device page; GStreamer, libnice and Python play the camera.
        mapfile -t missing < <(pacman -T webkit2gtk-4.1 gst-plugins-base gst-plugins-good gst-plugins-bad gst-libav libnice libglvnd glu python-gobject || true)
        if [ "${#missing[@]}" -gt 0 ]; then
            echo "Installing missing packages: ${missing[*]}"
            confirm=()
            [ "$assume_yes" = 0 ] || confirm=(--noconfirm)
            sudo pacman -S --needed "${confirm[@]}" "${missing[@]}" ||
                die "package installation failed. Update the system with 'sudo pacman -Syu', then run this again"
        fi
    else
        echo "Note: install WebKitGTK 4.1, the GStreamer good, bad, libav and nice plugins, and PyGObject with your package manager."
    fi
fi

mkdir -p "$DATA_HOME"
work="$(mktemp -d "$DATA_HOME/.orca-slicer-creality.XXXXXX")"
trap 'rm -rf "$work"' EXIT

if [ -z "$appimage" ]; then
    here="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
    if [ -f "$here/$APPIMAGE_NAME" ]; then
        appimage="$here/$APPIMAGE_NAME"
    else
        echo "Downloading OrcaSlicer $VERSION with the Creality patch (about 200 MB)..."
        curl -fL --retry 3 -o "$work/$APPIMAGE_NAME" "$DOWNLOAD_URL"
        appimage="$work/$APPIMAGE_NAME"
    fi
fi
echo "$APPIMAGE_SHA256  $appimage" | sha256sum --check --quiet || die "the AppImage is damaged or is not the one this installer belongs to"

if [ -z "$presets" ]; then
    presets=0
    if [ -e "$PRESET_MARK" ]; then
        presets=1
    elif [ "$assume_yes" = 0 ] && [ -t 0 ] && [ ! -d "$INSTALL_DIR" ]; then
        read -r -p "Also install the Extrautior Hi printer, filament and print presets? [y/N] " answer
        case "$answer" in [yY]*) presets=1 ;; esac
    fi
fi

# Unpacked rather than run as an AppImage, so FUSE is not needed and the presets can be added.
cp "$appimage" "$work/orca.AppImage"
chmod +x "$work/orca.AppImage"
(cd "$work" && ./orca.AppImage --appimage-extract >/dev/null)
app="$work/squashfs-root"
[ -x "$app/AppRun" ] || die "unpacking failed"
if [ "$presets" = 1 ]; then
    cp -R "$app/creality-presets/resources" "$app/"
    touch "$app/.with-presets"
fi

# On Linux the Device page gets the camera from a local helper program (see linux/creality-camera.py).
cat >"$app/libexec/creality-camera.py" <<'CAMERA_HELPER'
@CAMERA_HELPER@
CAMERA_HELPER
chmod 755 "$app/libexec/creality-camera.py"
if ! python3 -I - "$app/resources/web/deviceMgr" <<'CAMERA_PAGE'
import pathlib, sys
edits = [
    # OrcaSlicer passes port=0; the helper listens on 47653.
    ('a!=null?"http://127.0.0.1:"+a+"/videostream?ip="+t:""',
     'a!=null?"http://127.0.0.1:"+(a==="0"?47653:a)+"/videostream?ip="+t:""'),
    # Choose the helper when the page opens, not only after the printer's first message.
    ('let $=Ne.getPrinter(u.address);if($.deviceType==0)if(u.webrtcSupport)R();',
     'let $=Ne.getPrinter(u.address);const lv=Ne.getLinuxVideoUrl(u.address);lv&&($.linuxVideoUrl=lv,$.webrtcSupport=0);'
     'if($.deviceType==0)if(u.webrtcSupport&&!lv)R();'),
]
changed = {}
for page in pathlib.Path(sys.argv[1]).rglob('index.html'):
    name = page.read_text(encoding='utf-8').split('src="./', 1)[1].split('"', 1)[0].split('?', 1)[0]
    script = page.parent / name
    text = script.read_bytes().decode('utf-8')
    for old, new in edits:
        if text.count(old) != 1:
            sys.exit('unexpected Device page: ' + str(script))
        text = text.replace(old, new)
    changed[script] = text
if not changed:
    sys.exit('no Device page found')
for script, text in changed.items():
    script.write_bytes(text.encode('utf-8'))
CAMERA_PAGE
then
    echo "Warning: the camera could not be set up; everything else works." >&2
fi

rm -rf "$INSTALL_DIR"
mv "$app" "$INSTALL_DIR"

mkdir -p "$(dirname "$LAUNCHER")" "$(dirname "$DESKTOP_FILE")" "$(dirname "$ICON_FILE")"
cat >"$LAUNCHER" <<EOF
#!/bin/sh
unset APPDIR APPIMAGE
# The program was built on Ubuntu; without this it asks about the certificate location at every start.
if [ -z "\$SSL_CERT_FILE" ] && [ -r /etc/ssl/certs/ca-certificates.crt ]; then
    export SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt
fi
# Camera helper for the Device page. It ends by itself when OrcaSlicer ends.
if [ -x /usr/bin/python3 ]; then
    /usr/bin/python3 -I "$INSTALL_DIR/libexec/creality-camera.py" --parent \$\$ >/dev/null 2>&1 &
fi
exec "$INSTALL_DIR/AppRun" "\$@"
EOF
chmod +x "$LAUNCHER"
cp "$INSTALL_DIR/resources/images/OrcaSlicer_192px.png" "$ICON_FILE"
cat >"$DESKTOP_FILE" <<EOF
[Desktop Entry]
Type=Application
Name=OrcaSlicer (Creality Hi)
Comment=OrcaSlicer $VERSION with the Creality Hi / CFS patch
Exec="$LAUNCHER" %F
Icon=$ICON_FILE
Terminal=false
Categories=Graphics;3DGraphics;Engineering;
MimeType=model/stl;application/vnd.ms-3mfdocument;application/prs.wavefront-obj;application/x-amf;
EOF
if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database -q "$(dirname "$DESKTOP_FILE")" || true
fi

echo "Installed OrcaSlicer $VERSION with the Creality patch$([ "$presets" = 0 ] || echo " and the Extrautior presets")."
echo "Open \"OrcaSlicer (Creality Hi)\" from the application menu, or run: $LAUNCHER"
