"""Build a private Maquette comparison from registered schema-5 site stages."""
import argparse
import hashlib
import json
import re
import shutil
import struct
from pathlib import Path

from check import check, require
from uv import compact, slots

SITE = ('ground', 'neighborhood', 'surround', 'plants')


def resource(folder, uri, prefix, suffixes):
    require(isinstance(uri, str) and re.fullmatch(prefix + r'-[a-f0-9]{64}\.[a-z]+', uri),
            'expected a hashed local resource')
    path = folder / uri
    require(path.suffix in suffixes and not path.is_symlink(), 'unsupported resource')
    data = path.read_bytes()
    require(path.stem == prefix + '-' + hashlib.sha256(data).hexdigest(), 'resource hash mismatch')
    return data


def unpack(data):
    magic, version, size, length, tag = struct.unpack_from('<4sIII4s', data)
    require((magic, version, size, tag) == (b'glTF', 2, len(data), b'JSON'), 'bad GLB')
    end = 20 + length
    doc = json.loads(data[20:end])
    require(struct.unpack_from('<I4s', data, end) == (len(data) - end - 8, b'BIN\0'), 'bad BIN')
    require(len(doc['buffers']) == 1 and 'uri' not in doc['buffers'][0]
            and not doc.get('animations') and not doc.get('skins'), 'expected static site GLB')
    return doc, memoryview(data)[end + 8:]


def active(doc, names=None):
    result = []
    for index in doc['scenes'][doc.get('scene', 0)]['nodes']:
        node = doc['nodes'][index]
        require(not any(k in node for k in ('children', 'skin', 'extensions', 'weights')),
                'expected flat static site nodes')
        if 'mesh' not in node:
            continue
        if names is not None:
            if node.get('name') not in names:
                continue
        else:
            tags = node.get('extras', {})
            grade, skin = tags.get('gradeVisibility', 'both'), tags.get('skin68', 'both')
            require(grade in ('both', 'full', 'shallow') and skin in ('both', 'site', 'rooms'),
                    'unknown visibility tag')
            if grade == 'shallow' or skin == 'rooms' or tags.get('sky68'):
                continue
        result.append(node)
    if names is not None:
        require(sorted(n['name'] for n in result) == sorted(names), 'missing or ambiguous local meshes')
    require(result, 'empty site stage')
    return result


def pack(doc, binary, nodes, folder, local=None):
    """Copy only reachable static data. Preserve mesh sharing and node transforms."""
    out = {'asset': {'version': '2.0'}, 'scene': 0, 'scenes': [{'nodes': list(range(len(nodes)))}]}
    raw = bytearray()
    cache = {}
    refs = dict(mesh='meshes', indices='accessors', material='materials', bufferView='bufferViews',
                sampler='samplers', source='images')
    used = set()

    def append(data):
        raw.extend(bytes(-len(raw) % 4))
        start = len(raw)
        raw.extend(data)
        return start

    def walk(record, field=''):
        result = {}
        for k, value in record.items():
            if k == 'extras':
                continue
            require(k not in ('targets', 'sparse', 'uri'), 'unsupported resource or geometry')
            if k == 'extensions':
                require(all(x.startswith('KHR_materials_') or x == 'KHR_texture_transform'
                            for x in value), 'unsupported encoding')
                used.update(value)
            kind = refs.get(k)
            if field == 'attributes':
                kind = 'accessors'
            if field.endswith('Texture') and k == 'index':
                kind = 'textures'
            if kind:
                result[k] = take(kind, value)
            elif isinstance(value, dict):
                result[k] = walk(value, k)
            elif k == 'primitives':
                result[k] = [walk(pr) for pr in value]
            else:
                result[k] = value
        return result

    def take(kind, index):
        require(type(index) is int and 0 <= index < len(doc[kind]), 'bad reference')
        key = kind, index
        if key in cache:
            return cache[key]
        src = doc[kind][index]
        if kind == 'images' and 'uri' in src:
            require(src.get('mimeType') in ('image/png', 'image/jpeg'), 'unsupported image type')
            blob = resource(folder, src['uri'], 'tex', ('.png', '.jpg', '.jpeg'))
            views = out.setdefault('bufferViews', [])
            item = dict(bufferView=len(views), mimeType=src['mimeType'])
            views.append(dict(buffer=0, byteOffset=append(blob), byteLength=len(blob)))
        else:
            item = walk(src)
        if kind == 'bufferViews':
            start, count = item.get('byteOffset', 0), item['byteLength']
            require(item['buffer'] == 0 and start >= 0 and count > 0 and start+count <= len(binary),
                    'bad buffer view')
            item['byteOffset'] = append(binary[start:start+count])
        target = out.setdefault(kind, [])
        cache[key] = len(target)
        target.append(item)
        return cache[key]

    required = set(doc.get('extensionsRequired', []))
    out['nodes'] = [walk(n) for n in nodes]
    if local:
        # Preserve native approach geometry owned by ground rather than the building.
        # Input indices are local to each GLB. Output indices share one namespace.
        doc, binary, extra = local
        require(not any('uri' in image for image in doc.get('images', [])), 'expected embedded local images')
        cache.clear()
        required.update(doc.get('extensionsRequired', []))
        out['nodes'].extend(walk(n) for n in extra)
        out['scenes'][0]['nodes'] = list(range(len(out['nodes'])))
    # Some legacy tree bindings use -1 for an unnamed UV layer. Only
    # normalize where every primitive using the material has exactly UV0.
    affected = {i for i, mat in enumerate(out.get('materials', []))
                if any(ref.get('texCoord') == -1 for ref in slots(mat))}
    for mesh in out['meshes']:
        for primitive in mesh['primitives']:
            if primitive.get('material') in affected:
                uv = {k for k in primitive['attributes'] if k.startswith('TEXCOORD_')}
                require(uv == {'TEXCOORD_0'}, 'ambiguous unnamed UV layer')
    for i in affected:
        for ref in slots(out['materials'][i]):
            if ref.get('texCoord') == -1:
                ref['texCoord'] = 0
    if affected:
        print('Bound unnamed UV to sole UV0 on', len(affected), 'materials')
    compact(out)
    if used:
        out['extensionsUsed'] = sorted(used)
    required.intersection_update(used)
    if required:
        out['extensionsRequired'] = sorted(required)
    out['buffers'] = [dict(byteLength=len(raw))]
    append(b'')
    payload = json.dumps(out, separators=(',', ':'), allow_nan=False).encode()
    payload += b' ' * (-len(payload) % 4)
    header = struct.pack('<4sIII4s', b'glTF', 2, 28+len(payload)+len(raw), len(payload), b'JSON')
    return header + payload + struct.pack('<I4s', len(raw), b'BIN\0') + raw


def plant_metadata(nodes):
    records = []
    for i, node in enumerate(nodes):
        tags = node.get('extras', {})
        if 'seasonVisibility' not in tags:
            continue
        placement = tags.get('treePlacement')
        require(tags['seasonVisibility'] == 'leafOn' and isinstance(placement, str) and placement.strip(),
                'unknown seasonal placement')
        records.append(dict(node=i, id='foliage:' + placement, seasons=['summer']))
    return records


def snow_overlay(folder, source):
    uri = source.get('overlays', {}).get('snow', {}).get('uri')
    doc, binary = unpack(resource(folder, uri, 'snow', ('.glb',)))
    nodes = active(doc)
    require(len(nodes) == 1, 'expected a single registered snow surface')
    return doc, binary, nodes


def build(base, scene, destination, rim=None, retain_ground=None, solar=None, snow=False):
    manifest = check(base)
    source = json.loads(scene.read_text())
    if solar:
        from check import check_solar
        manifest['solar'] = json.loads(solar.read_text())
        check_solar(manifest['solar'])
    require(source['schemaVersion'] == 5, 'expected schema 5')
    files = {stage['id']: stage['uri'] for stage in source['stages']}
    require(len(files) == len(source['stages']) and set(SITE) <= files.keys(), 'missing or duplicate stage')
    require(destination.suffix == '.maquette', 'expected a new .maquette package')
    destination.mkdir()
    if 'skybox' in manifest:
        shutil.copyfile(base / 'skybox.png', destination / 'skybox.png')
    stages = []
    for stage in manifest['stages']:
        if stage['id'] not in ('exterior', 'shared', 'interior'):
            continue
        dest = destination / stage['file']
        shutil.copyfile(base / stage['file'], dest)
        require(hashlib.sha256(dest.read_bytes()).hexdigest() == stage['sha256'], 'building changed')
        stages.append(stage)
    if rim or retain_ground:
        original = next((s for s in manifest['stages'] if s['id'] == 'ground'), None)
        require(original and set(rim or []).isdisjoint(retain_ground or []), 'invalid local selection')
        data = (base / 'ground.glb').read_bytes()
        require(hashlib.sha256(data).hexdigest() == original['sha256'], 'local ground changed')
        local_doc, local_bin = unpack(data)
    for role in (*SITE, 'rim') if rim else SITE:
        if role == 'rim':
            doc, binary = local_doc, local_bin
        else:
            doc, binary = unpack(resource(scene.parent, files[role], role, ('.glb',)))
        nodes = active(doc, rim if role == 'rim' else None)
        local = None
        if role == 'ground' and retain_ground:
            require(set(retain_ground).isdisjoint(n.get('name') for n in nodes), 'duplicate local mesh')
            local = local_doc, local_bin, active(local_doc, retain_ground)
        records = plant_metadata(nodes) if role == 'plants' else []
        if role == 'plants' and snow:
            local = snow_overlay(scene.parent, source)
            records.append(dict(node=len(nodes), id='site:snow', seasons=['winter']))
        payload = pack(doc, binary, nodes, scene.parent, local)
        dest = destination / (role + '.glb')
        dest.write_bytes(payload)
        stages.append(dict(id=role, file=dest.name, meshNodes=len(nodes) + (len(local[2]) if local else 0),
                           sha256=hashlib.sha256(payload).hexdigest()))
        if records:
            stages[-1]['objects'] = records
    order = ['ground', 'rim', 'exterior', 'shared', 'neighborhood', 'surround', 'plants', 'interior']
    manifest['stages'] = sorted(stages, key=lambda stage: order.index(stage['id']))
    (destination / 'manifest.json').write_text(json.dumps(manifest, indent=2, allow_nan=False) + '\n')
    check(destination)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    for arg in ('base', 'scene', 'destination'):
        parser.add_argument(arg, type=Path)
    parser.add_argument('--retain-ground', nargs='+', help='Retain exact additional meshes from base ground')
    parser.add_argument('--rim', nargs='+', help='Exact optional display edge meshes in the base ground')
    parser.add_argument('--solar', type=Path, help='Registered solar table JSON for this property')
    parser.add_argument('--snow', action='store_true', help='Include the registered winter snow surface')
    __import__('runpy').run_path(str(Path(__file__).with_name('document.py')))['finish_arguments'](parser, None, build)
