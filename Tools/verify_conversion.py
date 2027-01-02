"""Compare a finished single-file export with its private staging tree."""
import argparse
import hashlib
import json
from pathlib import Path
import zipfile

from document import validate, need, roles, encoded


def compare(source, archive):
    index = validate(archive)
    original = json.loads((source/'manifest.json').read_bytes())
    with zipfile.ZipFile(archive) as z:
        model = json.loads(z.read('model.json'))
        for key in ('floors', 'locations', 'choices', 'cutaway'):
            need(encoded(original.get(key)) == encoded(model.get(key)), key)
        opening = original['opening'].copy()
        front = opening.pop('frontYaw', 0)
        need(encoded(opening) == encoded(model['opening']) and encoded(front) == encoded(model['frame']['frontYaw']), 'opening')
        need(('solar' in original) == ('solar' in model), 'solar presence')
        solar = original.get('solar', {}).copy()
        sky = original.get('skybox', {}).copy()
        north = solar.pop('north', sky.get('north', 0))
        need(encoded(north) == encoded(model['frame']['north']) and encoded(solar) == encoded(model.get('solar', {})), 'solar')
        if sky:
            filename = sky.pop('file')
            need(filename == 'skybox.png' and sky.pop('north', north) == north, 'sky frame')
            need(encoded(sky) == encoded(model['skybox']) and (source/filename).read_bytes() == z.read('environment/skybox.png'), 'sky')
        else:
            need('skybox' not in model, 'unexpected sky')
        bindings = {g['id']:g for g in model['geometry']}
        need(len(bindings) == len(original['stages']), 'binding count')
        for stage in original['stages']:
            key = stage['id']
            need(key in roles and stage['file'] == key+'.glb', 'stage name')
            g = bindings[key]
            need(g['role']==roles[key] and g['meshNodes']==stage['meshNodes'], key)
            need(g.get('floors')==stage.get('visibleOn') and g.get('isoBlockers')==stage.get('isoBlockers'), key)
            objects = []
            for obj in g.get('objects', []):
                part = obj.copy()
                part.pop('section', None)
                if 'floors' in part:
                    part['visibleOn'] = part.pop('floors')
                objects.append(part)
            need(encoded(objects) == encoded(stage.get('objects', [])), 'objects: '+key)
            with (source/stage['file']).open('rb') as f:
                h = hashlib.sha256()
                for block in iter(lambda: f.read(1048576), b''):
                    h.update(block)
                need(h.hexdigest()==g['sha256']==stage['sha256'], key)
        print('Matched', len(bindings), 'geometry resources, authored controls and environment;', index['revision'])


if __name__ == '__main__':
    args = argparse.ArgumentParser()
    args.add_argument('source', type=Path)
    args.add_argument('archive', type=Path)
    pair = args.parse_args()
    compare(pair.source, pair.archive)
