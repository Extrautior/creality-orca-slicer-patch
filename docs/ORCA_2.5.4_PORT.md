# OrcaSlicer 2.5.4 port

Target: official **v2.5.4** stable (released 2026-12-14), commit `74449c731fb5ebcbb13dd950aa2016feef83a76c`,
100 upstream commits after 2.5.3. One source patch builds on Windows x64 and Linux x86_64.
[ORCA_2.5.3_PORT.md](ORCA_2.5.3_PORT.md) describes everything carried forward.

| File | Resolution |
| --- | --- |
| `resources/profiles/Creality.json` | Upstream's index kept with the patch entries; bundle version `02.03.02.96` (`.95` without the optional presets), above both upstream and the 2.5.3 patch. |
| `src/slic3r/GUI/GUI_ObjectList.cpp` | Upstream now shows list tooltips on Linux too. The patch's click menu for the filament column stays Windows-only; Linux uses upstream's own selector. |

Upstream's new LAN upload and start for K-series printers (#18138) uses the same start command
builder as the patch, with the same mapping format. OrcaSlicer's dependencies did not change
between 2.5.3 and 2.5.4, so an existing 2.5.3 dependency build can be reused with `--deps-dir`.

## Linux changes in the patch

- The Creality device page is a local file. WebKitGTK blocks its requests to the printer, and
  some versions have WebRTC (the camera) switched off by default; `enable_creality_page_features()` in
  `PrinterWebView.cpp` turns both on. Edge WebView2 on Windows needs neither.
- Export paths from file dialogs go through `into_path()`. The AppImage runs with `LC_ALL=C`, where
  the earlier conversion fails for folders with non-ASCII names.

## Build

Windows: as in the 2.5.3 notes, with tag `v2.5.4`; the scripts default to `config/orca-2.5.4.json`.
Linux: see [LINUX.md](LINUX.md#build).

## Windows installer compatibility

`config/orca-2.5.4.json` pins the official portable archive (SHA-256 `8378DC73…BEBCF2D`) and the clean
core hashes of both the portable ZIP and the signed installer. All four core files carry valid
ORCASLICER PTE. LTD. signatures. Other builds are rejected, patched or not.
