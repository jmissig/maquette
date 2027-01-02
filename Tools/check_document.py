"""Exercise late failure in the Debug Mac viewer using the synthetic recipe export."""
import argparse
from pathlib import Path
import subprocess
import tempfile
import zipfile

def check(app, fixture):
    with tempfile.TemporaryDirectory() as temp:
        directory = Path(temp)
        broken = directory/'Damaged.maquette'
        with zipfile.ZipFile(fixture) as src, zipfile.ZipFile(broken,'x',zipfile.ZIP_DEFLATED) as dst:
            names = set(src.namelist())
            if not {'geometry/ground.glb', 'geometry/shared.glb'} <= names:
                raise ValueError('Use the synthetic fixture-recipe export')
            for name in src.namelist():
                data = src.read(name)
                if name == 'geometry/shared.glb':
                    data = data[:-1]+bytes([data[-1]^1])
                dst.writestr(name,data)
        for model, success in ((fixture, True),(broken, False)):
            frame = directory/('complete.png' if success else 'rejected.png')
            result = subprocess.run([str(app),'--render-stages',str(model),str(frame)],
                                    capture_output=True, text=True, timeout=90)
            log = result.stdout + result.stderr
            first = frame.with_suffix('.first.png')
            if not first.is_file() or result.returncode != (0 if success else 1) or success != frame.is_file():
                raise RuntimeError(log)
            if not success and 'geometry/shared.glb changed or is incomplete. Reopen the model.' not in log:
                raise RuntimeError('Failure did not identify the damaged entry: '+log)
        print('Verified early display, full render and late checksum rejection.')


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('app',type=Path)
    parser.add_argument('fixture',type=Path)
    args = parser.parse_args()
    check(args.app,args.fixture)
