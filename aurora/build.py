"""Build the Aurora archive from published inputs and verify the resulting package."""
from argparse import ArgumentParser
from hashlib import sha256
from io import BytesIO
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED

from lupa.lua54 import LuaRuntime

from camera_presets import CAS, STEM, TOC, check, presets

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
OUT = ROOT / 'build'
CENTERED = OUT / 'SilverPalace-CensorRemover-Centered-Unlocked-Angles-Aurora-v0.3.4.zip'
VERSION = '6.19.0'
ZIP = OUT / f'SilverPalace-CameraPlus-Aurora-v{VERSION}.zip'
PAK = STEM + '.pak'
MOUNT = 'SilverPalace/Content/ScriptBytecode/PC/'
NAV = MOUNT + 's_CSM_N_Navigation.luac'
BASE = MOUNT + 'DragoHorse_CensorNav_v2.luac'
MARKER = 'SilverPalace/Content/Bureau/CameraUnlock.txt'


def safe(path):
    check(path.resolve() == path and path.is_relative_to(OUT) and not path.is_symlink(),
          'Unexpected build path')
    return path


def with_camera(driver, camera):
    # The measured lens distance includes the pivot and can exceed the
    # spring arm at extended zoom. Keep the original cap in other modes.
    check(driver.endswith(b'\nreturn Nav\n'), 'Unexpected module return')
    # Use the same dither lifecycle with Camera+'s integrated seat detection.
    begin, end = b'-- BEGIN STANDALONE SEAT', b'-- END STANDALONE SEAT\n'
    check(driver.count(begin) == driver.count(end) == 1, 'Unexpected seat driver')
    driver = driver[:driver.index(begin)] + b'local seatGate, seatSolid\n' + driver.split(end)[1]
    source = driver.removesuffix(b'return Nav\n')
    origin = b'local origin = {}'
    limit = b'        if distance2(center, eye) > 1000^2 then return end'
    check(source.count(origin) == source.count(limit) == 1, 'Unexpected visibility driver')
    source = source.replace(origin, b'local explorationControls\n' + origin)
    return source.replace(limit, b"""        -- Extended zoom caps the arm at 1000. The pivot, pitch and user
        -- offsets can put the actual lens farther away (1016.8 at the fountain).
        -- Only extend the exploration check. Keep the same NPC selection,
        -- photo ownership checks and query budget.
        local span = distance2(center, eye)
        if not (span <= 1000^2) then
            if not (span <= 1200^2) or (profile ~= "foot" and profile ~= "mount") then return end
            -- The visibility tick can precede the panel's first preference load.
            explorationControls.load()
            if not explorationControls.extended then return end
        end""") + camera


def build(repak, check_only):
    check(HERE == ROOT / 'aurora' and (ROOT / '.git').exists(), 'Use a source checkout')
    check(sha256(repak.read_bytes()).hexdigest() ==
          'fcd538e5994b9bb833622d425ae346f4e0692f02d4b0025114a559f9b6286022', 'Unknown repak')
    safe(OUT)
    source = safe(CENTERED).read_bytes()
    check(sha256(source).hexdigest() ==
          'efa6cbfcdf06e38559bd73b33178c13d207be5a019febdc82e93afc6b06054e1', 'Unknown base ZIP')
    with ZipFile(BytesIO(source)) as archive:
        original = {k: archive.read(k) for k in archive.namelist()}
    camera = presets(original)

    def cli(*args):
        return subprocess.check_output([repak, *args], cwd=HERE, timeout=30)

    def modules(path):
        names = [NAV, BASE, MARKER]
        check(sorted(cli('list', path).decode().splitlines()) == sorted(names), 'Unexpected PAK entries')
        return {k: cli('get', path, k) for k in names}

    with TemporaryDirectory(dir=OUT, prefix='camera-') as folder:
        work = safe(Path(folder))
        pak = safe(work / 'original.pak')
        pak.write_bytes(original[PAK])
        payloads = modules(pak)
        module = (HERE / 'CameraPlus.lua').read_text(encoding='utf-8').encode()
        payloads[NAV] = with_camera(payloads[NAV], module)
        stage = safe(work / 'source')
        for key, data in payloads.items():
            dest = safe(stage / key)
            dest.parent.mkdir(parents=True, exist_ok=True)
            dest.write_bytes(data)
        packed = safe(work / 'public.pak')
        cli('pack', '--version', 'V11', '--mount-point', '../../../', stage, packed)
        meta = dict(Name='Camera+', Version=VERSION,
                    Author='DragoHorse + Murasaki (camera configs and navigation)')
        files = {
            TOC: camera[TOC], CAS: camera[CAS],
            'LICENSE.txt': original['LICENSE.txt'],
            'LICENSE-Murasaki.txt': original['LICENSE-Murasaki.txt'],
            PAK: packed.read_bytes(),
            'mod.json': (json.dumps(meta, indent=2) + '\n').encode(),
            'README.md': (HERE / 'GUIDE.md').read_text(encoding='utf-8').encode(),
        }
        buf = BytesIO()
        with ZipFile(buf, 'w') as archive:
            for name, data in files.items():
                archive.writestr(ZipInfo(name), data, compress_type=ZIP_DEFLATED)
        result = buf.getvalue()
        with ZipFile(BytesIO(result)) as archive:
            check(archive.testzip() is None and archive.namelist() == list(files) and
                  all(archive.read(k) == v for k, v in files.items()), 'ZIP verification failed')
            verify = safe(work / 'readback.pak')
            verify.write_bytes(archive.read(PAK))
            got = modules(verify)
            check(got == payloads, 'Packaged scripts changed')
            LuaRuntime(encoding=None).compile(got[NAV])
            check(all(x in got[NAV] for x in (b'V6.19.0', b'EXPERIMENTAL', b'"Show body"',
                  b'"Indoor zoom"', b'"Seat framing"', b'"Seat height"', b'"Seat side"',
                  b'bEnableRotLagOverride=false', b'"Camera height"', b'"Shoulder offset"', b'"Shoulder key"', b'"Extended zoom"',
                  b'frozen close=retained', b'Censor Remover Aurora 0.3.4')) and
                  all(x not in got[NAV] for x in (b'"TOOLS"', b'SURVEY ', b'markedUntil', b'CameraTrace', b'Face view',
                  b'Keep small props', b'api.lab', b'CameraPlusMarker', b'Detailed trace', b'api.props', b'STANDALONE SEAT')),
                  'Incorrect public interface')
    digest = sha256(result).hexdigest()
    outputs = {ZIP: result, ZIP.with_suffix('.zip.sha256'): f'{digest}  {ZIP.name}\n'.encode()}
    if not check_only:
        for path, data in outputs.items():
            check(not safe(path).exists() or path.read_bytes() == data, 'Output conflict ' + str(path))
        for path, data in outputs.items():
            if not path.exists():
                with path.open('xb') as new:
                    new.write(data)
            check(path.read_bytes() == data, 'Output failed verification')
    print(ZIP.name, digest)


if __name__ == '__main__':
    parser = ArgumentParser(description=__doc__)
    parser.add_argument('--repak', type=Path, required=True)
    parser.add_argument('--check', action='store_true', help='Verify without saving the ZIP')
    args = parser.parse_args()
    build(args.repak.resolve(), args.check)
