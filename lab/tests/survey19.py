"""Survey 19 camera regression scenarios."""
import fixtures as suite
import survey18 as previous
from engine import require

RIG = previous.RIG + """
    -- Release is synchronous, but the game can take several more ticks
    -- to return the origin and camera manager to their third-person pose.
    local stopEye=actual.StopStateEntryPointModify
    function actual:StopStateEntryPointModify(h)
        local ok=stopEye(self,h)
        if ok and h.id then normalView(1,90);bone.SocketOffset.Z=0 end
        return ok
    end
    local function pull(length,z,fov)
        bone.SpringArmLength=length;bone.SocketOffset.Z=z
        eyeX=12-length;angle=fov or 90
        run(1)
    end
    local function additive(key)
        UE.ESPCameraStateOverrideConfigMode={Override=2,Additive=7}
        local config=UE.FSPCameraStateOverrideConfig
        UE.FSPCameraStateOverrideConfig=function()
            local cfg=config()
            cfg[key]=2
            return cfg
        end
        local begin=actual.EnableStateEntryPointModify
        function actual:EnableStateEntryPointModify(ep,tag,cfg,priority)
            if cfg[key]~=7 then return begin(self,ep,tag,cfg,priority) end
            assert(not token and not headHidden and not body.bHiddenInGame and not hair.bHiddenInGame)
            assert(ep==7 and tag==0 and priority==0 and not cfg.bZoomResetEnabled)
            local b=cfg.BoneOverrideConfig
            assert(not b.bSpringArmLengthOverride and not b.bCameraFOVOverride and not b.bActorOffsetOverride)
            assert(not b.bYawLimitOverride and not b.bPitchLimitOverride and b.bSocketOffsetOverride)
            assert(b.SocketOffset.X==0 and b.SocketOffset.Z==0 and b.SocketOffset.Y==32)
            sideStarts=sideStarts+1
            token={side=true,delta=true}
            if not lag then bone.SocketOffset.Y=32 end
            return token
        end
    end
    local function swap()
        changePawn(0);run(1)
        assert(not headHidden and not body.bHiddenInGame and not hair.bHiddenInGame)
    end
    local function fallback()
        assert(not token);pull(10,-1);assert(not token)
        pull(42,-3)
        assert(token and token.side and not token.delta,"missed first outgoing shoulder")
        at(42,90,32);assert(bone.SocketOffset.Z==-3)
        pull(346.4,-3,70.56);run(35);at(346.4,70.56,32)
        closeView(1);has("eye switch=1 path=pullback")
    end
"""

CASES = {
    'new shoulder starts before arm extension': """
        wideEye(false);additive("Mode");swap()
        assert(token and token.delta,"no shoulder on the first new frame")
        pull(20,-1);pull(60,-3);pull(180,-10);pull(800,-23)
        run(60);at(800,90,32)
        assert(sideStarts==2 and bone.SocketOffset.Z==-23 and corrections==0)
        closeView(1);has("eye switch=1 path=additive request=0.000")
    """,
    'Show body restores before the new shoulder starts': """
        wideEye(true);additive("OverrideMode");swap()
        assert(token and token.delta and hides==1 and shows==1)
        pull(346.4,-30,70.56);run(40);at(346.4,70.56,32)
        closeView(1);has("show body=Off starts=1 restored=1")
    """,
    'socket and final view take separate ticks': """
        wideEye(false);additive("ConfigMode");lag=true;swap()
        assert(token and token.delta);pull(50,-1);run(2)
        bone.SocketOffset.Y=32;pull(120,-4);run(4)
        function mgr:GetCameraLocation()return {X=eyeX,Y=32,Z=60}end
        pull(800,-20);run(100);closeView(1)
        local a,b,c=report:match("request=0.000 socket=([%d.]+) view=([%d.]+) centered=(%d+)")
        assert(a and tonumber(a)>0 and tonumber(b)>tonumber(a) and tonumber(c)>0,report)
    """,
    'absolute socket uses the first outgoing height': """
        wideEye(false);swap();fallback()
    """,
    'no new socket at zero height in absolute mode': """
        wideEye(true);swap();pull(55,0);assert(not token)
        pull(61,-4);assert(token and token.side);at(61,90,32);closeView(1)
    """,
    'ignored delta is released before one regular request': """
        wideEye(false);additive("Mode");lag=true;swap()
        assert(token and token.delta);pull(800,-20);run(120)
        assert(token and token.side and not token.delta and sideStarts==3 and sideStops==2)
        at(800,90,32);closeView(1);has("eye switch=1 path=retry")
    """,
    'a switch that settles instantly keeps the ordinary socket': """
        wideEye(false);additive("Mode")
        actual.StopStateEntryPointModify=stopEye
        changePawn(0);run(1);at(800,90,32)
        assert(token and token.side and not token.delta and sideStarts==2)
        closeView(1);has("eye switch=1 path=regular request=0.000")
    """,
    'the manager can lag behind a full length origin': """
        wideEye(false);additive("Mode")
        function actual:StopStateEntryPointModify(h)
            local ok=stopEye(self,h);if h.id then eyeX=11 end;return ok
        end
        swap();assert(token and token.delta);at(800,90,32);closeView(1)
    """,
    'read-only mode uses absolute fallback': """
        wideEye(false);additive("Mode")
        local build=UE.FSPCameraStateOverrideConfig
        UE.FSPCameraStateOverrideConfig=function()
            local c=build();c.Mode=nil
            return setmetatable(c,{__index={Mode=2},__newindex=function(t,k,v)
                if k~="Mode" then rawset(t,k,v) end
            end})
        end
        swap();fallback()
    """,
    'indoor switch keeps native zoom and height': """
        baseline(180,80,true);sideOn()
        press("Down");press("Down");press("Down");enterEye()
        additive("OverrideConfigMode");swap();assert(token and token.delta)
        pull(60,-7,86);pull(180,-28,80);run(40);at(180,80,32)
        assert(bone.SocketOffset.Z==-28 and corrections==0);closeView(1)
    """,
    'missing enum member uses absolute fallback': """
        wideEye(false);additive("Mode");UE.ESPCameraStateOverrideConfigMode.Additive=nil;swap();fallback()
    """,
    'ambiguous binding uses absolute fallback': """
        wideEye(false);additive("Mode")
        local build=UE.FSPCameraStateOverrideConfig
        UE.FSPCameraStateOverrideConfig=function()local c=build();c.OverrideMode=c.Mode;return c end
        swap();fallback()
    """,
    'missing mode uses absolute fallback': """
        wideEye(false);additive("Unknown");swap();fallback()
    """,
    'brief missing registry resolves before arm extension': """
        wideEye(false);additive("Mode")
        local get=UE.USPGameSystemManager.Get
        UE.USPGameSystemManager.Get=function()return nil end
        swap();assert(not token);UE.USPGameSystemManager.Get=get
        run(3);assert(token and token.delta);closeView(1)
    """,
    'fast switch expires before a late registry': """
        wideEye(false);additive("Mode")
        local get=UE.USPGameSystemManager.Get
        UE.USPGameSystemManager.Get=function()return nil end
        swap();run(35);UE.USPGameSystemManager.Get=get
        run(20);assert(not token)
        -- Normal discovery resumes at the next eight-second detail poll.
        pull(800,-20);run(580);assert(token and token.side and not token.delta);closeView(1)
    """,
    'no eye handoff if shoulder disabled': """
        baseline(800,90);enterEye();additive("Mode");swap()
        pull(346.4,-30,70.56);run(40);assert(not token and sideStarts==0)
        closeView(1);has("eye switch=0")
    """,
    'switch to another character cancels the fast window': """
        wideEye(true);swap();additive("Mode");changePawn(0);run(4)
        assert(not token);pull(800,-21);run(40)
        assert(token and token.side and not token.delta);closeView(1)
    """,
    'no shoulder before failed eye stop is resolved': """
        wideEye(false);additive("Mode");rejects=1;swap();run(15)
        assert(not badStop and sideStarts==1 and not token)
        finish();clean();assert(stops==2 and not token)
    """,
}

for reason, event in {
    'aim': 'aim=true', 'combat': 'state=2', 'dialogue': 'cam.bDialogueCameraActive=true',
    'cinematic': 'pc.bCinematicMode=true', 'Observe': 'observe=true',
    'collision': 'cam.CoreModule=actual.CoreModule;blocked=true',
    'foreign world': 'pc.Pawn.otherWorld={}', 'remote': 'remote=true', 'foreign view': 'target=scenery',
    'unverified character': 'pc.Pawn.label="unknown"',
}.items():
    CASES['no eye shoulder during '+reason] = (
        'wideEye(false);additive("Mode");changePawn(0);'+event+
        ';run(8);assert(not token and sideStarts==1);closeView(1)')

def scenarios():
    cases = {k: v.replace('SURVEY 18', 'SURVEY 19') for k,v in previous.scenarios().items()}
    require(not cases.keys() & CASES.keys(), 'Duplicate scenario')
    cases.update({k: RIG+v for k,v in CASES.items()})
    return cases
