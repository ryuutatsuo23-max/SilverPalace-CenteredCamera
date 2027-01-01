"""Survey 9 camera regression scenarios."""
import survey08 as eight
from engine import require

LOOK = """
    local enable=actual.EnableStateEntryPointModify
    local function bounds() return {X=0,Y=0} end
    UE.FSPCameraStateOverrideConfig=function()
        local b={bYawLimitOverride=true,bPitchLimitOverride=true,bIsRelativeYawLimit=true}
        if variant=="range" then b.YawLimitRange=bounds();b.PitchLimitRange=bounds()
        elseif variant=="partial" then b.PitchLimit=bounds()
        else b.YawLimit=bounds();b.PitchLimit=bounds() end
        return {BoneOverrideConfig=b}
    end
    function actual:EnableStateEntryPointModify(ep,tag,cfg,priority)
        local b=cfg.BoneOverrideConfig
        local y,p=b.YawLimit or b.YawLimitRange,b.PitchLimit or b.PitchLimitRange
        if fallback then
            assert(b.bYawLimitOverride==false and b.bPitchLimitOverride==false)
        else
            assert(b.bYawLimitOverride and b.bPitchLimitOverride and b.bIsRelativeYawLimit==false)
            assert(y.X==-179.999 and y.Y==180 and p.X==-89.9 and p.Y==89.9)
        end
        return enable(self,ep,tag,cfg,priority)
    end
    function pc:GetControlRotation()return {Yaw=control or 0,Pitch=tilt or 0}end
    function mgr:GetCameraRotation()return {Yaw=heading or 0,Pitch=tilt or 0}end
    function pc.Pawn:GetVelocity()return pos(speed or 0)end
    function pc:WasInputKeyJustReleased(key)
        releasedReads=(releasedReads or 0)+1
        return released==key.KeyName
    end
    wheelInput()
"""

CASES = {
    'yaw wraps and pitch follows the view through body preview': """
        heading=179;preview();heading=-179;tilt=41;control=10;run(30)
        tilt=-70;control=25;speed=701;run(140)
        assert(headHidden and not body.bHiddenInGame and token)
        has("eye look=limits outdoor view yaw delta 2.0 pitch -70.0..41.0 control yaw delta 25.0")
        finish();done()
    """,
    'supports named limit ranges': """
        variant="range";enterEye();run(140);has("limits outdoor");finish();restored(1)
    """,
    'partial binding clears both flags': """
        variant="partial";fallback=true;enterEye();run(140);has("limits inherited")
        finish();restored(1)
    """,
    'rejected vector rebuilds clean inherited limits': """
        menu(1);UE.FVector2D=function()error("unsupported")end;fallback=true
        enterEye();run(140);has("limits inherited");finish();restored(1)
    """,
    'a request that loses a bound cannot lock one axis': """
        menu(1);UE.FVector2D=function(x,y)return {X=x,Y=0}end;fallback=true
        enterEye();finish();restored(1);has("limits inherited")
    """,
    'each entry starts a new rotation measurement': """
        enterEye();heading=52;control=30;run(25);press("Right");run(40);press("Right");run(145)
        has("eye look=limits outdoor view yaw delta 0.0 pitch 0.0..0.0 control yaw delta 0.0")
        finish();restored(2)
    """,
    'wheel release ignored when cursor up': """
        preview();pc.bShowMouseCursor=true;run(12)
        local n=releasedReads;released="MouseScrollDown";scrollHeld=true;run(40)
        assert(headHidden and releasedReads==n and stops==0)
        released=nil;scrollHeld=false;pc.bShowMouseCursor=false;run(25);finish();done()
    """,
    'wheel switch blocks fallback on held and released': """
        enterEye();press("Down");press("Right");local n=releasedReads
        released="MouseScrollDown";scrollHeld=true;run(90)
        assert(token and releasedReads==n);finish();restored(1);has("wheel exit=signals 0")
    """,
    'regular view never reads the exit fallbacks': """
        speed=0;bone.SpringArmLength=100;scrollHeld=true;run(140)
        speed=440;run(130);bone.SpringArmLength=800;run(130)
        assert(not fallbackReads and not releasedReads);finish();restored(0)
        has("foot settled idle=100.0..100.0 moving=100.0..800.0")
    """,
    'inward axis wins against stale release': """
        enterEye();axis=1;released="MouseScrollDown";run(30)
        assert(token);finish();restored(1);has("wheel exit=signals 0")
    """,
    'inward press never interpreted as outward release': """
        enterEye();button="MouseScrollUp";released="MouseScrollDown";run(30)
        assert(token);finish();restored(1);has("wheel exit=signals 0")
    """,
    'unavailable optional input leaves Home manual exit': """
        pc.WasInputKeyJustReleased=function()error("unsupported")end
        enterEye();press("Right");finish();restored(1);has("wheel exit=signals 0")
    """,
}

for source,event in {
    'axis':'axis=-1;button="MouseScrollDown";released="MouseScrollDown"',
    'buttons':'button="MouseScrollDown";released="MouseScrollDown"',
    'release':'released="MouseScrollDown"',
    'held':'scrollHeld=true',
}.items():
    CASES['exit once on '+source] = (
        'preview();press("Home");'+event+';run(1);axis=0;button=nil;released=nil;scrollHeld=false;'
        'run(25);assert(not token);finish();done();has("wheel exit=signals 1 last '+source+'")')
