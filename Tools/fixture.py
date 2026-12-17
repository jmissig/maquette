"""Run in a factory-startup Blender process, before export.py."""
import bpy

scene = bpy.context.scene
scene.camera.data.type = 'ORTHO'
scene.camera.data.ortho_scale = 12
cube = scene.objects['Cube']
cube['skin68'] = 'site'
for x, skin in ((-3, 'both'), (3, 'rooms')):
    obj = cube.copy()
    cube.users_collection[0].objects.link(obj)
    obj['skin68'] = skin
    obj.location.x = x
bpy.context.view_layer.update()

# A separate tilted plane tests world-space clipping without changing the building selection.
mesh = bpy.data.meshes.new('Slope')
mesh.from_pydata([(-9, -9, 0), (9, -9, 0), (9, 9, 0), (-9, 9, 0)], [], [(0, 1, 2, 3)])
mesh.materials.append(bpy.data.materials.new('Meadow'))
slope = bpy.data.objects.new('Slope', mesh)
scene.collection.objects.link(slope)
slope.location.z = -1
slope.rotation_euler.x = 0.08
bpy.context.view_layer.update()

# The hidden option and another scene's selection must never reach any stage.
option = bpy.data.collections.new('Unapproved option')
cube.users_collection[0].children.link(option)
option.objects.link(cube.copy())
option.hide_render = True
review = bpy.data.scenes.new('Review only')
extra = cube.copy()
review.collection.objects.link(extra)
extra.select_set(True, view_layer=review.view_layers[0])
