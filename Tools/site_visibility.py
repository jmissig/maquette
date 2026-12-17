"""Apply an authored site recipe to a new copy of a Maquette package."""
import argparse
import itertools
import json
import math
import shutil
import struct
from pathlib import Path

from check import SITE_IDS, check, check_site_membership, require


def bounds(doc, node):
    """XZ bounds and pivot for one flat, static glTF placement."""
    require(not node.get('children') and 'mesh' in node, 'expected flat mesh nodes')
    if 'matrix' in node:
        m = node['matrix']
        xrow, zrow = m[0:12:4], m[2:12:4]
        pivot = (m[12], m[14])
    else:
        i, j, k, w = node.get('rotation', [0, 0, 0, 1])
        sx, sy, sz = node.get('scale', [1, 1, 1])
        xrow = ((1-2*j*j-2*k*k)*sx, 2*(i*j-k*w)*sy, 2*(i*k+j*w)*sz)
        zrow = (2*(i*k-j*w)*sx, 2*(j*k+i*w)*sy, (1-2*i*i-2*j*j)*sz)
        x, _, z = node.get('translation', [0, 0, 0])
        pivot = (x, z)
    points = []
    for part in doc['meshes'][node['mesh']]['primitives']:
        pos = doc['accessors'][part['attributes']['POSITION']]
        for corner in itertools.product(*zip(pos['min'], pos['max'])):
            points.append(tuple(t + sum(c*v for c, v in zip(row, corner))
                                for t, row in zip(pivot, (xrow, zrow))))
    require(points and all(math.isfinite(v) for p in points for v in p), 'invalid site bounds')
    return tuple(map(min, zip(*points))), tuple(map(max, zip(*points))), pivot


def placements(path):
    with path.open('rb') as f:
        length = struct.unpack('<4sIII4s', f.read(20))[3]
        doc = json.loads(f.read(length))
    roots = doc['scenes'][doc.get('scene', 0)]['nodes']
    return {i: bounds(doc, doc['nodes'][i]) for i in roots}


def outside(box, rim, plant):
    lo, hi, pivot = box
    center, radius = rim
    if plant and all(b-a <= 2*r for a, b, r in zip(lo, hi, radius)):
        point = pivot if all(a <= p <= b for a, p, b in zip(lo, pivot, hi)) else [
            (a+b)/2 for a, b in zip(lo, hi)]
        offset = [p-c for p, c in zip(point, center)]
    else:
        offset = [max(abs(a-c), abs(b-c)) for a, b, c in zip(lo, hi, center)]
    return sum((d/r)**2 for d, r in zip(offset, radius)) > 1


def apply_rules(folder, manifest, recipe):
    stages = {s['id']: s for s in manifest['stages']}
    floors = {f['id'] for f in manifest.get('floors', [])}
    require(isinstance(recipe, dict) and set(recipe) == {'version', 'stages'}
            and type(recipe['version']) is int and recipe['version'] == 1, 'invalid site recipe')
    rules = recipe['stages']
    require(isinstance(rules, dict) and rules and set(rules) <= SITE_IDS.intersection(stages),
            'missing or unknown site stage')
    for key, rule in rules.items():
        require(isinstance(rule, dict) and rule and set(rule) <= {'visibleOn', 'outsideRim'},
                'unknown site rule')
        for ids in rule.values():
            check_site_membership(ids, floors)
        stage = stages[key]
        if 'visibleOn' in rule:
            stage['visibleOn'] = rule['visibleOn']
        if 'outsideRim' not in rule:
            continue
        require(key in ('plants', 'neighborhood') and 'rim' in stages, 'expected rim and static context')
        boxes = placements(folder / stages['rim']['file']).values()
        lo = tuple(map(min, zip(*(b[0] for b in boxes))))
        hi = tuple(map(max, zip(*(b[1] for b in boxes))))
        center = tuple((a+b)/2 for a, b in zip(lo, hi))
        radius = tuple((b-a)/2 for a, b in zip(lo, hi))
        require(len(radius) == 2 and min(radius) > 0, 'empty rim')
        records = {o['node']: o for o in stage.get('objects', [])}
        for index, box in placements(folder / stage['file']).items():
            if outside(box, (center, radius), key == 'plants'):
                # Authored exceptions take priority and keep their seasonal metadata.
                records.setdefault(index, {'node': index}).setdefault('visibleOn', rule['outsideRim'])
        if records:
            stage['objects'] = list(records.values())


def build(source, recipe, destination):
    data = check(source)
    apply_rules(source, data, json.loads(recipe.read_text()))
    require(destination.suffix == '.maquette', 'expected new package')
    destination.mkdir()
    for stage in data['stages']:
        name = stage['file']
        shutil.copyfile(source / name, destination / name)
    (destination / 'manifest.json').write_text(json.dumps(data, indent=2, allow_nan=False) + '\n')
    check(destination)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    for arg in ('source', 'recipe', 'destination'):
        parser.add_argument(arg, type=Path)
    build(**vars(parser.parse_args()))
