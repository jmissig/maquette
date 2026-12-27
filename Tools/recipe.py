"""Private authoring inputs. Never embed source paths or selection rules in a document."""
import math


def keys(value, allowed, label):
    if not isinstance(value, dict) or value.keys() - set(allowed):
        raise ValueError('Unexpected fields or type for ' + label)


def names(values):
    if (not isinstance(values, list) or not values
            or not all(isinstance(n, str) and n.strip() for n in values)
            or len(set(values)) != len(values)):
        raise ValueError('Expected unique nonempty names')


def validate(recipe, reuse=False):
    keys(recipe, ('version', 'scene', 'camera', 'building', 'ground', 'frontYaw', 'floors', 'solar', 'cutaway', 'locations', 'choices'), 'recipe')
    if type(recipe.get('version')) is not int or recipe['version'] != 1:
        raise ValueError('Expected export recipe version 1')
    camera = recipe.get('camera')
    if isinstance(camera, dict):
        keys(camera, ('eye', 'target', 'width', 'height'), 'camera')
        for field in ('eye', 'target'):
            v = camera.get(field)
            if not isinstance(v, list) or len(v) != 3 or not all(
                    type(x) in (float, int) and math.isfinite(x) for x in v):
                raise ValueError('Expected camera XYZ in Blender metres')
        if camera['eye'] == camera['target']:
            raise ValueError('Empty camera direction')
        for field in ('width', 'height'):
            n = camera.get(field)
            if type(n) not in (float, int) or not math.isfinite(n) or n <= 0:
                raise ValueError('Expected positive orthographic dimensions')
    elif not isinstance(camera, str) or not camera.strip():
        raise ValueError('Expected a camera name or orthographic frame')
    if 'ground' in recipe:
        ground = recipe['ground']
        keys(ground, ('meshes', 'block', 'finishes', 'diffusePaint'), 'ground')
        names(ground.get('meshes'))
        if 'block' in ground and 'finishes' in ground:
            raise ValueError('Choose authored ground or a study block, not both')
        if 'finishes' in ground:
            keys(ground['finishes'], ('colors', 'surfaces'), 'finishes')
    if reuse:
        if 'ground' not in recipe or any(k in recipe for k in ('building', 'frontYaw', 'floors', 'solar', 'cutaway', 'locations', 'choices')):
            raise ValueError('Ground replacement inherits the entire building and metadata')
        return
    building = recipe.get('building')
    keys(building, ('exterior', 'shared', 'interior', 'skin68'), 'building')
    if not any(k in building for k in ('exterior', 'shared', 'skin68')):
        raise ValueError('Expected an opening building stage')
    for group in building.values():
        names(group)
    names([n for group in building.values() for n in group])
    yaw = recipe.get('frontYaw', 0)
    if type(yaw) not in (int, float) or not -360 <= yaw <= 360:
        raise ValueError('Expected front yaw in degrees from -360 to 360')
    if 'floors' in recipe and not isinstance(recipe['floors'], list):
        raise ValueError('Expected a floor list')


def matching_frame(a, b):
    # Compare the registered view, not a building-specific front angle or floor list.
    def values(view):
        return [view['width'], view['height']] + [x for row in view['cameraToWorld'] for x in row]
    left, right = values(a), values(b)
    return len(left) == len(right) == 18 and all(
        math.isclose(x, y, rel_tol=0, abs_tol=1e-5) for x, y in zip(left, right))
