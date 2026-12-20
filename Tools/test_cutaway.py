import json
import unittest
from pathlib import Path

from check import resolve_cutaway
from recipe import validate


class CutawayTests(unittest.TestCase):
    def setUp(self):
        self.plan = json.loads(Path(__file__).with_name('fixture-cutaway.json').read_text())
        self.rules = self.plan['cutaway']
        self.level = self.rules['levels'][0]
        self.wall = self.level['walls'][0]
        self.data = dict(floors=self.plan['floors'], stages=[
            dict(id='shared', objects=[dict(id='south-core', assembly='south'), dict(id='divider'), dict(id='beam')]),
            dict(id='interior', objects=[dict(id='south-lining', assembly='south'),
                                         dict(id='desk'), dict(id='screen'), dict(id='art')]),
            dict(id='plants', objects=[dict(id='oak')])])

    def compile(self):
        return resolve_cutaway(self.data, self.rules, authoring=True)

    def test_link_across_stages(self):
        validate(self.plan)
        compiled = self.compile()
        self.assertEqual(compiled['levels'][0]['walls'][0]['lower'], ['south-core', 'south-lining'])
        self.assertEqual(self.wall['lower'], [{'assembly': 'south'}])
        self.assertEqual(resolve_cutaway(self.data, compiled), compiled)
        with self.assertRaises(ValueError):
            resolve_cutaway(self.data, self.rules)

    def test_part_conflicts(self):
        for refs in [[], ['missing'], ['oak'], [{'assembly': 'lost'}], ['art', 'art'],
                     ['desk'], ['divider'], ['south-core'], [{'layer': 'all'}]]:
            with self.subTest(refs=refs), self.assertRaises(ValueError):
                self.wall['hide'] = refs
                self.compile()

    def test_split_level(self):
        room = self.level['rooms'][0]
        room['baseY'] = -0.5
        self.assertEqual(self.compile()['levels'][0]['rooms'][0]['baseY'], -0.5)
        for y in [True, 1.2, float('nan')]:
            room['baseY'] = y
            with self.assertRaises(ValueError):
                self.compile()

    def test_wrong_floor(self):
        self.data['stages'][0]['objects'][0]['visibleOn'] = ['roof']
        with self.assertRaisesRegex(ValueError, 'excluded'):
            self.compile()

    def test_geometry(self):
        for outline in [[[0, 0], [1, 1]], [[0, 0], [1, 0], [2, 0]], [[0, 0], [2, 0], [0, 0]],
                        [[0, 0], [5, 4], [0, 4], [3, 0]], [[0, 0], [1, 1], [0, float('nan')]]]:
            with self.subTest(outline=outline), self.assertRaises(ValueError):
                self.level['rooms'][0]['outline'] = outline
                self.compile()

    def test_invalid_fields(self):
        for target, changes in [
                (self.rules, [dict(version=True), dict(version=2), dict(levels=[]), dict(file='secret')]),
                (self.level, [dict(floor='roof'), dict(lowHeight=0), dict(lowHeight=1.4),
                              dict(baseY=True), dict(walls=[]), dict(rooms=self.level['rooms']*2)]),
                (self.wall, [dict(left='other'), dict(right='study'), dict(left=None),
                             dict(to=self.wall['from']), dict(to=[False, 1]), dict(priority=1)]),
                (self.level['groups'][0], [dict(rooms=['unknown']), dict(role='hidden'),
                                            dict(id='partition'), dict(parts=[])])]:
            for change in changes:
                saved = target.copy()
                with self.subTest(change=change), self.assertRaises(ValueError):
                    target.update(change)
                    self.compile()
                target.clear()
                target.update(saved)
        self.compile()

    def test_ground_replacement_cannot_override_rules(self):
        with self.assertRaisesRegex(ValueError, 'inherits'):
            validate(dict(version=1, camera='Opening', ground={'meshes': ['Terrain']},
                          cutaway=self.rules), reuse=True)
