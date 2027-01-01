"""Run Camera+ checks in fresh Lua states, without starting the game."""
import argparse
import csv
from hashlib import sha256
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

from source import assemble, check, HERE, ROOT, read
from camera_coverage import Coverage, describe

sys.path.insert(0,str(HERE/'tests'))
import survey53
import wheel_cases


def release_checks(repak):
    import package
    import release
    tool = repak.resolve()
    check(sha256(tool.read_bytes()).hexdigest()==package.REPAK,'Use repak 0.2.3')
    raw = package.safe(package.INPUT).read_bytes()
    check(sha256(raw).hexdigest()==package.SEED,'Use the original v6.19.0 ZIP')
    with TemporaryDirectory(dir=package.safe(package.BUILD)) as folder:
        pak = package.safe(Path(folder)/'base.pak')
        pak.write_bytes(package.unpack(raw)[package.PAK])
        code = subprocess.check_output([tool,'get',pak,package.NAV],timeout=30)
    # Keep the release driver and test the working copy of the player code.
    header, separator, _ = code.partition(b'do\nlocal function bodyPart(label)\n')
    check(separator and len(header)==84173,'Unknown release entry point')
    release.verify(header+read(ROOT/'aurora/CameraPlus.lua').encode())


def recorded(path, code):
    data = Coverage()
    with path.open(encoding='utf-8-sig',newline='') as stream:
        reader = csv.DictReader(stream)
        check({'tick','game_s','session_s','state','first','room','wheel','sensitivity','arm'} <= set(reader.fieldnames or []),
              'Missing camera fields')
        for row in reader:
            data.sample(row)
    print(describe(data.finish()))
    trials = list(data.replays())[:12]
    if trials:
        print(wheel_cases.exercise(code,None,'53',recorded=trials))
    else:
        print('No steady outdoor rolls matched. Keep any partial trace locally.')


def smoke():
    # Keep the sample completely synthetic, including the F6 lens origin.
    data = Coverage()
    for i in range(24):
        row = dict(tick=i+1,game_s=i*.05,session_s=i*.05,phase='idle',room='outdoor',
                   first='0',state='foot',sensitivity='2',wheel=-3 if i==0 else 0,arm=1000-min(i,4)*30)
        if i>=20:
            row.update(state='paused',photo_dx=0,photo_dy=0,photo_dz=(i-20)*35)
        data.sample(row)
    result = data.finish()
    check(result['seen']==['scroll in','F6 lens motion'] and result['photo'][0]['high']==105,'Coverage regression')
    roll, = data.replays()
    check(roll[1:4]==(2,1000,880),'Unexpected replay endpoints')


def run(args):
    check(__debug__,'Run Python with assertions enabled')
    if args.release:
        release_checks(args.release)
        return
    code = assemble()
    if args.match:
        cases = {k:v for k,v in survey53.scenarios().items() if args.match.casefold() in k.casefold()}
        check(cases,'No matching Survey 53 cases')
        for name in cases:
            print(name)
        survey53.suite.run(code,None,edition='53',extra=cases,only_extra=True)
        return
    if args.full:
        survey53.prior.verify(code,None,'53',survey53.scenarios())
    smoke()
    results = wheel_cases.verify_motion(code,None)
    print('Synthetic wheel tests passed. Largest single step %.2f units.' % max(x[0] for x in results.values()))
    if args.trace:
        recorded(args.trace,code)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    mode=parser.add_mutually_exclusive_group()
    mode.add_argument('--full',action='store_true',help='Run all Survey 53 suites')
    mode.add_argument('--match',help='Run matching Survey 53 gameplay cases only')
    mode.add_argument('--release',type=Path,metavar='REPAK',help='Test aurora/CameraPlus.lua with the published driver')
    mode.add_argument('--trace',type=Path,metavar='CSV',help='Review an optional local trace after the quick tests')
    run(parser.parse_args())
