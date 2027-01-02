"""Finish either Blender or site staging tree as a single Maquette document."""
import argparse
import hashlib
import itertools
import json
import math
import os
from pathlib import Path
import re
import runpy
import struct
import tempfile
import uuid
import zipfile

roles = dict(ground='grade', rim='edge', exterior='outerShell', shared='structure',
             neighborhood='context', surround='terrain', plants='vegetation', interior='cutShell')
site = {'grade', 'edge', 'context', 'terrain', 'vegetation'}
limits = {'manifest.json': 1, 'model.json': 32, 'preview.jpg': 8, 'environment/skybox.png': 128}


def need(condition, message):
    if not condition:
        raise ValueError(message)


def digest(data):
    return hashlib.sha256(data).hexdigest()


def encoded(value):
    return json.dumps(value, allow_nan=False, sort_keys=True, separators=(',', ':')).encode()


def bounds(glb):
    size = struct.unpack_from('<I', glb, 12)[0]
    g = json.loads(glb[20:20+size])
    lo, hi = [math.inf]*3, [-math.inf]*3

    def transform(n, v):
        if 'matrix' in n:
            m = n['matrix']
            return [m[i+12]+sum(m[i+j*4]*v[j] for j in range(3)) for i in range(3)]
        x, y, z, w = n.get('rotation', (0, 0, 0, 1))
        a, b, c = [s*t for s, t in zip(v, n.get('scale', (1, 1, 1)))]
        i, j, k = 2*(y*c-z*b), 2*(z*a-x*c), 2*(x*b-y*a)
        return [p+t for p, t in zip((a+w*i+y*k-z*j, b+w*j+z*i-x*k, c+w*k+x*j-y*i),
                                     n.get('translation', (0, 0, 0)))]

    def visit(index, parents):
        need(index not in parents and len(parents) < 256, 'cyclic/deep hierarchy')
        n = g['nodes'][index]
        path = [index]+parents
        for child in n.get('children', []):
            visit(child, path)
        if 'mesh' not in n:
            return
        for prim in g['meshes'][n['mesh']]['primitives']:
            pos = g['accessors'][prim['attributes']['POSITION']]
            for v in itertools.product(*zip(pos['min'], pos['max'])):
                for node in path:
                    v = transform(g['nodes'][node], v)
                for i, value in enumerate(v):
                    lo[i], hi[i] = min(lo[i], value), max(hi[i], value)
    for root in g['scenes'][g.get('scene', 0)]['nodes']:
        visit(root, [])
    return [lo, hi]


def validate_frame(model):
    frame, opening = model['frame'], model['opening']
    need(frame['origin'] == [0,0,0] and all(-360 <= frame[k] <= 360 for k in ('north','frontYaw')), 'frame')
    need(all(0 < opening[k] < math.inf for k in ('width','height')), 'opening size')
    m = opening['cameraToWorld']
    need(len(m) == 4 and m[3] == [0,0,0,1] and all(len(r)==4 and all(map(math.isfinite,r)) for r in m), 'matrix')
    for i in range(3):
        for j in range(3):
            need(abs(sum(m[i][k]*m[j][k] for k in range(3)) - (i==j)) < .001, 'axes')
    need(abs(sum(m[0][i]*(m[1][(i+1)%3]*m[2][(i+2)%3]-m[2][(i+1)%3]*m[1][(i+2)%3])
                 for i in range(3))-1) < .001, 'handedness')
    for loc in model.get('locations', []):
        if loc.get('projection', 'perspective') == 'perspective':
            need('span' not in loc and 1 <= loc.get('verticalFOV', 60) <= 170, 'perspective')
        else:
            need(loc.get('navigation') != 'look' and loc['projection']=='orthographic' and 0 < loc['span'] < math.inf and 'verticalFOV' not in loc, 'orthographic')


def validate(path):
    with zipfile.ZipFile(path) as z:
        need(not z.comment and path.stat().st_size < 2**32, 'classic ZIP required')
        names = set(z.namelist())
        need(len(names) == len(z.infolist()) <= 257, 'duplicate or excessive entries')
        for e in z.infolist():
            name = e.filename
            need(name in limits or re.fullmatch(r'geometry/[a-z][a-z0-9-]{0,63}\.glb', name), name)
            need(0 < e.file_size <= limits.get(name, 512)*1048576 and e.compress_type in (0, 8)
                 and not e.flag_bits & 1 and (e.external_attr >> 16) & 0o170000 in (0, 0o100000), name)
        index = json.loads(z.read('manifest.json'))
        inventory = index['resources']
        need(index['version'] == 2 and index['title'].strip() and uuid.UUID(index['documentID']), 'index')
        need(set(inventory) == names-{'manifest.json'}, 'inventory')
        raw = z.read('model.json')
        model = json.loads(raw)
        need(index['revision'] == digest(raw), 'revision')
        for k in ('documentID', 'frame', 'opening'):
            need(index[k] == model[k], k)
        validate_frame(model)
        checks = runpy.run_path(str(Path(__file__).with_name('check.py')))
        if 'solar' in model:
            checks['check_solar'](model['solar'])
        parts = set()
        expected = {'model.json': index['revision']}
        if 'preview' in model:
            expected['preview.jpg'] = model['preview']
        if 'skybox' in model:
            expected['environment/skybox.png'] = model['skybox']['sha256']
        floor_ids = {f['id'] for f in model.get('floors', [])}
        bindings = {s['id']: s['role'] for s in model['geometry']}
        need(len(bindings) == len(model['geometry']) and {'structure','outerShell'} & set(bindings.values()), 'geometry')
        for role in ('cutShell','outerShell'):
            need(list(bindings.values()).count(role) <= 1, 'multiple shells')
        outer = next((k for k,v in bindings.items() if v=='outerShell'), None)
        order = list(roles.values())
        for s in model['geometry']:
            role = s['role']
            deps = [bindings[d] for d in s['requires']]
            need(role in order and all(order.index(d) < order.index(role) for d in deps), 'dependency')
            need(role != 'edge' or 'grade' in deps, 'edge')
            if role == 'cutShell':
                need(s.get('replaces') == outer, 'replacement target')
            if 'replaces' in s:
                need(role == 'cutShell' and bindings[s['replaces']] == 'outerShell', 'replacement')
            need(role in site or 'floors' not in s, 'building floor lists belong on parts')
            for obj in [s]+s.get('objects', []):
                need('visibleOn' not in obj, 'legacy floor filter')
                if 'floors' in obj:
                    need(set(obj['floors']) <= floor_ids and (role not in site or obj['floors']), 'floor')
                if role in site:
                    need('section' not in obj, 'site section')
                elif obj is not s:
                    need(obj['section'] == ('whole' if 'floors' in obj else 'slice'), 'section')
            name = 'geometry/'+s['id']+'.glb'
            expected[name] = s['sha256']
            data = z.read(name)
            magic, version, length, n, kind = struct.unpack_from('<4sIII4s', data)
            need((magic,version,length,kind)==(b'glTF',2,len(data),b'JSON'), 'GLB')
            doc = json.loads(data[20:20+n])
            need(not any('uri' in item for k in ('buffers','images') for item in doc.get(k,[])), 'external URI')
            need(sum('mesh' in node for node in doc['nodes']) == s['meshNodes'] > 0, 'mesh count')
            records = [dict(o) for o in s.get('objects', [])]
            for obj in records:
                obj.pop('section', None)
                if 'floors' in obj:
                    obj['visibleOn'] = obj.pop('floors')
            if records:
                checks['check_static'](doc, records)
                checks['check_objects'](dict(id=next(k for k,v in roles.items() if v==role), objects=records),
                                        doc['nodes'], floor_ids, parts)
            actual = bounds(data)
            low, high = s['bounds']
            need(len(low)==len(high)==3 and all(math.isfinite(x) for x in low+high)
                 and all(low[i]<=high[i] and low[i]<=actual[0][i]+1e-5 and high[i]>=actual[1][i]-1e-5
                         for i in range(3)), 'bounds')
        need(set(expected) == set(inventory), 'unreferenced resource')
        for name, sha in expected.items():
            entry = inventory[name]
            need(z.getinfo(name).file_size == entry['bytes'] and digest(z.read(name)) == entry['sha256'] == sha, name)
        print('Verified', len(expected), 'resources;', path.stat().st_size, 'bytes')
        return index


def write(folder, output, document_id, title, preview=None):
    check = runpy.run_path(str(Path(__file__).with_name('check.py')))['check']
    model = check(folder)
    model.pop('version')
    model['documentID'] = str(uuid.UUID(document_id))
    opening = model['opening']
    north = model.get('solar', {}).pop('north', model.get('skybox', {}).get('north', 0))
    model['frame'] = dict(origin=[0,0,0], north=north, frontYaw=opening.pop('frontYaw', 0))
    geometry = model['geometry'] = model.pop('stages')
    ids = {s['id'] for s in geometry}
    inventory = {}
    with tempfile.NamedTemporaryFile(dir=output.parent) as tmp:
        with zipfile.ZipFile(tmp, 'w', allowZip64=False) as z:
            def add(name, data, stored=False):
                inventory[name] = dict(bytes=len(data), sha256=digest(data))
                z.writestr(name, data, compress_type=0 if stored else 8)
            if preview:
                data = preview.read_bytes()
                need(data.startswith(b'\xff\xd8'), 'JPEG preview')
                model['preview'] = digest(data)
                add('preview.jpg', data, True)
            if 'skybox' in model:
                sky = model['skybox']
                sky.pop('north', None)
                add('environment/skybox.png', (folder/sky.pop('file')).read_bytes(), True)
            for s in geometry:
                key = s['id']
                role = s['role'] = roles[key]
                s['requires'] = ['ground'] if key == 'rim' else []
                if key == 'interior' and 'exterior' in ids:
                    s['replaces'] = 'exterior'
                need(role in site or 'floors' not in s, 'building floor lists belong on parts')
                for obj in [s]+s.get('objects', []):
                    if 'visibleOn' in obj:
                        obj['floors'] = obj.pop('visibleOn')
                    if obj is not s and role not in site:
                        obj['section'] = 'whole' if 'floors' in obj else 'slice'
                data = (folder/s.pop('file')).read_bytes()
                s['bounds'] = bounds(data)
                add('geometry/'+key+'.glb', data)
            add('model.json', encoded(model))
            index = {k:model[k] for k in ('documentID', 'frame', 'opening')}
            index.update(version=2, title=title, resources=inventory, revision=inventory['model.json']['sha256'])
            z.writestr('manifest.json', encoded(index))
        tmp.flush()
        validate(Path(tmp.name))
        os.link(tmp.name, output)  # publish without replacing an existing document


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('source', type=Path)
    parser.add_argument('output', type=Path)
    parser.add_argument('--id', required=True)
    parser.add_argument('--title', required=True)
    parser.add_argument('--preview', type=Path)
    args = parser.parse_args()
    write(args.source, args.output, args.id, args.title, args.preview)


def finish_arguments(parser, argv, build):
    parser.add_argument('--document', type=Path, help='Write a finished single file after staging')
    parser.add_argument('--document-id')
    parser.add_argument('--title')
    parser.add_argument('--preview', type=Path)
    args = vars(parser.parse_args(argv))
    output, identifier, title, preview = (args.pop(k) for k in ('document', 'document_id', 'title', 'preview'))
    if output and not (identifier and title):
        parser.error('--document needs --document-id and --title')
    build(**args)
    if output:
        write(Path(args['destination']), output, identifier, title, preview)
