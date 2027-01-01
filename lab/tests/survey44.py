"""Survey 44 camera regression scenarios."""
import survey43 as previous
from survey43 import suite, require, doors, photo, check_fountain

def scenarios():
    cases = {k: v.replace('T43 ', 'T44 ').replace('SURVEY 43', 'SURVEY 44')
             for k, v in previous.scenarios().items()}
    # These three older settings-only fixtures used to save a standing height
    # while seated. The same key presses now address the temporary seat rows.
    for label in ('actor','role','posture'):
        k='40 seat '+label
        cases[k]=cases[k].replace('press("Right")\n            for i=1,5',
            'local previousHeight=heightData\n            for i=1,5').replace(
            'heightData=="CH1 5 32"', 'heightData==previousHeight').replace(
            'heightData=="CH1 0 32"', 'heightData==previousHeight')
    landing=cases['43 outgoing speed False'].split('normalView(800,90);run(180);checkFrame')[0]
    # Use the measured socket, FOV and Z at ticks 7444 and 9380. Simulate
    # the residual of the horizontal target as the socket finishes its blend.
    for side,fov,z in ((.069,90.011,34.987),(.071,90.012,34.985)):
        for fps in (30,60,120):
            cases[f'44 landing {side} {fps}']=landing+f"""
                local bridge=token
                normalView(800,{fov})
                bone.SocketOffset.Y={side}
                bone.TargetOffset={{X=0,Y=56-{side},Z={z}}}
                local release=actual.StopStateEntryPointModify
                function actual:StopStateEntryPointModify(h)
                    local last=bone.TargetOffset
                    local ok=release(self,h)
                    if ok and h==bridge then bone.TargetOffset=last end
                    return ok
                end
                local function frame()
                    positions=0;now=now+1/{fps}
                    mod.OnCoreTick(obj,1/{fps})
                    peak=math.max(peak,positions)
                end
                -- run(n) in the shared fixture is fixed at 60 Hz. Keep
                -- this plateau inside the bounded convergence window.
                for i=1,math.ceil(.64*{fps}) do
                    frame()
                    assert(token==bridge and bone.TargetOffset.Z>34.9,report)
                end
                angle=90.001;bone.SocketOffset.Y=.006
                bone.TargetOffset={{X=0,Y=55.992,Z=34.996}}
                for i=1,{fps} do
                    frame()
                    assert(token and bone.TargetOffset.Z>34.9 and not badStop,report)
                end
                assert(token~=bridge and bone.TargetOffset.Z==35,report)
                run(150);has("retries 0 stock landings 1 settling 1")
                finish();clean();assert(not badStop)
            """
    chair=cases['42 clear seat look away'].split('tilt=15;')[0]+"""
        tilt=0;normalView(150,80);heightData="CH1 0 32"
        function pc.Pawn:GetVelocity()return {X=0,Y=0,Z=0}end
        local writes,cleared=0,0
        function actual:EnableStateEntryPointModify(ep,tag,cfg,priority)
            local b=cfg.BoneOverrideConfig
            assert(ep==7 and tag==0 and priority==0 and not token and not cfg.bZoomResetEnabled)
            assert(b.bSpringArmLengthOverride and b.bSocketOffsetOverride and not b.bTargetOffsetOverride)
            assert(not b.bActorOffsetOverride and not b.bCameraFOVOverride)
            assert(not b.bPitchLimitOverride and not b.bYawLimitOverride)
            if rejected then return false end
            writes=writes+1
            if not ignored then
                bone.SpringArmLength=b.SpringArmLength
                bone.SocketOffset=b.SocketOffset
            end
            token={};return token
        end
        function actual:StopStateEntryPointModify(h)
            if not token or token~=h then badStop=true;return false end
            if failOnce then failOnce=false;return false end
            cleared=cleared+1;token=nil;normalView(150,80);return true
        end
        run(160);press("Home");run(15);assert(service.w and not token,report)
        press("Right");run(18);assert(not token and labels["Seat controls ready"],report)
        press("Down")
    """
    edit=chair+"""
        press("Left");run(65)
        assert(token and bone.SpringArmLength==140 and angle==80 and writes==1,report)
    """
    cases['44 compose a seated shot']=edit+"""
        press("Right");assert(not token and bone.SpringArmLength==150)
        press("Right");assert(token and bone.SpringArmLength==160)
        for i=1,4 do press("Down")end
        press("Left");press("Left");assert(bone.SocketOffset.Z==-27.5)
        press("Down");press("Right");assert(bone.SocketOffset.Y==8)
        press("Left");press("Left");run(160);assert(bone.SocketOffset.Y==-8)
        has("desired=160.0/-10/-8")
        press("Home");run(60);assert(token and not service.w)
        press("Home");for i=1,6 do press("Up")end
        press("Right");run(45);assert(not token and writes==cleared and not badStop)
        assert(heightData=="CH1 0 32" and bone.SpringArmLength==150)
        state=1;run(150);finish();clean()
    """
    cases['44 seat limits']=edit+"""
        for i=1,15 do press("Left")end
        assert(bone.SpringArmLength==30)
        for i=1,42 do press("Right")end
        assert(bone.SpringArmLength==1000)
        for i=1,25 do press("Left")end
        assert(not token and bone.SpringArmLength==150)
        finish();clean();assert(not token and cleared==writes and not badStop)
    """
    for label,change in [('stand','state=1'),('dialogue','cam.bDialogueCameraActive=true'),
                         ('cursor','tilt=84;run(150);pc.bShowMouseCursor=true'),
                         ('release retry','failOnce=true;state=1'),
                         ('aim','aim=true'),('target','function pc:GetViewTarget()return nil end'),
                         ('actor','pc.Pawn=makePawn(85)'),('cinematic','pc.bCinematicMode=true'),
                         ('other action','pc.Pawn.CharacterInteractionState=23')]:
        cases['44 leave seat '+label]=edit+change+"""
            run(140);assert(not token and writes==1 and cleared==1 and not badStop,report)
            assert(heightData=="CH1 0 32");finish();clean()
        """
    for label,flag in [('ignored','ignored=true'),('rejected','rejected=true'),
                       ('unbound','UE.EModifyCameraStateAvailableEPID=nil')]:
        cases['44 seat '+label]=chair+flag+"""
            press("Left");run(170);assert(not token and writes==cleared and not badStop,report)
            assert(bone.SpringArmLength==150 and heightData=="CH1 0 32")
            finish();clean()
        """
    return cases
