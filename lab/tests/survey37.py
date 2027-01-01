"""Survey 37 camera regression scenarios."""
import re
import survey36 as previous
from survey36 import suite, require, doors, photo, check_fountain

def scenarios():
    cases = {k:s.replace('T36 ', 'T37 ').replace('SURVEY 36','SURVEY 37')
             for k,s in previous.scenarios().items()}
    for key,script in cases.items():
        cases[key]=script.replace('"Marker key",','"Marker key","Mind Palace zoom",').replace(
            'i<=5 and (i-2)', 'i<=6 and (i-2)').replace('(i-5).." / 7"','(i-6).." / 7"').replace(' / 3"', ' / 4"')
        # Adding the fifteenth row shifts the auxiliary pointer IDs by one.
        if 'buttons[' in script:
            s=cases[key].replace('#buttons==29','#buttons==30').replace('#buttons==58','#buttons==60')
            s=re.sub(r'(click\(|buttons\[)(\d+)',lambda m:m[1]+str(int(m[2])+(int(m[2])>=(15 if m[1]=='click(' else 16))),s)
            s=re.sub(r'ipairs\(\{0,15,[^}]+}',lambda m:re.sub(r'\d+',lambda n:str(int(n[0])+(int(n[0])>=15)),m[0]),s)
            s=s.replace('{17,19}', '{18,20}').replace('id==17','id==18').replace('id-20','id-21').replace('id=20,22','id=21,23')
            cases[key]=s.replace('{17,222,36},{18,258,64},{19,322,36}', '{18,222,36},{19,258,64},{20,322,36}')
    focused = {}
    eye=previous.before(cases,'closer outfit only on downward tilt with a complete caster','tilt=0;visible(120)')
    for enabled in (0,1):
        for delay in (25,44):
            focused[f'late neutral pivot {enabled} {delay}']=eye.replace(
                'baseline(100,60)',f'optData="CP2 Home 2 None {enabled}";baseline(100,60)')+f"""
                tilt=0;visible(120);nearLength(32)
                for _,room in ipairs({{true,false}}) do
                    indoors=room;visible({delay})
                    bone.TargetOffset=neutral();run(120);clearFace();nearLength(32);assert(body.bCastHiddenShadow)
                end
                run(150);has("eye repairs=2");exitFace()
            """
    for room in (True,False):
        start='800,90' if room else '180,80,true'
        flag=str(room).lower()
        for persistent in (False,True):
            focused[f'moving doorway {room} persistent={persistent}']=eye.replace(
                'baseline(100,60)',f'baseline({start})')+f"""
                neckZ=54
                local camera=mgr.GetCameraLocation
                function mgr:GetCameraLocation()
                    if bone.SpringArmLength==1 then return camera(self) end
                    return {{X=eyeX,Y=0,Z=60}}
                end
                speed=450;run(150);clearFace()
                indoors={flag};run(27)
                local pivot=bone.TargetOffset
                bone.TargetOffset={{X=pivot.X-.75,Y=pivot.Y,Z=pivot.Z}}
                run(3);assert(token and not token.regular and bone.TargetOffset.X==pivot.X-.75)
                if {str(persistent).lower()} then
                    shift=indoors and 180 or 800;shiftFov=indoors and 80 or 90
                    run(18)
                else bone.TargetOffset=pivot end
                speed=0;run(220);clearFace();nearLength(32)
                has("resumed {int(persistent)}");exitFace()
            """
    palace=previous.before(cases,'repeat indoor and outdoor restores without input or new writes',
                           'zoomData="CZ1 40000 15600"')
    for name,worldname,limit in [('MindPalaceFinal_P','MindPalaceFinal_P',1000),
                                  ('MindPalaceFinal_P','SP_OW_Main',300),
                                  ('SP_OW_Main','MindPalaceFinal_P',300),
                                  ('MindPalaceFinal_P_Shop','MindPalaceFinal_P_Shop',300)]:
        focused[f'palace opt-in {name} {worldname}']=palace+f"""
            optData="CP2 Home 2 None 1";zoomData="CZ1 100000 30000"
            function UE.UGameplayStatics.GetCurrentLevelName() return "{name}" end
            function UE.UKismetSystemLibrary.GetObjectName(o) if o==world then return "{worldname}" end end
            baseline(180,80,true);run(190);at(300,80)
            press("Home");press("PageUp");for j=1,3 do press("Down") end
            assert(labels[">  Mind Palace zoom"]);press("Right");press("Home");run(120)
            for i=1,20 do pulse(-1) end
            run(160);at({limit},80)
            assert(zoomData=="CZ1 100000 30000" and zoomWrites==0,report)
            press("Home");press("Right");press("Home");run(200);at(300,80)
            finish();clean();assert(corrections==releases)
        """
    wide=focused['palace opt-in MindPalaceFinal_P MindPalaceFinal_P']
    for level in (0,1,3):
        focused[f'palace wheel mode {level}']=wide.replace('Home 2 None',f'Home {level} None').replace('1,20 do pulse','1,45 do pulse')
    focused['return to ordinary room with opt-in still enabled']=wide.replace(
        'press("Home");press("Right");press("Home");run(200);at(300,80)',
        'function UE.UGameplayStatics.GetCurrentLevelName() return "SP_OW_Main" end;run(240);at(300,80);assert(zoomWrites==0)')
    focused['Palace remains capped until opt-in']=wide.replace(
        'press("Home");press("PageUp");', 'for i=1,6 do pulse(-1) end;run(150);at(300,80);press("Home");press("PageUp");')
    focused['Palace respects stock range when Extended zoom is disabled']=wide.replace(
        'Home 2 None 1','Home 2 None 0').replace('100000 30000','80000 18000').replace(
        'at(300,80)','at(180,80)').replace('at(1000,80)','at(180,80)')
    return {**focused,**cases}
