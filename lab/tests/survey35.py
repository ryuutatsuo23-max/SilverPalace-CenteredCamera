"""Survey 35 camera regression scenarios."""
import survey34 as previous
from survey34 import GROUND, doors, photo, require, suite

LAND = GROUND+"""
    function startReturn(y,wide)
        startWide(y,wide);transfer(true,y,wide)
        pc.Pawn=makePawn(84);pc.Pawn.label="SPCharacter"
        function pc.Pawn:IsAiming()return false end
        phase=0;heading=165.54;run(1)
    end
    function coast(y,wide,speed,progress,dt)
        phase=progress
        bone.SocketOffset.Y=y*(1-speed)*(1-progress)
        bone.SocketOffset.Z=-40+(10-10*speed)*(1-progress)
        bone.SpringArmLength=wide-(wide-800)*speed
        angle=90+30*speed
        frame(dt)
    end
    function landing(y,wide,hz,initial)
        startReturn(y,wide)
        -- A plateau at 984.068 previously passed the stability check
        -- after 0.34 s. The last visible sample can also be 999.916.
        for i=1,math.floor(hz*.46) do
            coast(y,wide,initial,0,1/hz)
            assert(token and token.ride==wide and bone.SpringArmLength>800,report)
        end
        for i=1,hz do
            local u=i/hz
            local speed=initial*(1-u)+.00042*u
            coast(y,wide,speed,u,1/hz)
            assert(bone.SpringArmLength>=wide-(wide-800)*speed-.01,report)
            if y~=0 then assert(projected()/y>.65,report) end
        end
        for i=1,hz do
            if token and token.ride then coast(y,wide,.00042,1,1/hz) else frame(1/hz) end
            assert(bone.SpringArmLength>wide-.1 and math.abs(projected()-y)<.1,report)
        end
        assert(token and token.regular,report)
        at(wide,90,y);endWide()
        has("dismount zoom=waits 1 direct 1 expired 0")
    end
"""

CASES = {
    'field of view must settle even if the distance is already exact': LAND+"""
        startReturn(32,1000)
        for i=1,40 do
            phase=1;bone.SocketOffset.Y=0;bone.SocketOffset.Z=-40
            bone.SpringArmLength=1000;angle=92.4;run(1)
            assert(token and token.ride==1000 and projected()>31.9,report)
        end
        angle=90;run(90);at(1000,90,32);endWide()
    """,
    'a stable 999.974 frame resumes without an intervening 800 sample': LAND+"""
        startReturn(0,1000)
        for i=1,80 do
            if token and token.ride then coast(0,1000,.00013,1,1/60) else run(1) end
            assert(bone.SpringArmLength>=999.97,report)
        end
        at(1000,90,0);endWide()
    """,
    'an interrupted moving dismount releases its temporary handle': LAND+"""
        startReturn(32,1000)
        for i=1,26 do coast(32,1000,.2,0,1/60) end
        assert(token and token.ride,report)
        state=3;run(120);assert(not token,report);endWide()
        has("dismount zoom=waits 1 direct 0 expired 0")
    """,
    'an unresponsive dismount is bounded by the existing deadline': LAND+"""
        startReturn(0,950)
        for i=1,180 do
            if token and token.ride then coast(0,950,.2,0,1/60) else run(1) end
        end
        assert(not (token and token.ride),report)
        endWide();has("dismount zoom=waits 1 direct 0 expired 1")
    """,
    'a new wheel input cancels the moving dismount before it can restore': LAND+"""
        startReturn(0,1000)
        for i=1,25 do coast(0,1000,.2,0,1/60) end
        axis=1;run(1);axis=0;run(5)
        assert(not (token and token.ride),report)
        endWide();has("dismount zoom=waits 1 direct 0 expired 0")
    """,
}

for side,wide in ((0,1000),(32,1000),(-32,950),(64,900)):
    # The inherited rig verifies a specific absolute width on every apply.
    rig = LAND.replace('math.abs(b.SocketOffset.Y)==32', f'math.abs(b.SocketOffset.Y)=={abs(side)}')
    for speed in (.07966,.2,.304):
        for hz in (30,60,144):
            CASES[f'landing from {speed} with side {side} and arm {wide} at {hz} Hz'] = (
                rig+f'landing({side},{wide},{hz},{speed})')

def scenarios():
    cases = {k:s.replace('T34 ', 'T35 ').replace('SURVEY 34','SURVEY 35')
             for k,s in previous.scenarios().items()}
    require(not cases.keys() & CASES.keys(), 'Duplicate case')
    cases.update(CASES)
    return cases
