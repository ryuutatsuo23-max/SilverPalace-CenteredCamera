"""Survey 45 camera regression scenarios."""
from survey29 import DOOR
import survey44 as previous
from survey44 import suite, require, doors, photo, check_fountain

def scenarios():
    cases = {k: v.replace('T44 ', 'T45 ').replace('SURVEY 44', 'SURVEY 45')
             for k, v in previous.scenarios().items()}
    wide=cases['moving at 1.65s with shoulder 32 and arm 1000'].split('    function transfer(riding')[0]
    wide=wide.replace('math.abs(b.SocketOffset.Y)==32','math.abs(b.SocketOffset.Y)==64').replace(
        'b.TargetOffset.Y^2-32^2','b.TargetOffset.Y^2-64^2').replace('heightData="CH1 0 "','heightData="CH1 25 "')
    wide+="""
        startWide(64,1000)
        assert(bone.TargetOffset.Z==25 and token,report)
        local releaseBefore=actual.StopStateEntryPointModify
        function actual:StopStateEntryPointModify(h)
            local last=bone.TargetOffset
            local ok=releaseBefore(self,h)
            if ok then bone.TargetOffset=last end
            return ok
        end
    """
    # Survey 44 ticks 27525 and 34003. Preserve the final interpolated
    # target through Stop as the live proxy does for one game update.
    for angle,arm,fov,x,y,z,side in ((-84.418,954.535,96.820,49.213,4.810,19.317,.003),
                                    (94.035,928.458,100.731,-40.974,-2.890,16.057,.030)):
        ride=wide+f"""
            heading={angle};ride();run(1)
            assert(token and token.ride==1000 and bone.TargetOffset.Z==25,report)
            local first=token
            bone.SocketOffset.Y=2;run(54)
            bone.TargetOffset={{X={x},Y={y},Z={z}}}
            bone.SocketOffset.Y={side};bone.SocketOffset.Z=-30-({fov}-90)/3
            angle={fov};bone.SpringArmLength={arm}
        """
        cases[f'45 ground ride {fov}']=ride+"""
            for i=1,36 do
                run(1);assert(token and token.ride==1000 and not badStop,report)
                if token~=first then break end
            end
            assert(token~=first and bone.TargetOffset.Z==25 and bone.SocketOffset.Y==64,report)
            angle=90;bone.SocketOffset.Z=-30;run(70)
            at(1000,90,64);endWide()
        """
        cases[f'45 foreign ride target {fov}']=ride+"""
            bone.TargetOffset.X=bone.TargetOffset.X+1
            local foreign=bone.TargetOffset
            run(50);assert(bone.TargetOffset==foreign and not token and not badStop,report)
            finish();clean()
        """
    for yaw,turn,x,y,side in ((-78.880,-69.132,17.549,3.449,46.115),
                              (-83.449,-88.503,58.553,6.724,5.062),
                              (-75.189,-60.295,5.368,1.420,58.447),
                              (-74.323,-79.871,54.401,15.267,7.498)):
        cases[f'45 turning swap {yaw}']=wide+f"""
            pc.Pawn=makePawn(99);pc.Pawn.label="SPCharacter"
            function pc.Pawn:IsAiming()return false end
            heading={yaw};run(1)
            assert(token and math.abs(bone.TargetOffset.X)>1 and bone.TargetOffset.Z==25,report)
            heading={turn};bone.TargetOffset={{X={x},Y={y},Z=25}}
            bone.SocketOffset.Y={side};bone.SocketOffset.Z=-28
            for i=1,60 do
                run(1)
                assert(token and bone.TargetOffset.Z==25 and bone.SpringArmLength==1000,report)
            end
            at(1000,90,64);endWide()
        """
    # Keep the game's 1.6 s native door blend. Follow the actual shoulder
    # request independently of the arm so a one-frame recenter also fails.
    door=DOOR[DOOR.index('    local enable=actual.EnableStateEntryPointModify'):]
    door=door.replace('local desired,fov','local desired,fov,side').replace(
        'desired,fov=bone.SpringArmLength,angle','desired,fov,side=bone.SpringArmLength,angle,bone.SocketOffset.Y').replace(
        'desired,fov=from,oldFov','desired,fov,side=from,oldFov,bone.SocketOffset.Y').replace(
        '            if not stall then','''            bone.SocketOffset.Y=token and side or 0
            assert(math.abs(projected()-64)<.1 and bone.TargetOffset.Z==25,report)
            if not stall then''').replace('at(target,shiftFov)','at(target,shiftFov,64)')
    for fps in (30,60,120):
        cases[f'45 raised native doors {fps}']=wide+door+f"""
            doorway(true,{fps});doorway(false,{fps});endWide()
        """
    cases['45 raised direct doors']=wide+"""
        for _,room in ipairs({true,false}) do
            indoors=room;shift=room and 180 or 800;shiftFov=room and 80 or 90
            local last=bone.SpringArmLength
            for i=1,130 do
                run(1)
                assert(token and math.abs(projected()-64)<.1 and bone.TargetOffset.Z==25,report)
                assert(math.abs(bone.SpringArmLength-last)<90,report)
                last=bone.SpringArmLength
            end
            at(room and 300 or 1000,shiftFov,64)
        end
        endWide()
    """
    # First visit uses 300. Zoom out in the room and check the same
    # doorway at 380 in both directions without touching the 300 save.
    cases['45 raised remembered indoor zoom']=('indoorData="CI1 1 End";'+
        wide.replace('CP2 Home 1 Insert 1','CP2 Home 2 Insert 1')+
        door.replace('room and 300 or 1000','room and (customRoom or 300) or 1000')+"""
        doorway(true,60)
        pulse(-1);pulse(-1);run(150);at(380,80,64)
        customRoom=380
        doorway(false,60);doorway(true,60)
        assert(zoomData=="CZ1 100000 30000",report);endWide()
    """)
    landing=cases['landing from 0.304 with side 64 and arm 900 at 60 Hz']
    transfer=landing[landing.index('    function transfer(riding'):landing.index('    function frame(dt)')]
    coast=landing[landing.index('    function frame(dt)'):].split('    function takeoff(')[0]
    landing=landing[landing.index('    function startReturn('):].replace(
        'startWide(y,wide);transfer(true,y,wide)','transfer(true,y,wide)').replace(
        'assert(bone.SpringArmLength>wide-.1','assert(bone.TargetOffset.Z==25,report);assert(bone.SpringArmLength>wide-.1')
    for hz in (30,60,144):
        cases[f'45 raised moving landing {hz}']=wide+transfer+coast+landing.replace(
            'landing(64,900,60,0.304)',f'landing(64,1000,{hz},0.304)')
    cases['45 lost ride arm eases home']=wide+"""
        clampRide=true;ride();normalView(800,90);bone.SocketOffset.Z=-30
        run(220);assert(bone.SpringArmLength==800,report)
        clampRide=false;pc.Pawn=makePawn(84);pc.Pawn.label="SPCharacter"
        function pc.Pawn:IsAiming()return false end
        local last=800
        for i=1,240 do
            run(1)
            assert(bone.SpringArmLength>=last-.01 and bone.SpringArmLength-last<65,report)
            last=bone.SpringArmLength
        end
        at(1000,90,64);assert(bone.TargetOffset.Z==25,report);endWide()
    """
    # Survey 44 reported no submitted edit. Model a constructor which
    # enables the target bit and require that we explicitly switch it off.
    for name in ('compose a seated shot','seat limits'):
        cases['45 preset target bit '+name]=cases['44 '+name].replace(
            'tilt=0;normalView(150,80)', '''
            local constructor=UE.FSPCameraStateOverrideConfig
            function UE.FSPCameraStateOverrideConfig()
                local c=constructor()
                c.BoneOverrideConfig.bTargetOffsetOverride=true
                return c
            end
            tilt=0;normalView(150,80)''')
    chair=cases['45 preset target bit compose a seated shot'].split('        press("Left");run(65)')[0]
    chair=chair.replace('heightData="CH1 0 32"', 'heightData="CH1 25 64"')
    for name,arm,rows,key,z,y,goal in [('bench height',100,4,'Left',-22.5,0,100),
                                      ('bench distance',100,0,'Right',-17.5,0,110),
                                      ('sofa side',180,5,'Right',-17.5,8,180)]:
        cases['45 first edit '+name]=chair.replace('normalView(150,80)',f'normalView({arm},80)')+f"""
            for i=1,{rows} do press("Down")end
            press("{key}");run(100)
            assert(token and writes==1 and bone.SpringArmLength=={goal},report)
            assert(bone.SocketOffset.Y=={y} and bone.SocketOffset.Z=={z},report)
            assert(heightData=="CH1 25 64",report)
            state=1;finish();clean();assert(writes==cleared and not badStop)
        """
    cases['45 bench close to full outfit']=chair.replace(
        'normalView(150,80)','normalView(100,80);bone.SocketOffset.Z=-18')+"""
        for i=1,4 do press("Down")end
        for i=1,4 do press("Left")end
        press("Down");press("Right")
        for i=1,5 do press("Up")end
        press("Right");run(110)
        assert(bone.SpringArmLength==110 and bone.SocketOffset.Z==-38 and bone.SocketOffset.Y==8,report)
        assert(writes==6 and cleared==5 and heightData=="CH1 25 64",report)
        press("Up");press("Right");run(100)
        assert(bone.SpringArmLength==100 and bone.SocketOffset.Z==-18 and bone.SocketOffset.Y==0,report)
        finish();clean();assert(writes==cleared and not badStop)
    """
    cases['45 seat readback error releases cleanly']=chair+"""
        UE.FSPCameraStateOverrideConfig=function()error("missing preset")end
        press("Right");run(120)
        assert(not token and writes==0 and not badStop and heightData=="CH1 25 64",report)
        has("Seat binding error");has("missing preset")
        finish();clean()
    """
    # Simulate the reported default only in the incoming game struct.
    # Inspect the final request, including replacements after a menu.
    preset='return {BoneOverrideConfig=b}'
    send='function actual:EnableStateEntryPointModify(ep,tag,cfg,priority)'
    for name in ('height is absolute across menu and wheel and reset',
                 'mounted zoom does not compete with speed FOV or a menu',
                 'a menu interrupts a mounted wheel blend without a stale request',
                 'timer exit restores Show body and wide shoulder together',
                 '45 ground ride 96.82','45 raised native doors 60',
                 '45 turning swap -78.88','45 first edit sofa side'):
        rig=cases[name]
        require(rig.count(preset)==1 and send in rig,'Missing rotation fixture '+name)
        for flag,speed in (('true',0),('false',17)):
            before=f'b.bEnableRotLagOverride={flag};b.RotLagSpeed={speed};b.bEnableRotLag=true;'
            check=f"""
                local lagBone=cfg.BoneOverrideConfig
                lagSeen=true
                if lagBone.bEnableRotLagOverride~=false or lagBone.RotLagSpeed~={speed}
                    or lagBone.bEnableRotLag~=true then lagWrong=true end
            """
            test=rig.replace(preset,before+preset).replace(send,send+check)
            cases[f'45 inherit rotation {flag} '+name]=test+'\nassert(lagSeen and not lagWrong,report)'
    return cases
