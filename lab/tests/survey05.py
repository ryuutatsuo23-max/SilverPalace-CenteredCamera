"""Survey 5 camera regression scenarios."""
import fixtures as suite
from engine import require

REFERENCE = """
    local function mockUnLua(library)
        local visited={}
        local function install(fn)
            if visited[fn] then return end
            visited[fn]=true
            for i=1,64 do
                local name,v=debug.getupvalue(fn,i)
                if not name then return end
                if name=="_ENV" and v~= _G and v.UE==UE then v.UnLua=library;return true end
                if type(v)=="function" and install(v) then return true end
            end
        end
        assert(install(mod.OnCoreTick))
    end
"""

COMMON = {
    'new label arrow and row number always move together': """
        setup();screen();menu(1)
        assert(labels[">  Camera distance"] and labels["1 / 4"])
        labels={};press("Down")
        assert(labels["    Camera distance"] and labels[">  Shoulder offset"] and labels["2 / 4"])
        press("Down");assert(labels[">  Measured side"] and labels["3 / 4"])
        press("Down");assert(labels[">  Mark this view"] and labels["4 / 4"])
        press("Down");press("Right");finish();has("marks=1 row=1")
    """,
    'strong reference survives collections in boost and releases once per root': REFERENCE + """
        setup();screen()
        local refs,unrefs=0,0
        local weak=setmetatable({},{__mode="v"})
        mockUnLua{Ref=function(root)
            refs=refs+1;local token={object=root};weak[1]=token;return token
        end,Unref=function(root)
            assert(weak[1].object==root and service.w==nil);unrefs=unrefs+1
        end}
        menu(3);ride();angle=115
        for j=1,20 do
            run(45);collectgarbage("collect")
            assert(weak[1] and weak[1].object==service.w and added==1)
        end
        press("Home");assert(unrefs==1);collectgarbage("collect");assert(weak[1]==nil)
        press("Home");finish();assert(refs==2 and unrefs==2)
        has("pin=ref losses=0");has("row=3")
    """,
    'temporary hidden layout is not a permanent detach': """
        setup();screen();menu(1);service.w.vis=2;run(5);service.w.vis=1;run(2)
        assert(added==1 and removed==0);finish();has("losses=0")
    """,
    'immediate recovery switches to a stable parent when available': """
        setup();screen();menu(3)
        host=widget();host.RootPanel=widget();host.RootPanel.AddChildToCanvas=host.AddChild
        _SP.UIManager={GetUserWidgetByAssetName=function(_,s)
            if s=="UMG_Common_BottomPlayerInfo" then return host end end}
        service.w=nil;run(1);assert(labels[">  Measured side"] and removed==1 and added==1)
        press("Right");finish();has("host=HUD");has("losses=1 lastLoss=detached")
        has("marks=1 row=3")
    """,
    'invalidated object recovered and subsequent detach churn bounded': """
        setup();screen();menu(1)
        service.w.IsValid=function()return false end;run(1)
        assert(added==2)
        for i=1,60 do service.w=nil;run(1) end
        assert(added<10);run(240);assert(service.w);finish()
    """,
    'failing reference API still allows the panel fallback': REFERENCE + """
        setup();screen();mockUnLua{Ref=function()error("not available")end}
        menu(1);run(90);press("Right");finish();has("pin=weak");has("marks=1")
    """,
    'failed viewport add unpins before HUD fallback': REFERENCE + """
        setup();screen(true);local removedRef=false
        mockUnLua{Ref=function(w)return {w}end, Unref=function(w)removedRef=true end}
        menu(1);assert(removedRef);finish();has("pin=parent")
    """,
    'stable riding samples separate speed blending from boost': """
        setup();ride();angle=65;bone.SocketOffset={X=0,Y=0,Z=-25};bone.SpringArmLength=200
        function pc.Pawn:GetVelocity()return pos(speed or 0)end
        run(120);speed=260;bone.SpringArmLength=420;run(80);angle=115
        bone.SocketOffset.Z=20;bone.SpringArmLength=800;run(80)
        finish();has("ride settled idle=200.0..200.0 moving=420.0..420.0")
        has("boost sampled arm=800.0..800.0")
    """,
}

EYE = """
    setup();screen();observe=false
    function pc.Pawn:IsAiming()return aim==true end
    bone.SocketOffset={X=0,Y=0,Z=0};bone.SpringArmLength=1;angle=90
    eyeX=11
    function mgr:GetCameraLocation()return {X=eyeX,Y=0,Z=60}end
    function part()
        local m=owned()
        m.bVisible=true;m.changes=0
        function m:IsValid()return not self.gone end
        function m:SetHiddenInGame(flag,children)
            assert(children==false);self.bHiddenInGame=flag;self.changes=self.changes+1
        end
        return m
    end
    body,hair,hidden,other,ownerOnly,invisible=part(),part(),part(),part(),part(),part()
    function other:GetOwner()return scenery end
    ownerOnly.bOwnerNoSee=true;hidden.bHiddenInGame=true;invisible.bVisible=false
    components({UMeshComponent={body,hair,hidden,other,ownerOnly,invisible}})
    function untouched()
        assert(hidden.bHiddenInGame and hidden.changes==0 and other.changes==0
            and ownerOnly.changes==0 and invisible.changes==0)
    end
    function enterEye()
        run(100);assert(body.bHiddenInGame and hair.bHiddenInGame,report)
        assert(body.changes==1 and hair.changes==1);untouched()
    end
"""

FP = {
    'eye stop acts only on eligible local primitives and releases on zoom': """
        menu(1);run(100);assert(labels["First person"]);press("Home")
        assert(body.bHiddenInGame);bone.SpringArmLength=120;run(5)
        assert(not body.bHiddenInGame and not hair.bHiddenInGame and body.changes==2)
        untouched();finish();has("starts=1 hidden=0 peak=2 restored=2")
    """,
    'wall compression alone never hides the body': """
        bone.SpringArmLength=150;run(120)
        assert(body.changes==0);finish();has("starts=0 hidden=0")
    """,
    'wrong manager stays untouched': """
        mgr.PCOwner=scenery;run(120)
        assert(body.changes==0);finish();has("last=view guard")
    """,
    'other camera and offset are rejected': """
        target.label="Other";run(100);target.label="SPCameraManagerProxyActor"
        bone.SocketOffset.Y=30;run(120);assert(body.changes==0);finish()
    """,
    'partial visibility failure rolls back all accepted edits': """
        function hair:SetHiddenInGame(flag,children)error("no setter")end
        run(200);assert(not body.bHiddenInGame and not hair.bHiddenInGame)
        finish();has("first person=disabled");has("last=hide rejected")
    """,
    'missing setter never starts a partial change': """
        hair.SetHiddenInGame=nil;run(100);finish();has("last=setter unavailable")
        assert(body.changes==0)
    """,
    'failed restore is retried while the survey is paused': """
        enterEye();local reset=body.SetHiddenInGame;local count=0
        function body:SetHiddenInGame(h,c)
            count=count+1;if count==1 then error("temporary")end;reset(self,h,c)
        end
        if retainCursorPanel then state=3 end
        pc.bShowMouseCursor=true;run(4);assert(count==2 and not body.bHiddenInGame)
        finish();has("retries=1")
    """,
    'destroyed and reparented meshes never get restore writes': """
        enterEye();hair.gone=true;function body:GetOwner()return other end
        finish();assert(body.changes==1 and hair.changes==1)
    """,
    'shutdown restores without a final tick': """
        enterEye();finish();assert(not body.bHiddenInGame and not hair.bHiddenInGame);untouched()
    """,
    'shutdown retries a failed visibility restore before returning': """
        enterEye();local original=hair.SetHiddenInGame
        function hair:SetHiddenInGame(flag,children)self.SetHiddenInGame=original;error("busy")end
        finish();assert(not hair.bHiddenInGame);has("retries=1")
    """,
    'zoom out and repeat, including a full handoff to the photo UI': """
        enterEye();state=3;pc.bShowMouseCursor=true;run(30)
        assert(not hair.bHiddenInGame and not body.bHiddenInGame)
        state=1;pc.bShowMouseCursor=false;run(95)
        assert(body.bHiddenInGame and hair.bHiddenInGame)
        bone.SpringArmLength=320;run(30);finish();has("starts=2 hidden=0 peak=2 restored=4")
    """,
    'oversized mesh list is refused': """
        local many={};for i=1,33 do many[i]=body end
        components({UMeshComponent=many});run(90);finish()
        assert(body.changes==0);has("last=mesh list unavailable")
    """,
    'no first person on horseback': """
        ride();run(90);finish();assert(body.changes==0);has("starts=0 hidden=0")
    """,
}

for context, event in {
    'cursor':'pc.bShowMouseCursor=true', 'Observe':'observe=true', 'dialogue':'cam.bDialogueCameraActive=true',
    'cutscene':'pc.bCinematicMode=true', 'combat':'state=2', 'mount':'ride()', 'aim':'aim=true',
    'pawn swap':'pc.Pawn=makePawn(84)', 'lost proxy':'target=scenery', 'remote':'remote=true',
    'invalid lens':'eyeX=300', 'lost camera':'_SP.CameraSystem=nil', 'level change':'world={}',
}.items():
    FP['restore during '+context] = 'enterEye();'+event+""";run(10)
        assert(not body.bHiddenInGame and not hair.bHiddenInGame)
        untouched();finish()
    """
