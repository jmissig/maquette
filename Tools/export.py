"""Blender background script. See docs/export.md. Never save the source."""
import argparse
import hashlib
import json
import shutil
import struct
import sys
import runpy
from pathlib import Path

import bpy
from mathutils import Matrix, Vector


def digest(path):
    with path.open('rb') as f:
        return hashlib.file_digest(f, 'sha256').hexdigest()


def write_stage(folder, role, objects, paint):
    path = folder / (role + '.glb')
    bpy.ops.object.select_all(action='DESELECT')
    for obj in objects:
        obj.select_set(True)
    if set(bpy.context.selected_objects) != set(objects):
        raise ValueError('Selection mismatch: inspect hidden or excluded objects')
    status = bpy.ops.export_scene.gltf(
        filepath=str(path), export_format='GLB', use_selection=True, use_active_scene=True,
        export_yup=True, export_animations=False, export_cameras=False,
        export_lights=False, export_extras=False, export_tangents=False,
        export_image_format='AUTO', export_apply=True)
    if status != {'FINISHED'}:
        raise ValueError(status)
    with path.open('rb') as f:
        magic, version, size, length, kind = struct.unpack('<4sIII4s', f.read(20))
        if (magic, version, size, kind) != (b'glTF', 2, path.stat().st_size, b'JSON'):
            raise ValueError('Bad GLB header')
        doc = json.loads(f.read(length))
    if any('uri' in item for key in ('buffers', 'images') for item in doc.get(key, [])):
        raise ValueError('External resource in embedded stage')
    if role == 'ground':
        runpy.run_path(str(Path(__file__).with_name('ground.py')))['light_paint'](doc, paint)
    runpy.run_path(str(Path(__file__).with_name("uv.py")))["rewrite"](path, doc, length)
    count = sum('mesh' in node for node in doc['nodes'])
    if count != len(objects):
        raise ValueError(f'{role}: {count} mesh nodes for {len(objects)} source meshes')
    print(role, count, 'meshes;', len(doc.get('images', [])), 'images')
    payload = dict(id=role, file=path.name, sha256=digest(path), meshNodes=count)
    # Join names only in this export; never persist them as identity.
    records = []
    for obj in objects:
        anonymous = 'maquette_id' not in obj
        if anonymous:
            if 'maquette_seasons' in obj:
                raise ValueError(f'{obj.name}: seasonal objects need maquette_id')
            if 'maquette_visibleOn' not in obj:
                continue
            if role != 'ground':
                raise ValueError(f'{obj.name}: building membership needs maquette_id')
        matches = [i for i, n in enumerate(doc['nodes']) if 'mesh' in n and n.get('name') == obj.name]
        if len(matches) != 1:
            raise ValueError(f'{obj.name}: ambiguous exported object')
        record = dict(node=matches[0])
        if not anonymous:
            record['id'] = obj['maquette_id']
        if 'maquette_assembly' in obj:
            record['assembly'] = obj['maquette_assembly']
        for key in ('rooms', 'layers', 'visibleOn', 'seasons'):
            if 'maquette_' + key in obj:
                record[key] = json.loads(obj['maquette_' + key])
        records.append(record)
    if records:
        payload['objects'] = records
    return payload


def opening_frame(scene, camera):
    # Both camera conventions look down local -Z. Convert the world only.
    basis = Matrix(((1, 0, 0, 0), (0, 0, 1, 0), (0, -1, 0, 0), (0, 0, 0, 1)))
    if isinstance(camera, str):
        cam = scene.objects[camera]
        if cam.type != 'CAMERA' or cam.data.type != 'ORTHO' or cam.data.shift_x or cam.data.shift_y:
            raise ValueError('Opening camera must be unshifted and orthographic')
        frame = cam.data.view_frame(scene=scene)
        width = max(v.x for v in frame)-min(v.x for v in frame)
        height = max(v.y for v in frame)-min(v.y for v in frame)
        pose = cam.matrix_world.normalized()
    else:
        eye = Vector(camera['eye'])
        direction = Vector(camera['target']) - eye
        pose = direction.to_track_quat('-Z', 'Y').to_matrix().to_4x4()
        pose.translation = eye
        width, height = camera['width'], camera['height']
    return dict(cameraToWorld=[list(row) for row in basis @ pose], width=width, height=height)


def visible_meshes(collection):
    if collection.hide_render:
        return
    for obj in collection.objects:
        if obj.type == 'MESH' and not obj.hide_render:
            yield obj
    for child in collection.children:
        yield from visible_meshes(child)


def main(destination, camera=None, collections=None, ground=None, floors=None, front_yaw=None,
         recipe=None, building_from=None):
    rules = runpy.run_path(str(Path(__file__).with_name('recipe.py')))
    checks = runpy.run_path(str(Path(__file__).with_name('check.py')))
    if recipe:
        if camera or collections or ground or floors or front_yaw is not None:
            raise ValueError('Do not mix a recipe with individual export settings')
        plan = json.loads(Path(recipe).read_text())
    else:
        plan = dict(version=1, camera=camera, building={'skin68': collections})
        if ground:
            plan['ground'] = json.loads(Path(ground).read_text())
        if floors:
            plan['floors'] = json.loads(Path(floors).read_text())
        if front_yaw is not None:
            plan['frontYaw'] = front_yaw
    rules['validate'](plan, reuse=building_from is not None)
    checks['check_floors'](plan.get('floors', []))
    if 'solar' in plan:
        checks['check_solar'](plan['solar'])
    scene = bpy.context.scene
    if 'scene' in plan and scene.name != plan['scene']:
        raise ValueError('Wrong active scene for this recipe: ' + scene.name)
    out = Path(destination)
    if out.suffix != '.maquette':
        raise ValueError('Expected new .maquette path')
    if scene.unit_settings.scale_length != 1 or any(lib.is_missing for lib in bpy.data.libraries):
        raise ValueError('Expected metre scale and resolved libraries')
    opening = opening_frame(scene, plan['camera'])
    manifest = dict(version=1, opening=opening)
    if building_from:
        source = Path(building_from)
        manifest = checks['check'](source)
        if any(s['id'] in ('rim', 'neighborhood', 'surround', 'plants') for s in manifest['stages']):
            raise ValueError('Replace ground before assembling dependent site stages')
        if not rules['matching_frame'](manifest['opening'], opening):
            raise ValueError('Different registered camera frame: verify the two sources')
    else:
        if 'frontYaw' in plan:
            opening['frontYaw'] = plan['frontYaw']
        if 'solar' in plan:
            manifest['solar'] = plan['solar']
        if 'floors' in plan:
            manifest['floors'] = plan['floors']
        if 'locations' in plan:
            checks['check_locations'](plan['locations'], {f['id'] for f in plan.get('floors', [])})
            manifest['locations'] = plan['locations']
    stages = {'ground': [], 'exterior': [], 'shared': [], 'interior': []}
    seen = set()
    paint = []
    if 'ground' in plan:
        selection = plan['ground']
        names = selection['meshes']
        paint = selection.get('diffusePaint', [])
        if not isinstance(paint, list) or not all(isinstance(n, str) and n for n in paint):
            raise ValueError('Expected a list of paint material names')
        selected = set(names)
        by_name = {}
        for obj in set(visible_meshes(scene.collection)):
            if obj.name in selected:
                if obj.name in by_name:
                    raise ValueError('Ambiguous ground object: ' + obj.name)
                by_name[obj.name] = obj
        if selected != by_name.keys():
            raise ValueError(f'Missing or hidden ground objects: {sorted(selected - by_name.keys())}')
        stages['ground'] = [by_name[n] for n in names]
        seen.update(stages['ground'])
        site = runpy.run_path(str(Path(__file__).with_name('site_block.py')))
        if 'block' in selection:
            stages['ground'] = site['cut'](stages['ground'], selection['block'])
        elif 'finishes' in selection:
            stages['ground'] = site['dress'](stages['ground'], selection['finishes'])
    for assignment, groups in plan.get('building', {}).items():
        for name in groups:
            meshes = set(visible_meshes(scene.collection.children[name]))
            if not meshes:
                raise ValueError('No renderable meshes in ' + name)
            for obj in sorted(meshes, key=lambda o: o.name):
                if obj in seen:
                    raise ValueError('Duplicate ownership: ' + obj.name)
                seen.add(obj)
                role = assignment
                if role == 'skin68':
                    role = {'site': 'exterior', 'both': 'shared', 'rooms': 'interior'}[obj.get('skin68', 'both')]
                stages[role].append(obj)
    if not (building_from or stages['exterior'] or stages['shared']):
        raise ValueError('No eligible geometry')
    out.mkdir()
    if 'skybox' in manifest:
        shutil.copyfile(source / 'skybox.png', out / 'skybox.png')
    payloads = [write_stage(out, role, objects, paint) for role, objects in stages.items() if objects]
    for stage in manifest.get('stages', []):
        if stage['id'] == 'ground':
            continue
        dest = out / stage['file']
        shutil.copyfile(source / stage['file'], dest)
        if digest(dest) != stage['sha256']:
            raise ValueError('Building changed during copy')
        payloads.append(stage)
    manifest['stages'] = payloads
    object_ids = set()
    for stage in payloads:
        if 'objects' not in stage:
            continue
        with (out / stage['file']).open('rb') as f:
            size = struct.unpack('<4sIII4s', f.read(20))[3]
            doc = json.loads(f.read(size))
            checks['check_static'](doc, stage['objects'])
            nodes = doc['nodes']
        checks['check_objects'](stage, nodes, {f['id'] for f in manifest.get('floors', [])}, object_ids)
    if 'choices' in plan:
        manifest['choices'] = plan['choices']
    checks['check_choices'](manifest)
    if 'cutaway' in plan:
        manifest['cutaway'] = checks['resolve_cutaway'](manifest, plan['cutaway'], authoring=True)
    # A failed export has no manifest and cannot be opened as a finished package.
    (out / 'manifest.json').write_text(json.dumps(manifest, indent=2, allow_nan=False) + '\n')


parser = argparse.ArgumentParser()
parser.add_argument('destination')
parser.add_argument('camera', nargs='?')
parser.add_argument('collections', nargs='*')
parser.add_argument('--recipe', help='Private versioned JSON export plan')
parser.add_argument('--building-from', help='Reuse a matching package, replacing only ground')
parser.add_argument('--front-yaw', type=float, help='Front direction in degrees about +Y, from +Z toward +X')
parser.add_argument('--floors', help='Ordered JSON floor list; first entry is uncut')
parser.add_argument('--ground', help='JSON selection of full-grade meshes and optional diffusePaint materials')
__import__('runpy').run_path(str(Path(__file__).with_name('document.py')))['finish_arguments'](parser, sys.argv[sys.argv.index('--') + 1:], main)
