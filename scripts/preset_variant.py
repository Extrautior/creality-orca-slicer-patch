"""The Creality bundle without the 11 optional Extrautior presets, shared by the Windows and Linux packaging."""
from pathlib import Path

PREFIX = 'resources/profiles/'
INDEX = PREFIX + 'Creality.json'
MODEL = PREFIX + 'Creality/machine/Creality Hi.json'


def is_optional(rel):
    return rel.startswith(PREFIX + 'Creality/') and Path(rel).name.startswith('Extrautior ')


def without_presets(rel, data, optional):
    """Return the parsed INDEX or MODEL file with every reference to the optional presets removed."""
    if rel == INDEX:
        # The variant without presets sorts just below the full bundle, e.g. 02.03.02.95 for 02.03.02.96.
        parts = data['version'].split('.')
        parts[-1] = '%02d' % (int(parts[-1]) - 1)
        data['version'] = '.'.join(parts)
        for section in ('machine_model_list', 'machine_list', 'process_list', 'filament_list'):
            data[section] = [x for x in data[section] if PREFIX + 'Creality/' + x['sub_path'] not in optional]
    elif rel == MODEL:
        data['default_materials'] = ';'.join(x for x in data['default_materials'].split(';')
                                              if not x.endswith('@Extrautior Hi'))
    else:
        raise ValueError(rel)
    return data
