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
local library=dir.."\\centered-v6157.dll"
local inspect=package.loadlib(library,"centered_baseline")
local mode=inspect and inspect()
if mode~="normal" and mode~="baseline" then
    log("disabled: unable to verify one-time baseline request");return
end
local baseline=mode=="baseline"
local check,why
if not baseline then
    check,why=package.loadlib(library,"centered_camera")
    if not check then log("disabled: "..tostring(why)); return end
end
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
local ride={maximum=800,zoom=480,step=2,shoulder=0,first=0,lift=3}
local battle={maximum=800,start=420,step=2,enabled=1,zoom=420,state=0}
local riding,tab,footZoom,profile=false,0,800,"unknown"
local shoulder=0
local function lateral(z)
    local side=riding and ride.shoulder or shoulder
    return side==1 and math.min(70,math.floor(z/4)) or 0
end
local live={}
local function adjustBoom(pc,pawn,arm,camera,target)
    if not valid(arm) or not valid(camera) or not camera:IsActive() or not arm:IsActive() then return end
    local view=pc:GetViewTarget()
    if not valid(view) or view:GetAddress()~=pawn:GetAddress() then return end
    local length=arm.TargetArmLength
    local offset=arm.SocketOffset
    if finite(length) and length>0 and length<=2000 and finite(offset.Y) and math.abs(offset.Y)<500 then
        if math.abs(length-target)>0.01 or math.abs(offset.Y-lateral(target))>0.01 then
            live.reason="direct boom changed"
        end
        if math.abs(length-target)>0.01 then arm.TargetArmLength=target end
        if math.abs(offset.Y-lateral(target))>0.01 then offset.Y=lateral(target) end
    end
end

-- Startup always uses a third-person distance. The extra stop is session-only.
local target,initial,sensitivity,enabled,active,maximum=800,800,2,1,1,800
local allowFirst=0
local closeUp={on=0,status=0,after=0}
local panel,panelError=package.loadlib(dir.."\\menu-v6164.dll","centered_menu")
local selected,open,homeKey,arrows,mouse=1,false,nil,nil,false
-- Resolve the eight named vehicle camera states once. Fly IDs are not
-- guessed from speed, a camera distance, or the order of the enum.
local flight={low=0,high=0,active=false}
local function enumPair(name,a,b)
    local x,y,mask=-1,-1,0
    local ok=pcall(function()
        local e=StaticFindObject("/Script/SPGameFramework."..name)
        if not valid(e) then e=FindObject("Enum",name) end
        if not valid(e) then return end
        e:ForEachName(function(v,k)
            local label=v:ToString():match("([^:]+)$")
            if math.type(k)=="integer" and k>=0 and k<=255 then
                if label==a then x=k elseif label==b then y=k end
                -- Some flight shots use a third mode. Accept only actual
                -- non-sentinel members of this session's socket mode enum.
                if name=="ESocketOffsetControlMode" and label and k<64 and not label:upper():match("MAX$") then
                    mask=mask | (1 << k)
                    once(("flight socket mode=%d name=%s"):format(k,label))
                end
            end
        end)
    end)
    if ok and x~=y and x>=0 and y>=0 then return x,y,mask end
    return -1,-1
end
local function readFlightKeys()
    local enum=StaticFindObject("/Script/SPGameFramework.ECameraSpecialMovementTypes")
    if not valid(enum) then enum=FindObject("Enum","ECameraSpecialMovementTypes") end
    if not valid(enum) then return end
    local suffixes={[""]=true,_SprintStart=true,_SprintLoop=true,_Down=true,
        _GroundMoving=true,_TouchGround=true,_Up=true,_Stall=true}
    local low,high,count,start,loop=0,0,0,-1,-1
    local names={}
    enum:ForEachName(function(name,k)
        local entry=name:ToString():match("([^:]+)$") or ""
        local suffix=entry:match("^CSMT_Vehicle_Fly(.*)$")
        if suffix and suffixes[suffix] and math.type(k)=="integer" and k>=0 and k<128 then
            names[#names+1]=tostring(k).."=Fly"..suffix
            if k<64 then low=low | (1 << k) else high=high | (1 << (k-64)) end
            if suffix=="_SprintStart" then start=k elseif suffix=="_SprintLoop" then loop=k end
            count=count+1
        end
    end)
    if count>0 then
        flight.low,flight.high=low,high
        flight.sprintStart,flight.sprintLoop=start,loop
        log(("flight named states=%d %s"):format(count,table.concat(names,",")))
    end
end
local function flightSettings()
    if not riding or profile~="mount" then return 0,0,0,0 end
    if not flight.checked then
        flight.checked=true
        flight.motion,flight.angles,flight.socketModes=enumPair("ESocketOffsetControlMode","MovementAndViewRot","YawPitch")
        flight.absolute,flight.additive=enumPair("ESPCameraStateOverrideConfigMode","Override","Additive")
        log(("flight socket modes=%s override modes=%s"):format(tostring(flight.motion>=0),tostring(flight.absolute>=0)))
        pcall(readFlightKeys)
        if flight.low==0 and flight.high==0 then once("flight movement names unavailable, keeping game flight camera") end
    end
    if flight.low==0 and flight.high==0 then return 0,0,0,0 end
    local distance=target==1 and ride.zoom or math.max(200,math.min(ride.maximum,target))
    return flight.low,flight.high,distance,lateral(distance)
end
local function message(op)
    if not panel then return nil end
    local ok,s=pcall(panel,op,selected,maximum,initial,sensitivity,enabled,active,allowFirst,shoulder,
        tab,battle.state>0 and 2 or riding and 1 or 0,ride.maximum,ride.zoom,ride.step,ride.shoulder,ride.first,ride.lift,
        battle.maximum,battle.start,battle.step,battle.enabled,battle.state,battle.zoom,closeUp.on,closeUp.status)
    if not ok or not s then
        once("menu unavailable, keeping camera settings")
        return nil
    end
    return s
end
if panel then
    local data=message(0)
    closeUp.on=message(10)=="1" and 1 or 0
    local z,w,e,m,f,h=tostring(data):match("^(%d+) ([123]) ([01]) (%d+) ([012]) ([01])$")
    if z and tonumber(z)>=40 and tonumber(z)<=tonumber(m) and tonumber(m)<=800 then
        initial,sensitivity,enabled,maximum=tonumber(z),tonumber(w),tonumber(e),tonumber(m)
        allowFirst,shoulder=tonumber(f),tonumber(h)
        active,target=enabled,initial
    else
        once("menu preferences unavailable, using defaults")
    end
    local max,zoom,step,offset,first,lift=tostring(message(6)):match("^(%d+) (%d+) ([123]) ([01]) ([01]) ([123])$")
    if max and tonumber(zoom)>=200 and tonumber(zoom)<=tonumber(max) and tonumber(max)<=800 then
        ride={maximum=tonumber(max),zoom=tonumber(zoom),step=tonumber(step),
              shoulder=tonumber(offset),first=tonumber(first),lift=tonumber(lift)}
    else
        once("mount preferences unavailable, using defaults")
    end
    local cap,start,level,on=tostring(message(7)):match("^(%d+) (%d+) ([123]) ([01])$")
    if cap and tonumber(start)>=180 and tonumber(start)<=tonumber(cap) and tonumber(cap)<=800 then
        battle.maximum,battle.start,battle.step,battle.enabled=tonumber(cap),tonumber(start),tonumber(level),tonumber(on)
        battle.zoom=battle.start
    else
        once("combat preferences unavailable, using defaults")
    end
else
    once("menu failed to load: "..tostring(panelError))
end
if baseline then active=0;log("baseline one launch, camera edits off, saved next launch="..enabled) end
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
    return mouse or pc.bShowMouseCursor==true or pc.bCinematicMode==true
end
-- The camera manager determines the rendered view. A separate target must
-- track this local pawn at close range before any mesh is changed.
local first={owner=nil,changed={},refresh=0,entered=0,retry=0}
local function classLabel(obj)
    local ok,label=pcall(function() return obj:GetClass():GetFName():ToString() end)
    return ok and tostring(label):sub(1,90) or "unknown"
end
local function flag(read)
    local ok,b=pcall(read)
    if ok and type(b)=="boolean" then return b end
    return nil
end
local function viewInfo()
    if not ready or not valid(pc) then return nil,"controller not ready" end
    if pc.bCinematicMode==true then return nil,"cinematic" end
    local pawn=pc.Pawn
    if not valid(pawn) or pawn:GetAddress()~=pawnId or (first.owner and first.owner~=pawnId) then
        return nil,"pawn changed"
    end
    if not valid(proxy) or not valid(system) then return nil,"no exploration camera" end
    local manager=pc.PlayerCameraManager
    if not valid(manager) then return nil,"no camera manager" end
    local view=pc:GetViewTarget()
    local hasView=valid(view)
    local direct=hasView and view:GetAddress()==pawnId
    local localPC=flag(function() return pc:IsLocalController() end)
    local localPawn=flag(function() return pawn:IsLocallyControlled() end)
    local mode=direct and "pawn" or hasView and "proxy" or "manager"
    local status=("camera route=%s manager=%s target=%s pawn=%s localController=%s localPawn=%s"):format(
        mode,classLabel(manager),hasView and classLabel(view) or "none",classLabel(pawn),tostring(localPC),tostring(localPawn))
    once(status)
    if localPC==false or localPawn==false or (not localPC and not localPawn) then
        return nil,"local ownership not confirmed"
    end
    if hasView and not direct then
        local pawnType=StaticFindObject("/Script/Engine.Pawn")
        if not valid(pawnType) or flag(function() return view:IsA(pawnType) end)~=false then
            return nil,"other pawn or unverified view class"
        end
    end
    return {mode=mode,id=hasView and view:GetAddress() or 0,manager=manager:GetAddress()}
end
local function closeView(route,transfer)
    local manager=pc.PlayerCameraManager
    local pos=pc.Pawn:K2_GetActorLocation()
    local eye=manager:GetCameraLocation()
    local yaw=math.rad(manager:GetCameraRotation().Yaw)
    local x,y,z=pos.X-eye.X,pos.Y-eye.Y,eye.Z-pos.Z
    local back=x*math.cos(yaw)+y*math.sin(yaw)
    local side=y*math.cos(yaw)-x*math.sin(yaw)
    local ok,actual=pcall(function() return system.CoreModule.OriginCameraBoneInfo.SpringArmLength end)
    if not ok or not finite(actual) then actual=nil end
    local detail=("back=%.1f side=%.1f height=%.1f arm=%s"):format(back,side,z,
        actual and ("%.1f"):format(actual) or "unknown")
    if not finite(back) or not finite(side) or not finite(z) or math.abs(back)>68 or
       math.abs(side)>32 or z < -40 or z>125 then return false,detail end
    if route.mode=="manager" and not actual then return false,"no target or arm readback" end
    -- A party handoff can inherit the previous one-unit arm before the
    -- first exploration scan. Never use that shortcut on manual entry.
    if transfer and not actual then return false,detail end
    if actual and math.abs(actual-40)>12 and
       not (transfer and math.abs(actual-1)<=0.5) then return false,detail end
    return true,detail
end
-- Leave the game's casting policy alone. Only temporarily retain shadows
-- on visible, shadow-casting parts we are about to hide ourselves.
local function keepShadow(mesh,entry)
    if entry.shadow or mesh.bHiddenInGame~=false or mesh.CastShadow~=true or
       mesh.bCastHiddenShadow~=false then return end
    mesh:SetCastHiddenShadow(true)
    entry.shadow=mesh.bCastHiddenShadow==true
    if not entry.shadow then once("first-person hidden shadow unavailable") end
end
local function restoreOne(id,entry)
    local ok=pcall(function()
        local mesh=entry.mesh
        if not valid(mesh) or mesh:GetAddress()~=id then return end
        local owner=mesh:GetOwner()
        if not valid(owner) or owner:GetAddress()~=entry.owner then return end
        if entry.direct then
            if mesh.bOwnerNoSee==true then mesh:SetOwnerNoSee(false) end
            assert(mesh.bOwnerNoSee==false)
        else
            if mesh.bHiddenInGame==true then mesh:SetHiddenInGame(false,false) end
            assert(mesh.bHiddenInGame==false)
        end
        if entry.shadow and mesh.bCastHiddenShadow==true then
            mesh:SetCastHiddenShadow(false)
            assert(mesh.bCastHiddenShadow==false)
        end
    end)
    if ok then first.changed[id]=nil
    else once("first-person mesh restore pending") end
    return ok
end
local function restoreMeshes(now)
    for id,entry in pairs(first.changed) do
        restoreOne(id,entry)
    end
    first.retry=now+0.5
end
local function leaveFirst(now,reason)
    first.pending=nil
    if not first.owner then return end
    local mounted=first.rider
    first.down,first.rear,first.aimAt=nil,nil,nil
    first.advance,first.strideUntil,first.body=nil,nil,nil
    first.downView,first.nextPitch,first.clear,first.shown=nil,nil,nil,0
    first.parked,first.riderSeen=nil,nil
    first.owner,first.route,first.rider,first.unsafe=nil,nil,nil,nil
    target=mounted and ((reason=="wheel" or reason=="close stop timeout") and 200 or ride.zoom) or 40
    nextScan=0;settle=now+0.35;followup=now+1.25
    restoreMeshes(now)
    log((mounted and "mount first-person exit " or "first-person exit ")..reason.." target="..target)
end
-- Release the old meshes immediately. Keep only the request while the
-- complete camera profile distinguishes a party swap from mounting.
local function pauseFoot(now,swap)
    if first.owner and not first.rider and allowFirst>0 then
        first.resume={id=first.owner,route=first.route,retry=now+0.25,swap=swap and now+2 or nil}
    end
    leaveFirst(now,swap and "player changed" or "outside close view")
end
local function retryFoot(now)
    local req=first.resume
    if not req or riding or first.owner or first.pending then return end
    if allowFirst==0 or target~=40 or pc.bCinematicMode==true or
       (req.swap and now>req.swap) then first.resume=nil;return end
    if next(first.changed) then return end
    if req.swap then
        if battle.state~=0 or battle.pending or profile~="foot" then first.resume=nil;return end
        if pawnId==req.id or blocked() or (req.check and now<req.check) then return end
        req.check=now+0.06
        local route=viewInfo()
        if not route then return end
        local known=route.mode=="pawn" or (route.mode=="proxy" and
            classLabel(pc:GetViewTarget())=="SPCameraManagerProxyActor" and
            classLabel(pc.PlayerCameraManager)=="SPPlayerCameraManager")
        if not known or route.manager~=req.route.manager or
           flag(function() return pc:IsLocalController() end)~=true or
           flag(function() return pc.Pawn:IsLocallyControlled() end)~=true then
            first.resume=nil;return
        end
        if not closeView(route,true) then return end
        first.resume=nil
        first.pending={route=route,deadline=now+0.5,retry=now,auto=true,transfer=true}
        return
    end
    if now<req.retry then return end
    req.retry=now+0.25
    if blocked() then req.stable=nil;return end
    local route=viewInfo()
    local sameProxy=req.dismount and route and route.mode=="proxy" and
        classLabel(pc:GetViewTarget())=="SPCameraManagerProxyActor"
    if not route or pawnId~=req.id or profile~="foot" or route.manager~=req.route.manager or
       (route.id~=req.route.id and not sameProxy) or route.mode~=req.route.mode then
        first.resume=nil;log("first-person resume canceled, view changed");return
    end
    if not closeView(route) then req.stable=nil;return end
    if not req.stable then req.stable=true;return end
    first.resume=nil
    first.pending={route=route,deadline=now+0.5,retry=now,auto=true}
    log("first-person resuming on foot")
end
-- Body mode reuses the character's own meshes. A combined mesh can still
-- include the head. Only reveal it while looking down, with hysteresis so
-- moving the aim a fraction of a degree does not toggle the entire model.
local bodyLift=6
-- Each new pawn gets its own three eye references. A tall character can
-- settle near 63 standing and 84 sprinting. Never learn across a switch,
-- from a single sample, or from the arm while it is blending in.
local eyeBand=23 -- includes the observed 62.7 to 84.8 transition
local function learnEye(b,pace,height,now)
    local ref=b.levels[pace]
    local delta=math.abs(height-(ref or b.anchor or height))
    if height< -12 or height>100 or delta>eyeBand or (ref and delta<7) or
       (b.anchor and math.abs(height-b.anchor)>eyeBand) then
        b.probe=nil;return
    end
    local p=b.probe
    if not p or now-p.last>0.35 or math.abs(height-p.base)>5 then
        b.probe={base=height,last=now,sum=height,count=1}
        return
    end
    if now-p.last<0.04 then return end
    p.last,p.sum,p.count=now,p.sum+height,p.count+1
    if p.count<3 then return end
    local level=p.sum/p.count
    b.levels[pace],b.probe=level,nil
    b.anchor=b.anchor or level
    log(("body reference height=%.1f pace=%s"):format(level,pace))
end

-- Yaw changes during a turn can make forward velocity zero at full speed.
-- Use horizontal speed and vary the reach by calibrated height. The lowest
-- pivot needs less reach to keep the feet inside the frame at steep pitch.
local function ramp(x) return math.max(0,math.min(1,x)) end
local function followStride(b,speed,now)
    local down=first.down or 0
    local old=first.advance or 0
    local dt=b.last and now-b.last or 0.15
    if dt<0.04 and down>35 then return end
    local sprint=speed>=580 or (b.pace=="sprint" and speed>=515)
    local moving=speed>=110 or (b.pace=="move" and speed>=65)
    local pace=sprint and "sprint" or moving and "move" or "stand"
    if b.pace~=pace then b.pace,b.probe=pace,nil end
    local level=b.levels.sprint or b.levels[pace] or b.anchor or 64
    local reach=14+8*ramp((level-8)/28)+12*ramp((level-69)/11)
    local motion=pace=="sprint" and 1 or pace=="move" and 0.55*ramp(speed/260) or 0
    -- Brief speed dips on a turn should not pull the eye into the collar.
    if pace=="sprint" then b.lastRun=now
    elseif b.lastRun and now-b.lastRun<0.12 then motion=1 end
    local wanted=math.floor(reach*motion*ramp((down-35)/23)+0.5)
    local step=math.max(1,math.floor(dt*(wanted>old and 240 or 150)+0.5))
    local advance=down<=35 and 0 or old+math.max(-step,math.min(step,wanted-old))
    b.last,b.previous=now,old
    if advance<old then first.strideUntil=now+0.20 end
    first.advance=advance
    if advance~=old then nextScan=0 end
end

local function bodyClearance(b,ahead,side,height,now)
    local length=system.CoreModule.OriginCameraBoneInfo.SpringArmLength
    local settling=now<(first.strideUntil or 0)
    local limit=settling and 64 or math.min(64,32+(first.advance or 0))
    if not finite(length) or math.abs(length-1)>0.5 or
       not finite(ahead) or not finite(side) or not finite(height) or
       ahead<8 or ahead>limit or math.abs(side)>16 or height< -20 or height>108 then
        b.probe,b.gap=nil,nil
        return false,"outside"
    end
    -- The eye we can measure is from the preceding camera update. Testing
    -- it against the new request used to blank the torso on acceleration.
    local previous=math.min(b.previous or 0,first.advance or 0)
    local behind=previous>0 and ahead<previous+12
    if not behind then learnEye(b,b.pace,height,now) else b.probe=nil end
    local ref=b.levels[b.pace] or b.anchor
    if not ref then return false,"learning" end
    local error=math.abs(height-ref)
    if not behind and error<=(first.downView and eyeBand or 21) then
        b.gap=nil;return true,"ready"
    end
    -- Bridge one or two noisy samples only for an already visible body.
    -- Invalid arm, geometry, camera and ownership always fail immediately.
    if first.downView and error<=27 and ahead>=14 then
        b.gap=b.gap or now
        if now-b.gap<0.13 then return true,"settling" end
    end
    return false,behind and "forward" or "height"
end
local function lookingDown()
    if allowFirst~=2 or first.rider or not first.owner then return false end
    local ok,clear=pcall(function()
        local manager=pc.PlayerCameraManager
        local rot=manager:GetCameraRotation()
        if not finite(rot.Pitch) or not finite(rot.Yaw) then return false end
        local pitch=(rot.Pitch+180)%360-180
        if math.abs(pitch)>91 then return false end
        local down=math.max(-89,math.min(89,math.floor(0.5-pitch)))
        if not first.down or math.abs(down-first.down)>=2 or (down==0 and first.down~=0) then
            first.down=down;nextScan=0
        end
        -- A one-unit arm alone did not mean the eye was in front of the
        -- character in V6.7.1. Keep the torso hidden during blends and
        -- camera obstruction, even when entering while looking down.
        if target~=1 then return false end
        local pos=pc.Pawn:K2_GetActorLocation()
        local eye=manager:GetCameraLocation()
        local dx,dy=eye.X-pos.X,eye.Y-pos.Y
        local yaw=math.rad(rot.Yaw)
        local b=first.body
        local v=pc.Pawn:GetVelocity()
        local speed=math.sqrt(v.X*v.X+v.Y*v.Y)
        if not finite(speed) then b.probe=nil;return false end
        local now=os.clock()
        followStride(b,speed,now)
        local ahead=dx*math.cos(yaw)+dy*math.sin(yaw)
        local side=dy*math.cos(yaw)-dx*math.sin(yaw)
        local height=eye.Z-pos.Z
        local safe,reason=bodyClearance(b,ahead,side,height,now)
        if down<(first.downView and 48 or 58) then b.gap=nil;return false end
        if safe~=first.clear then
            log(("body clearance=%s forward=%.1f side=%.1f height=%.1f down=%d pace=%s reason=%s"):format(
                tostring(safe),ahead,side,height,down,b.pace,reason))
            first.clear=safe
        end
        return safe
    end)
    return ok and clear==true
end
-- Only use the name of the already validated, locally owned component.
-- In 6.7, looking down probed optional mesh assets across different component
-- classes. Native faults in those lookups cannot be caught by Lua pcall.
local function bodyPart(mesh)
    local ok,label=pcall(function() return mesh:GetFName():ToString() end)
    if not ok or type(label)~="string" or #label>96 then return false,"unknown" end
    local name=label:lower()
    if not name:match("^[%w_]+$") then return false,"unknown" end
    for _,token in ipairs({"head","face","hair","brow","lash","eye","helmet","hat","mask","bangs","neck","wig"}) do
        if name:find(token,1,true) then return false,name end
    end
    -- CharacterMesh0 is the conventional main mesh. Keep anonymous numbered
    -- pieces hidden since they can also be hair, an accessory or a face.
    local stem=name:gsub("_",""):gsub("%d+$","")
    if stem=="charactermesh" or stem=="mainbody" or stem=="mainbodymesh" then return true,name end
    for word in name:gmatch("[a-z]+") do
        local part=word:gsub("mesh$","")
        if part=="body" or part=="lowerbody" or part=="leg" or part=="legs" or
           part=="pants" or part=="shorts" or part=="skirt" or part=="feet" or
           part=="boots" or part=="shoes" then return true,name end
    end
    return false,name
end
local function hideLocalMeshes()
    local previous=first.downView
    first.shown=0
    first.downView=lookingDown()
    local labels
    if first.downView and not previous then
        log("body view checking local components")
        labels={}
    elseif previous and not first.downView then
        log("body view hidden")
    end
    local kept,covered,shadows=0,0,0
    local class=StaticFindObject("/Script/Engine.MeshComponent")
    if not valid(class) then return 0 end
    local direct=first.route.mode=="pawn"
    local count=0
    for _,item in pairs(pc.Pawn:K2_GetComponentsByClass(class) or {}) do
        local mesh=value(item)
        local owner=valid(mesh) and mesh:GetOwner()
        if owner and valid(owner) and owner:GetAddress()==first.owner then
            -- OwnerNoSee depends on the view actor. On a camera proxy, use the
            -- mesh's in-game flag locally without propagating it to children.
            local id=mesh:GetAddress()
            local property=direct and "bOwnerNoSee" or "bHiddenInGame"
            local show=false
            if first.downView and (first.changed[id] or mesh[property]==false) then
                local match,label=bodyPart(mesh)
                show=match
                if labels and #labels<16 then labels[#labels+1]=(match and "+" or "-")..label end
            end
            if show then
                -- Never reveal a mesh hidden by the game or another mod.
                local entry=first.changed[id]
                if entry then assert(restoreOne(id,entry),"body visibility unavailable") end
                if mesh[property]==false then kept=kept+1 end
            else
                if mesh[property]==false then
                    local entry=first.changed[id] or {mesh=mesh,owner=first.owner,direct=direct}
                    first.changed[id]=entry
                    if not pcall(keepShadow,mesh,entry) then once("first-person hidden shadow unavailable") end
                    if direct then mesh:SetOwnerNoSee(true) else mesh:SetHiddenInGame(true,false) end
                end
                if mesh[property]~=true then error("missing visibility flag "..property) end
                if first.changed[id] and first.changed[id].shadow then shadows=shadows+1 end
                covered=covered+1
            end
            count=count+1
        end
    end
    first.shown=kept
    if labels then
        log(("body view visible=%d covered=%d components=%s"):format(kept,covered,table.concat(labels,",")))
    end
    return count,shadows
end
local function enterFirst(now)
    if first.pending or next(first.changed) or profile=="unknown" or (riding and flight.active) then return end
    local ok,route,why=pcall(viewInfo)
    if not ok or not route then
        once("first-person skipped: "..tostring(ok and why or route));return
    end
    first.pending={route=route,deadline=now+1.5,retry=now,rider=riding}
end
local function armReading()
    local ok,n=pcall(function() return system.CoreModule.OriginCameraBoneInfo.SpringArmLength end)
    if ok and finite(n) then return n end
end
local function mountReady(route)
    local distance=armReading()
    if route.mode~="proxy" or classLabel(pc:GetViewTarget())~="SPCameraManagerProxyActor" or
       classLabel(pc.PlayerCameraManager)~="SPPlayerCameraManager" or
       not distance or math.abs(distance-200)>15 then return false,"waiting for mounted camera" end
    local p=pc.Pawn:K2_GetActorLocation()
    local c=pc.PlayerCameraManager:GetCameraLocation()
    local r=math.sqrt((p.X-c.X)^2+(p.Y-c.Y)^2+(p.Z-c.Z)^2)
    return finite(r) and r>=90 and r<=360,"mount range="..tostring(math.floor(r))
end
local function tryCloseView(now)
    local req=first.pending
    if not req or now<req.retry then return end
    if target~=(riding and 200 or 40) or (riding and ride.first or allowFirst)==0 or
       (req.rider or false)~=riding or blocked() then
        if req.landing and riding then target=ride.zoom;nextScan=0 end
        first.pending=nil;return
    end
    local route,why=viewInfo()
    if not route or route.id~=req.route.id or route.manager~=req.route.manager or route.mode~=req.route.mode then
        if req.landing and riding then target=ride.zoom;nextScan=0 end
        first.pending=nil;log("first-person canceled: "..(why or "view changed"));return
    end
    local close,detail=(riding and mountReady or closeView)(route,req.transfer)
    if not close then
        if now<req.deadline then req.retry=now+0.08;return end
        first.pending=nil
        -- A stationary inspection view can outlast the initial entry window.
        -- Keep the request on the same actor until a verified close view returns.
        local arm=armReading()
        if not riding and profile=="foot" and route.mode=="proxy" and arm and math.abs(arm-150)<4 then
            first.resume={id=pawnId,route=route,retry=now+0.25}
            log("first-person waiting for close view "..detail)
            return
        end
        log("first-person skipped: outside close view "..detail)
        if riding then target=ride.zoom;nextScan=0 end
        return
    end
    first.pending=nil
    first.owner,first.route,first.rider=pawnId,route,riding
    first.shown=0
    first.body={levels={}}
    first.entered=now;first.refresh=now+0.5;first.auto=req.auto
    if riding then
        first.down,first.rear,first.aimAt=0,0,0
        -- The controlled pawn is the mount. Never hide its meshes or search for a rider.
        log(("mount first-person trial forward=60 lift=%d %s"):format(15+ride.lift*20,detail))
    else
        local hidden,count,shadows=pcall(hideLocalMeshes)
        if not hidden or count==0 then
            leaveFirst(now,"mesh check failed "..tostring(count));return
        end
        log(("first-person enter arm=1 meshes=%d route=%s shadows=%d switch=%s %s"):format(
            count,route.mode,shadows,tostring(req.transfer==true),detail))
    end
    target=1;nextScan=0;settle=now+0.35;followup=now+1.25
end
-- If the outgoing local pawn still exists, undo our two view offsets
-- before dropping its camera component. Do not retain it across the swap.
local function restoreViewOffsets()
    if not valid(proxy) or not valid(explore) then return end
    local owner=proxy:GetOwner()
    if not valid(owner) or owner:GetAddress()~=first.owner then return end
    local expected=explore:GetAddress()
    local function restore(items)
        if not items or #items>256 then return end
        items:ForEach(function(_,v)
            local item=value(v)
            local prop,data=item:GetPropertyAddress(),item:GetStructAddress()
            if prop and data and prop~=0 and data~=0 then
                -- -1 is restore-only. It cannot change zoom, flags or curves.
                assert(check(prop,data,expected,ride.zoom,0,-1,0,0,0,0,0,0,0,-1,-1,-1,-1,0,-1,-1))
            end
        end)
    end
    restore(proxy.CameraEntryPointData.EPConfigs)
    restore(proxy.EntryPointConfigMap)
    if valid(system) then restore(system.EntryPointConfigMap) end
end
local function guardFirst(now)
    if not valid(pc) or pc.bCinematicMode==true then first.resume=nil;flight.resume=nil end
    if not first.owner then
        if next(first.changed) and now>=first.retry then restoreMeshes(now) end
        return
    end
    if not ready or not valid(pc) or pc.bCinematicMode==true then leaveFirst(now,"camera unavailable");return end
    if not valid(pc.Pawn) or pc.Pawn:GetAddress()~=first.owner then
        flight.resume=nil
        if (first.rider or allowFirst==2) and not pcall(restoreViewOffsets) then once("view offset cleanup deferred") end
        pauseFoot(now,true);return
    end
    local view=pc:GetViewTarget()
    if (valid(view) and view:GetAddress() or 0)~=first.route.id then leaveFirst(now,"view changed");return end
    if not first.rider and allowFirst==2 and now>=(first.nextPitch or 0) then
        first.nextPitch=now+0.05
        if lookingDown()~=first.downView then first.refresh=0 end
    end
    if now>=first.refresh then
        first.refresh=now+0.5
        local route,why=viewInfo()
        if not route or route.manager~=first.route.manager then leaveFirst(now,why or "manager changed");return end
        if not first.rider and hideLocalMeshes()==0 then leaveFirst(now,"no local mesh") end
    end
end
-- Traverse a bounded ladder in either direction, including off-grid
-- positions left by a sensitivity change. Normal is the original V5 scale.
local function step(z,dir,level)
    local unit=({10,20,40})[level]
    if z>200 or (z==200 and dir>0) then unit=unit*2 end
    local offset=(z-200)/unit
    local index=dir>0 and math.floor(offset)+1 or math.ceil(offset)-1
    return math.max(40,math.min(800,200+index*unit))
end
local function redraw(save,reset,styleDelta)
    local reply=message(styleDelta and (styleDelta<0 and 8 or 9) or reset and 5 or save and 3 or 2)
    open=reply=="visible" or reply=="unsaved"
    if not open then mouse=false;once("menu could not display, check focus and borderless mode")
    elseif reply=="unsaved" then once("menu preferences could not be saved") end
    return reply=="visible"
end
local function closePanel()
    mouse=false
    if open then message(1);open=false;log("menu closed") end
end
local function mountInput(now,direction)
    local reset=selected==7 and direction>0
    if reset or selected==2 or (selected==5 and direction<0) then flight.resume=nil end
    local prev=target
    if selected==1 then
        ride.maximum=math.max(200,step(ride.maximum,direction,2))
        ride.zoom=math.min(ride.zoom,ride.maximum)
        if riding then target=math.min(target,ride.maximum) end
    elseif selected==2 then
        ride.zoom=math.max(200,math.min(ride.maximum,step(ride.zoom,direction,2)))
        if riding then leaveFirst(now,"mount zoom");target=ride.zoom end
    elseif selected==3 then ride.step=math.max(1,math.min(3,ride.step+direction))
    elseif selected==4 then ride.shoulder=direction>0 and 1 or 0
    elseif selected==5 then
        ride.first=direction>0 and 1 or 0
        if riding and ride.first==0 then leaveFirst(now,"mount option off") end
    elseif selected==6 then
        ride.lift=math.max(1,math.min(3,ride.lift+direction))
        if first.rider then first.entered=now;first.unsafe=nil end
    elseif reset then
        ride={maximum=800,zoom=480,step=2,shoulder=0,first=0,lift=3}
        if riding then leaveFirst(now,"mount reset");target=ride.zoom end
    else return end
    if riding and (prev~=target or selected==4 or selected==6 or reset) then
        nextScan=0;settle=now+0.35;followup=now+1.25
    end
    if redraw(true) then
        log(("mount preferences maximum=%d zoom=%d sensitivity=%d shoulder=%d firstPerson=%d height=%d"):format(
            ride.maximum,ride.zoom,ride.step,ride.shoulder,ride.first,ride.lift))
    end
end
-- Keep the combat selection separate from both exploration and mount zoom.
-- The game can change its field of view independently of arm length.
local function combatInput(direction)
    if selected==1 then
        battle.maximum=math.max(180,step(battle.maximum,direction,2))
        battle.start=math.min(battle.start,battle.maximum)
        battle.zoom=math.min(battle.zoom,battle.maximum)
    elseif selected==2 then
        battle.start=math.max(180,math.min(battle.maximum,step(battle.start,direction,2)))
        battle.zoom=battle.start
    elseif selected==3 then battle.step=math.max(1,math.min(3,battle.step+direction))
    elseif selected==4 then battle.enabled=direction>0 and 1 or 0
    elseif selected==5 and direction>0 then
        battle.maximum,battle.start,battle.zoom,battle.step,battle.enabled=800,420,420,2,1
    else return end
    if battle.state>0 and battle.state~=2 then
        battle.state=1;battle.stable=nil;nextScan=0
    end
    if redraw(true) then
        log(("combat preferences maximum=%d startup=%d sensitivity=%d enabled=%d"):format(
            battle.maximum,battle.start,battle.step,battle.enabled))
    end
end
local function battleTarget()
    if battle.enabled==1 and battle.state>0 and battle.state~=2 and profile=="foot" and not riding
        and not first.owner and pc.bCinematicMode~=true then return battle.zoom end
    return 0
end
local function battleState(state,reason)
    if state==battle.state then return end
    local prev=battle.state
    battle.state=state
    if state<=2 then battle.compressed=nil end
    if state~=4 then battle.stable=nil end
    if state<=2 or prev<=2 then nextScan=0 end
    if state<=2 or prev<=2 then settle=0.3+os.clock();followup=1.2+os.clock() end
    if open then redraw(false) end
    log(("combat %s selected=%d requested=%d"):format(reason,battle.zoom,battleTarget()))
end
local function endBattle()
    battle.recovery=nil
    battle.pending,battle.checkAt,battle.stable,battle.route=nil,nil,nil,nil
    battle.swap,battle.outside,battle.shoulderUsed,battle.aim=nil,nil,nil,nil
    if battle.state>0 then battle.lastEnd=os.clock() end
    battleState(0,"end")
end
local function suspendBattle()
    battle.pending,battle.stable=nil,nil
    if battle.state>0 then battleState(2,"paused for game camera") end
end
-- An actor change releases the old camera, not the user's combat selection.
-- Do not keep references to a departed character or accept wheel input
-- until either a settled combat view or a real exploration view returns.
local function swapBattle(now)
    battle.aim,battle.shoulderUsed,battle.recovery=nil,nil,nil
    if battle.state==0 and not battle.pending then return end
    battle.route,battle.pending,battle.checkAt=nil,nil,nil
    battle.swap,battle.outside=now,nil
    battleState(2,"character switch")
    log(("combat switch holding selected=%d exploration=%d"):format(battle.zoom,target))
end
-- Flight only. Only correct the two inputs to the spring calculation. Collision,
-- view rotation, vertical framing and FOV remain under game control.
local function alignBone(bone,distance,side)
    local offset=bone.SocketOffset
    if math.abs(offset.Y-side)>0.01 then offset.Y=side end
    if math.abs(bone.SpringArmLength-distance)>0.01 then bone.SpringArmLength=distance end
    return math.abs(bone.SpringArmLength-distance)<0.02 and math.abs(bone.SocketOffset.Y-side)<0.02
end
-- The 16:57:08 return stayed at Y=70, Z=-30 for several seconds
-- before blending along Y+Z=40. A blend alone cannot start recovery.
local function returningShoulder(length,y,z,prior)
    if math.abs(y+z-40)>1.5 then return false end
    -- A validated shot can shorten as the game blends the arm. Keep its
    -- progress through that motion, but never start twice on one switch.
    if prior and prior.shoulder then
        return length>=340 and length<=560 and y>=0 and y<=71.5
    end
    return not battle.shoulderUsed and length>=400 and length<=530 and
        math.abs(y-70)<=1.5 and math.abs(z+30)<=1.5
end
local function battleView(pawn)
    local manager=pc.PlayerCameraManager
    if not valid(manager) or not valid(system) then return end
    local bone=system.CoreModule.OriginCameraBoneInfo
    if not bone or not bone.SocketOffset then return end
    local fov,armLength=manager:GetFOVAngle(),bone.SpringArmLength
    local y,z=bone.SocketOffset.Y,bone.SocketOffset.Z
    if not finite(fov) or not finite(armLength) or not finite(y) or not finite(z) then return end
    local geometry=math.abs(y)<=3 and z>=34 and z<=46
    -- Both player-confirmed aim holds used 200 / +75 / -10. This shot
    -- belongs to the game even if it starts before combat or after a swap.
    local aim=math.abs(armLength-200)<=3 and math.abs(y-75)<=3 and math.abs(z+10)<=2
    if not geometry and not aim and battle.state==0 then return end
    local route=viewInfo()
    if not route or classLabel(manager)~="SPPlayerCameraManager" then return end
    local proxyView=route.mode=="proxy" and classLabel(pc:GetViewTarget())=="SPCameraManagerProxyActor"
    if not proxyView and route.mode~="pawn" then return end
    if aim then return "aim" end
    if not geometry then
        if battle.swap and battle.enabled==1 and proxyView and math.abs(fov-80)<=0.5 and
           finite(bone.SocketOffset.X) and math.abs(bone.SocketOffset.X)<1 and returningShoulder(armLength,y,z,battle.recovery) then
            return "returning",armLength,nil,route
        end
        -- An Ultimate can switch view actors, cross Z=0 and pass through
        -- 80 degrees several times. Release the wheel only on a recognizable
        -- exploration shot, including the 60 degree near stop.
        local selected=math.abs(armLength-target)<16 and math.abs(y-lateral(target))<=5
        local stock=math.abs(armLength-220)<5 and math.abs(fov-90)<1 and math.abs(y-70)<3
        if z<=(battle.swap and -5 or -10) and fov>=50 and (selected or stock) then return "outside" end
        return
    end
    if not proxyView then return end
    if armLength<140 or armLength>850 or math.abs(fov-80)>2 then return end
    local pos,eye=pawn:K2_GetActorLocation(),manager:GetCameraLocation()
    local dx,dy,dz=pos.X-eye.X,pos.Y-eye.Y,pos.Z-eye.Z
    local range=math.sqrt(dx*dx+dy*dy+dz*dz)
    if not finite(range) or range<120 then return end
    -- The recorded close-up regained its normal FOV while still converging
    -- on the action. Wait for range as well before reapplying a selection.
    if battle.state==2 and range<armLength*0.8 then return end
    return "fight",armLength,range,route
end
local function watchBattle(now,pawn,scroll)
    if profile~="foot" or riding then return end
    if pc.bCinematicMode==true then
        battle.outside,battle.route,battle.recovery=nil,nil,nil
        suspendBattle();return
    end
    if not scroll and battle.checkAt and now<battle.checkAt then return end
    battle.checkAt=now+(battle.swap and 0.05 or 0.1)
    local ok,mode,length,range,route=pcall(battleView,pawn)
    if mode~="outside" then battle.outside=nil end
    if mode=="aim" then
        if not battle.aim then log("combat aim held, leaving camera to game") end
        battle.aim,battle.route,battle.recovery,battle.swap=true,nil,nil,nil
        suspendBattle();return
    elseif battle.aim then
        battle.aim=nil
        log("combat aim ended")
    end
    if battle.swap and now-battle.swap>15 and not battle.pending then
        log("combat switch timed out")
        endBattle();return
    end
    if not ok or not mode then battle.route=nil;suspendBattle();return end
    if mode=="outside" then
        battle.route=nil
        if battle.swap then
            suspendBattle()
            battle.outside=battle.outside or now
            if now-battle.outside<0.3 then return end
        end
        endBattle();return
    end
    if battle.route and (route.manager~=battle.route.manager or route.id~=battle.route.id) then
        battle.recovery=nil
        suspendBattle()
    end
    battle.route=route
    if mode=="returning" then suspendBattle();return end
    if battle.state==0 or battle.state==2 then
        if not battle.pending or now-battle.lastMatch>0.65 then battle.pending=now end
        battle.lastMatch=now
        -- A close-up can briefly look normal for up to four tenths of a
        -- second between cuts. Ordinary combat entry remains responsive.
        -- V6.7.1 also resumed for 210-312 ms between non-Ultimate
        -- shots. Give those the same settling time as the narrow cuts.
        local grace=battle.state==2 and 0.5 or 0.09
        if now-battle.pending<grace then return end
        battle.pending,battle.swap=nil,nil
        if first.owner or first.pending then pauseFoot(now,false) end
        battleState(1,battle.state==2 and "resumed" or "start")
        return
    end
    if battle.enabled~=1 then return end
    -- At 11:06:44 the arm was 800 while the camera was 254 away.
    -- Do not push through collision, or treat a close shot as wheel input.
    -- Record each mismatch once and distinguish it from a stock preset.
    local compressed=math.abs(length-battle.zoom)<=5 and range<length*0.68
    if compressed and not battle.compressed then
        battle.compressed=now
        log(("combat close view selected=%d arm=%.1f range=%.1f"):format(battle.zoom,length,range))
    elseif battle.compressed and not compressed then
        log(("combat close view ended seconds=%.2f arm=%.1f range=%.1f"):format(
            now-battle.compressed,length,range))
        battle.compressed=nil
    end
    -- A config write alone is not evidence that the game used the value.
    if math.abs(length-battle.zoom)<=5 and math.abs(range-length)<=math.max(55,length*0.18) then
        if not battle.stable then battle.stable=now end
        if now-battle.stable>=0.2 then battleState(4,"zoom confirmed") end
    else
        battle.stable=nil
        battleState(3,"waiting for zoom")
    end
end
local function battleWheel(now,n)
    if battleTarget()==0 then return end
    local prior=battle.zoom
    local ticks=math.min(12,math.max(1,math.floor(math.abs(n)+0.5)))
    for _=1,ticks do
        battle.zoom=math.max(180,math.min(battle.maximum,step(battle.zoom,n>0 and -1 or 1,battle.step)))
    end
    if prior~=battle.zoom then
        nextScan=0;battle.stable=nil;settle=now+0.35;followup=now+1.25
        if battle.state==3 then
            if open then redraw(false) end
        else battleState(3,"checking zoom") end
        log(("combat wheel selected=%d"):format(battle.zoom))
    end
end
local function switchTab(page)
    tab=page;selected=1;redraw(false)
    log(page==2 and "menu tab combat" or page==1 and "menu tab mount" or "menu tab on foot")
end
-- Some builds can expose a real boom through the local calculation unit.
-- Reacquire the object for every edit, including release. Never move an
-- actor, change collision or carry a component reference between frames.
local function localSpring(unit)
    local c=unit.CurrentSpringArm
    if not valid(c) then return end
    local typ=StaticFindObject("/Script/Engine.SpringArmComponent")
    if not valid(typ) or not c:IsA(typ) or not c:IsActive() then return end
    local owner=c:GetOwner()
    local view=pc:GetViewTarget()
    if not valid(owner) or not valid(view) or classLabel(view)~="SPCameraManagerProxyActor" or
       not valid(pc.Pawn) or pc.Pawn:GetAddress()~=pawnId or not pc:IsLocalController() or
       not pc.Pawn:IsLocallyControlled() then return end
    local id=owner:GetAddress()
    if id~=pawnId and id~=view:GetAddress() then return end
    return c
end
local function releaseSpring()
    local edit=flight.component
    if not edit then return true end
    local ok,done=pcall(function()
        if not valid(system) or edit.pawn~=pawnId then return false end
        local unit=system.CoreModule.SpringArmCalculationUnit
        if not valid(unit) or unit:GetAddress()~=edit.unit then return false end
        local c=localSpring(unit)
        if not c or c:GetAddress()~=edit.id then return false end
        if c.TargetArmLength~=edit.last then return true end
        c.TargetArmLength=edit.original
        return math.abs(c.TargetArmLength-edit.original)<0.02
    end)
    flight.component=nil
    if not ok or not done then
        live.reason="spring component changed"
        once("flight spring release unavailable")
        return false
    end
    log("flight spring component released")
    return true
end
-- Register the current asset, component and system as weak UObject
-- identities. A scan is allowed to switch owners. A click between a
-- switch and its first complete scan must wait for the new camera.
local lastAudit
local function ownerKey()
    local asset=proxy.CameraEntryPointData
    if not valid(asset) then return end
    return table.concat({pawnId,proxy:GetAddress(),asset:GetAddress(),system:GetAddress()},"/")
end
local function registerOwners(operation)
    local asset=proxy.CameraEntryPointData
    if not valid(asset) then return end
    return inspect(operation,asset:GetAddress(),proxy:GetAddress(),system:GetAddress())
end
local function rememberProfile(total,movement,audit)
    live.owner,live.count=nil,nil
    if not audit or movement~=0 then live.reason="partial scan";return end
    if profile~="foot" and profile~="mount" then return end
    live.owner,live.count=ownerKey(),total
end
local function restoreStock(returning)
    if live.reason then return "restart "..live.reason end
    if not ready or battle.state~=0 or battle.pending or first.owner or first.pending or next(first.changed) or
       (not returning and (not live.owner or target<40 or (profile~="foot" and profile~="mount"))) then
        return "restart return to third person"
    end
    local route=viewInfo()
    if not route or route.mode~="proxy" or classLabel(pc.PlayerCameraManager)~="SPPlayerCameraManager" or
       classLabel(pc:GetViewTarget())~="SPCameraManagerProxyActor" or
       not pc:IsLocalController() or not pc.Pawn:IsLocallyControlled() then return "restart unexpected view" end
    local owner=ownerKey()
    if not owner or (not returning and live.owner~=owner) then return "restart camera owner changed" end
    local args={}
    local function collect(owner,key,scope)
        local records=owner[key]
        assert(records and #records<=87)
        records:ForEach(function(_,v)
            local item=value(v)
            local prop,data=item:GetPropertyAddress(),item:GetStructAddress()
            assert(prop and data and prop~=0 and data~=0 and #args<87*3)
            args[#args+1]=scope
            args[#args+1]=prop
            args[#args+1]=data
        end)
    end
    collect(proxy.CameraEntryPointData,"EPConfigs",1)
    collect(proxy,"EntryPointConfigMap",2)
    collect(system,"EntryPointConfigMap",4)
    local count=#args//3
    if (count~=67 and count~=85 and count~=87) or (not returning and count~=live.count) then
        return "restart incomplete camera set"
    end
    if ownerKey()~=owner or registerOwners(11)~="owners" then return "restart unavailable owners" end
    return inspect(returning and 10 or 7,table.unpack(args))
end
-- While Off, old inactive presets can still be resident in memory. Only
-- revisit on a newly active local owner. Never apply the mod or dereference
-- an old destination here. A clean character has no matching edits.
local function releaseReturning()
    local owner=ownerKey()
    if not owner or live.released==owner then return end
    ready=true
    local ok,result=pcall(restoreStock,true)
    ready=false
    if not ok or type(result)~="string" then result="restart verification unavailable" end
    if result=="unchanged" or result:match("^restored ") then
        live.released=owner
        if result~="unchanged" then
            live.deferred=result:find("deferred=",1,true)~=nil
            log("live off returning "..result)
        end
    elseif result~="restart unexpected view" then
        once("live off returning "..result)
    end
end
local function switchLive(now)
    if enabled==active or baseline then return end
    if enabled==0 then
        releaseSpring()
        local ok,result=pcall(restoreStock)
        if not ok or type(result)~="string" then result="restart verification unavailable" end
        log("live off "..result)
        if not result:match("^restored ") then return end
        live={deferred=result:find("deferred=",1,true)~=nil,released=live.owner}
        first.resume=nil
        flight.active,flight.scoped,flight.confirmed=false,false,false
        flight.route,flight.resume,flight.stall,flight.owner=nil,nil,nil,nil
    else
        if not valid(pc.Pawn) or flag(function() return pc:IsLocalController() end)~=true or
           flag(function() return pc.Pawn:IsLocallyControlled() end)~=true then
            log("live on restart local player unavailable");return
        end
        live={}
        log("live on target="..target)
    end
    active,ready=enabled,false
    lastAudit=nil;lastSummary=false
    proxy,pawnId,arm,camera=nil,nil,nil,nil
    profile="unknown"
    nextScan,nextSample,settle,followup=0,0,now+0.35,now+1.25
end
-- Match the visual order. Row 4 is the original on-foot switch. The
-- other profiles need their own header ID because row 4 is a setting.
local menuOrder={
    [0]={13,4,1,2,3,5,6,7,12},
    [1]={13,11,1,2,3,4,5,6,7,12},
    [2]={13,11,1,2,3,4,5,12}
}
local function menuInput(now)
    if not panel then return end
    if pc.bCinematicMode==true then closePanel();return end
    if not homeKey then homeKey={KeyName=FName("Home")} end
    if pc:WasInputKeyJustPressed(homeKey) then
        if open then closePanel()
        else
            tab=active==0 and 0 or battle.state>0 and 2 or riding and 1 or 0
            selected=active==1 and 1 or 4
            redraw(false)
            if open then log("menu opened") end
        end
        return
    end
    if not open then return end
    local status=message(4)
    if not status or status=="hidden" then closePanel();return end
    if status=="moved" or status=="move failed" then
        log(status=="moved" and "menu position saved" or "menu position save failed")
        return
    end
    local row,action=status:match("^click (%d+) (%-?[012])$")
    local cursor=status=="mouse" or row~=nil
    if cursor~=mouse then
        mouse=cursor
        log(mouse and "menu mouse on" or "menu mouse off")
    end
    -- Showing the game cursor must not dismiss the panel. Ignore keyboard
    -- changes during other cursor-driven UI, but allow Home to close it.
    if not row and (mouse or pc.bShowMouseCursor==true) then return end
    if not arrows then
        arrows={}
        for _,k in ipairs({"Up","Down","Left","Right","PageUp","PageDown"}) do arrows[k]={KeyName=FName(k)} end
    end
    if row=="8" or row=="9" or row=="10" then switchTab(tonumber(row)-8);return end
    if not row and pc:WasInputKeyJustPressed(arrows.PageUp) then switchTab((tab+2)%3);return end
    if not row and pc:WasInputKeyJustPressed(arrows.PageDown) then switchTab((tab+1)%3);return end
    if row then
        local id=tonumber(row)
        if id==11 and tab==0 then id=4 end
        if id~=11 and id~=12 and id~=13 and (id<1 or id>(tab==2 and 5 or 7)) then return end
        -- A single click can go directly from the first to the third choice.
        if math.abs(tonumber(action))==2 and id~=3 and not (tab==0 and id==5 or tab==1 and id==6) then return end
        selected=id
        log(("menu click row=%d change=%s"):format(selected,action))
        if action=="0" then redraw(false);return end
    else
        local delta=pc:WasInputKeyJustPressed(arrows.Up) and -1 or pc:WasInputKeyJustPressed(arrows.Down) and 1
        if delta then
            local order=menuOrder[tab]
            for i,id in ipairs(order) do
                if selected==id then selected=order[(i-1+delta)%#order+1];break end
            end
            redraw(false);return
        end
    end
    local direction=tonumber(action) or pc:WasInputKeyJustPressed(arrows.Left) and -1 or
        pc:WasInputKeyJustPressed(arrows.Right) and 1 or 0
    if direction==0 then return end
    if selected==12 then redraw(false,false,direction);return end
    if selected==13 then
        -- Left / Off prevents fading. Preserve the existing KeepVisible INI
        -- value and the companion's ABI so switching builds needs no migration.
        closeUp.on=direction<0 and 1 or 0
        closeUp.after=0
        closeUp.status=closeUp.failed and 4 or 0
        log(("close-up preference=%d status=%d censor=%s"):format(closeUp.on,closeUp.status,closeUp.on==1 and "off" or "on"))
        redraw(true)
        return
    end
    if selected==11 or (tab==0 and selected==4) then
        enabled=direction>0 and 1 or 0
        switchLive(now)
        redraw(true)
        log(("menu mod enabled=%d active=%d"):format(enabled,active))
        return
    end
    if tab==2 then combatInput(direction);return end
    if tab==1 then mountInput(now,direction);return end
    local oldTarget,oldStart,oldStep,oldEnable,oldMax=target,initial,sensitivity,enabled,maximum
    local oldFirst,oldShoulder=allowFirst,shoulder
    local reset=selected==7 and direction>0
    if selected==1 then
        maximum=step(maximum,direction,2)
        initial=math.min(initial,maximum)
        if riding then footZoom=math.min(footZoom,maximum) else target=math.min(target,maximum) end
    elseif selected==2 then initial=math.min(maximum,step(initial,direction,2))
    elseif selected==3 then sensitivity=math.max(1,math.min(3,sensitivity+direction))
    elseif selected==5 then
        allowFirst=math.max(0,math.min(2,allowFirst+direction))
        if first.owner and not first.rider then
            first.refresh,first.nextPitch,first.down,first.clear=0,0,nil,nil
            first.body={levels={}}
            if (first.advance or 0)>0 then first.strideUntil=now+0.20 end
            first.advance=nil
            nextScan=0
        end
        if allowFirst==0 then
            first.resume=nil
            if not riding then leaveFirst(now,"option off") end
        end
    elseif selected==6 then shoulder=direction>0 and 1 or 0
    elseif reset then
        first.resume=nil
        if riding then footZoom=800 else leaveFirst(now,"reset");target=800 end
        initial,sensitivity,enabled,maximum,allowFirst,shoulder=800,2,1,800,0,0
    end
    if reset then switchLive(now) end
    if target~=oldTarget or oldShoulder~=shoulder then
        nextScan=0;settle=now+0.35;followup=now+1.25
        log(("menu target=%d lateral=%d"):format(target,lateral(target)))
    end
    local save=maximum~=oldMax or initial~=oldStart or sensitivity~=oldStep or enabled~=oldEnable or
        allowFirst~=oldFirst or oldShoulder~=shoulder or reset
    if redraw(save,reset) and save then
        log(("preferences startup=%d sensitivity=%d nextLaunch=%d maximum=%d firstPerson=%d shoulder=%d"):format(initial,sensitivity,enabled,maximum,allowFirst,shoulder))
    end
end
local function wheel(now,n)
    if n==0 or battle.aim or blocked() then return end
    if battle.state>0 or battle.pending then battleWheel(now,n);return end
    if riding then flight.resume=nil else first.resume=nil end
    local near=riding and 200 or 40
    local far=riding and ride.maximum or maximum
    local level=riding and ride.step or sensitivity
    -- Require a separate wheel event at the closest stop. A fast sweep
    -- must stop at 40 on foot or 200 on a mount before entering first person.
    if first.owner then
        if n<0 then leaveFirst(now,"wheel") end
        return
    end
    if first.pending and n<0 then first.pending=nil;return end
    if (riding and ride.first or allowFirst)>0 and target==near and n>0 then enterFirst(now);return end
    local ticks=math.min(12,math.max(1,math.floor(math.abs(n)+0.5)))
    local previous=target
    -- Smaller steps up close. The same ladder is traversed in both directions.
    for _=1,ticks do
        target=math.max(near,math.min(far,step(target,n>0 and -1 or 1,level)))
    end
    if previous~=target then
        nextScan=0
        settle=now+0.35
        followup=now+1.25
        log(("wheel target=%d"):format(target))
    end
end

-- These signatures come from repeated complete scans on the Global client.
-- Never infer a mount from speed, a low camera, or a combat shot.
local function syncProfile(now,total,matched,speedOff,presets)
    local name="unknown"
    if matched==6 and total==67 and speedOff==4 and presets==12 then name="mount"
    -- Both on-foot sets have the same six exploration and speed presets.
    -- The fourth party member reported 87 entries after dismount.
    elseif matched==6 and (total==85 or total==87) and speedOff==2 and presets==6 then name="foot" end
    if name~=profile then
        endBattle()
        flight.active,flight.resume,flight.since=false,nil,nil
        flight.route,flight.lastMode=nil,nil
        flight.stall,flight.field=nil,nil
        log("camera profile="..name);profile=name
    end
    if name=="unknown" then
        local wasActive=first.owner~=nil
        if first.resume and first.resume.swap then first.resume=nil end
        leaveFirst(now,"unrecognized camera")
        return wasActive
    end
    if first.resume and first.resume.swap and now>first.resume.swap then first.resume=nil end
    if riding==(name=="mount") then
        if not riding and first.resume and first.resume.swap then
            retryFoot(now)
            if first.pending and first.pending.transfer then
                tryCloseView(now)
                -- Reapply the one-unit view in this tick on a clean swap.
                return first.owner~=nil
            end
        end
        return false
    end
    if not riding then
        if first.owner then pauseFoot(now,true) end
        first.pending=nil
        if first.resume then first.resume.swap=nil;first.resume.stable=nil end
        footZoom=math.max(40,target)
        riding=true;target=ride.zoom
    else
        leaveFirst(now,"dismount")
        riding=false;target=math.min(maximum,footZoom)
        if first.resume then first.resume.retry=now+0.4;first.resume.stable=nil;first.resume.dismount=true end
    end
    settle=now+0.4;followup=now+1.25
    log(("profile switch riding=%s target=%d resumeFirst=%s"):format(tostring(riding),target,tostring(first.resume~=nil)))
    if open then switchTab(riding and 1 or 0) end
    return true
end
local function scan(now,repeatPass)
    nextScan=now+0.5
    ready=false
    if not valid(pc) then pc=FindFirstOf("SPPlayerController") end
    if active==0 and not live.deferred then return end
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
    if active==0 then
        local ok=pcall(releaseReturning)
        ready=false
        if not ok then once("live off returning owner unavailable") end
        return
    end
    if not valid(explore) then
        explore=StaticFindObject("/Script/SPGameFramework.SPExploreCameraStateEntryPointConfigStruct")
    end
    if not valid(explore) then return end
    local expected=explore:GetAddress()
    if not expected or expected==0 then return end
    local offset=lateral(target)
    local body=first.owner and not first.rider and not riding and profile=="foot" and allowFirst==2 and target==1
    local lift=first.rider and 15+ride.lift*20 or body and bodyLift or 0
    local advance=body and (first.advance or 0) or (first.rear or 0)
    local lo,hi,airZoom,airSide=flightSettings()
    if live.lastPawn~=pawnId then lo,hi,airZoom,airSide=0,0,0,0 end
    live.lastPawn=pawnId
    local requested,keys=battleTarget(),0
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
                local result=check(prop,data,expected,target,offset,lift,lo,hi,airZoom,airSide,lift>0 and first.down or 0,advance,requested,
                    flight.motion or -1,flight.angles or -1,flight.absolute or -1,flight.additive or -1,flight.socketModes or 0,
                    flight.sprintStart or -1,flight.sprintLoop or -1)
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
                elseif result:find("^battle ") then
                    if result:find("^battle selected") then keys=keys+1 end
                    once(where.." "..result)
                elseif result:find("^flight ") then
                    once(where.." "..result)
                    if where=="player" and flight.lastMode=="fast" and flight.scoped then
                        local preset=result:match("boostPreset=([%d/]+)")
                        local refresh=result:match("boostRefresh=([%w%-]+)")
                        if preset and refresh then
                            local summary=("boost player before=%s requested=%d refresh=%s"):format(preset,airZoom,refresh)
                            if flight.lastPreset~=summary then log(summary);flight.lastPreset=summary end
                        end
                    end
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
    local audit=registerOwners(1)=="audit"
    if not audit then once("camera owner registration unavailable");return end
    if audit then audit=inspect(3)=="scope" end
    collect(proxy.CameraEntryPointData,"EPConfigs","asset")
    if audit then
        local airborne=flight.scoped and flight.route and riding and flight.active and flight.owner==pawnId and
            profile=="mount" and not first.owner and not blocked() and pc.bCinematicMode~=true
        audit=inspect(airborne and 8 or 4)=="scope"
    end
    collect(proxy,"EntryPointConfigMap","player")
    if audit then audit=inspect(5)=="scope" end
    collect(system,"EntryPointConfigMap","system")
    if stopped then return end
    ready=not stopped and matched>0
    local changed=syncProfile(now,total,matched,speedOff,presets)
    if not pcall(rememberProfile,total,movement,audit) then live.reason="owner unavailable" end
    -- Apply the newly selected zoom in the same game tick, at most once.
    if changed or (not repeatPass and profile=="mount" and airZoom==0 and flight.low~=nil and
       (flight.low~=0 or flight.high~=0)) then
        if repeatPass then ready=false;nextScan=now+0.25;return end
        return scan(now,true)
    end
    if audit and ready then
        local state=inspect(2)
        if state then
            local report="off audit profile="..profile.." "..state
            if report~=lastAudit then log(report);lastAudit=report end
        end
    end
    if ready and not first.owner then
        local ok,route,why=pcall(viewInfo)
        if not ok or not route then once("camera route unavailable: "..tostring(ok and why or route)) end
    end
    local summary=("entries=%d centered=%d pitch=%d movement=%d target=%d split=%d speedOff=%d presets=%d lateral=%d"):format(
        total,matched,pitch,movement,target,splits,speedOff,presets,offset)
    if requested>0 then summary=summary..(" combatRequest=%d combatRecords=%d"):format(requested,keys) end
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
    if battle.state>0 then
        fields[#fields+1]=(" combatSelected=%d combatRequest=%d"):format(battle.zoom,battleTarget())
    end
    if ok and bone then
        add("arm",function() return bone.SpringArmLength end)
        if riding or battle.state>0 or (battle.lastEnd and os.clock()-battle.lastEnd<10) then
            add("socketX",function() return bone.SocketOffset.X end)
            add("socketZ",function() return bone.SocketOffset.Z end)
        end
        add("socketY",function() return bone.SocketOffset.Y end)
        add("lagY",function() return bone.RelLocationLagOffset.Y end)
    end
    return table.concat(fields)
end

-- Observe the rendered view via Unreal getters. A pawn-to-camera measurement
-- includes the camera pivot, collision and lag. Never feed it into wheel state.
-- Validate ownership and the proxy on the slower sampling path. Takeoff
-- and landing are wider transitions than the two steady flight views.
local function watchFlight(now,manager)
    flight.route=nil
    if not riding or profile~="mount" or pc.bCinematicMode==true then
        flight.active,flight.resume,flight.since=false,nil,nil;return
    end
    local ok,fov,z,x,actual=pcall(function()
        local bone=system.CoreModule.OriginCameraBoneInfo
        return manager:GetFOVAngle(),bone.SocketOffset.Z,bone.SocketOffset.X,bone.SpringArmLength
    end)
    if not ok or not finite(fov) or not finite(z) or not finite(x) or not finite(actual) then
        flight.since=nil;return
    end
    -- The first transition sample on Global was 82.4 degrees with the
    -- arm already at 127. Waiting for 84 triggered the clearance fallback.
    local takeoff=first.rider and fov>=81.5 and x<55 and actual>18 and z>10
    if (fov>=93 and z>8) or takeoff then
        flight.since=nil
        if not flight.active then
            flight.active=true
            flight.stall,flight.field=nil,nil
            log(("flight start selected=%d arm=%.1f fov=%.1f"):format(target,actual,fov))
        end
        if first.rider then
            flight.resume={id=pawnId,route=first.route}
            leaveFirst(now,"takeoff")
        end
        first.pending=nil
        if (flight.low~=0 or flight.high~=0) and classLabel(manager)=="SPPlayerCameraManager" then
            local route=viewInfo()
            if route and route.mode=="proxy" and classLabel(pc:GetViewTarget())=="SPCameraManagerProxyActor" then
                flight.route,flight.owner=route,pawnId
            end
        end
        return
    end
    if not flight.active then return end
    if fov>91 or z> -10 or math.abs(x)>2 or math.abs(actual-target)>18 or blocked() then
        flight.since=nil;return
    end
    if not flight.since then flight.since=now;return end
    if now-flight.since<0.45 then return end
    local saved=flight.resume
    flight.active,flight.resume,flight.since=false,nil,nil
    flight.lastMode=nil
    log(("flight end target=%d arm=%.1f"):format(target,actual))
    if not saved or saved.id~=pawnId or ride.first~=1 or next(first.changed) then return end
    local route=viewInfo()
    if not route or route.manager~=saved.route.manager or route.id~=saved.route.id or route.mode~=saved.route.mode then return end
    target=200;nextScan=0
    first.pending={route=route,rider=true,landing=true,deadline=now+1.6,retry=now+0.12}
    log("mount first-person resuming after landing")
end
-- Some builds expose a desired camera bone as well as the origin sample.
-- Only inspect the local camera module's reflected schema after a stall.
-- Keep names between frames, never a module, property or camera reference.
local function inheritedProperties(schema,visit)
    local seen={}
    for level=1,8 do
        if not schema then break end
        local ok,validType=pcall(function() return schema:IsValid() end)
        if ok and not validType then break end
        local found=false
        schema:ForEachProperty(function(p)
            local name=p:GetFName():ToString()
            if seen[name] then return end
            seen[name]=true
            if visit(p,name) then found=true;return true end
        end)
        if found then break end
        local got,parent=pcall(function() return schema:GetSuperStruct() end)
        if not got or parent==schema then break end
        schema=parent
    end
end
local function schemaInput(schema)
    local candidates,names={},{}
    local origin=false
    inheritedProperties(schema,function(p,k)
        if #names<24 and #k<64 and (k:find("Bone") or k:find("Zoom") or k:find("SpringArm") or
            k:find("Camera") or k:find("State") or k:find("Movement")) then names[#names+1]=k end
        if k~="OriginCameraBoneInfo" and k~="TargetCameraBoneInfo" and k~="DesiredCameraBoneInfo" then return end
        if not p:GetFullName():match("^StructProperty[ :]") then return end
        if p:GetStruct():GetFName():ToString()~="SPCameraBoneInfo" then return end
        if k=="OriginCameraBoneInfo" then origin=true else candidates[#candidates+1]=k end
    end)
    once("flight core fields="..table.concat(names,",").." targetCount="..#candidates.." origin="..tostring(origin))
    if origin and #candidates==1 then return candidates[1],true end
    return nil,origin or #candidates>0
end
local function boostField(core)
    local ok,schema=pcall(function() return core:GetClass() end)
    if ok and schema then
        local key,recognized=schemaInput(schema)
        if recognized then return key end
    end
    -- A valid class wrapper may expose none of the module's actual fields.
    -- In that case also try the schema on the owning system property.
    local declared
    inheritedProperties(system:GetClass(),function(p,k)
        if k=="CoreModule" then
            if p:GetFullName():match("^StructProperty[ :]") then declared=p:GetStruct() end
            return true
        end
    end)
    if declared then
        local key,recognized=schemaInput(declared)
        if recognized then return key end
    end
    local got,prop,data=pcall(function() return core:GetPropertyAddress(),core:GetStructAddress() end)
    if not got or not prop or not data or prop==0 or data==0 then return end
    local report=inspect(9,prop,data)
    if not report then return end
    once("flight core struct "..report)
    local key=report:match("^input=(%w+) ")
    if key=="TargetCameraBoneInfo" or key=="DesiredCameraBoneInfo" then return key end
end
-- Distinguish an arm stuck at boost entry from takeoff, braking, obstacle
-- compression or interpolation. Do not write to the final view or FOV.
-- Inspect only reflected members of the current player's camera. A held
-- spring input is useful only if it tracks the same full-boost shot on
-- consecutive frames. Never drive blend history, solved lengths or POVs.
local function unitInput(core,bone,length)
    local declared
    inheritedProperties(system:GetClass(),function(p,k)
        if k=="CoreModule" and p:GetFullName():match("^StructProperty[ :]") then
            declared=p:GetStruct()
            return true
        end
    end)
    local schema=declared or core:GetClass()
    local unitType,unitKind
    inheritedProperties(schema,function(p,k)
        if k=="SpringArmCalculationUnit" then
            unitKind=p:GetFullName():match("^([%w_]+)")
            if unitKind=="StructProperty" then unitType=p:GetStruct() end
            return true
        end
    end)
    if not unitKind then once("flight spring unit missing");return end
    if unitKind~="ObjectProperty" and unitKind~="ObjectPtrProperty" and not unitType then
        once("flight spring unit unsupported "..unitKind);return
    end
    local unit=core.SpringArmCalculationUnit
    if not unit then once("flight spring unit unavailable");return end
    local owner=0
    if not unitType then
        if not valid(unit) then once("flight spring unit inactive");return end
        unitType=unit:GetClass()
        owner=unit:GetAddress()
        if not owner or owner==0 then return end
    end
    local class=unitType:GetFName():ToString()
    local exact=class=="SPSpringArmCalculationUnit"
    local names,inputs={},{}
    local function inspectFields(record,stype,prefix)
        inheritedProperties(stype,function(p,key)
            local kind=p:GetFullName():match("^([%w_]+)") or "unknown"
            local sub,typ=nil,kind
            if kind=="StructProperty" then
                sub=p:GetStruct()
                typ=sub:GetFName():ToString()
            end
            if #names<32 and #key<=70 then names[#names+1]=prefix..key.."/"..typ end
            if not exact then return end
            local scalar=kind=="FloatProperty" or kind=="DoubleProperty"
            local path=prefix..key
            if scalar and (key=="TargetArmLength" or key=="TargetSpringArmLength" or
               key=="DesiredSpringArmLength" or key=="CurrentSpringArm" or key=="SpringArmLength") then
                inputs[#inputs+1]={object=record,key=key,path=path}
            elseif sub and typ=="SPCameraBoneInfo" and (key=="TargetCameraBoneInfo" or
                   key=="DesiredCameraBoneInfo" or key=="CurrentSpringArm") then
                local goal=record[key]
                inputs[#inputs+1]={object=goal,key="SpringArmLength",path=path..".SpringArmLength",pose=true}
            elseif prefix=="" and owner~=0 and key=="CurrentSpringArm" and
                   (kind=="ObjectProperty" or kind=="ObjectPtrProperty") then
                once("flight spring component class="..classLabel(record[key]))
                local c=localSpring(record)
                if c then inputs[#inputs+1]={object=c,key="TargetArmLength",
                    path="CurrentSpringArm.TargetArmLength",component=c:GetAddress()} end
            elseif prefix=="" and sub and key=="CurrentSpringArm" and typ:match("^SPSpringArm") then
                inspectFields(record[key],sub,"CurrentSpringArm.")
            end
        end)
    end
    inspectFields(unit,unitType,"")
    once(("flight spring class=%s kind=%s fields=%s inputs=%d"):format(class,unitKind,table.concat(names,","),#inputs))
    if #inputs~=1 then return end
    local v=inputs[1]
    if not v.object then return end
    local n=v.object[v.key]
    if not finite(n) then once("flight spring nonnumeric "..v.path);return end
    if math.abs(n-length)>0.5 then
        once(("flight spring differs field=%s value=%.1f arm=%.1f"):format(v.path,n,length))
        return
    end
    if v.pose then
        local socket=v.object.SocketOffset
        for _,axis in ipairs({"X","Y","Z"}) do
            if not socket or not finite(socket[axis]) or math.abs(socket[axis]-bone.SocketOffset[axis])>0.5 then return end
        end
    end
    return v,owner
end
local function requestSpring(core,bone,length,s)
    local v,owner=unitInput(core,bone,length)
    if not v then s.checked=true;return end
    if not s.spring then
        s.spring,s.unit,s.component=v.path,owner,v.component
        return
    end
    s.checked=true
    if s.spring~=v.path or s.unit~=owner or s.component~=v.component then return end
    if v.component then
        local previous=flight.component
        if previous and (previous.id~=v.component or previous.unit~=owner or previous.pawn~=pawnId) then return end
        local current=v.object[v.key]
        local original=previous and previous.last==current and previous.original or current
        flight.component={pawn=pawnId,unit=owner,id=v.component,original=original,last=target}
    end
    v.object[v.key]=target
    local readback=v.object[v.key]
    log(("flight spring request field=%s held=%.1f selected=%d readback=%s"):format(
        v.path,length,target,tostring(finite(readback) and math.abs(readback-target)<0.02)))
end
local function boostTarget(core,bone,length,fov,now)
    local offset=bone.SocketOffset
    if fov<114.8 or fov>115.2 or math.abs(offset.Z-20)>0.5 or
       math.abs(offset.X)>0.5 or length<199 or length>801 or math.abs(length-target)<=5 or
       blocked() or not flight.sprintLoop or flight.sprintLoop<0 then
        flight.stall=nil;return
    end
    local s=flight.stall
    if not s or s.zoom~=target or s.owner~=pawnId or s.view~=flight.route.id or
       s.manager~=flight.route.manager or now-s.last>0.25 or math.abs(s.length-length)>0.5 then
        flight.stall={zoom=target,owner=pawnId,view=flight.route.id,manager=flight.route.manager,
                      length=length,since=now,last=now,count=1}
        return
    end
    s.last=now
    if s.checked then return end
    s.count=s.count+1
    if s.count<3 or now-s.since<0.12 then return end
    -- The unit fallback requires a second, independently resolved sample.
    if flight.field~=false then
        local ok,k=pcall(boostField,core)
        flight.field=ok and k or false
        if not flight.field then once("flight boost target unavailable, checking spring unit") end
    end
    if not flight.field then
        local ok=pcall(requestSpring,core,bone,length,s)
        if not ok then s.checked=true;once("flight spring check unavailable") end
        return
    end
    s.checked=true
    local goal=core[flight.field]
    if not goal or not goal.SocketOffset then return end
    local arm,y,x,z=goal.SpringArmLength,goal.SocketOffset.Y,goal.SocketOffset.X,goal.SocketOffset.Z
    if not finite(arm) or not finite(x) or not finite(y) or not finite(z) or
       math.abs(arm-length)>0.5 or math.abs(x-offset.X)>0.5 or
       math.abs(z-offset.Z)>0.5 or math.abs(y-offset.Y)>0.5 then
        once("flight boost target differs from origin, skipping")
        return
    end
    -- One request per stalled selection. Success is checked against the
    -- next pre-correction samples, independently of this setter.
    goal.SpringArmLength=target
    log(("flight boost request field=%s held=%.1f selected=%d"):format(flight.field,length,target))
end
-- V6.15: one-frame camera requests. Only arm this path after the existing
-- profile/owner checks. Reloading is disabled by the preview installer.
local late={next=0}
if not baseline then
    local bridge=package.loadlib(library,"centered_viewport")
    if bridge then
        local ok,state=pcall(bridge)
        if ok and state=="ready" then late.bridge=bridge end
    end
end
-- Camera dithering is a per-primitive option on this build. Resolve the names
-- through reflection. Never assume ordinal values or install a material override.
do
    local changed,blockedMeshes={},{}
    local enum,meshClass,nearby,refresh,report=nil,nil,{},0,0
    -- NPCCharacter is absent on this build. Probing that missing class
    -- repeatedly blocked the game thread. Use only confirmed actor types.
    local sources={"SceneNPCActor","HumanFlowActor","PatrolNPC"}
    local cursor,batch=1,nil
    -- Callback gaps include game work and scheduling. Time the Lua driver
    -- and visibility path separately so a gap alone is never called a mod stall.
    local perf={queries=0,search=0}
    function closeUp.timing(begin,visible)
        local now=os.clock()
        local gap=perf.last and (begin-perf.last)*1000 or 0
        if perf.start and (begin-perf.start>=15 or perf.on~=closeUp.on) then
            if perf.frames>=2 then
                log(("timing keep=%d seconds=%.1f ticks=%d gapMax=%.1f gaps50=%d modMax=%.1f visibleMax=%.1f scans=%d scanMax=%.1f ms flowMax=%.1f ms slowSource=%s"):format(
                    perf.on,begin-perf.start,perf.frames,perf.gap,perf.long,perf.driver,perf.visible,perf.queries,perf.search,perf.flow,perf.source))
            end
            perf.start=nil
        end
        if not perf.start then
            perf.start,perf.on,perf.frames=begin,closeUp.on,0
            perf.gap,perf.long,perf.driver,perf.visible=0,0,0,0
            perf.queries,perf.search,perf.flow,perf.source=0,0,0,"none"
        end
        if closeUp.search then
            perf.queries=perf.queries+1
            perf.search=math.max(perf.search,closeUp.search)
        end
        perf.flow=math.max(perf.flow,closeUp.flowCost or 0)
        if closeUp.slowSource then perf.source=closeUp.slowSource end
        perf.frames=perf.frames+1
        perf.last=begin
        perf.gap=math.max(perf.gap,gap)
        if gap>=50 then perf.long=perf.long+1 end
        perf.driver=math.max(perf.driver,(now-begin)*1000)
        perf.visible=math.max(perf.visible,visible or 0)
    end
    local function status(n)
        if closeUp.status==n then return end
        closeUp.status=n
        if open then redraw(false) end
    end
    local classes,reported={},{}
    local function engineType(name)
        if not valid(classes[name]) then classes[name]=StaticFindObject("/Script/Engine."..name) end
        assert(valid(classes[name]),"camera class missing "..name)
        return classes[name]
    end
    local function resolve()
        local e=StaticFindObject("/Script/Engine.EDitherByCameraOption")
        if not valid(e) then e=FindObject("Enum","EDitherByCameraOption") end
        if not valid(e) then return end
        local keys={}
        e:ForEachName(function(name,k)
            local key=name:ToString():match("([^:]+)$")
            if key and math.type(k)=="integer" and k>=0 and k<=255 then keys[key]=k end
        end)
        local a,b,c=keys.FollowMesh,keys.ForceOn,keys.ForceOff
        if not a or not b or not c or a==b or a==c or b==c then return end
        return keys
    end
    local function ownerOf(mesh)
        local owner=valid(mesh) and mesh:GetOwner()
        return valid(owner) and owner:GetAddress() or nil
    end
    local function release(entry)
        local m=entry.mesh
        if ownerOf(m)~=entry.owner or m:GetAddress()~=entry.id then return true end
        -- A changed value now belongs to the game or another mod.
        if m.DitherByCameraOption~=entry.applied then return true end
        m:SetDitherByCameraOption(entry.previous)
        return m.DitherByCameraOption==entry.previous
    end
    local held,cameraFailed
    local function namedType(p)
        local ok,k=pcall(function() return p:GetFullName():match("^(%a+Property)[ :]") end)
        if ok and k then return k end
        for _,kind in ipairs({"BoolProperty","EnumProperty","ByteProperty","FloatProperty","DoubleProperty"}) do
            if PropertyTypes and PropertyTypes[kind] and p:IsA(PropertyTypes[kind]) then return kind end
        end
        return "unknown"
    end
    local function cameraSignature(s)
        local fn=StaticFindObject("/Script/SPGameFramework.SPCameraGameSystem:SetIgnoreDither")
        if not valid(fn) or fn:GetFName():ToString()~="SetIgnoreDither" then
            fn=nil
            s:GetClass():ForEachFunction(function(f)
                if f:GetFName():ToString()=="SetIgnoreDither" then fn=f;return true end
            end)
        end
        if not fn then return nil,"missing SetIgnoreDither" end
        local signature={}
        fn:ForEachProperty(function(p)
            signature[#signature+1]={name=p:GetFName():ToString(),kind=namedType(p)}
        end)
        local switch,reason,description=nil,nil,{}
        for i,p in ipairs(signature) do
            description[i]=p.kind.." "..p.name
            local name=p.name:lower():gsub("_","")
            if p.kind=="BoolProperty" and name=="inignoredither" then switch=i end
            if (p.kind=="EnumProperty" or p.kind=="ByteProperty") and name:match("reason$") then reason=i end
        end
        local desc=table.concat(description,", ")
        if switch and #signature==1 then return {order=1},desc end
        if switch and reason and #signature==2 then
            local e=StaticFindObject("/Script/SPGameFramework.ECameraIgnoreDitherReason")
            if not valid(e) then e=FindObject("Enum","ECameraIgnoreDitherReason") end
            if not valid(e) or e:GetFName():ToString()~="ECameraIgnoreDitherReason" then return nil,desc end
            local key
            e:ForEachName(function(v,n)
                if v:ToString():match("([^:]+)$")=="CameraDebugger" and math.type(n)=="integer" and n>0 and n<256 then key=n end
            end)
            if key then return {order=switch,reason=key},desc end
        end
        return nil,desc
    end
    local function setIgnore(h,on)
        local s=h.obj
        if not h.reason then s:SetIgnoreDither(on)
        elseif h.order==1 then s:SetIgnoreDither(on,h.reason)
        else s:SetIgnoreDither(h.reason,on) end
    end
    local function undo(h)
        local o=h.obj
        if not valid(o) or o:GetAddress()~=h.id or classLabel(o)~=h.class then return end
        setIgnore(h,false)
    end
    local function releaseCamera()
        if not held then return end
        if pcall(undo,held) then
            held=nil
            log("close-up released camera")
            return
        end
        held.tries=(held.tries or 0)+1
        if held.tries>=3 then
            held=nil
            closeUp.failed=true
            status(4)
            once("close-up camera restore failed, restart before testing again")
        end
    end
    local function requestCamera()
        local spec,desc=cameraSignature(system)
        if not spec then
            cameraFailed=true
            once("close-up camera unsupported "..desc)
            return
        end
        -- Remember the receiver even if the request raises after taking effect.
        spec.obj,spec.id,spec.class=system,system:GetAddress(),"SPCameraGameSystem"
        held=spec
        setIgnore(spec,true)
        log("close-up camera requested SetIgnoreDither("..desc..")")
    end
    local function controlCamera(want)
        if held then
            if held.tries or not want or cameraFailed then releaseCamera() end
        elseif want and not cameraFailed then
            local ok,err=pcall(requestCamera)
            if not ok then
                cameraFailed=true
                once("close-up camera control skipped "..tostring(err):sub(1,130))
                releaseCamera()
            end
        end
    end
    -- Pedestrians have a camera collision fade separate from the renderer.
    -- Resolve the live manager directly. Do not follow untyped flow fields or
    -- retain borrowed structs, edit class defaults or touch movement settings.
    local flow,nextFlow,flowConflict=nil,0,false
    local flowClass,flowKind,contactConflict=nil,nil,false
    local function field(schema,key)
        local kind
        inheritedProperties(schema,function(p,name)
            if name==key then kind=namedType(p);return true end
        end)
        return kind
    end
    local function object(o)
        if not o then return end
        local ok,live=pcall(function() return o.IsValid and o:IsValid() end)
        if ok and live then return o end
    end
    local function inWorld(o,w)
        local id=w:GetAddress()
        local ok,game=pcall(function() return w.OwningGameInstance end)
        local instance=ok and object(game) and game:GetAddress()
        for i=1,6 do
            if not object(o) or not o.GetAddress then return false end
            if o:GetAddress()==id or o:GetAddress()==instance then return true end
            local got,world=pcall(function() return o:GetWorld() end)
            if got and object(world) then return world:GetAddress()==id end
            if not o.GetOuter then return false end
            o=o:GetOuter()
        end
        return false
    end
    local function flowConfig(data,kind)
        local cfg=data.NPCFlowConfig
        if kind=="WeakObjectProperty" and cfg and not object(cfg) and cfg.Get then cfg=cfg:Get() end
        if object(cfg) and classLabel(cfg)=="NPCFlowConfig" and
           not cfg:GetFName():ToString():match("^Default__") then return cfg end
    end
    local function sameConfig(h)
        return object(h.cfg) and h.cfg:GetAddress()==h.id and classLabel(h.cfg)=="NPCFlowConfig"
    end
    local function restoreFlow()
        if not flow then return end
        local h=flow
        local ok=pcall(function()
            if not sameConfig(h) then return end
            -- Each value has its own ownership check. A game-side change
            -- to one must never prevent restoration of the other.
            local function undoField(key,previous)
                if previous~=nil and h.cfg[key]==1 then
                    h.cfg[key]=previous
                    assert(h.cfg[key]==previous,"pedestrian restore rejected "..key)
                    log("close-up restored "..key)
                end
            end
            local contactOk=pcall(undoField,"CollisionFadeRatio",h.ratio)
            undoField("CameraHideCheckRadius",h.saved)
            assert(contactOk)
        end)
        if ok then flow,nextFlow=nil,0;return end
        h.tries=(h.tries or 0)+1
        if h.tries>=3 then
            flow=nil
            closeUp.failed=true
            status(4)
            once("close-up pedestrian restore failed, restart before testing again")
        end
    end
    local function adjustContact(h)
        local cfg=h.cfg
        local prop=field(cfg:GetClass(),"CollisionFadeRatio")
        if prop~="FloatProperty" and prop~="DoubleProperty" then
            once("close-up CollisionFadeRatio unsupported "..tostring(prop));return
        end
        local old=cfg.CollisionFadeRatio
        if not finite(old) or old<0 or old>1 then
            once("close-up CollisionFadeRatio outside normalized range");return
        end
        if old==1 then once("close-up CollisionFadeRatio already 1");return end
        -- Trial: full opacity during a pedestrian/player overlap. No changes
        -- to collision itself, detour ranges, visibility budgets or despawn.
        h.ratio=old
        cfg.CollisionFadeRatio=1
        assert(cfg.CollisionFadeRatio==1,"pedestrian contact value rejected")
        log(("close-up CollisionFadeRatio %.4f -> 1"):format(old))
    end
    local function tryFlow(w,onFoot)
        -- Only this manager owned the live config in V6.16.3. Never scan
        -- the two unrelated weak manager references or cache a live world.
        local name="NPCFlowManager"
        if flowClass==false then return end
        if not object(flowClass) then
            flowClass=false
            local cls=FindObject("Class",name)
            if not object(cls) or cls:GetFName():ToString()~=name or not cls.ForEachProperty then
                once("close-up pedestrian class unavailable "..name);return
            end
            flowKind=field(cls,"NPCFlowConfig")
            once("close-up "..name.." NPCFlowConfig="..tostring(flowKind))
            if flowKind~="ObjectProperty" and flowKind~="WeakObjectProperty" and flowKind~="ObjectPtrProperty" then return end
            flowClass=cls
        end
        local data=object(FindFirstOf(name))
        if not data or classLabel(data)~=name or data:GetFName():ToString():match("^Default__") or
           not inWorld(data,w) then once("close-up "..name.." outside active world or unavailable");return end
        local cfg=flowConfig(data,flowKind)
        if not cfg then once("close-up pedestrian config unavailable on "..name);return end
        local prop=field(cfg:GetClass(),"CameraHideCheckRadius")
        if prop~="FloatProperty" and prop~="DoubleProperty" then
            once("close-up pedestrian camera field unsupported "..tostring(prop));return
        end
        local old=cfg.CameraHideCheckRadius
        if not finite(old) or old<=1 or old>1000 then
            once("close-up pedestrian radius outside expected range");return
        end
        flow={data=data,kind=flowKind,cfg=cfg,id=cfg:GetAddress(),world=w:GetAddress(),saved=old,onFoot=onFoot}
        cfg.CameraHideCheckRadius=1
        assert(cfg.CameraHideCheckRadius==1,"pedestrian camera radius rejected")
        log(("close-up %s CameraHideCheckRadius %.2f -> 1"):format(name,old))
        if onFoot and not contactConflict then
            local ok,err=pcall(adjustContact,flow)
            if not ok then
                contactConflict=true
                once("close-up contact control skipped "..tostring(err):sub(1,100))
                restoreFlow()
            end
        end
    end
    local function controlFlow(now,w,onFoot)
        if flow then
            local h=flow
            if not w or h.tries or h.onFoot~=onFoot or h.world~=w:GetAddress() or not sameConfig(h) or not object(h.data) then
                restoreFlow();return
            end
            local cfg=flowConfig(h.data,h.kind)
            if not cfg or cfg:GetAddress()~=h.id then restoreFlow();return end
            if h.ratio~=nil and cfg.CollisionFadeRatio~=1 then
                h.ratio,contactConflict=nil,true
                once("close-up pedestrian contact changed elsewhere, leaving it alone")
            end
            if cfg.CameraHideCheckRadius~=1 then
                flowConflict=true
                restoreFlow()
                once("close-up pedestrian radius changed elsewhere, leaving it alone")
            end
            return
        end
        if not w or flowConflict or now<nextFlow then return end
        if (closeUp.search or 0)>=4 then return end
        nextFlow=now+5
        tryFlow(w,onFoot)
        if not flow then once("close-up pedestrian config unavailable, using camera and meshes") end
    end
    local function collisionCounts()
        local module=system.CoreModule.CollisionModule
        local function count(name)
            local ok,n=pcall(function() return #module[name] end)
            return ok and tostring(n) or "?"
        end
        return count("ActorsNeedDitherBody").."/"..count("ActorsNeedDitherArm").."/"..count("ActorsNeedHide")
    end

    local function restore(keep)
        if not keep then
            closeUp.counts=nil
            restoreFlow()
            releaseCamera()
        end
        local count=0
        for id,entry in pairs(changed) do
            if not keep or not keep[id] then
                local ok,done=pcall(release,entry)
                if ok and done then
                    changed[id]=nil
                    count=count+1
                else
                    entry.tries=(entry.tries or 0)+1
                    if entry.tries>=3 then
                        changed[id]=nil
                        closeUp.failed=true
                        status(4)
                        once("close-up restore failed, restart before testing again")
                    end
                end
            end
        end
        closeUp.retry=not keep and (next(changed)~=nil or held~=nil or flow~=nil)
        if count>0 and not keep then log("close-up released meshes="..count) end
    end
    function closeUp.clear()
        restore()
        nearby,blockedMeshes={},{}
        closeUp.body=nil
        closeUp.actor,closeUp.first,closeUp.view,closeUp.summary=nil,nil,nil,nil
        refresh,report,cursor,batch=0,0,1,nil
    end
    local function distance(a,b)
        if not a or not b or not finite(a.X) or not finite(a.Y) or not finite(a.Z) or
           not finite(b.X) or not finite(b.Y) or not finite(b.Z) then return math.huge end
        return (a.X-b.X)^2+(a.Y-b.Y)^2+(a.Z-b.Z)^2
    end
    -- Distance to the finite camera arm. Many pedestrian origins are at
    -- ground level, so allow vertical room for the actor's upper body.
    local function onArm(p,eye,focus)
        if not focus then return false end
        local n=distance(eye,focus)
        if n<1 or n>1000^2 or distance(eye,p)>1100^2 then return false end
        local x,y,z=focus.X-eye.X,focus.Y-eye.Y,focus.Z-eye.Z
        local a,b,c=p.X-eye.X,p.Y-eye.Y,p.Z-eye.Z
        local t=(a*x+b*y+c*z)/n
        return t>=0 and t<=1 and (a-t*x)^2+(b-t*y)^2<=85^2 and math.abs(c-t*z)<=145
    end
    -- One named class per search. Process large returns in slices on
    -- subsequent ticks and keep using the previous candidates meanwhile.
    local function query(pawn,name)
        local cls=classes[name]
        if cls==false then return end
        if not valid(cls) then
            classes[name]=false
            cls=FindObject("Class",name)
            if not valid(cls) or cls:GetFName():ToString()~=name then
                once("close-up NPC class unavailable "..name);return
            end
            classes[name]=cls
        end
        local gs=StaticFindObject("/Script/Engine.Default__GameplayStatics")
        if not valid(gs) then once("close-up NPC query unavailable");return end
        local list={}
        closeUp.search=0
        gs:GetAllActorsOfClass(pawn,cls,list)
        if #list>512 then once("close-up NPC population limit "..name);return end
        if not reported[name] then
            reported[name]=true
            log("close-up NPC class="..name.." first count="..#list)
        end
        -- A parameter wrapper can borrow storage from this call. Only
        -- carry resolved actor handles into a later batch, rechecking each.
        for i=1,#list do list[i]=value(list[i]) or false end
        return cls,list
    end
    local function candidate(b,a)
        if not valid(a) or a.bHidden~=false then return end
        local id=a:GetAddress()
        if id==pawnId or b.ids[id] or not a:IsA(b.cls) then return end
        local p=a:K2_GetActorLocation()
        local d=distance(b.eye,p)
        if d<=1600^2 then
            b.ids[id]=true
            b.found[#b.found+1]={actor=a,cls=b.cls,name=b.name,id=id,
                d=b.contact and distance(b.contact,p)<=110^2 and d-2*1600^2 or
                  onArm(p,b.eye,b.focus) and d-1600^2 or d}
        end
    end
    local function slice()
        local b=batch
        local last=math.min(b.at+23,#b.list)
        for i=b.at,last do
            local ok=pcall(candidate,b,b.list[i])
            if not ok then once("close-up skipped unreadable NPC in "..b.name) end
        end
        b.at=last+1
        if last<#b.list then return end
        batch=nil
        for _,old in ipairs(nearby) do
            if old.name~=b.name and not b.ids[old.id] then b.found[#b.found+1]=old end
        end
        table.sort(b.found,function(a,c)return a.d<c.d end)
        while #b.found>24 do b.found[#b.found]=nil end
        nearby=b.found
    end
    local function gather(pawn,eye,focus,contact,now)
        if batch then slice();return end
        local name=sources[cursor]
        cursor=cursor%#sources+1
        local begin=os.clock()
        local ok,cls,list=pcall(query,pawn,name)
        local elapsed=(os.clock()-begin)*1000
        if closeUp.search then closeUp.search=elapsed end
        if elapsed>=4 then closeUp.slowSource=name end
        -- Keep approximately the old per-class cadence with three sources.
        refresh=now+(elapsed>=4 and 1.25 or 0.40)
        if elapsed>=4 then once(("close-up slow NPC lookup %s %.1f ms"):format(name,elapsed)) end
        if not ok then once("close-up NPC query failed "..name.." "..tostring(cls):sub(1,100)) end
        local function point(p) if p then return {X=p.X,Y=p.Y,Z=p.Z} end end
        batch={name=name,cls=cls,list=list or {},at=1,eye=point(eye),focus=point(focus),contact=point(contact),ids={},found={}}
        slice()
    end
    local function eligible(a,world)
        if not valid(a) or a.bHidden~=false or a:GetAddress()==pawnId then return end
        local w=a:GetWorld()
        if not valid(w) or w:GetAddress()~=world then return end
        if a:IsA(engineType("Pawn")) and a:IsPlayerControlled()~=false then return end
        return true
    end
    local function nearbyNpc(item,eye,focus,contact,world)
        local a=item.actor
        if not valid(a) or a:GetAddress()~=item.id or not valid(item.cls) or not a:IsA(item.cls) then return end
        local p=a:K2_GetActorLocation()
        local between=onArm(p,eye,focus)
        -- Continue to cover the pedestrian as they cross the player and
        -- leave the finite arm, even if the camera is zoomed far out.
        local overlap=contact and distance(contact,p)<=110^2
        if not overlap and not between and distance(eye,p)>320^2 then return end
        if eligible(a,world) then return overlap and 1 or between and 2 or 3,between end
    end
    local function collect(actor,kind,keep,stats)
        local id=actor:GetAddress()
        local parts=actor:K2_GetComponentsByClass(meshClass)
        if type(parts)~="table" or #parts>96 then return end
        for _,item in pairs(parts) do
            local mesh=value(item)
            if ownerOf(mesh)==id and mesh.bVisible~=false and mesh.bHiddenInGame==false and mesh.bOwnerNoSee==false and
               (kind~="body" or (not first.changed[mesh:GetAddress()] and bodyPart(mesh))) and
               (mesh:IsA(engineType("SkinnedMeshComponent")) or
                (mesh:IsA(engineType("StaticMeshComponent")) and
                 not mesh:IsA(engineType("InstancedStaticMeshComponent")))) then
                local key=mesh:GetAddress()
                local old=mesh.DitherByCameraOption
                local entry=changed[key]
                if entry and (entry.owner~=id or old~=entry.applied) then
                    changed[key]=nil
                    blockedMeshes[key]=true
                    once("close-up mesh changed elsewhere, leaving it alone")
                end
                if not blockedMeshes[key] and (old==enum.FollowMesh or old==enum.ForceOn or old==enum.ForceOff) then
                    if old~=enum.ForceOff and not mesh.SetDitherByCameraOption then
                        blockedMeshes[key]=true
                        once("close-up setter missing on "..classLabel(mesh))
                    elseif old~=enum.ForceOff then
                        -- Record ownership before the call in case the setter throws.
                        changed[key]={mesh=mesh,owner=id,id=key,previous=old,applied=enum.ForceOff}
                        mesh:SetDitherByCameraOption(enum.ForceOff)
                        if mesh.DitherByCameraOption~=enum.ForceOff then
                            blockedMeshes[key]=true
                            once("close-up setter rejected on "..classLabel(mesh))
                        end
                    end
                    if not blockedMeshes[key] then
                        stats[kind]=stats[kind]+1
                        if changed[key] then keep[key]=true;stats.owned=stats.owned+1 end
                    end
                end
            end
        end
    end
    -- An optional actor may despawn or reject a call. Restore any partial
    -- changes through the normal owner checks without disabling Body.
    local function collectOptional(a,kind,keep,stats)
        local ok,err=pcall(collect,a,kind,keep,stats)
        if not ok then once("close-up "..kind.." skipped "..tostring(err):sub(1,100)) end
    end
    local function actorWorld(actor)
        local world=actor:GetWorld()
        if valid(world) then return world:GetAddress() end
    end
    -- A mounted controller owns the mount. Only consider a separate rider
    -- if it was our own last on-foot pawn and is still attached to this mount.
    local function attachedRider(pawn,eye)
        local a=closeUp.foot
        if not valid(a) or a:GetAddress()==pawnId or a.bHidden~=false or
           distance(eye,a:K2_GetActorLocation())>450^2 then return end
        local parent=a:GetAttachParentActor()
        if not valid(parent) or parent:GetAddress()~=pawnId then return end
        local controller=a:GetController()
        if valid(controller) and controller:GetAddress()~=pc:GetAddress() then return end
        local world=actorWorld(pawn)
        if world and actorWorld(a)==world then return a end
    end
    local function update(now,pawn,manager)
        if not enum and now>=(closeUp.nextEnum or 0) then
            closeUp.nextEnum=now+3
            enum=resolve()
        end
        if not valid(meshClass) then meshClass=StaticFindObject("/Script/Engine.MeshComponent") end
        local useMeshes=enum and valid(meshClass)
        if not useMeshes then once("close-up camera enum or mesh class missing") end
        local eye=manager:GetCameraLocation()
        local keep,stats={},{owned=0,player=0,rider=0,npc=0,body=0}
        -- First person already decides which player meshes are hidden. The
        -- local pawn covers the controlled character or the current mount.
        local pos=pawn:K2_GetActorLocation()
        local inRange=distance(eye,pos)<=450^2
        local third=not first.owner and not first.pending and target~=1
        local focus=third and distance(eye,pos)<=1000^2 and pos or nil
        local onFoot=profile=="foot" and not riding and not first.rider
        local contact=onFoot and (focus or (first.owner==pawnId and target==1 and inRange and pos)) or nil
        local localNear=not first.owner and inRange
        if useMeshes and localNear and pawn.bHidden~=true then collect(pawn,"player",keep,stats) end
        local bodyNear=closeUp.body and inRange and pawn.bHidden~=true
        if useMeshes and bodyNear then collect(pawn,"body",keep,stats) end
        if useMeshes and riding and localNear then
            local ok,rider=pcall(attachedRider,pawn,eye)
            if ok and rider then collect(rider,"rider",keep,stats) end
        end
        if now>=refresh or batch then gather(pawn,eye,focus,contact,now) end
        local actors,walking,between,touching=0,0,0,0
        local okWorld,w=pcall(function() return pawn:GetWorld() end)
        if not okWorld or not object(w) then
            w=nil
            once("close-up NPC world unavailable")
        else
            local world=w:GetAddress()
            local selected={}
            for _,item in ipairs(nearby) do
                local ok,rank,crossing=pcall(nearbyNpc,item,eye,focus,contact,world)
                if ok and rank then
                    selected[#selected+1]={item=item,rank=rank,crossing=crossing}
                elseif not ok then once("close-up NPC check skipped "..tostring(rank):sub(1,120)) end
            end
            -- A walker can step in front of the player between class queries.
            -- Recheck and prioritize crossings on every visibility update.
            for rank=1,3 do
                for _,hit in ipairs(selected) do
                    if actors>=8 then break end
                    if rank==hit.rank then
                        local item=hit.item
                        actors=actors+1
                        if item.name=="HumanFlowActor" then walking=walking+1 end
                        if rank==1 then touching=touching+1 end
                        if hit.crossing then between=between+1 end
                        if useMeshes then collectOptional(item.actor,"npc",keep,stats) end
                    end
                end
            end
        end
        restore(keep)
        -- Keep the third-person camera request steady even at 800. The
        -- engine can empty its dither lists as soon as the request succeeds.
        -- In first person only a cleared, visible Body can opt in.
        local close=focus~=nil or localNear or bodyNear or actors>0
        local wantsCamera=(focus~=nil or bodyNear) and not closeUp.failed and valid(system)
        if wantsCamera and classLabel(system)~="SPCameraGameSystem" then
            once("close-up unexpected camera system "..classLabel(system))
            wantsCamera=false
        end
        controlCamera(wantsCamera)
        -- In first person, only the NPC-specific controls follow the player.
        -- Hidden, Body clearance and the mounted view retain their own rules.
        local footView=onFoot and contact and first.owner==pawnId and target==1 and
            not cameraFailed and not closeUp.failed and valid(system) and classLabel(system)=="SPCameraGameSystem"
        local useFlow=footView or (focus and held and not held.tries and wantsCamera)
        local begin=os.clock()
        local ok,err=pcall(controlFlow,now,useFlow and w or nil,onFoot)
        closeUp.flowCost=(os.clock()-begin)*1000
        if not ok then
            flowConflict=true
            restoreFlow()
            once("close-up pedestrian control skipped "..tostring(err):sub(1,120))
        end
        local summary=("mode=%s first=%s local=%d rider=%d nearby=%d npcMeshes=%d ours=%d camera=%d body=%d"):format(
            profile,tostring(first.owner~=nil),stats.player,stats.rider,actors,stats.npc,stats.owned,
            held and 1 or 0,stats.body)
        summary=summary..(" walkers=%d between=%d contactNear=%d flow=%d contactOverride=%d"):format(
            walking,between,touching,flow and 1 or 0,flow and flow.ratio~=nil and 1 or 0)
        if now>=report and close then
            local ok,counts=pcall(collisionCounts)
            if ok and counts~=closeUp.counts then
                log("close-up collision body/arm/hide="..counts)
                closeUp.counts=counts
            end
        end
        if now>=report then
            if summary~=closeUp.summary then
                log("close-up "..summary)
                closeUp.summary=summary
            end
            report=now+0.65
        end
        if closeUp.failed then status(4)
        elseif close and (((third or bodyNear) and not held) or
               (not third and not bodyNear and stats.npc==0)) then status(2)
        else status(1) end
    end
    function closeUp.frame(now)
        local function pause()
            if closeUp.actor or next(changed) or held or flow then closeUp.clear() end
            closeUp.after=0
        end
        if held and (not valid(system) or system:GetAddress()~=held.id) then pause();return end
        if not late.bridge and closeUp.on==1 then status(2) end
        if closeUp.failed or closeUp.on~=1 or enabled~=1 or not late.bridge or not ready or stopped or active~=1 or
           (profile~="foot" and profile~="mount") or first.pending or battle.aim or battle.pending or
           battle.state~=0 or late.exit or not valid(pc) or pc.bCinematicMode==true or
           (pc.bShowMouseCursor==true and not open) then pause();return end
        local pawn,manager,view=pc.Pawn,pc.PlayerCameraManager,pc:GetViewTarget()
        if not valid(pawn) or pawn:GetAddress()~=pawnId or not valid(manager) or not valid(view) or
           not pc:IsLocalController() or not pawn:IsLocallyControlled() then pause();return end
        local v=view:GetAddress()
        if closeUp.actor~=pawnId or closeUp.view~=v or closeUp.first~=first.owner or
           closeUp.manager~=manager:GetAddress() or closeUp.profile~=profile then
            pause()
            if classLabel(manager)~="SPPlayerCameraManager" or
               (v~=pawnId and classLabel(view)~="SPCameraManagerProxyActor") then return end
            closeUp.actor,closeUp.view,closeUp.first=pawnId,v,first.owner
            closeUp.manager,closeUp.profile=manager:GetAddress(),profile
        end
        if profile=="foot" then closeUp.foot=pawn end
        if closeUp.retry then restore();return end
        local body=profile=="foot" and not riding and not first.rider and allowFirst==2 and
            first.owner==pawnId and target==1 and first.downView==true and (first.shown or 0)>0
        if closeUp.body~=body then
            -- Do not wait for the next 160 ms poll when Body appears or hides.
            closeUp.body=body
            closeUp.after,report=0,0
        end
        if now<closeUp.after then
            if batch then slice() end
            return
        end
        closeUp.after=now+0.16
        -- Query the existing companion read-only to avoid competing with an
        -- external ASI. No manager distance changes are requested.
        local result=late.bridge(closeUp.manager,0)
        if result=="external" or result=="disabled" or result=="conflict" or
           (result~="ready" and not tostring(result):match("^unavailable")) then
            restore()
            status(result=="external" and 3 or 4)
            once("close-up paused "..tostring(result))
            closeUp.after=now+2;refresh,nearby,batch=0,{},nil;return
        end
        update(now,pawn,manager)
    end
end
-- The native pass checks both endpoints against this tick's swept volume.
-- 1/2 = 60/120 units. For an exit, 3/4 cover the full transition instead.
-- For flight, 3 is a 36-unit sweep. Every radius reserves 12 units.
local function sweepCamera(pawn,manager,extra,exit,p)
    if not valid(late.trace) then
        late.trace=StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
    end
    if not valid(late.trace) then return nil end
    local eye=manager:GetCameraLocation()
    local rot=manager:GetCameraRotation()
    if not finite(rot.Pitch) or not finite(rot.Yaw) or
       not finite(eye.X) or not finite(eye.Y) or not finite(eye.Z) then return nil end
    local a,b=math.rad(rot.Pitch),math.rad(rot.Yaw)
    local ca,sa,cb,sb=math.cos(a),math.sin(a),math.cos(b),math.sin(b)
    local function point(distance,rise)
        local horizontal=distance*ca+rise*sa
        return {X=eye.X-horizontal*cb,Y=eye.Y-horizontal*sb,Z=eye.Z-distance*sa+rise*ca}
    end
    -- TraceTypeQuery2, no debug drawing, local pawn as self. A missing
    -- trace or unknown result never grants permission to extend the arm.
    local color={R=0,G=0,B=0,A=0}
    local function trace(start,dest,radius)
        local hit=late.trace:SphereTraceSingle(pawn,start,dest,radius,1,false,{},0,{},true,color,color,0)
        if type(hit)~="boolean" then error("unknown camera sweep result") end
        return not hit
    end
    if exit then
        if not exit.depth then
            local back=(p.X-eye.X)*cb+(p.Y-eye.Y)*sb
            exit.depth=back*ca+(p.Z-eye.Z)*sa
            exit.height=(p.Z-eye.Z)*ca-back*sa
        end
        -- Check the entire expected path even on the first frame, when
        -- the pre-tick arm can still be 183 but the next view is at 320.
        local anchor=point(exit.anchor-exit.held,exit.lift)
        local finish=point(exit.target-exit.held,exit.lift-exit.drop)
        if math.abs(exit.from-exit.target)>=280 and trace(finish,anchor,120) then return 4 end
        if trace(finish,anchor,60) then return 3 end
        return trace(eye,anchor,60) and 1 or 0
    end
    local dest=point(extra,0)
    if extra>=280 and trace(eye,dest,120) then return 2,extra end
    if trace(eye,dest,60) then return 1,extra end
    -- A lamp beside the camera can block the large sphere without
    -- blocking the view. If the center is blocked too, find a clear prefix.
    if trace(eye,dest,36) then return 3,extra end
    local lo,hi=0,extra
    for _=1,3 do
        local mid=(lo+hi)/2
        if trace(eye,point(mid,0),60) then lo=mid else hi=mid end
    end
    return lo>=2 and 1 or 0,lo
end
-- Rotate only during the pause after a party switch. A clean moving
-- follow shot has both lateral camera lag and pawn motion. A stationary
-- shoulder return must persist longer than the brief gaps between cuts.
-- Do not restore combat presets or accept wheel input on this path.
local function switchRecovery(now,prev,pawn,manager,p,route,bone)
    local s,len=bone.SocketOffset,bone.SpringArmLength
    if not finite(len) or not finite(s.X) or not finite(s.Y) or not finite(s.Z) or math.abs(s.X)>1 then return end
    if prev and not prev.shoulder and math.abs(prev.length-len)>45 then prev=nil end
    local normal=math.abs(s.Y)<=1 and math.abs(s.Z-40)<=1 and
        (math.abs(len-420)<=6 or math.abs(len-battle.zoom)<=5)
    local shoulderShot=math.abs(s.Y-70)<=1.5 and math.abs(s.Z+30)<=1.5
    if not normal and not returningShoulder(len,s.Y,s.Z,prev) then return end
    if shoulderShot and prev and not prev.shoulder then prev=nil end
    local eye=manager:GetCameraLocation()
    local range=math.sqrt((p.X-eye.X)^2+(p.Y-eye.Y)^2+(p.Z-eye.Z)^2)
    if not finite(range) or range<len*0.9 or range>len*1.12 then return end
    if not (prev and (prev.shoulder or prev.started)) and not shoulderShot then
        local lag=bone.RelLocationLagOffset
        local v=pawn:GetVelocity()
        if not lag or not finite(lag.Y) or math.abs(lag.Y)<3 or math.abs(lag.Y)>35 or
           not finite(v.X) or not finite(v.Y) or v.X*v.X+v.Y*v.Y<60*60 then return end
    end
    local r=prev or {id=route.id,manager=route.manager,pawn=pawnId,since=now,shoulder=shoulderShot}
    r.last,r.length=now,len
    local start=r.since+(r.shoulder and 0.5 or 0.14)
    if now>start and not r.started then
        r.started=start
        if r.shoulder then battle.shoulderUsed=true end
        log(("combat switch centering %s arm=%.1f selected=%d"):format(r.shoulder and "shoulder" or "moving",len,battle.zoom))
    end
    return r
end
-- Start only from a freshly centered combat view on this exact character.
-- The 17:47 exits lowered Z from 40 to -15/-20. One moved the arm from
-- 180 to 320, the other kept 800 and widened the lens from 80 to 90.
-- Follow the game's transition without changing either profile or carrying
-- world positions across frames. Never wind back an already completed cut.
local function exitView(now,e)
    if not e then return end
    if e.pawn~=pawnId or now<e.last or now-e.last>0.1 then return nil,"owner or timing changed" end
    if riding or profile~="foot" or first.resume or battle.swap or battle.aim or battle.pending or
       battle.enabled~=1 or battle.zoom~=e.from or target~=e.target or lateral(target)~=0 then
        return nil,"profile or action changed"
    end
    local bone=system.CoreModule.OriginCameraBoneInfo
    local s,len=bone.SocketOffset,bone.SpringArmLength
    local manager=pc.PlayerCameraManager
    if not valid(manager) or not finite(len) or not finite(s.X) or math.abs(s.X)>1 or
       not finite(s.Y) or math.abs(s.Y)>2 or not finite(s.Z) or s.Z< -55 or s.Z>41 then
        return nil,"camera offset changed"
    end
    if not e.started and math.abs(s.Z-e.restZ)<0.05 and math.abs(len-e.from)<2 then return end
    local lens=manager:GetFOVAngle()
    if not finite(lens) or lens<79.5 or lens>90.5 then return nil,"lens changed" end
    local gap=target-e.from
    local rise=math.max(0,e.restZ-s.Z)
    local progress=gap==0 and (lens-80)/10 or (len-e.from)/gap
    -- Bound progress, not the sampled arm used by the collision sweep.
    -- A small overshoot during an established pullback can settle back
    -- onto the target without looking like a second change of direction.
    if e.started and gap>0 and progress>1 and len<=target+32 and rise>=15 and
       lens>=e.lens-0.5 and math.abs(s.Y)<=1 then
        if not e.overrun then
            log(("combat exit settling arm=%.1f target=%d z=%.1f fov=%.1f"):format(len,target,s.Z,lens))
            e.overrun=true
        end
        progress=1
    elseif progress< -0.05 or progress>1.05 or (gap==0 and math.abs(len-target)>5) then
        if e.started then
            return nil,("outside zoom range arm=%.1f target=%d z=%.1f fov=%.1f"):format(len,target,s.Z,lens)
        end
        return
    end
    if not e.started then
        -- Require two independent signals. A combat action can change the
        -- socket OR the lens without actually returning to exploration.
        if rise<1 or progress<0.015 or (e.restZ<39 and lens<80.05) then
            -- Keep the recent reference through tiny steps at high FPS.
            -- Do not refresh its timestamp until combat is stable again.
            if rise<7 and progress<0.12 and s.Z<=e.restZ+1 and lens<=81 then late.exit=e end
            return
        end
        if rise>30 or progress>0.55 then
            log(("combat exit already advanced arm=%.1f z=%.1f fov=%.1f"):format(len,s.Z,lens))
            return
        end
        -- The first fraction of the game's motion is already on screen.
        -- Ease only the remaining distance, height and lens change.
        e.started,e.anchor,e.baseRise,e.lens=now,len,rise,lens
        -- The exploration socket settles at -20. A short pullback can
        -- still be moving at 0.405s, so allow it to settle before release.
        e.drop=s.Z+20
        e.duration=gap>0 and 0.50 or 0.42
    elseif rise+1<e.rise or progress+0.03<e.progress then return nil,"motion reversed" end
    local t=math.min(1,(now-e.started)/e.duration)
    if t>=1 then return nil,"complete" end
    e.weight=(1-t)*(1-t)*(1+2*t)
    if e.weight<0.0000005 then return nil,"complete" end
    e.last,e.held,e.rise,e.progress=now,len,rise,progress
    e.lift=math.max(0,rise-e.baseRise)
    return e
end
local function submitView(now)
    local prev=battle.recovery
    local exit,trail=late.exit,late.trail
    battle.recovery,late.exit,late.trail=nil,nil,nil
    if not late.bridge or not ready or stopped or active~=1 or first.owner or first.pending or
       not valid(pc) or not valid(system) or not valid(proxy) or blocked() then return end
    local mode,route,held,zoom
    local leaving,reason=exitView(now,exit)
    if exit and exit.started and not leaving then
        log(("combat exit %s after %.3fs"):format(reason or "released to game",now-exit.started))
    end
    if leaving then
        mode,route,held,zoom=4,leaving.route,leaving.held,target
    elseif flight.confirmed and flight.active and riding and profile=="mount" and
       flight.owner==pawnId and late.arm and math.abs(late.arm-target)>=2 then
        mode,route,held,zoom=1,flight.route,late.arm,target
    elseif battle.swap and battle.state==2 and battle.enabled==1 and profile=="foot" and not riding and battle.route then
        mode,route,zoom=3,battle.route,battle.zoom
    elseif battleTarget()>0 and battle.route and not battle.pending and not battle.swap and not battle.compressed then
        local bone=system.CoreModule.OriginCameraBoneInfo
        local socket=bone.SocketOffset
        if not finite(socket.Y) or not finite(socket.Z) or math.abs(socket.Y)>3 or socket.Z<34 or socket.Z>46 or
           not finite(bone.SpringArmLength) then return end
        mode,route,held,zoom=2,battle.route,bone.SpringArmLength,battle.zoom
    else return end
    if not route or route.mode~="proxy" then return end
    local pawn,view,manager=pc.Pawn,pc:GetViewTarget(),pc.PlayerCameraManager
    if not valid(pawn) or pawn:GetAddress()~=pawnId or not pc:IsLocalController() or not pawn:IsLocallyControlled() or
       not valid(view) or view:GetAddress()~=route.id or not valid(manager) or manager:GetAddress()~=route.manager then return end
    local fov=manager:GetFOVAngle()
    if not finite(fov) or (mode==1 and (fov<=95 or fov>116)) or
       ((mode==2 or mode==3) and math.abs(fov-80)>(mode==3 and 0.5 or 1)) then return end
    local p=pawn:K2_GetActorLocation()
    if not finite(p.X) or not finite(p.Y) or not finite(p.Z) then return end
    local clearance,weight,extension=1,1,0
    if mode==2 or mode==3 then
        -- Share just the easing clock across the switch -> combat boundary.
        -- The native pass always computes yaw from this frame's stock view.
        if prev and (prev.id~=route.id or prev.manager~=route.manager or prev.pawn~=pawnId or
           now<prev.last or now-prev.last>0.1) then prev=nil end
        local r
        if mode==3 then
            local bone=system.CoreModule.OriginCameraBoneInfo
            r=switchRecovery(now,prev,pawn,manager,p,route,bone)
            held=bone.SpringArmLength
        elseif math.abs(held-zoom)>5 then
            -- The selected arm may arrive one tick after the preset change.
            -- Do not issue a request or extend the previous clock's lifetime.
            if prev and prev.started then battle.recovery=prev end
            return
        else
            r=prev or {id=route.id,manager=route.manager,pawn=pawnId}
            r.last,r.length,r.started=now,held,r.started or now
            r.shoulder=nil
        end
        battle.recovery=r
        if not r or not r.started then return end
        local t=math.min(1,(now-r.started)/0.2)
        weight=t*t*(3-2*t)
        if weight<0.005 then return end
        if mode==2 and weight>=0.95 and target>=180 and lateral(target)==0 and not first.resume then
            local s=system.CoreModule.OriginCameraBoneInfo.SocketOffset
            -- After aim at 18:55:11 the centered 180 view held at 179.2 /
            -- Z 36.2. Only accept this lower baseline after zoom confirmation.
            -- Measure departure from the settled height, never from aim.
            local lower=battle.state==4 and target>zoom and s.Z>=34 and s.Z<39 and
                math.abs(fov-80)<=0.05 and math.abs(held-zoom)<=1
            if finite(s.X) and math.abs(s.X)<=1 and math.abs(s.Y)<=1 and (math.abs(s.Z-40)<=1 or lower) and
               math.abs(fov-80)<=0.5 and math.abs(held-zoom)<=2 then
                local e=exit and not exit.started and exit or {}
                e.pawn,e.route,e.last,e.from,e.target,e.started=pawnId,route,now,zoom,target,nil
                e.restZ=lower and s.Z or 40
                late.exit=e
            end
        end
    end
    if leaving then
        weight=leaving.weight
        local ok,result=pcall(sweepCamera,pawn,manager,0,leaving,p)
        if not ok or not result or result==0 then
            log("combat exit blocked or sweep unavailable")
            return
        end
        clearance=result
        if leaving.started==now then
            log(("combat exit easing from=%d to=%d arm=%.1f z=%.1f fov=%.1f restZ=%.1f duration=%.2f"):format(
                leaving.from,target,held,leaving.restZ-leaving.rise,fov,leaving.restZ,leaving.duration))
        end
        late.exit=leaving
    elseif mode==1 and zoom>held then
        -- Restore only the distance lost to an obstacle. Steering, a new
        -- wheel choice or a new rider never inherits an old world position.
        local extra=zoom-held
        if trail and trail.owner==pawnId and trail.view==route.id and trail.manager==route.manager and
           trail.zoom==zoom and now>trail.last and now-trail.last<=0.1 then
            extra=math.min(extra,math.max(0,trail.cap-held)+3000*(now-trail.last))
        end
        local ok,result,checked=true,0,0
        if extra>=2 then ok,result,checked=pcall(sweepCamera,pawn,manager,extra) end
        if not ok or result==nil then once("viewport sweep unavailable, retaining flight camera on extension") end
        clearance=ok and result or 0
        extension=clearance>0 and checked or 0
        if held+extension<zoom-0.01 then
            late.trail={owner=pawnId,view=route.id,manager=route.manager,zoom=zoom,last=now,cap=held+extension}
        end
    end
    local function units(n) return math.floor(n*100+0.5) end
    -- One percent of 180 -> 320 was 1.4 units. Preserve sub-frame
    -- progress for exits only. Other requests still use hundredths.
    local encoded=leaving and math.floor(weight*1000000+0.5) or units(weight)
    local function send(...)
        return late.bridge(mode,pc:GetAddress(),route.manager,pawnId,route.id,units(p.X),units(p.Y),
            units(p.Z),units(held),units(zoom),clearance,encoded,...)
    end
    local report
    if leaving then
        report=send(units(leaving.anchor),units(leaving.lift),units(leaving.lens),units(leaving.depth),
            units(leaving.height),units(leaving.drop))
    elseif mode==1 then report=send(units(extension))
    else report=send() end
    if not report or report=="disabled" then
        late.bridge,late.exit=nil,nil
        once("viewport disabled, retaining profile zoom")
        return
    end
    -- A report describes the previous submission. The normal view log
    -- remains an independent sample of the unadjusted game camera.
    local fresh=late.last and now-late.last<0.2 and late.mode==mode and late.owner==pawnId
    late.last,late.mode,late.owner=now,mode,pawnId
    if not fresh and report:find(" arm=",1,true) then late.next=0;return end
    local result=report:match("^(.-) arm=") or report
    if fresh and mode==4 and result:match("^exit ") and result~="exit adjusted" then
        late.exit=nil
    end
    if now>=late.next or (late.result~=result and now>=late.next-1.1) or
       (fresh and mode==4 and result~=late.result) then
        log("viewport "..report)
        late.next,late.result=now+(mode==4 and 0.06 or 1.5),result
    end
end
-- Sprint can snapshot the distance at takeoff even after all nine flight
-- presets change. Reconcile only the local airborne camera's current input.
-- Track the raw arm before aligning it. Never drive the wheel from a measured range.
local function alignFlight(pawn,now)
    local route=flight.route
    if not route or not riding or not flight.active or profile~="mount" or
       flight.owner~=pawnId or first.owner or target<200 or target>ride.maximum or
       pc.bCinematicMode==true or not valid(system) or not valid(proxy) then flight.stall=nil;return end
    local view,manager=pc:GetViewTarget(),pc.PlayerCameraManager
    if not valid(view) or view:GetAddress()~=route.id or not valid(manager) or
       manager:GetAddress()~=route.manager or not pawn:IsLocallyControlled() or not pc:IsLocalController() then
        flight.route=nil;return
    end
    local bone=system.CoreModule.OriginCameraBoneInfo
    local socket=bone.SocketOffset
    local fov,length=manager:GetFOVAngle(),bone.SpringArmLength
    if not finite(fov) or not finite(length) or not finite(socket.X) or
       not finite(socket.Y) or not finite(socket.Z) or math.abs(socket.Y)>300 or
       math.abs(socket.X)>2 or length<180 or length>850 then flight.stall=nil;return end
    -- Normal (95,45), boost (115,20) and blends between them.
    if fov<94 or fov>116 or socket.Z<17 or socket.Z>48 then flight.stall=nil;return end
    flight.confirmed=not blocked()
    local side=lateral(target)
    local mode=fov>=113 and "fast" or fov<=97 and "normal" or "blend"
    if mode~="fast" then flight.lastPreset=nil end
    flight.boosting=mode=="fast" and flight.confirmed
    local oldY=socket.Y
    -- On entry and braking, Z moves from 45 to 20 as FOV goes from 95 to
    -- 115. A 114 degree cutoff left up to 571 units of correction behind.
    -- Require the pair, excluding ordinary flight, takeoff and landing.
    local expectedZ=45-1.25*(fov-95)
    if flight.confirmed and fov>95 and math.abs(socket.Z-expectedZ)<=1.5 and
       length>=199 and length<=801 then late.arm=length end
    if mode=="fast" then
        local ok=pcall(boostTarget,system.CoreModule,bone,length,fov,now)
        if not ok then
            flight.stall=nil
            flight.field=false
            once("flight boost target check unavailable, keeping profile correction")
        end
    else flight.stall=nil end
    local verified=alignBone(bone,target,side)
    if not verified then once("flight input readback unavailable") end
    if mode~=flight.lastMode or target~=flight.lastZoom or side~=flight.lastSide then
        flight.lastMode,flight.lastZoom,flight.lastSide=mode,target,side
        flight.checkAt,flight.result=now+0.35,nil
        log(("flight input %s arm=%.1f side=%.1f selected=%d lateral=%d readback=%s"):format(
            mode,length,oldY,target,side,tostring(verified)))
    elseif mode=="fast" and now>=flight.checkAt then
        -- Use values read BEFORE the correction on a later frame. A good
        -- immediate readback alone missed the frozen 200 and 520 arms.
        local state=math.abs(length-target)<=5 and math.abs(oldY-side)<=3 and "matched" or "mismatch"
        if state~=flight.result then
            flight.result=state
            log(("flight boost %s arm=%.1f selected=%d side=%.1f lateral=%d fov=%.1f"):format(
                state,length,target,oldY,side,fov))
        end
        flight.checkAt=now+0.35
    end
end
-- Approximate the mount's 42-unit forward pivot bias only while looking
-- behind it. The socket rotates with pitch, even when the arm is at 1.
-- Limit updates to changes in aim and reuse the normal camera scan.
local function aimRider(pawn,now)
    if not first.rider or now<first.aimAt then return end
    first.aimAt=now+0.08
    local aim=pc.PlayerCameraManager:GetCameraRotation()
    if not finite(aim.Pitch) or not finite(aim.Yaw) then return end
    local pitch=(aim.Pitch+180)%360-180
    if math.abs(pitch)>91 then return end
    local down=math.max(-89,math.min(89,math.floor(0.5-pitch)))
    local rear=0
    local ok,heading=pcall(function() return pawn:K2_GetActorRotation().Yaw end)
    if ok and finite(heading) then
        rear=math.max(0,math.floor(0.5-44*math.cos(math.rad(aim.Yaw-heading))))
    else
        once("mount heading unavailable, pitch correction only")
    end
    if math.abs(down-first.down)>=2 or math.abs(rear-first.rear)>=2 or
       (rear==0 and first.rear~=0) or (down==0 and first.down~=0) then
        first.down,first.rear=down,rear
        nextScan=0
    end
end
-- During a stationary mount transition Global can hold its ordinary close
-- shot at 200 for over a second. Only defer fallback for this exact view.
-- A failed clearance check after the rider view appears is never deferred.
local function closeMountStop(manager,actual,range)
    if first.riderSeen or not actual or math.abs(actual-200)>4 or range<145 or range>325 then return false end
    local ok,match=pcall(function()
        local p=system.CoreModule.OriginCameraBoneInfo.SocketOffset
        return math.abs(manager:GetFOVAngle()-65)<2 and math.abs(p.X)<2 and
            math.abs(p.Y)<3 and math.abs(p.Z+25)<2
    end)
    return ok and match
end
local function sample(pawn,now)
    local manager=pc.PlayerCameraManager
    if not valid(manager) then
        if first.rider then leaveFirst(now,"missing camera") end
        return
    end
    if riding then watchFlight(now,manager) end
    local v=pawn:GetVelocity()
    local speed=math.sqrt(v.X*v.X+v.Y*v.Y)
    local pos=pawn:K2_GetActorLocation()
    local eye=manager:GetCameraLocation()
    local rot=manager:GetCameraRotation()
    local dx,dy,dz=pos.X-eye.X,pos.Y-eye.Y,pos.Z-eye.Z
    local range=math.sqrt(dx*dx+dy*dy+dz*dz)
    local yaw=math.rad(rot.Yaw)
    local side=dy*math.cos(yaw)-dx*math.sin(yaw)
    if not finite(range) or not finite(side) or not finite(speed) then
        if first.rider then leaveFirst(now,"invalid view") end
        return
    end
    local back=dx*math.cos(yaw)+dy*math.sin(yaw)
    -- Check the rendered view independently of the slower log schedule.
    if first.rider and now-first.entered<0.65 then
        local current=armReading()
        if current and current>=0 and current<=15 then first.riderSeen=true end
    elseif first.rider then
        local actual=armReading()
        local h=-dz
        local horizontal=dx*dx+dy*dy
        local clear=horizontal>=50*50 or h>=145 or (ride.lift==3 and h>=140 and horizontal>=35*35)
        local safe=actual and actual>=0 and actual<=15 and h>=95 and h<=218 and
            range<=255 and clear and math.abs(side)<95
        if safe then
            if first.parked then log("mount first-person accepted after close stop") end
            first.unsafe,first.parked,first.riderSeen=nil,nil,true
        elseif closeMountStop(manager,actual,range) then
            if not first.parked then
                first.parked=true
                log("mount first-person waiting at close stop")
            end
            first.unsafe=nil
            if now-first.entered>=5 then leaveFirst(now,"close stop timeout");return end
        elseif not first.unsafe then first.unsafe=now
        elseif now-first.unsafe>=0.18 then
            log(("mount fallback height=%.1f back=%.1f side=%.1f pitch=%.1f rear=%d"):format(h,back,side,rot.Pitch,first.rear)..opticalState(manager))
            leaveFirst(now,"rider clearance unconfirmed")
            return
        end
    elseif first.owner and not first.rider and now-first.entered>=1 and
           (back>35 or -back>((now<(first.strideUntil or 0)) and 66 or math.min(66,35+(first.advance or 0))) or
            math.abs(side)>35 or range>130) then
        if first.auto and now-first.entered<3 then leaveFirst(now,"unstable after resume")
        else pauseFoot(now,false) end
        return
    end
    -- Speed bands only schedule samples. They never select a camera mode.
    local motion=speed<8 and "idle" or speed<300 and "slow" or speed<600 and "moving" or "fast"
    if motion~=lastMotion then lastMotion=motion;settle=now+0.4;followup=now+1.25 end
    if (settle>0 and now>=settle) or (followup>0 and now>=followup) or
       (motion~="idle" and now-lastSample>=1.5) or now-lastSample>=12 then
        lastSample=now
        if now>=settle then settle=0 end
        if now>=followup then followup=0 end
        if first.owner then
            local extra=first.rider and (" tilt=%d rear=%d"):format(first.down,first.rear) or
                allowFirst==2 and (" advance=%d pace=%s"):format(first.advance or 0,first.body.pace or "pending") or ""
            log(("%sfirst-person view height=%.1f back=%.1f side=%.1f%s"):format(first.rider and "mount " or "",-dz,back,side,extra))
        end
        log(("view target=%d range=%.0f side=%.0f speed=%.0f pitch=%.1f"):format(
            target,range,side,speed,rot.Pitch)..opticalState(manager))
    end
end
-- Baseline launches have a dedicated read path. No zoom, body, input or
-- camera edits are run, including when a sample fails or the pawn changes.
local survey={next=0,records=0,id=nil,last=0,seen={},messages=0}
local function readDefaults(now)
    if now<survey.next then return end
    survey.next=now+0.25
    if not valid(pc) then pc=FindFirstOf("SPPlayerController") end
    if not valid(pc) or pc.bCinematicMode==true or not pc:IsLocalController() then return end
    local pawn,manager=pc.Pawn,pc.PlayerCameraManager
    if not valid(pawn) or not valid(manager) or not pawn:IsLocallyControlled() then return end
    if not valid(system) then system=FindFirstOf("SPCameraGameSystem") end
    if not valid(system) then return end
    local id=pawn:GetAddress()
    if id~=survey.id then
        survey.id,survey.records,survey.last,survey.seen=id,0,0,{}
        log("baseline pawn="..classLabel(pawn).." manager="..classLabel(manager))
    end
    local bone=system.CoreModule.OriginCameraBoneInfo
    local v,p,c=pawn:GetVelocity(),pawn:K2_GetActorLocation(),manager:GetCameraLocation()
    local speed=math.sqrt(v.X*v.X+v.Y*v.Y)
    local range=math.sqrt((p.X-c.X)^2+(p.Y-c.Y)^2+(p.Z-c.Z)^2)
    local elapsed=now-survey.last
    local length,side=bone.SpringArmLength,bone.SocketOffset.Y
    local fov=manager:GetFOVAngle()
    if survey.last==0 or elapsed>=4 or (speed>=10 and elapsed>=1) or
       math.abs(survey.length-length)>1 or math.abs(survey.side-side)>1 or math.abs(survey.fov-fov)>1 then
        survey.last,survey.length,survey.side,survey.fov=now,length,side,fov
        log(("baseline view speed=%.0f range=%.1f pitch=%.1f fov=%.1f arm=%.1f socketX=%.1f socketY=%.1f socketZ=%.1f"):format(
            speed,range,manager:GetCameraRotation().Pitch,fov,length,bone.SocketOffset.X,side,bone.SocketOffset.Z))
    end
    if now<survey.records then return end
    survey.records=now+8
    local class=StaticFindObject("/Script/SPGameFramework.SPCameraProxyComponent")
    if not valid(class) then return end
    local component
    for _,item in pairs(pawn:K2_GetComponentsByClass(class) or {}) do
        local comp=value(item)
        if valid(comp) then component=comp;break end
    end
    if not component then return end
    local function collectDefaults(owner,field,where)
        if not valid(owner) then return end
        local items=owner[field]
        if not items or #items>256 then return end
        local totals={}
        items:ForEach(function(_,v)
            local item=value(v)
            local prop,data=item:GetPropertyAddress(),item:GetStructAddress()
            if not prop or not data or prop==0 or data==0 then return end
            local line=inspect(prop,data)
            if not line then error("unable to read camera preset") end
            if line~="other" then totals[line]=(totals[line] or 0)+1 end
        end)
        for line,count in pairs(totals) do
            local key=where.." "..line
            if survey.seen[key]~=count and survey.messages<256 then
                survey.messages=survey.messages+1
                survey.seen[key]=count
                log("baseline "..key.." count="..count)
            end
        end
    end
    collectDefaults(component.CameraEntryPointData,"EPConfigs","asset")
    collectDefaults(component,"EntryPointConfigMap","player")
    collectDefaults(system,"EntryPointConfigMap","system")
end
local function frame()
    if stopped then return end
    local now=os.clock()
    flight.confirmed=false
    flight.boosting=false
    late.arm=nil
    guardFirst(now)
    if panel then
        if valid(pc) and valid(pc.Pawn) then
            local ok,err=pcall(menuInput,now)
            if not ok then
                closePanel()
                once("menu input unavailable: "..tostring(err))
                panel=nil
            end
        else closePanel() end
    end
    if baseline then
        local ok,err=pcall(readDefaults,now)
        if not ok then
            survey.next=now+2
            once("baseline measurement unavailable: "..tostring(err))
        end
        return
    end
    if active==1 and ready and valid(pc) then
        local pawn=pc.Pawn
        if not valid(pawn) or pawn:GetAddress()~=pawnId then
            live.owner,live.count=nil,nil
            swapBattle(now)
            ready=false;nextScan=0
        else
            local delta=input()
            if delta~=0 then late.exit=nil end
            watchBattle(now,pawn,delta~=0)
            wheel(now,delta)
            if battle.state==0 and not battle.pending and not battle.aim then retryFoot(now) end
            if first.pending and not battle.aim then tryCloseView(now) end
            if battle.state==0 and not battle.pending and not battle.aim and arm and not blocked() then
                local ok=pcall(adjustBoom,pc,pawn,arm,camera,target)
                if not ok then arm=nil;once("boom unavailable, using exploration configs") end
            end
            if first.rider then aimRider(pawn,now) end
            if now>=nextSample then
                nextSample=now+0.15
                local ok,err=pcall(sample,pawn,now)
                if not ok then
                    if first.rider then leaveFirst(now,"measurement unavailable") end
                    once("view measurement unavailable: "..tostring(err))
                end
            end
            if flight.route then
                local ok=pcall(alignFlight,pawn,now)
                if not ok then
                    flight.route=nil
                    once("flight input unavailable, keeping presets")
                end
            end
            if not flight.route then flight.stall=nil end
        end
    end
    if flight.component and not flight.boosting then releaseSpring() end
    if not ready and battle.state>0 then suspendBattle() end
    if flight.scoped~=flight.confirmed then
        flight.scoped=flight.confirmed
        nextScan=0
    end
    -- In the 18:38:33 exit, restoring the battle keyframes while they
    -- still contributed to the shot preceded the jump by one tick.
    -- Defer that scan only while a validated exit is still running.
    -- Keep watchBattle, input and all viewport checks running every tick.
    local due=now>=nextScan
    -- The pause can coincide with the very first exit step. Validate
    -- this frame before scanning. A failed check releases on this tick.
    local hold=due and late.bridge and late.exit and
        (battle.state==2 or battle.state==0) and ready and active==1 and not stopped and
        (not late.exit.started or now-late.exit.started<late.exit.duration)
    if due and not hold then scan(now) end
    if (first.owner or first.pending) and (stopped or not ready) then leaveFirst(now,"camera unavailable") end
    if stopped then closePanel() end
    if closeUp.on==1 or closeUp.actor or closeUp.retry then
        local started=os.clock()
        local ok,err=pcall(closeUp.frame,now)
        closeUp.cost=(os.clock()-started)*1000
        if not ok then
            closeUp.failed,closeUp.status=true,4
            closeUp.clear()
            once("close-up control paused "..tostring(err):sub(1,140))
            if open then redraw(false) end
        end
    end
    if late.bridge and (late.arm or battle.state>0 or late.exit) then
        local ok,err=pcall(submitView,now)
        if not ok then
            late.bridge,late.exit=nil,nil
            once("viewport submission unavailable: "..tostring(err))
        end
    end
    if hold then
        if not late.exit or not late.exit.started then
            -- Includes aim, a new actor, an animation, an obstruction or
            -- a rejected native pose. Release on this tick, not next scan.
            scan(now)
        elseif not late.exit.deferred then
            late.exit.deferred=true
            log("combat exit deferring preset restore")
        end
    end
end
local failures=0
local function tick()
    if stopped then
        if closeUp.actor or closeUp.retry then closeUp.clear() end
        if next(first.changed) and os.clock()>=first.retry then restoreMeshes(os.clock()) end
        return
    end
    local begin=os.clock()
    closeUp.cost,closeUp.search,closeUp.flowCost,closeUp.slowSource=0,nil,nil,nil
    local ok,err=pcall(frame)
    if ok then
        failures=0
        if not baseline then closeUp.timing(begin,closeUp.cost) end
        return
    end
    first.resume=nil
    closeUp.clear()
    leaveFirst(os.clock(),"driver error")
    failures=failures+1
    once("check: "..tostring(err))
    if failures>=5 then stopped=true;closePanel();log("disabled after repeated errors") end
end
local ok,handle=pcall(LoopInGameThreadAfterFrames,1,tick)
if ok then log(("started v6.16.4 preview, wheel range 40..%d, target=%d active=%d sensitivity=%d firstPerson=%d shoulder=%d"):format(maximum,target,active,sensitivity,allowFirst,shoulder))
    if not baseline then
        log(late.bridge and "viewport registered, waiting for a camera sample" or "viewport unavailable, using presets")
    end
else log("disabled: "..tostring(handle)) end
