"""Survey 34 camera regression scenarios."""
import survey33 as previous
from survey33 import WIDE, doors, photo, require, suite

GROUND = WIDE.replace('b.SpringArmLength>800', 'b.SpringArmLength>=200').replace(
    'if ok and h.ride then bone.SpringArmLength=800 end',
    'if ok and h.ride then bone.SpringArmLength=nativeArm or 800 end').replace(
    'b.SocketOffset.Z==bone.SocketOffset.Z and b.SocketOffset.X==0',
    '(b.SocketOffset.Z==bone.SocketOffset.Z or b.SocketOffset.Z==-30) and b.SocketOffset.X==0') + """
    function frame(dt)
        now=now+dt;mod.OnCoreTick(obj,dt)
    end
    function takeoff(y,wide,delay)
        startWide(y,wide)
        local function velocity() return {X=840,Y=0,Z=0} end
        if delay<0 then
            pc.Pawn.GetVelocity=velocity
            for i=1,60 do heading=i/3;run(1) end
        end
        phase=1;ride();pc.Pawn.GetVelocity=velocity
        for i=1,210 do
            local t=i/30
            local speed=math.min(.304,math.max(0,(t-delay)*.105))
            if t>5 then speed=math.max(0,.304-(t-5)*.24) end
            angle=90+30*speed
            bone.SocketOffset.Z=-30-10*speed-10*math.max(0,1-t/1.53)
            if token and token.ride then
                bone.SpringArmLength=800+(token.ride-800)*(1-speed)
                if math.abs(bone.TargetOffset.Y)<.001 then bone.SocketOffset.Y=y*(1-speed) end
            elseif i>1 then bone.SpringArmLength=800 end
            frame(1/30)
            assert(token and token.ride==wide,'lost at '..t..' '..report)
            if y~=0 then assert(projected()/y>.65,report) end
        end
        at(wide,90,y);assert(not badStop,report)
        transfer(false,y,wide);endWide()
    end
    function wheelTest(y,wide,hz)
        startWide(y,wide);transfer(true,y,wide)
        local last=wide
        local function step(sign)
            frame(1/hz)
            local length=bone.SpringArmLength
            local delta=(length-last)*sign
            assert(delta>=-.08 and delta<=1020/hz,
                'bad wheel step '..last..' to '..length..' at '..hz..' Hz '..report)
            assert(bone.SocketOffset.Y==y and not badStop,report)
            last=length
        end
        axis=1;step(-1);axis=0
        for i=1,hz do
            local t=i/hz
            nativeArm=800-62.4*(1-(1-t)^1.55)
            angle=90+(nativeArm-800)/24
            if not (token and token.ride) then bone.SpringArmLength=nativeArm end
            step(-1)
            if i==math.floor(.2*hz) then assert(last>805 and last<wide-10,report) end
        end
        assert(not (token and token.ride),report)
        at(737.6,87.4,y)
        pulse(-1);at(737.6,87.4,y)
        angle=90;nativeArm=800;bone.SpringArmLength=800;run(60)
        last=800;axis=-1;step(1);axis=0
        for i=1,hz do
            step(1)
            if i==math.floor(.2*hz) then assert(last>810 and last<wide-10,report) end
        end
        at(wide,90,y);assert(token and token.ride==wide,report)
        endWide()
    end
"""

CASES = {
    'boosted inward tick meets the hidden native arm without a second jump': GROUND+"""
        startWide(32,1000);transfer(true,32,1000)
        bone.SocketOffset.Z=-32;angle=96;bone.SpringArmLength=960
        bone.SocketOffset.Y=25.6;run(30)
        local last=960
        for i=0,60 do
            nativeArm=800-62.4*i/60
            angle=96+(nativeArm-800)*.8/24
            bone.SocketOffset.Y=25.6
            bone.SpringArmLength=800+((token.ride or nativeArm)-800)*.8
            axis=i==0 and 1 or 0
            frame(1/60)
            local lens=800+((token.ride or nativeArm)-800)*.8
            assert(lens<=last+.01 and last-lens<15 and token.side,report)
            last=lens
        end
        assert(not token.ride and math.abs(last-750.08)<.01,report)
        endWide()
    """,
    'centered mount with height set confirms at speed before resting': GROUND+"""
        startWide(0,1000);menu(13);press("Right");run(90)
        ride();run(1);angle=96;bone.SocketOffset.Z=-32
        for i=1,240 do
            bone.SpringArmLength=960;bone.TargetOffset.Z=4;frame(1/60)
            assert(token and token.ride==1000,report)
        end
        angle=90;bone.SocketOffset.Z=-30;bone.SpringArmLength=1000;bone.TargetOffset.Z=5
        run(120);at(1000,90,0);assert(token and token.ride==1000,report);endWide()
    """,
    'a different pivot does not turn a single tick into a deep zoom': GROUND+"""
        startWide(0,1000);transfer(true,0,1000)
        bone.SocketOffset.Z=-40
        for i=1,40 do
            axis=i==1 and 1 or 0;run(1)
            assert(bone.SpringArmLength>=800,report)
        end
        at(800,90,0);endWide()
    """,
    'a long frame during a mounted roll cannot skip the whole curve': GROUND+"""
        startWide(32,1000);transfer(true,32,1000)
        axis=1;run(1);axis=0;run(2);frame(.51)
        assert(bone.SpringArmLength>940 and bone.SpringArmLength<1000,report)
        run(90);at(800,90,32);endWide()
    """,
    'a fast mount clamped at 800 still yields to the game': GROUND+"""
        startWide(0,1000);ride();clampRide=true;run(1);normalView(800,96);bone.SocketOffset.Z=-32
        run(300);at(800,96,0);assert(not token,report)
        local attempts=sideStarts;run(120);assert(sideStarts==attempts);endWide()
    """,
    'reversing a mounted roll keeps the original distance and side': GROUND+"""
        startWide(-32,950);transfer(true,-32,950)
        axis=1;run(1);axis=0;run(10)
        local mid=bone.SpringArmLength;assert(mid>800 and mid<950,report)
        axis=-1;run(1);axis=0;run(2);assert(math.abs(bone.SpringArmLength-mid)<10,report)
        run(60);at(950,90,-32)
        pulse(1);run(60);at(800,90,-32)
        pulse(-1);run(60);at(950,90,-32);endWide()
    """,
    'repeated ticks do not extend the mounted blend deadline': GROUND+"""
        startWide(0,1000);transfer(true,0,1000)
        for i=1,6 do axis=1;run(1);axis=0;run(4) end
        at(800,90,0);assert(not token,report)
        for i=1,6 do axis=-1;run(1);axis=0;run(4) end
        at(1000,90,0);endWide()
    """,
    'a menu interrupts a mounted wheel blend without a stale request': GROUND+"""
        startWide(32,1000);transfer(true,32,1000)
        axis=1;run(1);axis=0;run(7)
        assert(bone.SpringArmLength<1000 and bone.SpringArmLength>800,report)
        state=3;run(90);assert(not token,report);endWide()
    """,
}

for side,wide in ((0,1000),(32,1000),(-32,950)):
    for start in (-1,0,1.35,1.5,1.65,2.1):
        CASES[f'moving at {start}s with shoulder {side} and arm {wide}'] = (
            GROUND+f'takeoff({side},{wide},{start})')
    for rate in (30,60,144,240):
        CASES[f'roll both ways at {rate} Hz with shoulder {side} and arm {wide}'] = (
            GROUND+f'wheelTest({side},{wide},{rate})')

def scenarios():
    cases = {k:s.replace('T33 ', 'T34 ').replace('SURVEY 33','SURVEY 34')
             for k,s in previous.scenarios().items()}
    require(not cases.keys() & CASES.keys(), 'Duplicate case')
    cases.update(CASES)
    return cases
