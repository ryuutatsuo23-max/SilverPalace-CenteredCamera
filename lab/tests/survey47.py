"""Survey 47 camera regression scenarios."""
import survey46 as previous
from survey46 import suite, require, doors, photo, check_fountain

def scenarios():
    cases={k:v.replace('T46 ', 'T47 ').replace('SURVEY 46','SURVEY 47')
           for k,v in previous.scenarios().items()}
    wide=cases['45 raised direct doors'].split('        startWide(64,1000)')[0]
    keep=wide+"""
        UE.EWorldState.EWS_Focus=4
        UE.EWorldState.EWS_UISystem=3
        startWide(0,1000)
        local origin=token
        local changes=corrections
        assert(origin and bone.TargetOffset.Z==25,report)
    """
    for label,action in (('RMB','state=4'),('Esc','state=3;pc.bShowMouseCursor=true')):
        for zoom,height in ((1000,25),(1000,0),(800,0)):
            scene=keep.replace('startWide(0,1000)',f'startWide(0,{zoom})').replace(
                'heightData="CH1 25 "',f'heightData="CH1 {height} "').replace('bone.TargetOffset.Z==25',f'bone.TargetOffset.Z=={height}')
            if zoom==800:
                # The hidden wheel is at its close stop, although the
                # displayed arm and FOV have reached 800 and 90 degrees.
                scene=scene.replace('baseline(800,90);bone.SocketOffset.Z=-40','baseline(100,60);bone.SocketOffset.Z=-18')
            cases[f'47 {label} keeps stable {zoom} +{height}']=scene+action+f"""
                run(210)
                assert(token==origin and not service.w and corrections==changes,report)
                has("state=paused")
                pc.bShowMouseCursor=false;state=1
                for i=1,75 do
                    run(1);at({zoom},90,0)
                    assert(token==origin and bone.TargetOffset.Z=={height} and changes==corrections,report)
                end
                endWide()
            """
    for label,action in [('dialogue','cam.bDialogueCameraActive=true'),('cutscene','pc.bCinematicMode=true'),
                         ('photo','cam.bPhotoCameraActive=true'),('observe','observe=true'),
                         ('target','function pc:GetViewTarget()return nil end'),('actor','pc.Pawn=makePawn(99)'),
                         ('combat','state=2'),('unrelated state','state=87'),('aim','aim=true')]:
        cases['47 focus yields to '+label]=keep+"""
            state=4;run(30);assert(origin==token,report)
        """+action+"""
            run(8);assert(not token and not badStop,report)
            endWide()
        """
    cases['47 native focus blend catches retained handle']=keep+"""
        state=4;run(150);assert(token==origin,report)
        state=1
        for i=1,20 do
            bone.SpringArmLength=100+i*45
            run(1);assert(token==origin and corrections==changes,report)
        end
        run(120);at(1000,90,0);assert(token==origin,report)
        endWide()
    """
    cases['47 expired menu request recovers once']=keep+"""
        state=3;pc.bShowMouseCursor=true;run(120)
        assert(token==origin,report)
        pc.bShowMouseCursor=false;state=1;shift=100;shiftFov=60
        normalView(100,60);run(220)
        at(1000,90,0);assert(token and token~=origin,report)
        local count=corrections;run(120);assert(count==corrections,report)
        endWide();has("fallbacks 1")
    """
    cases['47 Esc loses cursor before UI ends']=keep+"""
        state=3;pc.bShowMouseCursor=true;run(150)
        pc.bShowMouseCursor=false;run(5)
        assert(token==origin,report)
        state=1;run(100);at(1000,90,0)
        assert(token==origin and corrections==changes,report)
        endWide()
    """
    cases['47 UI cannot outlive cursor grace']=keep+"""
        state=3;pc.bShowMouseCursor=true;run(150)
        pc.bShowMouseCursor=false;run(40)
        assert(not token,report);endWide()
    """
    cases['47 retain the raised shoulder through focus and menu']=keep.replace(
        'startWide(0,1000)','startWide(64,1000)')+"""
        for _,id in ipairs({4,3}) do
            state=id;pc.bShowMouseCursor=id==3;run(90)
            assert(token==origin,report)
            state=1;pc.bShowMouseCursor=false;run(120)
            at(1000,90,64);assert(token==origin and bone.TargetOffset.Z==25,report)
        end
        endWide()
    """
    # Survey 46 lost the portrait during the last 0.28 to 0.33 seconds
    # of Interactive. Test every frame including the first standing tick.
    bench=cases['46 direct standing from edited shot'].split('press("Home");state=1;run(1)')[0]
    bench=bench.replace('CS1 8000 -20 -8','CS1 11000 -20 -8')
    for hz in (30,60,144):
        for side in (0,64):
            scene=bench.replace('60,1000,25,64',f'{hz},1000,25,{side}')
            cases[f'47 close bench get up at {hz}Hz and side {side}']=scene+"""
                press("Home");speed=65
                for i=1,math.floor(hz*.33) do
                    mod.OnCoreTick(obj,1/hz)
                    assert(token and token.portrait and bone.SpringArmLength==110,report)
                end
                speed=0;state=1
                local a,z,y=110,-38,-8
                for i=1,hz*2 do
                    mod.OnCoreTick(obj,1/hz)
                    local b=bone.SocketOffset
                    assert(token and not token.portrait and not badStop,report)
                    assert(bone.SpringArmLength>=a-.01 and bone.SpringArmLength-a<115,report)
                    assert(math.abs(b.Z-z)<1 and math.abs(b.Y-y)<12,report)
                    a,z,y=bone.SpringArmLength,b.Z,b.Y
                end
                at(1000,90,side)
                assert(math.abs(z+40)<.01 and bone.TargetOffset.Z==25 and not seatWrites,report)
                endWide();has("portrait returns 1")
            """
    cases['47 sustained motion retires portrait']=bench+"""
        press("Home");speed=130;run(70)
        assert(not token,report);endWide()
    """
    cases['47 get up cancels on owner change']=bench+"""
        press("Home");speed=40;run(6);assert(token.portrait,report)
        pc.Pawn=makePawn(99);run(8);assert(not token,report)
        endWide();has("portrait returns 0")
    """
    # The outdoor wheel can still point at 100 even after a successful
    # bench restore. Model it resurfacing only when the room releases.
    street=bench.replace('60,1000,25,64','60,1000,25,0')+"""
        press("Home");state=1;run(150)
        at(1000,90,0);assert(bone.SocketOffset.Z==-40,report)
        local stopNative=actual.StopStateEntryPointModify
        function actual:StopStateEntryPointModify(h)
            local yes=stopNative(self,h)
            if yes then
                normalView(indoors and 180 or 100,indoors and 80 or 60)
                bone.SocketOffset.Z=indoors and -20 or -18
            end
            return yes
        end
        indoors=true;run(135);at(300,80,0)
        assert(bone.SocketOffset.Z==-20 and bone.TargetOffset.Z==25,report)
    """
    sofa="""
        state=17;run(140)
        assert(not token and bone.SpringArmLength==180,report)
        press("Home");press("Right");run(75)
        assert(token and token.portrait and bone.SocketOffset.Z==-40 and bone.SocketOffset.Y==-8,report)
        press("Home");speed=45;run(16)
        assert(token and token.portrait,report)
        speed=0;state=1;run(1)
        assert(token and not token.portrait and bone.SpringArmLength==110,report)
        assert(bone.SocketOffset.Y==-8 and bone.SocketOffset.Z==-40,report)
        local z,y,a=-40,-8,110
        for i=1,130 do
            run(1)
            assert(math.abs(bone.SocketOffset.Z-z)<5 and math.abs(bone.SocketOffset.Y-y)<2,report)
            assert(bone.SpringArmLength>=a-.01 and bone.SpringArmLength-a<36,report)
            a,z,y=bone.SpringArmLength,bone.SocketOffset.Z,bone.SocketOffset.Y
        end
        at(300,80,0);assert(z==-20 and bone.TargetOffset.Z==25,report)
    """
    for label,visit in (('walk', ''),('sofa',sofa)):
        cases['47 outdoor socket after bench and '+label]=street+visit+"""
            indoors=false;run(135);at(1000,90,0)
            assert(bone.SocketOffset.Z==-40 and bone.TargetOffset.Z==25,report)
            assert(not seatWrites and seatData=="CS1 11000 -20 -8",report)
            endWide();has("outdoor restores 1")
        """
    start=street.index('        seatData="CS1 11000 -20 -8";state=17;')
    stop=street.index('        local stopNative=')
    cases['47 outdoor socket after sofa alone']=street[:start]+"""
        seatData="CS1 11000 -20 -8"
    """+street[stop:]+sofa+"""
        indoors=false;run(130);at(1000,90,0)
        assert(bone.SocketOffset.Z==-40 and bone.TargetOffset.Z==25,report)
        endWide();has("outdoor restores 1")
    """
    return cases
