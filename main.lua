-- CenteredCamera for UE4SS 4.0.0. Only run on the game thread. The original
-- CameraUnlock package stays installed but is disabled to prevent competing updates.
local function log(s) print("[CenteredCamera] " .. tostring(s) .. "\n") end
local source=debug.getinfo(1,"S").source:gsub("^@",""):gsub("/","\\")
local dir=source:match("^(.*)\\[^\\]+\\[^\\]+$")
if not dir then log("disabled: unknown script location"); return end
-- Stop before loading the native companion on a visibly different client build.
local function size(path)
    local f=io.open(path,"rb")
    if not f then return end
    local n=f:seek("end")
    f:close()
    return n
end
if size(dir.."\\..\\..\\..\\SilverPalaceClient-Win64-Shipping.exe")~=222477112 or
   size(dir.."\\..\\..\\UE4SS.dll")~=20713984 then
    log("disabled: check client or UE4SS version")
    return
end
local check,why=package.loadlib(dir.."\\centered-v5.dll","centered_camera")
if not check then log("disabled: "..tostring(why)); return end
local seen={}
local function once(s)
    if not seen[s] then seen[s]=true; log(s) end
end
local function valid(o) return o and o:IsValid() end
local function value(item)
    local ok,v=pcall(function() return item:get() end)
    if ok then return v end
    return item
end
local function finite(n)
    return type(n)=="number" and n==n and math.abs(n)<1e9
end
local function activeComponents(pawn,name)
    local class=StaticFindObject("/Script/Engine."..name)
    if not valid(class) then return {} end
    local out={}
    for _,v in pairs(pawn:K2_GetComponentsByClass(class) or {}) do
        local c=value(v)
        if valid(c) and c:IsActive() then out[#out+1]=c end
    end
    return out
end
-- Some characters have a conventional camera boom. Only consider an active
-- camera directly attached to the local pawn's own active spring arm.
local function activeBoom(pawn)
    local cameras=activeComponents(pawn,"CameraComponent")
    if #cameras~=1 then return end
    local parent=cameras[1]:GetAttachParent()
    if not valid(parent) then return end
    for _,arm in ipairs(activeComponents(pawn,"SpringArmComponent")) do
        if arm:GetAddress()==parent:GetAddress() then return arm,cameras[1] end
    end
end
local function adjustBoom(pc,pawn,arm,camera,target)
    if not valid(arm) or not valid(camera) or not camera:IsActive() or not arm:IsActive() then return end
    local view=pc:GetViewTarget()
    if not valid(view) or view:GetAddress()~=pawn:GetAddress() then return end
    local length=arm.TargetArmLength
    local offset=arm.SocketOffset
    if finite(length) and length>0 and length<=2000 and finite(offset.Y) and math.abs(offset.Y)<500 then
        if math.abs(length-target)>0.01 then arm.TargetArmLength=target end
        if math.abs(offset.Y)>0.01 then offset.Y=0 end
    end
end

local target=800
local pc,system,proxy,pawnId,explore,arm,camera
local nextScan,nextSample=0,0
local stopped,ready=false,false
local lastSummary,lastSample,lastMotion,settle=false,0,"",0
local followup=0
local keys
local function readAxis()
    return pc:GetInputAnalogKeyState(keys.axis)
end
local function readButtons()
    if pc:WasInputKeyJustPressed(keys.up) then return 1 end
    if pc:WasInputKeyJustPressed(keys.down) then return -1 end
    return 0
end
local axisOK,buttonsOK=true,true
local function input()
    if not keys then
        keys={axis={KeyName=FName("MouseWheelAxis")},up={KeyName=FName("MouseScrollUp")},
              down={KeyName=FName("MouseScrollDown")}}
    end
    if axisOK then
        local ok,n=pcall(readAxis)
        if not ok or not finite(n) then
            axisOK=false;once("wheel axis unavailable, checking wheel buttons")
        elseif math.abs(n)>0.001 then
            return n
        end
    end
    if buttonsOK then
        local ok,n=pcall(readButtons)
        if ok then return n end
        buttonsOK=false;once("wheel buttons unavailable")
    end
    return 0
end
local function blocked()
    return pc.bShowMouseCursor==true or pc.bCinematicMode==true
end
local function wheel(now)
    local n=input()
    if n==0 or blocked() then return end
    local ticks=math.min(12,math.max(1,math.floor(math.abs(n)+0.5)))
    local previous=target
    -- Smaller steps up close. The same ladder is traversed in both directions.
    for _=1,ticks do
        if n>0 then target=math.max(40,target-(target<=200 and 20 or 40))
        else target=math.min(800,target+(target<200 and 20 or 40)) end
    end
    if previous~=target then
        nextScan=0
        settle=now+0.35
        followup=now+1.25
        log(("wheel target=%d"):format(target))
    end
end

local function scan(now)
    nextScan=now+0.5
    ready=false
    if not valid(pc) then pc=FindFirstOf("SPPlayerController") end
    if not valid(system) then system=FindFirstOf("SPCameraGameSystem") end
    if not valid(pc) or not valid(system) then return end
    local pawn=pc.Pawn
    if not valid(pawn) then proxy=nil; arm=nil; return end
    if not valid(proxy) or pawnId~=pawn:GetAddress() then
        proxy,arm,camera=nil,nil,nil
        pawnId=pawn:GetAddress()
        local class=StaticFindObject("/Script/SPGameFramework.SPCameraProxyComponent")
        if not valid(class) then return end
        local items=pawn:K2_GetComponentsByClass(class)
        if type(items)~="table" then return end
        for _,item in pairs(items) do
            local comp=value(item)
            if valid(comp) then proxy=comp; break end
        end
        local ok,a,c=pcall(activeBoom,pawn)
        if ok and a and c then arm,camera=a,c; once("active camera boom found") end
    end
    if not valid(proxy) then return end
    if not valid(explore) then
        explore=StaticFindObject("/Script/SPGameFramework.SPExploreCameraStateEntryPointConfigStruct")
    end
    if not valid(explore) then return end
    local expected=explore:GetAddress()
    if not expected or expected==0 then return end
    local total,matched,pitch,movement=0,0,0,0
    local splits,speedOff,presets=0,0,0
    local function collect(owner,field,where)
        if stopped or not valid(owner) then return end
        local ok,err=pcall(function()
            local items=owner[field]
            if not items or #items>256 then once(where.." unsupported container"); return end
            items:ForEach(function(_,v)
                if stopped then return true end
                local item=value(v)
                local prop,data=item:GetPropertyAddress(),item:GetStructAddress()
                if not prop or not data or prop==0 or data==0 then return end
                total=total+1
                local result=check(prop,data,expected,target)
                if not result then
                    stopped=true
                    log("disabled: failed native camera check in "..where)
                    return true
                end
                if result:find("^explore ") then
                    matched=matched+1
                    once(where.." "..result)
                    pitch=pitch+(tonumber(result:match("pitch=(%d+)")) or 0)
                    if result:find("split=1",1,true) then splits=splits+1
                    else once(where.." missing centered split "..result) end
                elseif result:find("^speed off ") or result:find("^speed switched off ") then
                    speedOff=speedOff+1
                    presets=presets+(tonumber(result:match("presets=(%d+)")) or 0)
                    once(where.." "..result)
                elseif result:find("^motion ") then
                    once(result)
                elseif result:find("^skip ") then
                    once(where.." "..result)
                end
                movement=movement+(tonumber(result:match("movement=(%d+)")) or 0)
                -- Continue with nil. A false result breaks UE4SS 4.0 iteration.
            end)
        end)
        if not ok then once(where.." collection: "..tostring(err)) end
    end
    collect(proxy.CameraEntryPointData,"EPConfigs","asset")
    collect(proxy,"EntryPointConfigMap","player")
    collect(system,"EntryPointConfigMap","system")
    if stopped then return end
    ready=not stopped and matched>0
    local summary=("entries=%d centered=%d pitch=%d movement=%d target=%d split=%d speedOff=%d presets=%d"):format(
        total,matched,pitch,movement,target,splits,speedOff,presets)
    if summary~=lastSummary then log("result "..summary);lastSummary=summary end
end

-- Read optional intermediate camera values only at sample time. They help
-- separate a changed arm request from the final view after collision.
local function opticalState(manager)
    local fields={}
    local function add(label,read)
        local ok,n=pcall(read)
        if ok and finite(n) then fields[#fields+1]=(" %s=%.1f"):format(label,n) end
    end
    add("fov",function() return manager:GetFOVAngle() end)
    local ok,bone=pcall(function() return system.CoreModule.OriginCameraBoneInfo end)
    if ok and bone then
        add("arm",function() return bone.SpringArmLength end)
        add("socketY",function() return bone.SocketOffset.Y end)
        add("lagY",function() return bone.RelLocationLagOffset.Y end)
    end
    return table.concat(fields)
end

-- Observe the rendered view via Unreal getters. A pawn-to-camera measurement
-- includes the camera pivot, collision and lag. Never feed it into wheel state.
local function sample(pawn,now)
    local manager=pc.PlayerCameraManager
    if not valid(manager) then return end
    local v=pawn:GetVelocity()
    local speed=math.sqrt(v.X*v.X+v.Y*v.Y)
    local pos=pawn:K2_GetActorLocation()
    local eye=manager:GetCameraLocation()
    local rot=manager:GetCameraRotation()
    local dx,dy,dz=pos.X-eye.X,pos.Y-eye.Y,pos.Z-eye.Z
    local range=math.sqrt(dx*dx+dy*dy+dz*dz)
    local yaw=math.rad(rot.Yaw)
    local side=dy*math.cos(yaw)-dx*math.sin(yaw)
    if not finite(range) or not finite(side) or not finite(speed) then return end
    -- Speed bands only schedule samples. They never select a camera mode.
    local motion=speed<8 and "idle" or speed<300 and "slow" or speed<600 and "moving" or "fast"
    if motion~=lastMotion then lastMotion=motion;settle=now+0.4;followup=now+1.25 end
    if (settle>0 and now>=settle) or (followup>0 and now>=followup) or
       (motion~="idle" and now-lastSample>=1.5) or now-lastSample>=12 then
        lastSample=now
        if now>=settle then settle=0 end
        if now>=followup then followup=0 end
        log(("view target=%d range=%.0f side=%.0f speed=%.0f pitch=%.1f"):format(
            target,range,side,speed,rot.Pitch)..opticalState(manager))
    end
end
local function frame()
    if stopped then return end
    local now=os.clock()
    if ready and valid(pc) then
        local pawn=pc.Pawn
        if not valid(pawn) or pawn:GetAddress()~=pawnId then
            ready=false;nextScan=0
        else
            wheel(now)
            if arm and not blocked() then
                local ok=pcall(adjustBoom,pc,pawn,arm,camera,target)
                if not ok then arm=nil;once("boom unavailable, using exploration configs") end
            end
            if now>=nextSample then
                nextSample=now+0.15
                local ok,err=pcall(sample,pawn,now)
                if not ok then once("view measurement unavailable: "..tostring(err)) end
            end
        end
    end
    if now>=nextScan then scan(now) end
end
local failures=0
local function tick()
    if stopped then return end
    local ok,err=pcall(frame)
    if ok then failures=0;return end
    failures=failures+1
    once("check: "..tostring(err))
    if failures>=5 then stopped=true;log("disabled after repeated errors") end
end
local ok,handle=pcall(LoopInGameThreadAfterFrames,1,tick)
if ok then log("started v5, wheel range 40..800, target=800")
else log("disabled: "..tostring(handle)) end
