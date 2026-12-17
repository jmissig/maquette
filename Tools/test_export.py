import json
import tempfile
import unittest
from pathlib import Path

from check import check, check_floors, check_objects, check_solar, check_static
from ground import light_paint
from recipe import matching_frame, validate
from uv import compact


class ExportTests(unittest.TestCase):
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
