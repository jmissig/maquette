"""Offline structural checks, not a replacement for the Khronos validator."""
import hashlib
import json
import math
import re
import struct
import sys
from pathlib import Path


def require(condition, message):
    if not condition:
        raise ValueError(message)


def check_floors(floors):
    require(isinstance(floors, list), 'expected an ordered floor list')
    ids = set()
    for i, floor in enumerate(floors):
        require(isinstance(floor, dict) and all(isinstance(floor.get(k), str) and floor[k].strip()
                for k in ('id', 'label')), 'expected floor id and label')
        require(floor['id'] not in ids, 'duplicate floor id')
        ids.add(floor['id'])
        y = floor.get('cutY')
        if i == 0:
            require(y is None, 'first floor must show the full building')
        else:
            require(type(y) in (int, float) and math.isfinite(y) and abs(y) <= 3.4028234e38,
                    'expected finite cutY in metres')


def check(folder):
    manifest = folder / 'manifest.json'
    require(not manifest.is_symlink(), 'linked manifest')
    data = json.loads(manifest.read_text())
    require(data['version'] == 1 and data['stages'], 'invalid version or empty package')
    yaw = data.get('opening', {}).get('frontYaw', 0)
    require(type(yaw) in (int, float) and -360 <= yaw <= 360, 'invalid front yaw')
    check_floors(data.get('floors', []))
    ids = set()
    for stage in data['stages']:
        key = stage['id']
        require(re.fullmatch('[a-z][a-z0-9-]*', key) and key not in ids, 'invalid or duplicate ID')
        ids.add(key)
        require(stage['file'] == key + '.glb', 'invalid stage filename')
    require('rim' not in ids or 'ground' in ids, 'rim requires ground')
    require(ids <= {'ground', 'rim', 'exterior', 'shared', 'neighborhood', 'surround', 'plants', 'interior'} and ids & {'exterior', 'shared'},
            'expected supported stages and opening geometry')
    for stage in data['stages']:
        key = stage['id']
        path = folder / stage['file']
        require(not path.is_symlink(), 'linked stage')
        with path.open('rb') as f:
            digest = hashlib.sha256()
            for chunk in iter(lambda: f.read(1048576), b''):
                digest.update(chunk)
            require(digest.hexdigest() == stage['sha256'], 'digest mismatch')
            f.seek(0)
            magic, version, size, length, kind = struct.unpack('<4sIII4s', f.read(20))
            require((magic, version, size, kind) == (b'glTF', 2, path.stat().st_size, b'JSON'), 'bad GLB')
            doc = json.loads(f.read(length))
        require(all('uri' not in x for k in ('images', 'buffers') for x in doc.get(k, [])), 'external URI')
        require(sum('mesh' in n for n in doc['nodes']) == stage['meshNodes'] > 0, 'mesh count')
        channels = set()
        for mesh in doc['meshes']:
            for prim in mesh['primitives']:
                attrs = prim['attributes']
                channels.update(k for k in attrs if k.startswith('TEXCOORD_'))
                if 'material' in prim:
                    mat = doc['materials'][prim['material']]
                    for block in [mat, mat.get('pbrMetallicRoughness', {})]:
                        for name, slot in block.items():
                            if name.endswith('Texture'):
                                uv = slot.get('texCoord', 0)
                                require(uv in (0, 1) and f'TEXCOORD_{uv}' in attrs,
                                        f'{key}: {name} needs unsupported or missing UV {uv}')
        print(key, size, stage['meshNodes'], sorted(channels))
    return data


if __name__ == '__main__':
    check(Path(sys.argv[1]))
