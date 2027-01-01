"""Survey 18 camera regression scenarios."""
import fixtures as suite
import survey17 as previous
from engine import require

RIG = previous.current(previous.previous.previous.RIG) + """
    local function wideEye(show)
        baseline(800,90);sideOn()
        press("Down");press("Down");press("Down");enterEye()
        if show then rowFive();press("Right");run(20);assert(headHidden and not body.bHiddenInGame) end
    end
    local function releasedToSide()
        -- Inspect the very first frame with the visible model, before
        -- the normal .55 s matched-zoom timeout can hide a centered frame.
        for i=1,10 do
            run(1)
            if stops>0 then
                assert(token and token.side and not headHidden and not body.bHiddenInGame and not hair.bHiddenInGame)
                at(800,90,32)
                return
            end
        end
        error("no exit")
    end
    local function closeView(n)
        finish();clean();restored(n)
        assert(sideStarts==sideStops and corrections==releases and not unsafe and hides==shows)
    end
    local function changePawn(height)
        pc.Pawn=makePawn(84)
        pc.Pawn.label="SPCharacter"
        function pc.Pawn:IsAiming()return aim==true end
        bone.SocketOffset.Z=height
    end
    local function extras()
        local a,b,c=part(),part(),part()
        function a:GetName()return "temp01" end
        b.GetName,c.GetName=a.GetName,a.GetName
        local all={body,hair,a,b,c,part(),part(),part(),part()}
        components({UMeshComponent=all})
        enterEye();assert(a.bHiddenInGame and b.bHiddenInGame and c.bHiddenInGame)
        a.gone,b.gone=true,true
        function c:GetOwner()return scenery end
        rowFive()
        return a,b,c
    end
"""

CASES = {
    'wide wheel release has no centered frame': """
        wideEye(false);axis=-1;run(1);axis=0;releasedToSide()
        run(100);at(800,90,32);assert(corrections==0 and sideStarts==2)
        closeView(1);has("shoulder return=wide wheel 1");has("zoom return=matched saved=800.000 measured=800.000")
    """,
    'timer exit restores Show body and wide shoulder together': """
        wideEye(true);between(-1);releasedToSide();run(40);at(800,90,32)
        closeView(1);has("show body=Off starts=1 restored=1")
    """,
    'wide release keeps only the socket on a quick reversal': """
        wideEye(false);axis=-1;run(1);axis=0;releasedToSide()
        bone.SpringArmLength=727.2;angle=86.88;pulse(1);at(727.2,86.88,32)
        assert(token.side and corrections==0);closeView(1)
    """,
    'wide shoulder also returns on a continuous outward roll': """
        wideEye(false);axis=-1;run(1);releasedToSide();run(4);axis=0;run(60)
        at(800,90,32);assert(sideStarts==2 and corrections==0);closeView(1)
    """,
    'reentry during corrected wide hold keeps shoulder and native progress': previous.RETURN + """
        manual();toWide()
        press("Down");press("Down");press("Right");run(60)
        assert(starts==2 and body.bHiddenInGame and hair.bHiddenInGame)
        axis=-1;run(1);axis=0;run(1)
        assert(stops==2 and token and token.regular and not body.bHiddenInGame)
        at(800,90,32);run(330);at(800,90,32)
        has("wide sync=remaining 3");has("wide wheel 0 held 1")
        pulse(1);at(727.2,86.88,32)
        finish();clean();restored(2);assert(corrections==releases and sideStarts==sideStops)
    """,
    'wide shoulder wheel exits do not leak into combat': """
        wideEye(true);axis=-1;run(1);axis=0;state=2;run(45)
        assert(not token and not headHidden and sideStarts==1);closeView(1)
    """,
    'wide manual release remains independent of the wheel': """
        wideEye(false);press("Right");at(800,90,32);run(30)
        closeView(1);has("shoulder returns 1");has("shoulder return=wide wheel 0")
    """,
    'middle exit still corrects the recorded 387.741 drift': """
        baseline(346.4,70.56);sideOn();press("Down");press("Down");press("Down");preview()
        shift=387.741;shiftFov=72.33;notch();run(60);at(346.4,70.56,32)
        assert(token.regular and corrections==1);closeView(1);has("drift=387.741")
    """,
    'side refusal after wheel exit leaves a complete model': """
        wideEye(true);rejectSide=true;notch();run(60)
        assert(not token and not headHidden and sideStarts==2 and sideStops==1)
        finish();clean();restored(1);has("shoulder=Off")
    """,
    'wheel release must stop the eye before trying another handle': """
        wideEye(false);rejects=1;notch();run(80);assert(not badStop and stops==2)
        assert(not body.bHiddenInGame and not token.id and token.side)
        finish();clean();assert(sideStarts==sideStops and not token)
    """,
    'new local character gets a fresh socket on the switch frame': """
        baseline(800,90);sideOn();local old=token
        changePawn(-30);run(1);at(800,90,32)
        assert(token and token.side and token~=old and sideStops==1 and sideStarts==2)
        assert(bone.SocketOffset.Z==-30);run(80);at(800,90,32)
        closeView(0);has("fresh 1 delay 0.000")
    """,
    'indoor character changes retain native zoom and new height': """
        baseline(180,80,true);sideOn()
        for i=1,4 do
            changePawn(-20-i);run(1);at(180,80,32)
            assert(bone.SocketOffset.Z==-20-i and sideStarts==i+1 and sideStops==i)
        end
        run(30);closeView(0);has("fresh 4")
    """,
    'temporary proxy loss waits for local validation': """
        baseline(800,90);sideOn();local proxy=target
        changePawn(-30);target=scenery;run(4);assert(not token and sideStops==1)
        target=proxy;run(4);at(800,90,32);closeView(0)
    """,
    'transient missing registry on swap is retried in a short window': """
        sideOn();local get=UE.USPGameSystemManager.Get
        changePawn(-27);UE.USPGameSystemManager.Get=function()return nil end
        run(3);assert(not token);UE.USPGameSystemManager.Get=get
        run(10);at(100,60,32);closeView(0)
    """,
    'nine hidden parts shrink to six without vetoing the main body': """
        local a,b,c=extras()
        press("Right");run(145)
        assert(headHidden and not body.bHiddenInGame and hair.bHiddenInGame)
        has("hidden=5 peak=9")
        notch();run(50);closeView(1)
        assert(a.changes==1 and b.changes==1 and c.changes==1)
        has("restored=6 retries=0");has("show body=Off starts=1 restored=1 refusals=0")
        has("skipped=3 total=3")
    """,
    'toggle twice with lost accessories restores surviving parts': """
        local a,b,c=extras()
        for i=1,2 do
            press("Right");run(15);assert(headHidden and not body.bHiddenInGame)
            press("Right");run(15);assert(not headHidden and body.bHiddenInGame)
        end
        finish();clean();restored(1);assert(hides==2 and shows==2 and not unsafe)
        assert(a.changes==1 and b.changes==1 and c.changes==1)
    """,
    'lost main body is never replaced with a renamed accessory': """
        extras();body.gone=true;function hair:GetName()return "CharacterMesh1" end
        pc.Pawn.Mesh=hair;press("Right");run(25)
        assert(hides==0 and hair.bHiddenInGame);finish();clean();has("refusals=1")
    """,
    'stale parts do not allow a new primary mesh': """
        extras();pc.Pawn.Mesh=other;press("Right");run(15)
        assert(hides==0 and body.bHiddenInGame);closeView(1);has("last=primary mesh mismatch")
    """,
    'no body write after primary ownership loss': """
        extras();function body:GetOwner()return scenery end;press("Right");run(25);finish()
        assert(body.changes==1 and hides==0 and not hair.bHiddenInGame);has("refusals=1")
    """,
    'primary loss during joint validation prevents a head write': """
        extras()
        local original=body.GetParentBone
        function body:GetParentBone(name)
            self.GetOwner=function()return scenery end
            return original(self,name)
        end
        press("Right");run(30);finish();clean()
        assert(not headHidden and hides==0 and body.changes==1);has("refusals=1")
    """,
    'stale body candidates are not treated as temporary accessories': """
        local legs=part();function legs:GetName()return "Legs_02" end
        components({UMeshComponent={body,hair,legs}})
        enterEye();legs.gone=true;rowFive();press("Right");run(15)
        assert(hides==0 and body.bHiddenInGame);closeView(1);has("refusals=1")
    """,
}

for reason, event in {
    'aim': 'aim=true', 'combat': 'state=2', 'dialogue': 'cam.bDialogueCameraActive=true',
    'cinematic': 'pc.bCinematicMode=true', 'Observe': 'observe=true',
    'foreign world': 'pc.Pawn.otherWorld={}', 'remote controller': 'remote=true',
}.items():
    CASES['no early shoulder on switch during '+reason] = (
        'sideOn();changePawn(-26);'+event+';run(16);assert(not token and sideStarts==1);closeView(0)')

def scenarios():
    cases = {k: v.replace('SURVEY 17', 'SURVEY 18') for k,v in previous.scenarios().items()}
    require(not cases.keys() & CASES.keys(), 'Duplicate scenario')
    cases.update({k: RIG+v for k,v in CASES.items()})
    return cases
