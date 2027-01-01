"""Survey 25 camera regression scenarios."""
import survey24 as previous
from engine import require
from survey24 import suite, twenty, doors, photo, RIG, LEAN

CASES = {
    'cursor without a reset never takes over a matching native stop': """
        zoomData="CZ1 34640 0";baseline(346.4,70.56);run(150)
        pc.bShowMouseCursor=true;run(60);pc.bShowMouseCursor=false;run(120)
        assert(not token and corrections==0 and zoomWrites==0)
        pc.bShowMouseCursor=true;run(60);normalView(800,90)
        pc.bShowMouseCursor=false;run(150);at(346.4,70.56)
        finish();clean();assert(corrections==releases and zoomWrites==0)
    """,
    'doorway starts the blend even if the old arm is still published': """
        bindFixture=true;optData="CP2 Home 0 Insert 1";zoomData="CZ1 100000 9000"
        baseline(800,90);run(160);at(1000,90)
        indoors=true;shift=1000;shiftFov=90
        run(8);assert(token and bone.SpringArmLength<1000)
        shift=180;shiftFov=80;run(60);at(90,80)
        indoors=false;shift=90;shiftFov=80
        run(8);assert(token and bone.SpringArmLength>90)
        shift=800;shiftFov=90;run(60);at(1000,90)
        finish();clean();has("doors 2");assert(corrections==releases and zoomWrites==0)
    """,
    'a dialogue return waits for a clear view and respects fresh input': """
        bindFixture=true;optData="CP2 Home 0 Insert 1";zoomData="CZ1 100000 30000"
        baseline(800,90);run(150);at(1000,90)
        cam.bDialogueCameraActive=true;run(30);assert(not token)
        local n=corrections
        eyeX=-100;cam.bDialogueCameraActive=false;run(60)
        assert(not token and n==corrections and zoomWrites==0)
        normalView(800,90);axis=1;run(1);axis=0;normalView(727.2,86.88);run(150)
        at(727.2,86.88);assert(not token and zoomData=="CZ1 72720 30000")
        finish();clean();assert(corrections==releases)
    """,
    'native Game remembers its verified stop when a menu resets the arm': """
        baseline(800,90);run(100);axis=3;run(1);axis=0;normalView(346.4,70.56);run(100)
        assert(zoomData=="CZ1 34640 0" and corrections==0)
        state=3;run(60);normalView(800,90);state=1;run(180);at(346.4,70.56)
        assert(zoomWrites==1);finish();clean();assert(corrections==releases)
    """,
    'uneven Normal roll stays monotone with low speed variation': """
        optData="CP1 Home 2";baseline(200,60+100*30/700);run(100)
        local pulse={}
        for _,i in ipairs({1,6,14,18,26,31,36,45,49,54,62,66,74}) do pulse[i]=true end
        local sum,sq,n,last=0,0,0,bone.SpringArmLength
        for i=1,130 do
            axis=pulse[i] and -1 or 0
            run(1)
            local y=bone.SpringArmLength
            local d=y-last
            assert(d>=-.001 and y<=720.001)
            if i>18 and i<=74 then sum=sum+d;sq=sq+d*d;n=n+1 end
            last=y
        end
        local mean=sum/n
        assert(mean>0 and math.sqrt(math.max(0,sq/n-mean*mean))/mean<.14)
        at(720,60+620*30/700);finish();clean();assert(corrections==releases)
    """,
    'first Normal tick from Game does not rewind a moving native arm': """
        optData="CP1 Home 0";baseline(553.6,79.44);run(100)
        menu(5);press("Right");press("Right");run(30)
        normalView(548,79.2);axis=1;run(1);axis=0
        local last=548
        for i=1,50 do
            local y=bone.SpringArmLength
            assert(y<=last+.01 and y>=519.99);last=y;run(1)
        end
        at(520,78);finish();clean();assert(corrections==releases)
    """,
    'a menu arriving mid roll preserves the requested end only after return': """
        bindFixture=true;optData="CP2 Home 2 Insert 1";baseline(800,90);run(100)
        axis=-6;run(1);axis=0;run(12);assert(bone.SpringArmLength>800 and bone.SpringArmLength<1000)
        state=3;run(60);assert(not token and zoomWrites==0)
        pc.bCinematicMode=true;state=1;run(60);assert(not token and zoomWrites==0)
        cam.bDialogueCameraActive=true;pc.bCinematicMode=false;run(60);assert(not token)
        cam.bDialogueCameraActive=false;run(160);at(1000,90)
        assert(zoomData=="CZ1 100000 0" and zoomWrites==1)
        finish();clean();assert(corrections==releases)
    """,
    'restoring the arm leaves the new character pivot free when supported': """
        local make=UE.FSPCameraStateOverrideConfig
        function UE.FSPCameraStateOverrideConfig()
            local c=make();c.BoneOverrideConfig.bSocketOffsetOverride=false;return c
        end
        function actual:EnableStateEntryPointModify(ep,tag,cfg,prio)
            local b=cfg.BoneOverrideConfig
            assert(b.bSocketOffsetOverride==false and b.bActorOffsetOverride==false)
            assert(b.bSpringArmLengthOverride and b.bCameraFOVOverride and not token)
            corrections=corrections+1;token={regular=true}
            bone.SpringArmLength=b.SpringArmLength;angle=b.CameraFOV;eyeX=12-b.SpringArmLength
            return token
        end
        zoomData="CZ1 44000 15600";baseline(800,90);run(180)
        at(440,60+340*30/700);bone.SocketOffset.Z=-40;run(60)
        assert(bone.SocketOffset.Z==-40 and zoomWrites==0)
        finish();clean();assert(corrections==releases and corrections>0)
    """,
    'Game waits through the observed slow native stop at 553.3': """
        baseline(800,90);run(100);axis=3;run(1);axis=0
        normalView(350,70.7);run(130);assert(zoomWrites==0)
        normalView(346.48,70.55);run(60);assert(zoomData=="CZ1 34640 0")
        axis=-1;run(1);axis=0;normalView(530,78.43);run(118)
        normalView(553.3,79.4);run(9);normalView(553.6,79.44);run(90)
        assert(zoomData=="CZ1 55360 0" and zoomWrites==2 and corrections==0)
        finish();clean()
    """,
    'an uninterrupted slow native room zoom saves once': """
        bindFixture=true;optData="CP2 Home 0 Insert 1";baseline(180,80,true);run(90)
        pulse(1);normalView(175,80);run(145);normalView(176.88,80);run(90)
        assert(zoomWrites==1 and zoomData=="CZ1 0 17688" and corrections==0)
        finish();clean()
    """,
    'native sample expires before a late unrelated stop': """
        baseline(800,90);run(90);pulse(1);normalView(675,84.64);run(340)
        normalView(346.4,70.56);run(180);assert(zoomWrites==0)
        finish();clean()
    """,
    'party swaps acquire custom zoom on first eligible sample': """
        zoomData="CZ1 44000 15600";optData="CP1 Home 2";baseline(800,90);run(180)
        for i=1,3 do
            pc.Pawn=makePawn(80+i);pc.Pawn.label="SPCharacter"
            function pc.Pawn:IsAiming()return false end
            run(1);at(440,60+340*30/700);run(50);at(440,60+340*30/700)
        end
        assert(zoomWrites==0);finish();clean();has("parties 3")
        assert(corrections==releases)
    """,
    'doorway blends once and never exposes the underlying 800 after detection': """
        zoomData="CZ1 44000 15600";optData="CP1 Home 2";baseline(800,90);run(180)
        for i=1,3 do
            indoors=true;shift=180;shiftFov=80
            local last=440
            for j=1,60 do
                run(1);local n=bone.SpringArmLength
                assert(n<=last+.001 and n>=156-.001 and last-n<40)
                last=n
            end
            at(156,80);indoors=false;shift=800;shiftFov=90
            for j=1,60 do
                run(1);local n=bone.SpringArmLength
                assert(n>=last-.001 and n<=440+.001 and n-last<40)
                last=n
            end
            at(440,60+340*30/700)
        end
        assert(zoomWrites==0);finish();clean();has("doors 6")
        assert(corrections==releases)
    """,
    'idle motion across thresholds does not reveal the body until settled': """
        local dx=0
        preview()
        function body:GetSocketLocation(name)
            local p=pc.Pawn:K2_GetActorLocation()
            return {X=p.X+dx,Y=p.Y,Z=p.Z+48}
        end
        run(20);dx=29;run(10);assert(body.bHiddenInGame)
        local changes=body.changes
        for i=1,7 do
            dx=0;run(36);dx=24;run(10)
            assert(body.bHiddenInGame and body.changes==changes and headHidden)
        end
        dx=0;run(105);assert(not body.bHiddenInGame and body.changes==changes+1)
        finish();clean();done();has("poses=1")
    """,
    'body tilt and rotation advance gradually and stop when still': LEAN+"""
        preview();tilt=-89
        local function track(x,y)
            local z=bone.TargetOffset
            local changed=0
            for i=1,45 do
                run(1)
                local p=bone.TargetOffset
                local d=math.sqrt((p.X-z.X)^2+(p.Y-z.Y)^2)
                if d>.0001 then changed=changed+1 end
                assert(d<2.51 and headHidden and not body.bHiddenInGame and token)
                z=p
            end
            assert(changed>8 and math.abs(z.X-x)<.001 and math.abs(z.Y-y)<.001)
            local n=starts;run(50);assert(starts==n)
        end
        track(16,0);heading=90;track(0,16);tilt=0;track(0,0)
        finish();clean();restored(starts);assert(hides==1 and shows==1)
    """,
}

for room,setup,goal in (('indoors','baseline(180,80,true)','300,80'),
                         ('outdoors','baseline(800,90)','1000,90')):
    low='90,80' if room=='indoors' else '80,60'
    CASES[f'extended {room} minimum survives cursor reset and waits for normal control']=f"""
        bindFixture=true;optData="CP2 Home 0 Insert 1";zoomData="CZ1 8000 9000";{setup};run(180)
        at({low});pc.bShowMouseCursor=true;run(30)
        local n=corrections
        normalView(saved,fovSaved);run(90)
        assert(not token and corrections==n and zoomWrites==0)
        pc.bShowMouseCursor=false;run(120);at({low})
        finish();clean();assert(corrections==releases and zoomWrites==0)
    """
    for label,flag in (('menu','state'),('dialogue','cam.bDialogueCameraActive')):
        on,off=('3','1') if label=='menu' else ('true','false')
        CASES[f'extended {room} recovers once per {label}']=f"""
            bindFixture=true;optData="CP2 Home 0 Insert 1";zoomData="CZ1 100000 30000";{setup};run(180)
            at({goal})
            for i=1,3 do
                {flag}={on};run(45);assert(not token and corrections==releases)
                local n=corrections;run(120);assert(corrections==n and zoomWrites==0)
                {flag}={off};run(30);at({goal});run(150);at({goal})
                assert(corrections==n+1)
            end
            finish();clean();has("resumes 3");assert(zoomWrites==0 and corrections==releases)
        """

def scenarios():
    tests={k:v.replace('SURVEY 24','SURVEY 25') for k,v in previous.scenarios().items()}
    # A shift now uses several confirmed small requests, all released on exit.
    for key in ('looking down follows yaw, resets at level and never polls new handles when still',
                'target lost during lean releases the eye and restores visibility',
                'disabling body resets the live forward shift'):
        for count in (2,3,4):
            tests[key]=tests[key].replace(f'restored({count})','restored(starts)')
    key='large idle lean covers only the preview and recovers when upright'
    tests[key]=tests[key].replace('dx=0;run(25);assert(headHidden','dx=0;run(108);assert(headHidden')
    key='disabling body resets the live forward shift'
    # Once Off, the whole body is hidden during the return to neutral.
    tests[key]=tests[key].replace('and headHidden and b.TargetOffset.Z==0',
                                  'and (headHidden or body.bHiddenInGame) and b.TargetOffset.Z==0')
    require(not tests.keys() & CASES.keys(), 'Duplicate case')
    tests.update({k:RIG+v for k,v in CASES.items()})
    return tests
