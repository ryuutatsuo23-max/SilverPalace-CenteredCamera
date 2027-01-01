"""Survey 42 camera regression scenarios."""
import survey41 as previous
from survey41 import suite, require, doors, photo, check_fountain

def scenarios():
    cases={key:s.replace('T41 ', 'T42 ').replace('SURVEY 41','SURVEY 42')
           for key,s in previous.scenarios().items()}
    seat=cases["41 interaction home"].split("run(80);assert(not service.w")[0]+"""
        function mgr:GetCameraRotation()return {Pitch=tilt,Yaw=0} end
        local setter=cam.SetIgnoreDither
        function cam:SetIgnoreDither(value,reason)
            applied=value
            return setter(self,value,reason)
        end
        tilt=15;run(150);has("seat protection=idle")
        tilt=84.7;run(150);has("seat protection=requested");assert(applied and not token,report)
        press("Home");assert(service.w);press("Home")
    """
    for label,block in [("look away","tilt=35;run(130);assert(applied);tilt=20"),
                        ("dialogue","cam.bDialogueCameraActive=true"),("cinematic","pc.bCinematicMode=true"),
                        ("posture","pc.Pawn.CharacterInteractionState=23"),("aim","aim=true")]:
        cases["42 clear seat "+label]=seat+block+"""
            run(140);has("seat protection=idle");assert(not applied and not token,report)
            finish();clean()
        """
    cases["42 stand up"]=seat+"""
        state=1;tilt=0;run(150);has("seat protection=idle");assert(not token)
        finish();clean()
    """
    for fps in (30,120):
        party=cases[f"40 raised shoulder party {fps}"].split("for i=1,5 do")[0]
        swap="""pc.Pawn=makePawn(84);pc.Pawn.label="SPCharacter" """
        check="""
            run(240)
            assert(bone.TargetOffset.Z==35 and math.abs(bone.TargetOffset.Y+bone.SocketOffset.Y-56)<.1,report)
            finish();clean();assert(not token and not badStop)
        """
        for z in (14,35):
            cases[f"42 previous Z {z} fps {fps}"]=party+"""
                local stop=actual.StopStateEntryPointModify
                function actual:StopStateEntryPointModify(handle)
                    local ok=stop(self,handle)
                    if ok then bone.TargetOffset={X=0,Y=0,Z=stale} end
                    actual.StopStateEntryPointModify=stop
                    return ok
                end
            """+f"stale={z};"+swap+("""
                run(6);assert(bone.TargetOffset.Z==14 and not token,report)
                bone.TargetOffset.Z=0
            """ if z==14 else "")+check
        cases[f"42 dropped lift {fps}"]=party+swap+f"""
            run({fps//2});assert(bone.TargetOffset.Z==35,report)
            bone.TargetOffset.Z=0
        """+check
        cases[f"42 late neutral target {fps}"]=cases[f"42 previous Z 14 fps {fps}"].replace(
            "run(6);assert(bone.TargetOffset.Z==14 and not token",f"run({int(fps*.8)});assert(bone.TargetOffset.Z==14")
        cases[f"42 permanent occupied target {fps}"]=cases[f"42 previous Z 14 fps {fps}"].split(
            "bone.TargetOffset.Z=0")[0]+"""
            run(360);assert(bone.TargetOffset.Z==14 and sideStarts<6 and not badStop,report)
            finish();clean()
        """
    wide=cases["40 raised dismount"].split('heightData="CH1 35 56"')[0].replace(
        "baseline(400,75)","baseline(800,90)").replace("normalView(400,75)","normalView(800,90)")
    for cancel in (False,True):
        cases[f"42 stock landing wheel {cancel}"]=wide+"""
            heightData="CH1 35 56";readyRide();press("Insert");checkFrame(56,35)
            local apply=actual.EnableStateEntryPointModify
            function actual:EnableStateEntryPointModify(ep,tag,cfg,priority)
                local b=cfg.BoneOverrideConfig
                if b.bSpringArmLengthOverride and not b.bCameraFOVOverride then
                    assert(b.SpringArmLength==800 and b.bTargetOffsetOverride and b.TargetOffset.Z==35)
                    bridgeCount=(bridgeCount or 0)+1
                    b.bSpringArmLengthOverride=false
                    bone.SpringArmLength=b.SpringArmLength
                end
                return apply(self,ep,tag,cfg,priority)
            end
            pc.Pawn=makePawn(84);pc.Pawn.label="SPCharacter";normalView(400,75)
            run(8);assert(bridgeCount==1 and bone.SpringArmLength==800,report)
            local before=token
        """+("between(1);run(12);assert(token~=before,report)" if cancel else "run(8);assert(before==token)") + """
            normalView(800,90);run(180);assert(token~=before and bridgeCount==1,report)
            assert(bone.TargetOffset.Z==35,report);finish();clean();assert(not badStop)
        """
    cases["42 no forced 800 on closer ride"]=cases["42 stock landing wheel False"].replace(
        "normalView(800,90);bone.SocketOffset.Z=-30","normalView(400,75);bone.SocketOffset.Z=-30").split(
        "run(8);assert(bridgeCount")[0]+"""
        run(150);assert(not bridgeCount and bone.SpringArmLength==400,report)
        finish();clean()
    """
    profile=wide.replace('optData="CP2 Home 0 Insert 0"','optData="CP2 Home 2 Insert 1";zoomData="CZ1 100000 30000"')+"""
        heightData="CH1 0 32"
        run(260);press("Home");press("PageUp");press("Right");press("Down");press("Left")
        run(160);has("raised test=On");checkFrame(56,35)
        press("Insert");run(20);checkFrame(56,35)
    """
    for action in ('press("Left")','press("Up");press("Right")'):
        cases["42 restore "+action]=profile+action+"""
            run(250);has("raised test=Off");assert(bone.TargetOffset.Z==0,report)
            assert(zoomData=="CZ1 100000 30000" and heightData=="CH1 0 32" and optData=="CP2 Home 2 Insert 1")
            finish();clean()
        """
    cases["42 preset interrupted"]=profile+"""
        press("Home");finish();clean()
        assert(heightData=="CH1 0 32" and optData=="CP2 Home 2 Insert 1" and zoomData=="CZ1 100000 30000")
    """
    return cases
