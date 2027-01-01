"""Survey 21 camera regression scenarios."""
import fixtures as suite
import survey20 as previous
from engine import require

DOORS = {
    'Survey 20 restaurant, return at natural -30 after two visits': """
        transition(false,0,800,-30,90)
        indoors=true
        for i=1,16 do
            local u=i/16
            frame(800-620*u,-30+10*u,90-10*u)
            right(-30+10*u);assert(token.horizontal and targets==1 and endedTargets==0)
        end
        run(40);right(-20);heading=165;run(12);right(-20)
        assert(token.lockZ==-20 and endedTargets==1)
        for i=1,3 do
            indoors=i==2
            local z=indoors and -20 or -30
            frame(438.7,-25,84.2);run(4);right(bone.SocketOffset.Z)
            assert(token.horizontal)
            frame(indoors and 180 or 800,z,indoors and 80 or 90)
            run(45);right(z)
            if i<3 then heading=heading+165;run(12);right(z) end
        end
        shoulderOff(false);at(800,90,0);closeView(1)
        has("native=-30.00 before=-30.00 after=-30.00")
        has("shoulder doors=kept 1 converted 3 fallback 0")
    """,
    'ordinary shoulder can cross and return without a pawn change': """
        baseline(800,90);bone.SocketOffset.Z=-30;sideOn()
        indoors=true;frame(440,-24,85);run(10);assert(token.horizontal)
        frame(180,-20,80);run(40);right(-20)
        indoors=false;frame(800,-30);run(40);right(-30)
        assert(targets==1 and endedTargets==0)
        press("Right");run(60);at(800,90,0);closeView(0)
        has("before=-30.00 after=-30.00")
    """,
    'doorway target is not borrowed from another camera': """
        baseline(800,90);sideOn()
        occupied={X=5,Y=4,Z=3};bone.TargetOffset=occupied
        indoors=true;frame(180,-20,80);run(60)
        assert(token.side and targets==0 and sideStarts==1 and bone.TargetOffset==occupied)
        closeView(0);has("shoulder doors=kept 0 converted 0 fallback 1")
    """,
    'corrected zoom releases distance and FOV at the door': """
        transition(false,0,800,-30,90)
        press("Up");press("Up");press("Right");run(20);pulse(1)
        assert(token.regular);indoors=true;run(4)
        assert(token.horizontal and releases==corrections)
        frame(180,-20,80);run(45);right(-20);closeView(1)
    """,
    'crossing with ignored target falls back only once': """
        baseline(800,90);sideOn();ignoredTarget=true
        indoors=true;frame(180,-20,80);run(6);frame(180,-20,80);run(80)
        assert(targets==1 and endedTargets==1 and sideStarts==3)
        right(-20);indoors=false;frame(800,-30);run(45)
        assert(targets==1 and sideStarts==3);closeView(0)
    """,
    'slight steering while crossing never clears the shoulder': """
        transition(false,0,800,-30,90);indoors=true
        for i=1,16 do
            heading=i/2
            frame(800-620*i/16,-30+10*i/16,90-10*i/16)
            assert(token.horizontal and targets==1 and endedTargets==0)
        end
        run(45);right(-20);assert(endedTargets==1 and token.lockZ==-20)
        shoulderOff(false);closeView(1)
    """,
    'shoulder off mid crossing is final': """
        baseline(800,90);sideOn()
        indoors=true;frame(450,-27,86);run(6);assert(token.horizontal)
        press("Right");frame(180,-20,80);run(60)
        assert(not token and targets==endedTargets)
        at(180,80,0);closeView(0)
    """,
    'disabled shoulder never borrows a target': """
        baseline(800,90);indoors=true;frame(180,-20,80);run(50)
        indoors=false;frame(800,-30);run(50)
        assert(not token and targets==0);closeView(0)
    """,
}

for event in ['cam.bDialogueCameraActive=true', 'state=2', 'observe=true', 'aim=true']:
    DOORS['doorway handoff releases on '+event] = """
        baseline(800,90);sideOn()
        indoors=true;frame(180,-20,80);run(10);assert(token.horizontal)
    """ + event + ';run(15);assert(not token and endedTargets==1);closeView(0)'

def scenarios():
    cases = {k:v.replace('SURVEY 20', 'SURVEY 21') for k,v in previous.scenarios().items()}
    # right() checks the full projected offset. Y in the socket itself
    # now remains zero during a straight crossing with a horizontal target.
    case = 'doorway keeps the incoming indoor height'
    require('at(180,80,32)' in cases[case], 'Check prior indoor test')
    cases[case] = cases[case].replace('at(180,80,32)', 'at(180,80,0);assert(token.horizontal)')
    require(not cases.keys() & DOORS.keys(), 'Duplicate scenario')
    # In 20 the mock first populated TargetOffset on a handle release.
    # Real on-foot presets also expose the zero vector on initial spawn.
    rig = previous.RIG + '\n    bone.TargetOffset=neutral()\n'
    cases.update({k:rig+v for k,v in DOORS.items()})
    return cases

PHOTO = """
    closeView();enter();run(10);eye=189;run(60);covered()
    local function gap()
        mod.OnCoreTick(obj,.4);unheld()
    end
"""

CASES = {
    'one long frame in a proven detached visit': PHOTO + """
        gap();run(1);unheld();run(145);covered()
        status("photo interruptions=1 first timing last timing resumed 1")
        leave();stop()
    """,
    'short lens dropout only recovers the same scene': PHOTO + """
        eye=0/0;run(1);unheld();eye=190;run(145);covered()
        status("photo interruptions=1 first no lens last no lens resumed 1")
        leave();stop()
    """,
    'positioning needs new movement after the original pawn detaches': PHOTO + """
        pc.bShowMouseCursor=true;pc.Pawn=localGuy;run(6);unheld()
        pc.Pawn=nil;run(6);unheld();eye=203;run(145);covered()
        status("resumed 1");pc.bShowMouseCursor=false;leave();stop()
    """,
    'no motion after temporary pawn return': PHOTO + """
        pc.bShowMouseCursor=true;pc.Pawn=localGuy;run(6);unheld()
        pc.Pawn=nil;run(50);unheld();eye=205;run(145);unheld()
        status("resumed 0");stop()
    """,
    'stale timing cannot rearm': PHOTO + """
        mod.OnCoreTick(obj,1.1);unheld();run(50);eye=203;run(145);unheld()
        status("resumed 0");stop()
    """,
    'a missing lens cannot extend the window': PHOTO + """
        gap();eye=0/0;run(50);eye=199;run(145);unheld()
        status("resumed 0");stop()
    """,
    'recovery does not cross exploration visits': PHOTO + """
        gap();leave();run(60);solid()
        enter();run(10);eye=201;run(150);covered()
        status("resumed 0");leave();stop()
    """,
    'panel scan at entry cannot hide a new map during a quick interruption':
        PHOTO.replace('189;run(60)', '189;run(12)') + """
        gap();widget("UMG_WorldMap_PC_C");run(150);unheld()
        assert(scans>=1 and scans<=4);status("resumed 0");stop()
    """,
    'exiting with an unresolved interruption leaves no active edits': PHOTO + """
        gap();run(1);unheld();stop();unheld()
    """,
    'one quiet minute in animated F6 needs no recovery': PHOTO + """
        run(3600);covered();status("photo starts=1");status("photo interruptions=0")
        leave();stop()
    """,
    'frozen F6 retains the separate walking detector': """
        counter(true);run(155);approach(535);run(150);covered()
        status("frozen check=active");status("photo interruptions=0")
        pc.bShowMouseCursor=false;leave();stop()
    """,
    'steep camera separates confirmed views from a 95 degree attack': """
        fight(81);run(24);protected()
        fov=95;run(3);clear();tilt=5;fov=80;run(4);clear()
        state=1;run(155);solid();stop()
        has("steep combat=peak 81.0 protected 19 settling 5 blocked 3")
        has("last special lens input 81.0 view ? fov 95.0")
    """,
    'view diverged at the low angle, no change to the fade gate': """
        fight(82);run(12);protected()
        tilt=42;control=82;run(1);clear();tilt=0;control=0;run(150);stop()
        has("blocked 1 last view diverged input 82.0 view 42.0 fov 80.0")
    """,
    'ordinary fight does not count as a steep check': """
        fight(50);run(35);protected();state=1;run(120);solid();stop()
        has("steep combat=unseen")
    """,
}

for reason, event, restore in [
    ('different world','local saved=world;world={}', 'world=saved'),
    ('cinematic','pc.bCinematicMode=true','pc.bCinematicMode=false'),
    ('dialogue','cam.bDialogueCameraActive=true','cam.bDialogueCameraActive=false'),
    ('Observe','observe=true','observe=false'),
    ('nonlocal controller','remote=true','remote=false'),
    ('different manager','pc.PlayerCameraManager=nil','pc.PlayerCameraManager=manager'),
    ('inactive flag','cam.bPhotoCameraActive=false','cam.bPhotoCameraActive=nil'),
    ('unrelated target','target.label="Map"','target.label="SPCameraManagerProxyActor"'),
    ('large camera cut','eye=1000','eye=190'),
    ('other UI state','state=9','state=3'),
]:
    CASES['no recovery after '+reason] = PHOTO + 'gap();' + event + """
        ;run(4);unheld()
    """ + restore + ';eye=202;run(150);unheld();status("resumed 0");stop()'
