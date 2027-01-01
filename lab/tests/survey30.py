"""Survey 30 camera regression scenarios."""
import re
import survey29 as previous
from survey29 import suite, require, doors, photo, PANEL, RIG

def adapt(name,s):
    s=s.replace('SURVEY 29','SURVEY 30').replace('T29 ','T30 ').replace(' / 5"',' / 7"')
    if name.startswith('changing the range while'):
        s=s.replace('enterEye();press("Up")','enterEye();press("Up");press("Up");press("Up")')
    if name.startswith('shoulder binding ignores'):
        s=s.replace('for i=1,6 do press("Up") end','for i=1,3 do press("Down") end')
    if name.startswith('bound page down'):
        s=s.replace('"First person","First person","Detailed trace","1 / 4"',
                    '"Camera","Shoulder view","Detailed trace","1 / 7"').replace('row=1 fault','row=4 fault')
    if name.startswith('new label arrow'):
        s=s.replace('"Extended zoom"})','"Extended zoom","Camera height","Shoulder offset"})')
    if 'function cursorOn()' in s or 'function click(id,inside)' in s:
        s=re.sub(r'(click\(|buttons\[)(1[3-9]|20)(?=[,\]])',
                 lambda m:m[1]+str(int(m[2])+2),s)
        for old,new in (('for id=18,20','for id=20,22'),('id-18','id-20'),('#buttons==21','#buttons==29'),
                        ('#buttons==42','#buttons==58'),('buttons[22].parent','buttons[30].parent'),
                        ('0,13,18,19,20,','0,15,20,21,22,'),('4,5,6,7,8,15,16,17','4,5,6,7,8,13,14,17,18,19,23,24,25,26,27,28'),
                        ('1,2,3,12,14','1,2,3,12,16'),('+408*','+488*'),('124,164,204,244})','124,164,204,244,324,364})'),
                        ('{15,17}','{17,19}'),('id==15','id==17'),('{15,222,36},{16,258,64},{17,322,36}',
                            '{17,222,36},{18,258,64},{19,322,36}')):
            s=s.replace(old,new)
    return s

FRAME=RIG+"""
    local make=UE.FSPCameraStateOverrideConfig
    function UE.FSPCameraStateOverrideConfig()
        local cfg=make()
        cfg.BoneOverrideConfig.bTargetOffsetOverride=false
        return cfg
    end
    bone.TargetOffset={X=0,Y=0,Z=0}
    local apply,release=actual.EnableStateEntryPointModify,actual.StopStateEntryPointModify
    function actual:EnableStateEntryPointModify(ep,tag,cfg,priority)
        local b=cfg.BoneOverrideConfig
        if b.bSpringArmLengthOverride then
            local handle=apply(self,ep,tag,cfg,priority)
            if b.bTargetOffsetOverride then bone.TargetOffset=b.TargetOffset end
            return handle
        end
        assert(ep==7 and tag==0 and priority==0 and not token and not b.bActorOffsetOverride
            and not b.bCameraFOVOverride and not cfg.bZoomResetEnabled)
        if b.bTargetOffsetOverride then bone.TargetOffset=b.TargetOffset end
        if b.bSocketOffsetOverride then
            assert(b.SocketOffset.Z==bone.SocketOffset.Z and b.SocketOffset.X==0)
            if not ignoreSide then bone.SocketOffset.Y=b.SocketOffset.Y end
        end
        token={side=true}
        sideStarts=sideStarts+1
        return token
    end
    function actual:StopStateEntryPointModify(handle)
        local ok=release(self,handle)
        if ok then bone.TargetOffset={X=0,Y=0,Z=0} end
        return ok
    end
    optData="CP2 Home 1 Insert 1";bindFixture=true
    baseline(400,75)
    function checkFrame(y,z)
        run(120)
        assert(math.abs(bone.SocketOffset.Y-y)<.01 and bone.TargetOffset.Z==z and not badStop,report)
    end
    function readyRide()
        ride();normalView(400,75);bone.SocketOffset.Z=-30
        run(120)
    end
"""

SHADOW=previous.POSE.replace('    preview()',"""    body.CastShadow=true;body.bCastHiddenShadow=false
    function body:SetCastHiddenShadow(on) self.bCastHiddenShadow=on end
    preview()""").replace('    for i=1,3 do press("Up") end\n    press("Right");run(90)','    run(120)')

NEW={
    'mounted shortcut toggles one measured socket without borrowing arm or FOV':FRAME+"""
        readyRide();press("Insert");checkFrame(32,0);at(400,75,32)
        bone.SpringArmLength=200;angle=70;checkFrame(32,0);at(200,70,32)
        press("Insert");checkFrame(0,0);at(200,70)
        finish();clean();assert(sideStarts==1 and sideStops==1 and zoomWrites==0,report)
    """,
    'height and left shoulder survive boost and dismount':FRAME+"""
        heightData="CH1 15 -24";readyRide();press("Insert");checkFrame(-24,15)
        angle=115;bone.SocketOffset.Z=20;checkFrame(-24,15);at(400,115,-24)
        angle=75;bone.SocketOffset.Z=-30;checkFrame(-24,15)
        pc.Pawn=makePawn(84);pc.Pawn.label="SPCharacter";checkFrame(-24,15);press("Insert");checkFrame(0,15)
        finish();clean();assert(sideStarts==sideStops and not token)
    """,
    'ignored mounted request retires without retrying every sample':FRAME+"""
        ignoreSide=true;readyRide();press("Insert");run(600)
        assert(sideStarts==1 and sideStops==1 and not token,report)
        finish();clean()
    """,
    'four swaps keep height and centered socket':FRAME+"""
        heightData="CH1 10 -24";checkFrame(0,10)
        for id=1,4 do
            pc.Pawn=makePawn(80+id);pc.Pawn.label="SPCharacter"
            bone.SocketOffset.Z=-16-id
            checkFrame(0,10);assert(bone.SocketOffset.Z==-16-id)
            assert(bone.TargetOffset.X==0 and bone.TargetOffset.Y==0)
        end
        finish();clean();assert(sideStarts==sideStops and sideStarts==5)
    """,
    'four swaps keep a left shoulder without doubling the offset':FRAME+"""
        heightData="CH1 10 -24"
        function mgr:GetCameraLocation()
            local p=pc.Pawn:K2_GetActorLocation()
            return {X=p.X-400,Y=p.Y+bone.SocketOffset.Y+bone.TargetOffset.Y,Z=p.Z+60+bone.TargetOffset.Z}
        end
        checkFrame(0,10);press("Insert");checkFrame(-24,10)
        for id=1,4 do
            pc.Pawn=makePawn(80+id);pc.Pawn.label="SPCharacter"
            bone.SocketOffset.Z=-16-id
            run(120)
            assert(bone.TargetOffset.Z==10 and math.abs(bone.TargetOffset.Y+bone.SocketOffset.Y+24)<.1,report)
            assert(bone.SocketOffset.Z==-16-id)
        end
        press("Insert");checkFrame(0,10);finish();clean();assert(sideStarts==sideStops)
    """,
    'height-only handle allows room and street zoom restoration':FRAME+"""
        heightData="CH1 10 32";zoomData="CZ1 80000 15600";baseline(800,90)
        checkFrame(0,10);cross(true,180,80);run(210);checkFrame(0,10);at(156,80)
        cross(false,800,90);run(210);checkFrame(0,10);at(800,90)
        finish();clean();assert(zoomWrites==0 and not token)
    """,
    'close guard restores ordinary Show body on unsupported target':RIG+SHADOW.split('    run(120)')[0]+"""
        noPose=true
        function body:GetSocketLocation(k) return nil end
        run(270);assert(headHidden and not body.bHiddenInGame and hair.bHiddenInGame)
        finish();clean();assert(not body.bCastHiddenShadow and not headHidden)
    """,
    'height is absolute across menu and wheel and reset':FRAME+"""
        heightData="CH1 10 32";baseline(800,90);checkFrame(0,10)
        state=3;run(60);assert(not token and bone.TargetOffset.Z==0)
        state=1;checkFrame(0,10);pulse(1);checkFrame(0,10)
        assert(bone.SpringArmLength<800 and zoomWrites>0,report)
        press("Home");for i=1,5 do press("Down") end
        press("Left");checkFrame(0,5);press("Left");checkFrame(0,0)
        finish();clean()
    """,
    'occupied third person target never overwritten':FRAME+"""
        heightData="CH1 20 32";bone.TargetOffset.X=5;run(210)
        assert(bone.TargetOffset.X==5 and sideStarts==0 and not token);finish();clean()
    """,
    'invalid settings and denied height storage':FRAME+"""
        heightData="CH1 500 0";rejectHeight=true;checkFrame(0,0);press("Home")
        for i=1,5 do press("Down") end
        press("Left");checkFrame(0,-5);assert(heightData=="CH1 500 0");finish();clean()
    """,
    'combined shadow caster keeps geometry in Show body without Face view':RIG+SHADOW+"""
        clearFace();has("face=Off");assert(body.bCastHiddenShadow)
        for i=1,180 do heading=i;run(1) end
        run(90);clearFace();assert(bone.TargetOffset.X < -28)
        noPose=true;run(20);assert(headHidden and not body.bHiddenInGame)
        noPose=false;run(120);clearFace()
        exitFace();assert(not body.bCastHiddenShadow)
    """,
    'shadow caster can switch to Face view and back independently':RIG+SHADOW+"""
        clearFace();press("Down");press("Right");run(150);clearFace();has("face=On")
        press("Right");run(150);clearFace();has("face=Off")
        exitFace()
    """,

    'range ends and resets never rewrite unrelated controls':PANEL+"""
        run(60);press("Home");pc.bShowMouseCursor=true;run(8)
        for i=1,16 do click(25,true);click(28,true) end
        assert(heightData=="CH1 60 64")
        for i=1,24 do click(23,true);click(26,true) end
        assert(heightData=="CH1 -40 -64")
        click(24,true);click(27,true);assert(heightData=="CH1 0 32")
        finish()
    """,
    'default Camera page, height and shoulder controls':PANEL+"""
        run(60);press("Home");page("Camera","Shoulder view","Run checks","1 / 7")
        for i=1,5 do press("Down")end
        press("Right");assert(heightData=="CH1 5 32")
        press("Down");press("Left");assert(heightData=="CH1 5 24")
        pc.bShowMouseCursor=true;run(8)
        click(23,true);click(26,true);assert(heightData=="CH1 0 16")
        click(25,true);click(28,true);assert(heightData=="CH1 5 24")
        click(24,true);click(27,true);assert(heightData=="CH1 0 32")
        finish()
    """,
}

def scenarios():
    cases={name:adapt(name,s) for name,s in previous.scenarios().items()}
    require(not cases.keys() & NEW.keys(),'Duplicate case')
    # This formerly unsupported shortcut is now exercised on a riding
    # camera. An invalid arm still cannot acquire an on-foot handle.
    old=cases.pop('no shoulder shortcut on mount, including close range')
    cases['mounted shortcut leaves an invalid arm alone']=old.replace('shoulder=Off','shoulder=On')
    return {**cases,**{name:previous.navigate(name,s) for name,s in NEW.items()}}
