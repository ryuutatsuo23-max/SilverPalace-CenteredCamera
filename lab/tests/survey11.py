"""Survey 11 camera regression scenarios."""
import survey10 as ten
from engine import require

def six_rows(case):
    return (case.replace(' / 5"', ' / 6"').replace('#buttons==6', '#buttons==7')
            .replace('386*1.2', '424*1.2').replace('#buttons==12', '#buttons==14')
            .replace('buttons[7].parent', 'buttons[8].parent')
            .replace('press("Up");assert(labels[">  Body preview"]',
                     'press("Up");press("Up");assert(labels[">  Body preview"]')
            .replace('press("Down");press("Left");finish();has("marks=1 row=1")',
                     'press("Down");assert(labels[">  Shoulder view"] and labels["6 / 6"]);'
                     'press("Down");press("Left");finish();has("marks=1 row=1")'))

EXT = """
    local begin=actual.EnableStateEntryPointModify
    local stop=actual.StopStateEntryPointModify
    sideStarts,sideStops=0,0
    function actual:EnableStateEntryPointModify(ep,tag,cfg,priority)
        local b=cfg.BoneOverrideConfig
        if b.bSpringArmLengthOverride and b.SpringArmLength==1 then
            return begin(self,ep,tag,cfg,priority)
        end
        assert(not token and not headHidden and not body.bHiddenInGame and not hair.bHiddenInGame)
        assert(ep==7 and tag==0 and priority==0 and not cfg.bZoomResetEnabled)
        assert(b.bSocketOffsetOverride and b.bYawLimitOverride and b.bPitchLimitOverride)
        assert(b.SocketOffset.Y==0 or b.SocketOffset.Y==(indoors and 24 or 40))
        if not b.bSpringArmLengthOverride then
            assert(b.bCameraFOVOverride==false and b.bActorOffsetOverride==false)
            assert(b.SocketOffset.Y~=0 and b.SocketOffset.Z==bone.SocketOffset.Z)
            sideStarts=sideStarts+1
            if rejectSide then error("side rejected") end
            token={side=true}
            if not ignoreSide then bone.SocketOffset.Y=b.SocketOffset.Y end
            return token
        end
        assert(b.bCameraFOVOverride and b.CameraFOV>=60 and b.CameraFOV<=90)
        corrections=corrections+1
        token={regular=true}
        normalView(b.SpringArmLength,b.CameraFOV)
        bone.SocketOffset.Y=b.SocketOffset.Y
        return token
    end
    function actual:StopStateEntryPointModify(h)
        if h.side then
            if h~=token then badStop=true;return false end
            token=nil;sideStops=sideStops+1;bone.SocketOffset.Y=0
            return true
        end
        return stop(self,h)
    end
    function pulse(n)
        axis=n;run(1);axis=0;run(32)
    end
    function at(length,fov,side)
        assert(math.abs(bone.SpringArmLength-length)<.01 and math.abs(angle-fov)<.01,report)
        assert(math.abs(bone.SocketOffset.Y-(side or 0))<.01 and not badStop)
    end
    function sideOn()
        menu(6);press("Right");run(60)
        assert(token and token.side and sideStarts==1,report)
    end
    function cross(room,length,fov)
        indoors=room;shift=length;shiftFov=fov;normalView(length,fov)
    end
"""

CASES = {
    'first inward step starts at the displayed outdoor stop': """
        baseline(346.4,70.56);preview();shift=399.377;shiftFov=73;notch();run(40)
        at(346.4,70.56);assert(not headHidden and hides==shows)
        pulse(1);at(172.8,63.12);pulse(1);at(100,60);pulse(1);at(100,60)
        pulse(-2);at(346.4,70.56);pulse(-1);at(553.6,79.44);pulse(-1);at(727.2,86.88)
        shift=800;shiftFov=90;pulse(-1);at(800,90)
        assert(not token and releases==corrections);finish();done()
    """,
    'corrected close step out restores head and yields at wide': """
        preview();drift();pulse(-1);at(172.8,63.12)
        assert(shows==1 and hides==1 and not unsafe and corrections==2)
        shift=800;shiftFov=90;pulse(-5);finish();done()
        assert(releases==2);has("wheel exit=signals 1 last axis");has("steps=2")
    """,
    'indoor corrected 169.44 follows release-only then held inward and quick reverse': """
        baseline(169.44,80,true);enterEye();shift=177.828;notch();run(50);at(169.44,80)
        released="MouseScrollUp";run(1);released=nil;run(30);at(160.56,80)
        scrollUp=true;run(40);scrollUp=false;run(20);at(153.12,80)
        pulse(1);at(150,80);pulse(1);at(146.88,80);pulse(3);at(123.12,80)
        pulse(1);at(120,80);pulse(-1);at(123.12,80);finish();restored(1)
        assert(corrections==releases);has("extra 2")
    """,
    'extra key value only with Home closed and no second signal on a trailing release': """
        enterEye();press("Home");shift=172.8
        function pc:GetInputAnalogKeyState(k)return k.KeyName=="MouseScrollDown" and 1 or 0 end
        run(1);function pc:GetInputAnalogKeyState()return 0 end
        run(1);released="MouseScrollDown";run(1);released=nil;run(65)
        at(100,60);finishFix();has("wheel exit=signals 1 last button value")
    """,
    'short key duration without an axis': """
        enterEye();function pc:GetInputKeyTimeDown(k)return k.KeyName=="MouseScrollDown" and .01 or 0 end
        run(40);finish();restored(1);has("wheel exit=signals 1 last duration")
    """,
    'corrected wheel input never sampled with cursor and no trailing rebound': """
        enterEye();drift();pc.bShowMouseCursor=true;run(10)
        local n=reads;axis=-1;run(90);assert(n==reads);axis=0;pc.bShowMouseCursor=false;run(25)
        at(100,60);axis=-1;run(1);axis=0;run(1);released="MouseScrollDown";run(1)
        released=nil;run(40);at(172.8,63.12);finish();restored(1);assert(corrections==releases)
    """,
    'unmatched fractional baseline yields on next notch': """
        baseline(553.6375,79.421);enterEye();tilt=-78;shift=720;shiftFov=88;notch();run(120)
        assert(token.regular and bone.SpringArmLength==saved and angle==fovSaved)
        pulse(1);assert(not token);finishFix()
    """,
    'held correction changing shoulder swaps a single handle': """
        enterEye();drift();press("Up");press("Right");run(40);at(100,60,40)
        pulse(-1);at(172.8,63.12,40);press("Right");run(40);at(172.8,63.12)
        finish();restored(1);assert(corrections==releases and sideStarts==0)
    """,
    'doorway keeps the same eye in both directions and remembers source zoom': """
        baseline(346.4,70.56);preview();speed=114;indoors=true;run(60)
        assert(headHidden and token and shows==0 and stops==0 and hides==1)
        indoors=false;run(60);assert(shows==0 and stops==0);notch();run(90)
        finish();done();has("doorway=kept 2");has("zoom return=matched saved=346.400")
    """,
    'seamless departure never writes an indoor zoom outdoors': """
        baseline(180,80,true);preview();indoors=false;run(50)
        assert(headHidden and token and stops==0);shift=800;shiftFov=90;notch();run(120)
        finish();done();assert(corrections==0);at(800,90)
    """,
    'dropped eye restores before one validated indoor reentry with preview': """
        preview();cross(true,180,80);run(4);assert(stops==1 and not headHidden and not hair.bHiddenInGame)
        run(65);assert(starts==2 and hides==2 and headHidden and not unsafe)
        notch();run(60);finish();restored(2);assert(shows==2 and not headHidden and not unsafe)
        has("doorway=kept 0 retries 1 resumed 1");has("zoom return=matched saved=180.000")
    """,
    'late lens reset after an indoor flag and same character': """
        enterEye();indoors=true;run(6);cross(true,150,80);run(70)
        assert(starts==2 and stops==1 and body.bHiddenInGame and hides==0)
        finish();restored(2);has("doorway=kept 1 retries 1 resumed 1")
    """,
    'early camera change before outdoor flag keeps body preview only after confirmed door': """
        baseline(180,80,true);preview();shift=800;shiftFov=90;normalView(800,90)
        run(7);assert(not token and not headHidden and shows==1)
        indoors=false;run(55);assert(headHidden and token and hides==2)
        notch();run(90);finish();restored(2);assert(shows==2 and not unsafe)
        has("zoom return=matched saved=800.000");has("doorway=kept 0 retries 1 resumed 1")
    """,
    'unrelated eye loss cannot restart on a later door': """
        preview();normalView(180,80);run(45);assert(stops==1 and not headHidden)
        cross(true,180,80);run(140);finish();done()
        has("doorway=kept 0 retries 0 resumed 0");has("last=left eye view")
    """,
    'actual exit after seamless door without baseline clears old zoom reading': """
        enterEye();notch();run(100);press("Right");run(40);indoors=true;run(30)
        shift=150;shiftFov=80;notch();run(90);finish();restored(2)
        has("zoom return=native saved=- measured=-");at(150,80)
    """,
    'fast mixed pulses while correcting and two separate release-only steps': """
        baseline(346.4,70.56);enterEye();shift=399.377;shiftFov=73;notch();run(40)
        released="MouseScrollUp";run(1);released=nil;run(1)
        released="MouseScrollUp";run(1);released=nil;run(30);at(100,60)
        axis=-1;run(2);axis=0;button="MouseScrollDown";run(1);button=nil;run(35)
        at(346.4,70.56);finish();restored(1);assert(corrections==releases)
    """,
    'manual toggle cancels transition': """
        enterEye();cross(true,270,85);run(8);press("Right");cross(true,150,80);run(120)
        finish();restored(1);has("last=menu")
    """,
    'wheel cancels transition': """
        enterEye();cross(true,270,85);run(8);notch();cross(true,150,80);run(120)
        finish();restored(1);has("wheel exit=signals 1")
    """,
    'never acquire meshes with cursor during delayed room response': """
        preview();cross(true,180,80);pc.bShowMouseCursor=true;run(150)
        assert(not token and not headHidden and not hair.bHiddenInGame)
        pc.bShowMouseCursor=false;run(100);finish();done()
    """,
    'one ignored recovery does not keep retrying': """
        preview();ignored=true;cross(true,180,80);run(280)
        assert(not headHidden and hides==1 and shows==1)
        finish();restored(2);has("last=no eye response")
    """,
    'outdoor shoulder leaves regular wheel and look alone': """
        sideOn();at(100,60,40);bone.SpringArmLength=346.4;angle=70.56;pulse(-1);at(346.4,70.56,40)
        assert(not headHidden and body.changes==0)
        press("Right");run(40);at(346.4,70.56);assert(not token and sideStops==1)
        finish();restored(0)
    """,
    'shoulder pauses for eye and resumes on indoor exit': """
        sideOn();press("Down");enterEye();assert(sideStops==1 and body.bHiddenInGame)
        indoors=true;run(35);shift=180;shiftFov=80;notch();run(110);at(180,80,24)
        assert(sideStarts==2 and not body.bHiddenInGame);finish();restored(1);assert(sideStops==2)
    """,
    'shoulder changes area and keeps the model visible': """
        sideOn();cross(true,150,80);run(65);at(150,80,24);assert(sideStops==1 and sideStarts==2)
        cross(false,800,90);run(80);at(800,90,40);finish();restored(0);assert(sideStops==3)
    """,
    'shoulder stays off if binding rejects': """
        rejectSide=true;menu(6);press("Right");run(200);finish();restored(0)
        assert(sideStarts==1 and body.changes==0);has("shoulder=Off")
    """,
    'ignored shoulder backs off after one request': """
        ignoreSide=true;menu(6);press("Right");run(200);finish();restored(0)
        assert(sideStarts==1 and sideStops==1);has("shoulder=Off");has("last=offset unavailable")
    """,
}

for reason,event in {
    'aim':'aim=true', 'combat':'state=2', 'dialogue':'cam.bDialogueCameraActive=true',
    'film':'pc.bCinematicMode=true', 'Observe':'observe=true', 'menu':'state=3',
    'mount':'ride()', 'pawn':'pc.Pawn=makePawn(84)',
}.items():
    CASES['no doorway restart across '+reason] = (
        'preview();cross(true,180,80);run(4);'+event+';run(50);finish();done()')
    CASES['shoulder yields on '+reason] = (
        'sideOn();'+event+';run(45);assert(not token and sideStops==1);finish();restored(0)')

def scenarios():
    # Keep old tests executable against their own archived packages. The five
    # changed expectations below have dedicated Survey 11 replacements above.
    nine = ten.nine
    cases = nine.eight.scenarios()
    cases.update({k:nine.eight.seven.SETUP+nine.eight.RIG+nine.LOOK+v for k,v in nine.CASES.items()})
    cases.update({k:ten.RIG+v for k,v in ten.CASES.items()})
    for key in ('indoor entry releases, returning outside never auto starts',
                'preview restore on indoor', 'leave room mid-preview then re-enter outside only by choice',
                '09 close-up drift, preview and manual scroll after correction',
                'partial zoom preserves fractions and restores FOV independently of pitch'):
        del cases[key]
    cases['safe refusal for indoor'] = cases['safe refusal for indoor'].replace('last=indoor"', 'last=indoor settling"')
    for key in ('preview stays opt-in and third-person clicks never arm it',
                'manual body off rehides before unmasking and keeps first person',
                'wheel release clears preview, next entry is private again',
                'indoor moving, body preview, Alt and manual exit'):
        cases[key] = cases[key].replace('press("Down")', 'press("Down");press("Down")')
    key = 'optional exit and readout survive closing Home'
    cases[key] = cases[key].replace('press("Down");press("Down");press("Right");finish()',
                                    'press("Down");press("Down");press("Down");press("Right");finish()')
    require(not cases.keys() & CASES.keys(), 'Duplicate scenario')
    cases.update({k:ten.RIG+EXT+v for k,v in CASES.items()})
    # The pointer fixture already owns a panel, so only add the later mocks.
    pointer = nine.eight.five_rows(nine.eight.seven.POINTER)+nine.eight.RIG+nine.LOOK
    extra = ten.RIG.split(nine.LOOK,1)[1]
    cases['Alt-click shoulder with no acquisition until release'] = pointer+extra+EXT+"""
        cursorOn();click(6,true);assert(sideStarts==0 and labels[">  Shoulder view"])
        pc.bShowMouseCursor=false;run(60);at(100,60,40)
        cursorOn();click(6,true);pc.bShowMouseCursor=false;run(60);assert(sideStops==1)
        finish();restored(0);has("clicks=2")
    """
    return {k:'wheelUpFixture=true;'+six_rows(v) for k,v in cases.items()}
