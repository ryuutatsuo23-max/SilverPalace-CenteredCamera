"""Survey 13 camera regression scenarios."""
import re
import survey12 as twelve
from engine import require

SIDE = twelve.SIDE.replace('(b.SocketOffset.Y>=24 and b.SocketOffset.Y<=40)', 'b.SocketOffset.Y==32')

RIG = 'wheelUpFixture=true;' + twelve.RIG.replace(twelve.SIDE, SIDE)

WIDE = """
    local apply=actual.EnableStateEntryPointModify
    local remove=actual.StopStateEntryPointModify
    local hits=0
    function actual:EnableStateEntryPointModify(ep,tag,cfg,priority)
        local b=cfg.BoneOverrideConfig
        local h=apply(self,ep,tag,cfg,priority)
        if h.regular then
            if b.SpringArmLength==800 then hits=hits+1 end
            bone.SocketOffset.Z=b.SocketOffset.Z
            if b.bActorOffsetOverride then bone.ActorOffset.Z=b.ActorOffset.Z end
        end
        return h
    end
    function actual:StopStateEntryPointModify(h)
        local ok=remove(self,h)
        if ok and h.regular and shift==800 then
            bone.SocketOffset.Z=-20;bone.ActorOffset.Z=40
        end
        return ok
    end
    local function learn()
        baseline(800,90);bone.SocketOffset.Z=-20;bone.ActorOffset.Z=40;run(145)
        assert(not token and corrections==0 and sideStarts==0)
        baseline(346.4,70.56);bone.SocketOffset.Z=-18.056;run(40)
        enterEye();shift=388.474;shiftFov=72.36;notch();run(50)
        at(346.4,70.56);assert(token.regular)
        shift=800;shiftFov=90
    end
    local function land()
        axis=-5;run(1);axis=0
        for i=1,36 do
            if hits==1 then break end
            run(1)
        end
        assert(hits==1 and token and token.regular and not badStop)
        at(800,90)
    end
"""

REPLACEMENTS = {
    'native zoom and FOV remain free during both shoulder blends': """
        sideOn();local original=token
        for _,room in ipairs({true,false}) do
            indoors=room
            for i=1,40 do
                local u=room and i/40 or 1-i/40
                bone.SpringArmLength=100+80*u;angle=60+20*u
                run(1);at(100+80*u,60+20*u,32)
                assert(token==original and sideStarts==1 and sideStops==0)
            end
        end
        finish();restored(0);assert(sideStops==1);has("shoulder kept 2 repairs 0")
    """,
    'walk back before the shoulder finishes changing': """
        sideOn();local original=token;indoors=true;run(10);at(100,60,32)
        indoors=false;run(45);at(100,60,32);assert(original==token)
        finish();restored(0);assert(sideStarts==1 and sideStops==1)
    """,
    'shoulder changes area and keeps the model visible': """
        sideOn();cross(true,150,80);run(65);at(150,80,32);assert(sideStops==1 and sideStarts==2)
        cross(false,800,90);run(80);at(800,90,32);assert(sideStarts==3)
        finish();restored(0);assert(sideStops==3);has("shoulder kept 0 repairs 2")
    """,
    'ignored shoulder blend stops after the first missing response': """
        sideOn();ignoreSide=true;cross(true,180,80);run(180)
        assert(not token and sideStarts==2 and sideStops==2)
        finish();restored(0);has("last=offset unavailable")
    """,
}

CASES = {
    'transient centered reading at doorway does not trigger a swap': """
        sideOn();local original=token;cross(true,180,80);run(4);bone.SocketOffset.Y=32;run(60)
        at(180,80,32);assert(original==token);finish();restored(0);assert(sideStarts==1 and sideStops==1)
    """,
    'normal game zoom reaches wide without a single correction': """
        for i=0,120 do normalView(100+700*i/120,60+30*i/120);run(1) end
        run(120);at(800,90);finish();restored(0);assert(corrections==0 and sideStarts==0)
    """,
    'wide release waits for exact distance, FOV and measured character height': WIDE + """
        learn();pulse(2);at(100,60)
        axis=-6;run(1);axis=0
        local last,z,h=100,-18.056,35
        for i=1,55 do
            run(1)
            local now=bone.SpringArmLength
            assert(now>=last-.001 and now<=800 and now-last<115)
            assert(bone.SocketOffset.Z<=z+.001 and z-bone.SocketOffset.Z<.35)
            assert(bone.ActorOffset.Z>=h-.001 and bone.ActorOffset.Z-h<.85)
            if not token then assert(last==800 and z==-20 and h==40) end
            last,z,h=now,bone.SocketOffset.Z,bone.ActorOffset.Z
        end
        at(800,90);assert(hits==1 and not token and releases==corrections)
        finish();restored(1);has("wide return=confirmed 1 released 1 pivot learned native 800.000/90.00/-20.00")
        has("saved=800.000 measured=800.000")
    """,
    'reverse while the last actual zoom stop is on screen': WIDE + """
        learn();land();run(2);axis=1;run(1);axis=0;run(34);at(727.2,86.88)
        assert(token.regular and hits==1 and bone.ActorOffset.Z<40 and bone.SocketOffset.Z>-20)
        finish();restored(1);assert(corrections==releases);has("released 0 pivot learned")
    """,
    'extra outward rolls cannot restart the wide release': WIDE + """
        learn();land();axis=-1;run(26);axis=0;run(40);at(800,90)
        assert(not token and hits==1 and corrections==releases);finish();restored(1)
    """,
    'no wide observation uses the saved local pivot': WIDE + """
        enterEye();drift();shift=800;shiftFov=90;land()
        assert(bone.SocketOffset.Z==-17.5 and bone.ActorOffset.Z==35);run(40)
        assert(not token and hits==1 and corrections==releases);finish();restored(1);has("pivot saved")
    """,
    'wide observations cannot cross a map context reset': WIDE + """
        baseline(800,90);bone.SocketOffset.Z=-42;bone.ActorOffset.Z=74;run(145)
        state=3;run(30);state=1;baseline(100,60);run(80)
        enterEye();drift();shift=800;shiftFov=90;land()
        assert(bone.SocketOffset.Z==-17.5 and bone.ActorOffset.Z==35);run(40)
        finish();restored(1);has("pivot saved")
    """,
    'a missing response at the endpoint cannot report success': WIDE + """
        learn();land();bone.SpringArmLength=791.206;run(100)
        assert(not token and corrections==releases);finish();restored(1)
        has("wide return=confirmed 0 released 0");has("zoom return=correction lost")
    """,
    'wide zoom with shoulder immediately returns to a socket-only request': WIDE + """
        learn();press("Up");press("Right");run(20);at(346.4,70.56,32)
        axis=-5;run(1);axis=0
        for i=1,60 do run(1);assert(bone.SocketOffset.Y==32) end
        at(800,90,32);assert(token.side and hits==1 and releases==corrections)
        finish();restored(1);assert(sideStarts==1 and sideStops==1)
    """,
    'timer catches the inward reversal before release': twelve.TIMERS + WIDE + """
        learn();land();between(1);run(45);at(727.2,86.88)
        assert(token.regular);finish();restored(1);clean();has("recovered 1")
    """,
}

for hz in (30, 60, 120, 144, 240):
    CASES[f'last outdoor stop, delayed release and doorway at {hz} Hz'] = WIDE + f'local hz={hz}\n' + """
        learn();pulse(-2);at(727.2,86.88)
        local last,landed,freed=727.2,nil,nil
        axis=-1
        for i=1,hz do
            mod.OnCoreTick(obj,1/hz);axis=0
            local x=bone.SpringArmLength
            assert(x>=last-.001 and x<=800 and x-last<16 and not badStop)
            if x==800 and token and not landed then landed=i end
            if not token and not freed then freed=i end
            last=x
        end
        assert(landed and freed and freed-landed>=.09*hz and freed<.65*hz)
        assert(not token and hits==1 and releases==corrections and corrections<42)
        at(800,90);press("Up");press("Right");run(50);at(800,90,32)
        local original=token
        for _,room in ipairs({true,false}) do
            indoors=room
            for i=1,hz do
                local u=room and i/hz or 1-i/hz
                bone.SpringArmLength=800-620*u;angle=90-10*u
                mod.OnCoreTick(obj,1/hz)
                assert(token==original and bone.SocketOffset.Y==32)
            end
        end
        finish();restored(1);assert(sideStarts==1 and sideStops==1)
        has("shoulder kept 2 repairs 0")
    """

for reason, event in {'mount': 'ride()', 'combat': 'state=2', 'film': 'pc.bCinematicMode=true',
                      'aim': 'aim=true', 'map': 'state=3', 'dialogue': 'cam.bDialogueCameraActive=true',
                      'Observe': 'observe=true', 'new pawn': 'pc.Pawn=makePawn(84)'}.items():
    CASES['release during wide stop on '+reason] = (WIDE+'learn();land();'+event+
        ';run(20);assert(not token and releases==corrections);finish();restored(1);has("wide return=confirmed 0")')

def scenarios():
    cases = twelve.scenarios()
    require(REPLACEMENTS.keys() <= cases.keys() and not CASES.keys() & cases.keys(), 'Scenario mismatch')
    for k, case in cases.items():
        if k in REPLACEMENTS:
            cases[k] = RIG + REPLACEMENTS[k]
        elif twelve.SIDE in case:
            case = case.replace(twelve.SIDE, SIDE)
            case = re.sub(r'(at\([\d.]+,[\d.]+,)(24|40)\)', r'\g<1>32)', case)
            case = case.replace('bone.SocketOffset.Y>=24 and bone.SocketOffset.Y<=40', 'bone.SocketOffset.Y==32')
            # The final outdoor leg runs at up to 67 Hz for at most 320 ms.
            case = case.replace('releases<=24)', 'releases<=34)').replace('corrections<=22)', 'corrections<=32)')
            cases[k] = case
    cases.update({k: RIG+v for k, v in CASES.items()})
    return cases
