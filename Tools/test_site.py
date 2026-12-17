import hashlib
import tempfile
import unittest
from pathlib import Path

from unittest.mock import patch

from check import check_objects
from site_visibility import apply_rules, bounds, outside
from assemble_site import active, pack, plant_metadata, resource, unpack


class SiteTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.folder = Path(self.temp.name)
        self.image = b'embedded test bytes'
        self.uri = 'tex-' + hashlib.sha256(self.image).hexdigest() + '.png'
        (self.folder / self.uri).write_bytes(self.image)
        self.doc = dict(
            scenes=[dict(nodes=[0, 1, 2, 3])],
            nodes=[dict(name='oak', mesh=0, extras=dict(gradeVisibility='both')),
                   dict(name='copy', mesh=0, translation=[1, 2, 3], extras=dict(gradeVisibility='full')),
                   dict(name='alternate', mesh=1, extras=dict(gradeVisibility='shallow')),
                   dict(name='room', mesh=1, extras=dict(skin68='rooms')),
                   dict(name='inactive', mesh=1)],
            meshes=[dict(primitives=[dict(attributes=dict(POSITION=0, TEXCOORD_0=1), material=0)]), {}],
            materials=[dict(pbrMetallicRoughness=dict(baseColorTexture=dict(index=0, texCoord=-1)))],
            textures=[dict(source=0)], images=[dict(mimeType='image/png', uri=self.uri)],
            accessors=[dict(bufferView=0), dict(bufferView=0)],
            bufferViews=[dict(buffer=0, byteLength=4)])

    def test_site_visibility(self):
        ground = dict(id='ground', objects=[dict(node=0, visibleOn=['entry'])])
        check_objects(ground, [{'mesh': 1}], {'entry'}, set())
        for bad in [dict(id='shared'), dict(objects=[dict(node=0, visibleOn=[])]),
                    dict(objects=[dict(node=0, visibleOn=['entry'], layers=['tree'])])]:
            with self.assertRaises(ValueError):
                check_objects(dict(ground, **bad), [{'mesh': 1}], {'entry'}, set())

    def test_transformed_bounds(self):
        doc = dict(meshes=[dict(primitives=[dict(attributes=dict(POSITION=0))])],
                   accessors=[dict(min=[-1, 0, -2], max=[1, 1, 2])])
        trs = dict(mesh=0, scale=[-2, 1, 3], translation=[10, 0, -5])
        matrix = dict(mesh=0, matrix=[-2,0,0,0, 0,1,0,0, 0,0,3,0, 10,0,-5,1])
        expected = ((8, -11), (12, 1), (10, -5))
        self.assertEqual(bounds(doc, trs), expected)
        self.assertEqual(bounds(doc, matrix), expected)
        # A tree overhangs the rim, but a road with the same bounds does not fit.
        rim = ((10, -5), (5, 5))
        self.assertFalse(outside(((13, -5), (16, -4), (14, -5)), rim, True))
        self.assertTrue(outside(((13, -5), (16, -4), (14, -5)), rim, False))
        self.assertTrue(outside(((18, -5), (20, -4), (10, -5)), rim, True))
        with self.assertRaises(ValueError):
            bounds(doc, dict(trs, children=[1]))

    def test_recipe_merge(self):
        leaves = dict(node=1, id='oak', seasons=['summer'])
        override = dict(node=2, id='bench', visibleOn=['entry'])
        plants = dict(id='plants', file='plants.glb', objects=[leaves, override])
        manifest = dict(floors=[dict(id='top'), dict(id='entry')],
                        stages=[plants, dict(id='rim', file='rim.glb'), dict(id='surround')])
        rim = ((8, -7), (12, -3), (10, -5))
        far = ((0, 0), (1, 1), (0, 0))
        recipe = dict(version=1, stages=dict(plants=dict(outsideRim=['top']),
                                             surround=dict(visibleOn=['top'])))
        with patch('site_visibility.placements', side_effect=[{0: rim}, {0: rim, 1: far, 2: far, 3: far}]):
            apply_rules(self.folder, manifest, recipe)
        self.assertEqual(plants['objects'], [dict(node=1, id='oak', seasons=['summer'], visibleOn=['top']),
                                             override, dict(node=3, visibleOn=['top'])])
        self.assertEqual(override['visibleOn'], ['entry'])
        self.assertEqual(manifest['stages'][-1]['visibleOn'], ['top'])
        for rule in [dict(visibleOn=['missing']), dict(visibleOn=['entry', 'entry']),
                     dict(visibleOn=[]), dict(visibleOn='top'), dict(misspelled=['entry'])]:
            with self.assertRaises(ValueError):
                apply_rules(self.folder, manifest, dict(version=1, stages=dict(plants=rule)))

    def test_leaves(self):
        nodes = active(self.doc)
        nodes[1]['extras'].update(seasonVisibility='leafOn', treePlacement='tree-a')
        self.assertEqual(plant_metadata(nodes), [dict(node=1, id='foliage:tree-a', seasons=['summer'])])
        del nodes[1]['extras']['treePlacement']
        with self.assertRaises(ValueError):
            plant_metadata(nodes)

    def test_selection_and_references(self):
        nodes = active(self.doc)
        self.assertEqual([n['name'] for n in nodes], ['oak', 'copy'])
        doc, data = unpack(pack(self.doc, b'abcd', nodes, self.folder))
        self.assertEqual([n['mesh'] for n in doc['nodes']], [0, 0])
        self.assertEqual(doc['nodes'][1]['translation'], [1, 2, 3])
        self.assertEqual(len(doc['meshes']), 1)
        self.assertNotIn('extras', doc['nodes'][0])
        self.assertNotIn('uri', doc['images'][0])
        self.assertEqual(doc['materials'][0]['pbrMetallicRoughness']['baseColorTexture']['texCoord'], 0)
        view = doc['bufferViews'][doc['images'][0]['bufferView']]
        start = view['byteOffset']
        self.assertEqual(bytes(data[start:start+view['byteLength']]), self.image)
        with self.assertRaises(ValueError):
            active(self.doc, ['inactive'])

    def test_local_geometry_has_its_own_indices(self):
        extra = dict(meshes=[dict(primitives=[dict(attributes=dict(POSITION=0))])],
                     accessors=[dict(bufferView=0)], bufferViews=[dict(buffer=0, byteLength=4)])
        doc, data = unpack(pack(self.doc, b'abcd', active(self.doc), self.folder,
                                (extra, b'efgh', [dict(mesh=0)])))
        self.assertEqual([n['mesh'] for n in doc['nodes']], [0, 0, 1])
        i = doc['meshes'][1]['primitives'][0]['attributes']['POSITION']
        view = doc['bufferViews'][doc['accessors'][i]['bufferView']]
        self.assertEqual(bytes(data[view['byteOffset']:][:4]), b'efgh')

    def test_fail_closed(self):
        with self.assertRaises(ValueError):
            resource(self.folder, '../' + self.uri, 'tex', ('.png',))
        with self.assertRaisesRegex(ValueError, 'ambiguous'):
            self.doc['meshes'][0]['primitives'][0]['attributes']['TEXCOORD_1'] = 1
            pack(self.doc, b'abcd', active(self.doc), self.folder)
        (self.folder / self.uri).write_bytes(b'changed')
        with self.assertRaisesRegex(ValueError, 'hash mismatch'):
            pack(self.doc, b'abcd', active(self.doc), self.folder)
        self.doc['nodes'][0]['children'] = [2]
        with self.assertRaisesRegex(ValueError, 'flat static'):
            active(self.doc)
