"""Shared synthetic menu, gameplay, angle, visibility and photo fixtures."""
from types import SimpleNamespace
import engine
from engine import require

ANGLE_SINK = b"""
local persist=_SP.LoadManager.SaveStringToFile
function _SP.LoadManager:SaveStringToFile(path,text,dir)
    if path=="DragoHorse_AnglesStatus.txt" then
        assert(dir==1);angleReport=text;return true
    end
    return persist(self,path,text,dir)
end
"""

SURVEY_SINK = b"""
-- The original fixture counts all input as unexpected. Separate the five
-- survey keys and retain its guard against any other key or preference read.
local baseInput=pc.IsInputKeyDown
homeReads,arrowReads=0,0
function pc:IsInputKeyDown(k)
    if k.KeyName=="Home" then homeReads=homeReads+1
    elseif k.KeyName=="Up" or k.KeyName=="Down" or k.KeyName=="Left" or k.KeyName=="Right" then
        arrowReads=arrowReads+1
    else return baseInput(self,k) end
    return keys[k.KeyName]==true
end
local save=_SP.LoadManager.SaveStringToFile
surveyWrites,reads=0,0
function _SP.LoadManager:SaveStringToFile(path,text,dir)
    if path=="DragoHorse_CameraPlusSurvey.txt" then
        assert(dir==1)
        if brokenSave then error("disk") end
        surveyReport=text
        surveyWrites=surveyWrites+1
        return true
    end
    return save(self,path,text,dir)
end
function has(s) assert(report and report:find(s,1,true),report or "no survey") end
function wheelInput()
    function pc:GetInputAnalogKeyState(k)
        assert(k.KeyName=="MouseWheelAxis")
        reads=reads+1
        return axis or 0
    end
    function pc:WasInputKeyJustPressed(k)
        return button==k.KeyName
    end
end
function finish() assert(mod.OnUnInitialize(obj,17)==29 and ended==17) end
function shot()
    local s={SpringLength=220,SocketOffset={Y=70,Z=-35}}
    return {DefaultCamera=s,ZoomCfg={bZoomEnabled=true,CloseCamera=s,MidCamera=s}}
end
function components(list)
    for _,k in ipairs({"UMeshComponent","UCameraComponent","USpringArmComponent"}) do
        UE[k]={StaticClass=function()return k end}
    end
    local original=pc.Pawn.K2_GetComponentsByClass
    function pc.Pawn:K2_GetComponentsByClass(k)
        if list[k] then return array(list[k]) end
        return original(self,k)
    end
end
function owned()
    local owner=pc.Pawn
    return {GetOwner=function()return owner end,IsActive=function()return true end,
            bOwnerNoSee=false,bHiddenInGame=false}
end
function geometry()
    local bone={SpringArmLength=320,SocketOffset={X=0,Y=22,Z=20}}
    local spring=owned()
    function spring:IsCollisionFixApplied()return blocked or false end
    cam.CoreModule={OriginCameraBoneInfo=bone,SpringArmCalculationUnit={CurrentSpringArm=spring}}
    local proxy={GetClass=function()return {GetName=function()return "SPCameraManagerProxyActor" end}end}
    function pc:GetViewTarget()return target or proxy end
    function pc.PlayerCameraManager:GetFOVAngle()return angle or 85 end
    function pc.PlayerCameraManager:GetCameraRotation()return {Pitch=-30,Yaw=heading or 0}end
    function pc.PlayerCameraManager:GetCameraLocation()return {X=eyeX or -308,Y=eyeY or 0,Z=50} end
    return bone,spring
end
"""

COUNTERS = b"""
local oldGeometry=geometry
targetReads=0
function geometry()
    local b,s=oldGeometry()
    probeSpring=s
    local target=pc.GetViewTarget
    function pc:GetViewTarget()
        targetReads=targetReads+1
        return target(self)
    end
    return b,s
end
"""

CHECK = b'assert(keyReads==0 and preferenceReads==0 and writes==0)'

JOINT = {
    'Home keeps the row across foot and mounted Observe': """
        setup("direct");screen();wheelInput();menu(3)
        function pc.Pawn:IsAiming()return false end
        local first=pc.Pawn
        local function checkView(mode,lens)
            local n,h=reads,homeReads
            observe=true;angle=lens;axis=-2;run(145)
            assert(cam.solid and cfg.CameraHideCheckRadius==140)
            assert(not service.w and n==reads and h==homeReads)
            assert(angleReport:find("last observe=requested profile="..mode,1,true),angleReport)
            axis=0;observe=false;angle=90;run(65);solid();assert(service.w)
            press("Right")
        end
        checkView("foot",60);ride();run(80);checkView("mount",65)
        pc.Pawn=first;run(60);finish();clear()
        has("Censor Remover 0.3.2");has("marks=2 row=3");has("resumes=2")
        has("mount in=0 out=0");has("foot in=0 out=0")
\x20\x20\x20\x20""",
    'Home pauses through steep fight, cinematic and return': """
        setup("direct");screen();wheelInput();menu(2)
        function pc.Pawn:IsAiming()return false end
        function pc:GetControlRotation()return {Pitch=82} end
        function mgr:GetCameraRotation()return {Pitch=82,Yaw=0} end
        -- Use the observed combat shot. A normal shoulder shot must not qualify.
        bone.SpringArmLength=420;bone.SocketOffset={Y=0,Z=40}
        state=2;angle=80;axis=1;run(100)
        assert(not service.w and cam.solid)
        pc.bCinematicMode=true;angle=54;run(60);clear()
        assert(not service.w)
        bone.SpringArmLength=320;bone.SocketOffset={Y=0,Z=20}
        pc.bCinematicMode=false;state=1;axis=0;angle=90;run(90)
        solid();assert(service.w);press("Right");finish();clear()
        has("foot in=0 out=0");has("marks=1 row=2")
        assert(angleReport:find("combat starts=1",1,true),angleReport)
        assert(angleReport:find("return requests=6",1,true),angleReport)
\x20\x20\x20\x20""",
    'valid shared camera bounds and independent output over thirty seconds': """
        setup("direct");screen();wheelInput()
        local old=pc.GetViewTarget
        local views=0
        function pc:GetViewTarget()views=views+1;return old(self)end
        for i=1,4320 do mod.OnCoreTick(obj,1/144) end
        -- Four survey views and up to ten angle samples per second.
        assert(views>=380 and views<=421,views)
        assert(surveyWrites<=16)
        assert(angleReport:find("foot view=-30.0",1,true),angleReport)
        solid();normal();finish();clear()
        has("survey 04");has("Censor Remover 0.3.2")
        assert(ended==17)
\x20\x20\x20\x20""",
    'read only local body diagnostics exclude hair, hidden and foreign meshes': """
    setup("direct")
    local body,hair,hidden,other=owned(),owned(),owned(),owned()
    function body:GetName() return "CharacterMesh0" end
    hair.GetName=function() return "Hair_01" end
    hidden.GetName=body.GetName;hidden.bHiddenInGame=true
    other.GetName=body.GetName;other.GetOwner=function()return scenery end
    local edits=0
    function body:SetOwnerNoSee() edits=edits+1 end
    function body:SetHiddenInGame() edits=edits+1 end
    components({UMeshComponent={body,hair,hidden,other}})
    run(150);finish();clear()
    has("body candidates=2");has("body flags clear=1 owner API=1")
    assert(edits==0 and not body.bOwnerNoSee and not body.bHiddenInGame and hidden.bHiddenInGame)
""",
}

UI = b"""
local function live() return true end
local function kind(name) return {GetName=function()return name end} end
local function register(name)
    UE[name]={StaticClass=function() return name end}
end
function setup(mode)
    geometry()
    mgr=pc.PlayerCameraManager
    function mgr:IsValid() return true end
    function mgr:GetWorld() return world end
    function mgr:GetClass() return kind("SPPlayerCameraManager") end
    mgr.PCOwner=pc
    target=makeActor(0,"Camera")
    target.label="SPCameraManagerProxyActor"
    pc.Pawn.label="SPCharacter"
    register("USPCameraGameSystem")
    register("UCameraComponent")
    register("USpringArmComponent")
    local system=makeCamera()
    system.CoreModule=cam.CoreModule
    cam.CoreModule=nil
    function system:GetWorld() return world end
    function system:GetClass() return kind("SPCameraGameSystem") end
    function system:IsA(c) return c=="USPCameraGameSystem" end
    actual=system
    bone=system.CoreModule.OriginCameraBoneInfo
    if mode=="direct" then
        cam=system;_SP.CameraSystem=cam
    elseif mode~="none" then
        setupRegistry()
        function UE.USPGameSystemManager.Get(instance)
            assert(instance==_SP.OwningGameInstance)
            return {GetGameSystem=function(_,cls)
                if cls=="USPCameraGameSystem" then return system end
                if cls=="UNPCFlowManager" then return flow end
            end}
        end
    end
end
function widget()
    local a={IsValid=live,Font={}}
    function a:AddChild(w)
        w.parent=self
        return {SetPosition=live,SetSize=live,SetZOrder=live}
    end
    function a:GetParent()return self.parent end
    function a:SetText(v) assert(type(v)=="string");labels[v]=true end
    function a:SetFont(f) assert(f.Size>0) end
    function a:IsVisible()return self.vis~=2 end
    function a:SetVisibility(v)self.vis=v end
    function a:RemoveFromParent() self.parent=nil;removed=removed+1 end
    a.SetColorAndOpacity=live
    return a
end
function screen(fallback)
    labels,removed,added,uiBuilds,readHosts={},0,0,0,0
    UE.ESlateVisibility={HitTestInvisible=1,Collapsed=2}
    UE.FVector2D=function(x,y) return {X=x,Y=y} end
    UE.FLinearColor=function(...)return {...}end
    UE.FMargin=function()return {}end
    UE.FSlateColor=function()return {}end
    UE.UWidgetLayoutLibrary={
        GetViewportSize=function()return {X=3440,Y=1440}end,
        GetViewportScale=function()return 1.3 end}
    UE.UCanvasPanel,UE.UImage,UE.UTextBlock={},{},{}
    function UE.NewObject(t,host)
        assert(t and host)
        uiBuilds=uiBuilds+1
        return widget()
    end
    UE.FGameViewportWidgetSlot=function()return {Anchors={}}end
    service={IsValid=live}
    function service:AddWidget(w,slot)
        assert(slot.ZOrder>0 and slot.Anchors.Maximum.X==1 and w.vis==1)
        if reject then return false end
        self.w=w;added=added+1
        return true
    end
    function service:IsWidgetAdded(w)return self.w==w end
    function service:RemoveWidget(w) self.w=nil end
    register("UGameViewportSubsystem")
    UE.USubsystemBlueprintLibrary={GetEngineSubsystem=function(k)
        assert(k=="UGameViewportSubsystem");return service
    end}
    if fallback then
        reject=true
        host=widget();host.RootPanel=widget();host.RootPanel.AddChildToCanvas=live
        if fallback=="viewport list" then
            register("UUserWidget")
            function host:IsInViewport() return true end
            UE.UWidgetBlueprintLibrary={GetAllWidgetsOfClass=function(outer,out,kind,top)
                readHosts=readHosts+1
                assert(top and outer==pc and kind=="UUserWidget")
                return array({host})
            end}
        else
            _SP.UIManager={GetUserWidgetByAssetName=function(_,s)
                readHosts=readHosts+1
                if s=="UMG_Common_BottomPlayerInfo" then return host end
            end}
        end
    end
end
function press(name)
    keys[name]=true;run(1);keys[name]=false;run(1)
end
function menu(i)
    run(60);press("Home")
    for j=2,i do press("Down")end
end
function normal()assert(bone.SpringArmLength==320 and bone.SocketOffset.Y==22)end
function ride()
    local rider=pc.Pawn
    pc.Pawn=makePawn(67)
    rider.parent=pc.Pawn
end

local makePanel = widget

setupRegistry()
UE.EWorldState.EWS_UISystem=3
UE.EWorldState.EWS_Focus=4
UE.EWorldState.EWS_Dialogue=9
localGuy=pc.Pawn
subject=makeActor(1700,"ASceneNPCActor")
actors={subject,scenery}
eye=1100
function manager:GetCameraLocation() return pos(eye) end
photoProxy={bPhotoCameraActive=false}
function cam:GetPhotoDummyCameraProxy() return photoProxy end
function enter()
    pc.Pawn=nil
    state=3
    photoProxy.bPhotoCameraActive=true
end
function leave()
    pc.Pawn=localGuy
    state=1
    obj.CurPlayerPos=pos(12)
    photoProxy.bPhotoCameraActive=false
    eye=-300
    run(1);solid()
end
function status(line) assert(files[log]:find(line,1,true),files[log]) end
function covered()
    assert(cam.solid and cfg.CameraHideCheckRadius==1 and cfg.CollisionFadeRatio==0.25)
    assert(subject.mesh.DitherByCameraOption==2 and scenery.mesh.writes==0)
end
function unheld()
    clear()
    assert(subject.mesh.DitherByCameraOption==0)
end
function closeView(mounted)
    cam.GetPhotoDummyCameraProxy=nil
    eye=175;subject.location=190
    if mounted then
        cfg.HorseCollisionFadeRadius=240
        ride();localGuy=pc.Pawn
    end
    run(245);solid()
    assert(subject.mesh.DitherByCameraOption==2)
    if mounted then assert(cfg.HorseCollisionFadeRadius==1) end
end
-- Replay the counter visit with a character that remains available through
-- the UI transition. Start far enough away to have no mesh to hand over.
function counter(walk)
    cam.GetPhotoDummyCameraProxy=nil
    subject.location=570;eye=-180
    run(245);solid()
    if walk then
        for i=1,30 do
            localGuy.location=localGuy.location+3;eye=eye+3;run(1)
        end
    end
    assert(subject.mesh.DitherByCameraOption==0)
    state=3;pc.bShowMouseCursor=true
end
function approach(x)
    local step=(x-eye)/60
    for i=1,60 do eye=eye+step;run(1) end
end
-- Catch even a restore followed by a rewrite within a single frame.
function continuous()
    local writer,count=cam.SetIgnoreDither,subject.mesh.writes
    local drops=0
    function cam:SetIgnoreDither(on,r)
        if not on then drops=drops+1 end
        return writer(self,on,r)
    end
    return function()
        assert(cam.solid and cfg.CameraHideCheckRadius==1 and drops==0)
        assert(subject.mesh.DitherByCameraOption==2 and subject.mesh.writes==count)
    end
end
function widget(name)
    local panel=makeActor(0);panel.label=name
    function panel:GetOwningPlayer() return self.owner or pc end
    function panel:IsInViewport() return not self.detached end
    function panel:IsVisible() return not self.hidden end
    UE.UUserWidget={StaticClass=function() return "Widget" end}
    scans=0
    UE.UWidgetBlueprintLibrary={GetAllWidgetsOfClass=function(owner,all,kind,top)
        assert(owner==pc and all==nil and kind=="Widget" and top==true)
        scans=scans+1;return array({panel})
    end}
    return panel
end
run(2);solid()

function has(text) assert(surveyReport:find(text,1,true), surveyReport) end
widget=makePanel
screen();wheelInput();menu(3)
assert(service.w)
"""

HANDOFF = {
    'frozen restaurant visit pauses Home input and recovers the selected row': """
        counter(true);run(155);unheld()
        local h,n=homeReads,reads
        assert(not service.w)
        axis=2;approach(535);run(150);covered();status("frozen starts=1")
        assert(not service.w and homeReads==h and reads==n)
        axis=0;pc.bShowMouseCursor=false;leave();run(135);solid()
        assert(service.w);press("Right");finish();clear()
        has("marks=1 row=3");has("foot in=0 out=0")
\x20\x20\x20\x20""",
    'animated photo entry and cursor retention leave the wheel alone': """
        closeView()
        local h,n,panel=homeReads,reads,service.w
        pc.bShowMouseCursor=true;axis=-1;run(145);solid();status("cursor check=retained")
        assert(service.w==(retainCursorPanel and panel or nil) and h==homeReads and n==reads)
        pc.bShowMouseCursor=false;axis=0;run(65);assert(service.w)
        enter();run(8);eye=190;run(150);covered()
        assert(not service.w)
        leave();run(140);assert(service.w);press("Right");finish();clear()
        has("marks=1 row=3");has("foot in=0 out=0")
\x20\x20\x20\x20""",
}

angles = SimpleNamespace(stable=engine)
photo = SimpleNamespace(observe=SimpleNamespace())
menu = SimpleNamespace()
survey = SimpleNamespace()
engine.CASES = {
    'last live failure, empty flow actors, actual game system lookup, mounted and on foot': """
        setupRegistry()
        walker.kind="ANPCCharacter";walker.location=220
        actors={walker}
        local rider=makePawn(99);rider.label="SPCharacter";pc.Pawn=rider
        run(48);solid();assert(walker.mesh.writes==0)
        walker.location=190;run(7);walker.location=130;run(75)
        assert(files[log]:find("HumanFlowActor=empty") and files[log]:find("NPCCharacter=found"))
        assert(files[log]:find("foot moving NPC=ANPCCharacter (motion)",1,true))
        assert(files[log]:find("foot crossing=contact + mesh",1,true))
        assert(files[log]:find("foot flow=game system, radius adjusted, contact adjusted",1,true))
        local mount=makePawn(99);mount.label="SPCharacter";rider.parent=mount;pc.Pawn=mount
        function mount:GetActorForwardVector()return pos(1)end
        walker.location=280;walker.z=210;run(50)
        walker.location=240;run(10);assert(walker.mesh.DitherByCameraOption==2)
        walker.location=205;run(75);solid()
        assert(files[log]:find("view=mount") and files[log]:find("mount crossing=contact + mesh",1,true))
        assert(files[log]:find("mount flow=game system, radius adjusted, contact adjusted, horse radius absent",1,true))
        assert(registryCalls<=7)
        rider.parent=nil;pc.Pawn=rider;run(1);solid();assert(walker.mesh.DitherByCameraOption==0)
        pauseGame();clear()
\x20\x20\x20\x20""",
    'sole game system with no pedestrian actors, no input API, no stale preference': """
        setupRegistry(); actors={};files[pref]="1";pc.IsInputKeyDown=nil
        run(140);solid();assert(registryCalls==3 and files[log]:find("game system=NPCFlowManager found"))
        assert(files[log]:find("foot crossing=none") and files[pref]=="1")
        pc.Pawn=makePawn(67);run(140);solid()
        assert(files[log]:find("mount flow=game system") and files[log]:find("NPC parts=unchanged"))
        pauseGame();clear()
\x20\x20\x20\x20""",
    'valid weak object wrapper and mounted restore through navigation shutdown': """
        setupRegistry();pc.Pawn=makePawn(67)
        flow.NPCFlowConfig={IsValid=valid,Get=function()return cfg end}
        run(3);solid();assert(files[log]:find("mount flow=game system"))
        assert(mod.OnUnInitialize(obj,17)==29 and ended==17)
        clear();assert(walker.mesh.DitherByCameraOption==0)
\x20\x20\x20\x20""",
    'horse radius only on live flow config and only until dismount': """
        setupRegistry(); cfg.HorseCollisionFadeRadius=195
        local scene={HorseCollisionFadeRadius=330,CollisionFadeRadius=120}
        cfg.DPlayerCollisionData=scene;cfg.CollisionFadeRadius=125
        run(5);solid();assert(cfg.HorseCollisionFadeRadius==195)
        pc.Pawn=makePawn(67);run(5);solid();assert(cfg.HorseCollisionFadeRadius==1)
        pc.Pawn=makePawn(85);run(5);solid();assert(cfg.HorseCollisionFadeRadius==195)
        pc.Pawn=makePawn(67);run(5);cfg.HorseCollisionFadeRadius=178
        pauseGame();clear();assert(cfg.HorseCollisionFadeRadius==178)
        assert(scene.HorseCollisionFadeRadius==330 and scene.CollisionFadeRadius==120 and cfg.CollisionFadeRadius==125)
\x20\x20\x20\x20""",
    'moving subtype, rain subtype and player exclusion even on first sample': """
        setupRegistry()
        UE.ENPCSubType={eNPC_SubType_Pedestrian_Moving=21,eNPC_SubType_Pedestrian_Moving_Rainy=22}
        actors={}
        for i=1,3 do
            actors[i]=makeActor(12,"ANPCCharacter");actors[i].NPCSubType=i==2 and 22 or 21
        end
        actors[3].player=true
        run(130);solid();assert(actors[1].mesh.writes==1 and actors[2].mesh.writes==1)
        assert(actors[3].mesh.writes==0 and files[log]:find("ANPCCharacter (moving subtype)",1,true))
        pauseGame();clear();assert(actors[1].mesh.writes==2 and actors[2].mesh.writes==2)
\x20\x20\x20\x20""",
    'moving scene and patrol NPCs, player motion is not NPC movement': """
        setupRegistry()
        actors={makeActor(20,"ASceneNPCActor"),makeActor(15,"APatrolNPC"),makeActor(17,"ANPCCharacter")}
        run(125);solid();pc.Pawn.location=64;run(125)
        assert(files[log]:find("foot crossing=none") and actors[3].mesh.writes==0)
        actors[1].location=32;run(125)
        assert(files[log]:find("ASceneNPCActor (motion)",1,true))
        actors[2].location=30;run(125)
        assert(files[log]:find("APatrolNPC (motion)",1,true))
        pauseGame();clear()
\x20\x20\x20\x20""",
    "only near a mount's front and rear, not lateral bystanders": """
        setupRegistry();pc.Pawn=makePawn(67)
        function pc.Pawn:GetActorForwardVector()return pos(1)end
        actors={makeActor(242),makeActor(12),makeActor(242)};actors[2].y=230;actors[3].y=200
        run(12);solid()
        assert(actors[1].mesh.writes==1 and actors[2].mesh.writes==0 and actors[3].mesh.writes==0)
        pc.PlayerCameraManager.GetCameraLocation=function()return pos(312)end
        actors[1].location=-218;actors[3].location=-220;run(12)
        assert(actors[1].mesh.writes==1 and actors[2].mesh.writes==0 and actors[3].mesh.writes==0)
        pauseGame();clear()
\x20\x20\x20\x20""",
    'wrong system context or class, delayed config, replace and restore': """
        setupRegistry();world.OwningGameInstance={};run(5)
        assert(registryCalls==0 and cfg.CollisionFadeRatio==0.25)
        world.OwningGameInstance=_SP.OwningGameInstance
        local validType=flow.IsA;flow.IsA=function()return false end
        run(70);assert(cfg.CollisionFadeRatio==0.25)
        flow.IsA=validType;flow.GetWorld=function()return {}end
        run(70);assert(cfg.CollisionFadeRatio==0.25)
        flow.GetWorld=nil;flow.NPCFlowConfig=nil;run(70);assert(cfg.CollisionFadeRatio==0.25)
        flow.NPCFlowConfig=cfg;run(70);solid()
        local prior=cfg;cfg=makeConfig();flow.NPCFlowConfig=cfg;run(70);solid()
        assert(prior.CollisionFadeRatio==0.25 and prior.CameraHideCheckRadius==140)
        flow.gone=true;run(70);assert(cam.solid and cfg.CollisionFadeRatio==0.25)
\x20\x20\x20\x20""",
    'registry fault cannot disable working visibility': """
        setupRegistry()
        UE.USPGameSystemManager.Get=function()error("not exposed")end
        run(140);assert(cam.solid and cfg.CollisionFadeRatio==0.25)
        assert(walker.mesh.DitherByCameraOption==2 and files[log]:find("registry lookup failed"))
        pauseGame();clear()
\x20\x20\x20\x20""",
    'Aurora only, no hotkeys or saved preference, no scenery': """
        files[pref]="1"; keys.F7=true;keys.F8=true;run(30);solid()
        assert(walker.mesh.DitherByCameraOption==2 and scenery.mesh.writes==0 and other.mesh.writes==0)
        keys.F6=true;run(120);solid()
        pauseGame();clear();assert(walker.mesh.DitherByCameraOption==0)
        keys.F6=false;resumeGame();solid()
        assert(keyReads==0 and writes==0 and preferenceReads==0 and files[pref]=="1")
        assert(files[log]:find("control=Aurora only") and not files[log]:find("F6"))
\x20\x20\x20\x20""",
    'starting held and menu, observe, combat, cinematic, remote': """
        keys.F6=true;run(30);solid();assert(writes==0)
        pc.bShowMouseCursor=true;run(1);clear()
        pc.bShowMouseCursor=false;run(1);solid();assert(writes==0)
        state=2;run(1);clear();state=1;run(1);solid()
        observe=true;run(1);clear();observe=false;run(1);solid()
        pc.bCinematicMode=true;run(1);clear();pc.bCinematicMode=false;run(1);solid()
        remote=true;run(1);clear();assert(writes==0)
\x20\x20\x20\x20""",
    'mount and foot, unknown profile, key API absent': """
        UE.EKeys=nil;run(10);solid()
        pc.Pawn=makePawn(67);run(1);solid()
        pc.Pawn=makePawn(99);run(1);assert(cam.solid and cfg.CollisionFadeRatio==0.25)
        pc.Pawn=makePawn(87);run(1);solid();pauseGame();clear()
\x20\x20\x20\x20""",
    'no maps, same class for character and mount, dismount, both crossings retained': """
        local foot, mount = makePawn(99),makePawn(99)
        foot.label="SPCharacter";mount.label="SPCharacter"
        foot.K2_GetComponentsByClass=function()error("not exposed")end
        pc.Pawn=foot;run(10);solid()
        assert(files[log]:find("view=foot") and files[log]:find("profile source=pawn class"))
        pauseGame();clear()
        foot.parent=mount;pc.Pawn=mount;walker.z=210;resumeGame();run(125);solid()
        assert(files[log]:find("view=mount") and files[log]:find("attached rider"))
        assert(files[log]:find("mount crossing=contact + mesh",1,true))
        assert(walker.mesh.DitherByCameraOption==2)
        pauseGame();clear();assert(walker.mesh.DitherByCameraOption==0)
        pc.Pawn=foot;foot.parent=nil;walker.z=0;resumeGame();run(125);solid()
        assert(files[log]:find("view=foot") and files[log]:find("mount seen=yes"))
        assert(files[log]:find("foot crossing=contact + mesh",1,true))
\x20\x20\x20\x20""",
    'start mounted without prior foot, accept attached rider only from local controller': """
        local mount,rider=makePawn(99),makePawn(87)
        pc.Pawn=mount; rider.label="SPCharacter"; rider.parent=mount;rider.controller=pc
        function mount:GetAttachedActors() return array({rider}) end
        run(3);solid();assert(files[log]:find("view=mount"))
        rider.controller={};run(135);assert(cfg.CollisionFadeRatio==0.25 and files[log]:find("view=unknown"))
        mount.label="SPMountCharacter";run(135);solid();assert(files[log]:find("view=mount"))
\x20\x20\x20\x20""",
    'unavailable map methods and multiple proxies': """
        local map=setmetatable({},{__index=function(_,k)
            if k=="Length" then return function()return 67 end end
            error("field unavailable")
        end})
        function pc.Pawn:K2_GetComponentsByClass()
            return array({{}, {CameraEntryPointData={EPConfigs=map},EntryPointConfigMap={}}})
        end
        run(2);solid();assert(files[log]:find("view=mount") and files[log]:find("total 67"))
\x20\x20\x20\x20""",
    'pedestrian reaches player between lookups and moves out again': """
        walker.location=300;run(2);assert(walker.mesh.writes==0)
        walker.location=12;run(7);assert(lookups==1 and walker.mesh.DitherByCameraOption==2)
        walker.location=300;run(7);assert(walker.mesh.DitherByCameraOption==0)
        pc.Pawn.location=300;run(7);assert(lookups==1 and walker.mesh.DitherByCameraOption==2)
        pauseGame();clear();assert(walker.mesh.DitherByCameraOption==0)
\x20\x20\x20\x20""",
    'finite camera segment and hidden, foreign and instanced components': """
        pc.PlayerCameraManager.GetCameraLocation=function()return pos(-800)end
        walker.location=-400;walker.z=120;other.location=-400;other.y=110
        UE.UStaticMeshComponent={StaticClass=function()return "UStaticMeshComponent" end}
        UE.UInstancedStaticMeshComponent={StaticClass=function()return "UInstancedStaticMeshComponent" end}
        walker.staticOnly=true;walker.static={}
        for i=1,5 do
            local m=makeActor(1).mesh;m.other=walker
            function m:IsA(cls) return self.instanced and cls=="UInstancedStaticMeshComponent" end
            walker.static[i]=m
        end
        local s=walker.static
        s[1].instanced=true;s[2].other=other;s[3].bHiddenInGame=true;s[4].bOwnerNoSee=true
        s[5].bVisible=nil;s[5].IsVisible=function()return true end
        run(15);solid();assert(s[5].DitherByCameraOption==2 and other.mesh.writes==0)
        for i=1,4 do assert(s[i].writes==0) end
        walker.location=-1200;run(10);assert(s[5].DitherByCameraOption==0)
\x20\x20\x20\x20""",
    'walker manager with weak config, no singleton, normal camera on release': """
        _SP.NPCFlowManager=nil
        walker.NPCFlowManager={IsValid=valid,GetWorld=function()return world end,
            NPCFlowConfig={Get=function() return cfg end}}
        run(130);solid();assert(files[log]:find("flow config=walker manager"))
        pauseGame();clear();assert(walker.mesh.DitherByCameraOption==0)
\x20\x20\x20\x20""",
    'one contact reset recovery, no repeated writes or competing with ForceOn': """
        walker.location=-165;run(8);solid();assert(walker.mesh.writes==1)
        walker.location=12;walker.mesh.DitherByCameraOption=0;run(8)
        assert(walker.mesh.writes==2 and walker.mesh.DitherByCameraOption==2)
        walker.mesh.DitherByCameraOption=0;run(150)
        assert(walker.mesh.writes==2 and files[log]:find("walker reset retried=yes"))
        pauseGame();clear();assert(walker.mesh.writes==2)
        resumeGame();solid();walker.mesh.DitherByCameraOption=1;run(30)
        pauseGame();clear();assert(walker.mesh.writes==3 and walker.mesh.DitherByCameraOption==1)
\x20\x20\x20\x20""",
    'typed world subsystem and keyed Lua maps': """
        local manager=_SP.NPCFlowManager
        _SP.NPCFlowManager=nil
        UE.UNPCFlowManager={StaticClass=function()return "managerClass" end}
        UE.UWorldSubsystem={StaticClass=function()return "worldBase" end}
        UE.UKismetMathLibrary={ClassIsChildOf=function(c,b)return c=="managerClass" and b=="worldBase" end}
        UE.USubsystemBlueprintLibrary={GetWorldSubsystem=function(w,c)
            assert(w==world and c=="managerClass");return manager end}
        local data={}
        for i=1,67 do data["key"..i]=i end
        pc.Pawn.CameraProxyComponent={CameraEntryPointData={EPConfigs=data},EntryPointConfigMap={}}
        run(20);solid();assert(files[log]:find("world subsystem") and files[log]:find("view=mount"))
        pauseGame();clear()
\x20\x20\x20\x20""",
    'busy mounted street, prefetch and active budgets across four classes': """
        actors={}
        local names={"AHumanFlowActor","APatrolNPC","ASceneNPCActor","ANPCCharacter"}
        for i=1,510 do actors[i]=makeActor(55+i%90,names[i%4+1]) end
        walker.z=190;actors[511]=walker
        pc.Pawn=makePawn(67);checkInterval=true;run(600);solid()
        local touched=0
        for _,actor in ipairs(actors) do
            if actor.mesh.DitherByCameraOption==2 then touched=touched+1 end
        end
        assert(peak<=50 and lookups<=20 and touched==8 and walker.mesh.writes==1)
        assert(files[log]:find("mount crossing=contact + mesh",1,true))
        pauseGame();clear()
        for _,actor in ipairs(actors) do assert(actor.mesh.DitherByCameraOption==0) end
\x20\x20\x20\x20""",
    'wrong world, wrong config type and defaults are never changed': """
        _SP.NPCFlowManager.GetWorld=function()return {}end
        run(3);assert(cfg.CameraHideCheckRadius==140)
        _SP.NPCFlowManager.GetWorld=nil;cfg.IsA=function()return false end
        run(70);assert(cfg.CameraHideCheckRadius==140)
        cfg=makeConfig();cfg.GetName=function()return "Default__NPCFlowConfig" end
        _SP.NPCFlowManager.NPCFlowConfig=cfg;run(70)
        assert(cam.solid and walker.mesh.DitherByCameraOption==2)
        assert(cfg.CameraHideCheckRadius==140 and cfg.CollisionFadeRatio==0.25)
\x20\x20\x20\x20""",
    'world and controller handoff': """
        run(10);solid()
        local a,b=cam,cfg;cam,cfg=makeCamera(),makeConfig()
        _SP.CameraSystem=cam;_SP.NPCFlowManager.NPCFlowConfig=cfg;world={}
        run(1);solid()
        assert(not a.solid and b.CameraHideCheckRadius==140 and b.CollisionFadeRatio==0.25)
        pc.gone=true;run(1);clear()
\x20\x20\x20\x20""",
    'missing NPC facilities leave core camera alone': """
        _SP.NPCFlowManager=nil;UE.EDitherByCameraOption=nil;run(180)
        assert(cam.solid and cfg.CameraHideCheckRadius==140 and walker.mesh.writes==0)
        pauseGame();clear()
\x20\x20\x20\x20""",
    'foreign edits and new mesh owner': """
        run(10);solid();cfg.CollisionFadeRatio=0.7;walker.mesh.other=other
        pauseGame();assert(not cam.solid and cfg.CollisionFadeRatio==0.7 and walker.mesh.writes==1)
        assert(cfg.CameraHideCheckRadius==140)
\x20\x20\x20\x20""",
    'walking away, changes elsewhere, limited actor types': """
        other.location=15;other.player=true;run(15);solid();assert(other.mesh.writes==0)
        walker.location=600;run(18);assert(walker.mesh.DitherByCameraOption==0)
        walker.location=12;run(110);assert(walker.mesh.DitherByCameraOption==2)
        walker.mesh.DitherByCameraOption=1;run(160);pauseGame();assert(walker.mesh.DitherByCameraOption==1)
        assert(other.mesh.writes==0 and scenery.mesh.writes==0)
\x20\x20\x20\x20""",
    'oversized population and lookup errors': """
        for i=1,513 do actors[i]=walker end
        run(60);solid();assert(walker.mesh.writes==0)
        lookupError=true;run(90);solid();pauseGame();clear()
\x20\x20\x20\x20""",
    'busy street, steady refresh, no per-frame reporting': """
        actors={};for i=1,512 do actors[i]=makeActor(i) end
        checkInterval=true;run(600);solid()
        assert(peak<=50 and lookups<=20 and reports<=4 and requests<=40)
        local count=0
        for _,actor in ipairs(actors) do
            if actor.mesh.DitherByCameraOption==2 then count=count+1 end
            assert(actor.mesh.writes<=1)
        end
        assert(count==8);pauseGame();clear()
        for _,actor in ipairs(actors) do assert(actor.mesh.DitherByCameraOption==0) end
\x20\x20\x20\x20""",
    'missing status output and interrupted camera': """
        noSave=true; run(2);solid();assert(not files[log] and not files[pref])
        pauseGame();clear();noSave=false
        cam.interrupt=true;resumeGame();clear();assert(files[log]:find("paused after error"))
        local n=requests;run(180);assert(requests==n)
\x20\x20\x20\x20""",
    'explicit shutdown preserves the original lifecycle': """
        run(45);solid();assert(mod.OnUnInitialize(obj,17)==29 and ended==17)
        clear();assert(walker.mesh.DitherByCameraOption==0)
\x20\x20\x20\x20""",
}

angles.CASES = {
    'standard angles recover after ordinary combat and steep downward combat': """
        fight(35);run(60);clear()
        state=1;shoulder(1);run(1);solid();cam.solid=false;run(1);solid()
        run(45);fight(-60);run(35);protected()
        state=1;shoulder(1);run(45);solid();stop()
        has("exploration returns=2");has("return requests=6")
\x20\x20\x20\x20""",
    'Preview 1 observed limits and real mounted classification': """
        tilt=300;run(65);tilt=35;run(55);solid()
        ride();tilt=-60;run(62);tilt=35;run(55);solid()
        stop()
        local result="view=-60.0 to 35.0 control=-60.0 to 35.0 held down=-60.0 up=35.0"
        has("foot "..result);has("mount "..result)
\x20\x20\x20\x20""",
    'full range on foot and mount with separate control and view': """
        tilt=-89.9;run(70);tilt=89.9;run(60)
        ride();control=35;tilt=89.9;run(60);tilt=270.1;control=300;run(62)
        solid();stop()
        has("foot view=-89.9 to 89.9 control=-89.9 to 89.9 held down=-89.9 up=89.9")
        has("mount view=-89.9 to 89.9 control=-60.0 to 35.0 held down=-89.9 up=89.9")
\x20\x20\x20\x20""",
    'single-frame spike is not a sustained tilt': """
        tilt=35;run(60);tilt=89.9;run(7);tilt=35;run(55);stop()
        has("foot view=35.0 to 89.9");has("held down=? up=35.0")
\x20\x20\x20\x20""",
    'ignore cutscenes, menus, special lenses, camera mode, aiming and remote views': """
        tilt=18;run(50);tilt=89.9;state=2;run(60);clear()
        state=1;observe=true;run(60);observe=false
        pc.bCinematicMode=true;run(60);pc.bCinematicMode=false
        pc.bShowMouseCursor=true;run(60);pc.bShowMouseCursor=false
        remote=true;run(60);remote=false
        fov=50;run(60);fov=90;aiming=true;run(60);aiming=false
        target=makeActor(1);run(60);target=pc.Pawn;tilt=16;run(60)
        solid();stop();has("foot view=16.0 to 18.0")
\x20\x20\x20\x20""",
    'steady frame rate, no keyboard or saved preferences, bounded logging': """
        keys.F9=true;keys.F6=true;keys.F7=true;keys.F8=true
        files[pref]="0";tilt=12;run(1200)
        assert(saves<=3 and files[pref]=="0" and not files["DragoHorse_CensorAngles.txt"])
        solid();stop();has("up=12.0")
\x20\x20\x20\x20""",
    'unavailable camera or output cannot disable fading or navigation': """
        badOutput=true;pc.PlayerCameraManager=nil;run(140);solid()
        pc.PlayerCameraManager=manager;badOutput=false;run(145)
        solid();stop();has("foot view=0.0 to 0.0")
\x20\x20\x20\x20""",
    'invalid angle samples and no changes to the game camera': """
        manager.ViewPitchMax=89.9;manager.ViewPitchMin=-89.9
        tilt=0/0;run(50);tilt=130;run(45);tilt=5;run(125);solid()
        assert(manager.ViewPitchMax==89.9 and manager.ViewPitchMin==-89.9)
        stop();has("foot view=5.0 to 5.0")
\x20\x20\x20\x20""",
    'shutdown after a switch cannot combine two short holds': """
        tilt=85;run(33);ride();run(32);stop()
        has("foot view=85.0 to 85.0 control=85.0 to 85.0 held down=? up=?")
        has("mount view=85.0 to 85.0 control=85.0 to 85.0 held down=? up=?")
\x20\x20\x20\x20""",
    'combat at either extreme, no crowd work and clean return to exploration': """
        run(120);solid();local n=lookups
        fight(89.9);run(1);clear();run(125);protected()
        assert(files[log]:find("camera=combat solid requested",1,true))
        tilt=270.1;run(1);clear();run(130);protected()
        assert(lookups==n)
        tilt=0;run(1);clear();state=1;run(1);solid();stop()
        has("combat view=-89.9 to 89.9 control=-89.9 to 89.9 held down=-89.9 up=89.9")
        has("combat starts=2");has("fade gate=exploration")
\x20\x20\x20\x20""",
    'Ultimate lens cut, transient return to 80 and delayed recovery': """
        fight(-87);run(70);protected()
        fov=54.4;run(1);clear()
        fov=80;run(3);clear();fov=54.5;run(1);clear()
        fov=80;control=-87;tilt=5;run(50);clear()
        tilt=-87;run(2);clear();run(55);protected()
        stop();has("last combat exit=special lens");has("combat starts=2")
        has("last blocked tilt=view diverged control=-87.0 view=5.0 fov=80.0")
\x20\x20\x20\x20""",
    'cinematic, dialogue, cursor, observe, aim and local ownership': """
        fight(86);run(20);protected()
        pc.bCinematicMode=true;run(1);clear();pc.bCinematicMode=false;run(20);protected()
        state=9;run(1);clear();run(30);clear();state=2;run(20);protected()
        pc.bShowMouseCursor=true;run(1);clear();pc.bShowMouseCursor=false;run(20);protected()
        observe=true;run(1);clear();observe=false;run(20);protected()
        aiming=true;run(1);clear();aiming=false;run(20);protected()
        remote=true;run(1);clear();remote=false;run(20);protected()
        pc.IsLocalController=nil;run(1);clear();stop()
\x20\x20\x20\x20""",
    'unknown or missing fight enum and unreadable pitch fail closed': """
        fight(84);UE.EWorldState.EWS_Fight=nil;run(35);clear()
        UE.EWorldState.EWS_Fight=22;run(35);clear()
        state=22;control=0/0;run(35);clear();control=180;run(35);clear()
        control=84;tilt=0/0;run(35);clear()
        tilt=84;run(25);protected()
        pc.GetControlRotation=function()error("no rotation")end;run(1);clear()
        state=1;run(2);solid();stop()
\x20\x20\x20\x20""",
    'view ownership, skill camera, swap during Ultimate, transition straight out': """
        fight(72);run(15);protected()
        local proxy=target
        target=makeActor(4);target.label="SkillCamera";run(1);clear();run(20);clear()
        target=proxy;run(2);clear();run(15);protected()
        pc.Pawn=makePawn(85);run(1);clear();run(15);protected()
        target=pc.Pawn;run(1);clear();run(15);protected()
        pc.Pawn=makePawn(85);run(20);clear()
        target=pc.Pawn;run(15);protected()
        fov=54;pc.Pawn=makePawn(85);target=proxy;run(25);clear()
        state=1;fov=90;tilt=10;run(1);solid();stop()
\x20\x20\x20\x20""",
    'held high angle with a compressed boom, aim preset, missing optional rig': """
        fight(89);manager.GetCameraLocation=function()return pos(15)end
        run(25);protected()
        local bone=cam.CoreModule.OriginCameraBoneInfo
        bone.SocketOffset={Y=75,Z=-10};run(1);clear();run(15);clear()
        bone.SocketOffset={Y=0,Z=0};run(15);clear()
        cam.CoreModule=nil;pc.Pawn.IsAiming=nil;run(15);protected()
        control=-89;run(1);clear();run(20);clear()
        control=89;run(20);protected();stop()
\x20\x20\x20\x20""",
    'ordinary combat stays native, hysteresis prevents repeated toggles': """
        fight(12);run(160);clear();assert(requests==0 and lookups==0)
        tilt=35;run(15);clear();tilt=36;run(15);protected()
        for i=1,25 do tilt=33+i%5;run(1);protected() end
        tilt=27;run(1);clear();tilt=34;run(35);clear()
        stop();has("combat starts=1");has("last combat exit=ordinary tilt")
\x20\x20\x20\x20""",
    'timing discontinuity, invalid target and failed camera request': """
        fight(-73);run(15);protected()
        mod.OnCoreTick(obj,0.3);clear();run(15);protected()
        target.gone=true;run(1);clear();target.gone=false;run(15);protected()
        pc.PlayerCameraManager=nil;run(1);clear();pc.PlayerCameraManager=manager
        cam.interrupt=true;run(25);clear();assert(files[log]:find("paused after error"))
        stop()
\x20\x20\x20\x20""",
    'blocked combat view remains diagnosable after exploration and shutdown': """
        fight(89);fov=54.4;run(1);clear();state=1;tilt=20;fov=90;run(10);solid()
        stop();has("last blocked tilt=special lens control=89.0 view=? fov=54.4")
        has("combat starts=0")
\x20\x20\x20\x20""",
    'mount before and after combat restores its own crowd settings': """
        cfg.HorseCollisionFadeRadius=195
        local rider=pc.Pawn;ride();local mount=pc.Pawn
        run(30);solid();assert(cfg.HorseCollisionFadeRadius==1)
        pc.Pawn=rider;rider.parent=nil;fight(89);run(20);protected()
        assert(cfg.HorseCollisionFadeRadius==195)
        state=1;pc.Pawn=mount;rider.parent=mount;run(1);solid()
        assert(cfg.HorseCollisionFadeRadius==1);stop();assert(cfg.HorseCollisionFadeRadius==195)
\x20\x20\x20\x20""",
    'at 30 to 240 fps, bounded fade writes and no crowd queries or repeated reports': """
        fight(-74)
        for _,fps in ipairs({30,60,120,144,240}) do
            tilt=0;run(1);clear();tilt=-74
            local start=requests
            for i=1,fps*5 do mod.OnCoreTick(obj,1/fps) end
            protected();assert(requests-start<=20 and lookups==0)
        end
        stop();has("combat starts=5");assert(saves<=14 and reports<=14)
\x20\x20\x20\x20""",
    'direct exit refreshes immediately even with time left on the combat timer': """
        fight(89);run(12);protected()
        local n=requests
        cam.solid=false;state=1;shoulder(1);run(1);solid();assert(requests==n+1)
        cam.solid=false;run(1);solid();assert(requests==n+2)
        run(30);solid();assert(requests==n+6)
        stop();has("exploration returns=1");has("return requests=6")
        has("last return from=protected")
\x20\x20\x20\x20""",
    'simulated Ultimate exit through an unknown world and late camera reset': """
        fight(89);run(20);protected()
        fov=54.4;run(1);clear();local n=requests
        control=71.2;fov=70;run(110);clear()
        state=9;shoulder(1);tilt=71.2;run(210);clear();assert(requests==n)
        state=1;run(1);solid();cam.solid=false;run(1);solid()
        run(30);solid();stop()
        has("last return from=other world state");has("return requests=6")
        has("matched pullbacks=0")
\x20\x20\x20\x20""",
    'continuous player tilt survives fight-to-shoulder blend with no off pulse': """
        fight(-88);run(14);protected()
        local writes=cam.SetIgnoreDither
        function cam:SetIgnoreDither(flag,reason)
            assert(flag,"unexpected release");return writes(self,flag,reason)
        end
        for i=1,24 do shoulder(i/24);run(1);protected() end
        assert(lookups==0)
        state=1;run(1);solid();cam.SetIgnoreDither=writes;stop()
        has("matched pullbacks=1");has("last return from=pullback");has("combat starts=1")
\x20\x20\x20\x20""",
    'a special lens or an unconfirmed camera cannot rearm on a shoulder pose': """
        fight(80);shoulder(1);run(15);clear()
        shoulder(0);run(12);protected();fov=54.5;run(1);clear()
        shoulder(1);run(10);clear();state=1;run(1);solid();stop()
        has("matched pullbacks=0")
\x20\x20\x20\x20""",
    'a held shoulder pose expires and cannot renew its own timer': """
        fight(86);run(18);protected()
        shoulder(0.7);run(20);protected();run(20);clear();run(120);clear()
        state=1;run(1);solid();stop();has("matched pullbacks=1")
\x20\x20\x20\x20""",
    'skill widening, aim, owner change and missing geometry reject pullback': """
        fight(87);run(20);protected();fov=86;run(1);clear()
        fight(87);run(20);protected();shoulder(0.6)
        function pc:IsLookInputIgnored() return true end
        run(1);clear();pc.IsLookInputIgnored=nil
        fight(87);run(20);protected();shoulder(0.6);aiming=true;run(1);clear()
        aiming=false;fight(87);run(20);protected()
        shoulder(0.6);pc.Pawn=makePawn(85);run(1);clear()
        fight(87);run(20);protected();shoulder(0.6);cam.CoreModule=nil;run(1);clear()
        fight(87);run(20);protected();shoulder(0.6);tilt=55;control=87;run(1);clear()
        stop();has("matched pullbacks=0")
\x20\x20\x20\x20""",
    'handoff waits for scripted actor, look lock and close-up even in normal state': """
        fight(74);run(20);protected()
        local proxy=target
        state=1;target=makeActor(1);target.label="DialogueCamera"
        run(1);clear();local n=requests;run(25);clear()
        target=proxy;function pc:IsLookInputIgnored() return true end
        run(25);clear();pc.IsLookInputIgnored=nil
        fov=54.4;run(15);clear();assert(requests==n)
        fov=60;run(1);solid();stop();has("last return from=return camera busy")
\x20\x20\x20\x20""",
    'cinematic and other game camera gates override every recovery pulse': """
        fight(-79);run(15);state=1;run(1);solid()
        pc.bCinematicMode=true;run(1);clear();local n=requests;run(10);clear()
        pc.bCinematicMode=false;pc.bShowMouseCursor=true;run(5);clear()
        pc.bShowMouseCursor=false;observe=true;run(10);clear()
        observe=false;state=9;run(60);clear();assert(requests==n)
        state=1;run(1);solid();stop();has("return requests=1")
\x20\x20\x20\x20""",
    'long scene and changed pawn do not inherit an extra burst': """
        fight(70);run(20);state=9;run(380);clear()
        state=1;run(1);solid();local n=requests;run(8);assert(requests==n)
        fight(72);run(20);state=1;pc.Pawn=makePawn(85);run(1);solid()
        n=requests;run(8);assert(requests==n)
        stop();has("exploration returns=0")
\x20\x20\x20\x20""",
    'separate exits at 30 to 240 fps refresh at most six times and resume normal cadence': """
        for _,fps in ipairs({30,60,120,144,240}) do
            fight(83);run(16);protected()
            local n=requests;state=1;shoulder(1)
            for i=1,math.floor(fps*0.55) do
                if i==2 then cam.solid=false end
                mod.OnCoreTick(obj,1/fps);solid()
            end
            assert(requests-n==6)
            n=requests;for i=1,2*fps do mod.OnCoreTick(obj,1/fps) end
            assert(requests-n>=7 and requests-n<=8)
        end
        stop();has("exploration returns=5");has("return requests=6")
\x20\x20\x20\x20""",
    'failed refresh releases the same camera and still shuts down navigation': """
        fight(70);run(16);protected();state=1;run(1);solid()
        cam.interrupt=true;run(1);clear();assert(files[log]:find("paused after error"))
        local n=requests;run(45);clear();assert(requests==n);stop()
\x20\x20\x20\x20""",
}

angles.ENGINE = """
local persist=_SP.LoadManager.SaveStringToFile
saves=0
function _SP.LoadManager:SaveStringToFile(path,text,dir)
    if path=="DragoHorse_AnglesStatus.txt" then
        assert(dir==1)
        if badOutput then error("disk not available") end
        report=text
        saves=saves+1
        return true
    end
    return persist(self,path,text,dir)
end
local function alive(o) return not o.gone end
manager=pc.PlayerCameraManager
manager.IsValid=alive
function manager:GetFOVAngle() return fov or 90 end
function manager:GetCameraRotation() return {Pitch=tilt or 0} end
function pc:GetControlRotation() return {Pitch=control or tilt or 0} end
target=makeActor(0);target.label="SPCameraManagerProxyActor"
function pc:GetViewTarget() return target end
function pc.Pawn:IsAiming() return aiming end
aiming=false
function fight(p)
    state=UE.EWorldState.EWS_Fight
    fov=80;tilt=p;control=nil
    cam.CoreModule={OriginCameraBoneInfo={SpringArmLength=420,SocketOffset={Y=0,Z=40}}}
end
function protected()
    assert(cam.solid and cfg.CameraHideCheckRadius==140 and cfg.CollisionFadeRatio==0.25,files[log])
    assert(walker.mesh.DitherByCameraOption==0)
end
function shoulder(fraction)
    local bone=cam.CoreModule.OriginCameraBoneInfo
    bone.SocketOffset={Y=70*fraction,Z=40-75*fraction}
    bone.SpringArmLength=420-200*fraction
    fov=80+10*fraction
end
function has(s) assert(report and report:find(s,1,true),report) end
function stop()
    assert(mod.OnUnInitialize(obj,17)==29 and ended==17)
    assert(not cam.solid)
end
function ride()
    local rider=pc.Pawn
    pc.Pawn=makePawn(99);pc.Pawn.label="SPCharacter"
    rider.parent=pc.Pawn;rider.label="SPCharacter"
    function pc.Pawn:GetAttachedActors() return array({rider}) end
end
"""

photo.observe.CASES = {
    'matching local lens on foot from a fresh start': """
        observe=true;fov=60;tilt=89.9;run(1);protected()
        run(130);assert(lookups==0);stop()
        has("Censor Remover Aurora 0.3.2")
        has("observe foot view=89.9 to 89.9");has("foot view=? to ?")
        has("last observe=requested profile=foot fov=60.0");has("observe starts=1")
        assert(files[log]:find("camera=observe solid requested",1,true))
\x20\x20\x20\x20""",
    'enter and exit without an off pulse, release NPC changes then resume': """
        tilt=15;run(140);solid();local n=lookups
        local writer=cam.SetIgnoreDither
        function cam:SetIgnoreDither(on,r) assert(on);return writer(self,on,r) end
        observe=true;fov=60;tilt=-89.9;run(1);protected();run(125);protected()
        assert(lookups==n);cam.solid=false
        observe=false;tilt=15;fov=90;run(1);solid();run(120)
        assert(lookups>n);cam.SetIgnoreDither=writer;stop()
        has("foot view=15.0 to 15.0");has("observe foot view=-89.9 to -89.9")
        has("last observe=requested profile=foot fov=60.0")
\x20\x20\x20\x20""",
    'mounted Observe uses attached rider, independent samples and cleanup': """
        run(45);ride();run(80);solid()
        observe=true;fov=65;tilt=89.9;run(70);tilt=-89.9;run(70);protected()
        observe=false;fov=90;tilt=0;run(60);solid();stop()
        has("observe mount view=-89.9 to 89.9");has("mount view=0.0 to 0.0")
        has("last observe=requested profile=mount fov=65.0")
\x20\x20\x20\x20""",
    'Observe never carries a stale pawn target or camera': """
        observe=true;fov=60;target=pc.Pawn;run(4);protected()
        pc.Pawn=makePawn(87);run(1);clear();target=pc.Pawn;run(1);protected()
        local old=cam;cam=makeCamera();_SP.CameraSystem=cam;run(1)
        assert(not old.solid);protected();stop();has("last observe block=other view")
\x20\x20\x20\x20""",
    'reject cursor, cinematic mode, dialogue and combat even at the Observe lens': """
        observe=true;fov=60;run(5);protected()
        pc.bShowMouseCursor=true;run(1);clear();pc.bShowMouseCursor=false;run(1);protected()
        pc.bCinematicMode=true;run(1);clear();pc.bCinematicMode=false
        state=9;run(60);clear();fight(88);run(60);clear()
        state=1;fov=60;run(2);protected();stop();has("last observe block=world state")
\x20\x20\x20\x20""",
    'reject dialogue camera, aim and ignored player input': """
        observe=true;fov=65;run(1);protected();local proxy=target
        target=makeActor(8);target.label="DialogueCamera";run(30);clear()
        target=proxy;aiming=true;run(1);clear();aiming=false;run(1);protected()
        function pc:IsLookInputIgnored() return true end
        run(2);clear();function pc:IsLookInputIgnored() return false end
        run(1);protected();stop();has("last observe block=look locked")
\x20\x20\x20\x20""",
    'Ultimate, special lens, broken lens and unknown manager': """
        observe=true;fov=60;run(1);protected()
        fov=54.4;run(1);clear();fov=115;run(5);clear()
        fov=0/0;run(1);clear();fov=60;pc.PlayerCameraManager=nil;run(1);clear()
        pc.PlayerCameraManager=manager;manager.gone=true;run(1);clear()
        manager.gone=false;run(1);protected();stop();has("last observe block=no view")
\x20\x20\x20\x20""",
    'reject remote controller, unknown state and unverified owner': """
        observe=true;remote=true;run(2);clear()
        remote=false;state=nil;run(10);clear();state=1;run(1);protected()
        pc.IsLocalController=nil;run(1);clear();stop();has("last observe block=owner")
\x20\x20\x20\x20""",
    'transition from Ultimate only reopens after normal gameplay resumes': """
        fight(89);run(30);protected();fov=54.4;run(1);clear()
        observe=true;state=1;fov=60;run(20);clear();run(15);protected()
        observe=false;fov=90;run(1);solid();stop();has("last observe block=battle return")
\x20\x20\x20\x20""",
    'errors from optional camera methods never permanently disable exploration': """
        observe=true;fov=60;run(4);protected()
        function pc:GetViewTarget() error("transition") end
        run(1);clear();observe=false;run(3);solid();stop()
\x20\x20\x20\x20""",
    'timing gap and failed output tolerate re-entry, shutdown restores the camera': """
        observe=true;badOutput=true;fov=60;run(12);protected()
        mod.OnCoreTick(obj,0.5);clear();run(1);protected()
        badOutput=false;run(120);stop();has("last observe block=timing gap")
\x20\x20\x20\x20""",
    'bounded refresh cadence and no pedestrian polling or control writes': """
        observe=true;fov=60;tilt=80;run(600);protected()
        assert(requests>=36 and requests<=41 and lookups==0 and saves<=3)
        assert(fov==60 and tilt==80 and target.label=="SPCameraManagerProxyActor")
        cam.solid=false;run(17);protected();stop()
\x20\x20\x20\x20""",
    'interrupted camera request restores and stops rather than retrying endlessly': """
        run(40);solid();cam.interrupt=true;observe=true;run(1);clear()
        assert(files[log]:find("paused after error",1,true))
        local n=requests;run(90);clear();assert(requests==n);stop();has("observe starts=0")
\x20\x20\x20\x20""",
}

photo.CASES = {
    'cursor hidden during lens travel, then Esc and a second ordinary photo start': """
        counter(true);run(75);unheld()
        pc.bShowMouseCursor=false;approach(550);run(150);covered()
        status("frozen check=active");status("frozen starts=1")
        pc.bShowMouseCursor=true;run(15);covered()
        pc.bShowMouseCursor=false;leave();run(135);solid()
        enter();run(30);approach(535);run(150);covered()
        status("photo signal=detached movement");status("photo starts=2")
        status("frozen starts=1");leave();stop();unheld()
\x20\x20\x20\x20""",
    'previous walking cannot arm another UI after returning to idle gameplay': """
        counter(true);run(120);approach(535);run(145);covered()
        pc.bShowMouseCursor=false;leave();counter(false)
        run(120);approach(540);run(140);unheld()
        status("frozen starts=1");status("frozen check=no freeze evidence");stop()
\x20\x20\x20\x20""",
    'new frozen view keeps the original query budget even with a crowded room': """
        counter(true)
        -- Put the subject first in distance order. Only eight can be held.
        for i=1,380 do actors[#actors+1]=makeActor(570+i,"ASceneNPCActor") end
        run(125);unheld();checkInterval=true;peak=0;local calls=lookups
        approach(565);run(235);covered()
        assert(peak<=48 and lookups-calls<=11)
        local count=0
        for _,actor in ipairs(actors) do
            if actor.mesh.DitherByCameraOption==2 then count=count+1 end
        end
        assert(count<=8);stop();unheld()
\x20\x20\x20\x20""",
    'walking start at the restaurant, nearby worker, second frozen NPC and return': """
        local diner=makeActor(1540,"ASceneNPCActor")
        actors={subject,diner,scenery}
        counter(true);run(150);unheld()
        local calls=lookups
        run(240);unheld();assert(calls==lookups)
        checkInterval=true;approach(535);run(150);covered()
        status("photo gap=none");status("photo signal=walking freeze")
        status("frozen check=active");status("frozen starts=1");has("state=photo")
        approach(1530);run(150);assert(cam.solid and diner.mesh.DitherByCameraOption==2)
        assert(subject.mesh.DitherByCameraOption==0 and scenery.mesh.writes==0)
        checkInterval=false;pc.bShowMouseCursor=false;leave()
        assert(diner.mesh.DitherByCameraOption==0);run(135);has("state=foot")
        pc.bShowMouseCursor=true;run(135);solid();status("cursor check=retained")
        stop();unheld()
\x20\x20\x20\x20""",
    'paused lens with no recent walking sample and explicit pause ends': """
        counter(false)
        paused=true
        function UE.UGameplayStatics.IsGamePaused(w) assert(w==world);return paused end
        run(100);unheld();approach(560);run(150);covered()
        status("photo signal=paused lens");paused=false;run(6);unheld()
        run(135);status("frozen starts=1");stop()
\x20\x20\x20\x20""",
    'paused scene with zero or tiny game delta uses only the UI callback clock': """
        for _,dt in ipairs({0,0.00001}) do
            counter(false)
            function UE.UGameplayStatics.GetRealTimeSeconds(w) assert(w==world);return now end
            for i=1,230 do
                if i>=61 and i<=120 then eye=eye+12 end
                now=now+1/60;mod.OnCoreTick(obj,dt)
            end
            covered();status("photo signal=paused lens");has("fade gate=photo")
            pc.bShowMouseCursor=false;leave();run(150);solid()
        end
        stop();unheld();status("frozen starts=2")
\x20\x20\x20\x20""",
    'dilated camera and absent real clock retain NPC coverage': """
        counter(false)
        function UE.UGameplayStatics.GetGlobalTimeDilation(w) return 0.001 end
        run(75);unheld();approach(525);run(150);covered()
        for i=1,300 do mod.OnCoreTick(obj,0) end
        covered();status("photo signal=paused lens")
        stop();unheld()
\x20\x20\x20\x20""",
    'new photo session works when screen or flag confirms a retained pawn': """
        counter(false);local panel=widget("UMG_PhotoMain_PC_C")
        eye=550;run(150);covered();status("photo signal=retained photo screen")
        panel.hidden=true;run(1);unheld()
        pc.bShowMouseCursor=false;leave();counter(false)
        cam.bPhotoCameraActive=true;eye=560;run(150);covered()
        status("photo signal=retained camera flag");cam.bPhotoCameraActive=false
        run(1);unheld();stop();status("frozen starts=2")
\x20\x20\x20\x20""",
    'walking into a map, inventory or gallery cannot borrow frozen detection': """
        for _,id in ipairs({"UMG_WorldMap_PC_C","UMG_Map_C","UMG_Inventory_C","UMG_PhotoGallery_C"}) do
            counter(true);widget(id)
            function UE.UGameplayStatics.IsGamePaused() return true end
            run(90);approach(555);run(150);unheld()
            status("frozen starts=0");status("frozen check=other panel")
            pc.bShowMouseCursor=false;leave()
        end
        stop()
\x20\x20\x20\x20""",
    'unconfirmed UI cannot use a cut, FOV zoom, ordinary camera travel or a moving body': """
        counter(false);run(100);approach(540);run(150);unheld()
        pc.bShowMouseCursor=false;leave()
        counter(true);run(100);eye=550;run(60)
        for i=1,50 do fov=90-i;run(1) end
        run(150);unheld()
        for i=1,90 do localGuy.location=localGuy.location+4;eye=eye-3;run(1) end
        run(150);unheld();stop();status("photo starts=0")
\x20\x20\x20\x20""",
    'pending frozen UI probes are bounded, inactive flags and Alt-Tab cannot admit them': """
        counter(true);widget("UMG_Menu_C");local calls=lookups
        run(1200);assert(scans<=2 and lookups==calls);unheld()
        cam.bPhotoCameraActive=false;approach(555);run(125);unheld()
        cam.bPhotoCameraActive=nil;state=1;run(140);unheld()
        stop();status("photo starts=0")
\x20\x20\x20\x20""",
    'frozen photo exits on dialogue, aiming, Observe, cutscenes, owner or scene changes': """
        for _,key in ipairs({"dialogue","cinematic","aim","observe","controller","manager",
            "target","player","world","far","timing","combat","movement","flag"}) do
            counter(true);run(70);approach(550);run(12);covered()
            local before=world
            if key=="dialogue" then cam.bDialogueCameraActive=true
            elseif key=="cinematic" then pc.bCinematicMode=true
            elseif key=="aim" then aiming=true
            elseif key=="observe" then observe=true
            elseif key=="controller" then remote=true
            elseif key=="manager" then manager.gone=true
            elseif key=="target" then target.label="DialogueCamera"
            elseif key=="player" then pc.Pawn=makePawn(99)
            elseif key=="world" then world={}
            elseif key=="far" then eye=9000
            elseif key=="combat" then state=2
            elseif key=="movement" then localGuy.location=localGuy.location+20
            elseif key=="flag" then cam.bPhotoCameraActive=false end
            if key=="timing" then mod.OnCoreTick(obj,0.55) else run(key=="movement" and 6 or 1) end
            unheld()
            cam.bDialogueCameraActive=false;pc.bCinematicMode=false;aiming=false;observe=false
            remote=false;manager.gone=false;target.label="SPCameraManagerProxyActor";world=before
            localGuy.location=12;cam.bPhotoCameraActive=nil;pc.bShowMouseCursor=false;leave()
        end
        stop();status("frozen starts=14")
\x20\x20\x20\x20""",
    'Preview 3 timeout replay, nine frames in the UI before the pawn detaches': """
        closeView();local check=continuous()
        pc.bShowMouseCursor=true;state=3
        for i=1,9 do run(1);check() end
        enter()
        for i=1,36 do eye=175-i*2;run(1);check() end
        covered();run(135);check()
        status("photo starts=1");status("photo handoffs=1")
        status("last photo wait=retained UI 150ms lens 133ms")
        pc.bShowMouseCursor=false;leave();stop();unheld()
\x20\x20\x20\x20""",
    'delayed lens after delayed UI has its own budget on foot and mounted': """
        local count=0
        for _,mounted in ipairs({false,true}) do
            closeView(mounted)
            for _,rate in ipairs({15,30,60,120,144,240}) do
                local check=continuous()
                local calls,looked,written=requests,lookups,subject.mesh.writes
                local function tick()
                    now=now+1/rate
                    mod.OnCoreTick(obj,1/rate)
                    check()
                end
                pc.bShowMouseCursor=true;state=3
                for i=1,math.floor(rate*0.45) do tick() end
                enter()
                for i=1,math.floor(rate*0.37) do tick() end
                assert(requests==calls and lookups==looked and subject.mesh.writes==written)
                if mounted then fov=83 else eye=135 end
                tick();covered()
                count=count+1
                pc.bShowMouseCursor=false;leave();eye=175;fov=90;run(245);solid()
            end
        end
        stop();unheld();assert(count==12);status("photo handoffs=12")
\x20\x20\x20\x20""",
    'slow pullback after detachment alone, no UI lead-in': """
        closeView();local check=continuous()
        enter();run(21);check();eye=130;run(1);check();covered()
        stop();unheld();status("last photo wait=retained UI 0ms lens 350ms")
\x20\x20\x20\x20""",
    'dialogue or a cinematic cancels in either extended interval': """
        for _,phase in ipairs({"UI","lens"}) do
            for _,interrupt in ipairs({"dialogue","cinematic","combat","observe","focus"}) do
                closeView();pc.bShowMouseCursor=true;state=3
                run(20);solid()
                if phase=="lens" then enter();run(21);solid() end
                if interrupt=="dialogue" then cam.bDialogueCameraActive=true
                elseif interrupt=="cinematic" then pc.bCinematicMode=true
                elseif interrupt=="combat" then state=2
                elseif interrupt=="observe" then observe=true
                else state=4 end
                eye=120;run(1);unheld();run(5);unheld()
                cam.bDialogueCameraActive=false;pc.bCinematicMode=false
                observe=false;pc.bShowMouseCursor=false;leave()
            end
        end
        stop();status("photo starts=0");status("last photo wait=cancelled")
\x20\x20\x20\x20""",
    'normal cursor return cancels UI wait and retains background gameplay': """
        closeView();local check=continuous()
        pc.bShowMouseCursor=true;state=3;run(18);check()
        state=1;run(140);check();solid()
        status("last photo wait=cancelled");status("cursor check=retained")
        pc.bShowMouseCursor=false;run(5);check()
        enter();run(4);eye=123;run(145);check();covered()
        status("photo handoffs=1");status("last photo wait=retained UI 0ms")
        stop();unheld()
\x20\x20\x20\x20""",
    'an invalid owner or explicit rejection stops the extended wait immediately': """
        for _,why in ipairs({"manager","controller","inactive","timing","foreign target"}) do
            closeView();pc.bShowMouseCursor=true;state=3;run(20);solid()
            local label=target.label
            if why=="manager" then manager.gone=true
            elseif why=="controller" then remote=true
            elseif why=="inactive" then cam.bPhotoCameraActive=false
            elseif why=="foreign target" then target.label="DialogueCamera" end
            if why=="timing" then mod.OnCoreTick(obj,0.5) else run(1) end
            unheld();manager.gone=false;remote=false;cam.bPhotoCameraActive=nil
            target.label=label;pc.bShowMouseCursor=false;leave()
        end
        stop();status("photo starts=0");status("photo handoffs=0")
\x20\x20\x20\x20""",
    'settling and waiting for movement share a fixed deadline after detachment': """
        closeView();state=3;pc.bShowMouseCursor=true;run(24)
        enter();run(25);solid();run(5);unheld()
        eye=110;run(150);covered()
        status("photo handoffs=0");status("photo handoff=fresh")
        status("last photo wait=expired UI 400ms lens ")
        stop();unheld()
\x20\x20\x20\x20""",
    'two hands-off auto zooms from a close NPC, no camera or mesh release': """
        closeView()
        for i=1,2 do
            local check=continuous()
            enter()
            for frame=1,36 do
                eye=175-frame*2;run(1);check()
            end
            covered();run(135);check()
            status("photo starts="..i);status("photo handoffs="..i)
            status("photo handoff=retained");status("photo signal=detached movement")
            leave();eye=175;run(245);solid()
            assert(subject.mesh.DitherByCameraOption==2)
        end
        stop();unheld()
\x20\x20\x20\x20""",
    'cursor before detachment and mounted zoom preserve coverage and release contact': """
        closeView(true)
        local check=continuous()
        pc.bShowMouseCursor=true;state=3
        for i=1,4 do run(1);check() end
        enter()
        for i=1,28 do fov=90-i;run(1);check() end
        covered();assert(cfg.HorseCollisionFadeRadius==240)
        run(135);status("photo handoff=retained");status("photo signal=detached zoom")
        pc.bShowMouseCursor=false;leave();run(140);status("view=mount")
        stop();unheld();assert(cfg.HorseCollisionFadeRadius==240)
\x20\x20\x20\x20""",
    'live handoff at different tick rates keeps the query cadence': """
        for _,rate in ipairs({15,30,60,120,144,240}) do
            closeView()
            local check=continuous()
            enter();checkInterval=true
            for i=1,rate do
                now=now+1/rate;eye=175-110*i/rate
                mod.OnCoreTick(obj,1/rate);check()
            end
            covered();checkInterval=false;leave()
        end
        stop();status("photo handoffs=6");unheld()
\x20\x20\x20\x20""",
    'same camera with explicit confirmation never cycles mesh ownership': """
        closeView();local check=continuous()
        function cam:GetPhotoDummyCameraProxy() return photoProxy end
        enter();run(1);covered();check()
        run(135);status("photo handoff=direct");status("photo handoffs=0")
        stop();unheld()
\x20\x20\x20\x20""",
    'inactive flag and normal map with no movement cannot start photo mode': """
        closeView();state=3;pc.bShowMouseCursor=true
        local calls,looked,written=requests,lookups,subject.mesh.writes
        run(29);solid();assert(requests==calls and lookups==looked and subject.mesh.writes==written)
        run(4);unheld();run(135);status("photo starts=0")
        status("last photo wait=expired UI ");status("ms lens 0ms")
        state=1;pc.bShowMouseCursor=false;run(245);solid()
        enter();cam.bPhotoCameraActive=false;run(1);unheld()
        stop();status("photo starts=0")
\x20\x20\x20\x20""",
    'still UI times out without new claims and later camera movement works': """
        closeView()
        local calls,looked,written=requests,lookups,subject.mesh.writes
        enter();run(26);solid()
        assert(requests==calls and lookups==looked and subject.mesh.writes==written)
        run(4);unheld();run(135);status("photo handoff=expired");status("photo starts=0")
        eye=152;run(135);covered()
        status("photo handoff=fresh");status("photo handoffs=0");stop();unheld()
\x20\x20\x20\x20""",
    'cancel on dialogue, cinematic, combat, Observe and focus before confirming': """
        for _,event in ipairs({"dialogue","cinematic","combat","observe","focus","unknown"}) do
            closeView();enter();run(2);solid()
            if event=="dialogue" then cam.bDialogueCameraActive=true
            elseif event=="cinematic" then pc.bCinematicMode=true
            elseif event=="combat" then state=2
            elseif event=="observe" then observe=true
            elseif event=="focus" then state=4
            else state=99 end
            eye=120;run(1);unheld()
            pc.bCinematicMode=false;cam.bDialogueCameraActive=false;observe=false
            state=3;run(24);eye=90;run(24);unheld()
            leave()
        end
        stop();status("photo starts=0");status("photo handoffs=0")
\x20\x20\x20\x20""",
    'release immediately on invalid timing, bad owner or lens during the wait': """
        for _,event in ipairs({"timing","foreign","manager","world","lens","flag","scene"}) do
            closeView();enter();run(2);solid()
            local original=world
            if event=="foreign" then remote=true
            elseif event=="manager" then manager.gone=true
            elseif event=="world" then world={}
            elseif event=="lens" then eye=0/0
            elseif event=="flag" then cam.bPhotoCameraActive=false
            elseif event=="scene" then eye=9200 end
            if event=="timing" then mod.OnCoreTick(obj,0.6) else run(1) end
            unheld();world=original;remote=false;manager.gone=false;cam.bPhotoCameraActive=nil
            leave()
        end
        stop();status("photo starts=0")
\x20\x20\x20\x20""",
    'background gameplay before F6 and after Esc still holds the same view': """
        closeView();local check=continuous()
        pc.bShowMouseCursor=true;run(135);check();status("cursor check=retained")
        pc.bShowMouseCursor=false;run(2);enter();run(2);check()
        eye=120;run(135);covered();check()
        leave();eye=175;run(245);solid()
        pc.bShowMouseCursor=true;run(135);solid();status("cursor holds=2")
        status("photo handoffs=1");stop();unheld()
\x20\x20\x20\x20""",
    'no re-claim of a mesh or radius changed by another owner while waiting': """
        closeView();enter();run(2);solid()
        subject.mesh.DitherByCameraOption=1;cfg.CameraHideCheckRadius=77
        eye=150;run(150)
        status("photo handoff=retained")
        assert(subject.mesh.DitherByCameraOption==1 and cfg.CameraHideCheckRadius==77)
        stop();assert(subject.mesh.DitherByCameraOption==1 and cfg.CameraHideCheckRadius==77)
\x20\x20\x20\x20""",
    'shutdown during opening restores everything once': """
        closeView();enter();run(2);solid()
        local writes=subject.mesh.writes
        stop();unheld();assert(subject.mesh.writes==writes+1)
\x20\x20\x20\x20""",
    'short UI cursor handoff before F6 detaches, no write in the transition': """
        cam.GetPhotoDummyCameraProxy=nil
        state=3;pc.bShowMouseCursor=true;run(12);unheld()
        enter();run(180);unheld();eye=1680;run(12);covered()
        pc.bShowMouseCursor=false;leave()
\x20\x20\x20\x20""",
    'open map cannot lend a stale camera sample to a later menu': """
        cam.GetPhotoDummyCameraProxy=nil
        state=3;pc.bShowMouseCursor=true;run(180);unheld()
        enter();run(30);eye=1680;run(140);unheld()
        status("photo starts=0");status("photo check=no handoff")
\x20\x20\x20\x20""",
    'mounted background hold, resume, nearby rider, map, Observe and return': """
        eye=195;subject.location=190;ride();run(245);solid()
        assert(subject.mesh.DitherByCameraOption==2)
        pc.bShowMouseCursor=true;run(135);solid();status("view=mount")
        status("cursor check=retained");assert(subject.mesh.DitherByCameraOption==2)
        state=3;run(10);unheld();pc.bShowMouseCursor=false;state=1;run(30);solid()
        fov=65;observe=true;run(140);protected();has("last observe=requested profile=mount")
        observe=false;run(1);solid();stop()
\x20\x20\x20\x20""",
    'live F6 signature, no proxy, still then move in and back, exit and resume': """
        enter();cam.GetPhotoDummyCameraProxy=nil
        run(315);unheld();status("photo check=waiting for movement")
        status("photo gap=pawn");status("photo state=UI");status("photo starts=0")
        eye=1102;run(15);unheld()
        eye=1300;run(16);assert(cam.solid and subject.mesh.writes==0)
        eye=1580;run(150);covered()
        has("state=photo");has("fade gate=photo");status("photo signal=detached movement")
        status("photo coverage=nearby mesh");status("photo starts=1")
        eye=1100;run(12);assert(subject.mesh.DitherByCameraOption==0)
        eye=1700;run(12);covered();leave();run(135);solid();has("fade gate=exploration")
        assert(subject.mesh.DitherByCameraOption==0);stop()
\x20\x20\x20\x20""",
    'photo zoom without travel, missing proxy, local player not possessed': """
        enter();cam.GetPhotoDummyCameraProxy=nil;eye=1520;pc.bShowMouseCursor=true
        run(140);unheld();fov=56;run(140);covered()
        status("photo signal=detached zoom");pc.bShowMouseCursor=false;leave()
\x20\x20\x20\x20""",
    'cursor held on the same gameplay camera keeps player and NPC without a release': """
        -- Wait through the initial long-arm backoff and the SceneNPCActor pass.
        eye=175;subject.location=190;run(245);solid()
        assert(subject.mesh.DitherByCameraOption==2)
        local writes=subject.mesh.writes
        local writer=cam.SetIgnoreDither
        function cam:SetIgnoreDither(on,r) assert(on);return writer(self,on,r) end
        pc.bShowMouseCursor=true;run(1);solid();run(240);solid()
        has("fade gate=exploration cursor");status("cursor holds=1")
        status("cursor check=retained");status("cursor state=normal")
        assert(subject.mesh.DitherByCameraOption==2 and subject.mesh.writes==writes)
        pc.bShowMouseCursor=false;run(140);solid();has("fade gate=exploration")
        assert(subject.mesh.writes==writes)
        cam.SetIgnoreDither=writer;stop();unheld()
\x20\x20\x20\x20""",
    'background updates survive slow frames and end at a normal map transition': """
        eye=175;subject.location=190;run(245)
        pc.bShowMouseCursor=true;mod.OnCoreTick(obj,0.5);solid()
        assert(subject.mesh.DitherByCameraOption==2)
        state=3;run(1);unheld();run(140);status("cursor state=UI");has("fade gate=cursor")
        state=1;run(30);unheld()
        pc.bShowMouseCursor=false;run(1);solid()
\x20\x20\x20\x20""",
    'camera handoff and special lenses stop cursor retention': """
        eye=175;subject.location=190;run(245);pc.bShowMouseCursor=true;run(2);solid()
        local old=target
        target=makeActor(2);target.label="DialogueCamera";run(1);unheld()
        pc.bShowMouseCursor=false;target=old;run(10);solid()
        pc.bShowMouseCursor=true;fov=32;run(1);unheld()
        pc.bShowMouseCursor=false;fov=90;run(20);solid()
        pc.bShowMouseCursor=true;pc.Pawn=makePawn(85);run(1);unheld()
\x20\x20\x20\x20""",
    'cursor retention is restricted to exploration and the existing owner': """
        for _,id in ipairs({2,3,4,9,99}) do
            pc.bShowMouseCursor=true;run(1);solid()
            state=id;run(1);unheld()
            pc.bShowMouseCursor=false;state=1;run(20);solid()
        end
        for _,key in ipairs({"aiming","observe","remote"}) do
            pc.bShowMouseCursor=true;run(1);solid()
            _G[key]=true;run(1);unheld()
            _G[key]=false;pc.bShowMouseCursor=false;run(20);solid()
        end
        pc.bCinematicMode=true;pc.bShowMouseCursor=true;run(1);unheld()
\x20\x20\x20\x20""",
    'no fallback on a generic map, in dialogue or during combat, including camera motion': """
        cam.GetPhotoDummyCameraProxy=nil;state=3;run(25);eye=1640;run(25);unheld()
        leave()
        for _,id in ipairs({1,2,4,9,99}) do
            enter();state=id;eye=1150;run(25);eye=1600;run(30);unheld();leave()
        end
        enter();pc.bCinematicMode=true;run(25);eye=1630;run(30);unheld()
\x20\x20\x20\x20""",
    'detached camera from other scene or manager cannot inherit photo permission': """
        enter();cam.GetPhotoDummyCameraProxy=nil;run(30)
        eye=1670;run(12);covered()
        eye=9000;run(1);unheld();eye=1680;run(25);unheld()
        leave();run(12);enter();run(20)
        pc.PlayerCameraManager={IsValid=function()return true end,
            GetCameraLocation=function()return pos(1670)end, GetFOVAngle=function()return 80 end}
        run(25);unheld()
\x20\x20\x20\x20""",
    'direct inactive flag wins over a moving lens and resets the previous detection': """
        enter();cam.GetPhotoDummyCameraProxy=nil;run(25);eye=1630;run(25);covered()
        cam.bPhotoCameraActive=false;run(1);unheld()
        eye=1650;run(30);unheld()
\x20\x20\x20\x20""",
    'temporary player loss alone while opening a non-camera screen never edits NPCs': """
        cam.GetPhotoDummyCameraProxy=nil;enter();eye=1700
        run(240);unheld();status("photo starts=0")
        state=9;run(45);state=3;run(60);eye=1650;run(140);unheld()
        status("photo starts=0");leave()
\x20\x20\x20\x20""",
    'detached lens motion remains local to each F6 visit': """
        cam.GetPhotoDummyCameraProxy=nil
        for i=1,3 do
            enter();run(30);unheld();eye=1630;run(140);covered()
            status("photo starts="..i);leave();run(30);solid()
        end
        stop()
\x20\x20\x20\x20""",
    'F6 from farther away, lens approaches twice without pawn, exit, world map': """
        enter();run(150)
        assert(cam.solid and subject.mesh.writes==0)
        has("state=photo");has("fade gate=photo");has("observe starts=0")
        eye=1580;run(12);covered()
        eye=1100;run(12);assert(subject.mesh.DitherByCameraOption==0)
        eye=1700;run(140);covered()
        status("photo gap=pawn");status("photo signal=photo proxy");status("photo starts=1")
        status("photo coverage=nearby mesh");status("photo state=UI")
        leave();assert(subject.mesh.DitherByCameraOption==0)
        state=3;pc.bShowMouseCursor=true;run(130);unheld();has("fade gate=cursor")
        state=1;pc.bShowMouseCursor=false;run(140);solid();has("fade gate=exploration")
        status("photo starts=1");stop()
\x20\x20\x20\x20""",
    'navigation position missing, proxy belongs to camera core': """
        enter();pc.Pawn=localGuy;obj.CurPlayerPos=nil;state=1;eye=1640
        cam.GetPhotoDummyCameraProxy=nil
        cam.CoreModule={GetPhotoDummyCameraProxy=function()return photoProxy end}
        run(145);covered();status("photo gap=navigation");leave()
\x20\x20\x20\x20""",
    'local photo screen when flag is unavailable, stop on detachment': """
        enter();eye=1680;cam.GetPhotoDummyCameraProxy=nil
        local w=widget("UMG_PhotoMain_PC_C")
        run(180);covered();assert(scans==1);status("photo signal=photo screen")
        w.detached=true;run(1);unheld();run(125);assert(scans<=5);leave()
\x20\x20\x20\x20""",
    'active flag is required even if a cached photo widget exists': """
        enter();eye=1660;photoProxy.bPhotoCameraActive=false
        widget("UMG_PhotoMain_PC_C");run(180);unheld();assert(scans==0)
        status("photo check=inactive");leave()
\x20\x20\x20\x20""",
    'empty pawn and cursor alone do not enable anything': """
        pc.Pawn=nil;cam.GetPhotoDummyCameraProxy=nil
        pc.bShowMouseCursor=true;run(130);unheld()
        pc.bShowMouseCursor=false;run(130);unheld()
        status("photo check=unconfirmed");status("photo starts=0");leave()
\x20\x20\x20\x20""",
    'gallery, hidden or foreign widget is insufficient': """
        enter();cam.GetPhotoDummyCameraProxy=nil
        local w=widget("UMG_PhotoGallery_C");run(135);unheld()
        w.label="UMG_Photo_C";w.hidden=true;run(135);unheld()
        w.hidden=false;w.owner={};run(135);unheld()
        assert(scans<=7);leave()
\x20\x20\x20\x20""",
    'photo probe throws and recovery continues on foot': """
        enter();cam.GetPhotoDummyCameraProxy=function()error("not bound")end
        run(150);unheld();status("photo check=waiting for movement")
        leave();run(145);status("camera=solid requested")
\x20\x20\x20\x20""",
    'foreign controller, missing controller or changed world': """
        enter();eye=1650;run(8);covered()
        remote=true;run(1);unheld();remote=false;run(20);covered()
        local controller=UE.UGameplayStatics.GetPlayerController
        UE.UGameplayStatics.GetPlayerController=function()end;run(1);unheld()
        UE.UGameplayStatics.GetPlayerController=controller
        world={};run(20);unheld()
\x20\x20\x20\x20""",
    'combat, dialogue, unknown state and cinematic always release': """
        enter();eye=1650;run(8);covered()
        for _,id in ipairs({2,9,99}) do state=id;run(20);unheld() end
        state=3;pc.bCinematicMode=true;run(20);unheld()
        pc.bCinematicMode=false;observe=true;run(20);unheld()
        observe=false;run(20);covered();leave()
        observe=true;fov=60;run(2);protected();observe=false
        fight(89);run(20);protected()
\x20\x20\x20\x20""",
    'valid pawn at UI transition, aim and alt-tab priority': """
        enter();pc.Pawn=localGuy;eye=1680;run(20);covered()
        aiming=true;run(1);unheld();aiming=false;run(20);covered()
        pc.bShowMouseCursor=true;run(1);unheld()
        pc.bShowMouseCursor=false;leave()
\x20\x20\x20\x20""",
    'bad lens or timing gap relinquishes edits': """
        enter();eye=1580;run(10);covered();eye=0/0;run(1);unheld()
        eye=1690;run(20);covered();mod.OnCoreTick(obj,0.6);unheld()
        run(20);covered();manager.gone=true;run(1);unheld()
        manager.gone=false;leave()
\x20\x20\x20\x20""",
    'moving pedestrians near the lens, no changes to hidden parts or scenery': """
        enter();eye=1640;walker.location=1660;other.location=1620
        other.mesh.bHiddenInGame=true;scenery.location=1620
        local remotePlayer=makeActor(1620,"ASceneNPCActor");remotePlayer.player=true
        actors={subject,walker,other,scenery,remotePlayer}
        run(150);covered();assert(walker.mesh.DitherByCameraOption==2)
        assert(other.mesh.writes==0 and remotePlayer.mesh.writes==0)
        walker.location=3000;run(12);assert(walker.mesh.DitherByCameraOption==0)
        stop();unheld()
\x20\x20\x20\x20""",
    'bounded work on a busy street and foreign mesh ownership': """
        for i=1,380 do actors[#actors+1]=makeActor(1700+i,"ASceneNPCActor") end
        enter();eye=1700;checkInterval=true;run(315);covered()
        assert(peak<=48 and lookups<=11)
        local changed=0
        for _,a in ipairs(actors) do if a.mesh.writes>0 then changed=changed+1 end end
        assert(changed<=8)
        subject.mesh.DitherByCameraOption=1
        cfg.CameraHideCheckRadius=77
        stop();assert(subject.mesh.DitherByCameraOption==1 and cfg.CameraHideCheckRadius==77)
\x20\x20\x20\x20""",
    'photo write rejection leaves normal play recoverable': """
        enter();eye=1680;cam.interrupt=true;run(1);unheld()
        leave();run(145);status("camera=solid requested");stop()
\x20\x20\x20\x20""",
    'mounted exit restores exploration profile and Observe': """
        ride();run(145);solid();localGuy=pc.Pawn
        enter();eye=1640;run(12);covered()
        leave();run(145);status("view=mount")
        fov=65;observe=true;run(140);protected();has("last observe=requested profile=mount")
\x20\x20\x20\x20""",
}

photo.SETUP = b"""
setupRegistry()
UE.EWorldState.EWS_UISystem=3
UE.EWorldState.EWS_Focus=4
UE.EWorldState.EWS_Dialogue=9
localGuy=pc.Pawn
subject=makeActor(1700,"ASceneNPCActor")
actors={subject,scenery}
eye=1100
function manager:GetCameraLocation() return pos(eye) end
photoProxy={bPhotoCameraActive=false}
function cam:GetPhotoDummyCameraProxy() return photoProxy end
function enter()
    pc.Pawn=nil
    state=3
    photoProxy.bPhotoCameraActive=true
end
function leave()
    pc.Pawn=localGuy
    state=1
    obj.CurPlayerPos=pos(12)
    photoProxy.bPhotoCameraActive=false
    eye=-300
    run(1);solid()
end
function status(line) assert(files[log]:find(line,1,true),files[log]) end
function covered()
    assert(cam.solid and cfg.CameraHideCheckRadius==1 and cfg.CollisionFadeRatio==0.25)
    assert(subject.mesh.DitherByCameraOption==2 and scenery.mesh.writes==0)
end
function unheld()
    clear()
    assert(subject.mesh.DitherByCameraOption==0)
end
function closeView(mounted)
    cam.GetPhotoDummyCameraProxy=nil
    eye=175;subject.location=190
    if mounted then
        cfg.HorseCollisionFadeRadius=240
        ride();localGuy=pc.Pawn
    end
    run(245);solid()
    assert(subject.mesh.DitherByCameraOption==2)
    if mounted then assert(cfg.HorseCollisionFadeRadius==1) end
end
-- Replay the counter visit with a character that remains available through
-- the UI transition. Start far enough away to have no mesh to hand over.
function counter(walk)
    cam.GetPhotoDummyCameraProxy=nil
    subject.location=570;eye=-180
    run(245);solid()
    if walk then
        for i=1,30 do
            localGuy.location=localGuy.location+3;eye=eye+3;run(1)
        end
    end
    assert(subject.mesh.DitherByCameraOption==0)
    state=3;pc.bShowMouseCursor=true
end
function approach(x)
    local step=(x-eye)/60
    for i=1,60 do eye=eye+step;run(1) end
end
-- Catch even a restore followed by a rewrite within a single frame.
function continuous()
    local writer,count=cam.SetIgnoreDither,subject.mesh.writes
    local drops=0
    function cam:SetIgnoreDither(on,r)
        if not on then drops=drops+1 end
        return writer(self,on,r)
    end
    return function()
        assert(cam.solid and cfg.CameraHideCheckRadius==1 and drops==0)
        assert(subject.mesh.DitherByCameraOption==2 and subject.mesh.writes==count)
    end
end
function widget(name)
    local panel=makeActor(0);panel.label=name
    function panel:GetOwningPlayer() return self.owner or pc end
    function panel:IsInViewport() return not self.detached end
    function panel:IsVisible() return not self.hidden end
    UE.UUserWidget={StaticClass=function() return "Widget" end}
    scans=0
    UE.UWidgetBlueprintLibrary={GetAllWidgetsOfClass=function(owner,all,kind,top)
        assert(owner==pc and all==nil and kind=="Widget" and top==true)
        scans=scans+1;return array({panel})
    end}
    return panel
end
run(2);solid()
"""

menu.EXTRA = {
    '04 no panel allocation on startup': """
local function live() return true end
local function kind(name) return {GetName=function()return name end} end
local function register(name)
    UE[name]={StaticClass=function() return name end}
end
function setup(mode)
    geometry()
    mgr=pc.PlayerCameraManager
    function mgr:IsValid() return true end
    function mgr:GetWorld() return world end
    function mgr:GetClass() return kind("SPPlayerCameraManager") end
    mgr.PCOwner=pc
    target=makeActor(0,"Camera")
    target.label="SPCameraManagerProxyActor"
    pc.Pawn.label="SPCharacter"
    register("USPCameraGameSystem")
    register("UCameraComponent")
    register("USpringArmComponent")
    local system=makeCamera()
    system.CoreModule=cam.CoreModule
    cam.CoreModule=nil
    function system:GetWorld() return world end
    function system:GetClass() return kind("SPCameraGameSystem") end
    function system:IsA(c) return c=="USPCameraGameSystem" end
    actual=system
    bone=system.CoreModule.OriginCameraBoneInfo
    if mode=="direct" then
        cam=system;_SP.CameraSystem=cam
    elseif mode~="none" then
        setupRegistry()
        function UE.USPGameSystemManager.Get(instance)
            assert(instance==_SP.OwningGameInstance)
            return {GetGameSystem=function(_,cls)
                if cls=="USPCameraGameSystem" then return system end
                if cls=="UNPCFlowManager" then return flow end
            end}
        end
    end
end
function widget()
    local a={IsValid=live,Font={}}
    function a:AddChild(w)
        w.parent=self
        return {SetPosition=live,SetSize=live,SetZOrder=live}
    end
    function a:GetParent()return self.parent end
    function a:SetText(v) assert(type(v)=="string");labels[v]=true end
    function a:SetFont(f) assert(f.Size>0) end
    function a:IsVisible()return self.vis~=2 end
    function a:SetVisibility(v)self.vis=v end
    function a:RemoveFromParent() self.parent=nil;removed=removed+1 end
    a.SetColorAndOpacity=live
    return a
end
function screen(fallback)
    labels,removed,added,uiBuilds,readHosts={},0,0,0,0
    UE.ESlateVisibility={HitTestInvisible=1,Collapsed=2}
    UE.FVector2D=function(x,y) return {X=x,Y=y} end
    UE.FLinearColor=function(...)return {...}end
    UE.FMargin=function()return {}end
    UE.FSlateColor=function()return {}end
    UE.UWidgetLayoutLibrary={
        GetViewportSize=function()return {X=3440,Y=1440}end,
        GetViewportScale=function()return 1.3 end}
    UE.UCanvasPanel,UE.UImage,UE.UTextBlock={},{},{}
    function UE.NewObject(t,host)
        assert(t and host)
        uiBuilds=uiBuilds+1
        return widget()
    end
    UE.FGameViewportWidgetSlot=function()return {Anchors={}}end
    service={IsValid=live}
    function service:AddWidget(w,slot)
        assert(slot.ZOrder>0 and slot.Anchors.Maximum.X==1 and w.vis==1)
        if reject then return false end
        self.w=w;added=added+1
        return true
    end
    function service:IsWidgetAdded(w)return self.w==w end
    function service:RemoveWidget(w) self.w=nil end
    register("UGameViewportSubsystem")
    UE.USubsystemBlueprintLibrary={GetEngineSubsystem=function(k)
        assert(k=="UGameViewportSubsystem");return service
    end}
    if fallback then
        reject=true
        host=widget();host.RootPanel=widget();host.RootPanel.AddChildToCanvas=live
        if fallback=="viewport list" then
            register("UUserWidget")
            function host:IsInViewport() return true end
            UE.UWidgetBlueprintLibrary={GetAllWidgetsOfClass=function(outer,out,kind,top)
                readHosts=readHosts+1
                assert(top and outer==pc and kind=="UUserWidget")
                return array({host})
            end}
        else
            _SP.UIManager={GetUserWidgetByAssetName=function(_,s)
                readHosts=readHosts+1
                if s=="UMG_Common_BottomPlayerInfo" then return host end
            end}
        end
    end
end
function press(name)
    keys[name]=true;run(1);keys[name]=false;run(1)
end
function menu(i)
    run(60);press("Home")
    for j=2,i do press("Down")end
end
function normal()assert(bone.SpringArmLength==320 and bone.SocketOffset.Y==22)end
function ride()
    local rider=pc.Pawn
    pc.Pawn=makePawn(67)
    rider.parent=pc.Pawn
end

        setup();screen();wheelInput();axis=1;run(2);axis=0;run(180)
        assert(uiBuilds==0 and arrowReads==0 and homeReads>0)
        normal();solid();finish();clear();has("registry=found");has("via=registry")
        has("survey 04");has("foot in=2");has("marks=0")
\x20\x20\x20\x20""",
    '04 keyboard only, right marks without writing': """
local function live() return true end
local function kind(name) return {GetName=function()return name end} end
local function register(name)
    UE[name]={StaticClass=function() return name end}
end
function setup(mode)
    geometry()
    mgr=pc.PlayerCameraManager
    function mgr:IsValid() return true end
    function mgr:GetWorld() return world end
    function mgr:GetClass() return kind("SPPlayerCameraManager") end
    mgr.PCOwner=pc
    target=makeActor(0,"Camera")
    target.label="SPCameraManagerProxyActor"
    pc.Pawn.label="SPCharacter"
    register("USPCameraGameSystem")
    register("UCameraComponent")
    register("USpringArmComponent")
    local system=makeCamera()
    system.CoreModule=cam.CoreModule
    cam.CoreModule=nil
    function system:GetWorld() return world end
    function system:GetClass() return kind("SPCameraGameSystem") end
    function system:IsA(c) return c=="USPCameraGameSystem" end
    actual=system
    bone=system.CoreModule.OriginCameraBoneInfo
    if mode=="direct" then
        cam=system;_SP.CameraSystem=cam
    elseif mode~="none" then
        setupRegistry()
        function UE.USPGameSystemManager.Get(instance)
            assert(instance==_SP.OwningGameInstance)
            return {GetGameSystem=function(_,cls)
                if cls=="USPCameraGameSystem" then return system end
                if cls=="UNPCFlowManager" then return flow end
            end}
        end
    end
end
function widget()
    local a={IsValid=live,Font={}}
    function a:AddChild(w)
        w.parent=self
        return {SetPosition=live,SetSize=live,SetZOrder=live}
    end
    function a:GetParent()return self.parent end
    function a:SetText(v) assert(type(v)=="string");labels[v]=true end
    function a:SetFont(f) assert(f.Size>0) end
    function a:IsVisible()return self.vis~=2 end
    function a:SetVisibility(v)self.vis=v end
    function a:RemoveFromParent() self.parent=nil;removed=removed+1 end
    a.SetColorAndOpacity=live
    return a
end
function screen(fallback)
    labels,removed,added,uiBuilds,readHosts={},0,0,0,0
    UE.ESlateVisibility={HitTestInvisible=1,Collapsed=2}
    UE.FVector2D=function(x,y) return {X=x,Y=y} end
    UE.FLinearColor=function(...)return {...}end
    UE.FMargin=function()return {}end
    UE.FSlateColor=function()return {}end
    UE.UWidgetLayoutLibrary={
        GetViewportSize=function()return {X=3440,Y=1440}end,
        GetViewportScale=function()return 1.3 end}
    UE.UCanvasPanel,UE.UImage,UE.UTextBlock={},{},{}
    function UE.NewObject(t,host)
        assert(t and host)
        uiBuilds=uiBuilds+1
        return widget()
    end
    UE.FGameViewportWidgetSlot=function()return {Anchors={}}end
    service={IsValid=live}
    function service:AddWidget(w,slot)
        assert(slot.ZOrder>0 and slot.Anchors.Maximum.X==1 and w.vis==1)
        if reject then return false end
        self.w=w;added=added+1
        return true
    end
    function service:IsWidgetAdded(w)return self.w==w end
    function service:RemoveWidget(w) self.w=nil end
    register("UGameViewportSubsystem")
    UE.USubsystemBlueprintLibrary={GetEngineSubsystem=function(k)
        assert(k=="UGameViewportSubsystem");return service
    end}
    if fallback then
        reject=true
        host=widget();host.RootPanel=widget();host.RootPanel.AddChildToCanvas=live
        if fallback=="viewport list" then
            register("UUserWidget")
            function host:IsInViewport() return true end
            UE.UWidgetBlueprintLibrary={GetAllWidgetsOfClass=function(outer,out,kind,top)
                readHosts=readHosts+1
                assert(top and outer==pc and kind=="UUserWidget")
                return array({host})
            end}
        else
            _SP.UIManager={GetUserWidgetByAssetName=function(_,s)
                readHosts=readHosts+1
                if s=="UMG_Common_BottomPlayerInfo" then return host end
            end}
        end
    end
end
function press(name)
    keys[name]=true;run(1);keys[name]=false;run(1)
end
function menu(i)
    run(60);press("Home")
    for j=2,i do press("Down")end
end
function normal()assert(bone.SpringArmLength==320 and bone.SocketOffset.Y==22)end
function ride()
    local rider=pc.Pawn
    pc.Pawn=makePawn(67)
    rider.parent=pc.Pawn
end

        setup();screen();menu(2);assert(added==1 and labels["Camera+"])
        for j=1,4 do press("Right");press("Down");normal() end
        press("Home");assert(removed==1 and not service.w);finish()
        has("marks=4 row=2 fault=no");has("foot mark back=320.0")
\x20\x20\x20\x20""",
    '04 held Home and Right are not repeated': """
local function live() return true end
local function kind(name) return {GetName=function()return name end} end
local function register(name)
    UE[name]={StaticClass=function() return name end}
end
function setup(mode)
    geometry()
    mgr=pc.PlayerCameraManager
    function mgr:IsValid() return true end
    function mgr:GetWorld() return world end
    function mgr:GetClass() return kind("SPPlayerCameraManager") end
    mgr.PCOwner=pc
    target=makeActor(0,"Camera")
    target.label="SPCameraManagerProxyActor"
    pc.Pawn.label="SPCharacter"
    register("USPCameraGameSystem")
    register("UCameraComponent")
    register("USpringArmComponent")
    local system=makeCamera()
    system.CoreModule=cam.CoreModule
    cam.CoreModule=nil
    function system:GetWorld() return world end
    function system:GetClass() return kind("SPCameraGameSystem") end
    function system:IsA(c) return c=="USPCameraGameSystem" end
    actual=system
    bone=system.CoreModule.OriginCameraBoneInfo
    if mode=="direct" then
        cam=system;_SP.CameraSystem=cam
    elseif mode~="none" then
        setupRegistry()
        function UE.USPGameSystemManager.Get(instance)
            assert(instance==_SP.OwningGameInstance)
            return {GetGameSystem=function(_,cls)
                if cls=="USPCameraGameSystem" then return system end
                if cls=="UNPCFlowManager" then return flow end
            end}
        end
    end
end
function widget()
    local a={IsValid=live,Font={}}
    function a:AddChild(w)
        w.parent=self
        return {SetPosition=live,SetSize=live,SetZOrder=live}
    end
    function a:GetParent()return self.parent end
    function a:SetText(v) assert(type(v)=="string");labels[v]=true end
    function a:SetFont(f) assert(f.Size>0) end
    function a:IsVisible()return self.vis~=2 end
    function a:SetVisibility(v)self.vis=v end
    function a:RemoveFromParent() self.parent=nil;removed=removed+1 end
    a.SetColorAndOpacity=live
    return a
end
function screen(fallback)
    labels,removed,added,uiBuilds,readHosts={},0,0,0,0
    UE.ESlateVisibility={HitTestInvisible=1,Collapsed=2}
    UE.FVector2D=function(x,y) return {X=x,Y=y} end
    UE.FLinearColor=function(...)return {...}end
    UE.FMargin=function()return {}end
    UE.FSlateColor=function()return {}end
    UE.UWidgetLayoutLibrary={
        GetViewportSize=function()return {X=3440,Y=1440}end,
        GetViewportScale=function()return 1.3 end}
    UE.UCanvasPanel,UE.UImage,UE.UTextBlock={},{},{}
    function UE.NewObject(t,host)
        assert(t and host)
        uiBuilds=uiBuilds+1
        return widget()
    end
    UE.FGameViewportWidgetSlot=function()return {Anchors={}}end
    service={IsValid=live}
    function service:AddWidget(w,slot)
        assert(slot.ZOrder>0 and slot.Anchors.Maximum.X==1 and w.vis==1)
        if reject then return false end
        self.w=w;added=added+1
        return true
    end
    function service:IsWidgetAdded(w)return self.w==w end
    function service:RemoveWidget(w) self.w=nil end
    register("UGameViewportSubsystem")
    UE.USubsystemBlueprintLibrary={GetEngineSubsystem=function(k)
        assert(k=="UGameViewportSubsystem");return service
    end}
    if fallback then
        reject=true
        host=widget();host.RootPanel=widget();host.RootPanel.AddChildToCanvas=live
        if fallback=="viewport list" then
            register("UUserWidget")
            function host:IsInViewport() return true end
            UE.UWidgetBlueprintLibrary={GetAllWidgetsOfClass=function(outer,out,kind,top)
                readHosts=readHosts+1
                assert(top and outer==pc and kind=="UUserWidget")
                return array({host})
            end}
        else
            _SP.UIManager={GetUserWidgetByAssetName=function(_,s)
                readHosts=readHosts+1
                if s=="UMG_Common_BottomPlayerInfo" then return host end
            end}
        end
    end
end
function press(name)
    keys[name]=true;run(1);keys[name]=false;run(1)
end
function menu(i)
    run(60);press("Home")
    for j=2,i do press("Down")end
end
function normal()assert(bone.SpringArmLength==320 and bone.SocketOffset.Y==22)end
function ride()
    local rider=pc.Pawn
    pc.Pawn=makePawn(67)
    rider.parent=pc.Pawn
end

        setup();screen();run(60);keys.Home=true;run(100);assert(added==1)
        keys.Home=false;run(1);keys.Right=true;run(110);normal()
        finish();has("marks=1")
\x20\x20\x20\x20""",
    '04 first Home key held through loading': """
local function live() return true end
local function kind(name) return {GetName=function()return name end} end
local function register(name)
    UE[name]={StaticClass=function() return name end}
end
function setup(mode)
    geometry()
    mgr=pc.PlayerCameraManager
    function mgr:IsValid() return true end
    function mgr:GetWorld() return world end
    function mgr:GetClass() return kind("SPPlayerCameraManager") end
    mgr.PCOwner=pc
    target=makeActor(0,"Camera")
    target.label="SPCameraManagerProxyActor"
    pc.Pawn.label="SPCharacter"
    register("USPCameraGameSystem")
    register("UCameraComponent")
    register("USpringArmComponent")
    local system=makeCamera()
    system.CoreModule=cam.CoreModule
    cam.CoreModule=nil
    function system:GetWorld() return world end
    function system:GetClass() return kind("SPCameraGameSystem") end
    function system:IsA(c) return c=="USPCameraGameSystem" end
    actual=system
    bone=system.CoreModule.OriginCameraBoneInfo
    if mode=="direct" then
        cam=system;_SP.CameraSystem=cam
    elseif mode~="none" then
        setupRegistry()
        function UE.USPGameSystemManager.Get(instance)
            assert(instance==_SP.OwningGameInstance)
            return {GetGameSystem=function(_,cls)
                if cls=="USPCameraGameSystem" then return system end
                if cls=="UNPCFlowManager" then return flow end
            end}
        end
    end
end
function widget()
    local a={IsValid=live,Font={}}
    function a:AddChild(w)
        w.parent=self
        return {SetPosition=live,SetSize=live,SetZOrder=live}
    end
    function a:GetParent()return self.parent end
    function a:SetText(v) assert(type(v)=="string");labels[v]=true end
    function a:SetFont(f) assert(f.Size>0) end
    function a:IsVisible()return self.vis~=2 end
    function a:SetVisibility(v)self.vis=v end
    function a:RemoveFromParent() self.parent=nil;removed=removed+1 end
    a.SetColorAndOpacity=live
    return a
end
function screen(fallback)
    labels,removed,added,uiBuilds,readHosts={},0,0,0,0
    UE.ESlateVisibility={HitTestInvisible=1,Collapsed=2}
    UE.FVector2D=function(x,y) return {X=x,Y=y} end
    UE.FLinearColor=function(...)return {...}end
    UE.FMargin=function()return {}end
    UE.FSlateColor=function()return {}end
    UE.UWidgetLayoutLibrary={
        GetViewportSize=function()return {X=3440,Y=1440}end,
        GetViewportScale=function()return 1.3 end}
    UE.UCanvasPanel,UE.UImage,UE.UTextBlock={},{},{}
    function UE.NewObject(t,host)
        assert(t and host)
        uiBuilds=uiBuilds+1
        return widget()
    end
    UE.FGameViewportWidgetSlot=function()return {Anchors={}}end
    service={IsValid=live}
    function service:AddWidget(w,slot)
        assert(slot.ZOrder>0 and slot.Anchors.Maximum.X==1 and w.vis==1)
        if reject then return false end
        self.w=w;added=added+1
        return true
    end
    function service:IsWidgetAdded(w)return self.w==w end
    function service:RemoveWidget(w) self.w=nil end
    register("UGameViewportSubsystem")
    UE.USubsystemBlueprintLibrary={GetEngineSubsystem=function(k)
        assert(k=="UGameViewportSubsystem");return service
    end}
    if fallback then
        reject=true
        host=widget();host.RootPanel=widget();host.RootPanel.AddChildToCanvas=live
        if fallback=="viewport list" then
            register("UUserWidget")
            function host:IsInViewport() return true end
            UE.UWidgetBlueprintLibrary={GetAllWidgetsOfClass=function(outer,out,kind,top)
                readHosts=readHosts+1
                assert(top and outer==pc and kind=="UUserWidget")
                return array({host})
            end}
        else
            _SP.UIManager={GetUserWidgetByAssetName=function(_,s)
                readHosts=readHosts+1
                if s=="UMG_Common_BottomPlayerInfo" then return host end
            end}
        end
    end
end
function press(name)
    keys[name]=true;run(1);keys[name]=false;run(1)
end
function menu(i)
    run(60);press("Home")
    for j=2,i do press("Down")end
end
function normal()assert(bone.SpringArmLength==320 and bone.SocketOffset.Y==22)end
function ride()
    local rider=pc.Pawn
    pc.Pawn=makePawn(67)
    rider.parent=pc.Pawn
end

        setup();screen();keys.Home=true;run(80);assert(added==0)
        keys.Home=false;run(2);keys.Right=true;press("Home");press("Down")
        run(10);normal();finish();has("marks=0")
\x20\x20\x20\x20""",
    '04 no canvas, retries bounded and observer still active': """
local function live() return true end
local function kind(name) return {GetName=function()return name end} end
local function register(name)
    UE[name]={StaticClass=function() return name end}
end
function setup(mode)
    geometry()
    mgr=pc.PlayerCameraManager
    function mgr:IsValid() return true end
    function mgr:GetWorld() return world end
    function mgr:GetClass() return kind("SPPlayerCameraManager") end
    mgr.PCOwner=pc
    target=makeActor(0,"Camera")
    target.label="SPCameraManagerProxyActor"
    pc.Pawn.label="SPCharacter"
    register("USPCameraGameSystem")
    register("UCameraComponent")
    register("USpringArmComponent")
    local system=makeCamera()
    system.CoreModule=cam.CoreModule
    cam.CoreModule=nil
    function system:GetWorld() return world end
    function system:GetClass() return kind("SPCameraGameSystem") end
    function system:IsA(c) return c=="USPCameraGameSystem" end
    actual=system
    bone=system.CoreModule.OriginCameraBoneInfo
    if mode=="direct" then
        cam=system;_SP.CameraSystem=cam
    elseif mode~="none" then
        setupRegistry()
        function UE.USPGameSystemManager.Get(instance)
            assert(instance==_SP.OwningGameInstance)
            return {GetGameSystem=function(_,cls)
                if cls=="USPCameraGameSystem" then return system end
                if cls=="UNPCFlowManager" then return flow end
            end}
        end
    end
end
function widget()
    local a={IsValid=live,Font={}}
    function a:AddChild(w)
        w.parent=self
        return {SetPosition=live,SetSize=live,SetZOrder=live}
    end
    function a:GetParent()return self.parent end
    function a:SetText(v) assert(type(v)=="string");labels[v]=true end
    function a:SetFont(f) assert(f.Size>0) end
    function a:IsVisible()return self.vis~=2 end
    function a:SetVisibility(v)self.vis=v end
    function a:RemoveFromParent() self.parent=nil;removed=removed+1 end
    a.SetColorAndOpacity=live
    return a
end
function screen(fallback)
    labels,removed,added,uiBuilds,readHosts={},0,0,0,0
    UE.ESlateVisibility={HitTestInvisible=1,Collapsed=2}
    UE.FVector2D=function(x,y) return {X=x,Y=y} end
    UE.FLinearColor=function(...)return {...}end
    UE.FMargin=function()return {}end
    UE.FSlateColor=function()return {}end
    UE.UWidgetLayoutLibrary={
        GetViewportSize=function()return {X=3440,Y=1440}end,
        GetViewportScale=function()return 1.3 end}
    UE.UCanvasPanel,UE.UImage,UE.UTextBlock={},{},{}
    function UE.NewObject(t,host)
        assert(t and host)
        uiBuilds=uiBuilds+1
        return widget()
    end
    UE.FGameViewportWidgetSlot=function()return {Anchors={}}end
    service={IsValid=live}
    function service:AddWidget(w,slot)
        assert(slot.ZOrder>0 and slot.Anchors.Maximum.X==1 and w.vis==1)
        if reject then return false end
        self.w=w;added=added+1
        return true
    end
    function service:IsWidgetAdded(w)return self.w==w end
    function service:RemoveWidget(w) self.w=nil end
    register("UGameViewportSubsystem")
    UE.USubsystemBlueprintLibrary={GetEngineSubsystem=function(k)
        assert(k=="UGameViewportSubsystem");return service
    end}
    if fallback then
        reject=true
        host=widget();host.RootPanel=widget();host.RootPanel.AddChildToCanvas=live
        if fallback=="viewport list" then
            register("UUserWidget")
            function host:IsInViewport() return true end
            UE.UWidgetBlueprintLibrary={GetAllWidgetsOfClass=function(outer,out,kind,top)
                readHosts=readHosts+1
                assert(top and outer==pc and kind=="UUserWidget")
                return array({host})
            end}
        else
            _SP.UIManager={GetUserWidgetByAssetName=function(_,s)
                readHosts=readHosts+1
                if s=="UMG_Common_BottomPlayerInfo" then return host end
            end}
        end
    end
end
function press(name)
    keys[name]=true;run(1);keys[name]=false;run(1)
end
function menu(i)
    run(60);press("Home")
    for j=2,i do press("Down")end
end
function normal()assert(bone.SpringArmLength==320 and bone.SocketOffset.Y==22)end
function ride()
    local rider=pc.Pawn
    pc.Pawn=makePawn(67)
    rider.parent=pc.Pawn
end

        setup();run(60);press("Home");press("Down");press("Right");run(260)
        normal();solid();finish();has("host=unavailable");has("marks=0");has("state=foot")
\x20\x20\x20\x20""",
    '04 repeated open and close remembers row': """
local function live() return true end
local function kind(name) return {GetName=function()return name end} end
local function register(name)
    UE[name]={StaticClass=function() return name end}
end
function setup(mode)
    geometry()
    mgr=pc.PlayerCameraManager
    function mgr:IsValid() return true end
    function mgr:GetWorld() return world end
    function mgr:GetClass() return kind("SPPlayerCameraManager") end
    mgr.PCOwner=pc
    target=makeActor(0,"Camera")
    target.label="SPCameraManagerProxyActor"
    pc.Pawn.label="SPCharacter"
    register("USPCameraGameSystem")
    register("UCameraComponent")
    register("USpringArmComponent")
    local system=makeCamera()
    system.CoreModule=cam.CoreModule
    cam.CoreModule=nil
    function system:GetWorld() return world end
    function system:GetClass() return kind("SPCameraGameSystem") end
    function system:IsA(c) return c=="USPCameraGameSystem" end
    actual=system
    bone=system.CoreModule.OriginCameraBoneInfo
    if mode=="direct" then
        cam=system;_SP.CameraSystem=cam
    elseif mode~="none" then
        setupRegistry()
        function UE.USPGameSystemManager.Get(instance)
            assert(instance==_SP.OwningGameInstance)
            return {GetGameSystem=function(_,cls)
                if cls=="USPCameraGameSystem" then return system end
                if cls=="UNPCFlowManager" then return flow end
            end}
        end
    end
end
function widget()
    local a={IsValid=live,Font={}}
    function a:AddChild(w)
        w.parent=self
        return {SetPosition=live,SetSize=live,SetZOrder=live}
    end
    function a:GetParent()return self.parent end
    function a:SetText(v) assert(type(v)=="string");labels[v]=true end
    function a:SetFont(f) assert(f.Size>0) end
    function a:IsVisible()return self.vis~=2 end
    function a:SetVisibility(v)self.vis=v end
    function a:RemoveFromParent() self.parent=nil;removed=removed+1 end
    a.SetColorAndOpacity=live
    return a
end
function screen(fallback)
    labels,removed,added,uiBuilds,readHosts={},0,0,0,0
    UE.ESlateVisibility={HitTestInvisible=1,Collapsed=2}
    UE.FVector2D=function(x,y) return {X=x,Y=y} end
    UE.FLinearColor=function(...)return {...}end
    UE.FMargin=function()return {}end
    UE.FSlateColor=function()return {}end
    UE.UWidgetLayoutLibrary={
        GetViewportSize=function()return {X=3440,Y=1440}end,
        GetViewportScale=function()return 1.3 end}
    UE.UCanvasPanel,UE.UImage,UE.UTextBlock={},{},{}
    function UE.NewObject(t,host)
        assert(t and host)
        uiBuilds=uiBuilds+1
        return widget()
    end
    UE.FGameViewportWidgetSlot=function()return {Anchors={}}end
    service={IsValid=live}
    function service:AddWidget(w,slot)
        assert(slot.ZOrder>0 and slot.Anchors.Maximum.X==1 and w.vis==1)
        if reject then return false end
        self.w=w;added=added+1
        return true
    end
    function service:IsWidgetAdded(w)return self.w==w end
    function service:RemoveWidget(w) self.w=nil end
    register("UGameViewportSubsystem")
    UE.USubsystemBlueprintLibrary={GetEngineSubsystem=function(k)
        assert(k=="UGameViewportSubsystem");return service
    end}
    if fallback then
        reject=true
        host=widget();host.RootPanel=widget();host.RootPanel.AddChildToCanvas=live
        if fallback=="viewport list" then
            register("UUserWidget")
            function host:IsInViewport() return true end
            UE.UWidgetBlueprintLibrary={GetAllWidgetsOfClass=function(outer,out,kind,top)
                readHosts=readHosts+1
                assert(top and outer==pc and kind=="UUserWidget")
                return array({host})
            end}
        else
            _SP.UIManager={GetUserWidgetByAssetName=function(_,s)
                readHosts=readHosts+1
                if s=="UMG_Common_BottomPlayerInfo" then return host end
            end}
        end
    end
end
function press(name)
    keys[name]=true;run(1);keys[name]=false;run(1)
end
function menu(i)
    run(60);press("Home")
    for j=2,i do press("Down")end
end
function normal()assert(bone.SpringArmLength==320 and bone.SocketOffset.Y==22)end
function ride()
    local rider=pc.Pawn
    pc.Pawn=makePawn(67)
    rider.parent=pc.Pawn
end

        setup();screen();menu(4);press("Home");run(100)
        assert(not service.w and added==1)
        press("Home");assert(added==2);press("Right");finish()
        normal();has("marks=1 row=4")
\x20\x20\x20\x20""",
    '04 mount boost dismount keeps panel and row': """
local function live() return true end
local function kind(name) return {GetName=function()return name end} end
local function register(name)
    UE[name]={StaticClass=function() return name end}
end
function setup(mode)
    geometry()
    mgr=pc.PlayerCameraManager
    function mgr:IsValid() return true end
    function mgr:GetWorld() return world end
    function mgr:GetClass() return kind("SPPlayerCameraManager") end
    mgr.PCOwner=pc
    target=makeActor(0,"Camera")
    target.label="SPCameraManagerProxyActor"
    pc.Pawn.label="SPCharacter"
    register("USPCameraGameSystem")
    register("UCameraComponent")
    register("USpringArmComponent")
    local system=makeCamera()
    system.CoreModule=cam.CoreModule
    cam.CoreModule=nil
    function system:GetWorld() return world end
    function system:GetClass() return kind("SPCameraGameSystem") end
    function system:IsA(c) return c=="USPCameraGameSystem" end
    actual=system
    bone=system.CoreModule.OriginCameraBoneInfo
    if mode=="direct" then
        cam=system;_SP.CameraSystem=cam
    elseif mode~="none" then
        setupRegistry()
        function UE.USPGameSystemManager.Get(instance)
            assert(instance==_SP.OwningGameInstance)
            return {GetGameSystem=function(_,cls)
                if cls=="USPCameraGameSystem" then return system end
                if cls=="UNPCFlowManager" then return flow end
            end}
        end
    end
end
function widget()
    local a={IsValid=live,Font={}}
    function a:AddChild(w)
        w.parent=self
        return {SetPosition=live,SetSize=live,SetZOrder=live}
    end
    function a:GetParent()return self.parent end
    function a:SetText(v) assert(type(v)=="string");labels[v]=true end
    function a:SetFont(f) assert(f.Size>0) end
    function a:IsVisible()return self.vis~=2 end
    function a:SetVisibility(v)self.vis=v end
    function a:RemoveFromParent() self.parent=nil;removed=removed+1 end
    a.SetColorAndOpacity=live
    return a
end
function screen(fallback)
    labels,removed,added,uiBuilds,readHosts={},0,0,0,0
    UE.ESlateVisibility={HitTestInvisible=1,Collapsed=2}
    UE.FVector2D=function(x,y) return {X=x,Y=y} end
    UE.FLinearColor=function(...)return {...}end
    UE.FMargin=function()return {}end
    UE.FSlateColor=function()return {}end
    UE.UWidgetLayoutLibrary={
        GetViewportSize=function()return {X=3440,Y=1440}end,
        GetViewportScale=function()return 1.3 end}
    UE.UCanvasPanel,UE.UImage,UE.UTextBlock={},{},{}
    function UE.NewObject(t,host)
        assert(t and host)
        uiBuilds=uiBuilds+1
        return widget()
    end
    UE.FGameViewportWidgetSlot=function()return {Anchors={}}end
    service={IsValid=live}
    function service:AddWidget(w,slot)
        assert(slot.ZOrder>0 and slot.Anchors.Maximum.X==1 and w.vis==1)
        if reject then return false end
        self.w=w;added=added+1
        return true
    end
    function service:IsWidgetAdded(w)return self.w==w end
    function service:RemoveWidget(w) self.w=nil end
    register("UGameViewportSubsystem")
    UE.USubsystemBlueprintLibrary={GetEngineSubsystem=function(k)
        assert(k=="UGameViewportSubsystem");return service
    end}
    if fallback then
        reject=true
        host=widget();host.RootPanel=widget();host.RootPanel.AddChildToCanvas=live
        if fallback=="viewport list" then
            register("UUserWidget")
            function host:IsInViewport() return true end
            UE.UWidgetBlueprintLibrary={GetAllWidgetsOfClass=function(outer,out,kind,top)
                readHosts=readHosts+1
                assert(top and outer==pc and kind=="UUserWidget")
                return array({host})
            end}
        else
            _SP.UIManager={GetUserWidgetByAssetName=function(_,s)
                readHosts=readHosts+1
                if s=="UMG_Common_BottomPlayerInfo" then return host end
            end}
        end
    end
end
function press(name)
    keys[name]=true;run(1);keys[name]=false;run(1)
end
function menu(i)
    run(60);press("Home")
    for j=2,i do press("Down")end
end
function normal()assert(bone.SpringArmLength==320 and bone.SocketOffset.Y==22)end
function ride()
    local rider=pc.Pawn
    pc.Pawn=makePawn(67)
    rider.parent=pc.Pawn
end

        setup();screen();menu(3);ride();run(60);angle=115;run(45)
        assert(labels["Boost"] and added==1 and removed==0)
        press("Right");normal();angle=86;pc.Pawn=makePawn(85);run(60)
        assert(service.w and added==1 and removed==0);finish()
        has("mount fast back=320.0");has("confirmed=yes")
        has("boost sampled arm=320.0..320.0");has("marks=1 row=3")
\x20\x20\x20\x20""",
    '04 character swap proxy change and frame gap': """
local function live() return true end
local function kind(name) return {GetName=function()return name end} end
local function register(name)
    UE[name]={StaticClass=function() return name end}
end
function setup(mode)
    geometry()
    mgr=pc.PlayerCameraManager
    function mgr:IsValid() return true end
    function mgr:GetWorld() return world end
    function mgr:GetClass() return kind("SPPlayerCameraManager") end
    mgr.PCOwner=pc
    target=makeActor(0,"Camera")
    target.label="SPCameraManagerProxyActor"
    pc.Pawn.label="SPCharacter"
    register("USPCameraGameSystem")
    register("UCameraComponent")
    register("USpringArmComponent")
    local system=makeCamera()
    system.CoreModule=cam.CoreModule
    cam.CoreModule=nil
    function system:GetWorld() return world end
    function system:GetClass() return kind("SPCameraGameSystem") end
    function system:IsA(c) return c=="USPCameraGameSystem" end
    actual=system
    bone=system.CoreModule.OriginCameraBoneInfo
    if mode=="direct" then
        cam=system;_SP.CameraSystem=cam
    elseif mode~="none" then
        setupRegistry()
        function UE.USPGameSystemManager.Get(instance)
            assert(instance==_SP.OwningGameInstance)
            return {GetGameSystem=function(_,cls)
                if cls=="USPCameraGameSystem" then return system end
                if cls=="UNPCFlowManager" then return flow end
            end}
        end
    end
end
function widget()
    local a={IsValid=live,Font={}}
    function a:AddChild(w)
        w.parent=self
        return {SetPosition=live,SetSize=live,SetZOrder=live}
    end
    function a:GetParent()return self.parent end
    function a:SetText(v) assert(type(v)=="string");labels[v]=true end
    function a:SetFont(f) assert(f.Size>0) end
    function a:IsVisible()return self.vis~=2 end
    function a:SetVisibility(v)self.vis=v end
    function a:RemoveFromParent() self.parent=nil;removed=removed+1 end
    a.SetColorAndOpacity=live
    return a
end
function screen(fallback)
    labels,removed,added,uiBuilds,readHosts={},0,0,0,0
    UE.ESlateVisibility={HitTestInvisible=1,Collapsed=2}
    UE.FVector2D=function(x,y) return {X=x,Y=y} end
    UE.FLinearColor=function(...)return {...}end
    UE.FMargin=function()return {}end
    UE.FSlateColor=function()return {}end
    UE.UWidgetLayoutLibrary={
        GetViewportSize=function()return {X=3440,Y=1440}end,
        GetViewportScale=function()return 1.3 end}
    UE.UCanvasPanel,UE.UImage,UE.UTextBlock={},{},{}
    function UE.NewObject(t,host)
        assert(t and host)
        uiBuilds=uiBuilds+1
        return widget()
    end
    UE.FGameViewportWidgetSlot=function()return {Anchors={}}end
    service={IsValid=live}
    function service:AddWidget(w,slot)
        assert(slot.ZOrder>0 and slot.Anchors.Maximum.X==1 and w.vis==1)
        if reject then return false end
        self.w=w;added=added+1
        return true
    end
    function service:IsWidgetAdded(w)return self.w==w end
    function service:RemoveWidget(w) self.w=nil end
    register("UGameViewportSubsystem")
    UE.USubsystemBlueprintLibrary={GetEngineSubsystem=function(k)
        assert(k=="UGameViewportSubsystem");return service
    end}
    if fallback then
        reject=true
        host=widget();host.RootPanel=widget();host.RootPanel.AddChildToCanvas=live
        if fallback=="viewport list" then
            register("UUserWidget")
            function host:IsInViewport() return true end
            UE.UWidgetBlueprintLibrary={GetAllWidgetsOfClass=function(outer,out,kind,top)
                readHosts=readHosts+1
                assert(top and outer==pc and kind=="UUserWidget")
                return array({host})
            end}
        else
            _SP.UIManager={GetUserWidgetByAssetName=function(_,s)
                readHosts=readHosts+1
                if s=="UMG_Common_BottomPlayerInfo" then return host end
            end}
        end
    end
end
function press(name)
    keys[name]=true;run(1);keys[name]=false;run(1)
end
function menu(i)
    run(60);press("Home")
    for j=2,i do press("Down")end
end
function normal()assert(bone.SpringArmLength==320 and bone.SocketOffset.Y==22)end
function ride()
    local rider=pc.Pawn
    pc.Pawn=makePawn(67)
    rider.parent=pc.Pawn
end

        setup();screen();menu(2)
        pc.Pawn=makePawn(87);run(1);mod.OnCoreTick(obj,.6)
        target=makeActor(0,"Camera");target.label="SPCameraManagerProxyActor";run(120)
        assert(service.w and added==1 and removed==0)
        press("Right");normal();solid();finish();has("marks=1 row=2")
\x20\x20\x20\x20""",
    '04 transient viewport visibility loss': """
local function live() return true end
local function kind(name) return {GetName=function()return name end} end
local function register(name)
    UE[name]={StaticClass=function() return name end}
end
function setup(mode)
    geometry()
    mgr=pc.PlayerCameraManager
    function mgr:IsValid() return true end
    function mgr:GetWorld() return world end
    function mgr:GetClass() return kind("SPPlayerCameraManager") end
    mgr.PCOwner=pc
    target=makeActor(0,"Camera")
    target.label="SPCameraManagerProxyActor"
    pc.Pawn.label="SPCharacter"
    register("USPCameraGameSystem")
    register("UCameraComponent")
    register("USpringArmComponent")
    local system=makeCamera()
    system.CoreModule=cam.CoreModule
    cam.CoreModule=nil
    function system:GetWorld() return world end
    function system:GetClass() return kind("SPCameraGameSystem") end
    function system:IsA(c) return c=="USPCameraGameSystem" end
    actual=system
    bone=system.CoreModule.OriginCameraBoneInfo
    if mode=="direct" then
        cam=system;_SP.CameraSystem=cam
    elseif mode~="none" then
        setupRegistry()
        function UE.USPGameSystemManager.Get(instance)
            assert(instance==_SP.OwningGameInstance)
            return {GetGameSystem=function(_,cls)
                if cls=="USPCameraGameSystem" then return system end
                if cls=="UNPCFlowManager" then return flow end
            end}
        end
    end
end
function widget()
    local a={IsValid=live,Font={}}
    function a:AddChild(w)
        w.parent=self
        return {SetPosition=live,SetSize=live,SetZOrder=live}
    end
    function a:GetParent()return self.parent end
    function a:SetText(v) assert(type(v)=="string");labels[v]=true end
    function a:SetFont(f) assert(f.Size>0) end
    function a:IsVisible()return self.vis~=2 end
    function a:SetVisibility(v)self.vis=v end
    function a:RemoveFromParent() self.parent=nil;removed=removed+1 end
    a.SetColorAndOpacity=live
    return a
end
function screen(fallback)
    labels,removed,added,uiBuilds,readHosts={},0,0,0,0
    UE.ESlateVisibility={HitTestInvisible=1,Collapsed=2}
    UE.FVector2D=function(x,y) return {X=x,Y=y} end
    UE.FLinearColor=function(...)return {...}end
    UE.FMargin=function()return {}end
    UE.FSlateColor=function()return {}end
    UE.UWidgetLayoutLibrary={
        GetViewportSize=function()return {X=3440,Y=1440}end,
        GetViewportScale=function()return 1.3 end}
    UE.UCanvasPanel,UE.UImage,UE.UTextBlock={},{},{}
    function UE.NewObject(t,host)
        assert(t and host)
        uiBuilds=uiBuilds+1
        return widget()
    end
    UE.FGameViewportWidgetSlot=function()return {Anchors={}}end
    service={IsValid=live}
    function service:AddWidget(w,slot)
        assert(slot.ZOrder>0 and slot.Anchors.Maximum.X==1 and w.vis==1)
        if reject then return false end
        self.w=w;added=added+1
        return true
    end
    function service:IsWidgetAdded(w)return self.w==w end
    function service:RemoveWidget(w) self.w=nil end
    register("UGameViewportSubsystem")
    UE.USubsystemBlueprintLibrary={GetEngineSubsystem=function(k)
        assert(k=="UGameViewportSubsystem");return service
    end}
    if fallback then
        reject=true
        host=widget();host.RootPanel=widget();host.RootPanel.AddChildToCanvas=live
        if fallback=="viewport list" then
            register("UUserWidget")
            function host:IsInViewport() return true end
            UE.UWidgetBlueprintLibrary={GetAllWidgetsOfClass=function(outer,out,kind,top)
                readHosts=readHosts+1
                assert(top and outer==pc and kind=="UUserWidget")
                return array({host})
            end}
        else
            _SP.UIManager={GetUserWidgetByAssetName=function(_,s)
                readHosts=readHosts+1
                if s=="UMG_Common_BottomPlayerInfo" then return host end
            end}
        end
    end
end
function press(name)
    keys[name]=true;run(1);keys[name]=false;run(1)
end
function menu(i)
    run(60);press("Home")
    for j=2,i do press("Down")end
end
function normal()assert(bone.SpringArmLength==320 and bone.SocketOffset.Y==22)end
function ride()
    local rider=pc.Pawn
    pc.Pawn=makePawn(67)
    rider.parent=pc.Pawn
end

        setup();screen();menu(1);local panel=service.w
        panel.vis=2;run(7);panel.vis=1;run(60)
        assert(service.w==panel and added==1 and removed==0);finish()
\x20\x20\x20\x20""",
    '04 detached viewport recovers without Home': """
local function live() return true end
local function kind(name) return {GetName=function()return name end} end
local function register(name)
    UE[name]={StaticClass=function() return name end}
end
function setup(mode)
    geometry()
    mgr=pc.PlayerCameraManager
    function mgr:IsValid() return true end
    function mgr:GetWorld() return world end
    function mgr:GetClass() return kind("SPPlayerCameraManager") end
    mgr.PCOwner=pc
    target=makeActor(0,"Camera")
    target.label="SPCameraManagerProxyActor"
    pc.Pawn.label="SPCharacter"
    register("USPCameraGameSystem")
    register("UCameraComponent")
    register("USpringArmComponent")
    local system=makeCamera()
    system.CoreModule=cam.CoreModule
    cam.CoreModule=nil
    function system:GetWorld() return world end
    function system:GetClass() return kind("SPCameraGameSystem") end
    function system:IsA(c) return c=="USPCameraGameSystem" end
    actual=system
    bone=system.CoreModule.OriginCameraBoneInfo
    if mode=="direct" then
        cam=system;_SP.CameraSystem=cam
    elseif mode~="none" then
        setupRegistry()
        function UE.USPGameSystemManager.Get(instance)
            assert(instance==_SP.OwningGameInstance)
            return {GetGameSystem=function(_,cls)
                if cls=="USPCameraGameSystem" then return system end
                if cls=="UNPCFlowManager" then return flow end
            end}
        end
    end
end
function widget()
    local a={IsValid=live,Font={}}
    function a:AddChild(w)
        w.parent=self
        return {SetPosition=live,SetSize=live,SetZOrder=live}
    end
    function a:GetParent()return self.parent end
    function a:SetText(v) assert(type(v)=="string");labels[v]=true end
    function a:SetFont(f) assert(f.Size>0) end
    function a:IsVisible()return self.vis~=2 end
    function a:SetVisibility(v)self.vis=v end
    function a:RemoveFromParent() self.parent=nil;removed=removed+1 end
    a.SetColorAndOpacity=live
    return a
end
function screen(fallback)
    labels,removed,added,uiBuilds,readHosts={},0,0,0,0
    UE.ESlateVisibility={HitTestInvisible=1,Collapsed=2}
    UE.FVector2D=function(x,y) return {X=x,Y=y} end
    UE.FLinearColor=function(...)return {...}end
    UE.FMargin=function()return {}end
    UE.FSlateColor=function()return {}end
    UE.UWidgetLayoutLibrary={
        GetViewportSize=function()return {X=3440,Y=1440}end,
        GetViewportScale=function()return 1.3 end}
    UE.UCanvasPanel,UE.UImage,UE.UTextBlock={},{},{}
    function UE.NewObject(t,host)
        assert(t and host)
        uiBuilds=uiBuilds+1
        return widget()
    end
    UE.FGameViewportWidgetSlot=function()return {Anchors={}}end
    service={IsValid=live}
    function service:AddWidget(w,slot)
        assert(slot.ZOrder>0 and slot.Anchors.Maximum.X==1 and w.vis==1)
        if reject then return false end
        self.w=w;added=added+1
        return true
    end
    function service:IsWidgetAdded(w)return self.w==w end
    function service:RemoveWidget(w) self.w=nil end
    register("UGameViewportSubsystem")
    UE.USubsystemBlueprintLibrary={GetEngineSubsystem=function(k)
        assert(k=="UGameViewportSubsystem");return service
    end}
    if fallback then
        reject=true
        host=widget();host.RootPanel=widget();host.RootPanel.AddChildToCanvas=live
        if fallback=="viewport list" then
            register("UUserWidget")
            function host:IsInViewport() return true end
            UE.UWidgetBlueprintLibrary={GetAllWidgetsOfClass=function(outer,out,kind,top)
                readHosts=readHosts+1
                assert(top and outer==pc and kind=="UUserWidget")
                return array({host})
            end}
        else
            _SP.UIManager={GetUserWidgetByAssetName=function(_,s)
                readHosts=readHosts+1
                if s=="UMG_Common_BottomPlayerInfo" then return host end
            end}
        end
    end
end
function press(name)
    keys[name]=true;run(1);keys[name]=false;run(1)
end
function menu(i)
    run(60);press("Home")
    for j=2,i do press("Down")end
end
function normal()assert(bone.SpringArmLength==320 and bone.SocketOffset.Y==22)end
function ride()
    local rider=pc.Pawn
    pc.Pawn=makePawn(67)
    rider.parent=pc.Pawn
end

        setup();screen();menu(3);service.w=nil;run(55)
        assert(service.w and added==2 and removed==1)
        press("Right");finish();has("resumes=1");has("marks=1 row=3")
\x20\x20\x20\x20""",
    '04 hide while paused, return on foot, respect deliberate close': """
local function live() return true end
local function kind(name) return {GetName=function()return name end} end
local function register(name)
    UE[name]={StaticClass=function() return name end}
end
function setup(mode)
    geometry()
    mgr=pc.PlayerCameraManager
    function mgr:IsValid() return true end
    function mgr:GetWorld() return world end
    function mgr:GetClass() return kind("SPPlayerCameraManager") end
    mgr.PCOwner=pc
    target=makeActor(0,"Camera")
    target.label="SPCameraManagerProxyActor"
    pc.Pawn.label="SPCharacter"
    register("USPCameraGameSystem")
    register("UCameraComponent")
    register("USpringArmComponent")
    local system=makeCamera()
    system.CoreModule=cam.CoreModule
    cam.CoreModule=nil
    function system:GetWorld() return world end
    function system:GetClass() return kind("SPCameraGameSystem") end
    function system:IsA(c) return c=="USPCameraGameSystem" end
    actual=system
    bone=system.CoreModule.OriginCameraBoneInfo
    if mode=="direct" then
        cam=system;_SP.CameraSystem=cam
    elseif mode~="none" then
        setupRegistry()
        function UE.USPGameSystemManager.Get(instance)
            assert(instance==_SP.OwningGameInstance)
            return {GetGameSystem=function(_,cls)
                if cls=="USPCameraGameSystem" then return system end
                if cls=="UNPCFlowManager" then return flow end
            end}
        end
    end
end
function widget()
    local a={IsValid=live,Font={}}
    function a:AddChild(w)
        w.parent=self
        return {SetPosition=live,SetSize=live,SetZOrder=live}
    end
    function a:GetParent()return self.parent end
    function a:SetText(v) assert(type(v)=="string");labels[v]=true end
    function a:SetFont(f) assert(f.Size>0) end
    function a:IsVisible()return self.vis~=2 end
    function a:SetVisibility(v)self.vis=v end
    function a:RemoveFromParent() self.parent=nil;removed=removed+1 end
    a.SetColorAndOpacity=live
    return a
end
function screen(fallback)
    labels,removed,added,uiBuilds,readHosts={},0,0,0,0
    UE.ESlateVisibility={HitTestInvisible=1,Collapsed=2}
    UE.FVector2D=function(x,y) return {X=x,Y=y} end
    UE.FLinearColor=function(...)return {...}end
    UE.FMargin=function()return {}end
    UE.FSlateColor=function()return {}end
    UE.UWidgetLayoutLibrary={
        GetViewportSize=function()return {X=3440,Y=1440}end,
        GetViewportScale=function()return 1.3 end}
    UE.UCanvasPanel,UE.UImage,UE.UTextBlock={},{},{}
    function UE.NewObject(t,host)
        assert(t and host)
        uiBuilds=uiBuilds+1
        return widget()
    end
    UE.FGameViewportWidgetSlot=function()return {Anchors={}}end
    service={IsValid=live}
    function service:AddWidget(w,slot)
        assert(slot.ZOrder>0 and slot.Anchors.Maximum.X==1 and w.vis==1)
        if reject then return false end
        self.w=w;added=added+1
        return true
    end
    function service:IsWidgetAdded(w)return self.w==w end
    function service:RemoveWidget(w) self.w=nil end
    register("UGameViewportSubsystem")
    UE.USubsystemBlueprintLibrary={GetEngineSubsystem=function(k)
        assert(k=="UGameViewportSubsystem");return service
    end}
    if fallback then
        reject=true
        host=widget();host.RootPanel=widget();host.RootPanel.AddChildToCanvas=live
        if fallback=="viewport list" then
            register("UUserWidget")
            function host:IsInViewport() return true end
            UE.UWidgetBlueprintLibrary={GetAllWidgetsOfClass=function(outer,out,kind,top)
                readHosts=readHosts+1
                assert(top and outer==pc and kind=="UUserWidget")
                return array({host})
            end}
        else
            _SP.UIManager={GetUserWidgetByAssetName=function(_,s)
                readHosts=readHosts+1
                if s=="UMG_Common_BottomPlayerInfo" then return host end
            end}
        end
    end
end
function press(name)
    keys[name]=true;run(1);keys[name]=false;run(1)
end
function menu(i)
    run(60);press("Home")
    for j=2,i do press("Down")end
end
function normal()assert(bone.SpringArmLength==320 and bone.SocketOffset.Y==22)end
function ride()
    local rider=pc.Pawn
    pc.Pawn=makePawn(67)
    rider.parent=pc.Pawn
end

        setup();screen();menu(2)
        local n,panel=homeReads,service.w;pc.bShowMouseCursor=true;run(3)
        normal();assert(homeReads==n and service.w==(retainCursorPanel and panel or nil))
        local count=retainCursorPanel and 1 or 2
        pc.bShowMouseCursor=false;run(90);assert(added==count and service.w)
        state=2;run(30);assert(not service.w);state=1;run(90);assert(added==count+1)
        press("Home");state=2;run(10);state=1;run(80)
        assert(not service.w and added==count+1);finish();has("row=2")
\x20\x20\x20\x20""",
    '04 lost HUD canvas stays hidden, no key while missing': """
local function live() return true end
local function kind(name) return {GetName=function()return name end} end
local function register(name)
    UE[name]={StaticClass=function() return name end}
end
function setup(mode)
    geometry()
    mgr=pc.PlayerCameraManager
    function mgr:IsValid() return true end
    function mgr:GetWorld() return world end
    function mgr:GetClass() return kind("SPPlayerCameraManager") end
    mgr.PCOwner=pc
    target=makeActor(0,"Camera")
    target.label="SPCameraManagerProxyActor"
    pc.Pawn.label="SPCharacter"
    register("USPCameraGameSystem")
    register("UCameraComponent")
    register("USpringArmComponent")
    local system=makeCamera()
    system.CoreModule=cam.CoreModule
    cam.CoreModule=nil
    function system:GetWorld() return world end
    function system:GetClass() return kind("SPCameraGameSystem") end
    function system:IsA(c) return c=="USPCameraGameSystem" end
    actual=system
    bone=system.CoreModule.OriginCameraBoneInfo
    if mode=="direct" then
        cam=system;_SP.CameraSystem=cam
    elseif mode~="none" then
        setupRegistry()
        function UE.USPGameSystemManager.Get(instance)
            assert(instance==_SP.OwningGameInstance)
            return {GetGameSystem=function(_,cls)
                if cls=="USPCameraGameSystem" then return system end
                if cls=="UNPCFlowManager" then return flow end
            end}
        end
    end
end
function widget()
    local a={IsValid=live,Font={}}
    function a:AddChild(w)
        w.parent=self
        return {SetPosition=live,SetSize=live,SetZOrder=live}
    end
    function a:GetParent()return self.parent end
    function a:SetText(v) assert(type(v)=="string");labels[v]=true end
    function a:SetFont(f) assert(f.Size>0) end
    function a:IsVisible()return self.vis~=2 end
    function a:SetVisibility(v)self.vis=v end
    function a:RemoveFromParent() self.parent=nil;removed=removed+1 end
    a.SetColorAndOpacity=live
    return a
end
function screen(fallback)
    labels,removed,added,uiBuilds,readHosts={},0,0,0,0
    UE.ESlateVisibility={HitTestInvisible=1,Collapsed=2}
    UE.FVector2D=function(x,y) return {X=x,Y=y} end
    UE.FLinearColor=function(...)return {...}end
    UE.FMargin=function()return {}end
    UE.FSlateColor=function()return {}end
    UE.UWidgetLayoutLibrary={
        GetViewportSize=function()return {X=3440,Y=1440}end,
        GetViewportScale=function()return 1.3 end}
    UE.UCanvasPanel,UE.UImage,UE.UTextBlock={},{},{}
    function UE.NewObject(t,host)
        assert(t and host)
        uiBuilds=uiBuilds+1
        return widget()
    end
    UE.FGameViewportWidgetSlot=function()return {Anchors={}}end
    service={IsValid=live}
    function service:AddWidget(w,slot)
        assert(slot.ZOrder>0 and slot.Anchors.Maximum.X==1 and w.vis==1)
        if reject then return false end
        self.w=w;added=added+1
        return true
    end
    function service:IsWidgetAdded(w)return self.w==w end
    function service:RemoveWidget(w) self.w=nil end
    register("UGameViewportSubsystem")
    UE.USubsystemBlueprintLibrary={GetEngineSubsystem=function(k)
        assert(k=="UGameViewportSubsystem");return service
    end}
    if fallback then
        reject=true
        host=widget();host.RootPanel=widget();host.RootPanel.AddChildToCanvas=live
        if fallback=="viewport list" then
            register("UUserWidget")
            function host:IsInViewport() return true end
            UE.UWidgetBlueprintLibrary={GetAllWidgetsOfClass=function(outer,out,kind,top)
                readHosts=readHosts+1
                assert(top and outer==pc and kind=="UUserWidget")
                return array({host})
            end}
        else
            _SP.UIManager={GetUserWidgetByAssetName=function(_,s)
                readHosts=readHosts+1
                if s=="UMG_Common_BottomPlayerInfo" then return host end
            end}
        end
    end
end
function press(name)
    keys[name]=true;run(1);keys[name]=false;run(1)
end
function menu(i)
    run(60);press("Home")
    for j=2,i do press("Down")end
end
function normal()assert(bone.SpringArmLength==320 and bone.SocketOffset.Y==22)end
function ride()
    local rider=pc.Pawn
    pc.Pawn=makePawn(67)
    rider.parent=pc.Pawn
end

        setup();screen(true);menu(2);host.vis=2;run(22);press("Right");host.vis=1;run(140)
        normal();assert(host.RootPanel.vis==nil);finish()
        has("host=HUD");has("marks=0")
\x20\x20\x20\x20""",
    '04 nested HUD uses outer canvas without changing HUD': """
local function live() return true end
local function kind(name) return {GetName=function()return name end} end
local function register(name)
    UE[name]={StaticClass=function() return name end}
end
function setup(mode)
    geometry()
    mgr=pc.PlayerCameraManager
    function mgr:IsValid() return true end
    function mgr:GetWorld() return world end
    function mgr:GetClass() return kind("SPPlayerCameraManager") end
    mgr.PCOwner=pc
    target=makeActor(0,"Camera")
    target.label="SPCameraManagerProxyActor"
    pc.Pawn.label="SPCharacter"
    register("USPCameraGameSystem")
    register("UCameraComponent")
    register("USpringArmComponent")
    local system=makeCamera()
    system.CoreModule=cam.CoreModule
    cam.CoreModule=nil
    function system:GetWorld() return world end
    function system:GetClass() return kind("SPCameraGameSystem") end
    function system:IsA(c) return c=="USPCameraGameSystem" end
    actual=system
    bone=system.CoreModule.OriginCameraBoneInfo
    if mode=="direct" then
        cam=system;_SP.CameraSystem=cam
    elseif mode~="none" then
        setupRegistry()
        function UE.USPGameSystemManager.Get(instance)
            assert(instance==_SP.OwningGameInstance)
            return {GetGameSystem=function(_,cls)
                if cls=="USPCameraGameSystem" then return system end
                if cls=="UNPCFlowManager" then return flow end
            end}
        end
    end
end
function widget()
    local a={IsValid=live,Font={}}
    function a:AddChild(w)
        w.parent=self
        return {SetPosition=live,SetSize=live,SetZOrder=live}
    end
    function a:GetParent()return self.parent end
    function a:SetText(v) assert(type(v)=="string");labels[v]=true end
    function a:SetFont(f) assert(f.Size>0) end
    function a:IsVisible()return self.vis~=2 end
    function a:SetVisibility(v)self.vis=v end
    function a:RemoveFromParent() self.parent=nil;removed=removed+1 end
    a.SetColorAndOpacity=live
    return a
end
function screen(fallback)
    labels,removed,added,uiBuilds,readHosts={},0,0,0,0
    UE.ESlateVisibility={HitTestInvisible=1,Collapsed=2}
    UE.FVector2D=function(x,y) return {X=x,Y=y} end
    UE.FLinearColor=function(...)return {...}end
    UE.FMargin=function()return {}end
    UE.FSlateColor=function()return {}end
    UE.UWidgetLayoutLibrary={
        GetViewportSize=function()return {X=3440,Y=1440}end,
        GetViewportScale=function()return 1.3 end}
    UE.UCanvasPanel,UE.UImage,UE.UTextBlock={},{},{}
    function UE.NewObject(t,host)
        assert(t and host)
        uiBuilds=uiBuilds+1
        return widget()
    end
    UE.FGameViewportWidgetSlot=function()return {Anchors={}}end
    service={IsValid=live}
    function service:AddWidget(w,slot)
        assert(slot.ZOrder>0 and slot.Anchors.Maximum.X==1 and w.vis==1)
        if reject then return false end
        self.w=w;added=added+1
        return true
    end
    function service:IsWidgetAdded(w)return self.w==w end
    function service:RemoveWidget(w) self.w=nil end
    register("UGameViewportSubsystem")
    UE.USubsystemBlueprintLibrary={GetEngineSubsystem=function(k)
        assert(k=="UGameViewportSubsystem");return service
    end}
    if fallback then
        reject=true
        host=widget();host.RootPanel=widget();host.RootPanel.AddChildToCanvas=live
        if fallback=="viewport list" then
            register("UUserWidget")
            function host:IsInViewport() return true end
            UE.UWidgetBlueprintLibrary={GetAllWidgetsOfClass=function(outer,out,kind,top)
                readHosts=readHosts+1
                assert(top and outer==pc and kind=="UUserWidget")
                return array({host})
            end}
        else
            _SP.UIManager={GetUserWidgetByAssetName=function(_,s)
                readHosts=readHosts+1
                if s=="UMG_Common_BottomPlayerInfo" then return host end
            end}
        end
    end
end
function press(name)
    keys[name]=true;run(1);keys[name]=false;run(1)
end
function menu(i)
    run(60);press("Home")
    for j=2,i do press("Down")end
end
function normal()assert(bone.SpringArmLength==320 and bone.SocketOffset.Y==22)end
function ride()
    local rider=pc.Pawn
    pc.Pawn=makePawn(67)
    rider.parent=pc.Pawn
end

        setup();screen(true);host.RootPanel=nil
        local outer=widget();outer.AddChildToCanvas=live;outer:AddChild(host)
        local put=outer.AddChild;local count=0
        function outer:AddChild(w) count=count+1;return put(self,w) end
        menu(4);assert(count==1);press("Right");press("Home");normal()
        assert(host.parent==outer and not outer.vis);finish();has("host=HUD")
\x20\x20\x20\x20""",
    '04 viewport list fallback queried once': """
local function live() return true end
local function kind(name) return {GetName=function()return name end} end
local function register(name)
    UE[name]={StaticClass=function() return name end}
end
function setup(mode)
    geometry()
    mgr=pc.PlayerCameraManager
    function mgr:IsValid() return true end
    function mgr:GetWorld() return world end
    function mgr:GetClass() return kind("SPPlayerCameraManager") end
    mgr.PCOwner=pc
    target=makeActor(0,"Camera")
    target.label="SPCameraManagerProxyActor"
    pc.Pawn.label="SPCharacter"
    register("USPCameraGameSystem")
    register("UCameraComponent")
    register("USpringArmComponent")
    local system=makeCamera()
    system.CoreModule=cam.CoreModule
    cam.CoreModule=nil
    function system:GetWorld() return world end
    function system:GetClass() return kind("SPCameraGameSystem") end
    function system:IsA(c) return c=="USPCameraGameSystem" end
    actual=system
    bone=system.CoreModule.OriginCameraBoneInfo
    if mode=="direct" then
        cam=system;_SP.CameraSystem=cam
    elseif mode~="none" then
        setupRegistry()
        function UE.USPGameSystemManager.Get(instance)
            assert(instance==_SP.OwningGameInstance)
            return {GetGameSystem=function(_,cls)
                if cls=="USPCameraGameSystem" then return system end
                if cls=="UNPCFlowManager" then return flow end
            end}
        end
    end
end
function widget()
    local a={IsValid=live,Font={}}
    function a:AddChild(w)
        w.parent=self
        return {SetPosition=live,SetSize=live,SetZOrder=live}
    end
    function a:GetParent()return self.parent end
    function a:SetText(v) assert(type(v)=="string");labels[v]=true end
    function a:SetFont(f) assert(f.Size>0) end
    function a:IsVisible()return self.vis~=2 end
    function a:SetVisibility(v)self.vis=v end
    function a:RemoveFromParent() self.parent=nil;removed=removed+1 end
    a.SetColorAndOpacity=live
    return a
end
function screen(fallback)
    labels,removed,added,uiBuilds,readHosts={},0,0,0,0
    UE.ESlateVisibility={HitTestInvisible=1,Collapsed=2}
    UE.FVector2D=function(x,y) return {X=x,Y=y} end
    UE.FLinearColor=function(...)return {...}end
    UE.FMargin=function()return {}end
    UE.FSlateColor=function()return {}end
    UE.UWidgetLayoutLibrary={
        GetViewportSize=function()return {X=3440,Y=1440}end,
        GetViewportScale=function()return 1.3 end}
    UE.UCanvasPanel,UE.UImage,UE.UTextBlock={},{},{}
    function UE.NewObject(t,host)
        assert(t and host)
        uiBuilds=uiBuilds+1
        return widget()
    end
    UE.FGameViewportWidgetSlot=function()return {Anchors={}}end
    service={IsValid=live}
    function service:AddWidget(w,slot)
        assert(slot.ZOrder>0 and slot.Anchors.Maximum.X==1 and w.vis==1)
        if reject then return false end
        self.w=w;added=added+1
        return true
    end
    function service:IsWidgetAdded(w)return self.w==w end
    function service:RemoveWidget(w) self.w=nil end
    register("UGameViewportSubsystem")
    UE.USubsystemBlueprintLibrary={GetEngineSubsystem=function(k)
        assert(k=="UGameViewportSubsystem");return service
    end}
    if fallback then
        reject=true
        host=widget();host.RootPanel=widget();host.RootPanel.AddChildToCanvas=live
        if fallback=="viewport list" then
            register("UUserWidget")
            function host:IsInViewport() return true end
            UE.UWidgetBlueprintLibrary={GetAllWidgetsOfClass=function(outer,out,kind,top)
                readHosts=readHosts+1
                assert(top and outer==pc and kind=="UUserWidget")
                return array({host})
            end}
        else
            _SP.UIManager={GetUserWidgetByAssetName=function(_,s)
                readHosts=readHosts+1
                if s=="UMG_Common_BottomPlayerInfo" then return host end
            end}
        end
    end
end
function press(name)
    keys[name]=true;run(1);keys[name]=false;run(1)
end
function menu(i)
    run(60);press("Home")
    for j=2,i do press("Down")end
end
function normal()assert(bone.SpringArmLength==320 and bone.SocketOffset.Y==22)end
function ride()
    local rider=pc.Pawn
    pc.Pawn=makePawn(67)
    rider.parent=pc.Pawn
end

        setup();screen("viewport list");menu(3);press("Right")
        run(50);assert(readHosts==1);press("Home");normal();finish();has("host=screen panel")
\x20\x20\x20\x20""",
    '04 renderer failure does not kill observer or loop': """
local function live() return true end
local function kind(name) return {GetName=function()return name end} end
local function register(name)
    UE[name]={StaticClass=function() return name end}
end
function setup(mode)
    geometry()
    mgr=pc.PlayerCameraManager
    function mgr:IsValid() return true end
    function mgr:GetWorld() return world end
    function mgr:GetClass() return kind("SPPlayerCameraManager") end
    mgr.PCOwner=pc
    target=makeActor(0,"Camera")
    target.label="SPCameraManagerProxyActor"
    pc.Pawn.label="SPCharacter"
    register("USPCameraGameSystem")
    register("UCameraComponent")
    register("USpringArmComponent")
    local system=makeCamera()
    system.CoreModule=cam.CoreModule
    cam.CoreModule=nil
    function system:GetWorld() return world end
    function system:GetClass() return kind("SPCameraGameSystem") end
    function system:IsA(c) return c=="USPCameraGameSystem" end
    actual=system
    bone=system.CoreModule.OriginCameraBoneInfo
    if mode=="direct" then
        cam=system;_SP.CameraSystem=cam
    elseif mode~="none" then
        setupRegistry()
        function UE.USPGameSystemManager.Get(instance)
            assert(instance==_SP.OwningGameInstance)
            return {GetGameSystem=function(_,cls)
                if cls=="USPCameraGameSystem" then return system end
                if cls=="UNPCFlowManager" then return flow end
            end}
        end
    end
end
function widget()
    local a={IsValid=live,Font={}}
    function a:AddChild(w)
        w.parent=self
        return {SetPosition=live,SetSize=live,SetZOrder=live}
    end
    function a:GetParent()return self.parent end
    function a:SetText(v) assert(type(v)=="string");labels[v]=true end
    function a:SetFont(f) assert(f.Size>0) end
    function a:IsVisible()return self.vis~=2 end
    function a:SetVisibility(v)self.vis=v end
    function a:RemoveFromParent() self.parent=nil;removed=removed+1 end
    a.SetColorAndOpacity=live
    return a
end
function screen(fallback)
    labels,removed,added,uiBuilds,readHosts={},0,0,0,0
    UE.ESlateVisibility={HitTestInvisible=1,Collapsed=2}
    UE.FVector2D=function(x,y) return {X=x,Y=y} end
    UE.FLinearColor=function(...)return {...}end
    UE.FMargin=function()return {}end
    UE.FSlateColor=function()return {}end
    UE.UWidgetLayoutLibrary={
        GetViewportSize=function()return {X=3440,Y=1440}end,
        GetViewportScale=function()return 1.3 end}
    UE.UCanvasPanel,UE.UImage,UE.UTextBlock={},{},{}
    function UE.NewObject(t,host)
        assert(t and host)
        uiBuilds=uiBuilds+1
        return widget()
    end
    UE.FGameViewportWidgetSlot=function()return {Anchors={}}end
    service={IsValid=live}
    function service:AddWidget(w,slot)
        assert(slot.ZOrder>0 and slot.Anchors.Maximum.X==1 and w.vis==1)
        if reject then return false end
        self.w=w;added=added+1
        return true
    end
    function service:IsWidgetAdded(w)return self.w==w end
    function service:RemoveWidget(w) self.w=nil end
    register("UGameViewportSubsystem")
    UE.USubsystemBlueprintLibrary={GetEngineSubsystem=function(k)
        assert(k=="UGameViewportSubsystem");return service
    end}
    if fallback then
        reject=true
        host=widget();host.RootPanel=widget();host.RootPanel.AddChildToCanvas=live
        if fallback=="viewport list" then
            register("UUserWidget")
            function host:IsInViewport() return true end
            UE.UWidgetBlueprintLibrary={GetAllWidgetsOfClass=function(outer,out,kind,top)
                readHosts=readHosts+1
                assert(top and outer==pc and kind=="UUserWidget")
                return array({host})
            end}
        else
            _SP.UIManager={GetUserWidgetByAssetName=function(_,s)
                readHosts=readHosts+1
                if s=="UMG_Common_BottomPlayerInfo" then return host end
            end}
        end
    end
end
function press(name)
    keys[name]=true;run(1);keys[name]=false;run(1)
end
function menu(i)
    run(60);press("Home")
    for j=2,i do press("Down")end
end
function normal()assert(bone.SpringArmLength==320 and bone.SocketOffset.Y==22)end
function ride()
    local rider=pc.Pawn
    pc.Pawn=makePawn(67)
    rider.parent=pc.Pawn
end

        setup();screen();menu(2);labels=nil;press("Right");run(300)
        normal();assert(not service.w and added<5);solid();finish();has("state=foot")
\x20\x20\x20\x20""",
    '04 boost range retained without panel': """
local function live() return true end
local function kind(name) return {GetName=function()return name end} end
local function register(name)
    UE[name]={StaticClass=function() return name end}
end
function setup(mode)
    geometry()
    mgr=pc.PlayerCameraManager
    function mgr:IsValid() return true end
    function mgr:GetWorld() return world end
    function mgr:GetClass() return kind("SPPlayerCameraManager") end
    mgr.PCOwner=pc
    target=makeActor(0,"Camera")
    target.label="SPCameraManagerProxyActor"
    pc.Pawn.label="SPCharacter"
    register("USPCameraGameSystem")
    register("UCameraComponent")
    register("USpringArmComponent")
    local system=makeCamera()
    system.CoreModule=cam.CoreModule
    cam.CoreModule=nil
    function system:GetWorld() return world end
    function system:GetClass() return kind("SPCameraGameSystem") end
    function system:IsA(c) return c=="USPCameraGameSystem" end
    actual=system
    bone=system.CoreModule.OriginCameraBoneInfo
    if mode=="direct" then
        cam=system;_SP.CameraSystem=cam
    elseif mode~="none" then
        setupRegistry()
        function UE.USPGameSystemManager.Get(instance)
            assert(instance==_SP.OwningGameInstance)
            return {GetGameSystem=function(_,cls)
                if cls=="USPCameraGameSystem" then return system end
                if cls=="UNPCFlowManager" then return flow end
            end}
        end
    end
end
function widget()
    local a={IsValid=live,Font={}}
    function a:AddChild(w)
        w.parent=self
        return {SetPosition=live,SetSize=live,SetZOrder=live}
    end
    function a:GetParent()return self.parent end
    function a:SetText(v) assert(type(v)=="string");labels[v]=true end
    function a:SetFont(f) assert(f.Size>0) end
    function a:IsVisible()return self.vis~=2 end
    function a:SetVisibility(v)self.vis=v end
    function a:RemoveFromParent() self.parent=nil;removed=removed+1 end
    a.SetColorAndOpacity=live
    return a
end
function screen(fallback)
    labels,removed,added,uiBuilds,readHosts={},0,0,0,0
    UE.ESlateVisibility={HitTestInvisible=1,Collapsed=2}
    UE.FVector2D=function(x,y) return {X=x,Y=y} end
    UE.FLinearColor=function(...)return {...}end
    UE.FMargin=function()return {}end
    UE.FSlateColor=function()return {}end
    UE.UWidgetLayoutLibrary={
        GetViewportSize=function()return {X=3440,Y=1440}end,
        GetViewportScale=function()return 1.3 end}
    UE.UCanvasPanel,UE.UImage,UE.UTextBlock={},{},{}
    function UE.NewObject(t,host)
        assert(t and host)
        uiBuilds=uiBuilds+1
        return widget()
    end
    UE.FGameViewportWidgetSlot=function()return {Anchors={}}end
    service={IsValid=live}
    function service:AddWidget(w,slot)
        assert(slot.ZOrder>0 and slot.Anchors.Maximum.X==1 and w.vis==1)
        if reject then return false end
        self.w=w;added=added+1
        return true
    end
    function service:IsWidgetAdded(w)return self.w==w end
    function service:RemoveWidget(w) self.w=nil end
    register("UGameViewportSubsystem")
    UE.USubsystemBlueprintLibrary={GetEngineSubsystem=function(k)
        assert(k=="UGameViewportSubsystem");return service
    end}
    if fallback then
        reject=true
        host=widget();host.RootPanel=widget();host.RootPanel.AddChildToCanvas=live
        if fallback=="viewport list" then
            register("UUserWidget")
            function host:IsInViewport() return true end
            UE.UWidgetBlueprintLibrary={GetAllWidgetsOfClass=function(outer,out,kind,top)
                readHosts=readHosts+1
                assert(top and outer==pc and kind=="UUserWidget")
                return array({host})
            end}
        else
            _SP.UIManager={GetUserWidgetByAssetName=function(_,s)
                readHosts=readHosts+1
                if s=="UMG_Common_BottomPlayerInfo" then return host end
            end}
        end
    end
end
function press(name)
    keys[name]=true;run(1);keys[name]=false;run(1)
end
function menu(i)
    run(60);press("Home")
    for j=2,i do press("Down")end
end
function normal()assert(bone.SpringArmLength==320 and bone.SocketOffset.Y==22)end
function ride()
    local rider=pc.Pawn
    pc.Pawn=makePawn(67)
    rider.parent=pc.Pawn
end

        setup();screen();ride();angle=115;bone.SpringArmLength=800;bone.SocketOffset.Y=0;run(100)
        bone.SpringArmLength=200;run(55);angle=90;bone.SpringArmLength=400;run(60)
        assert(added==0);finish();has("boost sampled arm=200.0..800.0 last offset=0.0 centered=yes")
        has("mount sampled arm=400.0..400.0")
\x20\x20\x20\x20""",
    '04 FOV alone cannot establish boost': """
local function live() return true end
local function kind(name) return {GetName=function()return name end} end
local function register(name)
    UE[name]={StaticClass=function() return name end}
end
function setup(mode)
    geometry()
    mgr=pc.PlayerCameraManager
    function mgr:IsValid() return true end
    function mgr:GetWorld() return world end
    function mgr:GetClass() return kind("SPPlayerCameraManager") end
    mgr.PCOwner=pc
    target=makeActor(0,"Camera")
    target.label="SPCameraManagerProxyActor"
    pc.Pawn.label="SPCharacter"
    register("USPCameraGameSystem")
    register("UCameraComponent")
    register("USpringArmComponent")
    local system=makeCamera()
    system.CoreModule=cam.CoreModule
    cam.CoreModule=nil
    function system:GetWorld() return world end
    function system:GetClass() return kind("SPCameraGameSystem") end
    function system:IsA(c) return c=="USPCameraGameSystem" end
    actual=system
    bone=system.CoreModule.OriginCameraBoneInfo
    if mode=="direct" then
        cam=system;_SP.CameraSystem=cam
    elseif mode~="none" then
        setupRegistry()
        function UE.USPGameSystemManager.Get(instance)
            assert(instance==_SP.OwningGameInstance)
            return {GetGameSystem=function(_,cls)
                if cls=="USPCameraGameSystem" then return system end
                if cls=="UNPCFlowManager" then return flow end
            end}
        end
    end
end
function widget()
    local a={IsValid=live,Font={}}
    function a:AddChild(w)
        w.parent=self
        return {SetPosition=live,SetSize=live,SetZOrder=live}
    end
    function a:GetParent()return self.parent end
    function a:SetText(v) assert(type(v)=="string");labels[v]=true end
    function a:SetFont(f) assert(f.Size>0) end
    function a:IsVisible()return self.vis~=2 end
    function a:SetVisibility(v)self.vis=v end
    function a:RemoveFromParent() self.parent=nil;removed=removed+1 end
    a.SetColorAndOpacity=live
    return a
end
function screen(fallback)
    labels,removed,added,uiBuilds,readHosts={},0,0,0,0
    UE.ESlateVisibility={HitTestInvisible=1,Collapsed=2}
    UE.FVector2D=function(x,y) return {X=x,Y=y} end
    UE.FLinearColor=function(...)return {...}end
    UE.FMargin=function()return {}end
    UE.FSlateColor=function()return {}end
    UE.UWidgetLayoutLibrary={
        GetViewportSize=function()return {X=3440,Y=1440}end,
        GetViewportScale=function()return 1.3 end}
    UE.UCanvasPanel,UE.UImage,UE.UTextBlock={},{},{}
    function UE.NewObject(t,host)
        assert(t and host)
        uiBuilds=uiBuilds+1
        return widget()
    end
    UE.FGameViewportWidgetSlot=function()return {Anchors={}}end
    service={IsValid=live}
    function service:AddWidget(w,slot)
        assert(slot.ZOrder>0 and slot.Anchors.Maximum.X==1 and w.vis==1)
        if reject then return false end
        self.w=w;added=added+1
        return true
    end
    function service:IsWidgetAdded(w)return self.w==w end
    function service:RemoveWidget(w) self.w=nil end
    register("UGameViewportSubsystem")
    UE.USubsystemBlueprintLibrary={GetEngineSubsystem=function(k)
        assert(k=="UGameViewportSubsystem");return service
    end}
    if fallback then
        reject=true
        host=widget();host.RootPanel=widget();host.RootPanel.AddChildToCanvas=live
        if fallback=="viewport list" then
            register("UUserWidget")
            function host:IsInViewport() return true end
            UE.UWidgetBlueprintLibrary={GetAllWidgetsOfClass=function(outer,out,kind,top)
                readHosts=readHosts+1
                assert(top and outer==pc and kind=="UUserWidget")
                return array({host})
            end}
        else
            _SP.UIManager={GetUserWidgetByAssetName=function(_,s)
                readHosts=readHosts+1
                if s=="UMG_Common_BottomPlayerInfo" then return host end
            end}
        end
    end
end
function press(name)
    keys[name]=true;run(1);keys[name]=false;run(1)
end
function menu(i)
    run(60);press("Home")
    for j=2,i do press("Down")end
end
function normal()assert(bone.SpringArmLength==320 and bone.SocketOffset.Y==22)end
function ride()
    local rider=pc.Pawn
    pc.Pawn=makePawn(67)
    rider.parent=pc.Pawn
end

        setup();screen();ride();angle=115;bone.SocketOffset.Z=40;menu(2)
        normal();finish();has("mount fast back=320.0");has("confirmed=no")
        assert(not report:find("boost sampled",1,true))
\x20\x20\x20\x20""",
    '04 missing data is not zero': """
local function live() return true end
local function kind(name) return {GetName=function()return name end} end
local function register(name)
    UE[name]={StaticClass=function() return name end}
end
function setup(mode)
    geometry()
    mgr=pc.PlayerCameraManager
    function mgr:IsValid() return true end
    function mgr:GetWorld() return world end
    function mgr:GetClass() return kind("SPPlayerCameraManager") end
    mgr.PCOwner=pc
    target=makeActor(0,"Camera")
    target.label="SPCameraManagerProxyActor"
    pc.Pawn.label="SPCharacter"
    register("USPCameraGameSystem")
    register("UCameraComponent")
    register("USpringArmComponent")
    local system=makeCamera()
    system.CoreModule=cam.CoreModule
    cam.CoreModule=nil
    function system:GetWorld() return world end
    function system:GetClass() return kind("SPCameraGameSystem") end
    function system:IsA(c) return c=="USPCameraGameSystem" end
    actual=system
    bone=system.CoreModule.OriginCameraBoneInfo
    if mode=="direct" then
        cam=system;_SP.CameraSystem=cam
    elseif mode~="none" then
        setupRegistry()
        function UE.USPGameSystemManager.Get(instance)
            assert(instance==_SP.OwningGameInstance)
            return {GetGameSystem=function(_,cls)
                if cls=="USPCameraGameSystem" then return system end
                if cls=="UNPCFlowManager" then return flow end
            end}
        end
    end
end
function widget()
    local a={IsValid=live,Font={}}
    function a:AddChild(w)
        w.parent=self
        return {SetPosition=live,SetSize=live,SetZOrder=live}
    end
    function a:GetParent()return self.parent end
    function a:SetText(v) assert(type(v)=="string");labels[v]=true end
    function a:SetFont(f) assert(f.Size>0) end
    function a:IsVisible()return self.vis~=2 end
    function a:SetVisibility(v)self.vis=v end
    function a:RemoveFromParent() self.parent=nil;removed=removed+1 end
    a.SetColorAndOpacity=live
    return a
end
function screen(fallback)
    labels,removed,added,uiBuilds,readHosts={},0,0,0,0
    UE.ESlateVisibility={HitTestInvisible=1,Collapsed=2}
    UE.FVector2D=function(x,y) return {X=x,Y=y} end
    UE.FLinearColor=function(...)return {...}end
    UE.FMargin=function()return {}end
    UE.FSlateColor=function()return {}end
    UE.UWidgetLayoutLibrary={
        GetViewportSize=function()return {X=3440,Y=1440}end,
        GetViewportScale=function()return 1.3 end}
    UE.UCanvasPanel,UE.UImage,UE.UTextBlock={},{},{}
    function UE.NewObject(t,host)
        assert(t and host)
        uiBuilds=uiBuilds+1
        return widget()
    end
    UE.FGameViewportWidgetSlot=function()return {Anchors={}}end
    service={IsValid=live}
    function service:AddWidget(w,slot)
        assert(slot.ZOrder>0 and slot.Anchors.Maximum.X==1 and w.vis==1)
        if reject then return false end
        self.w=w;added=added+1
        return true
    end
    function service:IsWidgetAdded(w)return self.w==w end
    function service:RemoveWidget(w) self.w=nil end
    register("UGameViewportSubsystem")
    UE.USubsystemBlueprintLibrary={GetEngineSubsystem=function(k)
        assert(k=="UGameViewportSubsystem");return service
    end}
    if fallback then
        reject=true
        host=widget();host.RootPanel=widget();host.RootPanel.AddChildToCanvas=live
        if fallback=="viewport list" then
            register("UUserWidget")
            function host:IsInViewport() return true end
            UE.UWidgetBlueprintLibrary={GetAllWidgetsOfClass=function(outer,out,kind,top)
                readHosts=readHosts+1
                assert(top and outer==pc and kind=="UUserWidget")
                return array({host})
            end}
        else
            _SP.UIManager={GetUserWidgetByAssetName=function(_,s)
                readHosts=readHosts+1
                if s=="UMG_Common_BottomPlayerInfo" then return host end
            end}
        end
    end
end
function press(name)
    keys[name]=true;run(1);keys[name]=false;run(1)
end
function menu(i)
    run(60);press("Home")
    for j=2,i do press("Down")end
end
function normal()assert(bone.SpringArmLength==320 and bone.SocketOffset.Y==22)end
function ride()
    local rider=pc.Pawn
    pc.Pawn=makePawn(67)
    rider.parent=pc.Pawn
end

        setup("none");screen();menu(2);press("Right");normal();finish()
        has("via=unresolved");assert(labels["Waiting for camera readings"])
        assert(not report:find("centered=yes",1,true))
\x20\x20\x20\x20""",
    '04 typed and opaque entries remain distinct': """
local function live() return true end
local function kind(name) return {GetName=function()return name end} end
local function register(name)
    UE[name]={StaticClass=function() return name end}
end
function setup(mode)
    geometry()
    mgr=pc.PlayerCameraManager
    function mgr:IsValid() return true end
    function mgr:GetWorld() return world end
    function mgr:GetClass() return kind("SPPlayerCameraManager") end
    mgr.PCOwner=pc
    target=makeActor(0,"Camera")
    target.label="SPCameraManagerProxyActor"
    pc.Pawn.label="SPCharacter"
    register("USPCameraGameSystem")
    register("UCameraComponent")
    register("USpringArmComponent")
    local system=makeCamera()
    system.CoreModule=cam.CoreModule
    cam.CoreModule=nil
    function system:GetWorld() return world end
    function system:GetClass() return kind("SPCameraGameSystem") end
    function system:IsA(c) return c=="USPCameraGameSystem" end
    actual=system
    bone=system.CoreModule.OriginCameraBoneInfo
    if mode=="direct" then
        cam=system;_SP.CameraSystem=cam
    elseif mode~="none" then
        setupRegistry()
        function UE.USPGameSystemManager.Get(instance)
            assert(instance==_SP.OwningGameInstance)
            return {GetGameSystem=function(_,cls)
                if cls=="USPCameraGameSystem" then return system end
                if cls=="UNPCFlowManager" then return flow end
            end}
        end
    end
end
function widget()
    local a={IsValid=live,Font={}}
    function a:AddChild(w)
        w.parent=self
        return {SetPosition=live,SetSize=live,SetZOrder=live}
    end
    function a:GetParent()return self.parent end
    function a:SetText(v) assert(type(v)=="string");labels[v]=true end
    function a:SetFont(f) assert(f.Size>0) end
    function a:IsVisible()return self.vis~=2 end
    function a:SetVisibility(v)self.vis=v end
    function a:RemoveFromParent() self.parent=nil;removed=removed+1 end
    a.SetColorAndOpacity=live
    return a
end
function screen(fallback)
    labels,removed,added,uiBuilds,readHosts={},0,0,0,0
    UE.ESlateVisibility={HitTestInvisible=1,Collapsed=2}
    UE.FVector2D=function(x,y) return {X=x,Y=y} end
    UE.FLinearColor=function(...)return {...}end
    UE.FMargin=function()return {}end
    UE.FSlateColor=function()return {}end
    UE.UWidgetLayoutLibrary={
        GetViewportSize=function()return {X=3440,Y=1440}end,
        GetViewportScale=function()return 1.3 end}
    UE.UCanvasPanel,UE.UImage,UE.UTextBlock={},{},{}
    function UE.NewObject(t,host)
        assert(t and host)
        uiBuilds=uiBuilds+1
        return widget()
    end
    UE.FGameViewportWidgetSlot=function()return {Anchors={}}end
    service={IsValid=live}
    function service:AddWidget(w,slot)
        assert(slot.ZOrder>0 and slot.Anchors.Maximum.X==1 and w.vis==1)
        if reject then return false end
        self.w=w;added=added+1
        return true
    end
    function service:IsWidgetAdded(w)return self.w==w end
    function service:RemoveWidget(w) self.w=nil end
    register("UGameViewportSubsystem")
    UE.USubsystemBlueprintLibrary={GetEngineSubsystem=function(k)
        assert(k=="UGameViewportSubsystem");return service
    end}
    if fallback then
        reject=true
        host=widget();host.RootPanel=widget();host.RootPanel.AddChildToCanvas=live
        if fallback=="viewport list" then
            register("UUserWidget")
            function host:IsInViewport() return true end
            UE.UWidgetBlueprintLibrary={GetAllWidgetsOfClass=function(outer,out,kind,top)
                readHosts=readHosts+1
                assert(top and outer==pc and kind=="UUserWidget")
                return array({host})
            end}
        else
            _SP.UIManager={GetUserWidgetByAssetName=function(_,s)
                readHosts=readHosts+1
                if s=="UMG_Common_BottomPlayerInfo" then return host end
            end}
        end
    end
end
function press(name)
    keys[name]=true;run(1);keys[name]=false;run(1)
end
function menu(i)
    run(60);press("Home")
    for j=2,i do press("Down")end
end
function normal()assert(bone.SpringArmLength==320 and bone.SocketOffset.Y==22)end
function ride()
    local rider=pc.Pawn
    pc.Pawn=makePawn(67)
    rider.parent=pc.Pawn
end

        setup();local row=shot()
        actual.EntryPointConfigMap={{EPConfig_V2={StateConfig=row,
                ScriptStruct={GetName=function()return "SPExploreCameraStateEntryPointConfigStruct" end}}},{}}
        run(90);finish()
        has("system 2/2 wrapped=1 ladders=1");has("typed=1 explore=1 speed=0 opaque=1 shots=1 nested=1")
        assert(row.DefaultCamera.SpringLength==220)
\x20\x20\x20\x20""",
    '04 camera readings follow the active arm when present': """
local function live() return true end
local function kind(name) return {GetName=function()return name end} end
local function register(name)
    UE[name]={StaticClass=function() return name end}
end
function setup(mode)
    geometry()
    mgr=pc.PlayerCameraManager
    function mgr:IsValid() return true end
    function mgr:GetWorld() return world end
    function mgr:GetClass() return kind("SPPlayerCameraManager") end
    mgr.PCOwner=pc
    target=makeActor(0,"Camera")
    target.label="SPCameraManagerProxyActor"
    pc.Pawn.label="SPCharacter"
    register("USPCameraGameSystem")
    register("UCameraComponent")
    register("USpringArmComponent")
    local system=makeCamera()
    system.CoreModule=cam.CoreModule
    cam.CoreModule=nil
    function system:GetWorld() return world end
    function system:GetClass() return kind("SPCameraGameSystem") end
    function system:IsA(c) return c=="USPCameraGameSystem" end
    actual=system
    bone=system.CoreModule.OriginCameraBoneInfo
    if mode=="direct" then
        cam=system;_SP.CameraSystem=cam
    elseif mode~="none" then
        setupRegistry()
        function UE.USPGameSystemManager.Get(instance)
            assert(instance==_SP.OwningGameInstance)
            return {GetGameSystem=function(_,cls)
                if cls=="USPCameraGameSystem" then return system end
                if cls=="UNPCFlowManager" then return flow end
            end}
        end
    end
end
function widget()
    local a={IsValid=live,Font={}}
    function a:AddChild(w)
        w.parent=self
        return {SetPosition=live,SetSize=live,SetZOrder=live}
    end
    function a:GetParent()return self.parent end
    function a:SetText(v) assert(type(v)=="string");labels[v]=true end
    function a:SetFont(f) assert(f.Size>0) end
    function a:IsVisible()return self.vis~=2 end
    function a:SetVisibility(v)self.vis=v end
    function a:RemoveFromParent() self.parent=nil;removed=removed+1 end
    a.SetColorAndOpacity=live
    return a
end
function screen(fallback)
    labels,removed,added,uiBuilds,readHosts={},0,0,0,0
    UE.ESlateVisibility={HitTestInvisible=1,Collapsed=2}
    UE.FVector2D=function(x,y) return {X=x,Y=y} end
    UE.FLinearColor=function(...)return {...}end
    UE.FMargin=function()return {}end
    UE.FSlateColor=function()return {}end
    UE.UWidgetLayoutLibrary={
        GetViewportSize=function()return {X=3440,Y=1440}end,
        GetViewportScale=function()return 1.3 end}
    UE.UCanvasPanel,UE.UImage,UE.UTextBlock={},{},{}
    function UE.NewObject(t,host)
        assert(t and host)
        uiBuilds=uiBuilds+1
        return widget()
    end
    UE.FGameViewportWidgetSlot=function()return {Anchors={}}end
    service={IsValid=live}
    function service:AddWidget(w,slot)
        assert(slot.ZOrder>0 and slot.Anchors.Maximum.X==1 and w.vis==1)
        if reject then return false end
        self.w=w;added=added+1
        return true
    end
    function service:IsWidgetAdded(w)return self.w==w end
    function service:RemoveWidget(w) self.w=nil end
    register("UGameViewportSubsystem")
    UE.USubsystemBlueprintLibrary={GetEngineSubsystem=function(k)
        assert(k=="UGameViewportSubsystem");return service
    end}
    if fallback then
        reject=true
        host=widget();host.RootPanel=widget();host.RootPanel.AddChildToCanvas=live
        if fallback=="viewport list" then
            register("UUserWidget")
            function host:IsInViewport() return true end
            UE.UWidgetBlueprintLibrary={GetAllWidgetsOfClass=function(outer,out,kind,top)
                readHosts=readHosts+1
                assert(top and outer==pc and kind=="UUserWidget")
                return array({host})
            end}
        else
            _SP.UIManager={GetUserWidgetByAssetName=function(_,s)
                readHosts=readHosts+1
                if s=="UMG_Common_BottomPlayerInfo" then return host end
            end}
        end
    end
end
function press(name)
    keys[name]=true;run(1);keys[name]=false;run(1)
end
function menu(i)
    run(60);press("Home")
    for j=2,i do press("Down")end
end
function normal()assert(bone.SpringArmLength==320 and bone.SocketOffset.Y==22)end
function ride()
    local rider=pc.Pawn
    pc.Pawn=makePawn(67)
    rider.parent=pc.Pawn
end

        setup("none");screen();local camPart=widget();arm=widget()
        function arm:IsActive()return true end
        camPart.IsActive=arm.IsActive
        function arm:GetOwner()return target end
        camPart.GetOwner=arm.GetOwner
        arm.SocketOffset={X=0,Y=70,Z=20};arm.TargetArmLength=270
        function camPart:GetAttachParent()return arm end
        function target:K2_GetComponentsByClass(k)
            return array({k=="UCameraComponent" and camPart or arm})
        end
        menu(2);press("Right");assert(arm.TargetArmLength==270);finish();has("via=view arm")
\x20\x20\x20\x20""",
}

menu.FIXTURE = """
local function live() return true end
local function kind(name) return {GetName=function()return name end} end
local function register(name)
    UE[name]={StaticClass=function() return name end}
end
function setup(mode)
    geometry()
    mgr=pc.PlayerCameraManager
    function mgr:IsValid() return true end
    function mgr:GetWorld() return world end
    function mgr:GetClass() return kind("SPPlayerCameraManager") end
    mgr.PCOwner=pc
    target=makeActor(0,"Camera")
    target.label="SPCameraManagerProxyActor"
    pc.Pawn.label="SPCharacter"
    register("USPCameraGameSystem")
    register("UCameraComponent")
    register("USpringArmComponent")
    local system=makeCamera()
    system.CoreModule=cam.CoreModule
    cam.CoreModule=nil
    function system:GetWorld() return world end
    function system:GetClass() return kind("SPCameraGameSystem") end
    function system:IsA(c) return c=="USPCameraGameSystem" end
    actual=system
    bone=system.CoreModule.OriginCameraBoneInfo
    if mode=="direct" then
        cam=system;_SP.CameraSystem=cam
    elseif mode~="none" then
        setupRegistry()
        function UE.USPGameSystemManager.Get(instance)
            assert(instance==_SP.OwningGameInstance)
            return {GetGameSystem=function(_,cls)
                if cls=="USPCameraGameSystem" then return system end
                if cls=="UNPCFlowManager" then return flow end
            end}
        end
    end
end
function widget()
    local a={IsValid=live,Font={}}
    function a:AddChild(w)
        w.parent=self
        return {SetPosition=live,SetSize=live,SetZOrder=live}
    end
    function a:GetParent()return self.parent end
    function a:SetText(v) assert(type(v)=="string");labels[v]=true end
    function a:SetFont(f) assert(f.Size>0) end
    function a:IsVisible()return self.vis~=2 end
    function a:SetVisibility(v)self.vis=v end
    function a:RemoveFromParent() self.parent=nil;removed=removed+1 end
    a.SetColorAndOpacity=live
    return a
end
function screen(fallback)
    labels,removed,added,uiBuilds,readHosts={},0,0,0,0
    UE.ESlateVisibility={HitTestInvisible=1,Collapsed=2}
    UE.FVector2D=function(x,y) return {X=x,Y=y} end
    UE.FLinearColor=function(...)return {...}end
    UE.FMargin=function()return {}end
    UE.FSlateColor=function()return {}end
    UE.UWidgetLayoutLibrary={
        GetViewportSize=function()return {X=3440,Y=1440}end,
        GetViewportScale=function()return 1.3 end}
    UE.UCanvasPanel,UE.UImage,UE.UTextBlock={},{},{}
    function UE.NewObject(t,host)
        assert(t and host)
        uiBuilds=uiBuilds+1
        return widget()
    end
    UE.FGameViewportWidgetSlot=function()return {Anchors={}}end
    service={IsValid=live}
    function service:AddWidget(w,slot)
        assert(slot.ZOrder>0 and slot.Anchors.Maximum.X==1 and w.vis==1)
        if reject then return false end
        self.w=w;added=added+1
        return true
    end
    function service:IsWidgetAdded(w)return self.w==w end
    function service:RemoveWidget(w) self.w=nil end
    register("UGameViewportSubsystem")
    UE.USubsystemBlueprintLibrary={GetEngineSubsystem=function(k)
        assert(k=="UGameViewportSubsystem");return service
    end}
    if fallback then
        reject=true
        host=widget();host.RootPanel=widget();host.RootPanel.AddChildToCanvas=live
        if fallback=="viewport list" then
            register("UUserWidget")
            function host:IsInViewport() return true end
            UE.UWidgetBlueprintLibrary={GetAllWidgetsOfClass=function(outer,out,kind,top)
                readHosts=readHosts+1
                assert(top and outer==pc and kind=="UUserWidget")
                return array({host})
            end}
        else
            _SP.UIManager={GetUserWidgetByAssetName=function(_,s)
                readHosts=readHosts+1
                if s=="UMG_Common_BottomPlayerInfo" then return host end
            end}
        end
    end
end
function press(name)
    keys[name]=true;run(1);keys[name]=false;run(1)
end
function menu(i)
    run(60);press("Home")
    for j=2,i do press("Down")end
end
function normal()assert(bone.SpringArmLength==320 and bone.SocketOffset.Y==22)end
function ride()
    local rider=pc.Pawn
    pc.Pawn=makePawn(67)
    rider.parent=pc.Pawn
end
"""

survey.CASES = {
    'normal wheel ladder and independent mount': b"""
        wheelInput()
        local f=pc.Pawn
        axis=1;run(1);axis=0;run(1)
        pc.Pawn=makePawn(67)
        axis=-2;run(1);axis=0;run(25)
        pc.Pawn=f;run(1);finish()
        has("foot in=1 out=0 simulated=280")
        has("mount in=0 out=2 simulated=560")
        clear()
\x20\x20\x20\x20""",
    'wheel buttons with no axis and no double count': b"""
        wheelInput();axis=1;button="MouseScrollUp";run(1)
        pc.GetInputAnalogKeyState=nil;button="MouseScrollDown";run(1)
        button=nil;run(2);finish()
        has("foot in=1 out=1 simulated=320 axis=unavailable buttons=readable source=buttons")
\x20\x20\x20\x20""",
    'no wheel input when paused': b"""
        wheelInput();axis=1;observe=true;run(5);observe=false
        state=2;run(5);state=1;pc.bShowMouseCursor=true;run(5)
        pc.bShowMouseCursor=false;pc.bCinematicMode=true;run(5)
        pc.bCinematicMode=false;remote=true;run(5);remote=false
        assert(reads==0);axis=0;run(3);solid();finish();has("foot in=0 out=0")
\x20\x20\x20\x20""",
    'opaque or malformed maps and missing input': b"""
        cam.EntryPointConfigMap=setmetatable({},{__pairs=function()error("opaque")end})
        pc.Pawn.label="SPCharacter"
        pc.Pawn.CameraProxyComponent={CameraEntryPointData={EPConfigs={{EPConfig_V2={}}}},
                                      EntryPointConfigMap={Num=function()return 10000 end}}
        run(45);solid();finish()
        has("asset 1/1 wrapped=1 ladders=0 zoom=0")
        has("player unavailable system cannot iterate")
        has("axis=unavailable buttons=unavailable")
\x20\x20\x20\x20""",
    'camera geometry and readable ladder are unchanged': b"""
        local bone={SpringArmLength=220,SocketOffset={Y=70,Z=-35}}
        cam.CoreModule={OriginCameraBoneInfo=bone,SpringArmCalculationUnit={CurrentSpringArm={TargetArmLength=222}}}
        local cfg=shot()
        cam.EntryPointConfigMap={cfg}
        function pc:GetViewTarget()return self.Pawn end
        function pc.PlayerCameraManager:GetFOVAngle()return 90 end
        function pc.PlayerCameraManager:GetCameraRotation()return {Pitch=-30}end
        run(40);finish()
        has("route=pawn fov=90.0 pitch=-30.0 distance=312.0 arm=220.0 side=70.0 height=-35.0 spring=222.0")
        has("system 1/1 wrapped=0 ladders=1")
        assert(bone.SpringArmLength==220 and bone.SocketOffset.Y==70 and cfg.DefaultCamera.SpringLength==220)
\x20\x20\x20\x20""",
    'real Camera+ body classifier, no mesh edits': b"""
        UE.UMeshComponent={StaticClass=function() return "mesh" end}
        local old=pc.Pawn.K2_GetComponentsByClass
        local function mesh(name)
            return {GetOwner=function()return pc.Pawn end,bOwnerNoSee=false,bHiddenInGame=false,
                    GetFName=function()return {ToString=function()return name end}end}
        end
        local list={mesh("Hair_01"),mesh("CharacterMesh0"),mesh("Face"),mesh("Boots_2")}
        function pc.Pawn:K2_GetComponentsByClass(k)
            if k=="mesh" then return array(list)end
            return old(self,k)
        end
        run(60);finish()
        has("owned=4/4 visibility flags=4 body candidates=2")
        for _,m in ipairs(list)do assert(not m.bHiddenInGame and not m.bOwnerNoSee) end
        assert(not report:find("Hair") and not report:find("CharacterMesh"))
\x20\x20\x20\x20""",
    'save failure cannot interrupt navigation': b"""
        brokenSave=true;run(180);solid();assert(surveyWrites==0);finish();clear()
\x20\x20\x20\x20""",
    'limited reporting, retain a wide-angle mount sample after dismount': b"""
        local foot=pc.Pawn;pc.Pawn=makePawn(67)
        function pc.PlayerCameraManager:GetFOVAngle()return 115 end
        run(120);pc.Pawn=foot;pc.PlayerCameraManager.GetFOVAngle=nil
        run(600);assert(surveyWrites<=6);finish();has("mount FOV >= 100");has("fov=115.0")
\x20\x20\x20\x20""",
    'unknown pawn gets no simulated zoom': b"""
        pc.Pawn=makePawn(100);wheelInput();axis=1;run(2);finish()
        has("unknown in=2 out=0 simulated=0")
\x20\x20\x20\x20""",
    'UnLua GetName and empty camera struct regression': b"""
        pc.Pawn=makePawn(84)
        local empty=shot();empty.DefaultCamera.SpringLength=0
        cam.EntryPointConfigMap={empty}
        local body=owned()
        function body:GetName()return "CharacterMesh0" end
        components({UMeshComponent={body}})
        run(120);solid();finish();clear()
        has("system 1/1 wrapped=0 ladders=0 zoom=1 invalid=1")
        has("body candidates=1 checked=1 name=1 fname=0 kismet=0")
\x20\x20\x20\x20""",
    'multiple name sources, missing names and face exclusions': b"""
        local boots,hair,neck,hidden,other=owned(),owned(),owned(),owned(),owned()
        function boots:GetName() error("unavailable") end
        function hair:GetName()return "Hair_Body" end
        function hair:GetFName()return "Legs" end
        function neck:GetFName()return "Body_Neck" end
        function other:GetOwner()return walker end
        UE.UKismetSystemLibrary={GetObjectName=function(m)
            if m==boots then return "Boots_2" end
            if m==hidden then error("no name") end
        end}
        components({UMeshComponent={boots,hair,neck,hidden,other}})
        run(60);finish()
        has("owned=4/5 visibility flags=4 body candidates=1 checked=5 name=1 fname=1 kismet=1")
        assert(not report:find("Boots") and not report:find("Hair") and not report:find("Neck"))
\x20\x20\x20\x20""",
    'bounded mesh name reads': b"""
        local meshes,calls={},0
        for i=1,80 do
            meshes[i]=owned()
            meshes[i].GetName=function()calls=calls+1;return "Head" end
        end
        components({UMeshComponent=meshes})
        run(450);finish();assert(calls==32);has("body candidates=0 checked=32")
\x20\x20\x20\x20""",
    'map keys fallback with wrapper and movement entry': b"""
        local rows={a={EPConfig_V2=shot()},b={StateConfigMap={}},c={EPConfig_V2={}}}
        local finds=0
        cam.EntryPointConfigMap=setmetatable({
            Num=function()return 3 end,Keys=function()return array({"b","a","c"})end,
            FindRef=function(_,key)finds=finds+1;return rows[key]end
        },{__pairs=function()error("iterator not supported")end})
        pc.Pawn=makePawn(82)
        run(60);solid();finish();assert(finds==3)
        has("system 3/3 wrapped=2 ladders=1 zoom=1 invalid=0 movement=1 via=keys")
\x20\x20\x20\x20""",
    'camera sanity bounds and missing values': b"""
        local rows={}
        for i=1,7 do rows[i]=shot() end
        rows[1].DefaultCamera.SpringLength=5001
        rows[2].ZoomCfg.CloseCamera.SocketOffset.Y=-500
        rows[3].ZoomCfg.MidCamera=nil
        rows[4].DefaultCamera.SpringLength=0/0
        rows[5].ZoomCfg.bZoomEnabled=false
        rows[6].ZoomCfg.CloseCamera.SpringLength=-1
        cam.EntryPointConfigMap=rows;pc.Pawn=makePawn(78)
        run(60);finish()
        has("system 7/7 wrapped=0 ladders=1 zoom=7 invalid=5")
\x20\x20\x20\x20""",
    'direct local camera on active spring and camera-space offsets': b"""
        local bone,arm=geometry()
        local camera=owned()
        function camera:GetAttachParent()return arm end
        components({UCameraComponent={camera},USpringArmComponent={arm}})
        target=pc.Pawn;heading=90;eyeX=22;eyeY=-320;blocked=true
        run(60);finish()
        has("foot view route=pawn")
        has("back=320.0 lateral=10.0 rise=50.0 collision=true")
        has("camera=one arm=one pair=attached unit=same")
        assert(bone.SpringArmLength==320)
\x20\x20\x20\x20""",
    'foreign or multiple active components cannot identify a pair': b"""
        local _,arm=geometry()
        local foreign=owned()
        function foreign:GetOwner()return walker end
        components({UCameraComponent={owned(),owned()},USpringArmComponent={arm,foreign}})
        run(60);finish();has("camera=multiple arm=one pair=unconfirmed unit=same")
\x20\x20\x20\x20""",
    'wheel and pose measurements are independent': b"""
        geometry();wheelInput();run(35);axis=3;run(1);axis=0
        eyeX=-238;blocked=true;run(50);finish()
        has("foot in=3 out=0 simulated=200")
        has("last scroll in route=proxy armDelta=0.0 backDelta=-70.0 fovDelta=0.0 collision=false/true")
\x20\x20\x20\x20""",
    'no scroll comparison across a switch, pause, route change or long tick': b"""
        geometry();wheelInput()
        local function scroll()run(30);axis=-1;run(1);axis=0 end
        scroll();pc.Pawn=makePawn(87);run(60)
        scroll();pauseGame();resumeGame();run(60)
        scroll();target=walker;run(60);target=nil
        scroll();mod.OnCoreTick(obj,0.5);run(60);finish()
        has("foot visits=3 last scroll no complete scroll sample")
\x20\x20\x20\x20""",
    'a replacement proxy with the same class must start fresh': b"""
        geometry();wheelInput();run(40);axis=3;run(1);axis=0
        target={GetClass=function()return {GetName=function()return "SPCameraManagerProxyActor" end}end}
        eyeX=-90;run(60);finish()
        has("foot view route=proxy");has("foot visits=1 last scroll no complete scroll sample")
\x20\x20\x20\x20""",
    'menu interruption cannot carry the wheel burst into mounted play': b"""
        geometry();wheelInput();run(35);axis=1;run(1);axis=0
        pc.bShowMouseCursor=true;run(15)
        pc.Pawn=makePawn(67);pc.bShowMouseCursor=false;run(60)
        axis=-1;run(1);axis=0;eyeX=-348;run(60)
        solid();finish();clear()
        has("foot in=1 out=0 simulated=280")
        has("foot visits=1 last scroll no complete scroll sample")
        has("mount in=0 out=1 simulated=520")
        has("mount visits=1 last scroll out route=proxy armDelta=0.0 backDelta=40.0")
\x20\x20\x20\x20""",
    'bounded reads and writes at 144 ticks per second': b"""
        geometry();wheelInput()
        local frames,scans=0,0
        local body=owned()
        function body:GetName()scans=scans+1;return "Boots" end
        components({UMeshComponent={body}})
        local old=pc.GetViewTarget
        function pc:GetViewTarget()frames=frames+1;return old(self)end
        for i=1,4320 do
            eyeX=-308+i/90
            mod.OnCoreTick(obj,1/144)
        end
        solid();finish();clear()
        assert(frames>=115 and frames<=121 and scans==4 and surveyWrites<=16)
        has("foot visits=1 last scroll no complete scroll sample")
\x20\x20\x20\x20""",
    'wide view alone does not count as a steady flight signature': b"""
        pc.Pawn=makePawn(67)
        local bone=geometry();angle=115;bone.SocketOffset.X=1
        run(60);bone.SocketOffset.X=0;run(5);finish()
        has("mount FOV >= 100")
        assert(not report:find("steady 115"))
\x20\x20\x20\x20""",
    'two matching flight views survive dismount': b"""
        pc.Pawn=makePawn(67);geometry();angle=115;run(60)
        pc.Pawn=makePawn(85);angle=85;run(60);finish()
        has("mount steady 115 deg signature route=proxy fov=115.0")
\x20\x20\x20\x20""",
    'UE keys loaded after the first frame': b"""
        wheelInput();UE.FKey=nil;run(60)
        UE.EKeys.MouseWheelAxis={KeyName="MouseWheelAxis"}
        run(450);axis=-2;run(1);axis=0;run(10);finish()
        has("foot in=0 out=2 simulated=400 axis=readable")
\x20\x20\x20\x20""",
    'step parity across both limits and direction changes': b"""
        wheelInput()
        for _,mode in ipairs({"foot","mount"}) do
            pc.Pawn=makePawn(mode=="foot" and 87 or 67)
            local target=mode=="foot" and 320 or 480
            local nearest=mode=="foot" and 40 or 200
            for _,amount in ipairs({1,3,4,12,12,-1,-5,-11,-12,1,5}) do
                axis=amount;run(1);axis=0;run(125)
                for i=1,math.abs(amount) do target=math.max(nearest,step(target,amount>0 and -1 or 1,2)) end
                assert(report:match(mode.." in=%d+ out=%d+ simulated=(%d+)")==tostring(target),report)
            end
        end
        finish()
\x20\x20\x20\x20""",
    'foot, menu, mount and combat at 30 Hz': b"""local hz=30

        setupRegistry();geometry();wheelInput()
        local rider,mount=pc.Pawn,makePawn(67)
        local viewCalls,view=0,pc.GetViewTarget
        function pc:GetViewTarget()viewCalls=viewCalls+1;return view(self)end
        local function ticks(n)
            for i=1,n do mod.OnCoreTick(obj,1/hz) end
        end
        local function scroll(n)
            axis=n;ticks(1);axis=0;ticks(hz)
        end
        for lap=1,5 do
            pc.Pawn=rider;angle=85;ticks(hz);scroll(3);scroll(-3);solid()
            pc.bShowMouseCursor=true;axis=4;ticks(hz);clear()
            pc.bShowMouseCursor=false;axis=0
            pc.Pawn=mount;angle=115;ticks(hz);scroll(7);scroll(-7);solid()
            state=2;axis=-3;ticks(hz);clear();axis=0;state=1
        end
        pc.Pawn=rider;angle=85;ticks(hz)
        solid();finish();clear()
        has("foot in=15 out=15 simulated=320")
        has("mount in=35 out=35 simulated=480")
        assert(surveyWrites<=23 and viewCalls<=178)
\x20\x20\x20\x20""",
    'foot, menu, mount and combat at 60 Hz': b"""local hz=60

        setupRegistry();geometry();wheelInput()
        local rider,mount=pc.Pawn,makePawn(67)
        local viewCalls,view=0,pc.GetViewTarget
        function pc:GetViewTarget()viewCalls=viewCalls+1;return view(self)end
        local function ticks(n)
            for i=1,n do mod.OnCoreTick(obj,1/hz) end
        end
        local function scroll(n)
            axis=n;ticks(1);axis=0;ticks(hz)
        end
        for lap=1,5 do
            pc.Pawn=rider;angle=85;ticks(hz);scroll(3);scroll(-3);solid()
            pc.bShowMouseCursor=true;axis=4;ticks(hz);clear()
            pc.bShowMouseCursor=false;axis=0
            pc.Pawn=mount;angle=115;ticks(hz);scroll(7);scroll(-7);solid()
            state=2;axis=-3;ticks(hz);clear();axis=0;state=1
        end
        pc.Pawn=rider;angle=85;ticks(hz)
        solid();finish();clear()
        has("foot in=15 out=15 simulated=320")
        has("mount in=35 out=35 simulated=480")
        assert(surveyWrites<=23 and viewCalls<=178)
\x20\x20\x20\x20""",
    'foot, menu, mount and combat at 120 Hz': b"""local hz=120

        setupRegistry();geometry();wheelInput()
        local rider,mount=pc.Pawn,makePawn(67)
        local viewCalls,view=0,pc.GetViewTarget
        function pc:GetViewTarget()viewCalls=viewCalls+1;return view(self)end
        local function ticks(n)
            for i=1,n do mod.OnCoreTick(obj,1/hz) end
        end
        local function scroll(n)
            axis=n;ticks(1);axis=0;ticks(hz)
        end
        for lap=1,5 do
            pc.Pawn=rider;angle=85;ticks(hz);scroll(3);scroll(-3);solid()
            pc.bShowMouseCursor=true;axis=4;ticks(hz);clear()
            pc.bShowMouseCursor=false;axis=0
            pc.Pawn=mount;angle=115;ticks(hz);scroll(7);scroll(-7);solid()
            state=2;axis=-3;ticks(hz);clear();axis=0;state=1
        end
        pc.Pawn=rider;angle=85;ticks(hz)
        solid();finish();clear()
        has("foot in=15 out=15 simulated=320")
        has("mount in=35 out=35 simulated=480")
        assert(surveyWrites<=23 and viewCalls<=178)
\x20\x20\x20\x20""",
    'foot, menu, mount and combat at 144 Hz': b"""local hz=144

        setupRegistry();geometry();wheelInput()
        local rider,mount=pc.Pawn,makePawn(67)
        local viewCalls,view=0,pc.GetViewTarget
        function pc:GetViewTarget()viewCalls=viewCalls+1;return view(self)end
        local function ticks(n)
            for i=1,n do mod.OnCoreTick(obj,1/hz) end
        end
        local function scroll(n)
            axis=n;ticks(1);axis=0;ticks(hz)
        end
        for lap=1,5 do
            pc.Pawn=rider;angle=85;ticks(hz);scroll(3);scroll(-3);solid()
            pc.bShowMouseCursor=true;axis=4;ticks(hz);clear()
            pc.bShowMouseCursor=false;axis=0
            pc.Pawn=mount;angle=115;ticks(hz);scroll(7);scroll(-7);solid()
            state=2;axis=-3;ticks(hz);clear();axis=0;state=1
        end
        pc.Pawn=rider;angle=85;ticks(hz)
        solid();finish();clear()
        has("foot in=15 out=15 simulated=320")
        has("mount in=35 out=35 simulated=480")
        assert(surveyWrites<=23 and viewCalls<=178)
\x20\x20\x20\x20""",
    'foot, menu, mount and combat at 240 Hz': b"""local hz=240

        setupRegistry();geometry();wheelInput()
        local rider,mount=pc.Pawn,makePawn(67)
        local viewCalls,view=0,pc.GetViewTarget
        function pc:GetViewTarget()viewCalls=viewCalls+1;return view(self)end
        local function ticks(n)
            for i=1,n do mod.OnCoreTick(obj,1/hz) end
        end
        local function scroll(n)
            axis=n;ticks(1);axis=0;ticks(hz)
        end
        for lap=1,5 do
            pc.Pawn=rider;angle=85;ticks(hz);scroll(3);scroll(-3);solid()
            pc.bShowMouseCursor=true;axis=4;ticks(hz);clear()
            pc.bShowMouseCursor=false;axis=0
            pc.Pawn=mount;angle=115;ticks(hz);scroll(7);scroll(-7);solid()
            state=2;axis=-3;ticks(hz);clear();axis=0;state=1
        end
        pc.Pawn=rider;angle=85;ticks(hz)
        solid();finish();clear()
        has("foot in=15 out=15 simulated=320")
        has("mount in=35 out=35 simulated=480")
        assert(surveyWrites<=23 and viewCalls<=178)
\x20\x20\x20\x20""",
}

survey.CAPTURE = b"""
-- The original fixture counts all input as unexpected. Separate the five
-- survey keys and retain its guard against any other key or preference read.
local baseInput=pc.IsInputKeyDown
homeReads,arrowReads=0,0
function pc:IsInputKeyDown(k)
    if k.KeyName=="Home" then homeReads=homeReads+1
    elseif k.KeyName=="Up" or k.KeyName=="Down" or k.KeyName=="Left" or k.KeyName=="Right" then
        arrowReads=arrowReads+1
    else return baseInput(self,k) end
    return keys[k.KeyName]==true
end
local save=_SP.LoadManager.SaveStringToFile
surveyWrites,reads=0,0
function _SP.LoadManager:SaveStringToFile(path,text,dir)
    if path=="DragoHorse_CameraPlusSurvey.txt" then
        assert(dir==1)
        if brokenSave then error("disk") end
        report=text
        surveyWrites=surveyWrites+1
        return true
    end
    return save(self,path,text,dir)
end
function has(s) assert(report and report:find(s,1,true),report or "no survey") end
function wheelInput()
    function pc:GetInputAnalogKeyState(k)
        assert(k.KeyName=="MouseWheelAxis")
        reads=reads+1
        return axis or 0
    end
    function pc:WasInputKeyJustPressed(k)
        return button==k.KeyName
    end
end
function finish() assert(mod.OnUnInitialize(obj,17)==29 and ended==17) end
function shot()
    local s={SpringLength=220,SocketOffset={Y=70,Z=-35}}
    return {DefaultCamera=s,ZoomCfg={bZoomEnabled=true,CloseCamera=s,MidCamera=s}}
end
function components(list)
    for _,k in ipairs({"UMeshComponent","UCameraComponent","USpringArmComponent"}) do
        UE[k]={StaticClass=function()return k end}
    end
    local original=pc.Pawn.K2_GetComponentsByClass
    function pc.Pawn:K2_GetComponentsByClass(k)
        if list[k] then return array(list[k]) end
        return original(self,k)
    end
end
function owned()
    local owner=pc.Pawn
    return {GetOwner=function()return owner end,IsActive=function()return true end,
            bOwnerNoSee=false,bHiddenInGame=false}
end
function geometry()
    local bone={SpringArmLength=320,SocketOffset={X=0,Y=22,Z=20}}
    local spring=owned()
    function spring:IsCollisionFixApplied()return blocked or false end
    cam.CoreModule={OriginCameraBoneInfo=bone,SpringArmCalculationUnit={CurrentSpringArm=spring}}
    local proxy={GetClass=function()return {GetName=function()return "SPCameraManagerProxyActor" end}end}
    function pc:GetViewTarget()return target or proxy end
    function pc.PlayerCameraManager:GetFOVAngle()return angle or 85 end
    function pc.PlayerCameraManager:GetCameraRotation()return {Pitch=-30,Yaw=heading or 0}end
    function pc.PlayerCameraManager:GetCameraLocation()return {X=eyeX or -308,Y=eyeY or 0,Z=50} end
    return bone,spring
end
"""

STEP = b"""local function step(z,dir,level)
    local unit=({10,20,40})[level]
    if z>200 or (z==200 and dir>0) then unit=unit*2 end
    local offset=(z-200)/unit
    local index=dir>0 and math.floor(offset)+1 or math.ceil(offset)-1
    return math.max(40,math.min(800,200+index*unit))
end
"""

def measured(case):
    if not isinstance(case, bytes) or b'function pc:GetViewTarget()' not in case:
        return case
    if b'frames>=115' in case or b'viewCalls<=178' in case:
        require(case.count(b'pc.GetViewTarget') == 1, 'Expected one survey read counter')
        case = case.replace(b'pc.GetViewTarget', b'probeSpring.IsCollisionFixApplied')
        case = case.replace(b'function pc:GetViewTarget()', b'function probeSpring:IsCollisionFixApplied()')
        # Invalid proxy retries wait 350 ms. Mixed runs add five combat exits.
        cap = 121 + 86 if b'frames>=115' in case else 178 + 100
        return case + f'\nassert(targetReads>0 and targetReads<={cap},targetReads)'.encode()
    return case


def tabbed_menu(script,edition='29'):
    if edition >= '30':
        script=script.replace('for j=2,i do press("Down")end',
            'press("PageDown");for j=2,i do press("Down")end')
    # Existing scenarios address settings by their stable IDs. Enter the
    # correct page with the same keys a user presses from First person.
    return script.replace('for j=2,i do press("Down")end', '''
    if i>=4 and i<=8 then press("PageUp");i=i-3
    elseif i>=9 and i<=11 then press("PageDown");i=i-8
    elseif i==12 then i=4 end
    for j=2,i do press("Down")end''')


def run(code, base, *, edition='04', extra=None, photo_extra=None, only_extra=False):
    step = STEP
    engine = SURVEY_SINK + angles.ENGINE.encode()
    groups = [
        (angles.stable.CASES, survey.CAPTURE + ANGLE_SINK),
        (angles.CASES, engine),
        (photo.observe.CASES, engine),
        (photo.CASES, engine + photo.SETUP),
        (survey.CASES, survey.CAPTURE + ANGLE_SINK + COUNTERS),
        (menu.EXTRA, survey.CAPTURE + ANGLE_SINK),
        (JOINT, survey.CAPTURE + ANGLE_SINK + menu.FIXTURE.encode()),
        (HANDOFF, engine + UI),
    ]
    if only_extra:
        if not extra or photo_extra:
            raise ValueError('Select a nonempty camera replay set')
        groups = []
    if extra:
        groups.append((extra, survey.CAPTURE + ANGLE_SINK + menu.FIXTURE.encode()))
    if photo_extra:
        groups.append((photo_extra, engine + photo.SETUP))
    for cases, setup in groups:
        for name, case in cases.items():
            state = angles.stable.new_state(code, base)
            script = measured(case) if cases is survey.CASES else case
            if isinstance(script, str):
                script = script.replace('has("survey 04")', f'has("survey {edition}")')
                if edition >= '07' and cases is not extra:
                    # Preserve the old mark-from-any-row test on its new shortcut.
                    script = script.replace('press("Right")','press("Left")').replace('keys.Right','keys.Left')
                    if edition >= '11' and name == '04 keyboard only, right marks without writing':
                        script = script.replace('for j=1,4 do', 'for j=1,6 do').replace('marks=4 row=2','marks=6 row=2')
                    elif edition >= '08' and name == '04 keyboard only, right marks without writing':
                        script = script.replace('for j=1,4 do', 'for j=1,5 do').replace('marks=4 row=2','marks=5 row=2')
                    if edition >= '16' and name == '04 keyboard only, right marks without writing':
                        script = script.replace('do press("Left");press("Down");normal()',
                                                'do if j~=4 and j~=6 then press("Left")end;press("Down");normal()')
                        script = script.replace('marks=6 row=2', 'marks=4 row=2')
                        if edition >= '24':
                            script = script.replace('for j=1,6 do', 'for j=1,8 do').replace(
                                'j~=4 and j~=6', 'j~=4 and j~=6 and j~=7 and j~=8')
                        if edition >= '27':
                            script = script.replace('for j=1,8 do', 'for j=1,12 do').replace(
                                'j~=4 and j~=6 and j~=7 and j~=8', 'j~=4 and j<6')
                    if edition >= '16' and name == '04 held Home and Right are not repeated':
                        script = script.replace('keys.Left=true', 'press("Down");keys.Left=true')
            if edition >= '29' and isinstance(script, str):
                script = tabbed_menu(script,edition)
                if edition >= '30' and name=='04 held Home and Right are not repeated':
                    script=script.replace('press("Down");keys.Left','press("PageDown");press("Down");keys.Left')
                if name == '04 keyboard only, right marks without writing':
                    script = script.replace('j~=4 and j<6','j<=3 or j==8' if edition >= '38' else 'j<=3 or j==7')
                    if edition >= '30':
                        script=script.replace('for j=1,12 do','for j=1,15 do' if edition >= '37' else 'for j=1,14 do')
                    if edition >= '48':
                        script=script.replace('for j=1,15 do','for j=1,16 do').replace(
                            'j<=3 or j==8','j<=3 or j==9')
            try:
                if edition >= '06':
                    state.execute(b'retainCursorPanel=true')
                if edition >= '16':
                    if edition >= '24':
                        state.execute(b'extendedControls=true')
                    state.execute(b"""
                        local load,save=_SP.LoadManager.LoadFileToString,_SP.LoadManager.SaveStringToFile
                        local file="DragoHorse_CameraPlusControls.txt"
                        optReads,optWrites=0,0
                        function _SP.LoadManager:LoadFileToString(path,tag,dir)
                            if path~=file then return load(self,path,tag,dir) end
                            assert(dir==_SP.PathUtil.DirectoryType.Saved and tag=="DragoHorse_CameraPlusControls")
                            optReads=optReads+1
                            return optData
                        end
                        function _SP.LoadManager:SaveStringToFile(path,data,dir)
                            if path~=file then return save(self,path,data,dir) end
                            assert(dir==_SP.PathUtil.DirectoryType.Saved and (data:match("^CP1 %w+ [0-3]$")
                                or (extendedControls and data:match("^CP2 %w+ [0-3] %w+ [01]$"))))
                            optWrites=optWrites+1
                            if optFail then return false end
                            optData=data
                            return true
                        end
                    """)
                if edition >= '23':
                    state.execute(b"""
                        local load,save=_SP.LoadManager.LoadFileToString,_SP.LoadManager.SaveStringToFile
                        local file="DragoHorse_CameraPlusZoom.txt"
                        zoomReads,zoomWrites=0,0
                        function _SP.LoadManager:LoadFileToString(path,tag,dir)
                            if path~=file then return load(self,path,tag,dir) end
                            assert(dir==_SP.PathUtil.DirectoryType.Saved and tag=="DragoHorse_CameraPlusZoom")
                            zoomReads=zoomReads+1
                            return zoomData
                        end
                        function _SP.LoadManager:SaveStringToFile(path,data,dir)
                            if path~=file then return save(self,path,data,dir) end
                            assert(dir==_SP.PathUtil.DirectoryType.Saved and data:match("^CZ1 %d+ %d+$"))
                            zoomWrites=zoomWrites+1
                            if zoomFail then return false end
                            zoomData=data
                            return true
                        end
                    """)
                if edition >= '27':
                    state.execute(b"""
                        local load,save=_SP.LoadManager.LoadFileToString,_SP.LoadManager.SaveStringToFile
                        traces={}
                        function _SP.LoadManager:LoadFileToString(path,tag,dir)
                            if path=="DragoHorse_CameraPlusIndoor.txt" then return indoorData end
                            if path=="DragoHorse_CameraPlusHeight.txt" then return heightData end
                            if path=="DragoHorse_CameraPlusMarker.txt" then return markerData end
                            return load(self,path,tag,dir)
                        end
                        function _SP.LoadManager:SaveStringToFile(path,data,dir)
                            if path=="DragoHorse_CameraPlusHeight.txt" then
                                if rejectHeight then return false end
                                heightData=data;return true
                            end
                            if path=="DragoHorse_CameraPlusIndoor.txt" then
                                if rejectIndoor then return false end
                                indoorData=data;return true
                            end
                            if path=="DragoHorse_CameraPlusMarker.txt" then markerData=data;return true end
                            if path:match("^DragoHorse_CameraTrace[0-7]%.txt$") then
                                if rejectTrace then return false end
                                traces[#traces+1]=data
                                return true
                            end
                            return save(self,path,data,dir)
                        end
                    """)
                if edition >= '48':
                    state.execute(b"""
                        local load,save=_SP.LoadManager.LoadFileToString,_SP.LoadManager.SaveStringToFile
                        function _SP.LoadManager:LoadFileToString(path,tag,dir)
                            if path=="DragoHorse_CameraPlusSeatMode.txt" then
                                assert(tag=="DragoHorse_CameraPlusSeatMode")
                                return seatMode
                            end
                            return load(self,path,tag,dir)
                        end
                        function _SP.LoadManager:SaveStringToFile(path,data,dir)
                            if path=="DragoHorse_CameraPlusSeatMode.txt" then
                                if rejectMode then return false end
                                seatMode=data;modeWrites=(modeWrites or 0)+1;return true
                            end
                            return save(self,path,data,dir)
                        end
                    """)
                if edition >= '46':
                    state.execute(b"""
                        local load,save=_SP.LoadManager.LoadFileToString,_SP.LoadManager.SaveStringToFile
                        function _SP.LoadManager:LoadFileToString(path,tag,dir)
                            if path=="DragoHorse_CameraPlusSeat.txt" then
                                assert(tag=="DragoHorse_CameraPlusSeat")
                                return seatData
                            end
                            return load(self,path,tag,dir)
                        end
                        function _SP.LoadManager:SaveStringToFile(path,data,dir)
                            if path=="DragoHorse_CameraPlusSeat.txt" then
                                if rejectSeat then return false end
                                seatData=data;seatWrites=(seatWrites or 0)+1;return true
                            end
                            return save(self,path,data,dir)
                        end
                    """)
                if edition >= '29':
                    # The restaurant setup opens the menu during fixture creation.
                    state.execute(b"""
                        pageNavigation=true
                        local old=pc.IsInputKeyDown
                        function pc:IsInputKeyDown(k)
                            if k.KeyName=="PageUp" or k.KeyName=="PageDown" then
                                arrowReads=(arrowReads or 0)+1
                                return keys[k.KeyName]==true
                            end
                            return old(self,k)
                        end
                    """)
                    state.execute(setup.replace(menu.FIXTURE.encode(), tabbed_menu(menu.FIXTURE,edition).encode()))
                else:
                    state.execute(setup)
                if edition >= '09' and cases is extra:
                    state.execute(b"""
                        local previousDown=pc.IsInputKeyDown
                        function pc:IsInputKeyDown(k)
                            if k.KeyName=="MouseScrollDown" then
                                fallbackReads=(fallbackReads or 0)+1
                                return scrollHeld==true
                            end
                            if wheelUpFixture and k.KeyName=="MouseScrollUp" then return scrollUp==true end
                            if bindFixture and k.KeyName~="Home" and k.KeyName~="Up" and k.KeyName~="Down"
                                and not (pageNavigation and (k.KeyName=="PageUp" or k.KeyName=="PageDown"))
                                and k.KeyName~="Left" and k.KeyName~="Right" and k.KeyName~="F6" then
                                candidateReads=(candidateReads or 0)+1
                                return keys[k.KeyName]==true
                            end
                            return previousDown(self,k)
                        end
                    """)
                state.execute(step + (script.encode() if isinstance(script, str) else script), name=name.encode())
                state.execute(CHECK)
            except Exception:
                print('Failed scenario:', name)
                raise
    print(sum(len(g) for g, _ in groups), 'combined Lua scenarios passed')
