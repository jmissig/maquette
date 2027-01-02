"""Offline structural checks, not a replacement for the Khronos validator."""
import hashlib
import json
import math
import re
import runpy
import struct
import sys
from pathlib import Path


def require(condition, message):
    if not condition:
        raise ValueError(message)


def check_solar(table):
    require(isinstance(table, dict), 'expected solar table')
    step, north = table.get('step'), table.get('north', 0)
    require(type(step) is int and 1 <= step <= 60 and 1440 % step == 0, 'invalid solar cadence')
    require(type(north) in (int, float) and -360 <= north <= 360, 'invalid north')
    for season in ('summer', 'winter'):
        rows = table.get(season)
        require(isinstance(rows, list) and len(rows) == 1440 // step + 1, 'incomplete solar day')
        for pair in rows:
            require(isinstance(pair, list) and len(pair) == 2 and all(type(v) in (int, float) for v in pair)
                    and 0 <= pair[0] <= 360 and -90 <= pair[1] <= 90, 'invalid azimuth/elevation')


def skybox_digest(f):
    digest = hashlib.sha256()
    for block in iter(lambda: f.read(1024 * 1024), b''):
        digest.update(block)
    return digest.hexdigest()


def check_skybox(data, path):
    sky = data['skybox']
    require(isinstance(sky, dict) and sky.get('file') == 'skybox.png', 'invalid skybox filename')
    center = sky.get('centerBearing')
    solar = data.get('solar', {})
    north = sky.get('north', solar.get('north', 0))
    require(type(center) in (int, float) and 0 <= center < 360, 'invalid skybox bearing')
    require(type(north) in (int, float) and -360 <= north <= 360, 'invalid skybox north')
    require(not solar or north == solar.get('north', 0), 'conflicting solar north')
    require(not path.is_symlink() and path.is_file() and path.stat().st_size <= 128 * 1024**2,
            'expected a regular skybox PNG up to 128 MiB')
    with path.open('rb') as f:
        header = f.read(26)
        require(len(header) == 26 and header[:16] == b'\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR'
                and header[24] == 8 and header[25] in (2, 6), 'expected an 8-bit RGB or RGBA PNG')
        width, height = struct.unpack('>II', header[16:24])
        require(1 <= height <= 4096 and width == 2 * height, 'expected a 2:1 skybox up to 8192 × 4096')
        f.seek(0)
        require(skybox_digest(f) == sky.get('sha256'), 'skybox hash mismatch')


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


def check_locations(locations, floors):
    require(isinstance(locations, list), 'expected an ordered camera list')
    ids = set()
    for item in locations:
        require(isinstance(item, dict) and all(isinstance(item.get(k), str) and item[k].strip()
                for k in ('id', 'label')), 'expected camera id and label')
        require(item['id'] not in ids, 'duplicate camera id')
        ids.add(item['id'])
        require('floor' not in item or item['floor'] in floors, 'unknown camera floor')
        require(item.get('navigation', 'orbit') in ('orbit', 'look'), 'invalid camera navigation')
        fov = item.get('verticalFOV', 60)
        require(type(fov) in (int, float) and 1 <= fov <= 170, 'invalid vertical field of view')
        for key in ('eye', 'target'):
            v = item.get(key)
            require(isinstance(v, list) and len(v) == 3 and all(type(x) in (int, float)
                    and abs(x) <= 3.4028234e38 for x in v), 'expected camera XYZ')
        x, y, z = (a-b for a, b in zip(item['eye'], item['target']))
        length = math.hypot(x, y, z)
        require(0.05 < length and math.hypot(x, z) > 0.001 * length, 'invalid camera direction')


def check_static(doc, objects=()):
    if objects:
        nodes = doc.get('nodes', [])
        scenes = doc.get('scenes', [])
        index = doc.get('scene', 0)
        require(type(index) is int and 0 <= index < len(scenes), 'tagged stage requires a default scene')
        active = set()
        pending = list(scenes[index].get('nodes', []))
        while pending:
            i = pending.pop()
            require(type(i) is int and 0 <= i < len(nodes) and i not in active, 'invalid scene hierarchy')
            node = nodes[i]
            if not node.get('extensions', {}).get('KHR_node_visibility', {}).get('visible', True):
                continue
            active.add(i)
            pending.extend(node.get('children', []))
        require(all(isinstance(obj, dict) and type(obj.get('node')) is int and obj['node'] in active
                    for obj in objects), 'tagged node outside visible scene')
    unsupported = {'KHR_materials_transmission', 'KHR_lights_punctual', 'EXT_mesh_gpu_instancing'}
    require(not any(doc.get(key) for key in ('animations', 'cameras', 'skins'))
            and not unsupported.intersection(doc.get('extensionsUsed', []))
            and not any(unsupported.intersection(x.get('extensions', {}))
                        for x in [doc] + doc.get('nodes', []) + doc.get('materials', []))
            and not any(prim.get('targets') for mesh in doc.get('meshes', []) for prim in mesh['primitives']),
            'tagged stages require static geometry without transmission, cameras, lights or GPU-instancing extensions')
    children = [child for node in doc.get('nodes', []) for child in node.get('children', [])]
    require(len(children) == len(set(children)), 'ambiguous object parent')
    for scene in doc.get('scenes', []):
        roots = scene.get('nodes', [])
        require(len(roots) == len(set(roots)) and not set(roots).intersection(children), 'ambiguous root')


SITE_IDS = {'ground', 'rim', 'neighborhood', 'plants', 'surround'}


def check_site_membership(ids, floors):
    require(isinstance(ids, list) and ids and all(isinstance(i, str) and i in floors for i in ids)
            and len(set(ids)) == len(ids), 'invalid site floor membership')


def check_objects(stage, nodes, floors, seen):
    mapped = set()
    records = stage.get('objects', [])
    require(isinstance(records, list), 'expected objects array')
    for item in records:
        require(isinstance(item, dict) and not set(item) - {
            'node', 'id', 'assembly', 'layers', 'rooms', 'visibleOn', 'seasons'}, 'unknown object data')
        node = item.get('node')
        require(type(node) is int and 0 <= node < len(nodes) and 'mesh' in nodes[node]
                and node not in mapped, 'invalid or duplicate object node')
        mapped.add(node)
        if stage.get('id') in SITE_IDS and 'visibleOn' in item:
            check_site_membership(item['visibleOn'], floors)
            if set(item) == {'node', 'visibleOn'}:
                continue  # Anonymous placement filter, not a selectable object.
        for name in ('id', 'assembly'):
            if name == 'id' or name in item:
                require(isinstance(item.get(name), str) and item[name].strip(), 'invalid object ID')
        require(item['id'] not in seen, 'duplicate object ID')
        seen.add(item['id'])
        for key in ('rooms', 'layers', 'visibleOn', 'seasons'):
            tags = item.get(key, [])
            require(isinstance(tags, list) and all(isinstance(t, str) and t.strip() for t in tags)
                    and len(set(tags)) == len(tags), 'invalid or repeated membership')
        if 'seasons' in item:
            require(item['seasons'] and set(item['seasons']) <= {'summer', 'winter'}, 'invalid seasons')
        require(set(item.get('visibleOn', [])) <= floors, 'unknown floor')


def resolve_cutaway(data, recipe, *, authoring=False):
    # Blender executes these scripts by file path, outside Python's module search path.
    resolve = runpy.run_path(str(Path(__file__).with_name('cutaway.py')))['resolve']
    return resolve(data, recipe, authoring=authoring)


def check_choices(data):
    choices = data.get('choices', [])
    require(isinstance(choices, list), 'expected choices array')
    if not choices:
        return
    parts, assemblies = set(), {}
    for stage in data['stages']:
        if stage['id'] not in ('shared', 'interior', 'exterior'):
            continue
        for obj in stage.get('objects', []):
            parts.add(obj['id'])
            if 'assembly' in obj:
                assemblies.setdefault(obj['assembly'], set()).add(obj['id'])

    def named(item):
        return isinstance(item, dict) and all(isinstance(item.get(k), str) and item[k].strip()
                                               for k in ('id', 'label'))

    def resolve(kind, name):
        require(isinstance(name, str), 'expected choice target name')
        if kind == 'assembly':
            require(name in assemblies, 'unknown assembly')
            return assemblies[name]
        require(kind == 'object' and name in parts, 'unknown object')
        return {name}

    ids, triggers, moved, hidden = set(), set(), set(), set()
    for choice in choices:
        require(named(choice) and choice['id'] not in ids, 'invalid or duplicate choice')
        ids.add(choice['id'])
        hits = choice.get('triggers')
        require(isinstance(hits, list) and hits, 'missing triggers')
        for hit in hits:
            require(isinstance(hit, dict) and len(hit) == 1, 'invalid trigger')
            targets = resolve(*next(iter(hit.items())))
            require(triggers.isdisjoint(targets), 'ambiguous trigger')
            triggers.update(targets)
        options = choice.get('options')
        require(isinstance(options, list) and len(options) >= 2 and all(map(named, options))
                and len({o['id'] for o in options}) == len(options)
                and any(o['id'] == choice.get('default') for o in options), 'expected at least two named options and default')
        choice_moves, choice_hides = set(), set()
        for option in options:
            option_moves, option_hides = set(), set()
            effects = option.get('effects')
            require(isinstance(effects, list) and (not effects) == (option['id'] == choice['default']),
                    'only the default must have empty effects')
            for effect in effects:
                require(isinstance(effect, dict) and not effect.keys() - {
                    'objects', 'assemblies', 'pivot', 'yawDegrees', 'translation', 'hidden'}, 'invalid effect')
                objects, groups = effect.get('objects', []), effect.get('assemblies', [])
                require(isinstance(objects, list) and isinstance(groups, list) and (objects or groups),
                        'missing effect targets')
                hide = effect.get('hidden', False)
                require(type(hide) is bool and (hide or 'translation' in effect or 'yawDegrees' in effect),
                        'missing choice effect')
                for key in ('pivot', 'translation'):
                    v = effect.get(key, [0, 0, 0])
                    require(isinstance(v, list) and len(v) == 3 and all(type(x) in (int, float)
                            and abs(x) <= 1e6 for x in v), 'invalid choice vector')
                yaw = effect.get('yawDegrees', 0)
                require(type(yaw) in (int, float) and abs(yaw) <= 360, 'invalid choice angle')
                for names, kind in ((objects, 'object'), (groups, 'assembly')):
                    for name in names:
                        targets = resolve(kind, name)
                        for owners, applies in ((option_hides, hide), (option_moves, 'translation' in effect or 'yawDegrees' in effect)):
                            if applies:
                                require(owners.isdisjoint(targets), 'conflicting choice effects')
                                owners.update(targets)
            choice_moves.update(option_moves)
            choice_hides.update(option_hides)
        require(moved.isdisjoint(choice_moves) and hidden.isdisjoint(choice_hides),
                'conflicting effects across choices')
        moved.update(choice_moves)
        hidden.update(choice_hides)
    require(hidden.isdisjoint(triggers), 'cannot hide a trigger')


def check(folder):
    manifest = folder / 'manifest.json'
    require(not manifest.is_symlink(), 'linked manifest')
    data = json.loads(manifest.read_text())
    require(data['version'] == 1 and data['stages'], 'invalid version or empty package')
    yaw = data.get('opening', {}).get('frontYaw', 0)
    require(type(yaw) in (int, float) and -360 <= yaw <= 360, 'invalid front yaw')
    if 'solar' in data:
        check_solar(data['solar'])
    if 'skybox' in data:
        check_skybox(data, folder / 'skybox.png')
    check_floors(data.get('floors', []))
    floors = {f['id'] for f in data.get('floors', [])}
    check_locations(data.get('locations', []), floors)
    ids = set()
    objects = set()
    for stage in data['stages']:
        key = stage['id']
        require(re.fullmatch('[a-z][a-z0-9-]*', key) and key not in ids, 'invalid or duplicate ID')
        ids.add(key)
        if 'visibleOn' in stage:
            require(key in SITE_IDS, 'stage visibility is for site stages only')
            check_site_membership(stage['visibleOn'], floors)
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
        if stage.get('objects'):
            check_static(doc, stage['objects'])
        if 'isoBlockers' in stage:
            groups = stage['isoBlockers']
            require(key in ('plants', 'neighborhood') and isinstance(groups, list) and groups
                    and all(isinstance(g, list) and g for g in groups), 'invalid Iso scenery groups')
            members = [i for g in groups for i in g]
            require(all(type(i) is int and 0 <= i < len(doc['nodes']) and 'mesh' in doc['nodes'][i]
                        for i in members) and len(set(members)) == len(members), 'invalid Iso scenery nodes')
            check_static(doc, [{'node': i} for i in members])
        check_objects(stage, doc['nodes'], floors, objects)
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
    if 'cutaway' in data:
        resolve_cutaway(data, data['cutaway'])
    check_choices(data)
    return data


if __name__ == '__main__':
    source = Path(sys.argv[1])
    if source.is_file():
        from document import validate
        validate(source)
    else:
        check(source)
