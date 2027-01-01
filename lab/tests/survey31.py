"""Survey 31 camera regression scenarios."""
import survey30 as previous
from survey30 import FRAME, RIG, SHADOW, doors, photo, require, suite
from survey26 import PARTY

INTACT = """
        assert(not headHidden and body.bHiddenInGame and hair.bHiddenInGame and hides==0 and not unsafe,report)
"""

def adapt(name, script):
    script = script.replace('T30 ', 'T31 ').replace('SURVEY 30', 'SURVEY 31')
    if name.startswith(('local hidden shadows', 'existing hidden shadow', 'combined shadow caster',
                        'shadow caster can switch', 'close guard restores ordinary')):
        script = script.replace('assert(headHidden and not body.bHiddenInGame and hair.bHiddenInGame '
                                'and hides==1 and not unsafe,report)', INTACT)
        script = script.replace('assert(not headHidden and hides==1 and shows==1 and not unsafe)',
                                'assert(not headHidden and hides==0 and shows==0 and not unsafe)')
    return script

DELAY = FRAME + """
    local stopNow=actual.StopStateEntryPointModify
    function actual:StopStateEntryPointModify(handle)
        local before=bone.TargetOffset
        local ok=stopNow(self,handle)
        if ok then bone.TargetOffset=before end
        return ok
    end
"""

RIDE = FRAME + """
    readyRide()
    normalView(800,90);bone.SocketOffset.Z=-30;run(60)
    function travel(y,speedFov)
        for i=1,180 do
            local f=math.min(i/30,1)
            angle=90+f*(speedFov-90)
            if token then
                bone.SocketOffset.Y=y*(1-(angle-90)/30)
                bone.SocketOffset.Z=-30-(angle-90)/3
            end
            run(1)
            assert(token and token.side and bone.SocketOffset.Y/y>.65,report)
        end
        angle=90;bone.SocketOffset.Y=y;bone.SocketOffset.Z=-30
        checkFrame(y,0)
    end
"""

SWAP = FRAME.replace(
    'assert(b.bSocketOffsetOverride and b.bYawLimitOverride and b.bPitchLimitOverride)',
    '''if not b.bSocketOffsetOverride then
           assert(not b.bActorOffsetOverride and b.bSpringArmLengthOverride and b.bCameraFOVOverride)
           if b.bTargetOffsetOverride then
               assert(math.abs(b.TargetOffset.X^2+b.TargetOffset.Y^2-32^2)<.01)
           end
           corrections=corrections+1;token={regular=true}
           bone.SpringArmLength=b.SpringArmLength;angle=b.CameraFOV;eyeX=12-b.SpringArmLength
           bone.SocketOffset.Y=0
           return token
       end
       assert(b.bYawLimitOverride and b.bPitchLimitOverride)''').replace(
    'assert(b.SocketOffset.Y==0 or b.SocketOffset.Y==32)',
    'assert(b.SocketOffset.Y==0 or math.abs(b.SocketOffset.Y)==32)').replace(
    'bone.SocketOffset.Y=b.SocketOffset.Y\n        return token',
    'bone.SocketOffset.Y=b.SocketOffset.Y;bone.SocketOffset.Z=b.SocketOffset.Z\n        return token')

CASTER_SWAP = PARTY.replace('3 / 8', '3 / 4').replace('pc.Pawn.Mesh=main', '''
        main.CastShadow=true
        main.bCastHiddenShadow=false
        main.SetCastHiddenShadow=oldBody.SetCastHiddenShadow
        main.GetSocketLocation=oldBody.GetSocketLocation
        function pc.Pawn:K2_GetActorRotation()return {Yaw=0}end
        pc.Pawn.Mesh=main''') + SHADOW.replace('    preview()', '    tryPreview()') + """
    clearFace()
    local stale=false
    local stopNow,view=actual.StopStateEntryPointModify,mgr.GetCameraLocation
    function actual:StopStateEntryPointModify(handle)
        local before=bone.TargetOffset
        local ok=stopNow(self,handle)
        if stale and ok then bone.TargetOffset=before end
        return ok
    end
    function mgr:GetCameraLocation()
        if not stale then return view(self) end
        local p=pc.Pawn:K2_GetActorLocation()
        return {X=p.X-1,Y=p.Y,Z=p.Z+60}
    end
    function change(id,z)
        local last=body
        -- The head joint gives 72 and 60 after the height calibration.
        neckZ=z==72 and 63 or 54
        stale=true
        body,hair=swap(id,z)
        run(15)
        assert(not last.bCastHiddenShadow and body.bCastHiddenShadow and not headHidden,report)
        assert(bone.TargetOffset.X>=29,report)
    end
"""

CASES = {
    'combined shadow returns after both party switches with delayed target': CASTER_SWAP + """
        for i,z in ipairs({72,60}) do
            change(70+i,z)
            bone.TargetOffset=neutral();stale=false
            run(140);clearFace();assert(bone.TargetOffset.X>=29 and hides==0,report)
        end
        has("party 2/2");exitFace();assert(not body.bCastHiddenShadow)
    """,
    'a busy party target falls back without taking over the vector': CASTER_SWAP + """
        change(82,72)
        bone.TargetOffset={X=18,Y=-4,Z=3}
        local count=starts
        run(220)
        assert(starts==count and bone.TargetOffset.X==18 and bone.TargetOffset.Y==-4 and bone.TargetOffset.Z==3,report)
        assert(headHidden and not body.bHiddenInGame and hair.bHiddenInGame and not unsafe,report)
        exitFace()
    """,
    'previous lift still visible during extended zoom replacement': DELAY + """
        zoomData="CZ1 100000 30000";baseline(800,90);run(180)
        press("Home");for i=1,5 do press("Down") end
        for i=1,5 do
            press("Right");run(20)
            assert(bone.TargetOffset.Z==5*i and token,report)
            at(1000,90)
        end
        finish();clean();assert(corrections==releases and not badStop)
    """,
    'same tick lift replacement never submits a foreign target': DELAY + """
        heightData="CH1 10 32";checkFrame(0,10)
        press("Home");for i=1,5 do press("Down") end
        bone.TargetOffset.X=7
        press("Right");run(180)
        assert(bone.TargetOffset.X==7 and not token and sideStarts==1,report)
        finish();clean()
    """,
    'successive lift edits on the native arm': DELAY + """
        run(120);press("Home");for i=1,5 do press("Down") end
        for i=1,5 do press("Right");checkFrame(0,5*i) end
        assert(sideStarts==5 and sideStops==4 and zoomWrites==0,report)
        finish();clean()
    """,
    'negative lift and return to neutral on the wide camera': DELAY + """
        zoomData="CZ1 100000 30000";baseline(800,90);run(180)
        press("Home");for i=1,5 do press("Down") end
        for i=1,8 do press("Left");run(8);assert(bone.TargetOffset.Z==-5*i,report) end
        for i=7,1,-1 do press("Right");run(8);assert(bone.TargetOffset.Z==-5*i,report) end
        press("Right");bone.TargetOffset={X=0,Y=0,Z=0};run(60)
        assert(heightData=="CH1 0 32" and zoomWrites==0,report)
        at(1000,90);finish();clean();assert(corrections==releases)
    """,
    'changing mounted width does not expose a centered frame': FRAME + """
        readyRide();press("Insert");checkFrame(32,0);press("Home")
        for i=1,6 do press("Down") end
        for i=1,4 do
            keys.Right=true
            for f=1,8 do run(1);assert(bone.SocketOffset.Y>=32,report) end
            keys.Right=false;run(15);assert(bone.SocketOffset.Y==32+i*8,report)
        end
        finish();clean();assert(sideStarts==sideStops)
    """,
    'an opposite mounted socket is not a speed blend': FRAME + """
        readyRide();press("Insert");checkFrame(32,0)
        bone.SocketOffset.Y=-24;angle=96;run(450)
        assert(not token and sideStops==1 and sideStarts==1,report)
        finish();clean()
    """,
}

for width in (-32, 32, 64):
    CASES[f'keep mounted offset {width} across normal and faster riding'] = RIDE.replace(
        '\n    readyRide()', f'\n    heightData="CH1 0 {width}";readyRide()') + f"""
        press("Insert");checkFrame({width},0)
        travel({width},96);travel({width},99.11)
        assert(sideStarts==1 and sideStops==0,report)
        press("Insert");checkFrame(0,0);finish();clean();assert(sideStops==1)
    """

for width in (-32, 32):
    lift = 15 if width > 0 else 0
    delayed = """
        local first=token
        for i=1,16 do
            bone.SpringArmLength=914.774+i*5
            run(1);assert(token==first,report)
        end
        bone.SpringArmLength=1000
    """ if width < 0 else ''
    CASES[f'party swap preserves extended zoom and {width} before stock stop'] = SWAP + f"""
        heightData="CH1 {lift} {width}";zoomData="CZ1 100000 30000"
        baseline(800,90);run(180);press("Insert");run(90)
        at(1000,90,{width})
        pc.Pawn=makePawn(99);pc.Pawn.label="SPCharacter"
        function pc.Pawn:IsAiming()return false end
        heading=-134.929
        local a=math.rad(heading)
        function mgr:GetCameraLocation()
            local p=pc.Pawn:K2_GetActorLocation()
            local d,y=bone.SpringArmLength,bone.SocketOffset.Y
            return {{X=p.X-d*math.cos(a)-y*math.sin(a)+bone.TargetOffset.X,
                Y=p.Y-d*math.sin(a)+y*math.cos(a)+bone.TargetOffset.Y,Z=p.Z+60+bone.TargetOffset.Z}}
        end
        normalView(914.774,90);bone.SocketOffset.Z=-35.739;bone.SocketOffset.Y={width}*.574
        run(1)
        assert(token and bone.SpringArmLength==1000 and math.abs(bone.TargetOffset.X+math.sin(a)*({width}))<.1
            and math.abs(bone.TargetOffset.Y-math.cos(a)*({width}))<.1,report)
        {delayed}
        local releaseBridge=actual.StopStateEntryPointModify
        function actual:StopStateEntryPointModify(h)
            local before=bone.TargetOffset
            local ok=releaseBridge(self,h)
            if ok and before.Y~=0 and before.Z~=0 then bone.TargetOffset=before end
            return ok
        end
        bone.SocketOffset.Z=-30;run(120)
        at(1000,90,{width});assert(bone.SocketOffset.Z==-30 and zoomWrites==0)
        assert(bone.TargetOffset.Z=={lift} and bone.TargetOffset.Y==0 and bone.TargetOffset.X==0,report)
        finish();clean();assert(corrections==releases and not badStop)
    """

def scenarios():
    cases = {name:adapt(name,s) for name,s in previous.scenarios().items()}
    require(not cases.keys() & CASES.keys(), 'Duplicate case')
    cases.update({name:previous.previous.navigate(name,s) for name,s in CASES.items()})
    return cases
