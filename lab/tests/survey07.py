"""Survey 7 camera regression scenarios."""
import survey06 as six
from engine import require

five = six.previous

BINDINGS = """
    eyeX=-138;bone.SpringArmLength=150;bone.SocketOffset.Z=-25
    starts,stops,checks=0,0,0
    UE.EModifyCameraStateAvailableEPID={VELOCITY_EXPLORE=7}
    UE.EStateModifyTag={BattleFieldModify=0}
    UE.FVector=function(x,y,z)return {X=x,Y=y,Z=z}end
    UE.FSPCameraStateOverrideConfig=function()return {BoneOverrideConfig={}}end
    function actual:IsIndoorCameraActive()checks=checks+1;return indoors==true end
    function actual:EnableStateEntryPointModify(ep,tag,cfg,priority)
        starts=starts+1
        local b=cfg.BoneOverrideConfig
        assert(ep==7 and tag==0 and priority==0 and not token)
        assert(cfg.bZoomResetEnabled==false and b.bSpringArmLengthOverride and b.SpringArmLength==1)
        assert(b.bSocketOffsetOverride and b.SocketOffset.Z==0 and b.SocketOffset.Y==0)
        assert(b.bActorOffsetOverride and b.ActorOffset.Z==60 and b.bCameraFOVOverride and b.CameraFOV==90)
        if not ignored then eyeX=11 end
        token={id=starts}
        return token
    end
    function actual:StopStateEntryPointModify(h)
        stops=stops+1
        if not token or h~=token then badStop=true;return false end
        if stops<=(rejects or 0) then return false end
        eyeX=-138;token=nil
        return true
    end
    local checkEye=enterEye
    function enterEye()
        if not service.w then menu(1)end
        press("Right");checkEye()
        assert(starts==1 and token and not badStop and labels["On"],report)
    end
    function restored(n)
        assert(starts==n and stops==n and not token and not badStop,report)
        assert(not hair.bHiddenInGame and not body.bHiddenInGame)
        untouched()
    end
"""

SETUP = five.EYE + BINDINGS

POINTER = six.BUTTONS.replace('menu(1);local panel=service.w',
    five.EYE.replace('setup();screen();','') + BINDINGS + 'menu(1);local panel=service.w')

CASES = {
    'body diagnostics use only the eligible subset without changing what is hidden': """
        function body:GetName()return "CharacterMesh0" end
        function hair:GetName()return "Hair_01" end
        function invisible:GetName()return "PantsMesh" end
        function other:GetName()return "LegMesh" end
        enterEye();finish();restored(1)
        has("eye candidates=main 1 other body 0 excluded 1")
        has("eye response=before arm 150.0");has("after arm 150.0")
    """,
    'late arrival after cancellation cannot authorize mesh changes': """
        ignored=true;menu(1);press("Right");run(15)
        state=3;run(15);restored(1);state=1;eyeX=11;run(135)
        assert(body.changes==0);finish();restored(1)
    """,
    'lost menu attachment keeps the same request and exit behavior': """
        enterEye();service.w=nil;run(42);assert(service.w and starts==1 and stops==0)
        press("Right");finish();restored(1);has("losses=1")
    """,
    'a missing visibility setter cancels without leaving partial changes': """
        hair.SetHiddenInGame=nil;menu(1);press("Right");run(115);finish()
        restored(1);assert(body.changes==0);has("last=setter unavailable")
    """,
    'camera response outside the expected height does not hide a model': """
        function mgr:GetCameraLocation()return {X=eyeX,Y=0,Z=150}end
        menu(1);press("Right");run(150);finish();restored(1)
        assert(body.changes==0);has("last=no eye response")
    """,
    'regular close view, far view and wall compression are passive': """
        wheelInput();menu(1);axis=1;run(30);axis=0;run(80)
        assert(labels["Off"] and labels["Hold Alt to click a row or drag the title"])
        eyeX=11;run(65);bone.SpringArmLength=800;eyeX=-788;run(65)
        assert(body.changes==0 and checks==0);finish();restored(0)
        has("foot sampled arm=150.0..800.0");has("settings=first person Off wheel exit=On info=Off")
    """,
    'eye toggle is edge triggered and Home leaves the lens alone': """
        menu(1);keys.Right=true;run(140)
        assert(body.bHiddenInGame and starts==1 and bone.SpringArmLength==150)
        has("override=On attempts=1 handles=1 confirmed=1")
        keys.Right=false;run(2);press("Home");run(80);assert(not service.w and body.changes==1)
        press("Home");press("Right");run(25);restored(1);finish()
        has("settings=first person Off");has("restored=2")
    """,
    'default wheel exit works with panel closed and allows fresh entry': """
        wheelInput();enterEye();press("Home");axis=1;run(4);assert(stops==0)
        axis=-1;run(3);axis=0;restored(1);run(20);press("Home");press("Right");run(20)
        assert(starts==2 and body.bHiddenInGame);finish();restored(2)
    """,
    'optional exit and readout survive closing Home': """
        wheelInput();enterEye();press("Down");press("Right");axis=-1;run(4);axis=0
        assert(stops==0 and hair.bHiddenInGame);press("Down");press("Right")
        press("Home");press("Home");run(150);has("wheel exit=Off info=On")
        press("Down");press("Right");press("Down");press("Right");finish()
        has("marks=1 row=1");restored(1)
    """,
    'indoor entry releases, returning outside never auto starts': """
        enterEye();indoors=true;run(8);restored(1)
        press("Right");run(20);assert(labels["Go outdoors on foot to enable"])
        indoors=false;run(125);restored(1);finish()
    """,
    'no eye if the walk camera ignores an accepted request': """
        ignored=true;menu(1);press("Right");run(40);assert(token and body.changes==0)
        run(160);restored(1);finish();has("last=no eye response");has("confirmed=0")
    """,
    'delayed lens gets one request with no early hiding': """
        ignored=true;menu(1);press("Right");run(24)
        assert(token and body.changes==0 and labels["Starting"])
        eyeX=11;run(14);assert(body.bHiddenInGame);finish();restored(1)
    """,
    'abort before a delayed response': """
        ignored=true;menu(1);press("Right");run(4);press("Right");run(95)
        assert(body.changes==0);restored(1);finish()
    """,
    'no global reset after a rejected stop': """
        rejects=10;enterEye();press("Right");run(100);press("Right");run(90)
        assert(starts==1 and stops==3 and not body.bHiddenInGame and not badStop)
        finish();assert(stops==3);has("override=Restart");has("last=release unconfirmed")
    """,
    'one temporary stop failure retries only the owned token': """
        rejects=1;enterEye();press("Right");run(100);finish()
        assert(starts==1 and stops==2 and not token and not badStop and body.changes==2)
    """,
    'mount never acquires the foot camera': """
        ride();menu(1);press("Right");run(120);finish();restored(0)
        assert(checks==0 and body.changes==0)
    """,
    'failed visibility rolls the view back': """
        function hair:SetHiddenInGame()error("rejected")end
        menu(1);press("Right");run(140);finish();restored(1)
        has("last=visibility failed");has("last=hide rejected")
    """,
    'bad return type blocks duplicate requests': """
        function actual:EnableStateEntryPointModify()starts=starts+1;return false end
        menu(1);press("Right");run(10);press("Right");run(120);finish()
        assert(starts==1 and stops==0 and body.changes==0);has("last=no release handle")
    """,
    'throttled cursor stays with the same eye': six.EYE['repeat Alt-Tab with a throttled tick keeps eye without re-hiding'],
    'walk run idle and gentle turn': """
        enterEye();function pc.Pawn:GetVelocity()return pos(speed)end
        for _,v in ipairs({170,701,220,0}) do
            speed=v;heading=v/4;run(145)
            assert(body.bHiddenInGame and hair.bHiddenInGame and hair.changes==1)
            if v>0 then has("eye motion=moving") end
        end
        has("peak speed=701.0");finish();restored(1)
    """,
}

for fault, event in {
    'enum binding':'UE.EStateModifyTag=nil', 'method binding':'actual.StopStateEntryPointModify=nil',
    'config binding':'UE.FSPCameraStateOverrideConfig=function()error("no config")end',
    'indoor binding':'actual.IsIndoorCameraActive=nil', 'indoor':'indoors=true',
    'request rejected':'actual.EnableStateEntryPointModify=function()error("fail")end',
    'view guard':'mgr.PCOwner=scenery', 'baseline obstructed':'eyeX=11',
}.items():
    CASES['safe refusal for '+fault] = event + """
        menu(1);press("Right");run(180);finish();restored(0);assert(body.changes==0)
        has("last=%s")
    """ % fault

for name, case in {**five.FP, **six.EYE}.items():
    if name.startswith(('restore during ', 'background eye releases on ')) and name!='restore during cursor':
        CASES[name] = case+';restored(1)'
    if name.startswith(('destroyed and reparented', 'shutdown ', 'failed restore')):
        CASES[name] = case

MOUSE = {
    'toggle by pointer waits for focus then exits via same button': """
        cursorOn();click(1,true);run(145);has("settings=first person Pending")
        assert(starts==0 and body.changes==0 and labels["Release Alt to switch views"])
        pc.bShowMouseCursor=false;run(35);assert(body.bHiddenInGame)
        cursorOn();click(1,true);restored(1);finish();has("clicks=2")
    """,
    'pending click cancelled by handoff': """
        cursorOn();click(1,true);state=3;run(30)
        pc.bShowMouseCursor=false;state=1;run(140);finish();restored(0)
    """,
    'dragging off cancels and two clicks cancel pending entry': """
        cursorOn();click(1,false);click(1,true);click(1,true)
        pc.bShowMouseCursor=false;run(100);finish();restored(0);has("clicks=2")
    """,
}

def scenarios():
    # Preserve the old row and input tests with their new labels and mark shortcut.
    cases = {}
    for name, case in {**five.COMMON, **six.POINTER}.items():
        script = (six.BUTTONS if name in six.POINTER else '') + case
        cases[name] = (script.replace('Camera distance','First person').replace('Shoulder offset','Scroll out to exit')
                       .replace('Measured side','Show camera info').replace('press("Right")','press("Left")'))
    cases.update({k:SETUP+v for k,v in CASES.items()})
    cases.update({k:POINTER+v for k,v in MOUSE.items()})
    return cases
