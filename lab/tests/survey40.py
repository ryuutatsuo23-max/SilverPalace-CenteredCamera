"""Survey 40 camera regression scenarios."""
import survey39 as previous
from survey39 import suite, require, doors, photo, check_fountain

def scenarios():
    cases={key:s.replace('T39 ', 'T40 ').replace('SURVEY 39','SURVEY 40')
           for key,s in previous.scenarios().items()}
    for extended in (0,1):
        template=cases[f'moving doorway True persistent=True aligned 450 {extended}']
        start=template.index('indoors=true;run(27)')
        # Repeated resets on the same eye. Survey 39 lost the third one
        # at 1.276 s, just outside the original 1.25 s entry window.
        entry=template[:start]+"""
            indoors=true
            shift=180;shiftFov=80
            function drift()
                local p=bone.TargetOffset
                bone.TargetOffset={X=p.X-.75,Y=p.Y,Z=p.Z}
            end
            visible(60);drift();visible(9);drift();visible(8)
        """
        for kind,change in [('blend','drift()'),('neutral',"""
                -- The origin resets but Survey 39 still measured the same
                -- rendered lead. Keep that lens independent of the proxy.
                local read=mgr.GetCameraLocation
                local lens=read(mgr)
                function mgr:GetCameraLocation()
                    if bone.SpringArmLength==1 and bone.TargetOffset.X==0 then return lens end
                    return read(self)
                end
                bone.TargetOffset={X=0,Y=0,Z=0}
            """)]:
            cases[f'40 running entry {kind} {extended}']=entry+change+"""
                visible(35);speed=0;visible(180);nearLength(32)
                has("resumed 0");has("eye repairs=3");has("late repairs=1");exitFace()
            """
        cases[f'40 expired indoor {extended}']=template[:start]+"""
            indoors=true;visible(273)
            local p=bone.TargetOffset
            bone.TargetOffset={X=p.X-.75,Y=p.Y,Z=p.Z}
            speed=0;run(150);has("last=eye adjustment lost");has("late repairs=0");finish()
        """

    # Start with a corrected indoor shot and return through the doorway
    # without leaving first person. Catch even a single frame at 180.
    source=cases['moving doorway False persistent=True aligned 450 1']
    source=source[:source.index('indoors=false;run(27)')]
    for length in (300,500):
        setup='run(190);at(300,80)'
        if length==500:
            setup+=';for i=1,5 do pulse(-1) end;run(140);at(500,80)'
        prefs='zoomData="CZ1 0 30000";'+('bindFixture=true;indoorData="CI1 1 End";' if length==500 else '')
        cases[f'40 direct room return {length}']=prefs+source.replace(
            '\n    preview()\n','\n    '+setup+';preview()\n')+f"""
            indoors=false;visible(125);indoors=true;visible(125)
            speed=0;visible(130);shift=180;shiftFov=80
            axis=-1;run(1);axis=0
            for i=1,80 do run(1);at({length},80) end
            assert(zoomData=="CZ1 0 30000" and zoomWrites==0,report)
            exitFace()
        """
    source=cases['moving doorway True persistent=True aligned 450 1']
    cases['40 first visit indoor memory']=source[:source.index('indoors=true;run(27)')].replace(
        'baseline(800,90)','zoomData="CZ1 0 30000";baseline(800,90)')+"""
        indoors=true;visible(120);speed=0;visible(140);shift=180;shiftFov=80
        notch();at(300,80);run(90);at(300,80);exitFace()
    """

    base=cases['saved indoor option and shortcut']
    seat=base[:base.index('optData="CP2 Home 2 None 1"')]+"""
        baseline(800,90);run(140)
        UE.EWorldState.EWS_Interactive=17
        UE.ECharacterInteractionState={SitChair=19}
        state=17
    """
    for label,signal in [('actor','pc.Pawn.CharacterInteractionState=19'),
                         ('role','_SP.RoleManagerSystem={GetCharacterInteractionState_CPP=function()return 19 end}'),
                         ('posture','pc.Pawn.PostureComp={NameOfCurrentPosture="ChairLoop"}')]:
        cases['40 seat '+label]=seat+signal+"""
            run(32);press("Home");run(140)
            assert(service.w and not token,report);has("seat check=seated entries 1")
            press("Right")
            for i=1,5 do press("Down") end
            press("Right");assert(heightData=="CH1 5 32" and not token)
            press("Left");assert(heightData=="CH1 0 32" and not token)
            press("PageDown");press("Right");run(45)
            assert(service.w and not token and starts==0 and sideStarts==0,report)
            press("PageDown");press("Right");run(25)
            assert(next(traces) and not token)
            assert(traces[#traces]:find(",1,17.000,,0,32",1,true),traces[#traces])
            press("Right");press("Home");assert(not service.w)
            state=1;run(150);press("Home");assert(service.w);press("Home")
            finish();clean()
        """
    for label,block in [('unrelated','pc.Pawn.CharacterInteractionState=20'),
                        ('missing','UE.ECharacterInteractionState=nil'),
                        ('getter failure','pc.Pawn.CharacterInteractionState=nil;function pc.Pawn:GetCharacterInteractionState()error("no data")end'),
                        ('cinematic','pc.bCinematicMode=true'),('cursor','pc.bShowMouseCursor=true'),
                        ('remote','remote=true'),('wrong world','pc.Pawn.otherWorld={}'),
                        ('dialogue','cam.bDialogueCameraActive=true'),('other state','state=9')]:
        cases['40 blocked '+label]=seat+'pc.Pawn.CharacterInteractionState=19;'+block+"""
            run(30);local n=homeReads;press("Home");run(25)
            assert(not service.w and n==homeReads and not token,report);finish();clean()
        """
    cases['40 seat loss']=seat+"""
        pc.Pawn.CharacterInteractionState=19;run(30);press("Home");assert(service.w)
        pc.Pawn.CharacterInteractionState=nil;run(1);assert(not service.w)
        state=1;run(140);assert(service.w);press("Home");finish();clean()
    """
    # Match the reported height, shoulder and stock zoom settings. The
    # mock has no native camera animation, so only check settled values.
    fixture=cases['four swaps keep a left shoulder without doubling the offset']
    fixture=fixture[:fixture.index('heightData="CH1 10 -24"')].replace(
        'CP2 Home 1 Insert 1','CP2 Home 0 Insert 0')
    require('CP2 Home 0 Insert 0' in fixture,'Missing game sensitivity fixture')
    for frames in (30,120):
        cases[f'40 raised shoulder party {frames}']=fixture+f"""
            heightData="CH1 35 56"
            function mgr:GetCameraLocation()
                local p=pc.Pawn:K2_GetActorLocation()
                return {{X=p.X-400,Y=p.Y+bone.SocketOffset.Y+bone.TargetOffset.Y,Z=p.Z+60+bone.TargetOffset.Z}}
            end
            checkFrame(0,35);press("Insert");checkFrame(56,35)
            for i=1,5 do
                pc.Pawn=makePawn(80+i);pc.Pawn.label="SPCharacter"
                bone.SocketOffset.Z=-16-i
                run({frames})
            end
            run(120)
            assert(bone.TargetOffset.Z==35 and math.abs(bone.TargetOffset.Y+bone.SocketOffset.Y-56)<.1,report)
            finish();clean();assert(not token and not badStop)
        """
    cases['40 raised dismount']=fixture+"""
        heightData="CH1 35 56";readyRide();press("Insert");checkFrame(56,35)
        pc.Pawn=makePawn(84);pc.Pawn.label="SPCharacter"
        checkFrame(56,35);finish();clean();assert(not token and not badStop)
    """
    return cases
