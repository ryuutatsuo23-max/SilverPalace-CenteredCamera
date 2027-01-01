"""Survey 46 camera regression scenarios."""
import survey45 as previous
from survey45 import suite, require, doors, photo, check_fountain

def scenarios():
    cases={k:v.replace('T45 ', 'T46 ').replace('SURVEY 45','SURVEY 46')
           for k,v in previous.scenarios().items()}
    # A reset previously took a single jump. Require a bounded series
    # of measured changes, one active handle and no setting writes.
    for name in list(cases):
        if 'recovers once per' in name:
            cases[name]=cases[name].replace('corrections==n+1 and corrections==releases+1',
                'corrections>n+1 and corrections<n+40 and corrections==releases+1')

    # The old tests explicitly required a one-frame jump at a native
    # stop. Retain the matching-stop case and measure each return frame.
    key='Game stop returns on first eligible map frame and a matching view stays native'
    cases['46 smooth native map return and matching view stays free']=cases.pop(key).split(
        'normalView(800,90);state=1;run(1);at(346.4,70.56)')[0]+"""
        normalView(800,90);state=1;run(1)
        assert(token and bone.SpringArmLength==800)
        for i=1,120 do
            local old=bone.SpringArmLength;run(1)
            assert(bone.SpringArmLength<=old+.01 and old-bone.SpringArmLength<50)
        end
        at(346.4,70.56);assert(corrections>1 and corrections<40 and zoomWrites==0)
        finish();clean();has("smooth returns=1");assert(corrections==releases)
    """
    for label in ('map','talk'):
        original=cases.pop(label+' closes at the saved close-up on first request')
        cases['46 '+label+' eases back to indoor close-up']=original.split('for i=1,40 do run(1);if token then')[0]+"""
            local last=120
            for i=1,140 do
                run(1)
                local d=last-bone.SpringArmLength
                assert(d>=-.01 and d<6,report);last=bone.SpringArmLength
            end
            at(90,80);assert(token and corrections>n+1 and corrections<n+40 and zoomWrites==0)
            finish();clean();has("smooth returns=1");assert(corrections==releases)
        """
    cursor=cases.pop('44 leave seat cursor').split('pc.bShowMouseCursor=true')[0]
    cases['46 keep seated high angle on focus loss']=cursor+"""
        pc.bShowMouseCursor=true;run(150)
        assert(token and writes==1 and cleared==0 and not service.w,report)
        pc.bShowMouseCursor=false;run(80)
        assert(service.w and token and writes==1 and bone.SpringArmLength==140,report)
        finish();clean();assert(not token and cleared==1 and not badStop)
    """
    chair=cases['45 first edit bench distance'].split('        press("Right");run(18)')[0]
    edit=chair+"""
        press("Right");press("Down");press("Right")
        for i=1,4 do press("Down")end
        for i=1,4 do press("Left")end
        run(25)
        assert(token and bone.SpringArmLength==110 and bone.SocketOffset.Z==-37.5,report)
        assert(seatData=="CS1 11000 -20 0",report)
    """
    cases['46 bench gap then side and focus loss']=edit+"""
        local before=token
        mod.OnCoreTick(obj,.438281);run(60)
        assert(service.w and token==before,report)
        press("Down");press("Left");run(70)
        assert(bone.SocketOffset.Y==-8 and seatData=="CS1 11000 -20 -8",report)
        before=token
        local n=seatWrites
        pc.bShowMouseCursor=true;run(50)
        keys.Right=true;mod.OnCoreTick(obj,.62);run(120)
        assert(token==before and seatWrites==n and not service.w,report)
        keys.Right=false;pc.bShowMouseCursor=false;run(100)
        assert(token==before and service.w and bone.SocketOffset.Y==-8 and seatWrites==n,report)
        assert(heightData=="CH1 25 64" and zoomWrites==0,report)
        finish();clean();assert(writes==cleared and not badStop)
    """
    cases['46 restore once if native shot returned in background']=edit+"""
        press("Home");pc.bShowMouseCursor=true;run(30)
        normalView(100,80);run(180)
        assert(writes==5 and token and not service.w,report)
        pc.bShowMouseCursor=false;run(160)
        assert(writes==6 and token and not service.w and bone.SpringArmLength==110,report)
        assert(bone.SocketOffset.Z==-37.5 and seatData=="CS1 11000 -20 0",report)
        finish();clean();assert(writes==cleared and not badStop)
    """
    for label,action in (('stand','state=1'),('dialogue','cam.bDialogueCameraActive=true'),
                         ('change actor','pc.Pawn=makePawn(99)'),('action','pc.Pawn.CharacterInteractionState=23'),
                         ('target','function pc:GetViewTarget()return nil end'),
                         ('cinematic','pc.bCinematicMode=true')):
        cases['46 background '+label]=edit+"""
            press("Home");pc.bShowMouseCursor=true;run(60)
            assert(token and not service.w and writes==5,report)
        """+action+"""
            run(60);assert(not token and writes==cleared and not badStop,report)
            finish();clean()
        """
    cases['46 saved close portrait loads by request only']='seatData="CS1 8000 -20 -8";'+chair+"""
        assert(not token and writes==0,report)
        press("Right");run(80)
        assert(bone.SpringArmLength==80 and bone.SocketOffset.Y==-8 and bone.SocketOffset.Z==-37.5,report)
        assert(not seatWrites and heightData=="CH1 25 64",report)
        press("Right");run(15);assert(not token and seatData=="CS1 8000 -20 -8",report)
        press("Right");run(30);assert(token and bone.SpringArmLength==80,report)
        press("Left");run(30);assert(not token and seatData=="CS1 0 0 0",report)
        press("Right");run(80);assert(not token and writes==cleared and not badStop,report)
        finish();clean()
    """
    for data in ('CS1 10001 81 0','CS1 0 5 0','CS1 8000 2 -8','CS1 3200 0 7',
                 'CS1 800000 0 0','CS1 8000 -5 -8 trailing','CS1 2900 0 0'):
        cases['46 reject '+data]=f'seatData="{data}";'+chair+"""
            press("Right");run(90);assert(writes==0 and not seatWrites)
            finish();clean()
        """
    cases['46 seat save refused']='rejectSeat=true;'+chair+"""
        press("Right");press("Down");press("Left");run(170)
        assert(token and not seatWrites and bone.SpringArmLength==90,report)
        has("seat memory=unavailable");finish();clean();assert(cleared==writes)
    """
    cases['46 ignored shot never persists']=chair+"""
        ignored=true;press("Right");press("Down");press("Left");run(180)
        assert(not token and not seatWrites and writes==1 and cleared==1,report)
        finish();clean()
    """

    # Let the simulator return fractional socket sides during the blend.
    # The earlier rig only accepted exactly 0 or the full shoulder.
    rig=cases['45 raised direct doors'].split('        startWide(64,1000)')[0]
    rig=rig.replace('b.SocketOffset.Y==0 or math.abs(b.SocketOffset.Y)==64',
                    'math.abs(b.SocketOffset.Y)<=64.001')
    template="""
        local moved=0
        local a,h,y=bone.SpringArmLength,bone.TargetOffset.Z,bone.SocketOffset.Y
        local f=angle
        for i=1,hz*2 do
            mod.OnCoreTick(obj,1/hz)
            local d=bone.SpringArmLength-a
            assert(d>=-.01 and d<115 and math.abs(angle-f)<5,report)
            assert(math.abs(bone.TargetOffset.Z-h)<9 and math.abs(bone.SocketOffset.Y-y)<19,report)
            if d>.01 then moved=moved+1 end
            a,h,y,f=bone.SpringArmLength,bone.TargetOffset.Z,bone.SocketOffset.Y,angle
        end
        assert(moved>=5 and token and not badStop,report)
        at(goal,90,side);assert(math.abs(h-height)<.01,report)
        assert(zoomWrites==0 and not seatWrites,report)
    """
    for hz in (30,60,144):
        for label,arm,fov,goal,h,y in (('close Esc',100,60,800,0,0),
                                        ('RMB',100.017,60.05,800,0,0),
                                        ('wide Esc',800,90,1000,25,0),
                                        ('raised RMB',797.688,90,1000,25,64)):
            start=rig.replace('heightData="CH1 25 "..',f'heightData="CH1 {h} "..')
            cases[f'46 {label} {hz}Hz']=start+f"""
                local hz,goal,height,side={hz},{goal},{h},{y}
                startWide(side,goal)
                state=3;run(85);assert(not token,report)
                normalView({arm},{fov});state=1
            """+template+"""endWide()"""
        for y in (0,64):
            cases[f'46 get up after close bench side {y} {hz}Hz']=rig+f"""
                local hz,goal,height,side={hz},1000,25,{y}
                startWide(side,goal)
                bone.SocketOffset.Z=-40;run(45)
                local before=bone.SocketOffset.Z
                UE.EWorldState.EWS_Interactive=17;UE.ECharacterInteractionState={{SitChair=19}}
                state=17;run(80)
                assert(not token and before~=-18,report)
                normalView(100,60);bone.SocketOffset.Z=-18;run(160)
                state=1
            """+template+"""
                assert(math.abs(bone.SocketOffset.Z-before)<.01,report)
                endWide();has("standing restores=1")
            """
    # Stand directly from an edited portrait. No focus switch or manual
    # wheel reset in between. The native bench socket is -18, standing -40.
    coupled=rig+"""
        local hz,goal,height,side=60,1000,25,64
        startWide(side,goal);bone.SocketOffset.Z=-40;run(50)
        local begin,stop=actual.EnableStateEntryPointModify,actual.StopStateEntryPointModify
        function actual:EnableStateEntryPointModify(ep,tag,cfg,priority)
            if state~=17 then return begin(self,ep,tag,cfg,priority) end
            local b=cfg.BoneOverrideConfig
            assert(not token and not b.bCameraFOVOverride and b.bSocketOffsetOverride)
            token={portrait=true};bone.SpringArmLength=b.SpringArmLength
            bone.SocketOffset=b.SocketOffset
            return token
        end
        function actual:StopStateEntryPointModify(h)
            if not h.portrait then return stop(self,h) end
            assert(token==h);token=nil;normalView(100,60);bone.SocketOffset.Z=-18;return true
        end
        UE.EWorldState.EWS_Interactive=17;UE.ECharacterInteractionState={SitChair=19}
        seatData="CS1 8000 -20 -8";state=17;run(50)
        normalView(100,60);bone.SocketOffset.Z=-18;run(140)
        press("Home");press("Right");run(75)
        assert(token and token.portrait and bone.SocketOffset.Z==-38 and bone.SocketOffset.Y==-8,report)
        press("Home");state=1;run(1);assert(not token or not token.portrait,report)
    """
    cases['46 direct standing from edited shot']=coupled+template+"""
        assert(math.abs(bone.SocketOffset.Z+40)<.01 and seatData=="CS1 8000 -20 -8",report)
        endWide();has("standing restores=1")
    """
    cases['46 no socket transfer after changing character']=coupled.replace(
        'press("Home");state=1;', 'press("Home");pc.Pawn=makePawn(99);pc.Pawn.label="SPCharacter";state=1;')+"""
        run(200);assert(bone.SocketOffset.Z~=-40,report)
        endWide();has("standing restores=0")
    """
    return cases
