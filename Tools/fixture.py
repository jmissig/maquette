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
