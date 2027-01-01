"""Build the experimental Aurora package locally. This never installs or launches anything."""
import argparse
from hashlib import sha256
from io import BytesIO
import json
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED

from source import assemble, check, HERE, ROOT, read

sys.path.insert(0, str(ROOT))
from photo_range import CAS, TOC, STEM, expand, validate

BUILD = ROOT / 'build'
INPUT = BUILD / 'SilverPalace-CameraPlus-Aurora-v6.19.0.zip'
OUTPUT = BUILD / 'CameraPlus-Survey53-dev.zip'
SEED = '21f92e47996344a4e86c2a9368749eb6917a3e0633658739f519ad0b04b63b7a'
REPAK = 'fcd538e5994b9bb833622d425ae346f4e0692f02d4b0025114a559f9b6286022'
PAK = STEM+'.pak'
NAV = 'SilverPalace/Content/ScriptBytecode/PC/s_CSM_N_Navigation.luac'
BASE = 'SilverPalace/Content/ScriptBytecode/PC/DragoHorse_CensorNav_v2.luac'
MARKER = 'SilverPalace/Content/Bureau/CameraUnlock.txt'
REFERENCE = {
    PAK: '20783fb81a086c8d0b4ecc3b0ee12e81daafbd2fb2e5ce789392f69b8eaa166f',
    CAS: '4c001732e019026386589fe54cc882ec4d298908092ab1e82314b0a19235937d',
    TOC: '3f015dd4593a619e8ae3f8c41c0708a4922e3d884a39e8d91e787d350ec6a626',
}


def safe(path):
    check(path.resolve()==path and path.is_relative_to(BUILD) and not path.is_symlink(),
          f'Unexpected build path {path}')
    return path


def unpack(raw):
    with ZipFile(BytesIO(raw)) as archive:
        check(len(archive.namelist()) == 7 and set(archive.namelist()) == {
            PAK, CAS, TOC, 'LICENSE.txt', 'LICENSE-Murasaki.txt', 'mod.json', 'README.md'},
            'Unexpected archive contents')
        return {key:archive.read(key) for key in archive.namelist()}


def build(repak, check_only, reference):
    check(sha256(repak.read_bytes()).hexdigest()==REPAK, 'Use the pinned repak 0.2.3 executable')
    seed = safe(INPUT).read_bytes()
    check(sha256(seed).hexdigest()==SEED, 'Expected the original Camera+ v6.19.0 release ZIP')
    original = unpack(seed)
    files = {**original, **expand(original)}

    def cli(*args):
        return subprocess.check_output([repak,*args], cwd=HERE, timeout=30)

    def contents(pak):
        keys = (NAV, BASE, MARKER)
        check(sorted(cli('list',pak).decode().splitlines())==sorted(keys), 'Unexpected PAK entries')
        return {key:cli('get',pak,key) for key in keys}

    with TemporaryDirectory(dir=safe(BUILD),prefix='survey53-') as name:
        work = safe(Path(name))
        src = safe(work/'original.pak')
        src.write_bytes(original[PAK])
        payloads = contents(src)
        check(sha256(payloads[BASE]).hexdigest()=='5a456a2396f5262ca320a1c83a9514d653e9693474a2ea5283d56ad2ef577691',
              'Unexpected navigation dependency')
        payloads[NAV] = assemble()
        stage = safe(work/'stage')
        for key,data in payloads.items():
            dest = safe(stage/key)
            dest.parent.mkdir(parents=True,exist_ok=True)
            dest.write_bytes(data)
        pak = safe(work/'candidate.pak')
        cli('pack','--version','V11','--mount-point','../../../',stage,pak)
        files[PAK] = pak.read_bytes()
        meta = json.loads(original['mod.json'])
        meta.update(Name='Camera+ Survey 53 (development)',Version='6.18.0-survey.53')
        files['mod.json'] = (json.dumps(meta,indent=2)+'\n').encode()
        files['README.md'] = read(HERE/'GUIDE.md').encode()
        output = BytesIO()
        with ZipFile(output,'w') as archive:
            for key,data in files.items():
                archive.writestr(ZipInfo(key),data,compress_type=ZIP_DEFLATED)
        raw = output.getvalue()
        checked = unpack(raw)
        check(checked==files, 'Archive readback mismatch')
        validate(original,checked)
        pak.write_bytes(checked[PAK])
        check(contents(pak)==payloads,'PAK readback mismatch')
        for key,digest in REFERENCE.items():
            actual = sha256(checked[key]).hexdigest()
            print(key, actual)
            if reference:
                check(actual==digest, 'Changed Survey 53 payload '+key)
    if not check_only:
        check(not safe(OUTPUT).exists() or OUTPUT.read_bytes()==raw, 'Move the previous development ZIP first')
        if not OUTPUT.exists():
            with OUTPUT.open('xb') as f:
                f.write(raw)
        check(OUTPUT.read_bytes()==raw, 'Write verification failed')
        print(OUTPUT.name,sha256(raw).hexdigest())


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--repak',required=True,type=Path)
    parser.add_argument('--check',action='store_true',help='Only build in a temporary directory')
    parser.add_argument('--reference',action='store_true',help='Require unmodified Survey 53 payloads')
    args = parser.parse_args()
    build(args.repak.resolve(),args.check,args.reference)
