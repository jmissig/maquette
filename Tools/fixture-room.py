"""Opt-in furniture fixture; no external dependencies or project files."""
import bpy

scene = bpy.context.scene
scene.camera.data.type = 'ORTHO'
scene.camera.data.ortho_scale = 18
cube = scene.objects['Cube']
for i, tag in enumerate(('cushion', 'frame', 'chair-a', 'chair-b', 'lamp')):
    obj = cube if i == 0 else cube.copy()
    if i:
        cube.users_collection[0].objects.link(obj)
    obj.name = tag
    obj.location.x = 3 * (i - 2)
    obj['skin68'] = 'both'
    obj['maquette_id'] = tag
    obj['maquette_rooms'] = '["living"]'
    obj['maquette_layers'] = '["fixtures"]' if tag == 'lamp' else '["furniture"]'
    if tag == 'lamp':
        obj['maquette_visibleOn'] = '["roof"]'
    obj['unrelated'] = 'not-exported'
    if i < 2:
        obj['maquette_assembly'] = 'sofa'
    elif 'maquette_assembly' in obj:
        del obj['maquette_assembly']
bpy.context.view_layer.update()
