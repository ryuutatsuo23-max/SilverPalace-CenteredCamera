"""Survey 26 camera regression scenarios."""
import survey25 as previous
from survey25 import RIG, LEAN, doors, photo, require, suite, twenty

PARTY = RIG.replace("b.ActorOffset.Z==60", "b.ActorOffset.Z==(height or 60)") + """
    local oldBody,oldHair=body,hair
    local function swap(id,z,unsupported,loading)
        pc.Pawn=makePawn(id)
        pc.Pawn.label="SPCharacter"
        function pc.Pawn:IsAiming()return aim==true end
        local main,partHair=part(),part()
        for _,k in ipairs({"GetName","GetNumBones","GetBoneIndex","GetBoneName","GetParentBone",
                           "IsBoneHiddenByName","HideBoneByName","UnHideBoneByName"}) do
            main[k]=oldBody[k]
        end
        function partHair:GetName()return "Hair_01" end
        if unsupported then main.HideBoneByName=nil end
        pc.Pawn.Mesh=main
        pc.Pawn.BaseEyeHeight=z
        main.bVisible=not loading
        local list={UMeshComponent={main,partHair}}
        if loading=="empty" then
            list.UMeshComponent={}
            pc.Pawn.Mesh=nil
            function pc.Pawn:GetMesh()return self.Mesh end
        end
        components(list)
        height=z
        run(1)
        assert(not oldBody.bHiddenInGame and not oldHair.bHiddenInGame and not headHidden)
        oldBody,oldHair=main,partHair
        return main,partHair,list
    end
"""

CASES = {
    'idle, running, curbs and repeated leaning never blank a verified body': RIG+"""
        local dx,z=0,48
        preview()
        function body:GetSocketLocation(name)
            local p=pc.Pawn:K2_GetActorLocation()
            return {X=p.X+dx,Y=p.Y,Z=p.Z+z}
        end
        run(20);local changes=body.changes
        for i=1,7 do
            speed=i<3 and 0 or 535
            dx=i%2==0 and 0 or 29;z=18;run(i==1 and 720 or 36)
            assert(headHidden and not body.bHiddenInGame and hair.bHiddenInGame and token)
            dx=0;z=48;run(15);assert(not body.bHiddenInGame and body.changes==changes)
        end
        finish();clean();done();has("poses=7 moving poses=5")
    """,
    'body facing stays still through a full free look and yaw wrap': RIG+LEAN+"""
        local a=0
        function pc.Pawn:K2_GetActorRotation()return {Yaw=a} end
        preview();tilt=-89;run(50)
        local before=starts
        for i=1,120 do
            heading=(3*i+180)%360-180;run(1)
            assert(math.abs(bone.TargetOffset.X-16)<.001 and math.abs(bone.TargetOffset.Y)<.001)
        end
        assert(starts==before)
        a=179;run(80);assert(bone.TargetOffset.X<-15.9)
        a=-179;run(20);assert(bone.TargetOffset.X<-15.9)
        tilt=0;run(40);assert(bone.TargetOffset.X==0 and bone.TargetOffset.Y==0)
        finish();clean();restored(starts);has("basis pawn")
    """,
    'verified separate head casts a hidden shadow without shrinking its parent bone': RIG+"""
        local skull=part()
        for _,k in ipairs({"GetNumBones","GetBoneIndex","GetBoneName","GetParentBone",
                           "IsBoneHiddenByName","HideBoneByName","UnHideBoneByName"}) do
            skull[k]=body[k]
        end
        function skull:GetName()return "HeadMesh_01" end
        skull.CastShadow=true;skull.bCastHiddenShadow=false
        function skull:SetCastHiddenShadow(on)self.bCastHiddenShadow=on end
        components({UMeshComponent={body,hair,skull}})
        tryPreview()
        assert(not headHidden and hides==0 and shows==0 and not body.bHiddenInGame)
        assert(skull.bHiddenInGame and skull.bCastHiddenShadow)
        finish();clean();assert(not skull.bCastHiddenShadow and not skull.bHiddenInGame)
        has("head=separate");has("shadows=1/1")
    """,
    'unsupported body stays hidden after an on-foot swap': PARTY+"""
        baseline(800,90);preview();local m,h=swap(87,71,true)
        run(80);assert(token and m.bHiddenInGame and h.bHiddenInGame and not headHidden)
        finish();clean();assert(not m.bHiddenInGame and not h.bHiddenInGame)
        has("party 1/1");has("refusals=1")
    """,
    'brief mesh loading on a switch rechecks the visible replacement': PARTY+"""
        baseline(800,90);enterEye();local m,h=swap(82,58,false,true)
        run(8);assert(not token and not m.bHiddenInGame)
        m.bVisible=true;run(45);assert(token and m.bHiddenInGame and h.bHiddenInGame)
        finish();clean();has("party 1/1");restored(2)
    """,
    'a switch can arrive before any component has registered': PARTY+"""
        baseline(800,90);preview();local m,h,list=swap(86,68,false,"empty")
        run(10);assert(not token and not m.bHiddenInGame and not h.bHiddenInGame)
        m.bVisible=true;pc.Pawn.Mesh=m;list.UMeshComponent={m,h}
        run(45);assert(token and not m.bHiddenInGame and h.bHiddenInGame and headHidden)
        finish();clean();has("party 1/1");restored(2)
    """,
    'a switch can arrive before the previous eye distance has cleared': PARTY+"""
        baseline(800,90);enterEye()
        local stop=actual.StopStateEntryPointModify
        local delayed=false
        function actual:StopStateEntryPointModify(h)
            local ok=stop(self,h)
            if ok and pc.Pawn.Mesh and starts==1 then
                normalView(1,90);bone.SocketOffset.Z=0;delayed=true
            end
            return ok
        end
        local m,h=swap(88,65);run(60)
        assert(delayed and starts==2 and token and m.bHiddenInGame and h.bHiddenInGame)
        notch();run(90);at(800,90)
        finish();clean();restored(2);has("party 1/1")
    """,
    'party change after walking inside in first person uses the indoor save': PARTY+"""
        bindFixture=true;optData="CP2 Home 0 Insert 1";zoomData="CZ1 95000 30000";baseline(800,90);run(150)
        preview();indoors=true;run(45);shift=180;shiftFov=80
        local m,h=swap(82,53);run(60)
        assert(token and headHidden and not m.bHiddenInGame and h.bHiddenInGame)
        notch();run(90);at(300,80);assert(zoomWrites==0)
        finish();clean();restored(2);has("party 1/1");has("doorway=kept 1")
    """,
    'party change in a room with no third-person view leaves exit zoom native': PARTY+"""
        baseline(800,90);enterEye();indoors=true;run(45)
        shift=1;shiftFov=90;local m,h=swap(83,52);run(60)
        assert(token and m.bHiddenInGame and h.bHiddenInGame)
        shift=180;shiftFov=80;notch();run(80);at(180,80)
        finish();clean();restored(2);has("party 1/1");assert(zoomWrites==0 and corrections==0)
    """,
    'delayed proxy FOV must not stall or lose the arm across both doors': RIG+"""
        bindFixture=true;optData="CP2 Home 0 Insert 1";zoomData="CZ1 100000 30000";baseline(800,90);run(150)
        for i=1,2 do
            indoors=i==1;shift=indoors and 180 or 800;shiftFov=indoors and 80 or 90
            local last=bone.SpringArmLength
            for j=1,42 do
                if j<=19 then angle=shiftFov end
                run(1)
                local y=bone.SpringArmLength
                assert((y-last)*(indoors and -1 or 1)>=-.001 and math.abs(y-last)<65)
                last=y
            end
            angle=shiftFov;run(80);at(indoors and 300 or 1000,shiftFov)
        end
        assert(zoomWrites==0);finish();clean();has("doors 2");has("lost 0")
        assert(corrections==releases)
    """,
    'a displaced door request gets one settled retry, without an Alt-Tab': RIG+"""
        bindFixture=true;optData="CP2 Home 0 Insert 1";zoomData="CZ1 100000 30000";baseline(800,90);run(150)
        indoors=true;shift=180;shiftFov=80;run(9)
        normalView(180,80);run(180);at(300,80)
        assert(zoomWrites==0);finish();clean();has("rechecks 1");has("lost 1")
    """,
    'a second interruption cannot start an infinite zoom fight': RIG+"""
        bindFixture=true;optData="CP2 Home 0 Insert 1";zoomData="CZ1 100000 30000";baseline(800,90);run(150)
        indoors=true;shift=180;shiftFov=80;run(9)
        normalView(180,80);run(180);at(300,80)
        normalView(180,80);run(90);local n=corrections;run(240)
        assert(not token and corrections==n and zoomWrites==0)
        finish();clean();has("rechecks 1")
    """,
}

for show in (False, True):
    for room in (False, True):
        start='preview()' if show else 'enterEye()'
        setup='baseline(180,80,true)' if room else 'baseline(800,90)'
        CASES[f'four party members body {show} indoors {room}']=PARTY+f"""
            bindFixture=true;optData="CP2 Home 0 Insert 1";zoomData="CZ1 95000 30000";{setup};run(180)
            {start}
            for i,z in ipairs({{72,54,49,58}}) do
                local m,h=swap(80+i,z);run(60)
                assert(token and h.bHiddenInGame and m.bHiddenInGame=={str(not show).lower()})
                assert((headHidden==true)=={str(show).lower()})
            end
            notch();run(90);at({'300,80' if room else '950,90'})
            assert(not oldBody.bHiddenInGame and not oldHair.bHiddenInGame and not headHidden)
            finish();clean();restored(5);has("party 4/4");assert(zoomWrites==0 and corrections==releases)
        """

for label,guard in (('aim','aim=true'),('collision','cam.CoreModule=actual.CoreModule;blocked=true'),
                    ('dialogue','cam.bDialogueCameraActive=true'),('cinematic','pc.bCinematicMode=true'),
                    ('cursor','pc.bShowMouseCursor=true'),('combat','state=2')):
    CASES['no first person transfer in '+label]=PARTY+f"""
        baseline(800,90);preview();{guard};local m,h=swap(88,63)
        run(80);assert(not token and not m.bHiddenInGame and not h.bHiddenInGame)
        finish();clean();restored(1)
    """

def scenarios():
    tests={k:v.replace('SURVEY 25','SURVEY 26') for k,v in previous.scenarios().items()}
    roll='uneven Normal roll stays monotone with low speed variation'
    tests[roll]=tests[roll].replace('mean<.14','mean<.095')
    # In 26 the same lean and repeated-bob inputs must keep the body visible.
    key='large idle lean covers only the preview and recovers when upright'
    tests['large idle lean preserves body and its shadow']=tests.pop(key).replace(
        'headHidden and body.bHiddenInGame and hair', 'headHidden and not body.bHiddenInGame and hair'
    ).replace('dx=17;run(15);assert(body.bHiddenInGame)', 'dx=17;run(15);assert(not body.bHiddenInGame)')
    key='idle motion across thresholds does not reveal the body until settled'
    tests['repeated idle movement never toggles visibility']=RIG+tests.pop(key)[len(RIG):].replace(
        'assert(body.bHiddenInGame','assert(not body.bHiddenInGame'
    ).replace('body.changes==changes+1','body.changes==changes').replace('poses=1','poses=8')
    # One continuous blend replaces the instantaneous menu restore.
    for key in tests:
        if 'recovers once per' in key:
            tests[key]=tests[key].replace('assert(corrections==n+1)',
                'assert(corrections>n+1 and corrections<n+40 and corrections==releases+1)')
    require(not tests.keys() & CASES.keys(), 'Duplicate case')
    tests.update(CASES)
    return tests
