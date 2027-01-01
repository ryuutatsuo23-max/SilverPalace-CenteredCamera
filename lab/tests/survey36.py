"""Survey 36 camera regression scenarios."""
import survey35 as previous
from survey35 import suite, require, doors, photo
from boundaries import add_area_cases
from boundaries import check_fountain

def before(cases, name, marker):
    head, sep, _ = cases[name].partition(marker)
    require(sep, 'Missing fixture '+name)
    return head

def doorway_cases(cases):
    rig = before(cases, 'dropped eye restores before one validated indoor reentry with preview',
                 'preview();cross(true,180,80);run(4)')
    result = {}
    for inside, native, far, close, fov, origin in [
        (True, 180, 300, 90, 80, '800,90'),
        (False, 800, 1000, 80, 90, '180,80,true'),
    ]:
        flag = str(inside).lower()
        for preview in (True, False):
            entry = 'preview()' if preview else 'enterEye()'
            # Negative delay means the area flag arrived before the lens.
            for arm, angle, saved, delay, success in [
                *((arm, fov, far, delay, True) for arm in (native, far) for delay in (-24, 0, 7, 30)),
                (close, 80 if inside else 60, close, 7, True),
                (far-10, fov, far-10, 7, True),
                (far-10, fov, far, 0, False),
                (far, fov-4, far, 0, False),
                (far, fov, far, 55, False),
                (native, fov, far, 55, False),
            ]:
                data = f'CZ1 100000 {saved*100}' if inside else f'CZ1 {saved*100} 30000'
                key = f'door room={inside} body={preview} arm={arm} fov={angle} wait={delay} saved={saved}'
                result[key] = rig + f'''
                    optData="CP2 Home 2 None 1";zoomData="{data}"
                    baseline({origin});{entry}
                    if {delay}<0 then indoors={flag};run({abs(delay)}) end
                    shift={arm};shiftFov={angle};normalView(shift,shiftFov)
                    if {delay}>0 then run({delay}) end
                    indoors={flag};run(220)
                    if {str(success).lower()} then
                        assert(token and not token.regular and starts==2 and (not not headHidden)=={str(preview).lower()},report)
                        has("retries 1 resumed 1")
                        notch();run(180)
                        assert(starts==2 and not headHidden and not body.bHiddenInGame,report)
                    else
                        assert((not token or token.regular) and not headHidden and not body.bHiddenInGame,report)
                        has("resumed 0")
                    end
                    assert(zoomWrites==0 and zoomData=="{data}",report)
                    finish();restored(starts);assert(not headHidden and not unsafe)
                '''
        result[f'wait for the actual extended FOV on room={inside}'] = rig+f'''
            optData="CP2 Home 2 None 1";zoomData="CZ1 100000 30000"
            baseline({origin});preview();shift={far};shiftFov=85;normalView(shift,shiftFov)
            run(8);indoors={flag};run(12)
            assert(starts==1 and not token and not headHidden and not body.bHiddenInGame,report)
            shiftFov={fov};normalView(shift,shiftFov);run(140)
            assert(starts==2 and headHidden and not unsafe,report);has("retries 1 resumed 1")
            finish();restored(2);assert(not headHidden and zoomWrites==0)
        '''
    for event in ('notch()', 'state=3;run(5);state=1', 'pc.bShowMouseCursor=true;run(160);pc.bShowMouseCursor=false'):
        result['cancel a saved room recovery with '+event] = rig+f'''
            optData="CP2 Home 2 None 1";zoomData="CZ1 100000 30000"
            baseline(800,90);preview();shift=300;shiftFov=80;normalView(300,80);run(6)
            assert(not headHidden and not body.bHiddenInGame)
            {event};indoors=true;run(200);has("resumed 0")
            finish();restored(1);assert(not unsafe and zoomWrites==0)
        '''
    return result

def outfit_cases(cases):
    rig = before(cases, 'combined shadow caster keeps geometry in Show body without Face view',
                 'clearFace();has("face=Off")')
    rig += '''
        function radius()
            return math.sqrt(bone.TargetOffset.X^2+bone.TargetOffset.Y^2)
        end
        function visible(frames)
            for i=1,frames do
                run(1);clearFace()
                assert(body.bCastHiddenShadow and hides==0 and angle==90,report)
            end
        end
        function nearLength(length)
            assert(math.abs(radius()-length)<.06,"radius "..radius().." expected "..length.." "..report)
        end
    '''
    result = {
        'closer outfit only on downward tilt with a complete caster': rig+'''
            tilt=0;visible(120);nearLength(32)
            tilt=-44;visible(90);nearLength(32)
            tilt=-62;visible(90);nearLength(25)
            tilt=-89.9;visible(180);nearLength(18)
            tilt=0;visible(90);nearLength(32)
            exitFace();assert(not body.bCastHiddenShadow)
        ''',
        'orbit stays outside the head across yaw wrap with the cursor up': rig+'''
            tilt=-89.9;visible(90);nearLength(18)
            pc.bShowMouseCursor=true
            for i=1,360 do heading=(i+180)%360-180;visible(1);nearLength(18) end
            pc.bShowMouseCursor=false;visible(60);exitFace()
        ''',
        'restore running space then ease back towards the upper outfit': rig+'''
            function pc.Pawn:GetVelocity()return {X=speed,Y=0} end
            speed=0;tilt=-89.9;visible(90);nearLength(18)
            speed=539;visible(100);nearLength(38)
            speed=0;visible(140);nearLength(18)
            exitFace()
        ''',
        'a sudden head approach protects the lens without shrinking the shadow': rig+'''
            tilt=-89.9;visible(90);nearLength(18)
            headLead=18;neckLead=15;run(2)
            assert(body.bHiddenInGame and body.bCastHiddenShadow and not headHidden,report)
            headLead=0;neckLead=0;run(120);visible(90);nearLength(18)
            exitFace()
        ''',
        'do not mistake a missing pose for space to move closer': rig+'''
            noPose=true;tilt=-89.9;run(18)
            assert(radius()>=29 and body.bHiddenInGame and body.bCastHiddenShadow and not headHidden)
            noPose=false;run(120);visible(90);nearLength(18)
            exitFace()
        ''',
    }
    for head, neck in [(3,1), (6,4), (-6,-4), (0,0)]:
        result[f'neutral offset head={head} neck={neck}'] = rig+f'''
            headLead={head};neckLead={neck};tilt=-89.9;run(150)
            visible(160);assert(radius()<29 and radius()-1-headLead>=14,report)
            tilt=0;visible(100)
            headLead=0;neckLead=0;visible(100);nearLength(32)
            exitFace()
        '''
    # Use the same combined caster on a round trip. The original pose
    # fixture supplies a fixed eye even when a doorway drops the arm.
    # Expose the actual third-person lens during the two interruptions.
    trip = rig.replace('    preview()\n    function body:GetSocketLocation(k)', '''
        optData="CP2 Home 2 None 1";zoomData="CZ1 100000 30000"
        baseline(800,90);preview()
    function body:GetSocketLocation(k)''')
    require(trip != rig, 'Missing initial shadow preview')
    trip += '''
        -- Re-entry can now measure the head. Model a 60-unit eye on
        -- both sides of the door, as required by the base camera rig.
        neckZ=54
        local eye=mgr.GetCameraLocation
        function mgr:GetCameraLocation()
            if bone.SpringArmLength==1 then return eye(self) end
            return {X=eyeX,Y=0,Z=60}
        end
        tilt=-89.9;visible(100);nearLength(18)
    '''
    for late in (False, True):
        result[f'full caster through shop and street with late target={late}'] = trip+f'''
            for i,room in ipairs({{true,false}}) do
                local arm=room and 300 or 1000
                cross(room,arm,room and 80 or 90)
                run(1);assert(not headHidden and not body.bHiddenInGame and not body.bCastHiddenShadow,report)
                if {str(late).lower()} then
                    bone.TargetOffset={{X=18,Y=0,Z=0}};run(15)
                    assert(bone.TargetOffset.X==18 and not headHidden,report)
                    bone.TargetOffset=neutral()
                end
                run(180);visible(90);nearLength(18);has("resumed "..i)
            end
            notch();run(180);at(1000,90)
            assert(zoomWrites==0 and zoomData=="CZ1 100000 30000" and not body.bCastHiddenShadow)
            exitFace()
        '''
    return result

def scenarios():
    cases = {k:s.replace('T35 ', 'T36 ').replace('SURVEY 35','SURVEY 36')
             for k,s in previous.scenarios().items()}
    add_area_cases(cases)
    for group in (doorway_cases(cases), outfit_cases(cases)):
        require(not cases.keys() & group.keys(), 'Duplicate case')
        cases.update(group)
    return cases
