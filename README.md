# Creality Hi / CFS Patch for OrcaSlicer

Unofficial Creality Hi / CFS patch for **OrcaSlicer 2.5.4 stable**, upstream commit
`74449c731fb5ebcbb13dd950aa2016feef83a76c`,
for **Windows x64** and **Linux x86_64** (made for CachyOS / Arch).

## Download

- **Windows:** [patch installer](https://github.com/Extrautior/creality-orca-slicer-patch/releases/latest/download/Creality-OrcaSlicer-2.5.4-Patch-Installer.exe)
- **Linux:** [install-linux.sh](https://github.com/Extrautior/creality-orca-slicer-patch/releases/latest/download/install-linux.sh), see [Install on Linux](#install-on-linux)

The current release is **2.5.4 revision 1**. Older 2.5.3, 2.5.0 and 2.4 installers remain in the
[release archive](https://github.com/Extrautior/creality-orca-slicer-patch/releases).
On Windows use the matching official OrcaSlicer version; other versions are rejected.

## Install on Linux

Run this in a terminal, as your normal user (no `sudo`):

```bash
curl -fLO https://github.com/Extrautior/creality-orca-slicer-patch/releases/latest/download/install-linux.sh
bash install-linux.sh
```

It downloads the complete patched OrcaSlicer, checks it, and adds **OrcaSlicer (Creality Hi)**
to the application menu. You do not need the official OrcaSlicer. On CachyOS and Arch it also
offers to install missing packages (the web view for the Device page, and camera support).
It asks whether to add the optional Extrautior presets; `--with-presets` or `--no-presets`
answers in advance.

- **Update:** download and run the new `install-linux.sh`. Your settings and preset choice stay.
- **Remove:** `bash install-linux.sh --uninstall`. Your settings and projects stay.
- Then continue with step 5 below. See [LINUX.md](docs/LINUX.md) for details and troubleshooting.

## Install on Windows

1. Install official **OrcaSlicer 2.5.4 stable, Windows x64** (installer or portable).
   Coming from an older patch: choose **Restore Backup** in that patch's installer,
   update to official 2.5.4, then run this installer.
2. Close OrcaSlicer normally and run the patch installer.
3. Select the OrcaSlicer folder and choose **Install / Verify**. Approve Windows
   administrator permission when installing under Program Files.
4. Optionally check **Install Extrautior Hi printer, filament and print presets**.
   This is **unchecked by default**. The device page, CFS and flushing fixes install
   with either choice. Existing user presets are not replaced. Presets installed
   by an earlier patch are retained when this box is left unchecked.
5. Reopen OrcaSlicer. Set your printer connection to **Creality Print** and enter
   your own address. The Device tab opens the Creality page. In Prepare, use
   **Synchronize filament list from AMS/CFS** beside the Filament heading.

When selected, the optional bundle adds **Creality Hi 0.4 nozzle - Extrautior**,
four process presets (0.08/0.12/0.20/0.28 mm) and six filament presets: Duramic PLA,
Inslogic PLA PRO, Inslogic WoodFill PLA, Sunlu HS PLA+ 2.0, Generic PETG and Yasin ABS.
Addresses, credentials and personal preset metadata are excluded.

On Windows, run the same installer and choose **Restore Backup** to undo the last installation
or preset addition. Backups are stored under `%LOCALAPPDATA%\CrealityOrcaPatcher`.

## Features and validation

- Creality device page, Hi/CFS discovery and filament sync, mapping, slot controls,
  external spool selection, camera bridge, local-file export and logo-light controls.
- Exported Creality **flush_multiplier always stays 1**. The chosen factor is baked
  into exported volumes, including factors below 1. Saved project matrices stay unbaked.
- Orca 2.5 webview lifecycle and asynchronous printer-query behavior are preserved.
- Complete Creality preset bundle for Orca 2.5's `.opc` cache packaging.
- Optional public presets; existing user profiles are preserved.
- **Print time estimate**: the printer counts the slicer's estimate down, so a
  too-short estimate makes the remaining time reach 0 early and then jump. The
  optional Hi preset now uses the firmware's real limits (XY 300 mm/s, Z 20 mm/s,
  Z accel 500), which makes estimates longer and closer to reality without changing
  the print. If you use your own printer preset, set those four limits yourself.
  **This improves the estimate but does not completely resolve the discrepancy:**
  prints still run a few percent longer than estimated (about 6 % in the measured
  case), so the countdown can still reach 0 shortly before a long print finishes.
  An opt-in printer setting, *Align file progress with print time (Creality)*, is
  disabled by default; it only improves the value shown after that jump and makes
  files 50–80 % larger. See [REMAINING_TIME.md](docs/REMAINING_TIME.md).

The full native Windows build of 2.5.4 and real G-code exports (flush factors 0 to 2, single and
multicolor) passed, as did the installer's install, verification, tamper rejection and exact
rollback tests. On CachyOS (in a container, without a graphics card) the Linux build installed,
opened, sliced the same G-code tests and uninstalled, and its Device page worked in the system's
web view against a simulated printer.
The 2.5.0 release was observed on a Hi with four CFS slots; with 2.5.4 on Linux, the Device
page and live camera were checked on a real Hi. CFS feed/retract and supervised printing, and
everything on Windows with 2.5.4, still require owner validation. The patch changes no printer firmware.

The Windows installer verifies exact supported core hashes, backs up changed files and
verifies the complete installed payload. Modified or unsupported builds are rejected.
It is not code-signed; Windows or endpoint protection may prompt for review.

## Source

- [2.5.4 source patch](patches/creality-orca-2.5.4.patch), the same for Windows and Linux (older versions are in `patches/`)
- [2.5.4 port notes](docs/ORCA_2.5.4_PORT.md), [2.5.3 port notes](docs/ORCA_2.5.3_PORT.md) and [2.5 build notes](docs/ORCA_2.5_PORT.md)
- [2.5.4 revision 1 release notes](release/RELEASE_NOTES_2.5.4_r1.md)
- `linux/install.sh` and `scripts/package-linux.sh` make the Linux release; [linux-2.5.yml](.github/workflows/linux-2.5.yml) builds it on GitHub.
- `tools/remaining-time-replay.mjs` replays recorded or simulated remaining time.
- `installer/` contains the .NET WinForms installer and transactional patch engine.
- `scripts/package-2.5.ps1` builds and tests the release from a native Orca build.
