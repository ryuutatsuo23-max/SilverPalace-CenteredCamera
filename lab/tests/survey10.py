"""Survey 10 camera regression scenarios."""
import survey09 as nine
from engine import require

RIG = nine.eight.seven.SETUP + nine.eight.RIG + nine.LOOK + """
    corrections,releases=0,0
    local originalEnable=actual.EnableStateEntryPointModify
    local originalStop=actual.StopStateEntryPointModify
    function normalView(length,fov)
        bone.SpringArmLength=length;angle=fov
        bone.ActorOffset={X=0,Y=0,Z=35}
        bone.SocketOffset={X=0,Y=0,Z=-17.5}
        eyeX=12-length
    end
    function baseline(length,fov,room)
        indoors=room==true
        saved,fovSaved=length,fov
        normalView(length,fov)
    end
    baseline(100,60)
    function actual:EnableStateEntryPointModify(ep,tag,cfg,priority)
        local b=cfg.BoneOverrideConfig
        if b.SpringArmLength==1 then
            local h=originalEnable(self,ep,tag,cfg,priority)
            if not ignored then
                if bone.ActorOffset then bone.ActorOffset.Z=60 end
                bone.SocketOffset.Z=0
                bone.SpringArmLength=1;angle=90
            end
            return h
        end
        corrections=corrections+1
        assert(not token and not headHidden and not body.bHiddenInGame and not hair.bHiddenInGame)
        assert(ep==7 and tag==0 and priority==0 and not cfg.bZoomResetEnabled)
        assert(b.bSpringArmLengthOverride and b.SpringArmLength==saved and b.bCameraFOVOverride
            and b.CameraFOV==fovSaved and b.bSocketOffsetOverride and b.SocketOffset.Z==-17.5)
        assert(b.bYawLimitOverride and b.bPitchLimitOverride and b.bIsRelativeYawLimit==false)
        if noActor then assert(not b.bActorOffsetOverride)
        else assert(b.bActorOffsetOverride and b.ActorOffset.Z==35) end
        if rejectFix then error("rejected") end
        token={regular=true}
        if not ignoreFix then normalView(b.SpringArmLength,b.CameraFOV) end
        return token
    end
    function actual:StopStateEntryPointModify(h)
        if h.regular then
            if h~=token then badStop=true;return false end
            if retryFix then retryFix=false;return false end
            releases=releases+1;token=nil
        else
            if not originalStop(self,h) then return false end
        end
        normalView(shift or saved,shiftFov or fovSaved)
        return true
    end
    function notch()
        axis=-1;run(1);axis=0;run(2)
    end
    function drift()
        shift=172.8;shiftFov=63.12;notch();run(40)
        assert(corrections==1 and token and token.regular and not headHidden and not body.bHiddenInGame,report)
        assert(bone.SpringArmLength==100 and angle==60)
    end
    function finishFix()
        finish();restored(1);assert(corrections==1 and releases==1)
    end
"""

CASES = {
    'one notch saved close-up, no write on matching native return': """
        enterEye();notch();run(90);finish();restored(1);assert(corrections==0)
        has("zoom return=matched saved=100.000 measured=100.000")
    """,
    '09 close-up drift, preview and manual scroll after correction': """
        preview();drift();run(150);has("zoom return=held saved=100.000 measured=100.000 drift=172.800")
        assert(shows==1 and hides==1 and not unsafe and corrections==1)
        axis=-1;run(1);axis=0;run(100);assert(not token and releases==1)
        finishFix();has("zoom return=next scroll");has("wheel exit=signals 1 last axis")
    """,
    'partial zoom preserves fractions and restores FOV independently of pitch': """
        baseline(553.6375,79.421);enterEye();tilt=-78;shift=720;shiftFov=88;notch();run(120)
        assert(token.regular and bone.SpringArmLength==saved and angle==fovSaved)
        axis=1;run(1);axis=0;assert(not token);finishFix()
    """,
    'matching far view and menu exit stay native': """
        baseline(800,90);enterEye();press("Right");run(150)
        finish();restored(1);assert(corrections==0);has("zoom return=matched saved=800.000")
    """,
    'no global input changes, unbound actor offset inherits': """
        noActor=true;bone.ActorOffset=nil;menu(1);press("Right")
        run(120);assert(token and body.bHiddenInGame);drift();finishFix()
    """,
    'native blend approaching saved view does not trigger a correction': """
        baseline(553.6,79.4);enterEye();shift=40;shiftFov=85;notch()
        for i=1,18 do normalView(40+25*i,81);run(1) end
        normalView(saved,fovSaved);run(140);finish();restored(1)
        assert(corrections==0);has("zoom return=matched saved=553.600")
    """,
    'a second intentional wheel movement cancels a pending check': """
        enterEye();notch();run(6);axis=-1;normalView(172.8,63.12);run(2);axis=0;run(100)
        finish();restored(1);assert(corrections==0);has("zoom return=next scroll")
    """,
    'continuous outward scroll yields to regular zoom': """
        enterEye();shift=300;axis=-1;run(20);axis=0;run(100)
        finish();restored(1);assert(corrections==0);has("zoom return=continued scroll")
    """,
    'exit notch followed by Alt restores the model without starting a correction in the background': """
        preview();shift=172.8;axis=-1;run(1);axis=0;pc.bShowMouseCursor=true;run(15)
        done();assert(corrections==0)
        pc.bShowMouseCursor=false;run(60);assert(token and token.regular);finishFix()
    """,
    'release retry never stacks a correction on a live first person handle': """
        enterEye();rejects=1;shift=172.8;notch();run(120)
        assert(not token and not body.bHiddenInGame and corrections==0 and stops==2)
        finish();has("released=1 failures=0")
    """,
    're-enter from a correction then use Home for same saved zoom': """
        enterEye();drift();press("Right");run(50)
        assert(starts==2 and releases==1 and body.bHiddenInGame)
        press("Right");run(60);assert(token.regular and corrections==2 and bone.SpringArmLength==100)
        finish();restored(2);assert(releases==2)
    """,
    'failed correction stops once without hiding anything': """
        enterEye();ignoreFix=true;shift=172.8;notch();run(170);finishFix()
        has("zoom return=correction lost");assert(body.changes==2)
    """,
    'rejected correction leaves normal wheel and body alone': """
        enterEye();rejectFix=true;shift=172.8;notch();run(170);finish();restored(1)
        assert(corrections==1 and releases==0);has("zoom return=request rejected")
    """,
    'retry stop on original correction handle before shutdown': """
        enterEye();drift();retryFix=true;finishFix()
    """,
    'no correction when menu is the exit and no previous hold': """
        enterEye();shift=172.8;press("Right");run(160);finish();restored(1)
        assert(corrections==0);has("zoom return=unconfirmed")
    """,
    'indoor moving, body preview, Alt and manual exit': """
        baseline(150,80,true);preview();speed=501;tilt=-79;run(20)
        pc.bShowMouseCursor=true;run(35);assert(headHidden and token)
        pc.bShowMouseCursor=false;run(30);press("Down");press("Right");run(120)
        finish();done();has("eye area=indoor indoor requests=1 confirmed=1")
        has("zoom return=matched saved=150.000");has("limits indoor")
    """,
    'indoor near stop survives wheel exit and door releases corrected zoom': """
        baseline(120,80,true);enterEye();shift=126;notch();run(45)
        assert(token.regular and bone.SpringArmLength==120 and angle==80)
        indoors=false;run(10);assert(not token);finishFix();has("zoom return=outdoor")
    """,
    'leave room mid-preview then re-enter outside only by choice': """
        baseline(180,80,true);preview();indoors=false;run(50);done()
        baseline(320,69);run(70);assert(not token);press("Down");press("Right");run(80)
        assert(body.bHiddenInGame and hair.bHiddenInGame and not headHidden)
        finish();restored(2);has("indoor requests=1 confirmed=1")
    """,
    'accepted but ignored indoor request never hides meshes': """
        baseline(150,80,true);ignored=true;menu(1);press("Right");run(140)
        finish();restored(1);assert(body.changes==0);has("last=no eye response")
        has("indoor requests=1 confirmed=0")
    """,
    'room blend still outside its range': """
        baseline(320,80,true);menu(1);press("Right");run(100);finish();restored(0)
        has("last=indoor settling")
    """,
    'no correction after context is lost during native blend': """
        enterEye();notch();indoors=true;normalView(180,80);run(130)
        finish();restored(1);assert(corrections==0)
    """,
}

for source, tail in {
    'released':'released="MouseScrollDown"', 'held':'scrollHeld=true', 'button':'button="MouseScrollDown"',
}.items():
    CASES['exit axis followed by '+source+' still corrects the same notch'] = (
        'enterEye();shift=172.8;axis=-1;run(1);axis=0;'+tail+';run(1);'
        'released=nil;button=nil;scrollHeld=false;run(130);assert(token and token.regular,report);'
        'finishFix();has("wheel exit=signals 1 last axis")')

for reason, event in {
    'aim':'aim=true', 'combat':'state=2', 'dialogue':'cam.bDialogueCameraActive=true',
    'cinematic':'pc.bCinematicMode=true', 'Observe':'observe=true', 'menu':'state=3',
    'mount':'ride()', 'pawn':'pc.Pawn=makePawn(84)', 'door':'indoors=true',
}.items():
    CASES['held third-person zoom releases on '+reason] = (
        'enterEye();drift();'+event+';run(15);assert(not token and releases==1);finishFix()')
    if reason != 'door':
        CASES['indoor eye releases on '+reason] = (
            'baseline(180,80,true);preview();'+event+';run(15);assert(not token);finish();done()')
