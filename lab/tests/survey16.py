"""Survey 16 camera regression scenarios."""
import fixtures as suite
import survey15 as previous
from engine import require

def inherited():
    cases = previous.scenarios()
    for name, script in cases.items():
        cases[name] = (script.replace('#buttons==8', '#buttons==9')
                       .replace('#buttons==16', '#buttons==18').replace('buttons[9].parent', 'buttons[10].parent')
                       .replace('SURVEY 15','SURVEY 16').replace('Show camera info','Scroll sensitivity')
                       .replace('Mark this view','Menu key').replace('wheel exit=On info=Off','wheel exit=On')
                       .replace('has("info=On")','has("sensitivity Fine")'))
    k = 'new label arrow and row number always move together'
    cases[k] = cases[k].replace('press("Down");press("Left");finish();has("marks=1 row=1")',
                                'press("Down");press("Left");finish();has("group closed");has("marks=0 row=1")')
    k = 'immediate recovery switches to a stable parent when available'
    cases[k] = cases[k].replace('marks=1 row=5','marks=0 row=5");has("sensitivity Fast')
    k = 'failing reference API still allows the panel fallback'
    cases[k] = cases[k].replace('menu(1);run(90)', 'menu(2);run(90)')
    k = 'cursor clicks select and mark without keyboard or wheel reads'
    cases['cursor clicks select and change sensitivity without keyboard or wheel reads'] = (
        cases.pop(k).replace('click(6,','click(5,').replace('marks=1 row=6','marks=0 row=5");has("sensitivity Fine'))
    k = 'missing position API leaves native clicks and keyboard available'
    cases[k] = cases[k].replace('click(5,true)','click(3,true)').replace('row=5 fault','row=3 fault')
    k = 'optional exit and readout survive closing Home'
    cases['optional exit and sensitivity survive closing Home'] = (
        cases.pop(k).replace('wheel exit=Off info=On','wheel exit=Off");has("sensitivity Fine')
        .replace('press("Down");press("Right");press("Down");press("Right");finish()',
                 'press("Down");press("Left");press("Down");press("Right");finish()'))
    k = 'keyboard layout shows the warning and the preview prerequisite'
    cases[k] = cases[k].replace('press("Down");press("Right")\n        assert(labels["Saved',
                                'press("Down");press("Left")\n        assert(labels["Saved')
    k = 'native controls match the six drawn rows and avoid the title'
    cases[k] = cases[k].replace('p.X-16*1.2','p.X-(i==1 and 50 or 16)*1.2')
    # These are passive sampling checks. Use a real middle stop since the
    # mock game never reacts to input and would trigger close-up assistance.
    for k in ('ordinary mixed phases with Home open and closed',
              'ordinary shoulder and indoor zoom never acquire a length override',
              'timer failure leaves ordinary axis data and game view intact'):
        cases[k] = cases[k].replace('baseline(100,60)', 'baseline(346.4,70.56)').replace('at(100,60)', 'at(346.4,70.56)')
    return cases

CASES = {
    'first outward tick after four surplus close steps': """
        run(90);pulse(4);at(100,60);assert(corrections==0)
        pulse(-1);run(30);at(172.8,63.12)
        finish();clean();restored(0);assert(corrections==releases);has("zoom tuning=close 1")
    """,
    'natural outward motion keeps native camera': """
        run(90);notch();normalView(105,60.21);run(15);normalView(172.8,63.12);run(60)
        finish();clean();restored(0);assert(corrections==0)
    """,
    'manual eye exit restores shoulder on release frame': """
        baseline(553.6,79.44);sideOn()
        press("Down");press("Down");press("Down");enterEye()
        press("Right");run(1);assert(stops==1 and token and token.side,report);at(553.6,79.44,32)
        finish();restored(1);has("shoulder returns 1")
    """,
    'fold skips both subrows in both directions and keeps preview active': """
        menu(1);press("Left");assert(labels["1 / 4"]);press("Down")
        assert(labels[">  Shoulder view"] and labels["2 / 4"]);press("Up")
        enterEye();press("Left");press("Down");press("Down");press("Right");run(25)
        assert(headHidden);press("Up");press("Up");press("Left");run(40)
        assert(headHidden);press("Right");run(50);finish();restored(1)
    """,
    'keyboard rebinding is opt in and ignores held controls': """
        bindFixture=true;menu(6);assert(optWrites==0 and not candidateReads);keys.Insert=true;press("Right");run(8)
        assert(optWrites==0);keys.Insert=false;run(5);keys.F8=true;run(5)
        assert(service.w and optData=="CP1 F8 0" and optWrites==1)
        keys.F8=false;run(4);press("F8");assert(not service.w)
        press("Home");assert(not service.w)
        keys.Home=true;run(120);keys.Home=false;run(5)
        assert(service.w and optData=="CP1 Home 0" and optWrites==2)
        press("Home");assert(not service.w);finish();clean()
    """,
    'invalid controls do not take over camera or reserve F6': """
        bindFixture=true;optData="CP1 F6 3";menu(6);assert(service.w);press("Right");run(3)
        keys.F6=true;run(10);keys.F6=false;press("Escape");run(10)
        assert(optReads==1 and optWrites==0);finish();has("key Home sensitivity Game");has("binding no")
    """,
    'custom hotkey and sensitivity load once': """
        bindFixture=true;optData="CP1 Insert 1";run(90);press("Home");assert(not service.w)
        press("Insert");assert(service.w and optReads==1 and optWrites==0)
        finish();has("key Insert sensitivity Fine");has("save loaded")
    """,
    'failed preference write leaves a working session': """
        optFail=true;menu(5);press("Left");run(15)
        assert(labels["Save unavailable. Session only"] and optWrites==1)
        finish();has("sensitivity Fast");has("save session")
    """,
    'custom indoor step preserves room FOV and ends at doorway': """
        baseline(150,80,true);menu(5);press("Right");run(45);pulse(1);at(148,80)
        cross(false,800,90);run(50);assert(not token)
        finish();clean();restored(0);assert(corrections==releases)
    """,
    'surplus inward during a corrected blend does not swallow the next outward tick': """
        run(90);pulse(-1);at(172.8,63.12)
        axis=8;run(1);axis=-1;run(1);axis=0;run(60)
        at(172.8,63.12);finish();clean();restored(0);assert(corrections==releases)
    """,
    'scroll back at a shoulder close-up and retain the side': """
        sideOn();pulse(5);pulse(-1);run(20);at(172.8,63.12,32)
        pulse(1);at(100,60,32);finish();clean();restored(0);assert(corrections==releases)
    """,
    'rapid outward then inward with a tuned wheel respects both limits': """
        optData="CP1 Home 3";run(90)
        axis=-12;run(1);axis=1;run(1);axis=0;run(50)
        at(760,60+660*30/700)
        axis=12;run(1);axis=-1;run(1);axis=0;run(50)
        at(120,60+20*30/700);finish();clean();restored(0);assert(corrections==releases)
    """,
    'fine wheel uses a pre-input sample even if the native arm started moving': """
        optData="CP1 Home 1";baseline(800,90);run(90)
        normalView(793,89.7);pulse(1);at(780,60+680*30/700)
        pulse(2);at(740,60+640*30/700);finish();clean();restored(0);assert(corrections==releases)
    """,
    'tuned shoulder holds through preview and manual exit with Alt': """
        optData="CP1 Home 1";sideOn();pulse(-1);at(110,60+30/70,32)
        press("Down");press("Down");press("Down");preview()
        press("Up");press("Up");pc.bShowMouseCursor=true;run(6)
        buttons[2].down=true;run(2);buttons[2].down=false;buttons[2].over=true;run(6)
        assert(headHidden and token and not token.regular)
        pc.bShowMouseCursor=false;run(1);assert(token and token.regular)
        at(110,60+30/70,32);run(60);finish();clean();done();assert(corrections==releases)
    """,
    'cursor ignores the wheel and holds an existing tuned view': """
        optData="CP1 Home 2";run(90);pulse(-1);at(120,60+60/70)
        local old,number=token,corrections;pc.bShowMouseCursor=true;run(60);pulse(-1)
        assert(old==token and corrections==number);at(120,60+60/70)
        pc.bShowMouseCursor=false;run(40);at(120,60+60/70)
        finish();clean();restored(0);assert(releases==corrections)
    """,
    'binding timeout leaves Home functional': """
        bindFixture=true;menu(6);press("Right");run(840);assert(candidateReads and optWrites==0)
        press("Home");assert(not service.w);finish();has("binding no")
    """,
    'bad preference format leaves defaults and does not rewrite it': """
        optData="CP1 Insert 1 extra";menu(1);assert(service.w and optWrites==0)
        finish();has("key Home sensitivity Game")
    """,
    'sensitivity change only affects next wheel event': """
        menu(5);press("Right");run(30);at(100,60);assert(corrections==0)
        pulse(-1);at(110,60+30/70)
        press("Right");run(15);at(110,60+30/70)
        pulse(-1);at(120,60+60/70)
        press("Right");pulse(-1);at(160,60+180/70)
        press("Right");pulse(-1);at(172.8,63.12)
        finish();clean();restored(0);assert(corrections==releases);has("zoom tuning=close 0 custom 1")
    """,
}

def scenarios():
    cases = inherited()
    cases.update({k: previous.RIG+v for k,v in CASES.items()})
    for reason, action in {'aim': 'aim=true', 'Observe': 'observe=true', 'cinematic': 'pc.bCinematicMode=true',
                           'dialogue': 'cam.bDialogueCameraActive=true',
                           'mount': 'ride()', 'UI': 'state=3'}.items():
        cases['tuned wheel yields to '+reason] = previous.RIG + f"""
            optData="CP1 Home 2";run(90);pulse(-1);at(120,60+60/70)
            {action};run(60);pulse(-1);assert(not token and releases==corrections)
            finish();clean();restored(0)
        """
    pointer = cases['toggle by pointer waits for focus then exits via same button'].split('cursorOn();click(1,true)')[0]
    buttons = pointer[pointer.index('buttons={}'):pointer.index('observe=false')]
    key = 'tuned shoulder holds through preview and manual exit with Alt'
    cases[key] = cases[key].replace('screen();observe=false', 'screen();'+buttons+'observe=false')
    cases['collapsing moves click targets and disables hidden rows'] = pointer + """
        cursorOn();click(8,true);run(6)
        assert(buttons[3].vis==2 and buttons[4].vis==2 and math.abs(buttons[5].position.Y-144*1.2)<.01)
        click(8,true);run(5);assert(buttons[3].vis==4 and buttons[4].vis==4)
        finish();has("group open");has("clicks=2")
    """
    cases['click binding waits for Alt release'] = pointer + """
        bindFixture=true;cursorOn();click(6,true);run(20);assert(labels["Release Alt, then press a key"])
        pc.bShowMouseCursor=false;run(5);keys.F8=true;run(10)
        assert(optData=="CP1 F8 0" and service.w)
        finish();has("key F8 sensitivity Game")
    """
    return cases
