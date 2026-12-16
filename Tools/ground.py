"""Opt specific baked landscape colours into the viewer's daylight rig."""


def light_paint(doc, names):
    pending = set(names)
    for material in doc.get('materials', []):
        name = material.get('name')
        if name not in names:
            continue
        pbr = material.get('pbrMetallicRoughness', {})
        if (name not in pending or 'emissiveTexture' not in material
                or material.get('emissiveFactor') != [1, 1, 1]
                or pbr.get('baseColorFactor') != [0, 0, 0, 1]
                or 'baseColorTexture' in pbr or material.get('extensions')):
            raise ValueError(f'Expected unique emission-only ground paint: {name}')
        pending.remove(name)
        pbr.pop('baseColorFactor')
        pbr.update(baseColorTexture=material.pop('emissiveTexture'),
                   metallicFactor=0, roughnessFactor=1)
        material.pop('emissiveFactor')
    if pending:
        raise ValueError(f'Missing paint materials: {sorted(pending)}')
