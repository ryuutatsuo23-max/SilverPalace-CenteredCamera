"""Survey 33 camera regression scenarios."""
import survey32 as previous
from survey32 import CROSS, IDLE, doors, photo, require, suite

RIDE = """
    local applyRide,stopRide=actual.EnableStateEntryPointModify,actual.StopStateEntryPointModify
    function actual:EnableStateEntryPointModify(ep,tag,cfg,priority)
        local b=cfg.BoneOverrideConfig
        if not (b.bSpringArmLengthOverride and not b.bCameraFOVOverride) then
            return applyRide(self,ep,tag,cfg,priority)
        end
        assert(ep==7 and tag==0 and priority==0 and not token and not b.bActorOffsetOverride
            and not cfg.bZoomResetEnabled and b.SpringArmLength>800 and b.SpringArmLength<=1000)
        if b.bSocketOffsetOverride then
            assert(b.SocketOffset.Z==bone.SocketOffset.Z and b.SocketOffset.X==0)
            bone.SocketOffset.Y=b.SocketOffset.Y
        end
        if b.bTargetOffsetOverride then bone.TargetOffset=b.TargetOffset end
        if not clampRide then bone.SpringArmLength=b.SpringArmLength end
        token={side=true,ride=b.SpringArmLength}
        sideStarts=sideStarts+1
        return token
    end
    function actual:StopStateEntryPointModify(h)
        local ok=stopRide(self,h)
        if ok and h.ride then bone.SpringArmLength=800 end
        return ok
    end
    function startWide(y,wide)
        heightData="CH1 0 "..(y==0 and 32 or y)
        zoomData="CZ1 "..(wide*100).." 30000"
        baseline(800,90);bone.SocketOffset.Z=-40;run(180)
        if y~=0 then press("Insert") end
        run(120);at(wide,90,y)
    end
    function endWide()
        assert(zoomWrites==0,report)
        finish();clean()
        assert(sideStarts==sideStops and corrections==releases and not badStop)
    end
"""

WIDE = CROSS.replace('    function projected()', RIDE+'    function projected()').replace(
    'bone.SpringArmLength=length+(800-length)*phase',
    'assert(bone.SpringArmLength==wide,"arm during blend "..i.." "..report)').replace(
    'assert(math.abs(projected()-y)<.05,"settle frame "',
    'assert(bone.SpringArmLength==wide and math.abs(projected()-y)<.05,"settle frame "').replace(
    'at(riding and 800 or wide,90,y)', 'at(wide,90,y)')

CASES = {
    'predict the quick forward idle before it reaches the near plane': IDLE+"""
        pc.bShowMouseCursor=false;tilt=-56.057
        pose(-9.561,-11.037,48,80,true)
        local function lean(dt,h,n)
            headLead,neckLead=h,n
            now=now+dt;mod.OnCoreTick(obj,dt);clearFace()
        end
        lean(.0703,-8.994,-10.211);lean(.0989,-6.134,-7.004)
        lean(.1275,-.603,-1.132);lean(.0567,5.637,4.533)
        lean(.0499,11.549,8.988);lean(.0693,14.975,11.153)
        pose(0,0,48,100,true);exitFace()
    """,
    'two missing joint intervals in a deep backward roll stay visible': IDLE+"""
        tilt=-89.9
        for i=1,2 do
            pose(-66,-68,48,20,true)
            noPose=true;pose(0,0,48,26,true)
            noPose=false;pose(-68,-67,48,10,true);pose(-110,-108,48,12,true)
        end
        pose(0,0,48,80,true)
        pc.bShowMouseCursor=false;exitFace()
    """,
    'a missing rear pose still times out and releases cleanly': IDLE+"""
        pose(-67,-68,48,20,true);noPose=true;pose(0,0,48,15,true)
        pose(0,0,48,35);assert(body.bHiddenInGame,report)
        noPose=false;pose(0,0,48,100);clearFace();exitFace()
    """,
    'a real lean toward the lens always ends rear tolerance': IDLE+"""
        pose(-67,-68,48,20,true);noPose=true;pose(0,0,48,10,true)
        noPose=false;pose(24,22,48,5);assert(body.bHiddenInGame,report)
        pose(0,0,48,100);clearFace();exitFace()
    """,
    'looking up during a missing rear pose cancels the grace period': IDLE+"""
        pose(-67,-68,48,20,true);noPose=true;pose(0,0,48,10,true)
        tilt=0;pose(0,0,48,7);assert(body.bHiddenInGame,report);exitFace()
    """,
    'mounted scroll in gives control back without overwriting outdoor zoom': WIDE+"""
        startWide(32,1000);transfer(true,32,1000)
        pulse(1);run(120);at(800,90,32);assert(token and not token.ride,report)
        bone.SpringArmLength=620;run(60);pulse(-1);at(620,90,32)
        bone.SpringArmLength=800;run(60);pulse(-1);run(90);at(1000,90,32)
        endWide()
    """,
    'a centered ride can recover its extended limit after using game zoom': WIDE+"""
        startWide(0,950);transfer(true,0,950)
        pulse(1);run(120);at(800,90,0);assert(not token,report)
        pulse(-1);run(120);at(950,90,0);transfer(false,0,950)
        endWide()
    """,
    'disabling extension while mounted returns to the ordinary limits': WIDE+"""
        startWide(32,1000);transfer(true,32,1000);menu(8);press("Right")
        run(120);at(800,90,32);pulse(-1);run(60);at(800,90,32)
        assert(zoomData=="CZ1 80000 18000" and zoomWrites==1,report)
        finish();clean();assert(sideStarts==sideStops and corrections==releases)
    """,
    'mounted shoulder shortcut and height edits preserve the wide view': WIDE+"""
        startWide(0,1000);transfer(true,0,1000)
        press("Insert");run(90);at(1000,90,32)
        menu(13);press("Right");checkFrame(32,5);at(1000,90,32)
        press("Insert");checkFrame(0,5);at(1000,90,0)
        endWide()
    """,
    'mounted zoom does not compete with speed FOV or a menu': WIDE+"""
        startWide(32,1000);transfer(true,32,1000)
        local h=token;angle=99;bone.SocketOffset.Y=25.6;run(140)
        at(1000,99,25.6);assert(h==token and token.ride==1000,report)
        bone.SpringArmLength=960;run(140);at(960,99,25.6);assert(h==token,report)
        bone.SpringArmLength=1000
        angle=90;bone.SocketOffset.Y=32;run(120);at(1000,90,32)
        state=3;run(60);assert(not token,report);endWide()
    """,
    'a clamped mounted arm releases only zoom and keeps the shoulder': WIDE+"""
        startWide(32,1000);clampRide=true;ride();normalView(800,90);bone.SocketOffset.Z=-30
        run(250);at(800,90,32);assert(token and not token.ride,report)
        local h=token;run(150);assert(h==token);endWide()
    """,
    'ordinary mounting stays at 800 without Extended zoom': WIDE+"""
        optData="CP2 Home 1 Insert 0"
        startWide(32,800);transfer(true,32,800);pulse(-1);run(60)
        at(800,90,32);assert(token and not token.ride,report)
        transfer(false,32,800);endWide()
    """,
}

for side,wide in ((0,1000),(32,1000),(-32,1000),(0,950)):
    CASES[f'keep outdoor {wide} with side {side} on both mount transitions'] = WIDE+f"""
        startWide({side},{wide})
        transfer(true,{side},{wide});transfer(false,{side},{wide})
        run(120);has("mount 1 dismount 1 settled 2");at({wide},90,{side});endWide()
    """

def scenarios():
    cases = {k:s.replace('T32 ', 'T33 ').replace('SURVEY 32','SURVEY 33')
             for k,s in previous.scenarios().items()}
    require(not cases.keys() & CASES.keys(), 'Duplicate case')
    cases.update(CASES)
    return cases
