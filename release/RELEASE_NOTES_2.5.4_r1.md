# Creality Hi / CFS Patch for OrcaSlicer 2.5.4 — revision 1

**Windows x64:** patch installer for official OrcaSlicer 2.5.4 stable (commit `74449c73`), signed
installer or portable ZIP. Coming from an older patch: choose **Restore Backup** in that patch's
installer, update to official 2.5.4, then run this installer.

**Linux x86_64 (new):** a complete patched OrcaSlicer for CachyOS / Arch. In a terminal:

```bash
curl -fLO https://github.com/Extrautior/creality-orca-slicer-patch/releases/latest/download/install-linux.sh
bash install-linux.sh
```

## What's new

- Ported to OrcaSlicer 2.5.4 with every 2.5.3 feature carried over.
- First Linux build. The Extrautior presets stay optional, as on Windows.
- Creality bundle version `02.03.02.96` (`02.03.02.95` without the optional presets).

## Not verified

No real printer was used with this build. The Device page, CFS feed/retract, camera, mapping on the
printer and a real print need owner testing on both systems. The Windows installer is unsigned;
Windows may ask for review.
