"""Isolated Lua 5.4 camera services. No engine, network or filesystem in the mod environment."""
from lupa.lua54 import LuaRuntime

def require(condition, message):
    if not condition:
        raise ValueError(message)


BASE = 'DragoHorse_CensorNav_v2'

FIXTURE = """
local function valid(self) return not self.gone end
function pos(x) return {X=x, Y=0, Z=0} end
function array(items)
    return {Length=function() return #items end, Get=function(_,i)
        assert(i>=1 and i<=#items); return items[i] end}
end
function makeCamera()
    return {IsValid=valid, EntryPointConfigMap={}, IsObserveCameraActive=function() return observe end,
        SetIgnoreDither=function(self, enable, reason)
            assert(reason==9 and type(enable)=="boolean")
            requests=requests+1; self.solid=enable
            if self.interrupt then self.interrupt=false; error("camera interrupted") end
        end}
end
function makeConfig()
    return {IsValid=valid, IsA=function(_,cls) return cls=="UNPCFlowConfig" end,
        CameraHideCheckRadius=140, CollisionFadeRatio=0.25}
end
function makeActor(x, cls)
    local a={bHidden=false, location=x, kind=cls or "AHumanFlowActor", IsValid=valid}
    function a:GetWorld() return self.otherWorld or world end
    function a:GetClass() return {GetName=function()return self.label end} end
    function a:GetAttachParentActor() return self.parent end
    function a:GetController() return self.controller end
    function a:IsPlayerControlled() return self.player==true end
    function a:IsA(k) return k==self.kind end
    function a:K2_GetActorLocation()
        positions=positions+1
        return {X=self.location, Y=self.y or 0, Z=self.z or 0}
    end
    local m={bVisible=true, bHiddenInGame=false, bOwnerNoSee=false, IsValid=valid,
             GetOwner=function(self) return self.other or a end, DitherByCameraOption=0, writes=0}
    function m:SetDitherByCameraOption(v) self.DitherByCameraOption=v; self.writes=self.writes+1 end
    a.mesh=m
    function a:K2_GetComponentsByClass(k)
        if k=="UStaticMeshComponent" then return array(self.static or {}) end
        assert(k=="USkinnedMeshComponent")
        return array(self.staticOnly and {} or {self.mesh})
    end
    return a
end
function makePawn(count)
    local a=makeActor(12,"Local")
    function a:K2_GetComponentsByClass(k)
        assert(k=="USPCameraProxyComponent")
        return array({{CameraEntryPointData={EPConfigs={Num=function()return count end}},EntryPointConfigMap={}}})
    end
    return a
end
requests,positions,lookups,now,peak,lastQuery=0,0,0,0,0,-10
world,pc,keys,files,state={}, {IsValid=valid,Pawn=makePawn(85)}, {}, {}, 1
function pc:IsLocalController() return not remote end
keyReads, preferenceReads = 0,0
function pc:IsInputKeyDown(k) keyReads=keyReads+1;return keys[k.KeyName]==true end
pc.PlayerCameraManager={GetCameraLocation=function()return pos(-300)end}
walker,other,scenery=makeActor(16),makeActor(500),makeActor(5,"Tree")
actors = {walker,other,scenery}
UE={EWorldState={EWS_Normal=1,EWS_Fight=2}, EKeys={F6={KeyName="F6"}}, FKey=function()return {}end,
    ECameraIgnoreDitherReason={CameraDebugger=9}, EDitherByCameraOption={FollowMesh=0, ForceOn=1, ForceOff=2},
    UGameplayStatics={
        GetPlayerController=function(w,i) assert(w==world and i==0);return pc end,
        GetAllActorsOfClass=function(w,cls)
            assert(w==world)
            lookups=lookups+1
            if checkInterval then assert(now-lastQuery>=0.499) end
            lastQuery=now
            if lookupError then error("lookup unavailable") end
            local result={}
            for _,actor in ipairs(actors) do
                if actor:IsA(cls) then result[#result+1]=actor end
            end
            return array(result)
        end}}
for _,cls in ipairs({"USPCameraProxyComponent","AHumanFlowActor","ANPCCharacter","APatrolNPC","ASceneNPCActor",
                     "USkinnedMeshComponent","UNPCFlowConfig"}) do
    UE[cls]={StaticClass=function() return cls end}
end
cfg,cam=makeConfig(),makeCamera()
_SP={GetWorld=function()return world end, CameraSystem=cam, NPCFlowManager={IsValid=valid,NPCFlowConfig=cfg},
     WorldStateSystem={GetCurrentWorldState=function()return state end},
     PathUtil={DirectoryType={Saved=1}},LoadManager={},MakeClass=function()return {}end,
     BaseTypeUtil={},SPUtil={},CommonDefine={LuaFilePath={}}}
pref,log="DragoHorse_CensorToggle.txt","DragoHorse_CensorStatus.txt"
writes,reports=0,0
function _SP.LoadManager:LoadFileToString(path,tag,dir)
    preferenceReads=preferenceReads+1
    assert(path==pref and tag=="DragoHorse_CensorToggle" and dir==1)
    return files[path]
end
function _SP.LoadManager:SaveStringToFile(path,text,dir)
    assert((path==pref or path==log) and dir==1)
    if path==pref then
        if noSave then return false end
        writes=writes+1
    else reports=reports+1;if noSave then return false end end
    files[path]=text
    return true
end
obj={CurPlayerPos=pos(12)}
function run(n)
    for i=1,n do
        positions=0;now=now+1/60
        mod.OnCoreTick(obj,1/60)
        peak=math.max(peak,positions)
    end
end
function pauseGame() observe=true;run(1) end
function resumeGame() observe=false;run(1) end
function setupRegistry()
    _SP.NPCFlowManager=nil
    _SP.OwningGameInstance={IsValid=valid}
    world.OwningGameInstance=_SP.OwningGameInstance
    UE.UNPCFlowManager={StaticClass=function()return "UNPCFlowManager" end}
    flow={IsValid=valid,IsA=function(_,kind)return kind=="UNPCFlowManager" end,
          GetWorld=function()return world end,NPCFlowConfig=cfg}
    registryCalls=0
    local systems={IsValid=valid}
    function systems:GetGameSystem(kind)
        assert(self==systems and kind=="UNPCFlowManager")
        registryCalls=registryCalls+1
        return flow
    end
    UE.USPGameSystemManager={Get=function(instance)assert(instance==_SP.OwningGameInstance);return systems end}
end
function solid()
    assert(cam.solid and cfg.CameraHideCheckRadius==1 and cfg.CollisionFadeRatio==1,files[log])
end
function clear()
    assert(not cam.solid and cfg.CameraHideCheckRadius==140 and cfg.CollisionFadeRatio==0.25,files[log])
end
"""

def new_state(script, base=None):
    if base is not None:
        raise ValueError('The offline suite uses a stand-in navigation object')
    lua = LuaRuntime(encoding=None, register_eval=False, register_builtins=False, max_memory=8*1024*1024)
    lua.execute(FIXTURE.encode())
    lua.eval(b"""function(source, name)
        local env={_SP=_SP,UE=UE}
        local nav={OnCoreTick=function()end}
        nav.OnUnInitialize=function(self,n) assert(self==obj);ended=n;return 29 end
        local before=nav.OnCoreTick
        env.require=function(k) assert(k==name);return nav end
        for _,k in ipairs({"math","assert","pairs","ipairs","type","setmetatable","pcall","table","next"}) do
            env[k]=_G[k]
        end
        mod=assert(load(source,"@CameraPlus","t",env))()
        assert(mod==nav and mod.OnCoreTick~=before)
    end""")(script, BASE.encode())
    return lua
