"""Synthetic continuous rolls and reversals. No recording or game is needed."""
from unittest.mock import patch
from math import isfinite
from itertools import accumulate
import survey52 as fixtures
from engine import require


def programs():
    # Irregular intervals and multi-notch batches with a known endpoint.
    for name,start,end,sign in (('Street in',1000,480,-1),('Street out',480,1000,1)):
        times = (.028,.045,.031,.019,.042,.030,.037,.026)
        ticks = {0:1,2:2,5:1,10:1,12:1,18:2,21:1,23:1,28:1,32:2}
        yield name,2,start,end,[(times[i%8],sign*ticks.get(i,0)) for i in range(33)]
    # Use known destinations, independent of CameraZoom's implementation.
    for mode, label in enumerate(('Game', 'Fine', 'Normal', 'Fast')):
        for fps in (24, 30, 60, 120, 144, 240):
            delta = [(1/fps, -int(i in {round(j*fps*.07) for j in range(8)}))
                     for i in range(round(fps*.5)+1)]
            yield f'{label} {fps}Hz', mode, 1000, (172.8,840,680,360)[mode], delta
        # A steady 240 fps run never crosses the old four millisecond gate.
        # Slightly uneven intervals around the same rate used to skip ticks.
        yield f'{label} varying', mode, 1000, (172.8,840,680,360)[mode], [
            (.0036 if i%2 else .00475, -int(i%17==0)) for i in range(120)]
        for sign in (-1, 1):
            # Big batches with a 160 ms hitch, followed by pressure at the stop.
            start = 1000 if sign < 0 else 80
            sequence = [(.016,sign*6),(.025,sign*5),(.16,0),(.016,sign*4),(.05,sign*6),
                        (.032,sign*5),(.027,sign*9),(.016,sign*8),(.023,sign*10),(.019,sign*6)]
            yield f'{label} burst {sign:+}', mode, start, 80 if sign<0 else 1000, sequence
        yield f'{label} reverse', mode, 1000, (950,980,960,920)[mode], [
            (1/60, {0:-1,4:-1,9:-1,14:1,17:1}.get(i,0)) for i in range(18)]


def exercise(code, base, edition, *, recorded=None):
    rig = fixtures.scenarios()['uneven Normal roll stays monotone with low speed variation']
    rig, sep, _ = rig.partition('optData="CP1 Home 2";baseline(200')
    require(sep, 'Missing camera fixture')
    records, scripts, checks = {}, {}, {}
    for name, level, start, end, events in (programs() if recorded is None else recorded):
        require(name.replace(' ','').replace('+','').replace('-','').isalnum(), 'Unexpected replay name')
        require(type(level) is int and level in range(4) and type(start) is int and 80<=start<=1000, 'Invalid start')
        events = list(events)
        require(events and len(events)<=2400 and all(0<dt<1 and type(k) is int and abs(k)<=12 for dt,k in events),
                'Unexpected wheel input')
        tail = events[-1][0] if name.endswith('Hz') else 1/240 if name.endswith('varying') else 1/60
        events += [(tail, 0)] * round(2.2/tail)
        times = list(accumulate((dt for dt, _ in events), initial=0))
        last = max(i+1 for i,event in enumerate(events) if event[1])
        checks[name] = start, end, times, last
        records[name] = []
        steps = ','.join('{%.9f,%d}' % pair for pair in events)
        scripts[name] = rig + f"""
            optData="CP2 Home {level} None 1";zoomData="CZ1 {start*100} 30000"
            baseline(800,90);run(220)
            local function measure() sample_lens("{name}",bone.SpringArmLength,angle) end
            measure()
            for _,e in ipairs({{{steps}}}) do
                axis=-e[2];mod.OnCoreTick(obj,e[1]);measure()
            end
            axis=0;finish();clean();assert(releases==corrections)
        """
    make = fixtures.suite.angles.stable.new_state

    def observe(*args):
        state = make(*args)
        state.globals()[b'sample_lens'] = lambda name, length, fov: records[name.decode()].append((length,fov))
        return state

    with patch.object(fixtures.suite.angles.stable,'new_state',observe):
        fixtures.suite.run(code, base, edition=edition, extra=scripts, only_extra=True)
    results = {}
    for name, (start, end, times, last) in checks.items():
        data = records[name]
        y = [arm for arm, _ in data]
        require(len(y)==len(times) and all(79.99<=v<=1000.01 and isfinite(f) and 59.99<=f<=90.01
                                          for v,f in data), name+' invalid arm or FOV')
        require(abs(y[0]-start)<.01 and abs(y[-1]-end)<.01,
                f'{name} expected {start} to {end}, observed {y[0]} to {y[-1]}')
        changes = [b-a for a,b in zip(y,y[1:])]
        if name.endswith('reverse'):
            low = y.index(min(y))
            require(all(d<=.001 for d in changes[:low]) and all(d>=-.001 for d in changes[low:]),
                    name+' oscillation')
        else:
            require(all(d*(end-start)>=-.001 for d in changes), name+' reversed')
        settled = max(i+1 for i,v in enumerate(y) if abs(v-end)>.1)
        require(times[settled]-times[last] < 1.65, name+' excessive settling time')
        holds = sum(abs(d)<.00001 for d in changes[25:100]) if name.endswith('varying') else 0
        results[name] = (max(map(abs,changes)), max(0,times[settled]-times[last]), holds)
    return results


def verify_motion(code, base):
    results = exercise(code, base, '53')
    for name, (step, lag, holds) in results.items():
        require(step<=51.001 and holds==0 and lag<.65, f'{name} motion regression {results[name]}')
    for name in ('Street in','Street out'):
        require(results[name][0]<26 and results[name][1]<.41, name+' uneven scroll regression')
    return results
