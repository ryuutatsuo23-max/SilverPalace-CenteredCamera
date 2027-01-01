"""Survey 20 camera regression scenarios."""
import fixtures as suite
import survey19 as previous
from engine import require

RIG = previous.RIG + """
    -- Simulate a world-space target independently of the rotating socket.
    -- A socket override locks the requested Z until its handle is released.
    local function neutral() return {X=0,Y=0,Z=0} end
    local targets,endedTargets=0,0
    local make=UE.FSPCameraStateOverrideConfig
    UE.FSPCameraStateOverrideConfig=function()
        local c=make()
        c.BoneOverrideConfig.bTargetOffsetOverride=false
        c.BoneOverrideConfig.TargetOffset=neutral()
        return c
    end
    local begin,stop=actual.EnableStateEntryPointModify,actual.StopStateEntryPointModify
    function actual:EnableStateEntryPointModify(ep,tag,cfg,priority)
        local b=cfg.BoneOverrideConfig
        if not b.bTargetOffsetOverride then
            local h=begin(self,ep,tag,cfg,priority)
            if h.side and not h.delta then h.lockZ=b.SocketOffset.Z end
            return h
        end
        assert(not token and not headHidden and not body.bHiddenInGame and not hair.bHiddenInGame)
        assert(ep==7 and tag==0 and priority==0 and cfg.bZoomResetEnabled==false)
        assert(b.bSocketOffsetOverride==false and b.bActorOffsetOverride==false)
        assert(b.bSpringArmLengthOverride==false and b.bCameraFOVOverride==false)
        assert(b.bYawLimitOverride==false and b.bPitchLimitOverride==false)
        local p=b.TargetOffset
        assert(p.Z==0 and math.abs(p.X^2+p.Y^2-1024)<.001)
        local a=math.rad(heading or 0)
        assert(math.abs(p.X*math.cos(a)+p.Y*math.sin(a))<.001)
        assert(math.abs(p.Y*math.cos(a)-p.X*math.sin(a)-32)<.001)
        targets=targets+1;sideStarts=sideStarts+1
        token={side=true,horizontal=true}
        if not ignoredTarget then bone.TargetOffset=p end
        return token
    end
    function actual:StopStateEntryPointModify(h)
        if h.horizontal and rejectStop then rejectStop=false;return false end
        local ok=stop(self,h)
        if ok and h.horizontal then endedTargets=endedTargets+1 end
        if ok then bone.TargetOffset=occupied or neutral() end
        return ok
    end
    function mgr:GetCameraLocation()
        local p=bone.TargetOffset or neutral()
        local a=math.rad(heading or 0)
        local back,y=bone.SpringArmLength,bone.SocketOffset.Y
        return {X=12-back*math.cos(a)-y*math.sin(a)+p.X,
                Y=-back*math.sin(a)+y*math.cos(a)+p.Y,Z=60}
    end
    local function right(z)
        local p=bone.TargetOffset or neutral()
        local a=math.rad(heading or 0)
        assert(math.abs(p.Y*math.cos(a)-p.X*math.sin(a)+bone.SocketOffset.Y-32)<.001)
        assert(math.abs(bone.SocketOffset.Z-z)<.001 and p.Z==0,
               ("camera held Z %.2f instead of %.2f"):format(bone.SocketOffset.Z,z))
    end
    local function frame(length,z,fov)
        pull(length,token and token.lockZ or z,fov)
    end
    local function shoulderOff(show)
        if show then press("Down") else press("Down");press("Down");press("Down") end
        press("Right");run(65)
        assert(not token and targets==endedTargets and bone.SocketOffset.Y==0)
    end
    local function transition(show,yaw,length,z,fov)
        wideEye(show);heading=yaw
        swap()
        assert(token and token.horizontal,"no independent target at switch")
        for i=1,16 do
            local u=i/16
            frame(1+(length-1)*u,z*u,90+(fov-90)*u);right(z*u)
        end
        run(50);right(z)
        assert(targets==1 and sideStarts==2 and corrections==0)
    end
"""

CASES = {
    'middle switch through recorded transient height with body': """
        wideEye(true);swap()
        frame(73.5,-3.8,86);frame(150,-9,80);frame(346.4,-12,70.56);run(10)
        frame(346.4,-18.1,70.56);run(55);right(-18.1)
        shoulderOff(true);at(346.4,70.56,0);closeView(1)
        has("eye switch=1 path=target");has("native=-18.10 before=-18.10 after=-18.10")
        has("show body=Off starts=1 restored=1")
    """,
    'wide switch through recorded transient height without body': """
        wideEye(false);swap();frame(65.9,-1.6);frame(300,-9);frame(800,-20)
        run(65);right(-20);shoulderOff(false);at(800,90,0);closeView(1)
        has("native=-20.00 before=-20.00 after=-20.00")
    """,
    'height can change with ordinary zoom after a switch': """
        transition(true,115,346.4,-18.1,70.56)
        axis=-1;run(1);axis=0;frame(553.6,-19,79.44);run(8)
        frame(800,-20);run(40);right(-20);shoulderOff(true)
        closeView(1);has("native=-20.00 before=-20.00 after=-20.00")
    """,
    'fine zoom after character change cannot double the offset': """
        transition(false,0,800,-20,90)
        press("Up");press("Up");press("Right");run(20);pulse(1)
        assert(token.regular and targets==endedTargets and bone.SocketOffset.Y==32)
        at(780,60+30*(780-100)/700,32);closeView(1)
    """,
    'close end assistance after a character change': """
        transition(false,0,100,-17,60);pulse(-1);run(20)
        at(172.8,63.12,32)
        assert(targets==endedTargets and token.regular);closeView(1)
    """,
    'turn transfers once at new native height': """
        transition(false,50,800,-45,90)
        heading=65;run(8);right(-45)
        for i=1,35 do heading=65+i*3;run(1);right(-45) end
        assert(token.lockZ==-45 and targets==1 and endedTargets==1 and sideStarts==3)
        shoulderOff(false);closeView(1);has("path=turn")
    """,
    'turn during pullback cannot lock partial height': """
        wideEye(true);swap();frame(60,-3);heading=65;run(4)
        assert(not token)
        frame(346.4,-5,70.56);run(4);assert(not token)
        frame(346.4,-18.1,70.56);run(60);right(-18.1);closeView(1)
    """,
    'ignored target falls back once with stable height': """
        wideEye(false);ignoredTarget=true;swap();frame(300,-10);frame(800,-30);run(100)
        right(-30);assert(targets==1 and endedTargets==1 and sideStarts==3)
        closeView(1);has("path=miss")
    """,
    'occupied target stays untouched': """
        wideEye(false);occupied={X=1,Y=3,Z=0};swap()
        frame(60,-3);assert(not token);frame(800,-20);run(50)
        assert(targets==0 and bone.TargetOffset==occupied)
        assert(bone.SocketOffset.Y==32 and token.lockZ==-20);closeView(1)
    """,
    'release retry cannot overlap the camera-relative request': """
        transition(true,-179,800,-20,90)
        heading=179;run(6);assert(token.horizontal)
        rejectStop=true;heading=140;run(45);right(-20)
        assert(targets==endedTargets and not badStop and sideStarts==3);closeView(1)
    """,
    'third person swap to a taller model keeps native height': """
        baseline(800,90);sideOn();changePawn(-20);run(1)
        assert(token.horizontal);frame(800,-29);frame(800,-50);run(60)
        right(-50);press("Right");run(60);closeView(0)
        has("eye switch=0");has("from=third");has("before=-50.00 after=-50.00")
    """,
    'successive swaps get fresh target handles and heights': """
        transition(true,45,800,-15,90)
        for i,z in ipairs({-50,-20,0,-35}) do
            changePawn(-7);run(1);assert(token.horizontal)
            frame(800,z);run(40);right(z)
            assert(targets==i+1 and endedTargets==i)
        end
        shoulderOff(true);closeView(1);has("shoulder height=5 from=third")
        has("native=-35.00 before=-35.00 after=-35.00")
    """,
    'early shoulder off cancels the transition': """
        wideEye(true);swap();frame(45,-2);press("Down");press("Right")
        frame(800,-40);run(60);assert(not token and endedTargets==1 and sideStarts==2)
        closeView(1);has("shoulder=Off")
    """,
    'rejected height override cannot mask a partial socket': """
        wideEye(false)
        local build=UE.FSPCameraStateOverrideConfig
        UE.FSPCameraStateOverrideConfig=function()
            local c=build();local b=c.BoneOverrideConfig
            b.bTargetOffsetOverride=nil
            setmetatable(b,{__index={bTargetOffsetOverride=false},__newindex=function(t,k,v)
                if k~="bTargetOffsetOverride" then rawset(t,k,v) end
            end})
            return c
        end
        swap();frame(50,-5);assert(not token);frame(800,-8);run(6);assert(not token)
        frame(800,-30);run(60);right(-30);assert(targets==0);closeView(1)
    """,
    'target diagnostics use the visible side with zero socket Y': """
        transition(true,60,800,-30,90);run(140)
        has("last offset=32.0 centered=no");has("eye switch=1 path=target")
        assert(bone.SocketOffset.Y==0);closeView(1)
    """,
    'doorway keeps the incoming indoor height': """
        transition(false,0,800,-40,90);indoors=true;frame(260,-30,84);run(6)
        frame(180,-17,80);run(55);right(-17);at(180,80,32);closeView(1)
    """,
    'indoor change restores Show body and the new indoor height': """
        baseline(180,80,true);sideOn()
        press("Down");press("Down");press("Down");preview()
        swap();frame(70,-7,84);frame(180,-17,80);run(55)
        right(-17);shoulderOff(true);closeView(1);has("native=-17.00 before=-17.00 after=-17.00")
    """,
    'new input invalidates post-toggle height comparison': """
        transition(false,0,800,-20,90);press("Down");press("Down");press("Down")
        press("Right");run(5);assert(not token);frame(346.4,-18.1,70.56);run(70);closeView(1)
        has("native=-20.00 before=-20.00 after=-")
    """,
}

for yaw, height in ((0,-15), (90,-30), (-90,-35), (179,-45), (-175,-50), (36,0)):
    CASES[f'world right at {yaw} degrees and native Z {height}'] = f"""
        transition(false,{yaw},800,{height},90)
        shoulderOff(false);closeView(1)
        has("eye switch=1 path=target request=0.000");has("native={height:.2f} before={height:.2f} after={height:.2f}")
    """

for name, event in {'combat':'state=2', 'dialogue':'cam.bDialogueCameraActive=true',
                    'Observe':'observe=true', 'aim':'aim=true', 'foreign view':'target=scenery'}.items():
    CASES['release horizontal handle on '+name] = (
        'transition(false,32,800,-30,90);'+event+';run(30);assert(not token and endedTargets==1);closeView(1)')

FALLBACK = """
    local function fallback()
        assert(not token);pull(10,-1);pull(42,-3);assert(not token)
        pull(346.4,-6,70.56);run(4);assert(not token)
        pull(346.4,-18.1,70.56);run(60);at(346.4,70.56,32)
        assert(token.side and not token.delta and sideStarts==2)
        closeView(1);has("native=-18.10")
    end
"""

def scenarios():
    cases = {k:v.replace('SURVEY 19', 'SURVEY 20') for k,v in previous.scenarios().items()}
    for k,v in previous.CASES.items():
        if 'fallback()' in v:
            cases[k] = previous.RIG + FALLBACK + v
    cases['no new socket at zero height in absolute mode'] = previous.RIG + """
        wideEye(true);swap();pull(55,0);pull(61,-4);assert(not token)
        pull(800,0);run(60);at(800,90,32);closeView(1);has("native=0.00")
    """
    cases['a switch that settles instantly keeps the ordinary socket'] = previous.RIG + """
        wideEye(false);actual.StopStateEntryPointModify=stopEye
        changePawn(0);run(1);assert(not token)
        run(50);at(800,90,32);assert(token.side and not token.delta and sideStarts==2)
        closeView(1);has("native=-17.50")
    """
    require(not cases.keys() & CASES.keys(), 'Duplicate scenario')
    cases.update({k: RIG+v for k,v in CASES.items()})
    return cases
