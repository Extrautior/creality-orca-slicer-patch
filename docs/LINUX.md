# Linux build

The Linux release is a complete OrcaSlicer 2.5.4 with the patch built in, not a patcher for an
installed OrcaSlicer. It is made for CachyOS and other Arch-based systems. Other x86_64
distributions as new as Ubuntu 24.04 with WebKitGTK 4.1 should work, but are not tested, and the
installer only installs packages on Arch-based ones.

## What the installer does

`install-linux.sh` changes only your home folder, apart from missing packages:

| Path | Content |
| --- | --- |
| `~/.local/share/orca-slicer-creality` | the unpacked program |
| `~/.local/bin/orca-slicer-creality` | start command |
| `~/.local/share/applications/orca-slicer-creality.desktop` | menu entry |

It also sets up the camera: a small helper program inside the program folder, and two changes to the Device page.

Settings are in `~/.config/OrcaSlicer`, shared with an official OrcaSlicer if you have one.
The AppImage is checked against the SHA-256 in the installer before it is used. It is unpacked,
so FUSE is not needed. The AppImage from the release page also runs on its own, without the presets
and without the camera picture.

Packages used: `webkit2gtk-4.1 gst-plugins-base gst-plugins-good gst-plugins-bad gst-libav libnice libglvnd glu python-gobject`.

## Camera

On Linux the Device page expects a local program that receives the camera and passes it on as images.
Creality Print has one; here [creality-camera.py](../linux/creality-camera.py) does it. The start command
runs it together with OrcaSlicer, it accepts connections only from this computer (`127.0.0.1:47653`),
and it ends with OrcaSlicer. WebKitGTK cannot play the Hi's camera directly: the printer ignores
connection offers that are not written the way Chromium writes them, and its video timestamps run
about 20 times too fast, so the picture looks frozen.

## Troubleshooting

- **It does not open:** run `~/.local/bin/orca-slicer-creality` in a terminal and read the last lines.
- **Window or 3D view problems on Wayland:** try `GDK_BACKEND=x11 ~/.local/bin/orca-slicer-creality`.
- **Package installation fails with 404:** run `sudo pacman -Syu`, then the installer again.
- **No camera picture:** start OrcaSlicer with its menu entry or start command, not the AppImage, and check
  that `gst-plugins-bad`, `gst-libav`, `libnice` and `python-gobject` are installed. If it still stays
  away, restart the printer: its camera service can get stuck. The
  printer's own page at `http://PRINTER-ADDRESS:4408` may show the camera in a normal browser.

## Build

[linux-2.5.yml](../.github/workflows/linux-2.5.yml) builds on Ubuntu 24.04;
[linux-install.yml](../.github/workflows/linux-install.yml) installs, starts and slices with the result on CachyOS;
[linux-webview.yml](../.github/workflows/linux-webview.yml) tests the Device page in CachyOS's WebKitGTK
against a fake printer. The same steps by hand, on Ubuntu 24.04 with PowerShell 7:

```bash
git clone --branch v2.5.4 --depth 1 https://github.com/OrcaSlicer/OrcaSlicer.git orca
pwsh ./scripts/prepare-2.5.ps1 -OrcaSource orca -WorkDirectory build/downloads
cd orca && sudo ./build_linux.sh -ur && ./build_linux.sh -drlL && ./build_linux.sh -isrlL && cd ..
./scripts/package-linux.sh orca dist RELEASE_TAG
```
