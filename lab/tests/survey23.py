"""Survey 23 camera regression scenarios."""
import survey22 as previous
from engine import require
from survey15 import RIG

CASES = {
    'one settled outdoor save after a native roll': """
        baseline(800,90);run(100);assert(zoomReads==1 and zoomWrites==0)
        axis=3;run(1);axis=0;normalView(640,83);run(20);normalView(346.4,70.56);run(120)
        assert(zoomData=="CZ1 34640 0" and zoomWrites==1 and optWrites==0)
        pulse(1);run(120);assert(zoomWrites==1 and corrections==0);finish();clean()
    """,
    'custom zoom survives storage with the indoor slot intact': """
        zoomData="CZ1 0 16944";optData="CP1 Home 1";run(90)
        pulse(-1);run(120);at(110,60+30/70)
        assert(zoomData=="CZ1 11000 16944" and zoomWrites==1 and optWrites==0)
        finish();clean();restored(0);assert(corrections==releases)
    """,
    'restored custom distance in Game can advance to a native step': """
        zoomData="CZ1 11000 16944";baseline(800,90);run(150);at(110,60+30/70)
        assert(zoomWrites==0);pulse(-1);run(90);at(172.8,63.12)
        assert(zoomWrites==1 and zoomData=="CZ1 17280 16944")
        finish();clean();restored(0);assert(corrections==releases)
    """,
    'indoor startup remembers the room without borrowing outdoor distance': """
        zoomData="CZ1 55360 16944";baseline(180,80,true);run(180);at(169.44,80)
        pulse(1);run(90);at(160.56,80);assert(zoomData=="CZ1 55360 16056")
        finish();clean();restored(0);assert(corrections==releases)
    """,
    'wheel beats a pending startup restoration': """
        zoomData="CZ1 11000 0";baseline(800,90);run(36)
        axis=1;run(1);axis=0;normalView(727.2,86.88);run(140)
        at(727.2,86.88);assert(corrections==0 and zoomData=="CZ1 72720 0")
        finish();clean()
    """,
    'no first person distance or exit pulse is saved': """
        baseline(346.4,70.56);run(90);enterEye();run(90);notch();run(120)
        assert(not zoomData and zoomWrites==0);finish();clean();restored(1)
    """,
    'write refusal is bounded and keeps preferences separate': """
        zoomFail=true;optData="CP1 Home 1";run(90);pulse(-1);run(240)
        assert(zoomWrites==1 and not zoomData and optWrites==0);at(110,60+30/70)
        finish();clean();has("zoom memory=save unavailable")
    """,
    'reload does not constantly fight gameplay': """
        zoomData="CZ1 34640 0";baseline(800,90);run(180);at(346.4,70.56)
        aim=true;run(90);aim=false;run(150);assert(not token and zoomWrites==0)
        finish();clean();has("zoom memory=restored outdoor 346.40 indoor 0.00 writes 0 requests 1")
    """,
    'startup waits until the wall is clear on a proxy without a collision flag': """
        zoomData="CZ1 34640 0";baseline(800,90);eyeX=-120;run(180)
        assert(not token and corrections==0 and zoomWrites==0)
        normalView(800,90);run(150);at(346.4,70.56);finish();clean();restored(0)
    """,
    'both saved distances can be used in a single launch': """
        zoomData="CZ1 34640 16056";baseline(800,90);run(180);at(346.4,70.56)
        cross(true,180,80);run(160);at(160.56,80)
        assert(zoomWrites==0);finish();clean();restored(0)
        has("zoom memory=restored outdoor 346.40 indoor 160.56 writes 0 requests 2")
    """,
    'a mount cannot restore or change a foot preference': """
        zoomData="CZ1 17280 15000";ride();run(120);pulse(2);run(120)
        assert(zoomWrites==0 and corrections==0 and zoomData=="CZ1 17280 15000")
        finish();clean();restored(0)
    """,
    'fast wheel reversal on a restored shoulder view': """
        zoomData="CZ1 34640 0";optData="CP1 Home 3";baseline(800,90);run(160)
        menu(4);press("Right");run(60);at(346.4,70.56,32)
        axis=-4;run(1);axis=0;run(5);axis=4;run(1);axis=0;run(90)
        -- 346.4 is between Fast stops. Four out end at 600, four in at 280.
        at(280,60+180*30/700,32);finish();clean();assert(releases==corrections)
    """,
    'fast consecutive ticks keep advancing on each game frame': """
        optData="CP1 Home 3";baseline(800,90);run(100)
        axis=1;run(1);axis=0;run(6)
        local last=bone.SpringArmLength
        local speed
        for i=1,16 do
            axis=i%4==2 and 1 or 0;run(1)
            local now=bone.SpringArmLength
            local change=last-now
            assert(change>0 and now>=440, "zoom paused or overshot")
            if axis==1 then assert(change>=speed*.65, "braked at a tick") end
            last,speed=now,change
        end
        axis=0;run(80);at(440,60+340*30/700)
        assert(zoomWrites==1);finish();clean();has("speed carried 4");assert(corrections==releases)
    """,
}

for hz in (30,60,120,144,165):
    CASES[f'continuous Fast from 800 at {hz} Hz'] = f"""
        optData="CP1 Home 3";baseline(800,90);run(100)
        local hz={hz}
        local period=math.floor(hz/15)
        local last=800
        for i=1,hz do
            axis=(i-1)%period==0 and i<=6*period and 1 or 0
            mod.OnCoreTick(obj,1/hz)
            local x=bone.SpringArmLength
            assert(x<=last and x>=360 and (last-x)*hz<1400)
            if last<799.9999 and last>360.0001 then assert(x<last) end
            last=x
        end
        at(360,60+260*30/700);finish();clean();assert(releases==corrections)
    """

for bad in ('CZ1 80001 0','CZ1 0 11999','CZ1 9000 17000','CZ1 -1 0','CZ1 20000 0 junk',
            'CZ1 0 9999999999999999999999999999999999','CZ1 34640 18100','CZ2 11000 0'):
    CASES['reject bad zoom '+bad] = f"""
        zoomData="{bad}";baseline(800,90);run(180);at(800,90)
        assert(corrections==0 and zoomWrites==0);finish();clean()
    """

for condition in ('cam.CoreModule=actual.CoreModule;blocked=true','aim=true','pc.bCinematicMode=true','cam.bDialogueCameraActive=true',
                  'observe=true','pc.bShowMouseCursor=true'):
    CASES['no memory takeover in '+condition] = 'zoomData="CZ1 11000 0";baseline(800,90);'+condition+"""
        ;run(180);assert(not token and corrections==0 and zoomWrites==0);finish()
    """

HEIGHT_RIG = RIG.replace('b.ActorOffset.Z==60', 'b.ActorOffset.Z==expectedHeight') + """
    local getIndex=body.GetBoneIndex
    function body:GetBoneIndex(name)
        if eyes and name=="eye_l" then return 10 end
        if eyes and name=="eye_r" then return 11 end
        return getIndex(self,name)
    end
    samples=0
    function body:GetSocketLocation(name)
        samples=samples+1
        local p=pc.Pawn:K2_GetActorLocation()
        local z=({head=joint,eye_l=75,eye_r=76})[name]
        return {X=p.X+(shiftX or 0),Y=p.Y,Z=p.Z+z}
    end
"""

HEIGHTS = {
    'two verified eyes': ('eyes=true;joint=68',75.5,'eyes'),
    'tall head': ('joint=71',77,'head estimate'),
    'short head': ('joint=42',48,'head estimate'),
    'implausible head falls back to pawn': ('joint=110;pc.Pawn.BaseEyeHeight=66',66,'pawn'),
    'head displaced by a pose': ('joint=71;shiftX=90',60,'default'),
    'bad measurements': ('joint=0/0;pc.Pawn.BaseEyeHeight=0/0',60,'default'),
    'missing socket API': ('body.GetSocketLocation=nil',60,'default'),
    'socket call failed': ('function body:GetSocketLocation() error("unavailable") end',60,'default'),
}

def scenarios():
    extra = {k:v.replace('SURVEY 21','SURVEY 23') for k,v in previous.prior.scenarios().items()}
    # These two 60 Hz runs previously allowed one correction every other
    # frame. A 230 ms blend now permits 14 frames plus setup and rounding.
    for name in ('corrected close step out restores head and yields at wide',
                 'middle inward notch follows a monotone curve and reaches its target'):
        require(extra[name].count('corrections<=12') == 1, 'Recheck frame budget')
        extra[name] = extra[name].replace('corrections<=12', 'corrections<=16')
    # 16 frames of input plus the final 320 ms blend at 60 Hz. The high
    # refresh trials combine a 60 Hz approach and a 270 ms final step.
    name = 'a fast roll visibly advances before the last pulse and releases at wide'
    extra[name] = extra[name].replace('corrections<=32', 'corrections<=36')
    for hz in (120, 144, 240):
        name = f'last outdoor stop, delayed release and doorway at {hz} Hz'
        limit = 62 if hz==144 else 55
        extra[name] = extra[name].replace('corrections<42', f'corrections<={limit}')
    require(not extra.keys() & CASES.keys(), 'Duplicate case')
    extra.update({k:RIG+v for k,v in CASES.items()})
    for name,(setup,height,source) in HEIGHTS.items():
        extra['eye height '+name] = HEIGHT_RIG + f"""
            expectedHeight={height};{setup}
            run(90);enterEye();local count=samples;joint=40;run(100)
            assert(samples==count and token and not badStop)
            finish();clean();restored(1);has("eye placement={source} height {height:.2f}")
        """
    return extra
