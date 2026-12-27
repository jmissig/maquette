import hashlib
import json
import struct
import zlib
import tempfile
import unittest
from pathlib import Path

from check import check, check_choices, check_floors, check_locations, check_objects, check_skybox, check_solar, check_static
from ground import light_paint
from recipe import matching_frame, validate
from uv import compact


class ExportTests(unittest.TestCase):
    def test_layout_choices(self):
        data = json.loads(Path(__file__).with_name('fixture-bedroom.json').read_text())
        data['stages'] = [dict(id='shared', objects=[
            dict(id='quilt', assembly='linen'), dict(id='frame', assembly='bed'),
            dict(id='base', assembly='table'), dict(id='shade', assembly='table')])]
        check_choices(data)
        options = data['choices'][0]['options']
        for effect in [dict(objects=['frame'], translation=[1, 0, 0]), dict(objects=['frame'], hidden=True),
                       dict(objects=['unknown'], hidden=True), dict(objects=['base'], yawDegrees=float('inf')),
                       dict(objects=['base'], translation=[1, 2])]:
            options[1]['effects'].append(effect)
            with self.assertRaises(ValueError):
                check_choices(data)
            options[1]['effects'].pop()
        data['choices'][1]['triggers'] = [dict(object='quilt')]
        with self.assertRaises(ValueError):
            check_choices(data)

    def test_choice_cycle(self):
        default = dict(id='plain', label='Plain', effects=[])
        a = dict(id='a', label='A', effects=[dict(objects=['item'], hidden=True)])
        b = dict(id='b', label='B', effects=[dict(assemblies=['group'], hidden=True)])
        c = dict(id='c', label='C', effects=[dict(objects=['item'], translation=[1, 0, 0])])
        layout = dict(id='layout', label='Layout', default='plain', triggers=[dict(object='tap')])
        data = dict(stages=[dict(id='shared', objects=[dict(id='item', assembly='group'),
                                                      dict(id='tap'), dict(id='other')])], choices=[layout])
        for options in ([default, a], [a, default, b], [a, default, b, c]):
            layout['options'] = options
            check_choices(data)
        for options in ([default], [default, a, a], [a, b], [default, a, dict(b, effects=[])]):
            layout['options'] = options
            with self.assertRaises(ValueError):
                check_choices(data)
        layout['options'] = [default, a, b, c]
        for effect in (a, c):
            data['choices'] = [layout, dict(layout, id='other', triggers=[dict(object='other')],
                                            options=[default, effect])]
            with self.assertRaises(ValueError):
                check_choices(data)

    def test_location_navigation(self):
        view = dict(id='porch', label='Porch', eye=[1, 1, 1], target=[0, 1, 0])
        check_locations([view], set())
        for navigation in ('look', 'orbit'):
            check_locations([dict(view, navigation=navigation)], set())
        for navigation in ('walk', True, 1, []):
            with self.assertRaises(ValueError):
                check_locations([dict(view, navigation=navigation)], set())

    def test_tagged_stages(self):
        doc = dict(scenes=[dict(nodes=[0])], nodes=[dict(children=[1]), dict(mesh=0), dict(mesh=1)])
        check_static(doc, [dict(node=1)])
        with self.assertRaises(ValueError):
            check_static(doc, [dict(node=2)])
        doc['nodes'][0]['extensions'] = {'KHR_node_visibility': {'visible': False}}
        with self.assertRaises(ValueError):
            check_static(doc, [dict(node=1)])
        check_static({'materials': [{'alphaMode': 'BLEND'}]})
        for doc in ({'materials': [{'extensions': {'KHR_materials_transmission': {}}}]},
                    {'extensionsUsed': ['KHR_materials_transmission']}, {'nodes': [{'children': [1, 1]}]}):
            with self.assertRaises(ValueError):
                check_static(doc)

    def test_objects(self):
        chair = dict(node=1, id='chair', assembly='set', rooms=['room'], layers=['furniture'], visibleOn=['ground'], seasons=['summer'])
        nodes = [{}, {'mesh': 0}, {'mesh': 0}]
        check_objects(dict(objects=[chair]), nodes, {'ground'}, set())
        for change in (dict(node=0), dict(node=3), dict(node=True), dict(id=' '), dict(visibleOn=['x']),
                       dict(rooms='X'), dict(layers=['a', 'a']), dict(other='secret'),
                       dict(seasons=[]), dict(seasons=['spring']), dict(seasons=['winter', 'winter'])):
            with self.assertRaises(ValueError):
                check_objects(dict(objects=[dict(chair, **change)]), nodes, {'ground'}, set())
        with self.assertRaises(ValueError):
            check_objects(dict(objects=[chair, dict(chair, node=2)]), nodes, {'ground'}, set())

    def test_skybox(self):
        def chunk(key, data):
            return struct.pack('>I', len(data)) + key + data + struct.pack('>I', zlib.crc32(key + data))

        def image(width):
            header = struct.pack('>IIBBBBB', width, 1, 8, 2, 0, 0, 0)
            return (bytes.fromhex('89504e470d0a1a0a') + chunk(b'IHDR', header)
                    + chunk(b'IDAT', zlib.compress(bytes(1 + 3 * width))) + chunk(b'IEND', b''))

        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / 'skybox.png'
            path.write_bytes(image(2))
            sky = dict(file=path.name, centerBearing=90, sha256=hashlib.sha256(image(2)).hexdigest())
            check_skybox(dict(skybox=sky), path)
            check_skybox(dict(skybox=sky, solar=dict(north=45)), path)
            for change in (dict(file='../skybox.png'), dict(centerBearing=360), dict(centerBearing=False),
                           dict(north=-361), dict(north=0), dict(sha256='0' * 64)):
                with self.assertRaises(ValueError):
                    check_skybox(dict(skybox=dict(sky, **change), solar=dict(north=45)), path)
            path.write_bytes(image(3))
            with self.assertRaises(ValueError):
                check_skybox(dict(skybox=dict(sky, sha256=hashlib.sha256(image(3)).hexdigest())), path)

    def test_solar(self):
        table = dict(step=60, summer=[[180, 65]] * 25, winter=[[180, 20]] * 25)
        check_solar(table)
        for bad in (dict(step=0), dict(step=59), dict(north=361), dict(summer=[]),
                    dict(winter=[[0, 91]] * 25), dict(winter=[[False, 0]] * 25)):
            with self.assertRaises(ValueError):
                check_solar(dict(table, **bad))

    def test_property_recipes(self):
        plan = json.loads(Path(__file__).with_name('fixture-recipe.json').read_text())
        validate(plan)
        validate(dict(version=1, camera='Opening', building={'skin68': ['Shell']}))
        ground = dict(version=1, camera='Opening', ground=plan['ground'])
        validate(ground, reuse=True)
        for change in (dict(version=2), dict(typo=True), dict(camera=dict(plan['camera'], width=0)),
                       dict(building={'interior': ['Study']}), dict(building={'shared': ['A', 'A']}),
                       dict(building={'shared': ['A'], 'exterior': ['A']}),
                       dict(ground=dict(plan['ground'], block={})), dict(frontYaw=True)):
            with self.assertRaises(ValueError):
                validate(dict(plan, **change))
        for change in (dict(floors=[]), dict(frontYaw=0), dict(building={'shared': ['A']})):
            with self.assertRaises(ValueError):
                validate(dict(ground, **change), reuse=True)

    def test_ground_requires_registered_view(self):
        frame = dict(width=20, height=10, cameraToWorld=[[int(i == j) for i in range(4)] for j in range(4)])
        self.assertTrue(matching_frame(frame, dict(frame, frontYaw=40)))
        self.assertFalse(matching_frame(frame, dict(frame, height=30)))
        moved = json.loads(json.dumps(frame))
        moved['cameraToWorld'][2][3] = 0.01
        self.assertFalse(matching_frame(frame, moved))

    def test_document_floors(self):
        roof = dict(id='top', label='Roof')
        check_floors([])
        check_floors([roof, dict(id='lower', label='B', cutY=-1.5)])
        for wrong in ([roof, roof], [dict(roof, cutY=1)], [roof, dict(id='bad', label='A')],
                      [roof, dict(id='bad', label='A', cutY=True)], [dict(roof, label=' ')]):
            with self.assertRaises(ValueError):
                check_floors(wrong)

    def test_ground_reuses_original_paint_binding(self):
        texture = dict(index=3, texCoord=1)
        pbr = dict(baseColorFactor=[0, 0, 0, 1])
        paint = dict(name="atlas", emissiveTexture=texture, emissiveFactor=[1, 1, 1],
                     pbrMetallicRoughness=pbr)
        source = dict(materials=[paint, dict(name="other")])
        light_paint(source, ["atlas"])
        self.assertNotIn("emissiveTexture", paint)
        self.assertEqual(pbr, dict(baseColorTexture=texture, metallicFactor=0, roughnessFactor=1))
        for wrong in ("missing", "other", "atlas"):
            with self.assertRaises(ValueError):
                light_paint(source, [wrong])

    def test_shared_material_keeps_each_mesh_uv_accessor(self):
        slots = {'baseColorTexture': {'index': 1, 'texCoord': 3},
                 'metallicRoughnessTexture': {'index': 0}}
        primitives = [dict(material=0, attributes={'TEXCOORD_0': 7, 'TEXCOORD_3': i})
                      for i in (12, 14)]
        compact(dict(materials=[dict(pbrMetallicRoughness=slots)],
                     meshes=[dict(primitives=primitives)]))
        self.assertEqual(slots['baseColorTexture']['texCoord'], 1)
        self.assertEqual([p['attributes']['TEXCOORD_1'] for p in primitives], [12, 14])

    def test_excess_channels(self):
        with self.assertRaisesRegex(ValueError, 'Unsupported UV'):
            compact(dict(materials=[{k: dict(index=i, texCoord=i) for i, k in
                                     enumerate(['normalTexture', 'emissiveTexture', 'occlusionTexture'])}]))

    def test_package_errors(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / 'shared.glb').write_bytes(b'broken')
            for file, error in [('../shared.glb', 'filename'), ('shared.glb', 'digest')]:
                stage = dict(id='shared', file=file, sha256='0' * 64)
                (root / 'manifest.json').write_text(json.dumps(dict(version=1, stages=[stage])))
                with self.assertRaisesRegex(ValueError, error):
                    check(root)

            (root / 'manifest.json').write_text(json.dumps(dict(version=1, stages=[stage, stage])))
            with self.assertRaisesRegex(ValueError, 'duplicate ID'):
                check(root)
