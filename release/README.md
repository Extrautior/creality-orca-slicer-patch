# Release Files

Large binaries are published as GitHub Release assets.

The current `2.5.4` revision 1 release includes:

- `Creality-OrcaSlicer-2.5.4-Patch-Installer.exe`
- `Creality-OrcaSlicer-2.5.4-Source.zip`
- `creality-orca-2.5.4.patch`
- `payload-manifest.json` and `payload-manifest-no-profiles.json`
- `README.txt`
- `SHA256SUMS.txt`
- Linux: `Creality-OrcaSlicer-2.5.4-x86_64.AppImage`, `install-linux.sh` and `SHA256SUMS-linux.txt`

The Windows files are built locally by `scripts/package-2.5.ps1` into `release/2.5.4/` (not committed);
the Linux files come from the GitHub Actions workflows, see [LINUX.md](../docs/LINUX.md).
Release notes: [RELEASE_NOTES_2.5.4_r1.md](RELEASE_NOTES_2.5.4_r1.md).

Verify downloaded files against `SHA256SUMS.txt`.
