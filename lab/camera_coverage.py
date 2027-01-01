"""Find useful camera samples in natural play. Missing coverage is never a failure."""
from math import hypot, isfinite


def number(row, field):
    try:
        value = float(row.get(field, ''))
        return value if isfinite(value) else None
    except (ValueError, TypeError):
        return None


class Coverage:
    def __init__(self):
        self.previous = self.current = self.photo = None
        self.rolls, self.lenses = [], []
        self.gaps = 0

    def close_roll(self, complete=False):
        if self.current:
            c = self.current
            c['settled'] = bool(complete and c['quiet'] >= .10)
            self.rolls.append(c)
            self.current = None

    def sample(self, row):
        t = number(row,'game_s')
        stamp = number(row,'session_s')
        tick = number(row,'tick')
        prev = self.previous
        self.previous = row
        if None in (tick,t,stamp):
            self.previous = self.photo = None
            self.close_roll()
            return
        dt = t-number(prev,'game_s') if prev else 0
        if prev and (tick != number(prev,'tick')+1 or not 0<dt<=.12):
            self.gaps += 1
            prev = self.photo = None
            self.close_roll()
        xyz = [number(row,k) for k in ('photo_dx','photo_dy','photo_dz')]
        if None in xyz:
            self.photo = None
        else:
            x,y,z = xyz
            if self.photo is None:
                self.photo = dict(at=round(stamp,2),samples=0,low=z,high=z,horizontal=0)
                self.lenses.append(self.photo)
            p = self.photo
            p.update(samples=p['samples']+1,low=min(p['low'],z),high=max(p['high'],z),
                     horizontal=max(p['horizontal'],round(hypot(x,y),2)))
            for key in ('photo_pitch','photo_fov'):
                value = number(row,key)
                if value is not None:
                    low,high = p.get(key,(value,value))
                    p[key] = (min(low,value), max(high,value))
        # Count only third-person rolls. Never join separate sides of a menu,
        # missing block, first-person exit, seat, doorway or observed collision.
        y = number(row,'arm')
        mode = row.get('sensitivity')
        room = row.get('room')
        if (row.get('state')!='foot' or room not in ('outdoor','indoor') or row.get('first')!='0'
                or row.get('phase') not in ('idle','done') or row.get('seated')=='1'
                or row.get('collision')=='true' or row.get('door_progress')
                or mode not in ('0','1','2','3') or y is None
                or not 79.99<=y<=1000.01):
            self.close_roll()
            return
        if self.current and (room!=self.current['room'] or int(mode)!=self.current['mode']):
            self.close_roll()
        step = number(row,'wheel') or 0
        if step and (not step.is_integer() or abs(step)>12):
            self.close_roll()
            return
        if step and not self.current:
            self.current = dict(at=round(stamp,2),room=room,mode=int(mode),start=y,end=y,
                                inward=0,outward=0,turns=0,peak=0,peak_at=None,quiet=0,
                                direction=0,events=[],last=t)
        c = self.current
        if not c:
            return
        if step:
            if c['direction']*step < 0:
                c['turns'] += 1
            c['direction'] = step
            c['last'] = t
            c['outward' if step>0 else 'inward'] += int(abs(step))
        jump = round(abs(y-c['end']),3)
        if jump > c['peak']:
            c.update(peak=jump,peak_at=round(stamp,2))
        c['end'] = y
        c['quiet'] = round(c['quiet']+dt,6) if not step and jump<.01 else 0
        if len(c['events'])<=2400:
            c['events'].append((round(dt,6) if prev else 1/60,int(step)))
        if t-c['last'] >= .8:
            self.close_roll(True)

    def finish(self):
        self.close_roll()
        rolls = [{k:v for k,v in c.items() if k not in ('events','direction','last','quiet')}
                 for c in self.rolls]
        captured = {
            'scroll in': any(c['inward']>=3 for c in rolls),
            'scroll out': any(c['outward']>=3 for c in rolls),
            'quick reversal': any(c['turns'] for c in rolls),
            'F6 lens motion': any(p['samples']>=3 and (p['high']-p['low']>5 or p['horizontal']>5)
                                  for p in self.lenses)}
        return dict(seen=[k for k,v in captured.items() if v],
                    optional=[k for k,v in captured.items() if not v],
                    gaps=self.gaps,rolls=rolls,photo=self.lenses)

    def replays(self):
        # Conservative subset with stable endpoints and no changing direction.
        # The lab supplies the outdoor CP2 rig. Never inject text from a CSV.
        for i,c in enumerate(self.rolls):
            if (not c['settled'] or c['room']!='outdoor' or c['turns'] or c['mode']==0
                    or c['inward']+c['outward']<3 or len(c['events'])>2400
                    or not c['start'].is_integer() or abs(c['end']-c['start'])<1):
                continue
            events = list(c['events'])
            while events and events[-1][1]==0:
                events.pop()
            yield f'Capture {i+1}', c['mode'], int(c['start']), c['end'], events


def describe(summary):
    found = ', '.join(summary['seen']) or 'none yet'
    remaining = ', '.join(summary['optional']) or 'none'
    return (f"Captured {found}.\nOptional samples still open — {remaining}.\n"
            f"Found {len(summary['rolls'])} wheel sequences and {len(summary['photo'])} F6 segments. "
            f"Separated {summary['gaps']} timing gaps.\n"
            "The trace measures camera changes. Only the player can judge the rendered view.")
