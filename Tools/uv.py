"""Compact UV bindings without resampling or rewriting vertex data."""
import json
import shutil
import struct


def slots(value):
    if isinstance(value, list):
        for child in value:
            yield from slots(child)
    elif isinstance(value, dict):
        for key, child in value.items():
            if key.endswith('Texture') and isinstance(child, dict) and 'index' in child:
                transform = child.get('extensions', {}).get('KHR_texture_transform', {})
                yield transform if 'texCoord' in transform else child
            else:
                yield from slots(child)


def compact(doc):
    bindings = []
    for material in doc.get('materials', []):
        refs = list(slots(material))
        channels = sorted({slot.get('texCoord', 0) for slot in refs})
        if len(channels) > 2 or any(i < 0 for i in channels):
            raise ValueError(f'Unsupported UV channels {channels}')
        for ref in refs:
            ref['texCoord'] = channels.index(ref.get('texCoord', 0))
        bindings.append(channels)
    for mesh in doc['meshes']:
        for primitive in mesh['primitives']:
            if 'material' not in primitive:
                continue
            channels = bindings[primitive['material']]
            attrs = primitive['attributes']
            old = {key: attrs.pop(key) for key in list(attrs) if key.startswith('TEXCOORD_')}
            for dest, src in enumerate(channels):
                attrs[f'TEXCOORD_{dest}'] = old[f'TEXCOORD_{src}']


def rewrite(path, doc, original_length):
    compact(doc)
    chunk = json.dumps(doc, separators=(',', ':'), allow_nan=False).encode()
    chunk += b' ' * (-len(chunk) % 4)
    size = path.stat().st_size + len(chunk) - original_length
    temp = path.with_suffix('.partial')
    with path.open('rb') as source, temp.open('xb') as dest:
        dest.write(struct.pack('<4sIII4s', b'glTF', 2, size, len(chunk), b'JSON'))
        dest.write(chunk)
        source.seek(20 + original_length)
        shutil.copyfileobj(source, dest)
    temp.replace(path)
