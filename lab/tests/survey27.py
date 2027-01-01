"""Survey 27 camera regression scenarios."""
import re
import survey26 as previous
from survey26 import suite, twenty, doors, photo, require

def layout(s):
    s=re.sub(r'click\((9|10|11|12|13),',lambda m:f'click({int(m[1])+4},',s)
    s=re.sub(r'buttons\[(10|12|15)\]',lambda m:f'buttons[{int(m[1])+4}]',s)
    s=s.replace('press("Left");press("Down");press("Down");press("Down");press("Right");finish()',
                'press("Left");for i=1,7 do press("Down")end;press("Right");finish()')
    s=s.replace('for i=1,4 do press("Down") end;press("Right");run(60)',
                'for i=1,8 do press("Down") end;press("Right");run(60)')
    return (s.replace('SURVEY 26','SURVEY 27').replace(' / 8"',' / 12"').replace(' / 6"',' / 10"')
            .replace('#buttons==14','#buttons==18').replace('#buttons==28','#buttons==36')
            .replace('534*1.2','722*1.2').replace('292,332,372,412}', '292,332,372,412,480,520,560,600}')
            .replace('"Shoulder key","Extended zoom"}','"Shoulder key","Extended zoom","Detailed trace","Run checks","Marker key","Face view (test)"}')
            .replace('{11,13}', '{15,17}').replace('id==11','id==15')
            .replace('{11,222,36},{12,258,64},{13,322,36}', '{15,222,36},{16,258,64},{17,322,36}')
            .replace('for i=1,4 do press("Up")','for i=1,8 do press("Up")')
            .replace('enterEye();press("Up");press("Right");run(8)','enterEye();for i=1,5 do press("Up") end;press("Right");run(8)')
            .replace('press("Insert");press("Up");press("Up")','press("Insert");for i=1,6 do press("Up") end'))

RIG=layout(previous.RIG)

FACE=previous.LEAN.replace('and headHidden and','and (headHidden or not body.bHiddenInGame) and')+"""
    function pc.Pawn:K2_GetActorRotation()return {Yaw=facing or 0}end
    preview()
    function body:GetSocketLocation(k)
        local p=pc.Pawn:K2_GetActorLocation()
        return {X=p.X+(leanTest or 0),Y=p.Y,Z=p.Z+48}
    end
    function mgr:GetCameraLocation()
        return {X=eyeX+(stalled and 0 or bone.TargetOffset.X),
                Y=bone.TargetOffset.Y,Z=60}
    end
    for i=1,3 do press("Up") end
    press("Right");run(90)
"""

CASES={
    'face view follows body yaw through a reverse look and restores': FACE+"""
        assert(not headHidden and not hair.bHiddenInGame and not body.bHiddenInGame and not unsafe,report)
        assert(math.abs(bone.TargetOffset.X-44)<.1)
        for i=1,180 do heading=i;run(1)end
        assert(not headHidden and token and not hair.bHiddenInGame,report)
        press("Right");run(90);assert(headHidden and hair.bHiddenInGame and not unsafe)
        finish();assert(not headHidden and not hair.bHiddenInGame and not token and not unsafe)
    """,
    'deep pose in face view restores protected body before moving lens': FACE+"""
        assert(not headHidden)
        leanTest=32;run(90)
        assert(headHidden and hair.bHiddenInGame and not body.bHiddenInGame and not unsafe)
        assert(bone.TargetOffset.X==0)
        finish();assert(not headHidden and not token)
    """,
    'stalled forward request cannot reveal the head': 'stalled=true;'+FACE+"""
        run(120);assert(headHidden and hair.bHiddenInGame and not unsafe and token)
        finish();assert(not headHidden and not hair.bHiddenInGame and not token)
    """,
    'no facing data keeps the old preview': """
        preview();for i=1,3 do press("Up")end;press("Right");run(180)
        assert(headHidden and hair.bHiddenInGame and not body.bHiddenInGame)
        finish();done()
    """,
    'marker ignores held input, conflicts and duplicates': """
        bindFixture=true;optData="CP2 Home 0 Insert 1";baseline(800,90);menu(11)
        press("Right");run(5);press("Insert");run(10);assert(not markerData)
        press("Right");run(5);press("F8");run(10);assert(markerData=="MK1 F8")
        press("Home");run(10);keys.F8=true;run(30);keys.F8=false;run(10)
        assert(#traces==1 and traces[1]:find(" single ") and traces[1]:find(",1,0,"))
        press("Home");press("Left");run(10);assert(markerData=="MK1 None")
        finish();has("frames=1 marks=1");assert(optWrites==0)
    """,
    'trace write errors disable only private recording': """
        rejectTrace=true;baseline(800,90);menu(9);press("Right");run(180)
        finish();has("private tests=Off");has("errors=3");has("fault=no")
    """,
    'automatic checks while extended and indoors': """
        bindFixture=true;optData="CP2 Home 0 Insert 1";zoomData="CZ1 95000 30000"
        baseline(180,80,true);run(150);at(300,80);menu(10);press("Right");run(950)
        at(300,80);finish();has("checks=Complete")
        assert(zoomData=="CZ1 95000 30000" and zoomWrites==0 and optWrites==0)
    """,
    'automatic checks stop for movement': """
        baseline(800,90);menu(10);press("Right");run(70);speed=535;run(60)
        finish();has("checks=Stopped");has("shoulder=Off");assert(zoomWrites==0 and not token)
    """,
    'home cancels a preview and restores the entire player': """
        baseline(800,90);menu(10);press("Right");run(275);assert(headHidden and hair.bHiddenInGame)
        press("Home");run(60);assert(not headHidden and not hair.bHiddenInGame)
        finish();has("checks=Stopped");assert(zoomWrites==0 and not token)
    """,
    'confirmed extended outdoor view returns to 950 after every stroke': """
        bindFixture=true;optData="CP2 Home 0 Insert 1";zoomData="CZ1 95000 30000"
        baseline(800,90);run(150);at(950,90);menu(10);press("Right");run(950)
        at(950,90);finish();has("checks=Complete")
        assert(zoomData=="CZ1 95000 30000" and zoomWrites==0 and optWrites==0)
    """,
    'a real wheel cancels the checks and has priority': """
        baseline(800,90);menu(10);press("Right");run(90);pulse(1);run(100)
        finish();has("stage=wheel");assert(not token)
    """,
    'menu interruption cannot carry the automatic preview': """
        baseline(800,90);menu(10);press("Right");run(275);assert(headHidden)
        state=3;run(30);assert(not headHidden and not hair.bHiddenInGame and not token)
        state=1;run(200);finish();has("checks=Stopped");assert(zoomWrites==0)
    """,
    'marker already used by the shoulder binding is ignored': """
        bindFixture=true;optData="CP2 Home 0 Insert 1";markerData="MK1 Insert";baseline(800,90)
        run(120);press("Insert");run(60);assert(#traces==0);finish();has("shoulder=On")
    """,
    'private tests stay off on launch': """
        baseline(800,90);run(100);finish();has("private tests=Off")
        assert(#traces==0 and optWrites==0 and zoomWrites==0)
    """,
    'camera wrapper without an arm traces the verified registry on every tick': """
        baseline(800,90);run(100);assert(not cam.CoreModule)
        menu(9);press("Right")
        for i=1,20 do bone.SpringArmLength=800-i;run(1)end
        press("Right");run(2)
        local text=table.concat(traces,";")
        for i=1,20 do assert(text:find(",outdoor,idle,0,"..(800-i)..".000,",1,true),text)end
        assert(text:find(",-17.500,0.000",1,true))
        finish();clean()
    """,
    'bounded trace records every tick and ends when toggled off': """
        baseline(800,90);run(90);menu(9);press("Right");run(180);press("Right");run(30)
        local n=#traces;assert(n>9 and n<25 and traces[n]:find(" stop "),report)
        for _,s in ipairs(traces) do assert(#s<16384 and s:match("END %d+$")) end
        run(120);finish();assert(#traces==n and optWrites==0 and zoomWrites==0)
    """,
    'automatic checks on foot': """
        baseline(800,90);run(120);menu(10);press("Right");run(970);finish()
        has("checks=Complete");assert(#traces>30 and zoomWrites==0 and optWrites==0)
        clean()
    """,
}

def scenarios():
    cases={k:layout(v) for k,v in previous.scenarios().items()}
    require(not cases.keys() & CASES.keys(), "Duplicate case")
    cases.update({k:RIG+v for k,v in CASES.items()})
    return cases
