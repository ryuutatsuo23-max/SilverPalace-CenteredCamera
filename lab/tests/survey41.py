"""Survey 41 camera regression scenarios."""
import survey40 as previous
from survey40 import suite, require, doors, photo, check_fountain

def scenarios():
    cases={key:s.replace('T40 ', 'T41 ').replace('SURVEY 40','SURVEY 41').replace(
        ',1,17.000,,0,32"', ',1,17.000,,0,32,0,0,0"')
        for key,s in previous.scenarios().items()}
    # In both directions the third origin mismatch persisted beyond 0.2 s.
    # Run every frame with the same rendered lead and assert no release.
    for room in (True,False):
        flag=str(room).lower()
        for extended in (0,1):
            script=cases[f'moving doorway {room} persistent=True aligned 450 {extended}']
            prefix=script[:script.index(f'indoors={flag};run(27)')]
            for delay in (13,20):
                cases[f'41 continuous blend {room} {extended} {delay}']=prefix+f"""
                    indoors={flag};visible({delay})
                    local function drift()
                        local p=bone.TargetOffset
                        bone.TargetOffset={{X=p.X-.75,Y=p.Y,Z=p.Z}}
                        return p
                    end
                    drift();visible(9);drift();visible(9)
                    local final=drift()
                    visible(24)
                    bone.TargetOffset=final
                    speed=0;visible(150)
                    has("resumed 0");has("eye repairs=2");has("aligned holds=1")
                    exitFace()
                """
    # The origin can still report arm 1 immediately after the eye is released.
    # Track the enabled socket flags independently of the visible frame.
    first=cases['40 first visit indoor memory']
    first=first.replace('shift=180;shiftFov=80\n        notch();at(300,80)',
        '''shift=180;shiftFov=80
        local stopEye=actual.StopStateEntryPointModify
        function actual:StopStateEntryPointModify(h)
            local ok=stopEye(self,h)
            if ok and not h.regular then
                bone.SpringArmLength=1;bone.SocketOffset={X=0,Y=0,Z=0}
            end
            return ok
        end
        local make=UE.FSPCameraStateOverrideConfig
        function UE.FSPCameraStateOverrideConfig()
            local c=make();c.BoneOverrideConfig.bSocketOffsetOverride=false;return c
        end
        notch();at(300,80)''')
    require('local stopEye=actual.' in first and 'bone.SpringArmLength=1;bone.SocketOffset={X=0,Y=0,Z=0}' in first,
            'Missing delayed-release fixture')
    first=first.replace('assert(b.bSocketOffsetOverride and b.bYawLimitOverride and b.bPitchLimitOverride)',
        '''if b.SpringArmLength==300 then
               assert(not b.bSocketOffsetOverride and not b.bActorOffsetOverride)
           else assert(b.bSocketOffsetOverride) end''')
    cases['41 delayed release']=first
    displaced=cases['moving doorway True persistent=True displaced']
    cases['41 recovered eye returns saved room']='zoomData="CZ1 0 30000";'+displaced.replace(
                'baseline(800,90)','optData="CP2 Home 2 None 1";baseline(800,90)').replace(
                'has("resumed 1");exitFace()', '''has("resumed 1");shift=180;shiftFov=80
                notch();at(300,80);run(140);at(300,80)
                has("direct indoor returns=1");exitFace()''')
    base=cases['40 seat actor']
    seat=base[:base.index('pc.Pawn.CharacterInteractionState=19')]
    cases['41 interaction home']=seat+"""
        run(80);assert(not service.w and not token)
        press("Home");run(150)
        assert(service.w and not token,report);has("seat check=interaction entries 0")
        press("Right");run(10);assert(not token and sideStarts==0)
        press("PageDown");press("Right");run(10);assert(not token and starts==0)
        press("PageDown");press("Right");run(30)
        assert(traces[#traces]:find(",0,17.000,,0,32,1,0,0",1,true),traces[#traces])
        press("Right");state=1;run(150);assert(not service.w)
        press("Home");assert(service.w);press("Home");finish();clean()
    """
    for label,setup in [('nil result','function pc.Pawn:GetCharacterInteractionState() return nil end'),
                        ('no aim binding','pc.Pawn.IsAiming=nil')]:
        cases['41 interaction '+label]=seat+setup+"""
            run(90);press("Home");run(150)
            assert(service.w and not token);has("seat check=interaction entries 0")
            state=1;run(150);assert(not service.w);finish();clean()
        """
    for label,block in [('aim read failure','function pc.Pawn:IsAiming() error("unknown") end'),
            ('dialogue','cam.bDialogueCameraActive=true'),('cinematic','pc.bCinematicMode=true'),
            ('wrong world','pc.Pawn.otherWorld={}'),('remote','remote=true'),('aim','aim=true'),
            ('known other','pc.Pawn.CharacterInteractionState=44'),
            ('other pose','pc.Pawn.PostureComp={NameOfCurrentPosture="Dialogue"}')]:
        cases['41 blocked interaction '+label]=seat+block+"""
            run(90);press("Home");run(20);assert(not token and not service.w);finish();clean()
        """
    cases['41 explicit interaction only']=seat.replace('        state=17','        press("Home");assert(service.w);state=17')+"""
        run(90);assert(not service.w and not token)
        press("Home");assert(service.w)
        cam.bDialogueCameraActive=true;run(1);assert(not service.w)
        finish();clean()
    """
    return cases
