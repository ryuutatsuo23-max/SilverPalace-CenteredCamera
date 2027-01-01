"""Survey 43 camera regression scenarios."""
import survey42 as previous
from survey42 import suite, require, doors, photo, check_fountain

def scenarios():
    cases={key:s.replace("T42 ", "T43 ").replace("SURVEY 42","SURVEY 43")
           for key,s in previous.scenarios().items()}
    seat=cases["42 clear seat look away"].split("tilt=35;")[0]
    hold=seat+"""
        local changes=0
        local set=cam.SetIgnoreDither
        function cam:SetIgnoreDither(on,reason)
            if not on then changes=changes+1 end
            return set(self,on,reason)
        end
        pc.bShowMouseCursor=true;run(240)
        has("seat cursor=retained");assert(applied and changes==0 and not token,report)
        press("Home");assert(not service.w and changes==0)
    """
    for label,action in (("dialogue","cam.bDialogueCameraActive=true"),
                         ("stand","state=1;pc.bCinematicMode=true"),
                         ("lower","tilt=15"),("aim","aim=true"),
                         ("chair changed","pc.Pawn.CharacterInteractionState=23"),
                         ("manager","pc.PlayerCameraManager={}"),
                         ("other target","function pc:GetViewTarget()return nil end")):
        cases["43 release cursor "+label]=hold+action+"""
            run(140);assert(not applied and changes==1,report);finish();clean()
        """
    cases["43 cursor return"]=hold+"""
        pc.bShowMouseCursor=false;run(160);has("seat cursor=no")
        assert(applied and changes==0,report)
        press("Home");assert(service.w);press("Home");finish();clean()
    """
    cases["43 no cursor acquisition"]=seat.split('tilt=84.7;')[0]+"""
        pc.bShowMouseCursor=true;tilt=84.7;run(180)
        assert(not applied and not token,report);finish();clean()
    """
    ride=cases["42 stock landing wheel False"]
    ground=ride.split('heightData="CH1 35 56"')[0]
    for residue in (.003,.018,.13):
        cases[f"43 settled mount {residue}"]=ground+f"residue={residue};"+"""
            heightData="CH1 35 56";run(180);press("Insert");checkFrame(56,35)
            ride();normalView(800,90);bone.SocketOffset.Z=-30
            run(8);assert(token and bone.TargetOffset.Y==56,report)
            local stop=actual.StopStateEntryPointModify
            function actual:StopStateEntryPointModify(h)
                local ok=stop(self,h)
                if ok then
                    bone.TargetOffset={X=0,Y=56-residue,Z=35}
                    leftover=true
                end
                actual.StopStateEntryPointModify=stop
                return ok
            end
            bone.SocketOffset.Y=1;run(98)
            bone.SocketOffset.Y=.003
            for i=1,28 do
                run(1)
                if leftover then break end
            end
            assert(leftover,report)
            if residue>.05 then assert(not token,report);bone.TargetOffset={X=0,Y=0,Z=0}
            else assert(token,report) end
            checkFrame(56,35);has("requested=35 ");finish();clean()
        """
    cases["43 mirrored mount"]=cases["43 settled mount 0.003"].replace(
        'CH1 35 56','CH1 35 -56').replace('checkFrame(56,35)','checkFrame(-56,35)').replace(
        'bone.TargetOffset.Y==56','bone.TargetOffset.Y==-56').replace('Y=56-residue','Y=-56+residue').replace(
        'bone.SocketOffset.Y=1','bone.SocketOffset.Y=-1').replace('bone.SocketOffset.Y=.003','bone.SocketOffset.Y=-.003')
    cases["43 foreign mount target"]=cases["43 settled mount 0.13"].split('if residue>.05')[0]+"""
        run(200);assert(not token and bone.TargetOffset.Y==56-residue and not badStop,report)
        finish();clean()
    """
    landing=ride.split('pc.Pawn=makePawn(84);pc.Pawn.label="SPCharacter";normalView(400,75)')[0]
    for mismatch in (False,True):
        cases[f"43 outgoing speed {mismatch}"]=landing+"""
            angle=95.694;bone.SocketOffset.Y=45.371;bone.TargetOffset.Z=28.357
            run(35)
            local stop=actual.StopStateEntryPointModify
            function actual:StopStateEntryPointModify(h)
                local ok=stop(self,h)
                if ok then
                    bone.TargetOffset={X=0,Y=0,Z=lastZ}
                    bone.SocketOffset.Y=45.552
                end
                actual.StopStateEntryPointModify=stop
                return ok
            end
            pc.Pawn=makePawn(84);pc.Pawn.label="SPCharacter"
            angle=95.597;bone.SocketOffset.Y=45.552
        """+("lastZ=14;run(8);assert(not token and not bridgeCount and bone.TargetOffset.Z==14,report)" if mismatch else """
            lastZ=28.470;run(8);assert(bridgeCount==1 and bone.TargetOffset.Z==35,report)
            normalView(800,90);run(180);checkFrame(56,35)
        """)+"""
            finish();clean();assert(not badStop)
        """
    cases["43 wrong speed"]=cases["43 outgoing speed True"].replace(
        "lastZ=14","lastZ=28.470").replace("Z==14","Z==28.470").replace("angle=95.597","angle=92")
    return cases
