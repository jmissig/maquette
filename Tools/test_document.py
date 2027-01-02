"""Archive regression checks using synthetic assets only."""
import hashlib
import json
from pathlib import Path
import struct
import tempfile
import unittest
import zipfile
from document import validate, write
from verify_conversion import compare


class Documents(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.file = self.root/'Test.maquette'
        self.descriptor = dict(asset={'version':'2.0'}, buffers=[dict(byteLength=12)],
                               bufferViews=[dict(buffer=0, byteLength=12)],
                               accessors=[dict(min=[0]*3,max=[0]*3,bufferView=0,count=1,
                                               componentType=5126,type='VEC3')],
                               scenes=[dict(nodes=[0])], nodes=[dict(mesh=0)],
                               meshes=[dict(primitives=[dict(attributes={'POSITION':0},mode=0)])])
        self.opening = dict(width=4,height=3,cameraToWorld=[[int(i==j) for j in range(4)] for i in range(4)])
        self.item = dict(id='shared', role='structure', meshNodes=1, requires=[], bounds=[[0]*3,[0]*3])
        self.model = dict(documentID='37a26e03-7385-4a26-ab28-8418ac57b44b',
                          frame=dict(north=0, frontYaw=0,origin=[0]*3),
                          opening=self.opening,geometry=[self.item])

    def emit(self, bad=False):
        doc = json.dumps(self.descriptor).encode()
        doc += b' ' * (-len(doc)%4)
        glb = struct.pack('<4sIII4s',b'glTF',2,40+len(doc),len(doc),b'JSON') + doc
        glb += struct.pack('<I4s',12,b'BIN\0') + bytes(12)
        digest = hashlib.sha256(glb).hexdigest()
        self.item['sha256'] = digest
        model = json.dumps(self.model).encode()
        index = {k:self.model[k] for k in ('opening','frame','documentID')}
        inventory = {name:dict(bytes=len(data),sha256=hashlib.sha256(data).hexdigest())
                     for name,data in [('model.json',model),('geometry/shared.glb',glb)]}
        index.update(version=2,title='Test',resources=inventory,revision=inventory['model.json']['sha256'])
        with zipfile.ZipFile(self.file,'w',zipfile.ZIP_DEFLATED) as z:
            z.writestr('geometry/shared.glb',glb[:-1]+b'x' if bad else glb)
            z.writestr('model.json',model)
            z.writestr('manifest.json',json.dumps(index))
        (self.root/'shared.glb').write_bytes(glb)
        stage = dict(id='shared',file='shared.glb',meshNodes=1,sha256=digest)
        (self.root/'manifest.json').write_text(json.dumps(dict(version=1,opening=self.opening,stages=[stage])))

    def test_conversion(self):
        self.emit()
        output = self.root/'Converted.maquette'
        write(self.root, output, self.model['documentID'], 'Fixture')
        compare(self.root, output)

    def test_bad_digest(self):
        self.emit(bad=True)
        with self.assertRaises(ValueError):
            validate(self.file)

    def test_invalid_bindings(self):
        for change in [dict(requires=['shared']),dict(bounds=[[1]*3,[2]*3]),
                       dict(floors=['floor']),dict(meshNodes=3)]:
            with self.subTest(change=change):
                before = self.item.copy()
                self.item.update(change)
                self.emit()
                with self.assertRaises(ValueError):
                    validate(self.file)
                self.item.clear()
                self.item.update(before)

    def test_extra_entry(self):
        self.emit()
        with zipfile.ZipFile(self.file,'a') as z:
            z.writestr('../unexpected',b'x')
        with self.assertRaises(ValueError):
            validate(self.file)
