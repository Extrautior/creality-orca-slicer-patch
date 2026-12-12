# Creality Hi / CFS Patch for OrcaSlicer 2.5.3 — revision 1

Supports official OrcaSlicer 2.5.3 stable Windows x64 (commit `40c05129`), both the
signed installer and the portable ZIP. Other versions are rejected. Close Orca
normally before running the patcher.

Coming from the 2.5.0 patch: choose **Restore Backup** in the 2.5.0 patch installer,
update to official 2.5.3, then run this installer.

## What's new

- **Ported to OrcaSlicer 2.5.3.** Every 2.5.0 r4 feature is carried over: Creality
  Device page, Hi/CFS discovery and filament sync/mapping, CFS slot controls, external
  spool, camera bridge, local-file export, logo light, asynchronous printer
  communication, and the flush fix (exported `flush_multiplier` always 1, chosen
  factor baked into exported volumes once, project matrices left unbaked).
- **Upstream code adopted where it now covers the patch:** non-shallow wxWidgets and
  static expat, deferred Device-page loading, and the CFS/CFS-Lite slot query.
- **Remaining-time investigation.** The printer counts the slicer's estimate down and
  only then switches to file-progress extrapolation. A too-short estimate therefore
  shows 0 while still printing, then jumps.
  - The optional Extrautior Hi preset now uses the firmware's real limits: XY
    300 mm/s, Z 20 mm/s, Z acceleration 500. On the owner's COOKIES DE NATAL print
    this moves the estimate from 231.2 to 236.9 min (actual 251.9). G-code motion is
    unchanged. If you use your own printer preset, set the same four values.
  - **This improves the estimate but does not completely resolve the remaining-time
    discrepancy.** About 6 % of print time is still unaccounted for in the measured
    case, so on long prints the countdown can still reach 0 shortly before the end.
  - New opt-in printer setting *Align file progress with print time (Creality)*
    (Printer settings → Advanced). It makes the value after that jump follow the
    estimate, mainly useful for multicolor prints with late swaps. Files grow by about
    50–80 %. Off by default.
  - `tools/remaining-time-replay.mjs` replays recorded telemetry or simulates the
    printer's display for any exported G-code.
- Creality bundle version `02.03.02.94` (`02.03.02.93` without the optional presets).

## Verified locally

- Full native Windows x64 build of patched 2.5.3 (VS 2022, MSVC, Ninja).
- Real Hi G-code exports at flush multipliers 0, 0.35, 0.5, 0.7, 1, 1.3, 1.5 and 2,
  plus a single-color export. The exported multiplier is always 1, volumes are scaled
  once, and project values are preserved.
- Progress alignment only adds comment lines, and is absent when the option is off.
- CFS slot parser and flush export (compiled), webview bridge, public presets,
  profile validation, and the planner and replay-harness unit tests.
- Installer fixture: dry run, stale marker, install, hashes, idempotence, tampering,
  rollback protection, exact restore, unsupported build.

## Not verified

No print was made with this build. The Device page, CFS feed/retract, camera, mapping
on the printer, and the remaining-time behaviour on a real print need owner testing.
The installer is unsigned; Windows may ask for review.
