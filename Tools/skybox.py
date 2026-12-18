"""Attach a true-bearing 360° panorama to a new copy of a Maquette package."""
import argparse
import json
import shutil
from pathlib import Path

from check import check, check_skybox, require, skybox_digest


def attach(source, image, destination, center, north=None):
    data = check(source)
    require(destination.suffix == '.maquette', 'expected a new .maquette path')
    require(image.is_file() and not image.is_symlink(), 'expected a regular panorama file')
    sky = dict(file='skybox.png', centerBearing=center)
    if north is not None:
        sky['north'] = north
    elif 'north' in data.get('skybox', {}):
        sky['north'] = data['skybox']['north']
    with image.open('rb') as f:
        sky['sha256'] = skybox_digest(f)
    data['skybox'] = sky
    check_skybox(data, image)
    destination.mkdir()
    for stage in data['stages']:
        shutil.copyfile(source / stage['file'], destination / stage['file'])
    shutil.copyfile(image, destination / sky['file'])
    (destination / 'manifest.json').write_text(json.dumps(data, indent=2, allow_nan=False) + '\n')
    check(destination)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source', type=Path)
    parser.add_argument('image', type=Path, help='2:1 equirectangular RGB PNG')
    parser.add_argument('destination', type=Path)
    parser.add_argument('--center-bearing', type=float, required=True, help='true bearing at image center, clockwise from north')
    parser.add_argument('--north', type=float, help='true bearing of model -Z; defaults to solar north or zero')
    args = parser.parse_args()
    attach(args.source, args.image, args.destination, args.center_bearing, args.north)
