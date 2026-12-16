"""Offline structural checks, not a replacement for the Khronos validator."""
import hashlib
import json
import re
import struct
import sys
from pathlib import Path


def require(condition, message):
    if not condition:
        raise ValueError(message)


def check(folder):
    manifest = folder / 'manifest.json'
    require(not manifest.is_symlink(), 'linked manifest')
    data = json.loads(manifest.read_text())
    require(data['version'] == 1 and data['stages'], 'invalid version or empty package')
    ids = set()
    for stage in data['stages']:
        key = stage['id']
        require(re.fullmatch('[a-z][a-z0-9-]*', key) and key not in ids, 'invalid or duplicate ID')
        ids.add(key)
        require(stage['file'] == key + '.glb', 'invalid stage filename')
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


if __name__ == '__main__':
    check(Path(sys.argv[1]))
