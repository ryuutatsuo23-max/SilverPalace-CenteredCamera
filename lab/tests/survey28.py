"""Survey 28 camera regression scenarios."""
import survey27 as previous
from survey27 import doors, photo, require, suite

RIG = previous.RIG.replace('SURVEY 27', 'SURVEY 28')

FACE = (previous.FACE.replace('b.TargetOffset.Z==0', 'math.abs(b.TargetOffset.Z)<=4')
        .replace('(headHidden or not body.bHiddenInGame)',
                 '(headHidden or body.bHiddenInGame or not hair.bHiddenInGame)'))

POSE = FACE + """
    assert(not headHidden and not hair.bHiddenInGame and token and not unsafe,report)
    function body:GetSocketLocation(k)
        if noPose then return end
        local p=pc.Pawn:K2_GetActorLocation()
        local d=k=="head" and (headLead or 0) or (neckLead or 0)
        local a=math.rad(facing or 0)
        return {X=p.X+math.cos(a)*d,Y=p.Y+math.sin(a)*d,Z=p.Z+(neckZ or 48)}
    end
    function mgr:GetCameraLocation()
        local p=pc.Pawn:K2_GetActorLocation()
        local a=math.rad(heading or 0)
        return {X=p.X+bone.TargetOffset.X-math.cos(a),Y=p.Y+bone.TargetOffset.Y-math.sin(a),
                Z=p.Z+60+bone.TargetOffset.Z}
    end
    function clearFace()
        assert(not headHidden and not body.bHiddenInGame and not hair.bHiddenInGame
            and token and not unsafe,report)
    end
    function exitFace()
        finish();clean();restored(starts);assert(not headHidden and not unsafe)
    end
"""

CASES = {
    'run at the recorded speed, stride, brake and stop without a head toggle': POSE+"""
        local h=hides
        speed=529.5
        for i=1,240 do
            local f=math.min(i/12,1)
            neckLead=f*(20+2*math.sin(i/4));headLead=f*(26+2*math.sin(i/4))
            neckZ=48+3*math.sin(i/5)
            run(1);clearFace()
            assert(bone.TargetOffset.Z==0 and bone.TargetOffset.X<=62)
        end
        assert(bone.TargetOffset.X>=58 and hides==h)
        speed=0;headLead=0;neckLead=0;neckZ=48;run(110);clearFace()
        assert(math.abs(bone.TargetOffset.X-44)<.001 and hides==h)
        local n=starts;run(150);assert(starts==n)
        exitFace();has("guards=0")
    """,
    'front clipping guard protects only the head and returns after a sustained idle': POSE+"""
        neckLead=44;headLead=52;run(150)
        assert(headHidden and hair.bHiddenInGame and not body.bHiddenInGame and token)
        local h=hides;run(90);assert(hides==h and bone.TargetOffset.X==62)
        neckLead=0;headLead=0;run(120)
        clearFace();exitFace();has("guards=1 resumes=1 last=close")
    """,
    'normal deep idle moves lens and settles with full head': POSE+"""
        for i=1,60 do
            neckLead=i*.4;headLead=i*.5;neckZ=48-i*.3;run(1);clearFace()
        end
        run(90);clearFace()
        assert(bone.TargetOffset.Z==-4 and bone.TargetOffset.X==62)
        local n=starts;run(160);assert(n==starts)
        neckLead=0;headLead=0;neckZ=48;run(120)
        assert(bone.TargetOffset.Z==0 and bone.TargetOffset.X==44)
        clearFace();exitFace()
    """,
    'loss of pose during a run reacquires without a second toggle': POSE+"""
        speed=535;run(35);noPose=true;run(5)
        assert(headHidden and not body.bHiddenInGame and hair.bHiddenInGame and token)
        noPose=false;run(50);clearFace();exitFace();has("guards=1 resumes=1 last=pose")
    """,
    'switching Guard off cancels the retry': POSE+"""
        neckLead=44;headLead=53;run(20);assert(headHidden and token)
        press("Right");headLead=0;neckLead=0;run(120)
        assert(headHidden and hair.bHiddenInGame and not body.bHiddenInGame and bone.TargetOffset.X==0)
        exitFace();has("guards=1 resumes=0")
    """,
    'deep bow with divergent head and neck cannot cycle the guard': POSE+"""
        headLead=39;neckLead=14;run(30);assert(headHidden and token)
        local h=hides;run(240);assert(headHidden and hides==h and not body.bHiddenInGame)
        headLead=0;neckLead=0;run(100);clearFace()
        exitFace();has("guards=1 resumes=1")
    """,
    'running through both doors keeps the extended eye position': POSE+"""
        speed=529.5;headLead=20;neckLead=15;run(60);clearFace()
        indoors=true;run(45);clearFace();indoors=false;run(45);clearFace()
        exitFace();has("doorway=kept 2")
    """,
    'running across the yaw boundary follows the outside arc': POSE+"""
        speed=530;headLead=10;neckLead=5;run(60)
        for i=1,240 do
            facing=(i*1.5+180)%360-180;heading=facing
            run(1);clearFace()
            local t=bone.TargetOffset;local d=t.X*t.X+t.Y*t.Y
            assert(d>=55*55 and d<=63*63)
        end
        exitFace();has("guards=0")
    """,
    'ducking while stationary affects height only and releases it on body off': POSE+"""
        neckZ=32;run(90);clearFace();assert(bone.TargetOffset.Z==-4)
        for i=1,3 do press("Down")end;press("Right");run(120)
        assert(body.bHiddenInGame and hair.bHiddenInGame and bone.TargetOffset.Z==0
            and bone.TargetOffset.X==0 and token)
        exitFace()
    """,
    'real wheel exit during a run retires every adjustment': POSE+"""
        speed=529.5;headLead=13;neckLead=10;run(90);clearFace()
        notch();run(90);assert(not headHidden and not body.bHiddenInGame and not hair.bHiddenInGame)
        exitFace()
    """,
    'normal body preview accounts for motion when looking down': POSE+"""
        press("Right");run(90);tilt=-89;speed=530;neckLead=21;run(70)
        assert(headHidden and not body.bHiddenInGame and math.abs(bone.TargetOffset.X-28)<.01)
        speed=0;neckLead=0;run(90);assert(bone.TargetOffset.X==16)
        exitFace()
    """,
    'Observe handoff still wins over an active preview': POSE+"""
        observe=true;run(45);assert(not token and not headHidden and not hair.bHiddenInGame)
        exitFace()
    """,
    'quick direction reversal protects the head then restores the full face': POSE+"""
        speed=529;run(55);facing=180
        local h=hides
        for i=1,90 do
            run(1);local p=bone.TargetOffset
            assert(p.X^2+p.Y^2>54^2 and not body.bHiddenInGame and token)
        end
        clearFace();assert(hides==h+1 and bone.TargetOffset.X<-55)
        exitFace();has("guards=1 resumes=1")
    """,
    'fine scroll still yields and records any native Observe handoff': """
        bindFixture=true;optData="CP2 Home 1 Insert 1";baseline(800,90);run(100)
        menu(9);press("Right");run(20);axis=1;run(1);axis=0;run(40)
        observe=true;run(50)
        assert(not token and not headHidden and table.concat(traces):find(",observe,",1,true))
        observe=false;run(100);finish();clean();has("sensitivity Fine")
    """,
    'trace captures running speed, actual head gap, neck and guard recovery': POSE+"""
        for i=1,3 do press("Up") end;press("Right")
        neckLead=16;headLead=23;speed=529.5;run(90)
        neckLead=41;headLead=46;run(60)
        neckLead=0;headLead=0;speed=0;run(90)
        press("Right");run(10)
        local data=table.concat(traces)
        assert(data:find("T28 ",1,true) and data:find(",529.500,16.000,23.000,",1,true))
        assert(data:find(",clear,1,",1,true) and data:find(",close,1,",1,true))
        clearFace();exitFace()
    """,
    'target height ownership loss restores the full character': POSE+"""
        neckZ=32;run(90);clearFace();assert(bone.TargetOffset.Z==-4)
        bone.TargetOffset.Z=9;neckZ=48;run(80);assert(not token)
        exitFace();has("eye adjustment lost")
    """,
}

CASES['legacy atan keeps the correct quadrant when running'] = """
    math.atan2=math.atan
    math.atan=function(y) return math.atan2(y) end
""" + CASES['running across the yaw boundary follows the outside arc']

for fps in (30,60,120,144,240):
    CASES[f'run and turn at {fps} camera updates per second'] = POSE + f"""
        local fps={fps}
        local h=hides
        local function tick()
            positions=0;now=now+1/fps;mod.OnCoreTick(obj,1/fps)
            peak=math.max(peak,positions)
        end
        for i=1,3*fps do
            local t=i/fps
            local amount=math.min(t/.18,1)
            speed=529.5*amount
            facing=(110*t+180)%360-180
            heading=(facing+30*math.sin(4*t)+180)%360-180
            neckLead=amount*(20+2*math.sin(t*23))
            headLead=amount*(26+2*math.sin(t*23))
            neckZ=48+2*math.sin(t*19)
            tick();clearFace();assert(hides==h and bone.TargetOffset.Z==0)
        end
        neckLead,headLead,speed,neckZ=0,0,0,48
        for i=1,2*fps do tick();clearFace() end
        local p=bone.TargetOffset
        assert(math.abs(math.sqrt(p.X^2+p.Y^2)-44)<.001)
        local n=starts
        for i=1,fps do tick() end
        assert(n==starts)
        exitFace()
    """

def scenarios():
    cases = {k:v.replace('SURVEY 27','SURVEY 28') for k,v in previous.scenarios().items()}
    # Survey 27 expected a permanent cancellation. Test the same abrupt
    # displacement with Survey 28's temporary protection and auto-return.
    key = 'deep pose in face view restores protected body before moving lens'
    require('leanTest=32' in cases.pop(key), 'Missing earlier pose test')
    cases['abrupt pose still protects and now recovers'] = RIG+FACE+"""
        leanTest=32;run(90)
        assert(headHidden and hair.bHiddenInGame and not body.bHiddenInGame and not unsafe)
        leanTest=0;run(100);assert(not headHidden and not hair.bHiddenInGame and token)
        finish();clean();restored(starts)
    """
    require(not cases.keys() & CASES.keys(), 'Duplicate case')
    cases.update({k:RIG+v for k,v in CASES.items()})
    return cases
