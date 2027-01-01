"""Survey 8 camera regression scenarios."""
import survey07 as seven
from engine import require

def five_rows(script):
    # One new button and 38 layout units. Keep all earlier input and bounds checks.
    return (script.replace(' / 4"', ' / 5"').replace('#buttons==5', '#buttons==6')
            .replace('348*1.2','386*1.2').replace('#buttons==10', '#buttons==12')
            .replace('buttons[6].parent', 'buttons[7].parent')
            .replace('press("Down");press("Left");finish();has("marks=1 row=1")',
                     'press("Down");assert(labels[">  Body preview"] and labels["5 / 5"]);'
                     'press("Down");press("Left");finish();has("marks=1 row=1")')
            .replace('press("Down");press("Right");press("Down");press("Right");finish()',
                     'press("Down");press("Right");press("Down");press("Down");press("Right");finish()'))

RIG = """
    UE.EPhysBodyOp={PBO_None=0,PBO_Term=1}
    pc.Pawn.Mesh=body
    hides,shows,boneReads=0,0,0
    function body:GetName()return "CharacterMesh0" end
    function hair:GetName()return "Hair_01" end
    function body:GetNumBones()boneReads=boneReads+1;return 98 end
    function body:GetBoneIndex(s)return ({head=9,neck_01=8})[s] or -1 end
    function body:GetBoneName(i)if i==9 then return "head" end end
    function body:GetParentBone(s)if s=="head" then return "neck_01" end end
    function body:IsBoneHiddenByName(s)return s=="head" and headHidden==true end
    function body:HideBoneByName(s,op)
        if s~="head" or op~=0 or not self.bHiddenInGame or headHidden then unsafe=true;return end
        hides=hides+1;headHidden=true
    end
    function body:UnHideBoneByName(s)
        if s~="head" or not headHidden then unsafe=true;return end
        shows=shows+1
        if not failOnce then headHidden=false end
        failOnce=nil
    end
    local oldSet=body.SetHiddenInGame
    function body:SetHiddenInGame(h,c)
        if not h and headHidden and not failRestore and shows>=hides then unsafe=true end
        if not h and rejectShow and headHidden then return end
        oldSet(self,h,c)
    end
    function rowFive()
        press("Up");assert(labels[">  Body preview"] and labels["5 / 5"])
    end
    function tryPreview()
        enterEye();rowFive();press("Right");run(20)
    end
    function preview()
        tryPreview()
        assert(headHidden and not body.bHiddenInGame and hair.bHiddenInGame and hides==1 and not unsafe,report)
        untouched()
    end
    function done()
        assert(not headHidden and hides==1 and shows==1 and not unsafe)
        restored(1)
    end
"""

CASES = {
    'preview stays opt-in and third-person clicks never arm it': """
        menu(5);press("Right");press("Down");enterEye();run(140)
        assert(boneReads==0 and hides==0 and body.bHiddenInGame)
        finish();restored(1);has("body preview=Off starts=0")
    """,
    'body only after confirmed hide and stays through walk, sprint, Alt-Tab': """
        preview();press("Home")
        function pc.Pawn:GetVelocity()return pos(speed) end
        for _,s in ipairs({167,475,701,0}) do
            speed=s;heading=s/5;run(145)
            assert(headHidden and hair.bHiddenInGame and not body.bHiddenInGame)
        end
        has("peak speed=701.0");has("body preview=On starts=1")
        pc.bShowMouseCursor=true;mod.OnCoreTick(obj,.6);run(130)
        assert(headHidden and hides==1 and shows==0)
        pc.bShowMouseCursor=false;run(15);finish();done()
        has("body preview=Off starts=1 restored=1")
    """,
    'manual body off rehides before unmasking and keeps first person': """
        preview();press("Right");run(140)
        assert(not headHidden and body.bHiddenInGame and hair.bHiddenInGame and token and shows==1)
        has("override=On");press("Down");press("Right");run(10);finish();done()
    """,
    'wheel release clears preview, next entry is private again': """
        wheelInput();preview();axis=-1;run(3);axis=0;done()
        press("Down");press("Right");run(30)
        assert(hides==1 and body.bHiddenInGame and hair.bHiddenInGame)
        finish();restored(2)
    """,
    'invalidating head visibility re-hides the component': """
        preview();headHidden=false;run(20)
        assert(body.bHiddenInGame and hair.bHiddenInGame and token)
        finish();restored(1);has("last=visibility changed")
    """,
    'new owner cannot receive a bone restore': """
        preview();function body:GetOwner()return scenery end
        run(15);finish();assert(shows==0 and stops==1 and not hair.bHiddenInGame)
    """,
    'temporary unhide failure is retried at shutdown': """
        preview();failOnce=true;failRestore=true;finish()
        assert(shows==2 and not headHidden and not unsafe);restored(1);has("retries=1")
    """,
    'component cannot be revealed after a rejected hide': """
        function body:HideBoneByName(s,op)hides=hides+1 end
        tryPreview();assert(body.changes==1 and body.bHiddenInGame and not headHidden)
        finish();restored(1);has("last=head hide rejected")
    """,
    'body show failure restores the head while still hidden': """
        rejectShow=true;tryPreview();assert(not headHidden and body.bHiddenInGame and token)
        finish();done();has("last=body reveal rejected")
    """,
    'loss during movement is recorded and restores immediately': """
        preview();eyeX=-180;bone.SpringArmLength=190.6;run(15);finish();done()
        has("last loss arm 190.6");has("last=left eye view")
    """,
    'start while moving, including a partial lens blend': """
        function pc.Pawn:GetVelocity()return pos(560)end
        ignored=true;menu(1);press("Right")
        eyeX=-180;bone.SpringArmLength=190.6;run(25)
        assert(not body.bHiddenInGame and token)
        eyeX=11;bone.SpringArmLength=1;run(160)
        assert(body.bHiddenInGame and hair.bHiddenInGame and hides==0)
        has("eye motion=moving");has("eye travel=moving samples ");has("max depth 1.0")
        finish();restored(1)
    """,
}

for reason, event in {
    'missing enum':'UE.EPhysBodyOp.PBO_None=nil', 'missing restore':'body.UnHideBoneByName=nil',
    'unreadable skeleton':'body.GetNumBones=nil', 'missing joint':'body.GetBoneIndex=function()return -1 end',
    'unexpected joint':'body.GetBoneName=function()return "spine" end',
    'unexpected parent':'body.GetParentBone=function()return "pelvis" end',
    'already hidden':'headHidden=true', 'unrelated main':'pc.Pawn.Mesh=other',
    'no main':'body.GetName=function()return "EyeMesh" end',
    'ambiguous':'hair.GetName=function()return "MainBody" end',
}.items():
    CASES['refuse '+reason] = event + """
        local prior=headHidden
        tryPreview();assert(body.bHiddenInGame and hair.bHiddenInGame and token)
        finish();restored(1);assert(hides==0 and shows==0 and prior==headHidden)
        has("refusals=1")
    """

for reason, event in {
    'aim':'aim=true', 'combat':'state=2', 'dialogue':'cam.bDialogueCameraActive=true',
    'film':'pc.bCinematicMode=true', 'Observe':'observe=true', 'UI':'state=3',
    'mount':'ride()', 'pawn swap':'pc.Pawn=makePawn(84)', 'indoor':'indoors=true',
}.items():
    CASES['preview restore on '+reason] = 'preview();'+event+';run(15);finish();done()'

MOUSE = {
    'Alt click requires release, then a second click switches off': """
        enterEye();cursorOn();click(5,true);run(30)
        assert(hides==0 and body.bHiddenInGame and labels["Pending"])
        pc.bShowMouseCursor=false;run(15);assert(headHidden and not body.bHiddenInGame)
        cursorOn();click(5,true);pc.bShowMouseCursor=false;run(20)
        assert(not headHidden and body.bHiddenInGame);finish();done();has("clicks=2")
    """,
    'pending preview does not cross a handoff': """
        enterEye();cursorOn();click(5,true);state=3;run(20);pc.bShowMouseCursor=false;state=1;run(120)
        assert(hides==0 and shows==0);finish();restored(1)
    """,
}

def scenarios():
    cases = {k:five_rows(v) for k,v in seven.scenarios().items()}
    cases.update({k:seven.SETUP+RIG+v for k,v in CASES.items()})
    cases.update({k:five_rows(seven.POINTER)+RIG+v for k,v in MOUSE.items()})
    return cases
