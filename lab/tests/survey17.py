"""Survey 17 camera regression scenarios."""
import fixtures as suite
import survey16 as previous
from engine import require

def current(script):
    # Three extra hit targets on the sensitivity row. The original close,
    # fold and row IDs are unchanged. Keep every earlier scenario active.
    return (script.replace('#buttons==9', '#buttons==12')
            .replace('#buttons==18', '#buttons==24').replace('buttons[10].parent', 'buttons[13].parent')
            .replace('SURVEY 16', 'SURVEY 17').replace('Body preview', 'Show body')
            .replace('body preview=', 'show body='))

BUTTONS = {
    'left click from first row selects sensitivity and goes backwards exactly once': """
        cursorOn();click(11,true);assert(optData=="CP1 Home 1")
        click(1,false);click(9,true);run(20)
        assert(labels[">  Scroll sensitivity"] and optData=="CP1 Home 0" and optWrites==2)
        finish();has("clicks=2");has("row=5 fault=no");has("sensitivity Game")
    """,
    'all sensitivity stops wrap independently using both arrows': """
        cursorOn()
        for _,id in ipairs({9,11}) do
            for i=1,4 do
                click(id,true)
                local level=(id==9 and -i or i)%4
                assert(optData=="CP1 Home "..level)
            end
        end
        finish();assert(optWrites==8);has("clicks=8");has("sensitivity Game")
    """,
    'arrow targets line up without overlap before and after folding': """
        cursorOn()
        local function check(y)
            for _,r in ipairs({{5,16,206},{9,222,36},{10,258,64},{11,322,36}}) do
                local b=buttons[1+r[1]]
                assert(math.abs(b.position.X-r[2]*1.2)<.01 and math.abs(b.position.Y-y*1.2)<.01)
                assert(math.abs(b.size.X-r[3]*1.2)<.01 and math.abs(b.size.Y-36*1.2)<.01)
            end
        end
        check(292);click(8,true);check(212);click(9,true);assert(optData=="CP1 Home 3")
        click(11,true);assert(optData=="CP1 Home 0");click(8,true);check(292)
        click(10,true);assert(optData=="CP1 Home 1");finish();has("sensitivity Fine")
    """,
    'left arrow still works while folded and after dragging': """
        cursorOn();click(8,true)
        buttons[1].down=true;run(3);mouse.X=1450;mouse.Y=550;run(3)
        buttons[1].down=false;run(3);click(9,true);assert(optData=="CP1 Home 3")
        pc.bShowMouseCursor=false;run(8);press("Home");press("Home");run(8)
        assert(labels["3 / 4"] and labels[">  Scroll sensitivity"])
        finish();has("group closed");has("clicks=2 drags=1")
    """,
    'slower arrow never needs viewport or screen coordinates': """
        UE.UWidgetLayoutLibrary.GetMousePositionOnViewport=nil
        UE.UWidgetLayoutLibrary.GetMousePositionOnPlatform=nil
        cursorOn();click(9,true);assert(optData=="CP1 Home 3")
        click(9,true);assert(optData=="CP1 Home 2");finish();has("sensitivity Normal")
    """,
    'press and release off the arrow does not change settings': """
        cursorOn();click(9,false);click(11,false)
        assert(optWrites==0);finish();has("clicks=0");has("sensitivity Game")
    """,
    'holding the arrow and releasing inside does not repeat': """
        cursorOn();local b=buttons[10];b.down=true;run(95);assert(optWrites==0)
        b.down,b.over=false,true;run(95);assert(optWrites==1 and optData=="CP1 Home 3")
        finish();has("clicks=1");has("sensitivity Fast")
    """,
}

RETURN = """
    local function tunedEye()
        optData="CP1 Home 1";sideOn();pulse(4);pulse(-1)
        at(110,60+30/70,32);assert(token.regular)
        press("Down");press("Down");press("Down");enterEye()
    end
    local function manual()
        tunedEye();press("Right");run(60);at(110,60+30/70,32)
        assert(stops==1 and not headHidden and token.regular)
    end
    local function game()
        press("Up");press("Up");press("Left");run(15)
        assert(optData=="CP1 Home 0");at(110,60+30/70,32)
    end
    local function toWide()
        game();pulse(-1);at(172.8,63.12,32)
        for i=1,3 do pulse(-1) end
        shift=172.551;shiftFov=63.11; pulse(-1);at(800,90,32)
        local held=token
        run(330);at(800,90,32)
        assert(held==token and held.regular and corrections==releases+1)
        has("zoom return=wide hold");has("wide sync=remaining 4");has("resumes 1 carried 9")
    end
    local function closeTest()
        finish();clean();restored(1);assert(corrections==releases and sideStarts==sideStops)
    end
"""

CASES = {
    'recorded 110 manual shoulder exit holds 800 until the game catches up': """
        manual();toWide()
        local held=token
        pulse(-3);run(150);at(800,90,32);assert(token==held)
        has("wide sync=remaining 1");shift=800;shiftFov=90
        pulse(-1);run(160);at(800,90,32)
        assert(token.side and corrections==releases);has("minimum 800.000")
        closeTest()
    """,
    'immediate inward reversal works during wide hold after manual exit': """
        manual();toWide();pulse(1);at(727.2,86.88,32)
        run(150);at(727.2,86.88,32);has("wide sync=remaining 5")
        closeTest()
    """,
    'repeated first person entries carry wheel progress without stale handles': """
        manual();press("Right");run(60);assert(starts==2 and body.bHiddenInGame)
        press("Right");run(150);at(110,60+30/70,32)
        has("wide sync=remaining 9");has("resumes 2 carried 9")
        finish();clean();restored(2);assert(corrections==releases)
    """,
    'wheel exit carries the count once and conservatively checks native position': """
        tunedEye();shift=172.8;shiftFov=63.12;notch();run(155)
        at(110,60+30/70,32);has("resumes 1 carried 8");has("wide sync=remaining 8")
        game();pulse(-5);run(170);at(800,90,32);has("wide sync=remaining 3")
        closeTest()
    """,
    'normal centered manual exit keeps pending native travel': """
        optData="CP1 Home 1";menu(1);pulse(-1);at(110,60+30/70)
        enterEye();shift=172.8;shiftFov=63.12;press("Right");run(165)
        at(110,60+30/70);has("wide sync=remaining 9");has("resumes 1 carried 9")
        closeTest()
    """,
    'changing sensitivity does not clear native wheel progress': """
        manual();game();press("Right");press("Right");press("Right");run(150)
        has("sensitivity Fast");has("wide sync=remaining 9");at(110,60+30/70,32)
        closeTest()
    """,
    'a doorway never takes the old outdoor hold into the room': """
        manual();toWide();cross(true,180,80);run(50)
        at(180,80,32);assert(token.side and releases==corrections);closeTest()
    """,
    'mounting during a resumed hold releases it': """
        manual();toWide();ride();run(65);assert(not token);closeTest()
    """,
    'Show body enables first person body visibility and restores the full model': """
        preview();assert(labels[">  Show body"] and not labels[">  Body preview"])
        press("Up");press("Up");press("Right");run(65);finish();done()
        has("show body=Off starts=1 restored=1")
    """,
}

def scenarios():
    cases = {k: current(v) for k,v in previous.scenarios().items()}
    prefix = cases['toggle by pointer waits for focus then exits via same button'].split('cursorOn();click(1,true)')[0]
    prefix = prefix.replace('function slot:SetPosition(p) child.position=p end',
                            'function slot:SetPosition(p) child.position=p end;function slot:SetSize(p) child.size=p end')
    cases.update({k: prefix+v for k,v in BUTTONS.items()})
    rig = current(previous.previous.RIG)
    cases.update({k: rig+RETURN+v for k,v in CASES.items()})
    return cases
