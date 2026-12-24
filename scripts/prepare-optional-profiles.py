"""Create the unchecked installer variant without the 11 Extrautior presets."""
import argparse
import copy
import hashlib
import json
from pathlib import Path

from preset_variant import INDEX, MODEL, is_optional, without_presets

p = argparse.ArgumentParser()
p.add_argument('--payload', type=Path, required=True)
a = p.parse_args()
root = a.payload / 'root'
manifest_path = a.payload / 'manifest.json'
full = json.loads(manifest_path.read_text(encoding='utf-8-sig'))
full['IncludeProfiles'] = True
manifest_path.write_text(json.dumps(full, indent=2), encoding='utf-8')
base = copy.deepcopy(full)
base['IncludeProfiles'] = False
owner_files = {f['RelativePath'] for f in full['Files'] if is_optional(f['RelativePath'])}
assert len(owner_files) == 11, owner_files
base['Files'] = [f for f in base['Files'] if f['RelativePath'] not in owner_files]
for entry in base['Files']:
    rel = entry['RelativePath']
    if rel not in (INDEX, MODEL):
        continue
    data = without_presets(rel, json.loads((root / rel).read_text(encoding='utf-8-sig')), owner_files)
    source = '_variants/no-profiles/' + rel
    dest = root / source
    dest.parent.mkdir(parents=True, exist_ok=True)
    dest.write_text(json.dumps(data, indent=2), encoding='utf-8')
    entry.update(SourceRelativePath=source, Size=dest.stat().st_size,
                 Sha256=hashlib.sha256(dest.read_bytes()).hexdigest().upper())
(a.payload / 'manifest-no-profiles.json').write_text(json.dumps(base, indent=2), encoding='utf-8')
print('Prepared optional profiles: unchecked skips all 11 presets and their index/default references.')
