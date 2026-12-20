"""Compile private cutaway selectors to stable part IDs; never modify a source package."""
import argparse
import json
import math
import shutil
from copy import deepcopy
from pathlib import Path


def require(ok, message):
    if not ok:
        raise ValueError('cutaway: ' + message)


def fields(item, required, optional=()):
    require(isinstance(item, dict) and set(required) <= item.keys() <= set(required) | set(optional),
            f'expected {required}, optional {optional}')


def name(s):
    return isinstance(s, str) and bool(s.strip())


def number(x):
    return type(x) in (int, float) and math.isfinite(x)


def point(p):
    return isinstance(p, list) and len(p) == 2 and all(map(number, p))


def records(seq, key='id', optional=False):
    require(isinstance(seq, list) and (optional or seq), 'expected a list of records')
    seen = set()
    for item in seq:
        require(isinstance(item, dict) and name(item.get(key)) and item[key] not in seen,
                f'missing or duplicate {key}')
        seen.add(item[key])
        yield item


def outline(points, room):
    require(isinstance(points, list) and len(points) >= 3 and all(map(point, points)),
            f'{room}: expected at least three XZ points')
    require(len(set(map(tuple, points))) == len(points), f'{room}: repeated vertex')
    edges = list(zip(points, points[1:] + points[:1]))
    area2 = sum(a[0]*b[1] - a[1]*b[0] for a, b in edges)
    require(abs(area2) > 1e-8, f'{room}: zero area')

    def cross(a, b, c):
        return (b[0]-a[0])*(c[1]-a[1]) - (b[1]-a[1])*(c[0]-a[0])

    for i, (a, b) in enumerate(edges):
        for j, (c, d) in enumerate(edges[:i]):
            if i == j + 1 or (j == 0 and i == len(edges) - 1):
                continue
            if all(max(min(a[k], b[k]), min(c[k], d[k])) <= min(max(a[k], b[k]), max(c[k], d[k]))
                   for k in (0, 1)):
                require(cross(a, b, c)*cross(a, b, d) > 0 or cross(c, d, a)*cross(c, d, b) > 0,
                        f'{room}: outline crosses itself')


def resolve(manifest, rules, *, authoring=False):
    """The manifest accepts only IDs. Recipes may additionally select entire assemblies."""
    data = deepcopy(rules)
    fields(data, ['version', 'levels'])
    require(type(data['version']) is int and data['version'] == 1, 'unsupported version')
    floors = {f['id']: f['cutY'] for f in manifest.get('floors', [])[1:]}
    objects = {}
    assemblies = {}
    for stage in manifest['stages']:
        if stage['id'] not in ('shared', 'interior', 'exterior'):
            continue
        for obj in stage.get('objects', []):
            objects[obj['id']] = obj
            if 'assembly' in obj:
                assemblies.setdefault(obj['assembly'], []).append(obj['id'])

    for level in records(data['levels'], 'floor'):
        fields(level, ['floor', 'baseY', 'lowHeight', 'rooms', 'walls'], ['groups'])
        floor = level['floor']
        require(floor in floors, f'{floor}: expected a cut floor')
        base, height = level['baseY'], level['lowHeight']
        require(number(base) and number(height) and 0 < height < floors[floor] - base,
                f'{floor}: low cut must be above finished floor and below cutY')
        rooms = set()
        for room in records(level['rooms']):
            fields(room, ['id', 'outline'], ['baseY'])
            local = room.get('baseY', base)
            require(number(local) and local + height < floors[floor], f'{floor}: invalid room baseY')
            outline(room['outline'], room['id'])
            rooms.add(room['id'])

        owners = {}

        def bind(item, field):
            refs = item[field]
            label = f"{floor}/{item['id']}/{field}"
            require(isinstance(refs, list) and refs, f'{label}: expected part references')
            ids = []
            for ref in refs:
                if authoring and isinstance(ref, dict):
                    fields(ref, ['assembly'])
                    key = ref['assembly']
                    require(name(key) and key in assemblies, f'{label}: unknown assembly {key}')
                    ids.extend(assemblies[key])
                else:
                    require(name(ref) and ref in objects, f'{label}: unknown building part {ref}')
                    ids.append(ref)
            for key in ids:
                require(floor in objects[key].get('visibleOn', [floor]),
                        f'{label}: {key} excluded by visibleOn')
                require(key not in owners, f'{label}: {key} already assigned to {owners.get(key)}')
                owners[key] = label
            item[field] = sorted(ids)

        walls = set()
        for wall in records(level['walls']):
            fields(wall, ['id', 'from', 'to', 'left', 'right', 'lower'], ['hide'])
            key = wall['id']
            walls.add(key)
            a, b = wall['from'], wall['to']
            require(point(a) and point(b) and a != b, f'{key}: invalid wall segment')
            sides = wall['left'], wall['right']
            require(sides[0] != sides[1] and all(s is None or (name(s) and s in rooms) for s in sides),
                    f'{key}: expected distinct adjacent rooms or null')
            bind(wall, 'lower')
            if 'hide' in wall:
                bind(wall, 'hide')
        for group in records(level.get('groups', []), optional=True):
            fields(group, ['id', 'role', 'rooms', 'parts'])
            key, near = group['id'], group['rooms']
            require(key not in walls, f'{key}: reused wall ID')
            require(group['role'] in ('overhead', 'obstruction', 'keep'), f'{key}: invalid role')
            require(isinstance(near, list) and near and all(name(r) and r in rooms for r in near)
                    and len(near) == len(set(near)), f'{key}: invalid room list')
            bind(group, 'parts')
    return data


def main():
    from check import check
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source', type=Path)
    parser.add_argument('recipe', type=Path)
    parser.add_argument('destination', nargs='?', type=Path, help='new package; omit for preflight')
    args = parser.parse_args()
    manifest = check(args.source)
    rules = resolve(manifest, json.loads(args.recipe.read_text()), authoring=True)
    for level in rules['levels']:
        print(level['floor'], len(level['rooms']), 'rooms,', len(level['walls']), 'walls,',
              len(level.get('groups', [])), 'groups')
    out = args.destination
    if out is None:
        return
    require(out.suffix == '.maquette', 'expected a new .maquette path')
    out.mkdir()
    if 'skybox' in manifest:
        shutil.copyfile(args.source / 'skybox.png', out / 'skybox.png')
    for stage in manifest['stages']:
        shutil.copyfile(args.source / stage['file'], out / stage['file'])
    manifest['cutaway'] = rules
    (out / 'manifest.json').write_text(json.dumps(manifest, indent=2, allow_nan=False) + '\n')
    check(out)


if __name__ == '__main__':
    main()
