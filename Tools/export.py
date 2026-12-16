"""Blender background script. See docs/export.md. Never save the source."""
import hashlib
import json
import struct
import sys
import runpy
from pathlib import Path

import bpy
from mathutils import Matrix


def digest(path):
    with path.open('rb') as f:
        return hashlib.file_digest(f, 'sha256').hexdigest()


def write_stage(folder, role, objects):
    path = folder / (role + '.glb')
    bpy.ops.object.select_all(action='DESELECT')
    for obj in objects:
        obj.select_set(True)
    if set(bpy.context.selected_objects) != set(objects):
        raise ValueError('Selection mismatch: inspect hidden or excluded objects')
    status = bpy.ops.export_scene.gltf(
        filepath=str(path), export_format='GLB', use_selection=True,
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
    runpy.run_path(str(Path(__file__).with_name("uv.py")))["rewrite"](path, doc, length)
    count = sum('mesh' in node for node in doc['nodes'])
    if count != len(objects):
        raise ValueError(f'{role}: {count} mesh nodes for {len(objects)} source meshes')
    print(role, count, 'meshes;', len(doc.get('images', [])), 'images')
    return dict(id=role, file=path.name, sha256=digest(path), meshNodes=count)


def main(destination, camera, *collections):
    scene = bpy.context.scene
    out = Path(destination)
    if out.suffix != '.maquette' or not collections:
        raise ValueError('Expected new .maquette path, orthographic camera and collection names')
    if scene.unit_settings.scale_length != 1 or any(lib.is_missing for lib in bpy.data.libraries):
        raise ValueError('Expected metre scale and resolved libraries')
    cam = scene.objects[camera]
    if cam.data.type != 'ORTHO' or cam.data.shift_x or cam.data.shift_y:
        raise ValueError('Opening camera must be unshifted and orthographic')
    frame = cam.data.view_frame(scene=scene)
    # glTF cameras and Blender cameras both look down local -Z.
    basis = Matrix(((1, 0, 0, 0), (0, 0, 1, 0), (0, -1, 0, 0), (0, 0, 0, 1)))
    pose = basis @ cam.matrix_world.normalized()
    opening = dict(cameraToWorld=[list(row) for row in pose],
                   width=max(v.x for v in frame)-min(v.x for v in frame),
                   height=max(v.y for v in frame)-min(v.y for v in frame))
    stages = {'exterior': [], 'shared': [], 'interior': []}
    seen = set()
    for name in collections:
        for obj in scene.collection.children[name].all_objects:
            if obj.type != 'MESH' or obj.hide_render:
                continue
            if obj in seen:
                raise ValueError('Duplicate ownership: ' + obj.name)
            seen.add(obj)
            skin = obj.get('skin68', 'both')
            role = {'site': 'exterior', 'both': 'shared', 'rooms': 'interior'}[skin]
            stages[role].append(obj)
    if not seen:
        raise ValueError('No eligible geometry')
    out.mkdir()
    manifest = dict(version=1, opening=opening, stages=[
        write_stage(out, role, objects) for role, objects in stages.items() if objects])
    # A failed export has no manifest and cannot be opened as a finished package.
    (out / 'manifest.json').write_text(json.dumps(manifest, indent=2, allow_nan=False) + '\n')


main(*sys.argv[sys.argv.index('--') + 1:])
