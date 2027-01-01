"""Survey 12 camera regression scenarios."""
import survey11 as eleven
from engine import require

SIDE = eleven.EXT.replace('b.SocketOffset.Y==(indoors and 24 or 40)',
                          '(b.SocketOffset.Y>=24 and b.SocketOffset.Y<=40)')

RIG = eleven.six_rows(eleven.ten.RIG + SIDE)

TIMERS = """
    local lib=UE.UKismetSystemLibrary or {}
    UE.UKismetSystemLibrary=lib
    pc.bShowMouseCursor=false
    frameID,arms,clears=0,0,0
    function lib.GetFrameCount() return frameID end
    function lib.K2_SetTimerDelegate(delegate,period,loop,once)
        if timer or delegate[1]~=pc or not loop or not once or period<.004 then invalidTimer=true end
        arms=arms+1
        timer={fn=delegate[2]}
        return timer
    end
    function lib.K2_ClearTimerHandle(owner,handle)
        if owner~=pc or handle~=timer then invalidTimer=true end
        clears=clears+1
        timer=nil
    end
    function between(n)
        frameID=frameID+1
        assert(timer and not invalidTimer,report)
        axis=n
        timer.fn(pc)
        timer.fn(pc)
        axis=0
    end
    function clean()
        assert(not timer and arms==clears and not invalidTimer)
    end
"""

CASES = {
    'two missing pulses then Home restores the saved middle view': """
        baseline(346.4,70.56);enterEye();shift=727.2;shiftFov=86.88
        press("Right");run(90);at(346.4,70.56);finishFix()
        has("manual restores 1");has("wheel exit=signals 0")
    """,
    'manual exit with wheel exit disabled leaves native zoom alone': """
        enterEye();press("Down");press("Right");press("Up")
        shift=172.8;shiftFov=63.12;press("Right");run(100)
        at(172.8,63.12);finish();restored(1);assert(corrections==0)
    """,
    'middle inward notch follows a monotone curve and reaches its target': """
        baseline(346.4,70.56);enterEye();shift=383.546;shiftFov=72.152;notch();run(55)
        at(346.4,70.56);axis=1;run(1);axis=0
        local x=346.4
        for i=1,35 do
            run(1);local y=bone.SpringArmLength
            assert(y<=x+.001 and x-y<50 and y>=172.799 and not badStop)
            assert(math.abs(angle-(60+30*(y-100)/700))<.02)
            x=y
        end
        at(172.8,63.12);assert(corrections>=5 and corrections<=12)
        finish();restored(1);assert(releases==corrections)
    """,
    'rapid reversal retargets from the actual shot': """
        enterEye();drift();axis=-2;run(1);axis=0;run(9)
        local x=bone.SpringArmLength;assert(x>100 and x<346.4)
        axis=1;run(1);axis=0;run(35);at(172.8,63.12)
        finish();restored(1);assert(releases==corrections)
    """,
    'native zoom and FOV remain free during both shoulder blends': """
        sideOn()
        for _,room in ipairs({true,false}) do
            indoors=room
            local y=bone.SocketOffset.Y
            local changes=0
            for i=1,38 do
                bone.SpringArmLength=room and 180 or 100
                angle=room and 80 or 60
                run(1)
                local v=bone.SocketOffset.Y
                assert(v>=24 and v<=40 and math.abs(v-y)<4)
                assert((room and v<=y) or (not room and v>=y))
                if y~=v then changes=changes+1 end
                y=v
                at(room and 180 or 100,room and 80 or 60,v)
            end
            assert(changes>=5 and changes<=11 and y==(room and 24 or 40))
        end
        finish();restored(0);assert(sideStarts==sideStops);has("shoulder 2 updates")
    """,
    'walk back before the shoulder finishes changing': """
        sideOn();indoors=true;run(10);assert(bone.SocketOffset.Y>24 and bone.SocketOffset.Y<40)
        indoors=false;run(45);at(100,60,40);finish();restored(0);assert(sideStarts==sideStops)
    """,
    'shoulder crossing releases held zoom with no centered frame': """
        enterEye();drift();press("Up");press("Right");run(40);at(100,60,40)
        shift=180;shiftFov=80;indoors=true
        for i=1,42 do
            run(1);assert(bone.SocketOffset.Y>=24 and bone.SocketOffset.Y<=40)
        end
        at(180,80,24);assert(token.side and releases==corrections)
        finish();restored(1);assert(sideStarts==sideStops)
    """,
    'ignored shoulder blend stops after the first missing response': """
        sideOn();ignoreSide=true;indoors=true;run(180)
        assert(not token and sideStarts==2 and sideStops==2)
        finish();restored(0);has("last=offset unavailable")
    """,
    'zoom motion pauses across cursor frames': """
        enterEye();drift();axis=-3;run(1);axis=0;run(8)
        local x=bone.SpringArmLength;assert(x>100 and x<553.6)
        pc.bShowMouseCursor=true;run(120);assert(bone.SpringArmLength==x)
        pc.bShowMouseCursor=false;run(1);assert(bone.SpringArmLength<553.6)
        run(50);at(553.6,79.44);finish();restored(1);assert(releases==corrections)
    """,
    'indoor Home recovery for a missed exit': """
        baseline(169.44,80,true);enterEye();shift=177.8;shiftFov=80
        press("Right");run(90);at(169.44,80);finishFix();has("manual restores 1")
    """,
    'a fast roll visibly advances before the last pulse and releases at wide': """
        enterEye();drift();shift=800;shiftFov=90
        for i=1,5 do
            axis=-1;run(1);axis=0;run(3)
            if i==4 then assert(bone.SpringArmLength>100 and bone.SpringArmLength<727.2) end
        end
        run(40);at(800,90);assert(not token and corrections==releases and corrections<=22)
        finish();restored(1)
    """,
    'unconfirmed release interrupts the blend before another request': """
        enterEye();drift();retryFix=true;pulse(-1);assert(not token and releases==1);finishFix()
    """,
}

SAMPLES = {
    'timer catches a wheel pulse between navigation updates and restores body': """
        preview();between(-1);assert(headHidden and token and not token.regular)
        run(50);finish();done();clean();has("wheel exit=signals 1 last timer");has("recovered 1")
    """,
    'two distinct timer samples between ticks advance a correction twice': """
        baseline(346.4,70.56);enterEye();shift=383.546;shiftFov=72.152;notch();run(50)
        between(1);between(1);run(36);at(100,60)
        finish();restored(1);clean();has("foot in=2 out=1")
    """,
    'one pulse in both samplers is counted only once': """
        enterEye();drift();between(-1);axis=-1;run(1);axis=0;run(40);at(172.8,63.12)
        finish();restored(1);clean();has("paired 1");has("foot in=0 out=2")
    """,
    'primary pulse echoed by timer cannot advance twice': """
        enterEye();drift();axis=-1;run(1);axis=0;between(-1);run(45)
        at(172.8,63.12);finish();restored(1);clean();has("paired 1")
    """,
    'timer samples ignored across Alt and obsolete callbacks': """
        enterEye();local old=timer;pc.bShowMouseCursor=true;between(-1);run(12);clean()
        pc.bShowMouseCursor=false;run(15);axis=-1;old.fn(pc);axis=0;run(20)
        assert(body.bHiddenInGame);press("Right");run(10);finish();restored(1);clean()
        has("wheel exit=signals 0")
    """,
    'timer is not needed for a controller delta': """
        enterEye();function pc:GetMouseWheelDelta() return -1 end
        run(1);pc.GetMouseWheelDelta=nil;run(30);finish();restored(1);clean()
        has("wheel exit=signals 1 last delta")
    """,
    'missing timer binding preserves primary wheel controls': """
        UE.UKismetSystemLibrary.K2_SetTimerDelegate=nil
        enterEye();notch();run(30);finish();restored(1);clean();has("wheel sampler=unavailable")
    """,
    'timer refusal never repeatedly binds': """
        local n=0
        UE.UKismetSystemLibrary.K2_SetTimerDelegate=function()n=n+1;error("unsupported")end
        enterEye();run(150);assert(n==1);notch();run(70);finish();restored(1);clean()
    """,
    'inactive delegate is retired and Home remains usable': """
        enterEye();assert(timer)
        for i=1,70 do frameID=i;run(1) end
        clean();assert(arms==1);press("Right");run(10);finish();restored(1)
        has("wheel sampler=inactive")
    """,
    'discard a pulse after a long gap in navigation samples': """
        enterEye();between(-1);frameID=frameID+25;run(4);assert(token and body.bHiddenInGame)
        between(-1);run(36);finish();clean();restored(1);has("stale 1")
    """,
    'axis and timer press during a short run of fast pulses': """
        enterEye();drift()
        for i=1,3 do between(-1);axis=-1;run(1);axis=0 end
        run(42);at(553.6,79.44);finish();clean();restored(1);has("paired 3")
    """,
    'timer press alone with the panel closed': """
        enterEye();press("Home");button="MouseScrollDown";between(0);button=nil
        run(50);finish();clean();restored(1);has("wheel exit=signals 1 last timer")
    """,
    'unbound timer after a paused navigation stream': """
        enterEye();frameID=100;timer.fn(pc);clean()
        assert(body.bHiddenInGame);finish();restored(1)
    """,
    'turning wheel exit off disarms sampling': """
        enterEye();assert(timer);press("Down");press("Right");run(3);clean()
        axis=-1;run(1);axis=0;run(12);assert(body.bHiddenInGame)
        finish();restored(1);clean()
    """,
}

for reason,event in {
    'dialogue':'cam.bDialogueCameraActive=true', 'aim':'aim=true', 'combat':'state=2',
    'film':'pc.bCinematicMode=true', 'Observe':'observe=true', 'map':'state=3',
    'mount':'ride()', 'pawn':'pc.Pawn=makePawn(84)',
}.items():
    SAMPLES['release all during zoom blend on '+reason] = (
        'enterEye();drift();axis=-1;run(1);axis=0;run(6);assert(timer and token);'
        +event+';run(24);clean();assert(not token and corrections==releases);finish();restored(1)')
    CASES['release during shoulder blend on '+reason] = (
        'sideOn();indoors=true;run(8);'+event+';run(15);assert(not token and sideStarts==sideStops);'
        'finish();restored(0)')

def scenarios():
    cases = eleven.scenarios()
    # Survey 11 expected one swap per stop. Each new trajectory must instead
    # use a bounded sequence of non-overlapping handles and release all of them.
    for k,case in cases.items():
        case = case.replace(eleven.EXT, SIDE)
        if k == 'corrected close step out restores head and yields at wide':
            case = case.replace('and corrections==2)', 'and corrections>2 and corrections<=12)')
            case = case.replace('assert(releases==2)', 'assert(releases==corrections and releases<=24)')
        if k == 'shoulder changes area and keeps the model visible':
            case = case.replace('sideStops==1 and sideStarts==2','sideStops>=4 and sideStarts==sideStops+1')
            case = case.replace('sideStops==3','sideStops==sideStarts and sideStarts<=23')
        cases[k] = case
    require(not cases.keys() & (CASES.keys() | SAMPLES.keys()), 'Duplicate case')
    cases.update({k:'wheelUpFixture=true;'+RIG+v for k,v in CASES.items()})
    cases.update({k:'wheelUpFixture=true;'+RIG+TIMERS+v for k,v in SAMPLES.items()})
    return cases
