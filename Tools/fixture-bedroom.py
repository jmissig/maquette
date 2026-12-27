"""A room for comparing three arrangements and an independent accessory."""
import bpy

bpy.data.objects.remove(bpy.data.objects['Cube'], do_unlink=True)
palette = {}


def part(name, group, center, size, color):
    # Coordinates here and in the recipe are Y-up document metres.
    x, y, z = center
    w, h, d = size
    bpy.ops.mesh.primitive_cube_add(size=1, location=(x, -z, y))
    obj = bpy.context.object
    obj.name = name
    obj.dimensions = (w, d, h)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    bevel = obj.modifiers.new('Edges', 'BEVEL')
    bevel.width = min(0.07, min(size) * 0.23)
    bevel.segments = 3
    bpy.ops.object.modifier_apply(modifier=bevel.name)
    if color not in palette:
        mat = bpy.data.materials.new(name)
        mat.use_nodes = True
        mat.node_tree.nodes['Principled BSDF'].inputs['Base Color'].default_value = (*color, 1)
        mat.diffuse_color = (*color, 1)
        palette[color] = mat
    obj.data.materials.append(palette[color])
    obj['maquette_id'] = name
    if group:
        obj['maquette_assembly'] = group


wood = (0.36, 0.17, 0.08)
cream = (0.91, 0.82, 0.67)
blue = (0.07, 0.26, 0.36)
part('floor', None, (0, -0.09, 0), (7, 0.18, 5), (0.62, 0.42, 0.25))
part('sill', None, (0, 0.47, -2.42), (7, 0.94, 0.16), cream)
part('wall', None, (3.42, 1.1, 0), (0.16, 2.2, 5), cream)
part('rug', None, (-0.3, 0.02, 0.6), (4.7, 0.04, 2.85), (0.61, 0.28, 0.16))
part('frame', 'bed', (-1.55, 0.22, -1), (1.94, 0.34, 2.25), wood)
part('headboard', 'bed', (-1.55, 0.6, -2.15), (1.96, 1.1, 0.12), wood)
part('mattress', 'bed', (-1.55, 0.51, -1), (1.88, 0.24, 2.12), cream)
part('quilt', 'linen', (-1.55, 0.67, -0.68), (1.92, 0.12, 1.53), blue)
for i, x in enumerate((-2, -1.1)):
    part(f'pillow-{i}', 'linen', (x, 0.725, -1.77), (0.79, 0.19, 0.44), cream)
part('nightstand', 'table', (-2.98, 0.31, -1.73), (0.64, 0.62, 0.64), wood)
part('base', 'table', (-2.98, 0.77, -1.73), (0.27, 0.3, 0.27), blue)
part('shade', 'table', (-2.98, 1.04, -1.73), (0.43, 0.25, 0.43), cream)
bpy.context.view_layer.update()
