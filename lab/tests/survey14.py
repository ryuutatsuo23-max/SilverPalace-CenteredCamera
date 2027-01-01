"""Survey 14 camera regression scenarios."""
import survey13 as previous
from engine import require

ROLL = previous.WIDE + """
    local function roll(n)
        axis=n;run(1);axis=0
    end
    local function replay()
        learn();pulse(1);at(172.8,63.12);pulse(5);at(100,60)
        shift=386.388;shiftFov=72.27
        for i=1,6 do roll(-1);run(3) end
        run(48)
        at(800,90)
        assert(hits==1 and token and token.regular and corrections==releases+1)
    end
    local function catchUp()
        local same=token
        roll(-1);run(18);roll(-1)
        for i=1,80 do
            shift=386.388+(800-386.388)*i/80
            shiftFov=60+30*(shift-100)/700
            run(1);at(800,90);assert(token==same)
        end
        shift=800;shiftFov=90;run(52)
        at(800,90);assert(not token and hits==1 and releases==corrections)
    end
"""

CASES = {
    'Survey 13 fast roll with a native 386.388 then two late pulses': ROLL + """
        replay();catchUp();finish();restored(1)
        has("wide return=confirmed 1 released 1 pivot learned native 800.000/90.00/-20.00")
        has("waits 1");has("last roll");has("minimum 800.000")
    """,
    'clock alone cannot drop a corrected wide view into the hidden range': ROLL + """
        replay();local same=token;local n=corrections
        run(420);at(800,90);assert(token==same and corrections==n and hits==1)
        pulse(1);at(727.2,86.88);finish();restored(1)
        assert(releases==corrections);has("wide return=confirmed 1 released 0")
    """,
    'same outward and inward frame batch at the boundary preserves the reversal': ROLL + """
        replay();roll(-2);roll(1);run(36);at(727.2,86.88)
        assert(token.regular and hits==1);finish();restored(1);assert(corrections==releases)
    """,
    'quiet time restarts even after the travel estimate reaches zero': ROLL + """
        replay();local same=token;roll(-2);run(72);roll(-2);run(60)
        at(800,90);assert(token==same and hits==1)
        shift=800;shiftFov=90;run(70);at(800,90)
        assert(not token and corrections==releases);finish();restored(1)
    """,
    'one direct last step still releases quickly after single-notch exit': previous.WIDE + """
        baseline(727.2,86.88);enterEye();shift=765.135;shiftFov=88.5;notch();run(52)
        at(727.2,86.88);shift=800;shiftFov=90;pulse(-1);at(800,90)
        assert(not token and hits==1 and corrections==releases)
        run(30);finish();restored(1);has("last single");has("minimum 800.000")
    """,
    'outdoor correction still steps immediately when native travel is incomplete': ROLL + """
        replay();roll(2);run(35);at(553.6,79.44);roll(-2);run(40);at(800,90)
        assert(hits==2 and token.regular);run(180);at(800,90)
        assert(token.regular);finish();restored(1);assert(releases==corrections)
    """,
    'timer catches the two late outward pulses without double counting': previous.twelve.TIMERS + ROLL + """
        replay();between(-1);run(150);at(800,90);assert(token and token.regular)
        between(-1);shift=800;shiftFov=90;run(136);at(800,90)
        assert(not token and hits==1 and corrections==releases)
        finish();restored(1);clean();has("recovered 2")
    """,
    'unfocused time cannot advance a wide handoff': ROLL + """
        replay();roll(-2);run(64);local same=token
        pc.bShowMouseCursor=true;run(150);pc.bShowMouseCursor=false;run(55)
        at(800,90);assert(token==same);shift=800;shiftFov=90;run(80)
        assert(not token and releases==corrections);at(800,90);finish();restored(1)
    """,
    'confirmed shoulder survives an interrupted wide roll at a doorway': ROLL + """
        replay();press("Up");press("Right");run(28);at(800,90,32)
        indoors=true;shift=180;shiftFov=80;run(45);at(180,80,32)
        assert(token.side and corrections==releases and sideStarts==1)
        indoors=false;bone.SpringArmLength=100;angle=60;run(48);at(100,60,32)
        assert(sideStarts==1);finish();restored(1);assert(sideStops==1)
    """,
    'a missing wide stop release never starts a second shoulder handle': ROLL + """
        replay();press("Up");press("Right");run(30);at(800,90,32)
        retryFix=true;roll(-2);shift=800;shiftFov=90;run(155)
        assert(not badStop and sideStarts==1 and corrections==releases and token.side)
        at(800,90,32);finish();restored(1);assert(sideStarts==sideStops)
    """,
    'post-release audit sees transient native drift even when final zoom looks correct': previous.WIDE + """
        learn();land();run(110);assert(not token)
        normalView(659,83.96);run(5);normalView(800,90);run(35)
        at(800,90);finish();restored(1);has("minimum 659.000")
    """,
    'new input stops post-release observation': previous.WIDE + """
        learn();land();run(110);assert(not token)
        axis=1;normalView(727.2,86.88);run(1);axis=0;run(40);at(727.2,86.88)
        finish();restored(1);has("minimum 800.000")
    """,
    'wide hold survives re-entry and still returns control after native travel': ROLL + """
        replay();press("Right");run(48)
        assert(starts==2 and body.bHiddenInGame and corrections==releases)
        press("Right");run(80);at(800,90)
        assert(token.regular and not body.bHiddenInGame and hits==2)
        shift=800;shiftFov=90;roll(-2);run(140)
        at(800,90);assert(not token and corrections==releases);finish();restored(2)
    """,
    'deepest close position needs all ten underlying steps before release': ROLL + """
        learn();pulse(12);at(100,60);shift=727.2;shiftFov=86.88
        roll(-9);run(160);at(800,90);assert(token.regular and hits==1)
        shift=800;shiftFov=90;roll(-1);run(140);at(800,90)
        assert(not token and hits==1 and corrections==releases);finish();restored(1)
    """,
}

for hz in (30, 60, 120, 144, 240):
    CASES[f'late final signals while already at maximum at {hz} Hz'] = ROLL + f'local hz={hz}\n' + """
        replay();local same=token
        for i=1,5*hz do
            axis=(i==hz or i==2*hz) and -1 or 0
            local u=math.max(0,math.min(1,(i-2*hz)/(1.45*hz)))
            shift=386.388+(800-386.388)*u;shiftFov=60+30*(shift-100)/700
            mod.OnCoreTick(obj,1/hz)
            at(800,90)
            if u<1 then assert(token==same) end
        end
        assert(not token and hits==1 and corrections==releases)
        finish();restored(1);has("minimum 800.000")
    """

for reason, event in {'mount': 'ride()', 'combat': 'state=2', 'film': 'pc.bCinematicMode=true',
                      'aim': 'aim=true', 'map': 'state=3', 'dialogue': 'cam.bDialogueCameraActive=true',
                      'Observe': 'observe=true', 'new pawn': 'pc.Pawn=makePawn(84)'}.items():
    CASES['release during wide hold on '+reason] = (ROLL+'replay();run(45);'+event+
        ';run(24);assert(not token and releases==corrections);finish();restored(1)')

def scenarios():
    cases = previous.scenarios()

    def adjust(key, old, new):
        require(cases[key].count(old) == 1, 'Review legacy wide test '+key)
        cases[key] = cases[key].replace(old, new)

    # Keep the original motion, handle count and final release assertions.
    # Only the time allowed for the native camera to settle has changed.
    adjust('first inward step starts at the displayed outdoor stop', 'pulse(-1);at(800,90)',
           'pulse(-1);at(800,90);run(125)')
    adjust('corrected close step out restores head and yields at wide', 'pulse(-5);finish()',
           'pulse(-5);at(800,90);run(125);assert(not token);finish()')
    adjust('a fast roll visibly advances before the last pulse and releases at wide',
           'run(40);at(800,90)', 'run(40);at(800,90);run(125);at(800,90)')
    adjust('wide release waits for exact distance, FOV and measured character height',
           'for i=1,55 do', 'for i=1,165 do')
    adjust('extra outward rolls cannot restart the wide release', 'axis=0;run(40);at(800,90)',
           'axis=0;run(135);at(800,90)')
    adjust('no wide observation uses the saved local pivot', '==35);run(40)', '==35);run(135)')
    adjust('wide zoom with shoulder immediately returns to a socket-only request',
           'for i=1,60 do run(1)', 'for i=1,165 do run(1)')
    for hz in (30, 60, 120, 144, 240):
        key = f'last outdoor stop, delayed release and doorway at {hz} Hz'
        adjust(key, 'for i=1,hz do\n            mod.', 'for i=1,3*hz do\n            mod.')
        adjust(key, 'freed-landed>=.09*hz and freed<.65*hz', 'freed-landed>=1.59*hz and freed<2.22*hz')
    require(not cases.keys() & CASES.keys(), 'Duplicate case')
    cases.update({k: previous.RIG+v for k, v in CASES.items()})
    return cases
