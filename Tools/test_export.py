import json
import tempfile
import unittest
from pathlib import Path

from check import check
from ground import light_paint
from uv import compact


class ExportTests(unittest.TestCase):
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
