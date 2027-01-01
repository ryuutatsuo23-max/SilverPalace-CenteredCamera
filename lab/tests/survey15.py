"""Survey 15 camera regression scenarios."""
import survey14 as previous
from engine import require

def controls(case):
    case = (case.replace('#buttons==7', '#buttons==8')
            .replace('#buttons==14', '#buttons==16').replace('buttons[8].parent', 'buttons[9].parent')
            .replace('424*1.2', '454*1.2').replace('buttons[5].down', 'buttons[7].down')
            .replace('menu(6)', 'menu(4)')
            .replace('menu(5);press("Right");press("Down");press("Down")',
                     'menu(3);press("Right");press("Up");press("Up")')
            .replace('sideOn();press("Down");enterEye()', 'sideOn();press("Down");press("Down");press("Down");enterEye()')
            .replace('press("Up");press("Right");run(', 'press("Up");press("Up");press("Up");press("Right");run(')
            .replace('press("Up");press("Up");assert(labels[">  Body preview"] and labels["5 / 6"])',
                     'press("Down");press("Down");assert(labels[">  Body preview"] and labels["3 / 6"])')
            .replace('click(4,', 'click(6,').replace('marks=1 row=4', 'marks=1 row=6'))
    return case

def inherited():
    cases = previous.scenarios()
    for name in ('manual body off rehides before unmasking and keeps first person',
                 'wheel release clears preview, next entry is private again',
                 'indoor moving, body preview, Alt and manual exit'):
        cases[name] = cases[name].replace('press("Down");press("Down");press("Right");run(',
                                        'press("Up");press("Up");\n        press("Right");run(')
    key = 'optional exit and readout survive closing Home'
    cases[key] = (cases[key].replace('hair.bHiddenInGame);press("Down")',
                                     'hair.bHiddenInGame);press("Down");press("Down");press("Down")')
                  .replace('press("Down");press("Down");press("Down");press("Right");finish()',
                           'press("Down");press("Right");finish()'))
    key = 'new label arrow and row number always move together'
    cases[key] = (cases[key].split('press("Down");assert(labels[">  Show camera info"]')[0] + """
        for i,name in ipairs({"Body preview","Shoulder view","Show camera info","Mark this view"}) do
            labels={};press("Down")
            assert(labels[">  "..name] and labels[(i+2).." / 6"])
        end
        press("Down");press("Left");finish();has("marks=1 row=1")
    """)
    key = 'immediate recovery switches to a stable parent when available'
    cases[key] = cases[key].replace('menu(3)', 'menu(5)').replace('row=3', 'row=5')
    cases = {k: controls(v) for k,v in cases.items()}
    # One regular listener before the toggle, one for first person, no retry.
    key = 'inactive delegate is retired and Home remains usable'
    cases[key] = cases[key].replace('assert(arms==1)', 'assert(arms==2)')
    for k in ('Alt click requires release, then a second click switches off', 'pending preview does not cross a handoff'):
        cases[k] = cases[k].replace('click(5,true)', 'click(3,true)')
    key = 'Alt-click shoulder with no acquisition until release'
    cases[key] = cases[key].replace('click(6,true)', 'click(4,true)')
    key = 'missing position API leaves native clicks and keyboard available'
    cases[key] = cases[key].replace('click(3,true)', 'click(5,true)').replace('row=3', 'row=5')
    # A validated replacement pawn or mount can start a new passive listener.
    # The outgoing camera, timer and callback must still be released.
    for event in ('mount', 'pawn'):
        key = 'release all during zoom blend on '+event
        cases[key] = (cases[key].replace('assert(timer and token);', 'assert(timer and token);local old=timer;')
                      .replace('run(24);clean();', 'run(24);assert(timer~=old and clears>=1);')
                      .replace('finish();restored(1)', 'finish();clean();restored(1)'))
    return cases

RIG = controls(previous.previous.RIG) + previous.previous.twelve.TIMERS

CASES = {
    'regular zoom from 800 to 346.4, three timer-only notches': """
        baseline(800,90);run(60)
        for _,shot in ipairs({{727.2,86.88},{553.6,79.44},{346.4,70.56}}) do
            between(1);normalView(shot[1],shot[2]);run(10);at(shot[1],shot[2])
        end
        assert(arms==1 and not token and corrections==0 and not fallbackReads)
        finish();clean();restored(0);has("foot in=3 out=0")
        has("regular wheel=in 3 out 0 recovered 3 frames 3")
    """,
    'ordinary mixed phases with Home open and closed': """
        menu(1);between(1);axis=1;run(1);axis=0;run(8)
        press("Home");axis=-1;run(1);axis=0;between(-1);run(10)
        between(-2);run(8);at(100,60);finish();clean();restored(0)
        has("foot in=1 out=3");has("regular wheel=in 1 out 3 recovered 2")
        has("paired 2");assert(corrections==0 and arms==1)
    """,
    'ordinary quick reversal before the next navigation frame': """
        run(60);between(1);between(-1);run(6);between(-1);between(2);run(6)
        at(100,60);finish();clean();restored(0);has("foot in=3 out=2")
        has("regular wheel=in 3 out 2 recovered 5")
    """,
    'ordinary timer sees wheel buttons without an axis': """
        run(60);button="MouseScrollUp";between(0);button=nil;run(9)
        button="MouseScrollDown";between(0);button=nil;run(9)
        finish();clean();restored(0);has("regular wheel=in 1 out 1 recovered 2")
    """,
    'ordinary multi-notch axis after one button signal keeps the excess': """
        run(60);button="MouseScrollUp";run(1);button=nil
        between(3);run(6);button="MouseScrollDown";between(0);button=nil
        run(1);axis=-3;run(1);axis=0;run(6)
        finish();clean();restored(0);has("regular wheel=in 3 out 3 recovered 3")
        has("foot in=3 out=3");has("paired 2")
    """,
    'regular zoom remains passive over a long stream at 144 Hz': """
        run(60)
        for i=1,1440 do
            between(i%144==0 and 1 or 0)
            mod.OnCoreTick(obj,1/144)
        end
        assert(arms==1 and not token and corrections==0 and not fallbackReads)
        finish();clean();restored(0);has("regular wheel=in 10 out 0 recovered 10 frames 1440")
    """,
    'regular zoom to first person with exit disabled cancels the timer': """
        menu(2);press("Right");press("Up");between(-1);enterEye();run(15);clean()
        axis=-1;run(1);axis=0;run(3);assert(body.bHiddenInGame)
        press("Right");run(35);assert(timer);between(1);run(20)
        finish();clean();restored(1);has("wheel exit=signals 0")
        has("regular wheel=in 1 out 1 recovered 2")
    """,
    'ordinary shoulder and indoor zoom never acquire a length override': """
        sideOn();between(-2);run(8)
        indoors=true;bone.SpringArmLength=180;angle=80;run(31);between(1);run(15)
        at(180,80,32);assert(sideStarts==1 and corrections==0)
        finish();clean();restored(0);has("regular wheel=in 1 out 2 recovered 3")
    """,
    'ordinary mount callbacks do not reuse the foot buffer': """
        run(60);local old=timer;between(1);ride();run(40);assert(timer and old~=timer)
        axis=-1;old.fn(pc);axis=0;between(-2);run(15);finish();clean()
        has("mount in=0 out=2");has("foot in=0 out=0");has("regular wheel=in 0 out 2 recovered 2")
    """,
    'a buffered regular signal cannot close a new first person session': """
        menu(1);local old=timer;between(-1);enterEye()
        axis=-1;old.fn(pc);axis=0;run(40);assert(token and body.bHiddenInGame)
        between(-1);run(65);finish();clean();restored(1)
        has("regular wheel=in 0 out 1 recovered 1");has("wheel exit=signals 1 last timer")
    """,
    'passive timer is silent during cursor, cinematics and map': """
        run(60);between(-1);pc.bShowMouseCursor=true;run(12);clean()
        pc.bShowMouseCursor=false;run(30);between(1);pc.bCinematicMode=true;run(18);clean()
        pc.bCinematicMode=false;run(40);between(-2);state=3;run(20);clean()
        finish();restored(0);has("regular wheel=in 0 out 0 recovered 0")
    """,
    'timer failure leaves ordinary axis data and game view intact': """
        lib.K2_SetTimerDelegate=nil;run(60);pulse(2);pulse(-1);at(100,60)
        finish();clean();restored(0);has("regular wheel=in 2 out 1 recovered 0")
    """,
    'keyboard layout shows the warning and the preview prerequisite': """
        menu(1);assert(labels["EXPERIMENTAL"] and labels["SURVEY 15"])
        press("Down");press("Down");press("Right");run(15)
        assert(labels["Turn on First person first"] and hides==0)
        press("Down");press("Right");run(45);at(100,60,32)
        press("Down");press("Right");press("Down");press("Right")
        assert(labels["Saved to the camera report"])
        finish();clean();restored(0);has("marks=1 row=6");has("info=On")
    """,
}

def scenarios():
    cases = inherited()
    require(not cases.keys() & CASES.keys(), 'Duplicate case')
    cases.update({k: RIG+v for k, v in CASES.items()})
    pointer = cases['toggle by pointer waits for focus then exits via same button'].split('cursorOn();click(1,true)')[0]
    cases['close button requires release inside and preserves the selected row'] = pointer + """
        cursorOn();click(5,true);click(7,false);assert(service.w==panel)
        click(7,true);assert(not service.w)
        pc.bShowMouseCursor=false;run(4);press("Home");assert(service.w)
        assert(labels[">  Show camera info"] and labels["5 / 6"])
        finish();has("clicks=2");has("info=On");has("marks=0 row=5 fault=no")
    """
    cases['native controls match the six drawn rows and avoid the title'] = pointer + """
        cursorOn()
        for i,y in ipairs({100,140,180,224,292,332}) do
            local p=buttons[i+1].position
            assert(math.abs(p.X-16*1.2)<.01 and math.abs(p.Y-y*1.2)<.01)
        end
        assert(buttons[8].position.X>=320*1.2)
        buttons[4].over=true;run(20);assert(not labels[">  Body preview"])
        click(3,true);assert(labels[">  Body preview"] and labels["Turn on First person first"])
        finish();has("marks=0 row=3 fault=no")
    """
    return cases
