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
CENTERED = OUT / 'SilverPalace-CensorRemover-Centered-Unlocked-Angles-Aurora-v0.3.3.zip'
VERSION = '6.17.0'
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


def build(repak, check_only):
    check(HERE == ROOT / 'aurora' and (ROOT / '.git').exists(), 'Use a source checkout')
    check(sha256(repak.read_bytes()).hexdigest() ==
          'fcd538e5994b9bb833622d425ae346f4e0692f02d4b0025114a559f9b6286022', 'Unknown repak')
    safe(OUT)
    source = safe(CENTERED).read_bytes()
    check(sha256(source).hexdigest() ==
          '00a1f4f7576d0c84da5bf97408533c728d073315e6c657f262b46fca6110e1e3', 'Unknown base ZIP')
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
        check(payloads[NAV].endswith(b'\nreturn Nav\n'), 'Unexpected module return')
        module = (HERE / 'CameraPlus.lua').read_text(encoding='utf-8').encode()
        payloads[NAV] = payloads[NAV].removesuffix(b'return Nav\n') + module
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
            PAK: packed.read_bytes(), TOC: camera[TOC], CAS: camera[CAS],
            'mod.json': (json.dumps(meta, indent=2) + '\n').encode(),
            'README.md': (ROOT / 'README.md').read_text(encoding='utf-8').encode(),
            'LICENSE.txt': original['LICENSE.txt'],
            'LICENSE-Murasaki.txt': original['LICENSE-Murasaki.txt'],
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
            check(all(x in got[NAV] for x in (b'V6.17.0', b'EXPERIMENTAL', b'"Show body"',
                  b'frozen close=retained', b'Censor Remover Aurora 0.3.3')) and
                  all(x not in got[NAV] for x in (b'"TOOLS"', b'SURVEY ', b'markedUntil')),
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
