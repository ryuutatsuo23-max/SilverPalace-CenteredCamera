"""Survey 53. Expand the native third-person F6 controls for an Aurora development build."""
from collections import Counter
from hashlib import sha256
import struct
from aurora.camera_presets import Asset, STEM, chunks

CAS, TOC = STEM + '.ucas', STEM + '.utoc'
SOURCE = ('6781c0c559ee4003305fd1bd12c6cdebe8c25b3b0697acf53245a03348fa8b6b',
          'b2bbfd3284b287d3db270e7fb38e26740771e5da2afb63ea662820c1e91d4936')
MOVE, PHOTO = 'EP_PHOTO_MOVE', 'EP_PHOTO_STATE'
TRAVEL = (6000, 4800)
PITCH = 89.9


def check(ok, message):
    if not ok:
        raise ValueError(message)


def fields(toc, cas):
    """Match only the explicit photo records, including the shared system fallback."""
    kinds = Counter()
    for i, pos, size in chunks(toc, cas):
        if b'EP_PHOTO_MOVE' not in cas[pos:pos+size]:
            continue
        a = Asset(cas, pos, size)
        states = a.states((MOVE, PHOTO))
        name = a.label.removeprefix('DA_EntryPointConfig_')
        system = name == 'System'
        mount = name in ('VehicleHorse', 'VehicleRaceHorse')
        kinds['system' if system else 'mount' if mount else 'foot'] += 1
        for axis, native, target in zip('YZ', (600, 300), TRAVEL):
            extent = native * (2 if system else 1)
            yield i, name, states[MOVE]['SocketOffset' + axis + 'Range'], 'dd', (-extent, extent), (-target, target)
        state = states[PHOTO]
        zoom = a.fields(state['ZoomCfg'])
        # Leave the slider midpoint, sensitivity, per-character pivot and collision intact.
        near, far = (150, 800) if mount else (50, 1500) if system else (100, 500)
        for tag, old, new in ((zoom['CloseCamera'], near, 50 if mount else 25),
                              (zoom['MidCamera'], 400 if mount else 300, None),
                              (state['DefaultCamera'], far, 3000)):
            shot = a.fields(tag)
            if new is not None:
                yield i, name, shot['SpringLength'], 'f', (old,), (new,)
            else:
                check(cas[shot['SpringLength'].span()] == struct.pack('<f', old), 'Unexpected F6 middle')
            yield i, name, shot['PitchLimit'], 'dd', (-89, 89), (-PITCH, PITCH)
    check(kinds == {'system': 1, 'mount': 2, 'foot': 22}, f'Unexpected F6 profiles {kinds}')


def validate(source, output):
    """Parse the actual result and reverse every approved field and digest to prove isolation."""
    original, index = source[CAS], source[TOC]
    check(tuple(sha256(x).hexdigest() for x in (original, index)) == SOURCE, 'Unknown base pair')
    copy, toc = bytearray(output[CAS]), bytearray(output[TOC])
    entries = list(fields(toc, copy))
    check(len(entries) == 175, 'Missing F6 fields')
    for i, name, tag, fmt, old, new in entries:
        check(copy[tag.span()] == struct.pack('<'+fmt, *new), f'Bad {name} {tag.name}')
        copy[tag.span()] = struct.pack('<'+fmt, *old)
        start = len(toc) - (31-i)*33
        toc[start:start+20] = index[start:start+20]
    check(copy == original and toc == index, 'Unexpected changes outside F6 or its chunk hashes')
    return len(entries)


def expand(source):
    check(tuple(sha256(source[k]).hexdigest() for k in (CAS, TOC)) == SOURCE, 'Unknown base pair')
    data, toc = bytearray(source[CAS]), bytearray(source[TOC])
    for _, name, tag, fmt, old, new in list(fields(toc, data)):
        expected = 'FloatProperty' if fmt == 'f' else 'StructProperty'
        check(tag.types[0] == expected and data[tag.span()] == struct.pack('<'+fmt, *old),
              f'Changed {name} {tag.name}')
        data[tag.span()] = struct.pack('<'+fmt, *new)
    list(chunks(toc, data, refresh=True))
    result = {CAS: bytes(data), TOC: bytes(toc)}
    validate(source, result)
    return result
