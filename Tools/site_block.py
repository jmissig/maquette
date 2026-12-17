"""Blender-only local site study, in world metres. Never edit the linked source meshes."""
import math

import bmesh
import bpy
from mathutils import Vector


def finish(name, color):
    material = bpy.data.materials.new(name)
    if len(color) != 3 or not all(0 <= channel <= 1 for channel in color):
        raise ValueError('Expected linear RGB values from zero to one')
    shader = next(node for node in material.node_tree.nodes if node.type == 'BSDF_PRINCIPLED')
    shader.inputs['Base Color'].default_value = (*color, 1)
    shader.inputs['Roughness'].default_value = 1
    material.use_backface_culling = False
    return material


def finishes(objects, spec):
    names = {obj.name for obj in objects}
    colors = {name: finish('Site | ' + name, rgb) for name, rgb in spec.get('colors', {}).items()}
    # A single painted atlas can cover both paving and grass. Allow an explicit
    # whole-mesh finish when a material name alone cannot distinguish them.
    overrides = {}
    for group in spec.get('surfaces', []):
        material = finish('Site | ' + group['name'], group['color'])
        for name in group['meshes']:
            if name in overrides or name not in names:
                raise ValueError('Unknown or repeated surface mesh: ' + name)
            overrides[name] = material
    return colors, overrides


def dress(objects, spec):
    """Change finishes on an authored site without cutting or re-triangulating it."""
    colors, overrides = finishes(objects, spec)
    result = []
    for source in objects:
        if source.modifiers or source.data.shape_keys or any(
                slot.link != 'DATA' or not slot.material for slot in source.material_slots):
            raise ValueError('Expected static terrain with mesh materials: ' + source.name)
        obj = source.copy()
        obj.data = source.data.copy()
        if obj.data.validate():
            print("Repaired temporary geometry:", source.name, flush=True)
        slots = obj.data.materials
        for i, mat in enumerate(source.data.materials):
            slots[i] = overrides.get(source.name, colors.get(mat.name, mat))
        if not slots and source.name in overrides:
            slots.append(overrides[source.name])
        bpy.context.scene.collection.objects.link(obj)
        result.append(obj)
    bpy.context.view_layer.update()
    return result


def cut(objects, spec):
    cx, cy = spec['center']
    half = spec['width'] / 2
    bottom = spec['bottom']
    theta = math.radians(spec.get('rotation', 0))
    if not all(map(math.isfinite, [cx, cy, half, bottom, theta])) or half <= 0:
        raise ValueError('Invalid block dimensions')
    center = Vector((cx, cy, 0))
    planes = [Vector((math.cos(theta + i * math.pi / 2), math.sin(theta + i * math.pi / 2), 0))
              for i in range(4)]
    colors, overrides = finishes(objects, spec)
    wall = finish('Site | cut edge', spec['edgeColor'])
    result = []
    for source in objects:
        if source.modifiers or source.data.shape_keys or any(
                slot.link != 'DATA' or not slot.material for slot in source.material_slots):
            raise ValueError('Expected static terrain with mesh materials: ' + source.name)
        data = source.data.copy()
        if data.validate():
            print("Repaired temporary geometry:", source.name, flush=True)
        bm = bmesh.new()
        bm.from_mesh(data)
        bpy.data.meshes.remove(data)
        bm.transform(source.matrix_world)
        # Triangulate before clipping so non-planar faces keep their original surface.
        bmesh.ops.triangulate(bm, faces=list(bm.faces))
        for normal in planes:
            if not bm.faces:
                break
            bmesh.ops.bisect_plane(bm, geom=[*bm.verts, *bm.edges, *bm.faces],
                                   plane_co=center + half * normal, plane_no=normal,
                                   clear_outer=True, dist=0.00001)
        if bm.faces and any(v.co.z < bottom for v in bm.verts):
            # Discard buried skirts instead of making the entire model as deep as the skirt.
            bmesh.ops.bisect_plane(bm, geom=[*bm.verts, *bm.edges, *bm.faces],
                                   plane_co=(cx, cy, bottom), plane_no=(0, 0, -1),
                                   clear_outer=True, dist=0.00001)
        if not bm.faces:
            bm.free()
            continue
        # Only close edges on the clip planes, never grade breaks or internal holes.
        border = [edge for edge in bm.edges if edge.is_boundary and any(
            all(abs((v.co - center).dot(n) - half) < 0.0001 for v in edge.verts) for n in planes)]
        wall_index = max(1, len(source.data.materials))
        for edge in border:
            a, b = (v.co.copy() for v in edge.verts)
            if (a.xy - b.xy).length < 1e-5:
                continue
            face = bm.faces.new([edge.verts[0], edge.verts[1],
                                 bm.verts.new((b.x, b.y, bottom)), bm.verts.new((a.x, a.y, bottom))])
            face.material_index = wall_index
        mesh = bpy.data.meshes.new(source.name + ' block')
        for mat in source.data.materials:
            mesh.materials.append(overrides.get(source.name, colors.get(mat.name, mat)))
        if not mesh.materials:
            mesh.materials.append(overrides.get(source.name))
        mesh.materials.append(wall)
        bm.to_mesh(mesh)
        bm.free()
        mesh.update()
        obj = bpy.data.objects.new(source.name + ' block', mesh)
        bpy.context.scene.collection.objects.link(obj)
        result.append(obj)
    if not result:
        raise ValueError('Site block contains no geometry')
    bpy.context.view_layer.update()
    return result
