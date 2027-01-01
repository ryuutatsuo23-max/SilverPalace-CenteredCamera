"""Survey 32 camera regression scenarios."""
import survey31 as previous
from survey31 import FRAME, SWAP, doors, photo, require, suite
from survey30 import PANEL

CROSS = SWAP + """
    function projected()
        local a=math.rad(heading or 0)
        local t=bone.TargetOffset
        return bone.SocketOffset.Y+(t.Y*math.cos(a)-t.X*math.sin(a))*(phase or 1)
    end
    function mgr:GetCameraLocation()
        local p=pc.Pawn:K2_GetActorLocation()
        local a=math.rad(heading or 0)
        local c,s=math.cos(a),math.sin(a)
        local d,y=bone.SpringArmLength,bone.SocketOffset.Y
        return {X=p.X-d*c-y*s+bone.TargetOffset.X*(phase or 1),
            Y=p.Y-d*s+y*c+bone.TargetOffset.Y*(phase or 1),Z=p.Z+60+bone.TargetOffset.Z}
    end
    function transfer(riding,y,wide)
        if riding then ride()
        else
            pc.Pawn=makePawn(84);pc.Pawn.label="SPCharacter"
            function pc.Pawn:IsAiming()return false end
        end
        local first,last=riding and -40 or -30,riding and -30 or -40
        local length=riding and wide or 800
        heading=riding and -63.75 or -2.54
        phase=0;run(1)
        for i=1,90 do
            phase=i/90
            bone.SocketOffset.Y=y*(1-phase)
            bone.SocketOffset.Z=first+(last-first)*phase
            bone.SpringArmLength=length+(800-length)*phase
            run(1)
            assert(math.abs(projected()-y)<.05,
                   "handoff frame "..i.." target "..bone.TargetOffset.Y.." "..report)
        end
        for i=1,120 do
            run(1)
            assert(math.abs(projected()-y)<.05,"settle frame "..i.." "..report)
        end
        assert(math.abs(bone.TargetOffset.Y)<.05 and math.abs(bone.SocketOffset.Y-y)<.05,report)
        at(riding and 800 or wide,90,y)
    end
"""

RESET = SWAP.replace('math.abs(b.SocketOffset.Y)==32','math.abs(b.SocketOffset.Y)<=64') + \
    PANEL[PANEL.index('    UE.ESlateVisibility.SelfHitTestInvisible'):] + """
    function resetFrame()
        run(120);press("Insert");run(150);press("Home")
        assert(bone.SocketOffset.Y==64 and bone.TargetOffset.Z==10,report)
        local length=bone.SpringArmLength
        if zoomData then assert(length==1000,report) end
        pc.bShowMouseCursor=true;run(12)
        local before=token
        click(24,true);run(60)
        assert(heightData=="CH1 0 64" and token==before and bone.SocketOffset.Y==64,report)
        click(27,true);run(80)
        assert(heightData=="CH1 0 32" and token==before and bone.SocketOffset.Y==64,report)
        pc.bShowMouseCursor=false
        for i=1,70 do
            run(1);assert(bone.SocketOffset.Y>=32 and bone.SpringArmLength==length,"release "..i.." "..report)
        end
        checkFrame(32,0);has("deferred 1")
        finish();clean();assert(sideStarts==sideStops and corrections==releases)
    end
"""

COMBINED = 'combined shadow caster keeps geometry in Show body without Face view'

IDLE = previous.scenarios()[COMBINED].split('        clearFace();has("face=Off")')[0]+"""
    clearFace();tilt=-40.56;pc.bShowMouseCursor=true;run(30)
    function pose(h,n,z,frames,visible)
        headLead,neckLead,neckZ=h,n,z
        for i=1,frames do
            run(1)
            assert(not headHidden and body.bCastHiddenShadow and not unsafe,report)
            if visible then clearFace() end
        end
    end
"""

CASES = {
    'mounted Alt clicks on both reset numbers hold the original side': RESET+"""
        heightData="CH1 10 64";readyRide();resetFrame()
    """,
    'on foot Alt clicks on both reset numbers hold the original side': RESET+"""
        heightData="CH1 10 64";resetFrame()
    """,
    'extended Alt clicks keep the zoom and shoulder together': RESET+"""
        heightData="CH1 10 64";zoomData="CZ1 100000 30000";baseline(800,90);run(180)
        resetFrame()
    """,
    'Alt reset after a character swap preserves the measured camera side': RESET+"""
        heightData="CH1 0 64";run(120);press("Insert");run(90)
        function mgr:GetCameraLocation()
            local p=pc.Pawn:K2_GetActorLocation()
            return {X=p.X-400,Y=p.Y+bone.SocketOffset.Y+bone.TargetOffset.Y,Z=p.Z+60}
        end
        pc.Pawn=makePawn(81);pc.Pawn.label="SPCharacter"
        function pc.Pawn:IsAiming()return false end
        run(150);press("Home");assert(bone.TargetOffset.Y==64,report)
        pc.bShowMouseCursor=true;run(12);click(27,true);run(60)
        assert(bone.TargetOffset.Y==64 and heightData=="CH1 0 32",report)
        pc.bShowMouseCursor=false
        for i=1,70 do
            run(1);assert(bone.SocketOffset.Y+bone.TargetOffset.Y>=32,report)
        end
        checkFrame(32,0);finish();clean();assert(sideStarts==sideStops)
    """,
    'a missing ride binding never disables the shoulder preference': FRAME+"""
        run(120);press("Insert");checkFrame(32,0)
        local apply=actual.EnableStateEntryPointModify
        function actual:EnableStateEntryPointModify(ep,tag,cfg,priority)
            if cfg.BoneOverrideConfig.bTargetOffsetOverride then error("unsupported") end
            return apply(self,ep,tag,cfg,priority)
        end
        ride();normalView(800,90);bone.SocketOffset.Z=-30
        checkFrame(32,0);press("Insert");checkFrame(0,0)
        finish();clean();assert(sideStarts==sideStops)
    """,
    'stopping in a menu releases the temporary target and keeps the new height': CROSS+"""
        heightData="CH1 15 32";baseline(800,90);run(120);press("Insert");checkFrame(32,15)
        heading=-63.75;ride();normalView(800,90);bone.SocketOffset.Z=-30;run(8)
        local a=math.rad(heading)
        assert(math.abs(bone.TargetOffset.X+32*math.sin(a))<.01 and
            math.abs(bone.TargetOffset.Y-32*math.cos(a))<.01 and bone.TargetOffset.Z==15,report)
        state=3;run(60);assert(not token and bone.TargetOffset.Y==0 and bone.TargetOffset.Z==0,report)
        state=1;checkFrame(32,15);finish();clean();assert(sideStarts==sideStops)
    """,
    'smallest character keeps a head through both idle returns and the pose gap': IDLE+"""
        pose(-26,-22,35,6,true);pose(-2.9,-2.8,45,5,true);pose(6.8,4.09,50,5,true)
        pose(0,0,48,60);clearFace()
        noPose=true;pose(0,0,48,30)
        assert(body.bHiddenInGame and hair.bHiddenInGame and hides==0,report)
        noPose=false;pose(0,0,48,100);clearFace()
        pose(-3.1,-4.13,42,5,true);pose(2.42,1.42,42,5,true);pose(12.23,9.23,48,5,true)
        pose(0,0,48,100);clearFace()
        assert(hides==0 and shows==0)
        pc.bShowMouseCursor=false;exitFace();assert(not body.bCastHiddenShadow)
    """,
    'fully verified rig tolerates an inverted idle without shrinking the head': IDLE+"""
        pose(-5,-6,-62,40);clearFace();pose(0,0,48,90);clearFace()
        pc.bShowMouseCursor=false;exitFace()
    """,
    'temporary hidden caster stays intact until a fresh pose clears the lens': IDLE+"""
        pose(25,20,45,10)
        assert(body.bHiddenInGame and hair.bHiddenInGame,report)
        pose(0,0,48,100);clearFace()
        pc.bShowMouseCursor=false;exitFace();assert(not body.bCastHiddenShadow)
    """,
    'prolonged loss of a verified pose restores guarded body view': IDLE+"""
        noPose=true;run(180)
        assert(headHidden and not body.bHiddenInGame and hair.bHiddenInGame,report)
        noPose=false;run(150);clearFace()
        pc.bShowMouseCursor=false;exitFace();assert(not body.bCastHiddenShadow)
    """,
    'leaving during the missing pose restores all shadow and mesh flags': IDLE+"""
        noPose=true;pose(0,0,48,20);exitFace()
        assert(not body.bCastHiddenShadow and not body.bHiddenInGame and not hair.bHiddenInGame)
    """,
    'an unrelated target blocks the temporary ride request': FRAME+"""
        checkFrame(0,0);press("Insert");checkFrame(32,0)
        local release=actual.StopStateEntryPointModify
        function actual:StopStateEntryPointModify(h)
            local ok=release(self,h)
            if ok then bone.TargetOffset.X=7 end
            return ok
        end
        ride();normalView(800,90);bone.SocketOffset.Z=-30
        run(120);assert(bone.TargetOffset.X==7,report);has("mount 0 dismount 0")
        finish();clean()
    """,
}

for side,wide in ((32,1000),(-32,800),(32,800)):
    CASES[f'keep side {side} on both horse transitions with zoom {wide}'] = CROSS+f"""
        heightData="CH1 0 {side}";zoomData="CZ1 {wide*100} 30000"
        baseline(800,90);bone.SocketOffset.Z=-40;run(180)
        press("Insert");run(120);at({wide},90,{side})
        transfer(true,{side},{wide});transfer(false,{side},{wide})
        run(120);has("mount 1 dismount 1 settled 2");assert(zoomWrites==0,report)
        finish();clean();assert(sideStarts==sideStops and corrections==releases and not badStop)
    """

def scenarios():
    cases = {k:s.replace('T31 ', 'T32 ').replace('SURVEY 31','SURVEY 32')
             for k,s in previous.scenarios().items()}
    # A short missing pose on a verified combined caster now keeps the
    # shadow geometry intact, unlike the unsupported-rig fallback.
    cases[COMBINED] = cases[COMBINED].replace(
        'noPose=true;run(20);assert(headHidden and not body.bHiddenInGame)',
        'noPose=true;run(20);assert(not headHidden and body.bHiddenInGame and body.bCastHiddenShadow)')
    require(not cases.keys() & CASES.keys(), 'Duplicate case')
    cases.update(CASES)
    return cases
