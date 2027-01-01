"""Survey 52 camera regression scenarios."""
from unittest.mock import patch
import survey51 as previous
from survey51 import suite, require, doors, photo, check_fountain

def scenarios():
    cases={k:s.replace('T51 ', 'T52 ').replace('SURVEY 51','SURVEY 52').replace(
        'Keep small props','Keep scenery solid') for k,s in previous.scenarios().items()}
    renderer=cases['48 props switch and restore'].split('press("Right");run(90)')[0]+"""
        local flag,requests,resets,invalid=1,0,0,false
        local k=UE.UKismetSystemLibrary
        function k.GetConsoleVariableIntValue(name)
            if name~="r.DitherByCamera" then invalid=true end
            return flag
        end
        function k.ExecuteConsoleCommand(w,cmd,controller)
            if w~=world or controller~=pc then invalid=true end
            if cmd=="r.DitherByCamera 0" then
                requests=requests+1
                if not refuse then flag=0 end
            elseif cmd=="r.DitherByCamera 1" then
                resets=resets+1
                if not locked then flag=1 end
            else invalid=true end
        end
    """
    cases['52 renderer switch and reset']=renderer+"""
        run(120);assert(flag==1 and requests==0)
        press("Right");run(240)
        assert(requests==1 and flag==0 and calls==0 and not invalid,report)
        has("renderer=confirmed flag=0 owned=1")
        press("Left");run(150)
        assert(resets==1 and flag==1 and not invalid and cup.writes==0,report)
        has("renderer=restored flag=1 owned=0")
        press("Right");run(60);endWide()
        assert(requests==2 and resets==2 and flag==1 and not invalid)
    """
    for label,init,writes in [('disabled','flag=0',0),('unknown','flag=2',0),
                              ('refused','refuse=true',1),('error','function k.GetConsoleVariableIntValue()error("absent")end',0)]:
        cases['52 fallback '+label]=renderer+init+f"""
            press("Right");run(220)
            assert(requests=={writes} and calls>0 and cup.writes==1,report)
            press("Left");run(60);endWide()
            assert(cup.writes==2 and resets==0 and not invalid)
        """
    cases['52 external reset relinquishes renderer']=renderer+"""
        press("Right");run(120)
        flag=1;run(210)
        assert(requests==1 and resets==0 and calls>0 and flag==1,report)
        press("Left");run(60);endWide()
        assert(resets==0 and not invalid)
    """
    cases['52 reset retry after transient unavailable read']=renderer+"""
        press("Right");run(120)
        local get=k.GetConsoleVariableIntValue
        k.GetConsoleVariableIntValue=nil
        press("Left");run(10)
        assert(flag==0 and resets==0,report)
        k.GetConsoleVariableIntValue=get;run(150)
        assert(flag==1 and resets==1 and requests==1,report)
        endWide()
    """
    cases['52 bounded reset on failure']=renderer+"""
        press("Right");run(120)
        locked=true
        press("Left");run(480)
        assert(requests==1 and resets==3 and not invalid,report)
        has("renderer=restart game")
        endWide()
    """
    lens=cases['50 sweep from F6'].split('UE.EWorldState.EWS_UISystem=3')[1].split('        plant.Bounds')[0]
    cases['52 renderer F6 and photo cursor']=renderer+"UE.EWorldState.EWS_UISystem=3"+lens+"""
        press("Right");run(60);press("Home")
        pc.Pawn=nil;state=3;pc.bShowMouseCursor=true
        run(260)
        assert(flag==0 and requests-resets==1 and requests<=2 and not invalid,report)
        has("view=2 sight=idle");has("renderer=confirmed")
        photo.bPhotoCameraActive=false;run(90)
        assert(flag==1 and requests==resets and not invalid,report)
        finish();clean()
    """
    room=cases['45 raised remembered indoor zoom'].split('        doorway(true,60)')[0].replace(
        'startWide(64,1000)','function pc.Pawn:GetVelocity()return {X=720,Y=0,Z=0} end;startWide(0,1000)').replace(
        'projected()-64','projected()-0').replace('at(target,shiftFov,64)','at(target,shiftFov,0)')
    for hz in (30,60,144):
        cases[f'52 equal zoom sprint {hz}']=room+f"""
            doorway(true,{hz})
            for i=1,18 do pulse(-1) end
            run(140);at(1000,80,0)
            customRoom=1000
            doorway(false,{hz});doorway(true,{hz})
            assert(zoomData=="CZ1 100000 30000",report)
            has("equal zoom 2");has("last speed 720.0")
            endWide()
        """
        equal=cases[f'52 equal zoom sprint {hz}']
        equal=equal.replace('CH1 25 ','CH1 0 ').replace('bone.TargetOffset.Z==25','bone.TargetOffset.Z==0')
        equal=equal.replace('local last=from','local last,lastFov=from,oldFov').replace(
            'last=arm',"""
            if from==target then
                assert(math.abs(arm-1000)<.01 and math.abs(angle-lastFov)<1,report)
                assert((angle-lastFov)*(room and -1 or 1)>=-.001,report)
            end
            last,lastFov=arm,angle""")
        cases[f'52 level sprint {hz}']=equal
    direct=room.split('        local enable=actual.EnableStateEntryPointModify')[0]
    cases['52 sprint changes arm before indoor flag']=direct+"""
        local stop=actual.StopStateEntryPointModify
        local mid
        function actual:StopStateEntryPointModify(h)
            local ok=stop(self,h)
            if mid and ok then normalView(mid.length,mid.fov);mid=nil end
            return ok
        end
        function early(room,length,fov)
            normalView(length,fov);run(3)
            assert(token and bone.TargetOffset.Z==25,report)
            mid={length=length,fov=fov}
            indoors=room;shift=room and 180 or 800;shiftFov=room and 80 or 90
            run(110)
            at(room and 300 or 1000,shiftFov,0)
            assert(bone.TargetOffset.Z==25,report)
        end
        early(true,991.8,89.9)
        early(false,305,80.1)
        has("early arms 2 partial arms 1");has("lost 0 native doors")
        endWide()
    """
    cases['52 mismatched FOV is not a sprint door']=direct+"""
        normalView(991.8,72);run(30)
        finish();clean();has("early arms 0 partial arms 0")
    """
    return cases

def verify(code, base, edition='52', cases=None):
    for token in (f'Camera+ V6.18 Aurora survey {edition}'.encode(), f'SURVEY {edition}'.encode(), f'T{edition} '.encode(), b'Seat framing', b'Keep scenery solid', b'r.DitherByCamera 0', b'r.DitherByCamera 1',
                  b'Censor Remover 0.3.3 integrated', b'area check 1=', b'CameraPlusSurvey.txt'):
        require(token in code, 'Missing '+repr(token))
    require(b'MindPalaceFinal_P' not in code and b'fixtureWide' not in code and b'Fixture_Palace' not in code, 'Area experiment leaked')
    require(code.count(b':EnableStateEntryPointModify(')==1 and b'bEnableRotLagOverride=false' in code
            and b'rotation lag override=cleared' in code, 'Missing shared rotation lag guard')
    tabbed = suite.tabbed_menu

    def private_script(script, edition):
        return tabbed(script, edition).replace('0.3.2', '0.3.3').replace(
            'elseif i==12 then i=4 end','elseif i==12 then i=4 elseif i==13 or i==14 then press("PageUp");i=i-7 end')

    with patch.object(suite, 'tabbed_menu', private_script):
        suite.run(code, base, edition=edition, extra=scenarios() if cases is None else cases,
                  photo_extra={**doors.CASES, **photo.CASES})
    check_fountain(code, base)
