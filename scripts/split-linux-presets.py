"""Move the optional Extrautior presets of an unpacked AppImage into an overlay the Linux installer can apply."""
import argparse
import json
from pathlib import Path
import shutil

from preset_variant import INDEX, MODEL, is_optional, without_presets

p = argparse.ArgumentParser()
p.add_argument('--appdir', type=Path, required=True)
a = p.parse_args()
overlay = a.appdir / 'creality-presets'
if overlay.exists():
    raise SystemExit('This AppImage was already split.')
optional = {f.relative_to(a.appdir).as_posix() for f in (a.appdir / 'resources/profiles/Creality').rglob('*.json')}
optional = {rel for rel in optional if is_optional(rel)}
assert len(optional) == 11, sorted(optional)
for rel in sorted(optional) + [INDEX, MODEL]:
    source, dest = a.appdir / rel, overlay / rel
    dest.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(source, dest)
    if rel in optional:
        source.unlink()
    else:
        data = without_presets(rel, json.loads(source.read_text(encoding='utf-8-sig')), optional)
        source.write_text(json.dumps(data, indent=2), encoding='utf-8')
# Both variants must be complete: every indexed file present, and none left over.
for name, root in (('without presets', [a.appdir]), ('with presets', [overlay, a.appdir])):
    def find(rel):
        return next((r / rel for r in root if (r / rel).is_file()), None)
    index = json.loads(find(INDEX).read_text(encoding='utf-8-sig'))
    for section in ('machine_model_list', 'machine_list', 'process_list', 'filament_list'):
        for entry in index[section]:
            assert find('resources/profiles/Creality/' + entry['sub_path']), (name, entry['sub_path'])
    print(f"PASS: Creality bundle {index['version']} {name} is complete.")
