"""Synthetic adjoining rooms, with the shell and its fittings owned separately."""
import bpy

scene = bpy.context.scene
scene.camera.data.type = 'ORTHO'
scene.camera.data.ortho_scale = 12
scene.objects['Cube'].hide_render = True
for name in ('Shell', 'Fitout'):
    scene.collection.children.link(bpy.data.collections.new(name))


def box(stage, name, origin, size, assembly=None):
    bpy.ops.mesh.primitive_cube_add(size=1, location=origin)
    obj = bpy.context.object
    obj.dimensions = size
    for collection in list(obj.users_collection):
        collection.objects.unlink(obj)
    bpy.data.collections[stage].objects.link(obj)
    obj['maquette_id'] = name
    obj['maquette_visibleOn'] = '["entry"]'
    if assembly:
        obj['maquette_assembly'] = assembly


box('Shell', 'slab', (0, 0, -0.08), (6, 4, 0.16))
box('Shell', 'south-core', (-1.5, -2, 1.3), (3, 0.1, 2.6), 'south')
box('Fitout', 'south-lining', (-1.5, -1.94, 1.3), (3, 0.02, 2.6), 'south')
box('Shell', 'divider', (0, 0, 1.3), (0.1, 4, 2.6))
box('Fitout', 'art', (-1.5, -1.90, 1.5), (0.8, 0.04, 0.6))
box('Shell', 'beam', (0, 0, 2.5), (6, 0.15, 0.2))
box('Fitout', 'screen', (2, 1, 1), (1.2, 0.08, 2))
box('Fitout', 'desk', (-1.5, 0, 0.4), (1.2, 0.6, 0.8))
bpy.context.view_layer.update()
