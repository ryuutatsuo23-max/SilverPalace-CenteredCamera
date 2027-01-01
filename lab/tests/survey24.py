"""Survey 24 camera regression scenarios."""
import re
import fixtures as suite
import survey20 as twenty
import survey21 as doors
import survey22 as photo
import survey23 as previous
from engine import require

def layout(script):
    # The first six rows keep their coordinates. Close, fold and arrows
    # move two IDs. Only the wrapped Up shortcuts need two more presses.
    script = re.sub(r'click\((7|8|9|10|11),', lambda m: f'click({int(m[1])+2},', script)
    script = re.sub(r'buttons\[(8|10|13)\]', lambda m: f'buttons[{int(m[1])+2}]', script)
    for action in ('enterEye()', 'preview()'):
        script=script.replace('press("Down");'*3+action, 'press("Up");'*3+action)
    script=script.replace('press("Up");'*3+'press("Right");run(', 'press("Down");'*3+'press("Right");run(')
    script=script.replace('press("Down");press("Left");press("Down");press("Right");finish()',
                          'press("Down");press("Left");press("Down");press("Down");press("Down");press("Right");finish()')
    return (script.replace('SURVEY 23','SURVEY 24').replace(' / 6"', ' / 8"').replace(' / 4"', ' / 6"')
            .replace('#buttons==12', '#buttons==14').replace('#buttons==24', '#buttons==28')
            .replace('454*1.2','534*1.2').replace('100,140,180,224,292,332}', '100,140,180,224,292,332,372,412}')
            .replace('"Scroll sensitivity","Menu key"}','"Scroll sensitivity","Menu key","Shoulder key","Extended zoom"}')
            .replace('{9,11}', '{11,13}').replace('id==9','id==11')
            .replace('{9,222,36},{10,258,64},{11,322,36}', '{11,222,36},{12,258,64},{13,322,36}')
            .replace('press("Up");press("Up");press("Left");run(15)', 'for i=1,4 do press("Up") end;press("Left");run(15)')
            .replace('press("Up");press("Up");press("Right");run(20);pulse(1)',
                     'for i=1,4 do press("Up") end;press("Right");run(20);pulse(1)'))

RIG = layout(previous.RIG).replace('Body preview','Show body')

CASES = {
    'repeat indoor and outdoor restores without input or new writes': """
        zoomData="CZ1 40000 15600";optData="CP1 Home 2";baseline(800,90);run(180)
        at(400,60+300*30/700)
        for i=1,2 do
            cross(true,180,80);run(180);at(156,80)
            cross(false,800,90);run(180);at(400,60+300*30/700)
        end
        finish();clean();has("writes 0 requests 5");assert(corrections==releases)
    """,
    'Game remembers a native middle distance with sub-unit interpolation': """
        baseline(800,90);run(90);pulse(3)
        for i=1,100 do normalView(346.7-i*.002,70.57);run(1) end
        assert(zoomData=="CZ1 34640 0" and zoomWrites==1)
        pulse(-1);normalView(553.54,79.44);run(120)
        assert(zoomData=="CZ1 55360 0" and zoomWrites==2)
        finish();clean();assert(corrections==0)
    """,
    'custom zoom returns on first visible manual exit frame': """
        optData="CP1 Home 2";zoomData="CZ1 32000 0";baseline(172.8,63.12);run(150)
        menu(1);enterEye();press("Right");run(1)
        assert(token and token.regular and not body.bHiddenInGame);at(320,60+220*30/700)
        finish();clean();restored(1);assert(corrections==releases)
    """,
    'party change reapplies saved length to a new character': """
        optData="CP1 Home 2";zoomData="CZ1 32000 0";baseline(172.8,63.12);run(160)
        at(320,60+220*30/700);pc.Pawn=makePawn(84);pc.Pawn.label="SPCharacter"
        function pc.Pawn:IsAiming()return false end
        run(180);at(320,60+220*30/700);finish();clean();has("writes 0 requests 2")
    """,
    'optional shoulder key works with panel closed and clears with Left': """
        bindFixture=true;menu(7);press("Right");run(10);keys.F8=true;run(5);keys.F8=false;run(10)
        assert(optData=="CP2 Home 0 F8 0");press("Home");run(5)
        keys.F8=true;run(60);keys.F8=false;run(10);at(100,60,32)
        press("F8");run(45);at(100,60);press("Home");press("Left")
        assert(optData=="CP1 Home 0");press("F8");run(40);at(100,60)
        finish();clean();assert(sideStarts==sideStops and sideStarts==1)
    """,
    'extended Normal retains both bounds in a room and clamps on disable': """
        optData="CP1 Home 2";baseline(180,80,true);menu(8);press("Right")
        assert(optData=="CP2 Home 2 None 1")
        for i=1,3 do pulse(-12) end;run(50);at(300,80)
        for i=1,5 do pulse(12) end;run(50);at(90,80)
        assert(zoomData=="CZ1 0 9000")
        press("Right");run(80);at(120,80)
        assert(optData=="CP1 Home 2" and zoomData=="CZ1 0 12000")
        finish();clean();assert(corrections==releases)
    """,
    'restored wide and room distances survive restart and exit': """
        optData="CP2 Home 2 None 1";zoomData="CZ1 100000 28800"
        baseline(800,90);run(150);at(1000,90)
        cross(true,180,80);run(150);at(288,80)
        cross(false,800,90);run(150);at(1000,90)
        enterEye();notch();run(1);at(1000,90);assert(token.regular and zoomWrites==0)
        finish();clean();restored(1);assert(corrections==releases)
    """,
    'Game extends outdoors at both endpoints and keeps the original steps within': """
        optData="CP2 Home 0 None 1";baseline(800,90);run(100)
        pulse(-1);at(850,90);pulse(-5);at(1000,90)
        pulse(4);at(800,90);pulse(1);at(727.2,86.88)
        pulse(6);at(80,60);pulse(-1);at(90,60);pulse(-1);at(100,60)
        finish();clean();restored(0);assert(corrections==releases)
    """,
    'Game close extension can start directly at 100': """
        optData="CP2 Home 0 None 1";run(100);pulse(1);at(90,60);run(90)
        assert(zoomData=="CZ1 9000 0");finish();clean();assert(corrections==releases)
    """,
    'Game extends indoor stops with fixed field of view': """
        optData="CP2 Home 0 None 1";baseline(180,80,true);run(90)
        pulse(-12);at(300,80);pulse(12);at(180,80)
        pulse(10);at(120,80);pulse(4);at(90,80)
        finish();clean();assert(corrections==releases)
    """,
    'disabling extension during a long pullback cannot leave a hidden goal': """
        optData="CP2 Home 3 None 1";baseline(800,90);menu(8)
        axis=-5;run(1);axis=0;run(8);press("Right");run(150);at(800,90)
        finish();clean();assert(corrections==releases)
    """,
    'disabling the extra range clamps both saved distances together': """
        optData="CP2 Home 2 None 1";zoomData="CZ1 96000 9200";baseline(800,90)
        run(150);at(960,90);menu(8);press("Right");run(120)
        assert(zoomData=="CZ1 80000 12000" and zoomWrites==1)
        at(800,90);cross(true,180,80);run(150);at(120,80)
        finish();clean();assert(corrections==releases)
    """,
    'failed range save cannot restore extended values with the switch off': """
        optData="CP2 Home 2 None 1";zoomData="CZ1 96000 9200";zoomFail=true;baseline(800,90)
        run(150);menu(8);press("Right");run(90);at(800,90)
        cross(true,180,80);run(150);at(120,80)
        assert(zoomWrites==1);finish();clean();assert(corrections==releases)
    """,
    'changing the range while in first person clamps the carried shot': """
        optData="CP2 Home 3 None 1";baseline(800,90);menu(1);pulse(-6);run(90)
        at(1000,90);enterEye();press("Up");press("Right");run(8);notch();run(90)
        at(800,90);assert(zoomData=="CZ1 80000 0");finish();restored(1);clean()
    """,
    'Game wheel burst in regular range is left native': """
        optData="CP2 Home 0 None 1";baseline(346.4,70.56);run(90);pulse(1);normalView(172.8,63.12)
        run(120);assert(zoomData=="CZ1 17280 0" and corrections==0);finish();clean()
    """,
    'uncalibrated motion is never saved as native zoom': """
        baseline(800,90);run(90);axis=1;run(1);axis=0;normalView(308,68.914);run(240)
        assert(zoomWrites==0 and corrections==0);finish();clean()
    """,
    'restore at 320 upon wheel exit before the 154.5 drift can render': """
        optData="CP1 Home 2";zoomData="CZ1 32000 0";baseline(100,60);run(180)
        preview();shift=154.472;shiftFov=62.33;axis=-1;run(1);axis=0
        for i=1,20 do
            run(1)
            if not body.bHiddenInGame and not headHidden then
                assert(token and token.regular and not hair.bHiddenInGame);at(320,60+220*30/700)
            end
        end
        assert(stops==1);finish();clean();done()
    """,
    'local hidden shadows restore even on interruption': """
        body.CastShadow=true;body.bCastHiddenShadow=false
        hair.CastShadow=true;hair.bCastHiddenShadow=false
        function body:SetCastHiddenShadow(on) self.bCastHiddenShadow=on end
        hair.SetCastHiddenShadow=body.SetCastHiddenShadow
        preview();assert(body.bCastHiddenShadow and hair.bCastHiddenShadow)
        state=3;run(25);assert(not body.bCastHiddenShadow and not hair.bCastHiddenShadow)
        finish();done();clean();has("shadows=2/2")
    """,
    'existing hidden shadow and disabled caster stay untouched': """
        body.CastShadow=true;body.bCastHiddenShadow=true
        hair.CastShadow=false;hair.bCastHiddenShadow=false
        function body:SetCastHiddenShadow(on) unsafe=true end
        hair.SetCastHiddenShadow=body.SetCastHiddenShadow
        preview();finish();done();clean();has("shadows=0/0")
    """,
    'large idle lean covers only the preview and recovers when upright': """
        local dx=0
        preview()
        function body:GetSocketLocation(name)
            local p=pc.Pawn:K2_GetActorLocation()
            return {X=p.X+dx,Y=p.Y,Z=p.Z+48}
        end
        run(20);dx=29;run(30)
        assert(headHidden and body.bHiddenInGame and hair.bHiddenInGame and token)
        dx=17;run(15);assert(body.bHiddenInGame)
        dx=0;run(25);assert(headHidden and not body.bHiddenInGame)
        finish();done();clean();has("poses=1")
    """,
    'shoulder binding ignores menu conflict, F6, Home and cancel': """
        optData="CP1 Insert 2";bindFixture=true;run(80);press("Insert");press("Up");press("Up")
        for _,name in ipairs({"Home","Insert","F6"}) do
            press("Right");run(10);keys[name]=true;run(6);keys[name]=false;run(10)
            if name=="F6" then press("Escape");run(8) end
            assert(optWrites==0 and service.w and not token)
        end
        finish();clean();has("shoulderKey none");has("binding no")
    """,
    'bound shortcut is inactive in first person and while Alt is down': """
        bindFixture=true;optData="CP2 Home 2 F8 1";menu(1)
        pc.bShowMouseCursor=true;run(12);keys.F8=true;run(12)
        pc.bShowMouseCursor=false;run(10);keys.F8=false;run(10)
        enterEye();press("F8");run(30);press("Right");run(85)
        assert(not token and sideStarts==0 and optWrites==0);finish();clean();restored(1)
    """,
    'shoulder and menu bindings cannot collide': """
        bindFixture=true;optData="CP2 Home 3 F8 1";menu(6);press("Right");run(10)
        keys.F8=true;run(8);keys.F8=false;run(10);assert(optWrites==0)
        press("F8");run(45);at(100,60,32);finish();clean();has("key Home sensitivity Fast")
    """,
}

LEAN = """
    local function neutral() return {X=0,Y=0,Z=0} end
    bone.TargetOffset=neutral()
    local make=UE.FSPCameraStateOverrideConfig
    function UE.FSPCameraStateOverrideConfig()
        local c=make()
        c.BoneOverrideConfig.bTargetOffsetOverride=false
        return c
    end
    local begin,stop=actual.EnableStateEntryPointModify,actual.StopStateEntryPointModify
    function actual:EnableStateEntryPointModify(ep,tag,cfg,priority)
        local b=cfg.BoneOverrideConfig
        if b.bTargetOffsetOverride then
            assert(b.SpringArmLength==1 and headHidden and b.TargetOffset.Z==0)
            if deny then error("refused") end
            bone.TargetOffset=b.TargetOffset
        end
        return begin(self,ep,tag,cfg,priority)
    end
    function actual:StopStateEntryPointModify(h)
        local ok=stop(self,h)
        if ok then bone.TargetOffset=neutral() end
        return ok
    end
"""

CASES['looking down follows yaw, resets at level and never polls new handles when still']=LEAN+"""
    preview();tilt=-65;run(30);assert(bone.TargetOffset.X>14 and bone.TargetOffset.X<16)
    tilt=-89;heading=90;run(30);assert(math.abs(bone.TargetOffset.X)<.001 and bone.TargetOffset.Y==16)
    local n=starts;run(120);assert(starts==n and headHidden and hides==1)
    tilt=0;run(25);assert(bone.TargetOffset.Y==0 and bone.TargetOffset.X==0)
    finish();clean();restored(4);assert(hides==shows and not unsafe)
"""

CASES['refused forward position restores the complete model']=LEAN+"""
    preview();deny=true;tilt=-85;run(45)
    assert(not token and not headHidden and not body.bHiddenInGame);finish();done();clean()
"""

CASES['occupied target prevents a forward adjustment']=LEAN+"""
    preview();bone.TargetOffset.X=7;tilt=-87;run(60)
    assert(bone.TargetOffset.X==7 and starts==1);finish();done();clean()
"""

CASES['target lost during lean releases the eye and restores visibility']=LEAN+"""
    preview();tilt=-89;run(30);assert(bone.TargetOffset.X==16)
    bone.TargetOffset.X=0;tilt=0;run(30)
    assert(not token and not headHidden and not body.bHiddenInGame and not hair.bHiddenInGame)
    finish();clean();restored(2);assert(hides==shows and not unsafe)
"""

CASES['disabling body resets the live forward shift']=LEAN+"""
    preview();tilt=-89;run(30);assert(bone.TargetOffset.X==16)
    press("Right");run(30);assert(token and body.bHiddenInGame and bone.TargetOffset.X==0)
    finish();clean();restored(3);assert(hides==shows and not unsafe)
"""

CASES['no shoulder shortcut on mount, including close range']="""
    optData="CP2 Home 2 F8 1";bindFixture=true;ride();run(90);press("F8")
    pulse(4);run(60);assert(not token and sideStarts==0 and zoomWrites==0)
    finish();clean();has("shoulder=Off")
"""

CASES['shoulder shortcut keeps the current custom zoom']="""
    optData="CP2 Home 2 F8 1";bindFixture=true;zoomData="CZ1 44000 15600";baseline(800,90)
    run(180);at(440,60+340*30/700);press("F8");run(40);at(440,60+340*30/700,32)
    press("F8");run(40);at(440,60+340*30/700)
    finish();clean();assert(zoomWrites==0 and corrections==releases)
"""

for mode,unit in ((2,40),(3,80)):
    for period in (4,6,8):
        CASES[f'continuous pullback mode {mode} every {period} frames']=f"""
            optData="CP1 Home {mode}";baseline(200,60+100*30/700);run(100)
            local period={period}
            local total,sq,n,last=0,0,0,bone.SpringArmLength
            for i=1,7*period+60 do
                axis=(i<=7*period and (i-1)%period==0) and -1 or 0
                run(1)
                local y=bone.SpringArmLength
                local d=y-last
                assert(d>=-.00001 and y<=200+7*{unit}+.00001)
                if i>math.max(18,3*period) and i<=7*period then
                    total=total+d;sq=sq+d*d;n=n+1
                end
                last=y
            end
            local mean=total/n
            assert(math.abs(mean-{unit}/period)<.1)
            assert(math.sqrt(math.max(0,sq/n-mean*mean))/mean<.025)
            at(200+7*{unit},60+(100+7*{unit})*30/700)
            finish();clean();assert(corrections==releases)
        """

def scenarios():
    tests={k:layout(v) for k,v in previous.scenarios().items()}
    name='reentry during corrected wide hold keeps shoulder and native progress'
    tests[name]=tests[name].replace('manual();toWide()\n        press("Down");press("Down");',
                                    'manual();toWide()\n        for i=1,4 do press("Down") end;')
    # This return deliberately used to lose 800 and stay at the game's
    # underlying 100. The second visit now restores 800, including the side.
    name='confirmed shoulder survives an interrupted wide roll at a doorway'
    tests[name]=tests[name].replace('angle=60;run(48);at(100,60,32)',
        'angle=60;run(80);at(800,90,32);assert(token.regular and corrections==releases+1)').replace(
        'assert(sideStops==1)', 'assert(sideStops==1 and corrections==releases)')
    name='eye height tall head'
    tests[name]=tests[name].replace('expectedHeight=77;', 'expectedHeight=80;').replace('height 77.00','height 80.00')
    require(not tests.keys() & CASES.keys(), 'Duplicate case')
    pointer=tests['left click from first row selects sensitivity and goes backwards exactly once']
    tests['new menu rows accept Alt clicks and save once each']=pointer[:pointer.index('cursorOn();click(13,true)')]+"""
        bindFixture=true;cursorOn();click(8,true);assert(optData=="CP2 Home 0 None 1")
        click(7,true);pc.bShowMouseCursor=false;run(15)
        keys.F8=true;run(5);keys.F8=false;run(10)
        assert(optData=="CP2 Home 0 F8 1" and optWrites==2)
        finish();has("clicks=2");has("row=7 fault=no")
    """
    tests.update({k:RIG+v for k,v in CASES.items()})
    return tests
