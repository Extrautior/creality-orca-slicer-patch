# Release Notes

## v2.5.4-creality-cfs-r1-20261224

Port to OrcaSlicer 2.5.4 stable, and the first Linux build. Details:
[release/RELEASE_NOTES_2.5.4_r1.md](../release/RELEASE_NOTES_2.5.4_r1.md),
[ORCA_2.5.4_PORT.md](ORCA_2.5.4_PORT.md) and [LINUX.md](LINUX.md).

## v2.5.3-creality-cfs-r1-20261211

Port to OrcaSlicer 2.5.3 stable and remaining-time investigation. Details:
[release/RELEASE_NOTES_2.5.3_r1.md](../release/RELEASE_NOTES_2.5.3_r1.md),
[ORCA_2.5.3_PORT.md](ORCA_2.5.3_PORT.md) and [REMAINING_TIME.md](REMAINING_TIME.md).

## v2.4.2-creality-cfs-r1-20260709

First Creality Hi / CFS patch for OrcaSlicer 2.4.2 official release.

### Added

- Port of the working OrcaSlicer 2.4 beta Creality Hi / CFS patch to upstream `v2.4.2`.
- Compatibility with the official 2.4.2 Windows x64 executable and DLL hashes.
- Creality Hi/CFS mapping, sync, material edit, feed, retract, upload, and start-print support.
- Creality device page, camera/WebRTC bridge, local-file export, and logo-light controls.
- Timelapse **Off** option remains available for Creality/time-lapse-capable printers and persists when presets reload.

### Preserved

- OrcaSlicer 2.4.2 feature set and webview behavior.
- The previous r3 timelapse G-code suppression when Timelapse is set to **Off**.

### Validation

- Full Windows Release build succeeded against upstream `v2.4.2`.
- Source patch applies cleanly to upstream commit `8500fcdc`.

## v2.4.0-beta-creality-cfs-r3-20260616

Timelapse visibility and disable-control fix for the OrcaSlicer 2.4.0-beta Creality Hi / CFS patch.

### Fixed

- Show the **Timelapse** row for printers that provide `time_lapse_gcode`, including Creality Hi profiles.
- Add an explicit **Off** value to the OrcaSlicer 2.4 beta Timelapse setting.
- Suppress Creality/non-BBL timelapse G-code emission when Timelapse is set to **Off**.

### Preserved

- All previous Creality Hi / CFS workflow fixes from r1 and r2.
- OrcaSlicer 2.4 beta printer web-handler and webview behavior.

## v2.4.0-beta-creality-cfs-r2-20260616

Feature-preservation refresh for the OrcaSlicer 2.4.0-beta Creality Hi / CFS patch.

### Fixed

- Restored OrcaSlicer's upstream 2.4 beta webview resize workaround in the patched printer webview path.
- Re-applied that workaround after the Creality page resets injected scripts, so the Creality bridge no longer drops upstream webview behavior.

### Checked

- The visible OrcaSlicer 2.4 beta timelapse settings remain present in the patched source tree.
- The Creality device-page bundle still includes timelapse/performance/camera strings and controls from the bundled page.
- Source patch applies cleanly to the exact upstream beta commit `fc9a8aa9`.

## v2.4.0-beta-creality-cfs-r1-20260612

First Creality Hi / CFS patch for OrcaSlicer 2.4.0-beta.

### Added

- Port of the working 2.3.2 Creality device page and CFS workflow.
- Compatibility with OrcaSlicer's new 2.4 printer web-handler implementation.
- Creality Hi/CFS mapping, sync, material edit, feed, and retract support.
- External spool-holder selection.
- Camera/WebRTC, local-file export, and logo-light bridges.
- Creality layer/time and flush metadata.
- Corrected 0.4 mm and 0.6 mm Hi profiles.

### Installer Safety

- Exact clean-beta executable and DLL verification.
- SHA-256 verification of all 207 payload files.
- Transactional backup and post-install verification.
- Byte-for-byte rollback.
- Stale 2.3.2 marker handling.
- Unsupported-build rejection.
- Rollback protection after an OrcaSlicer update.

### Validation

- Full Windows Release build succeeded.
- Source patch applies cleanly to the upstream beta tag.
- Patched OrcaSlicer launched and remained responsive.
- Install and rollback were tested against a disposable copy.

Physical printer/CFS printing was not performed as part of the automated validation.

## Previous Release

The OrcaSlicer 2.3.2 stable patch remains available in the earlier tagged releases and in `patches/creality-orca-2.3.2.patch`.
