# OrcaSlicer 2.5.3 port

Target: Windows x64 official **v2.5.3** stable (released 2026-11-28), commit
`40c05129f566f3aef354ef4f9a6b3761fc678365`. 2.5.0 (`40ecc66f`) is an ancestor;
169 upstream commits separate the two releases. The previous patch is described in
[ORCA_2.5_PORT.md](ORCA_2.5_PORT.md); everything listed there is carried forward
unless noted below.

The 2.5.3 patch was ported commit-by-commit onto the new tag, not reapplied blindly.
Four files conflicted:

| File | Resolution |
| --- | --- |
| `deps/wxWidgets/wxWidgets.cmake` | Upstream now clones non-shallow and builds expat statically itself, so the patch hunk was dropped. |
| `resources/profiles/Creality.json` | Patch index kept, upstream additions verified present, bundle version raised to `02.03.02.94` (`.93` without the optional presets). |
| `src/slic3r/Utils/CrealityPrint.hpp` | The patch's `CfsSlotInfo` API kept; its box query now reuses upstream `ws_query_slots`, which also understands CFS-Lite (#17702). |
| `src/slic3r/GUI/PrinterWebView.cpp` | Upstream's `IsShownOnScreen()` deferred load adopted; the patch's deferred-URL bookkeeping kept inside it. |

## Upstream changes adopted instead of patch code

- Non-shallow wxWidgets clone and static expat (replaces the patch's cmake hunk).
- Deferred Device-page loading while the tab is hidden.
- CFS/CFS-Lite slot query (replaces the patch's own WebSocket box query; the patch's
  parser for slot metadata, external spool and malformed responses is unchanged).
- Upstream 97d9881a5 divides the flush multiplier back out when a G-code file is
  opened in the viewer. Creality exports record a multiplier of 1, so it is a no-op
  for them: opening an exported Creality G-code shows the baked matrix with
  multiplier 1, exactly as 2.5.0 did. Saved projects keep the unbaked matrix.

Checked and unchanged between 2.5.0 and 2.5.3: the stock Hi 0.4/0.6 profiles
(byte-identical), upstream's `cfs_capable_models` (still lacks F018, so the patch
entry stays), and #14763 (tool change before start G-code; it only triggers when the
first filament prints, and does not interact with the CFS mapping).

## Remaining-time accuracy (separate commit)

See [REMAINING_TIME.md](REMAINING_TIME.md). The port and the time fix are separate
commits in this repository and in the Orca source branch; `patches/creality-orca-2.5.3.patch`
contains both. The port alone is the first commit's version of that file.

## Build

Requires Visual Studio 2022 C++ build tools, CMake, Ninja (shipped with VS),
native Windows Perl (Strawberry) and the .NET 8 targeting pack (a .NET 8+ SDK).
The packaging scripts need PowerShell 7 (`pwsh`).

```powershell
git clone --branch v2.5.3 --depth 1 https://github.com/OrcaSlicer/OrcaSlicer.git orca
pwsh ./scripts/prepare-2.5.ps1 -OrcaSource orca -WorkDirectory build/downloads
Push-Location orca
./build_win.bat -d --arch x64 --msvc --msbuild --vs 2022 -j 8
./build_win.bat -s -i --arch x64 --msvc --ninja -j 8
Pop-Location
pwsh ./scripts/package-2.5.ps1 -BuiltDirectory orca/build/OrcaSlicer -WorkDirectory build/package
```

Both scripts default to `config/orca-2.5.3.json`; pass `-Config config/orca-2.5.0.json`
to rebuild the previous release. Keep the source path short (for example `C:\ob\orca`).
If `NoDefaultCurrentDirectoryInExePath` is set in your environment, call
`build_win.bat` by its full path.

## Installer compatibility

`config/orca-2.5.3.json` pins the official 2.5.3 Windows x64 portable archive
(SHA-256 `B584B648…5EA5E2`) and both clean core hash pairs: the portable ZIP and the
signed installer's program files (exe `EA986E54…509884D`, dll `B32A12B2…742D030`).
All four core files carry valid ORCASLICER PTE. LTD. signatures. Any other build is
rejected, including a 2.5.0 installation, patched or not: update OrcaSlicer to the
official 2.5.3 first. If an earlier patch's Extrautior presets are still present
(its marker is found), they are kept even when the preset box is left unchecked, as
in revision 4. The installer backs up every file it changes and Restore returns the
folder exactly to its pre-install state.
