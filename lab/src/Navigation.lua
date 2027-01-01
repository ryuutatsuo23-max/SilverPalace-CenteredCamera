-- DragoHorse Censor Toggle for Aurora. The pinned navigation dependency comes
-- from Murasaki's Solid Characters v2, distributed with its original license.
-- That build dedicates OnCoreTick to fading. Keep the rest of its class intact.
local Nav = require("DragoHorse_CensorNav_v2")
local shutdown = Nav.OnUnInitialize
-- Loading this PAK through Aurora is the only opt-in. The status file is
-- output only, so a previous preview's saved choice cannot disable the PAK.
local report = "DragoHorse_CensorStatus.txt"
local player, lastReport
local world, pawn, camera, reason, config, profile
local fields, meshes, blocked = {}, {}, {}
local elapsed, nextCamera, nextConfig, nextParts, nextReport = 0, 0, 0, 0, 0
local failed, stage = false, "waiting"
local crowd, near, cursor, nextQuery, queryState = nil, {}, 1, 0, "waiting"
local walkers = "AHumanFlowActor"
local characters = "ANPCCharacter"
local classes = {walkers, characters, "ASceneNPCActor", "APatrolNPC"}
local sources, registry = {}, "waiting"
local moving = {foot="none", mount="none", unknown="none"}
local lastFlow = {foot="none", mount="none"}
local lastFoot, lastWorld, flowActor
local evidence, pawnType, flowState, mapState = "idle", "unknown", "idle", "idle"
local seen = {foot=false, mount=false}
local crossings = {foot="none", mount="none", unknown="none"}
local retried = false

local function valid(obj)
    return obj and obj:IsValid() == true
end

-- A reflected property can be absent, nil or raise on access, depending on
-- the binding. Keep optional probes independent of the working camera tick.
local function lookup(o, k) return o[k] end
local function field(o, k)
    if not o then return end
    local ok, value = pcall(lookup, o, k)
    if ok then return value end
end

local function call(o, k, ...)
    local fn = field(o, k)
    if fn then
        local ok, result = pcall(fn, o, ...)
        if ok then return result end
    end
end

local function write(name, text)
    return _SP.LoadManager:SaveStringToFile(name, text, _SP.PathUtil.DirectoryType.Saved) ~= false
end

-- Only report changes. Do not record locations, IDs, player names or quest data.
local explorationControls
local origin = {}
local background = {holds=0, check="unseen", state="unseen"}
local photo = {starts=0, handoffs=0, handoff="unseen", wait="unseen", check="unseen", gap="none", state="unseen",
    frozen="unseen", frozenStarts=0,
    signal="unseen", coverage="none"}
local function status(force)
    if not force and elapsed < nextReport then return end
    nextReport = elapsed + 2
    local data = table.concat({
        "Censor Remover Aurora 0.3.3",
        "control=Aurora only", "camera=" .. stage, "view=" .. (profile or "unknown"),
        "profile source=" .. evidence, "pawn class=" .. pawnType, "camera maps=" .. mapState,
        "foot seen=" .. (seen.foot and "yes" or "no"), "mount seen=" .. (seen.mount and "yes" or "no"),
        "game system=" .. registry, "flow config=" .. flowState,
        "foot flow=" .. lastFlow.foot, "mount flow=" .. lastFlow.mount,
        "HumanFlowActor=" .. (sources[walkers] or "waiting"),
        "NPCCharacter=" .. (sources[characters] or "waiting"),
        "SceneNPCActor=" .. (sources.ASceneNPCActor or "waiting"),
        "PatrolNPC=" .. (sources.APatrolNPC or "waiting"),
        "foot moving NPC=" .. moving.foot, "mount moving NPC=" .. moving.mount,
        "unclassified moving NPC=" .. moving.unknown,
        "walker reset retried=" .. (retried and "yes" or "no"),
        "foot crossing=" .. crossings.foot, "mount crossing=" .. crossings.mount,
        "unclassified crossing=" .. crossings.unknown,
        "NPC lookup=" .. queryState, "NPC parts=" .. (next(meshes) and "adjusted" or "unchanged"),
        "photo starts=" .. photo.starts, "photo check=" .. photo.check,
        "photo gap=" .. photo.gap, "photo state=" .. photo.state,
        "photo signal=" .. photo.signal, "photo coverage=" .. photo.coverage,
        "photo handoffs=" .. photo.handoffs, "photo handoff=" .. photo.handoff,
        "last photo wait=" .. photo.wait,
        ("photo interruptions=%d first %s last %s resumed %d"):format(
            photo.drops or 0, photo.firstDrop or "none", photo.lastDrop or "none", photo.resumed or 0),
        "frozen check=" .. photo.frozen, "frozen starts=" .. photo.frozenStarts,
        ("frozen close=retained %d last %dms"):format(photo.closeCount or 0, photo.closeMs or 0),
        "cursor holds=" .. background.holds, "cursor state=" .. background.state,
        "cursor check=" .. background.check
    }, "\n")
    if data ~= lastReport then
        local ok, written = pcall(write, report, data)
        if ok and written then lastReport = data end
    end
end

local function restoreField(name)
    if fields[name] == nil then return end
    if valid(config) and config[name] == 1 then
        config[name] = fields[name]
        assert(config[name] == fields[name])
    end
    fields[name] = nil
end

local function releaseConfig()
    local a = pcall(restoreField, "CollisionFadeRatio")
    local b = pcall(restoreField, "CameraHideCheckRadius")
    local c = pcall(restoreField, "HorseCollisionFadeRadius")
    if not (a and b and c) then return false end
    config = nil
    return true
end

local function undoPart(mesh, current)
    if valid(mesh) and valid(current.owner) and mesh:GetOwner() == current.owner
        and mesh.DitherByCameraOption == current.wrote then
        mesh:SetDitherByCameraOption(current.old)
        assert(mesh.DitherByCameraOption == current.old)
    end
    meshes[mesh] = nil
end

local function restoreParts(keep)
    local ok = true
    for mesh, current in pairs(meshes) do
        if not keep or not keep[mesh] then
            if not pcall(undoPart, mesh, current) then ok = false end
        end
    end
    return ok
end

local function release()
    local a, b = releaseConfig(), restoreParts()
    if camera then
        local good = pcall(function()
            if camera.IsValid and not camera:IsValid() then return end
            assert(camera:SetIgnoreDither(false, reason) ~= false)
        end)
        if good then camera, reason = nil, nil end
    end
    if not (a and b and not camera) then return false end
    world, pawn, profile, crowd, near = nil, nil, nil, nil, {}
    flowActor, evidence, pawnType, flowState, mapState = nil, "idle", "unknown", "idle", "idle"
    blocked = setmetatable({}, {__mode="k"})
    nextConfig, nextParts, nextCamera, nextQuery = 0, 0, 0, 0
    cursor, queryState = 1, "idle"
    return true
end

local function suspend(why)
    if camera or config or next(meshes) or world then assert(release()) end
    stage = why
end

local function cls(name)
    local get = field(field(UE, name), "StaticClass")
    if get then
        local ok, kind = pcall(get)
        if ok then return kind end
    end
end

local function size(a, map)
    if not a then return end
    local n = call(a, "Num") or call(a, "Length")
    if type(n) == "number" then return n end
    if map and type(a) == "table" then
        local count = 0
        for _ in pairs(a) do
            count = count + 1
            if count > 87 then break end
        end
        return count
    end
    return #a
end

local function item(a, i)
    if field(a, "Get") then return a:Get(i) end
    return a[i]
end

local function className(obj)
    local kind = call(obj, "GetClass")
    if not kind then return end
    local name = call(kind, "GetName") or call(call(kind, "GetFName"), "ToString")
    if not name then
        local get = field(field(UE, "UKismetSystemLibrary"), "GetObjectName")
        if get then
            local ok, value = pcall(get, kind)
            if ok then name = value end
        end
    end
    if type(name) == "string" and #name <= 80 and name:match("^[%w_]+$") then return name end
end

local function mapProfile(proxy)
    if not proxy then return end
    local a = size(field(field(proxy, "CameraEntryPointData"), "EPConfigs"), true)
    local b = size(field(proxy, "EntryPointConfigMap"), true)
    local c = size(field(camera, "EntryPointConfigMap"), true)
    if not (a and b and c) then mapState = "incomplete"; return end
    local count = a + b + c
    mapState = "total " .. count
    if count == 67 then return "mount" end
    if count == 85 or count == 87 then return "foot" end
end

local function cameraProfile()
    local kind = cls("USPCameraProxyComponent")
    local mode = mapProfile(field(pawn, "CameraProxyComponent"))
    if mode or not kind then return mode end
    local proxies = call(pawn, "K2_GetComponentsByClass", kind)
    for i=1,math.min(size(proxies) or 0, 4) do
        local ok, result = pcall(mapProfile, item(proxies, i))
        if ok and result then return result end
    end
    return mapProfile(call(pawn, "GetComponentByClass", kind))
end

local function isRider(a)
    if not a or a == pawn or not valid(a) or call(a, "GetWorld") ~= world or
       call(a, "GetAttachParentActor") ~= pawn or not field(a, "GetController") then return false end
    local controller = a:GetController()
    return not controller or controller == player
end

local function attachedRider()
    if isRider(lastFoot) then return true end
    local attached = call(pawn, "GetAttachedActors")
    for i=1,math.min(size(attached) or 0, 12) do
        local a = item(attached, i)
        if className(a) == "SPCharacter" and isRider(a) then return true end
    end
end

-- Read the live controller's pawn. A rider can still be attached when a
-- mount exposes the same character base class or lacks the camera maps.
local function detectProfile()
    pawnType, mapState = className(pawn) or "unknown", "unavailable"
    local ok, mode = pcall(cameraProfile)
    if ok and mode == "mount" then return mode, "camera maps" end
    local riderOK, rider = pcall(attachedRider)
    if riderOK and rider then return "mount", "attached rider" end
    if pawnType:find("Mount") or pawnType:find("Horse") then return "mount", "pawn class" end
    if ok and mode == "foot" then return mode, "camera maps" end
    if pawnType == "SPCharacter" then return "foot", "pawn class" end
    local character = cls("ASPCharacter")
    if character and call(pawn, "IsA", character) then return "foot", "character class" end
    return nil, "unrecognized pawn"
end

local function resolve(obj)
    if not obj then return end
    -- Some weak references report IsValid themselves. Only unwrap when
    -- this is not already a reflected UObject.
    if call(obj, "IsValid") == true and (field(obj, "IsA") or field(obj, "GetClass")) then return obj end
    local value = call(obj, "Get")
    if call(value, "IsValid") == true then return value end
end

local function fromManager(manager, source, registered)
    if not manager then return end
    if not registered and not field(manager, "NPCFlowConfig") and field(manager, "Get") then
        manager = resolve(manager)
    end
    if not manager then return end
    if field(manager, "IsValid") and not call(manager, "IsValid") then return end
    if field(manager, "GetWorld") then
        local ownerWorld = call(manager, "GetWorld")
        if ownerWorld ~= world and (ownerWorld or not registered) then
            flowState = "different world"; return
        end
    end
    local cfg = resolve(field(manager, "NPCFlowConfig"))
    if not cfg then flowState = "manager without config"; return end
    local kind = cls("UNPCFlowConfig")
    if not ((kind and call(cfg, "IsA", kind)) or className(cfg) == "NPCFlowConfig") then
        flowState = "unexpected config type"; return
    end
    local name = call(cfg, "GetName") or call(call(cfg, "GetFName"), "ToString")
    if type(name) == "string" and name:match("^Default__") then return end
    flowState = source
    return cfg
end

-- Follow the same game-instance lookup as the bundled navigation module's
-- OnInitialize. NPCFlowManager is a game system, separate from the actors
-- it displays. It can own the live config even with zero HumanFlowActors.
local function gameFlowConfig()
    local instance = field(_SP, "OwningGameInstance") or field(world, "OwningGameInstance")
    if not instance then registry = "instance unavailable"; return end
    if field(instance, "IsValid") and not valid(instance) then registry = "instance expired"; return end
    local current = field(world, "OwningGameInstance")
    if current and current ~= instance then registry = "instance changed"; return end
    local get = field(field(UE, "USPGameSystemManager"), "Get")
    local kind = cls("UNPCFlowManager")
    if not get or not kind then registry = "manager class unavailable"; return end
    local systems = get(instance)
    if not systems or (field(systems,"IsValid") and not valid(systems)) then
        registry = "registry unavailable"; return
    end
    local manager = call(systems, "GetGameSystem", kind)
    if not manager then registry = "flow system unavailable"; return end
    if not valid(manager) or not (call(manager, "IsA", kind) or className(manager) == "NPCFlowManager") then
        registry = "invalid flow system"; return
    end
    registry = "NPCFlowManager found"
    return fromManager(manager, "game system", true)
end

local function isSubclass(kind, base)
    if not kind or not base then return false end
    local check = call(kind, "IsChildOf", base)
    if check ~= nil then return check == true end
    local fn = field(field(UE, "UKismetMathLibrary"), "ClassIsChildOf")
    if not fn then return false end
    local ok, matches = pcall(fn, kind, base)
    return ok and matches == true
end

-- Use named manager references belonging to this world. A walking actor can
-- supply the manager even when the game doesn't export a Lua singleton.
local function currentConfig()
    flowState = "manager unavailable"
    local ok, registered = pcall(gameFlowConfig)
    if not ok then registry = "registry lookup failed"
    elseif registered then return registered end
    local system = field(_SP, "NPCFlowSystem")
    local cfg = fromManager(field(_SP, "NPCFlowManager"), "game manager")
             or fromManager(field(system, "NPCFlowManager"), "flow system")
             or fromManager(field(world, "NPCFlowManager"), "world manager")
             or fromManager(system, "direct flow system")
    if cfg then return cfg end
    if flowActor and call(flowActor, "IsValid") and call(flowActor, "GetWorld") == world then
        local manager = field(flowActor, "NPCFlowManager")
        cfg = fromManager(manager, "walker manager")
        if cfg then return cfg end
        local owner = call(flowActor, "GetOwner")
        if className(owner) == "NPCFlowManager" then
            cfg = fromManager(owner, "walker owner")
            if cfg then return cfg end
        end
    end
    local manager = cls("UNPCFlowManager")
    if not manager then return end
    local library = field(UE, "USubsystemBlueprintLibrary")
    if isSubclass(manager, cls("UWorldSubsystem")) then
        local get = field(library, "GetWorldSubsystem")
        if get then return fromManager(get(world, manager), "world subsystem") end
    elseif isSubclass(manager, cls("UGameInstanceSubsystem")) then
        local get = field(library, "GetGameInstanceSubsystem")
        if get then return fromManager(get(world, manager), "game subsystem") end
    end
end

local function claim(name, lo, hi)
    local original = config[name]
    if fields[name] ~= nil then return original == 1 and "adjusted" or "changed elsewhere" end
    if type(original) ~= "number" or original ~= original or
       original < lo or original > hi then return "unsupported" end
    if original == 1 then return "already 1" end
    fields[name] = original
    config[name] = 1
    assert(config[name] == 1)
    return "adjusted"
end

local function pedestrians(photoView)
    local ok, mode, source
    if photoView then source = "photo lens"
    else ok, mode, source = pcall(detectProfile) end
    profile = ok and mode or nil
    evidence = source or "unavailable"
    if profile then seen[profile] = true end
    if profile == "foot" then lastFoot = pawn end
    local found, cfg = pcall(currentConfig)
    if not found then cfg, flowState = nil, "lookup failed" end
    if cfg ~= config then
        assert(releaseConfig())
        config = cfg
    end
    if not config then
        if profile then lastFlow[profile] = flowState end
        return
    end
    -- This is a pedestrian opacity ratio, including when a rider overlaps a
    -- walker. Never alter physics or change contact settings for unknown views.
    if not profile then restoreField("CollisionFadeRatio") end
    if profile ~= "mount" then restoreField("HorseCollisionFadeRadius") end
    local radius, radiusState = pcall(claim, "CameraHideCheckRadius", 1, 1000)
    local contact, contactState = true, "skipped"
    if profile then contact, contactState = pcall(claim, "CollisionFadeRatio", 0, 1) end
    -- Some horse fade settings belong to scenarios. Never edit scenario data.
    -- Only use a horse radius if it exists directly on this live NPCFlowConfig.
    local horse, horseState = true, "absent"
    if profile == "mount" and type(field(config, "HorseCollisionFadeRadius")) == "number" then
        horse, horseState = pcall(claim, "HorseCollisionFadeRadius", 1, 1000)
    end
    if not radius or not contact or not horse then
        flowState = "adjustment rejected"
        assert(releaseConfig())
        if profile then lastFlow[profile] = flowState end
    elseif profile then
        lastFlow[profile] = flowState .. ", radius " .. radiusState .. ", contact " .. contactState
        if profile == "mount" then lastFlow.mount = lastFlow.mount .. ", horse radius " .. horseState end
    end
end

local function distance2(a, b)
    return (a.X - b.X)^2 + (a.Y - b.Y)^2 + (a.Z - b.Z)^2
end

-- A dedicated flow actor is only one possible representation. Some street
-- NPCs have a pedestrian subtype, others only show movement across samples.
-- Use world-space motion, so rotating the camera or riding past a stationary
-- NPC never classifies it as walking. Keep a short grace period for stops.
local function movement(a, record, p)
    if record.name == walkers then return "flow actor" end
    if not record.checked then
        record.checked = true
        local subtype = field(a, "NPCSubType")
        local types = field(UE, "ENPCSubType")
        if subtype ~= nil and types then
            if subtype == field(types, "eNPC_SubType_Pedestrian_Moving") or
               subtype == field(types, "eNPC_SubType_Pedestrian_Moving_Rainy") then
                record.pedestrian = "moving subtype"
            elseif subtype == field(types, "eNPC_SubType_Pedestrian_Staying") then
                record.standing = true
            end
        end
    end
    if record.pedestrian then return record.pedestrian end
    if record.x then
        local dist = (p.X-record.x)^2 + (p.Y-record.y)^2
        local dt = elapsed - record.sample
        if dt > 0 and dt <= 0.5 and dist >= 2^2 and dist <= (900*dt+2)^2 then
            record.moved = elapsed + 0.8
        elseif dist > (900*dt+2)^2 then record.moved = nil end
    else
        local velocity = call(a, "GetVelocity")
        local vx, vy = field(velocity, "X"), field(velocity, "Y")
        if type(vx) == "number" and type(vy) == "number" then
            local speed = vx*vx + vy*vy
            if speed >= 20^2 and speed <= 900^2 then record.moved = elapsed + 0.8 end
        end
    end
    record.x, record.y, record.sample = p.X, p.Y, elapsed
    if record.moved and elapsed < record.moved then return "motion" end
end

-- Rank actual overlap first, then the line of sight, then camera proximity.
-- Keep a wider shortlist of potential crossings between class lookups. Only
-- actors in the first three bands can have their meshes changed.
local function candidate(a, group, center, eye, forward, record)
    if not valid(a) or a == pawn or a == lastFoot or field(a, "bHidden") == true or not a:IsA(group) then return end
    if field(a, "GetWorld") and a:GetWorld() ~= world then return end
    if field(a, "IsPlayerControlled") and a:IsPlayerControlled() ~= false then return end
    local p = a:K2_GetActorLocation()
    local v = distance2(p, eye)
    if not center then
        if v > 1600^2 then return end
        if record then record.walking = movement(a, record, p) end
        if v <= 320^2 then return v, "camera" end
        return 3000000 + v
    end
    local d = distance2(p, center)
    if math.min(d, v) > 1600^2 then return end
    if record then record.walking = movement(a, record, p) end
    local dx, dy, dz = p.X-center.X, p.Y-center.Y, p.Z-center.Z
    local flat = dx*dx + dy*dy
    -- Follow the length of the mount, including a pedestrian brushing its
    -- head or tail. This is only a visibility test, never a physics change.
    local contact = flat
    if forward then
        local t = math.max(-110, math.min(110, dx*forward.X + dy*forward.Y))
        contact = (dx-t*forward.X)^2 + (dy-t*forward.Y)^2
    end
    if contact <= 140^2 and math.abs(dz) <= (profile == "mount" and 240 or 150) then
        return contact, "contact"
    end
    local x, y, z = eye.X-center.X, eye.Y-center.Y, eye.Z-center.Z
    local n = x*x + y*y + z*z
    if n > 1 then
        local t = (dx*x + dy*y + dz*z) / n
        if t >= 0 and t <= 1 and (dx-t*x)^2 + (dy-t*y)^2 <= 85^2 and math.abs(dz-t*z) <= 145 then
            return 140^2 + v, "between"
        end
    end
    if v <= 320^2 then return 2000000 + v, "camera" end
    return 3000000 + math.min(d, v)
end

-- Query just one confirmed pedestrian type per interval. Copy handles only,
-- then sample at most 24 new positions per tick alongside the shortlist.
local function query()
    local name = classes[cursor]
    cursor = cursor % #classes + 1
    local group = cls(name)
    if not group then
        sources[name] = "class unavailable"
        if queryState == "idle" or queryState == "waiting" then queryState = "class unavailable" end
        return
    end
    local actors = UE.UGameplayStatics.GetAllActorsOfClass(world, group)
    local n = size(actors)
    if n < 0 or n > 512 then
        queryState = "population limit"
        sources[name] = queryState
        return
    end
    local list = {}
    for i=1,n do list[i] = item(actors, i) or false end
    sources[name] = n > 0 and "found" or "empty"
    crowd = {class=group, name=name, list=list, index=1, found={}}
    queryState = "available"
end

local function adjustPart(m, row, keep, options, instanced)
    local actor = row.actor
    if not valid(m) or blocked[m] or m:GetOwner() ~= actor or (instanced and m:IsA(instanced)) then return end
    local visible = field(m, "bVisible")
    if visible == nil then visible = call(m, "IsVisible") end
    if visible ~= true or m.bHiddenInGame ~= false or m.bOwnerNoSee ~= false then return end
    local current, old = meshes[m], m.DitherByCameraOption
    -- If contact reset this walker's mesh to its own FollowMesh default,
    -- retry once for this encounter. Never fight an explicit ForceOn change.
    if current and current.owner == actor and not current.retried and row.walking
        and row.band == "contact" and old == options.FollowMesh and old == current.old then
        current.retried, retried = true, true
        m:SetDitherByCameraOption(current.wrote)
        old = m.DitherByCameraOption
    end
    if current and (current.owner ~= actor or old ~= current.wrote) then
        meshes[m], blocked[m] = nil, true
        return
    elseif current then
        keep[m] = true
    elseif old == options.ForceOff then
        return true
    elseif (old == options.FollowMesh or old == options.ForceOn) and m.SetDitherByCameraOption then
        meshes[m] = {owner=actor, old=old, wrote=options.ForceOff}
        m:SetDitherByCameraOption(options.ForceOff)
        if m.DitherByCameraOption == options.ForceOff then keep[m] = true
        else blocked[m] = true end
    end
    return keep[m]
end

local function parts(row, keep, kind, options, instanced)
    local list = row.actor:K2_GetComponentsByClass(kind)
    local n = size(list)
    if n > 96 then return false end
    local covered = false
    for i=1,n do
        local ok, held = pcall(adjustPart, item(list, i), row, keep, options, instanced)
        if ok and held then covered = true end
    end
    return covered
end

local function handleCrossing(row, covered)
    if not row.walking or row.band ~= "contact" then return end
    local key = profile or "unknown"
    moving[key] = row.name .. " (" .. row.walking .. ")"
    local contact = profile and field(config, "CollisionFadeRatio") == 1
    crossings[key] = contact and (covered and "contact + mesh" or "contact only")
                  or (covered and "mesh only" or "no override")
end

local function nearby(eye)
    local center
    if not eye then
        center = pawn:K2_GetActorLocation()
        local manager = player.PlayerCameraManager
        eye = manager:GetCameraLocation()
        -- Reuse the normal proximity sample. No additional frame polling,
        -- persistent locations, player identifiers or key reads.
        if origin.actor ~= pawn or not origin.at or elapsed - origin.at > 0.35 then
            origin.moved = nil
        elseif distance2(center, origin.body) >= 1 then
            origin.moved = elapsed
        end
        origin.actor, origin.body = pawn, origin.body or {}
        origin.body.X, origin.body.Y, origin.body.Z = center.X, center.Y, center.Z
        origin.manager, origin.cam, origin.at = manager, camera, elapsed
        origin.X, origin.Y, origin.Z = eye.X, eye.Y, eye.Z
        -- Extended zoom caps the arm at 1000. The pivot, pitch and user
        -- offsets can put the actual lens farther away (1016.8 at the fountain).
        -- Only extend the exploration check. Keep the same NPC selection,
        -- photo ownership checks and query budget.
        local span = distance2(center, eye)
        if not (span <= 1000^2) then
            if not (span <= 1200^2) or (profile ~= "foot" and profile ~= "mount") then return end
            -- The visibility tick can precede the panel's first preference load.
            explorationControls.load()
            if not explorationControls.extended then return end
        end
    end
    local forward = profile == "mount" and call(pawn, "GetActorForwardVector")
    if forward and (type(field(forward, "X")) ~= "number" or type(field(forward, "Y")) ~= "number") then
        forward = nil
    end
    if not crowd and elapsed >= nextQuery then
        nextQuery = elapsed + 0.50
        local name = classes[cursor]
        if not pcall(query) then
            queryState = "lookup failed"
            sources[name] = queryState
        end
    end
    if crowd then
        local batch = not center and photo.frozen == "active" and 23 or 24
        local last = math.min(crowd.index + batch - 1, #crowd.list)
        for i=crowd.index,last do
            local actor = crowd.list[i]
            local ok, rank = pcall(candidate, actor, crowd.class, center, eye, forward)
            if ok and rank then
                local found = crowd.found
                local slot = math.min(#found+1, 25)
                while slot > 1 and rank < found[slot-1].rank do
                    if slot <= 24 then found[slot] = found[slot-1] end
                    slot = slot-1
                end
                if slot <= 24 then found[slot] = {actor=actor, rank=rank} end
            end
        end
        crowd.index = last + 1
        if last == #crowd.list then
            if crowd.name == walkers or (crowd.name == characters and not flowActor) then
                local closest = crowd.found[1] and crowd.found[1].actor
                if closest and closest ~= flowActor and not config then nextConfig = 0 end
                if closest or not call(flowActor, "IsValid") then flowActor = closest end
            end
            -- Retain the last complete result until the next is ready. This
            -- avoids flicker while spreading a busy street over several ticks.
            local fresh = {}
            for _, row in ipairs(crowd.found) do
                local record = near[row.actor] or {}
                -- A base NPC query may also return specialized actors.
                -- Retain the more specific classification and motion sample.
                if not record.name or record.name == characters or crowd.name == walkers then
                    record.class, record.name = crowd.class, crowd.name
                end
                record.rank, record.expires = row.rank, elapsed+3.5
                near[row.actor], fresh[row.actor] = record, true
            end
            for actor, record in pairs(near) do
                if record.class == crowd.class and not fresh[actor] then near[actor] = nil end
            end
            -- Bound the *combined* shortlist, including static and patrol NPCs.
            local ranked = {}
            for a,r in pairs(near) do ranked[#ranked+1] = {actor=a, rank=r.rank} end
            if #ranked > 24 then
                table.sort(ranked, function(a,b) return a.rank < b.rank end)
                for i=25,#ranked do near[ranked[i].actor] = nil end
            end
            crowd = nil
        end
    end
    if elapsed < nextParts then return true end
    nextParts = elapsed + 0.09
    local choice, keep = {}, {}
    for actor, record in pairs(near) do
        local ok, rank, band = pcall(candidate, actor, record.class, center, eye, forward, record)
        if ok and rank and record.expires > elapsed then
            record.rank = rank
            if band and (record.name ~= characters or record.walking or record.standing) then
                choice[#choice+1] = {actor=actor, rank=rank, name=record.name, band=band, walking=record.walking}
            end
        else near[actor] = nil end
    end
    table.sort(choice, function(a,b)
        local left = a.walking and a.band == "contact" or false
        local right = b.walking and b.band == "contact" or false
        if left ~= right then return left end
        return a.rank < b.rank
    end)
    if #choice == 0 then return restoreParts() end
    local options, kind = UE.EDitherByCameraOption, cls("USkinnedMeshComponent")
    local static, instanced = cls("UStaticMeshComponent"), cls("UInstancedStaticMeshComponent")
    local supported = options and options.ForceOff and options.ForceOn and options.FollowMesh
        and options.ForceOff ~= options.ForceOn and options.ForceOff ~= options.FollowMesh
    for i=1,math.min(8,#choice) do
        local row, covered = choice[i], false
        if supported and kind then
            local ok, held = pcall(parts, row, keep, kind, options)
            covered = ok and held
        end
        if supported and static and instanced then
            local ok, held = pcall(parts, row, keep, static, options, instanced)
            covered = covered or (ok and held)
        end
        handleCrossing(row, covered)
    end
    return restoreParts(keep)
end

-- Both Aurora editions. The builder places this beside the original
-- fade tick so both modes share ownership, shutdown and error cleanup.
local combat = {gate="waiting", last="unseen", cut="none", starts=0, blocked="none",
    returns=0, refreshes=0, previous="none", pullbacks=0}
local fightPC, fightPawn, fightView, fightManager, fightCam, fightWorld
local since, sign, pullbackAt

local function protectedView()
    return combat.gate == "protected" or combat.gate == "pullback"
end

local function readPitch(rot)
    local v = field(rot, "Pitch")
    if type(v) ~= "number" or v ~= v or math.abs(v) > 720 then return end
    local degrees = (v + 180) % 360 - 180
    if math.abs(degrees) <= 90.01 then return degrees end
end

local function resetFight(why)
    if protectedView() then combat.cut = why end
    combat.gate = why
    pullbackAt = nil
    if since then
        since, sign, fightPC, fightPawn, fightView, fightManager, fightCam, fightWorld = nil
    end
end

-- A battle can end in several game-controlled views. Remember the owner,
-- never a permission to write through those views. After normal play resumes
-- refresh the same request immediately, next frame and at fixed intervals.
-- Otherwise a camera reset one frame late can leave a 250 ms gap.
local recovery = {}
local repeatAt = {0, 0.05, 0.12, 0.24, 0.40}
local function returningOwner(w, pc, current, cam)
    return recovery.world == w and recovery.pc == pc and recovery.pawn == current
        and recovery.camera == cam
end

local function rememberBattle(w, pc, current, cam)
    if not recovery.last or not returningOwner(w, pc, current, cam) then
        recovery = {world=w, pc=pc, pawn=current, camera=cam}
    end
    recovery.last = elapsed
end

local function recoverExploration(w, pc, current, cam, dt)
    if not recovery.last and not recovery.started then return end
    if not returningOwner(w, pc, current, cam) or not (dt > 0 and dt <= 0.25) then
        recovery = {}
        return
    end
    if recovery.last then
        combat.returns, combat.previous = combat.returns + 1, combat.gate
        combat.returnDelay = elapsed - recovery.last
        combat.refreshes = 0
        recovery.last, recovery.started, recovery.index = nil, elapsed, 1
    else
        local age = elapsed - recovery.started
        if age > 0.5 then recovery = {}; return end
        if age < repeatAt[recovery.index] then return end
        repeat recovery.index = recovery.index + 1
        until not repeatAt[recovery.index] or age < repeatAt[recovery.index]
        if not repeatAt[recovery.index] then recovery = {} end
    end
    -- Let the existing writer own failures, cleanup and its regular cadence.
    nextCamera = 0
    combat.refreshes = combat.refreshes + 1
end

-- Estimate the blend between the observed fight (0,40) and walking
-- (70,-35) presets. Only extend a continuous protected view. A lens
-- change by itself also occurs in skills.
local function isPullback(view, mgr, y, z, arm, fov, input, pitch)
    if view ~= fightView or mgr ~= fightManager or
       type(arm) ~= "number" or not (arm >= 140 and arm <= 530) or
       type(y) ~= "number" or type(z) ~= "number" or not (y > 3 and y <= 72) or
       not (math.abs(z - (40 - 75 * y / 70)) <= 5 and fov >= 78 and fov <= 91) or
       math.abs(input - pitch) > 6 or input * sign <= 0 or
       call(fightPC, "IsLookInputIgnored") == true then return false end
    if not pullbackAt then
        pullbackAt = elapsed
        combat.pullbacks = combat.pullbacks + 1
        nextCamera = 0
    end
    return elapsed - pullbackAt <= 0.6
end

-- A steep view can be pushed very close by the ground. A minimum camera
-- distance would reject exactly that view. Require matching player tilt
-- and the ordinary fight lens instead. Never infer combat from pitch/FOV.
local function checkFight(w, pc, current, cam, dt)
    combat.input, combat.lens, combat.pitch = nil, nil, nil
    if not (dt > 0 and dt <= 0.25) then return "timing gap" end
    local input = readPitch(call(pc, "GetControlRotation"))
    if not input then return "no control pitch" end
    local active = protectedView()
    local limit = active and 28 or 36
    if math.abs(input) < limit then return "ordinary tilt" end
    combat.input = input
    local mgr = field(pc, "PlayerCameraManager")
    local view = call(pc, "GetViewTarget")
    if call(mgr, "IsValid") ~= true or call(view, "IsValid") ~= true then return "no view" end
    if view ~= current and (view ~= fightView or current ~= fightPawn) and
       className(view) ~= "SPCameraManagerProxyActor" then
        return "other view"
    end
    if field(current, "IsAiming") and call(current, "IsAiming") ~= false then return "aim" end
    local fov = call(mgr, "GetFOVAngle")
    if type(fov) == "number" and fov > 0 and fov < 180 then combat.lens = fov end
    if type(fov) ~= "number" or not (fov >= 78 and fov <= 91) then return "special lens" end
    local pitch = readPitch(call(mgr, "GetCameraRotation"))
    combat.pitch = pitch
    if not pitch or math.abs(pitch) < limit or math.abs(pitch - input) > (active and 12 or 6) then
        return "view diverged"
    end
    -- If the camera rig is readable, exclude shoulder aim and alternate
    -- presets even when the field of view briefly crosses 80 degrees.
    local bone = field(field(cam, "CoreModule"), "OriginCameraBoneInfo")
    local offset = field(bone, "SocketOffset")
    local y, z = field(offset, "Y"), field(offset, "Z")
    if active and w == fightWorld and pc == fightPC and current == fightPawn and cam == fightCam
       and isPullback(view, mgr, y, z, field(bone, "SpringArmLength"), fov, input, pitch) then
        return "pullback"
    end
    if fov > 82 then return "special lens" end
    if type(y) == "number" and type(z) == "number" and
       not (math.abs(y) <= 3 and z >= 34 and z <= 46) then return "other framing" end
    local direction = input < 0 and -1 or 1
    if w ~= fightWorld or pc ~= fightPC or current ~= fightPawn or cam ~= fightCam or
       view ~= fightView or mgr ~= fightManager or direction ~= sign then
        if active then combat.cut = "camera handoff" end
        fightWorld, fightPC, fightPawn, fightCam = w, pc, current, cam
        fightView, fightManager, since, sign = view, mgr, elapsed, direction
    end
    -- Recheck every tick and drop immediately on a cut. A returning lens
    -- must settle again, even if a different character owns the new shot.
    if elapsed - since < 0.08 then return "settling" end
    pullbackAt = nil
    return "protected"
end

-- A scene can keep its own camera for a few frames after the world state
-- changes. Defer the return requests while that shot still owns the view.
local function sceneStillPlaying(pc, current)
    if call(pc, "IsLookInputIgnored") == true then return true end
    if call(current, "IsAiming") == true then return true end
    local target = call(pc, "GetViewTarget")
    if target and target ~= current and className(target) ~= "SPCameraManagerProxyActor" then
        return true
    end
    local fov = call(field(pc, "PlayerCameraManager"), "GetFOVAngle")
    -- The closest stock walking camera uses 60 degrees.
    return type(fov) == "number" and fov < 59
end

-- Private Aurora preview. Inserted after the v0.3.0 combat helpers. The
-- existing tick owns the camera request, restoration and shutdown.
local observeStage = "observe solid requested"
local closeView = {starts=0, last="unseen", blocked="none", profile="unknown"}

local function checkObserve(w, pc, current, localPlayer, dt)
    if localPlayer ~= true or not w or field(pc, "Pawn") ~= current then return "owner" end
    if not (dt > 0 and dt <= 0.25) then return "timing gap" end
    local normal = field(UE.EWorldState, "EWS_Normal")
    if not normal or call(_SP.WorldStateSystem, "GetCurrentWorldState") ~= normal then
        return "world state"
    end
    -- Never use the Observe flag to carry a combat request through a cut.
    if recovery.started or (recovery.last and elapsed - recovery.last < 0.5) then
        return "battle return"
    end
    if field(current, "IsAiming") and call(current, "IsAiming") ~= false then return "aim" end
    if field(pc, "IsLookInputIgnored") and call(pc, "IsLookInputIgnored") ~= false then
        return "look locked"
    end
    local mgr = field(pc, "PlayerCameraManager")
    local view = call(pc, "GetViewTarget")
    if call(mgr, "IsValid") ~= true or call(view, "IsValid") ~= true then return "no view" end
    if view ~= current and className(view) ~= "SPCameraManagerProxyActor" then
        return "other view"
    end
    -- Observe uses 60 degrees on foot and 65 on horseback. Allow a blend
    -- from the regular lens, but exclude the observed Ultimate close-up.
    local fov = call(mgr, "GetFOVAngle")
    closeView.lens = type(fov) == "number" and fov > 0 and fov < 180 and fov or nil
    if not closeView.lens or not (fov >= 59 and fov <= 95) then return "special lens" end
end

local function observeMode(w, pc, current, localPlayer, dt)
    closeView.lens = nil
    local ok, why = pcall(checkObserve, w, pc, current, localPlayer, dt)
    if not ok then why = "check unavailable" end
    if why then
        closeView.last, closeView.blocked = why, why
        return resetFight("observe " .. why)
    end
    resetFight("observe")
    return "observe"
end

local function enterObserve()
    -- A handoff resets nextCamera even when both owners use Observe.
    if stage == observeStage and nextCamera > 0 then return end
    -- Restore pedestrian settings once, as in Preview 1. Do not release
    -- the camera itself or scan the crowd during a close inspection.
    assert(releaseConfig() and restoreParts())
    crowd, near, cursor, flowActor = nil, {}, 1, nil
    nextQuery, nextParts, nextConfig, nextCamera = 0, 0, 0, 0
    queryState, flowState = "idle", "idle"
    local ok, mode, source = pcall(detectProfile)
    profile, evidence = ok and mode or nil, source or "unavailable"
    if profile then seen[profile] = true end
    if profile == "foot" then lastFoot = pawn end
    closeView.profile = profile or "unknown"
end

local function markObserve()
    -- Only count entries after SetIgnoreDither succeeded. Keep the last
    -- result across Alt-Tab and exit so short visits remain visible.
    if stage ~= observeStage then closeView.starts = closeView.starts + 1 end
    stage, closeView.last = observeStage, "requested"
end

-- Record short intervals the two-second status writer would otherwise
-- miss. Only count the steep upward view, not cinematic/ordinary samples.
-- No input, lens or fade writes. A request is not proof of opacity.
local function traceLowAngle(result)
    if not combat.input or combat.input < 70 then return end
    local low = combat.low
    if not low or low.visit ~= combat.returns then
        low = {visit=combat.returns,peak=0,held=0,waiting=0,blocked=0,reason="none"}
        combat.low = low
    end
    low.peak = math.max(low.peak, combat.input)
    if result == "protected" or result == "pullback" then
        low.held = low.held + 1
    elseif result == "settling" then
        low.waiting = low.waiting + 1
    else
        low.blocked = low.blocked + 1
        low.reason, low.input, low.view, low.lens = result, combat.input, combat.pitch, combat.lens
    end
end

local function lowAngleReport()
    local low = combat.low
    if not low then return "steep combat=unseen" end
    local function number(n) return n and ("%.1f"):format(n) or "?" end
    return ("steep combat=peak %s protected %d settling %d blocked %d last %s input %s view %s fov %s"):format(
        number(low.peak), low.held, low.waiting, low.blocked, low.reason,
        number(low.input), number(low.view), number(low.lens))
end

local function fadeMode(self, w, pc, current, cam, dt)
    if (recovery.last and elapsed - recovery.last > 6) or
       (recovery.started and elapsed - recovery.started > 0.5) then recovery = {} end
    if not self.CurPlayerPos or not valid(pc) or not valid(current) or not cam then
        return resetFight("no local player")
    end
    local localPlayer = pc.IsLocalController and pc:IsLocalController()
    if pc.IsLocalController and not localPlayer then return resetFight("other controller") end
    if pc.bCinematicMode then return resetFight("cinematic") end
    if pc.bShowMouseCursor then return resetFight("cursor") end
    if cam:IsObserveCameraActive() then return observeMode(w, pc, current, localPlayer, dt) end
    local states = UE.EWorldState
    local state = _SP.WorldStateSystem:GetCurrentWorldState()
    if states.EWS_Normal and state == states.EWS_Normal then
        if (recovery.last or recovery.started) and localPlayer == true then
            if returningOwner(w, pc, current, cam) and sceneStillPlaying(pc, current) then
                return resetFight("return camera busy")
            end
            recoverExploration(w, pc, current, cam, dt)
        end
        resetFight("exploration")
        return "exploration"
    end
    local fight = field(states, "EWS_Fight")
    if not fight or state ~= fight then return resetFight("other world state") end
    if localPlayer ~= true then return resetFight("other controller") end
    rememberBattle(w, pc, current, cam)
    local ok, why = pcall(checkFight, w, pc, current, cam, dt)
    combat.last = ok and why or "combat check unavailable"
    if ok then traceLowAngle(why) end
    if combat.last == "pullback" then
        combat.gate = "pullback"
        return "combat"
    end
    if combat.last == "protected" then
        if not protectedView() then combat.starts = combat.starts + 1 end
        combat.gate = combat.last
        return "combat"
    end
    if combat.last == "settling" then
        combat.gate = combat.last
    else
        -- Status is saved only on changes at two-second intervals. Keep a
        -- missed steep view across combat exit, even if it lasted briefly.
        if combat.input and math.abs(combat.input) >= 36 then
            combat.blocked, combat.blockInput = combat.last, combat.input
            combat.blockPitch, combat.blockLens = combat.pitch, combat.lens
        end
        resetFight(combat.last)
    end
end

-- F6 is a separate camera from Observe. Never infer photography from a
-- missing pawn, a key press, lens distance, cursor or world state alone.
local photoStage = "photo solid requested"
local nextProbe, nextScreen = 0, 0
local screen, lensManager, detached, opening
local uiWait, lensWait = 0.50, 0.45
local holdingCursor = false
local frozen, lastReal, slowUI

local function gameplay(name, w)
    local fn = field(field(UE, "UGameplayStatics"), name)
    if fn then
        local ok, value = pcall(fn, w)
        if ok then return value end
    end
end

-- A paused scene can still deliver UI updates with zero game delta.
-- Advance only this mod's clocks, only on that local UI. Never unpause,
-- change time dilation, or run a second update loop.
local function photoDelta(dt)
    slowUI = false
    local ui = field(UE.EWorldState, "EWS_UISystem")
    if not ui or not player or not lastWorld
        or (not frozen and field(player, "bShowMouseCursor") ~= true)
        or call(_SP.WorldStateSystem, "GetCurrentWorldState") ~= ui then
        lastReal = nil
        return dt
    end
    slowUI = true
    local now = gameplay("GetRealTimeSeconds", lastWorld)
    local previous = lastReal
    lastReal = type(now) == "number" and now == now and now or nil
    if lastReal and previous and lastReal > previous then return lastReal - previous end
    -- Some bindings expose no real clock. Limit work by UI frame count.
    return 1/120
end

local function clearLensHistory()
    if photo.frozen == "active" then photo.frozen = "ended" end
    screen, lensManager, detached = nil, nil, nil
    frozen, lastReal = nil, nil
    origin.actor, origin.body, origin.moved = nil, nil, nil
    origin.manager, origin.cam, origin.at = nil, nil, nil
    origin.X, origin.Y, origin.Z = nil, nil, nil
end

-- A cursor can mean the game lost focus, or that a menu took over. Only
-- continue an already active exploration view, including its mesh ownership.
-- A cursor cannot start a request or resume a suspended one.
local function checkCursor(w, pc, current, cam)
    local states = UE.EWorldState
    local state = call(_SP.WorldStateSystem, "GetCurrentWorldState")
    if state == nil then background.state = "unavailable"; return "no state" end
    if state ~= field(states, "EWS_Normal") then
        background.state = state == field(states, "EWS_UISystem") and "UI" or "other"
        return "outside exploration"
    end
    background.state = "normal"
    if stage ~= "solid requested" or w ~= world or pc ~= player or current ~= pawn or
        cam ~= camera or call(pc, "IsLocalController") ~= true then return "owner changed" end
    if cam:IsObserveCameraActive() or field(cam, "bDialogueCameraActive") or
        call(current, "IsAiming") == true then return "special camera" end
    local manager = field(pc, "PlayerCameraManager")
    if manager ~= origin.manager or call(manager, "IsValid") ~= true then return "manager" end
    local target = call(pc, "GetViewTarget")
    if call(target, "IsValid") ~= true or
        (target ~= current and className(target) ~= "SPCameraManagerProxyActor") then
        return "other target"
    end
    local lens = call(manager, "GetFOVAngle")
    if type(lens) ~= "number" or not (lens >= 59 and lens <= 120) then return "special lens" end
    return "retained"
end

local function cursorMode(mode, w, pc, current, cam)
    if not mode and combat.gate == "cursor" then
        local ok, result = pcall(checkCursor, w, pc, current, cam)
        background.check = ok and result or "check unavailable"
        if background.check == "retained" then
            if not holdingCursor then background.holds = background.holds + 1 end
            holdingCursor = true
            resetFight("exploration cursor")
            return "exploration"
        end
    end
    holdingCursor = false
    return mode
end

local function activeFlag(cam)
    local core = field(cam, "CoreModule")
    local proxy = call(cam, "GetPhotoDummyCameraProxy")
        or call(core, "GetPhotoDummyCameraProxy") or field(cam, "PhotoCameraProxy")
        or field(core, "PhotoCameraProxy")
    local value = field(proxy, "bPhotoCameraActive")
    if type(value) == "boolean" then return value, "photo proxy" end
    value = field(cam, "bPhotoCameraActive")
    if type(value) == "boolean" then return value, "camera system" end
    value = field(core, "bPhotoCameraActive")
    if type(value) == "boolean" then return value, "camera core" end
    value = call(cam, "IsPhotoCameraActive")
    if type(value) == "boolean" then return value, "photo query" end
    return nil, proxy and "proxy without flag" or "no proxy"
end

-- Some bindings only publish the photo screen. Read visible top-level
-- widgets for the local owner only. A gallery, thumbnail or generic UI
-- is not evidence that the game is taking a photo.
local photoPanels = {"UMG_Photo", "UMG_Photo_PC", "UMG_PhotoMain", "UMG_PhotoMain_PC",
    "UMG_PhotoPanel", "UMG_PhotoPanel_PC", "UMG_PhotoMode", "UMG_PhotoMode_PC",
    "UMG_TakePhoto", "UMG_TakePhoto_PC"}
local photoClasses = {}
for _, id in ipairs(photoPanels) do photoClasses[id:lower():gsub("_", "") .. "c"] = true end

local function localPanel(widget, pc)
    if call(widget, "IsValid") ~= true or call(widget, "GetOwningPlayer") ~= pc
        or call(widget, "IsInViewport") ~= true or call(widget, "IsVisible") ~= true then return end
    local name = className(widget)
    if not name then return end
    return (name:lower():gsub("_", ""))
end

local function photoScreen(pc, checkMenus)
    if screen and photoClasses[localPanel(screen, pc)] then return true end
    screen = nil
    if elapsed < nextScreen then return end
    nextScreen = elapsed + 1
    local get = field(field(UE, "UWidgetBlueprintLibrary"), "GetAllWidgetsOfClass")
    local kind = cls("UUserWidget")
    if not get or not kind then return end
    local widgets = get(pc, nil, kind, true)
    local n = size(widgets)
    if not n then return end
    for i=1,math.min(24,n) do
        local widget = item(widgets, i)
        local name = localPanel(widget, pc)
        if name and photoClasses[name] then screen = widget end
        if checkMenus and name and (name:find("worldmap",1,true) or name:match("^umgmap")
           or name:find("photogallery",1,true) or name:find("photoalbum",1,true)
           or name:find("inventory",1,true) or name:find("dialogue",1,true)
           or name:match("^umgmenu") or name:match("^umgpausemenu")) then
            screen = nil
            return false, "other panel"
        end
    end
    return screen ~= nil
end

local function coord(x)
    return type(x) == "number" and math.abs(x) < 1e9
end

-- In a walking freeze F6 can open directly against an NPC.
-- The usual 500 ms UI handoff already covers the first frames. Extend only
-- existing coverage while the *same* local view is stationary. This path
-- cannot discover actors, start photo mode or write a new dither override.
local function closeOwner(actor, eye)
    local record = near[actor]
    if not record or record.expires <= elapsed then return end
    local _, band = candidate(actor, record.class, nil, eye)
    if band == "camera" then return record end
end

local function keepFrozenClose(f, pc, body, eye, fov)
    if not f.walking or f.rejected or not opening or opening.lens or profile ~= "foot"
        or stage ~= "solid requested" or f.actor ~= pawn or fov < 59 or fov > 120
        or not next(meshes) or distance2(body, origin.body) > 160^2 then return end
    local age = elapsed - f.start
    local anchor = f.anchor
    if not anchor then
        if age >= .25 then return end
        f.anchor = {X=body.X,Y=body.Y,Z=body.Z,at=elapsed}
        return
    end
    if distance2(body, anchor) > 2^2 then
        -- A pawn that keeps moving in a menu is not a frozen entry.
        f.anchor = nil
        if age >= .20 then f.rejected = true end
        return
    end
    if age < .30 or elapsed - anchor.at < .15 then return end
    if not f.close then
        if f.tried or age > uiWait or distance2(eye, origin) > 320^2 then return end
        f.tried = true
        -- A map may have appeared since the first cursor frame.
        nextScreen = 0
    end
    if elapsed >= nextScreen then
        local visible, blockedBy = photoScreen(pc, true)
        if blockedBy then return nil, blockedBy end
        if visible then return nil, nil, true end
    end
    if f.close and elapsed < f.nextClose then return true end
    -- Recheck only existing owners. Keep valid shortlist entries current
    -- so the first pan after a long hold cannot drop them for one frame.
    local checked, keep = {}, {}
    for mesh, held in pairs(meshes) do
        local actor = held.owner
        local record = checked[actor]
        if record == nil then
            local ok, result = pcall(closeOwner, actor, eye)
            record = ok and result or false
            checked[actor] = record
        end
        if record and call(mesh, "IsValid") == true and call(mesh, "GetOwner") == actor
            and field(mesh, "DitherByCameraOption") == held.wrote then
            keep[mesh] = true
            record.expires = elapsed + 3.5
        end
    end
    if not next(keep) then return end
    assert(restoreParts(keep))
    if not f.close then
        restoreField("CollisionFadeRatio")
        nextConfig = 0
        photo.closeCount = (photo.closeCount or 0) + 1
        photo.closeMs = math.floor(age * 1000 + .5)
    end
    f.nextClose = elapsed + .20
    return true
end

-- The walking F6 transition can leave both the pawn and navigation
-- position intact. Bind the check to one continuous local UI visit.
-- Sample the camera even if the worker starts outside the gameplay
-- radius. A pending sample never authorizes a new mesh or radius write.
local function frozenLens(w, pc, current, cam, mgr, eye, active)
    if not frozen then
        if stage ~= "solid requested" or world ~= w or current ~= pawn
            or current ~= origin.actor or cam ~= origin.cam or mgr ~= origin.manager
            or not origin.at or elapsed - origin.at > 0.75
            or recovery.started or recovery.last then return "no exploration sample" end
        frozen = {actor=current, start=elapsed, walking=origin.moved and elapsed-origin.moved <= 0.35}
    end
    local f = frozen
    if f.actor ~= current or cam ~= origin.cam or mgr ~= origin.manager
        or distance2(eye, origin) > 4000^2 then return "owner or scene changed" end
    local fov = call(mgr, "GetFOVAngle")
    if not coord(fov) or fov < 5 or fov > 160 then return "invalid field of view" end
    local target = call(pc, "GetViewTarget")
    if call(target, "IsValid") ~= true then return "invalid target" end
    local kind = target ~= current and className(target)
    if target ~= current and kind ~= "SPCameraManagerProxyActor"
        and kind ~= "SPPhotoDummyCameraProxy" and kind ~= "SPPhotoCameraActor" then
        return "other target"
    end
    if active == true then return "active", "retained camera flag" end
    if f.signal == "retained camera flag" then return "flag lost" end
    -- Check for a late photo panel, then stop enumerating widgets in idle
    -- menus. A cached, visible screen can still be validated directly.
    if f.signal == "retained photo screen" or (not f.signal and elapsed-f.start <= 1.5) then
        local visible, blockedBy = photoScreen(pc, true)
        if blockedBy then return blockedBy end
        if visible then return "active", "retained photo screen" end
        if f.signal then return "screen closed" end
    end
    if f.next and elapsed < f.next then return f.signal and "active" or f.result, f.signal end
    f.next = elapsed + 0.05
    local body = call(current, "K2_GetActorLocation")
    if not body or not (coord(body.X) and coord(body.Y) and coord(body.Z)) then
        return "no position"
    end
    local paused = slowUI or gameplay("IsGamePaused", w) == true
    if not paused then
        local rate = gameplay("GetGlobalTimeDilation", w)
        paused = coord(rate) and rate >= 0 and rate < 0.01
    end
    if f.signal then
        if not paused and f.signal == "paused lens" then return "pause ended" end
        if distance2(body, f.body) > 2^2 then return "player resumed" end
        return "active", f.signal
    end
    if not f.body and elapsed - f.start <= 0.1 and distance2(body, origin.body) >= 2^2 then
        f.walking = true
    end
    if not paused and not f.walking then
        f.result = "no freeze evidence"
        f.next = elapsed + 0.25
        return f.result
    end
    local kept, veto, panel = keepFrozenClose(f, pc, body, eye, fov)
    if veto then return veto end
    if panel then return "active", "retained photo screen" end
    f.close = kept
    -- Ignore opening animations. Require a still pawn and at least two
    -- independent lens movements after settling. A menu zoom, a single
    -- camera cut or a frozen scene with a stationary lens is insufficient.
    if not f.body or distance2(body, f.body) > 2^2 or elapsed - f.start < 0.35 then
        f.body = {X=body.X,Y=body.Y,Z=body.Z}
        f.eye = {X=eye.X,Y=eye.Y,Z=eye.Z}
        f.still, f.steps, f.travel = elapsed, 0, 0
        f.result = "settling player"
    else
        local d = distance2(eye, f.eye)
        if d > 400^2 then
            f.steps, f.travel, f.still = 0, 0, elapsed
        elseif d >= 2^2 then
            f.steps, f.travel = f.steps+1, f.travel+math.sqrt(d)
        end
        if d >= 2^2 then f.eye.X, f.eye.Y, f.eye.Z = eye.X, eye.Y, eye.Z end
        f.result = "waiting for travel"
        if elapsed-f.still >= 0.15 and f.steps >= 2 and f.travel >= 20 then
            return "active", paused and "paused lens" or "walking freeze"
        end
    end
    return f.result
end

-- Global's F6 view can detach the pawn without publishing the photo proxy.
-- Require a handoff from the same local exploration camera into the UI
-- state, followed by actual movement of that lens inside the same scene.
-- Copy numbers because a returned FVector may be reused by the game.
local function movingLens(cam, mgr, eye)
    if photo.gap ~= "pawn" or photo.state ~= "UI" then return "unconfirmed" end
    if not origin.at or cam ~= origin.cam or mgr ~= origin.manager then return "no handoff" end
    if distance2(eye, origin) > 4000^2 then return "outside scene" end
    local fov = call(mgr, "GetFOVAngle")
    if not coord(fov) or not (fov >= 5 and fov <= 160) then return "invalid field of view" end
    if not detached then
        if elapsed - origin.at > 1.5 then return "late handoff" end
        detached = {X=eye.X, Y=eye.Y, Z=eye.Z, fov=fov, at=elapsed}
    end
    if not detached.signal then
        if elapsed - detached.at < 0.12 then return "settling lens" end
        if distance2(eye, detached) >= 5^2 then detached.signal = "detached movement"
        elseif math.abs(fov - detached.fov) >= 1 then detached.signal = "detached zoom"
        else return "waiting for movement" end
    end
    photo.signal = detached.signal
end

-- Share only an existing exploration request with the same local camera.
-- photoLens has already checked the world, controller and special views.
local function sameView(w, cam, mgr, eye)
    -- Check sample age on admission. While waiting, validate ownership
    -- and distance every tick without aging out a deliberately frozen sample.
    local start = opening and opening.start or elapsed
    return stage == "solid requested" and w == world and camera == cam and reason
        and mgr == origin.manager and cam == origin.cam and origin.at
        and start - origin.at <= 0.75 and distance2(eye, origin) <= 4000^2
        and not recovery.started and not recovery.last
end

-- Keep the result through a later fresh request. The status writer samples
-- changes every two seconds and would otherwise miss short interruptions.
local function finishOpening(result)
    if not opening then return end
    if opening.close and photo.frozen == "close hold" then
        photo.frozen = "ended"
        if photo.check == "held close" then photo.check = "close ended" end
        if result == "cancelled" then result = "close released" end
    end
    local split = opening.lens or elapsed
    local uiMs = math.floor((split - opening.start) * 1000 + 0.5)
    local lensMs = math.floor((elapsed - split) * 1000 + 0.5)
    photo.wait = result .. " UI " .. uiMs .. "ms lens " .. lensMs .. "ms"
    photo.handoff = result
    opening = nil
end

local function photoLens(self, w, pc, current, cam, dt)
    if not w or w ~= lastWorld then return nil, "world changed" end
    if not pc or call(pc, "IsValid") ~= true then return nil, "no controller" end
    if pc ~= player or call(pc, "IsLocalController") ~= true then return nil, "other controller" end
    if not cam then return nil, "no camera system" end
    local hasPawn = call(current, "IsValid") == true
    photo.gap = not hasPawn and "pawn" or not self.CurPlayerPos and "navigation" or "none"
    if pc.bCinematicMode then return nil, "cinematic" end
    if field(cam, "bDialogueCameraActive") or cam:IsObserveCameraActive() then
        return nil, "other camera"
    end
    if not (dt > 0 and dt <= 0.25) then return nil, "timing" end
    if hasPawn and call(current, "IsAiming") then return nil, "aim" end
    local states = UE.EWorldState
    local state = call(_SP.WorldStateSystem, "GetCurrentWorldState")
    if state == nil then return nil, "state unavailable" end
    if state == field(states, "EWS_Normal") then photo.state = "normal"
    elseif state == field(states, "EWS_UISystem") then photo.state = "UI"
    elseif state == field(states, "EWS_Focus") then photo.state = "focus"
    else photo.state = "other"; return nil, "other state" end
    local active, source = activeFlag(cam)
    photo.signal = source
    if active == false then return nil, "inactive" end
    local mgr = field(pc, "PlayerCameraManager")
    if call(mgr, "IsValid") ~= true then return nil, "no manager" end
    local eye = call(mgr, "GetCameraLocation")
    if not eye or not (coord(eye.X) and coord(eye.Y) and coord(eye.Z)) then
        return nil, "no lens"
    end
    -- Right-drag can hide the cursor without leaving the same UI view.
    -- A hidden cursor can continue this check, never initiate it.
    if (pc.bShowMouseCursor or frozen) and photo.state == "UI" and photo.gap == "none" then
        local result, signal = frozenLens(w, pc, current, cam, mgr, eye, active)
        photo.frozen = result
        if signal then
            frozen.signal, photo.signal = signal, signal
            return eye, mgr
        end
        if result ~= "settling player" and result ~= "waiting for travel"
            and result ~= "no freeze evidence" then
            frozen = nil
            return nil, result
        end
    elseif frozen then
        if frozen.signal or elapsed - frozen.start > 0.75 then clearLensHistory() end
        frozen = nil
    end
    -- Some frames show the UI before the pawn detaches. Only keep an
    -- already covered NPC on the original gameplay view during this lead-in.
    if active == nil and photo.state == "UI" and hasPawn and current == pawn
        and next(meshes) and not detached and sameView(w, cam, mgr, eye) then
        local target = call(pc, "GetViewTarget")
        local fov = call(mgr, "GetFOVAngle")
        if call(target, "IsValid") == true and (target == current or
            className(target) == "SPCameraManagerProxyActor") and coord(fov)
            and fov >= 59 and fov <= 120 then
            return eye, mgr, "awaiting detachment"
        end
    end
    if (pc.bShowMouseCursor or frozen) and photo.gap == "none" then return nil, "cursor" end
    if active ~= true then
        if photo.gap == "none" then return nil, "unconfirmed" end
        if not detached and photoScreen(pc) then
            photo.signal = "photo screen"
        else
            local why = movingLens(cam, mgr, eye)
            if why == "settling lens" or why == "waiting for movement" then
                return eye, mgr, why
            end
            if why then return nil, why end
        end
    end
    return eye, mgr
end

-- A lost frame used to discard the sole proof that an
-- unpossessed camera came from gameplay. Keep that proof briefly, never
-- the camera or NPC edits. A fresh UI visit still needs the full handoff.
local function samePhotoOwner(w, pc, cam, mgr)
    if w ~= lastWorld or pc ~= player or cam ~= origin.cam or mgr ~= origin.manager
        or call(pc, "IsValid") ~= true or call(pc, "IsLocalController") ~= true
        or call(mgr, "IsValid") ~= true or pc.bCinematicMode
        or field(cam, "bDialogueCameraActive") or cam:IsObserveCameraActive()
        or activeFlag(cam) == false then return false end
    local ui = field(UE.EWorldState, "EWS_UISystem")
    if ui == nil or call(_SP.WorldStateSystem, "GetCurrentWorldState") ~= ui then return false end
    local target = call(pc, "GetViewTarget")
    if call(target, "IsValid") ~= true then return false end
    local name = className(target)
    return target == origin.actor or name == "SPCameraManagerProxyActor"
        or name == "SPPhotoDummyCameraProxy" or name == "SPPhotoCameraActor"
end

local function pauseDetached(w, pc, current, cam, dt)
    local d = detached
    if not d or not d.last or not d.signal or frozen or opening or recovery.last
        or not (dt > 0 and dt <= .75) then return false end
    local edit = current ~= nil and current == origin.actor and
        (photo.check == "cursor" or photo.check == "unconfirmed" or photo.check == "no exploration sample")
    if not edit and (current ~= nil or (photo.check ~= "timing" and photo.check ~= "no lens")) then
        return false
    end
    if not samePhotoOwner(w, pc, cam, field(pc, "PlayerCameraManager")) then return false end
    if edit and (call(current, "IsValid") ~= true or call(current, "IsAiming") == true) then return false end
    -- One deadline per interruption. A paused or broken clock cannot keep
    -- refreshing it. A brief return of the original pawn also requires a
    -- new, measured lens movement after it detaches again.
    d.deadline = d.deadline or elapsed + .50
    d.edit, d.stable = d.edit or edit, nil
    return elapsed < d.deadline and elapsed - d.last <= 1
end

local function confirmDetached(w, pc, current, cam, manager, eye)
    local d = detached
    if d.deadline then
        if elapsed > d.deadline or elapsed - d.last > 1 or current ~= nil
            or not samePhotoOwner(w, pc, cam, manager) or distance2(eye, d) > 250^2 then
            return false, "expired or changed lens"
        end
        if not d.stable then
            d.stable = {X=eye.X,Y=eye.Y,Z=eye.Z,at=elapsed}
        end
        if elapsed - d.stable.at < .03 or (d.edit and distance2(eye, d.stable) < 5^2) then
            return false, "checking lens"
        end
        -- Admission can be less than a second after opening F6. Do not
        -- let its previous negative panel scan mask a newly opened map.
        -- This is a single check per recovery, never a per-frame query.
        nextScreen = 0
        local _, blockedBy = photoScreen(pc, true)
        if blockedBy then return false, blockedBy end
        d.deadline, d.edit, d.stable = nil, nil, nil
        d.revalidated = true
    end
    -- Once the original detached movement is proven, movingLens no longer
    -- needs the starting XYZ. Keep only the most recent validated sample.
    d.X, d.Y, d.Z, d.last = eye.X, eye.Y, eye.Z, elapsed
    return true
end

local function photoInterruption(running, ok, w, pc, current, cam, dt)
    if running then
        photo.drops = (photo.drops or 0) + 1
        photo.firstDrop = photo.firstDrop or photo.check
        photo.lastDrop = photo.check
    end
    if ok and (running or (detached and detached.deadline)) then
        local valid, retry = pcall(pauseDetached, w, pc, current, cam, dt)
        if valid and retry then
            if running then assert(release()) end
            screen, lensManager, nextProbe = nil, nil, 0
            return true
        end
    end
    if detached and detached.deadline then clearLensHistory() end
end

local function photoTick(self, w, pc, current, cam, dt)
    local eye, manager, pending = photoLens(self, w, pc, current, cam, dt)
    if not eye then photo.check = manager; return false end
    if pending then
        photo.check = pending
        -- No new writes, actor queries or claims until the lens is confirmed.
        if not sameView(w, cam, manager, eye) then return false end
        if not opening then opening = {start=elapsed} end
        -- Start the lens clock once, when the pawn actually detaches. A
        -- slow UI should not consume the time needed to see the zoom.
        if pending ~= "awaiting detachment" and not opening.lens then
            opening.lens = elapsed
        end
        if pending == "awaiting detachment" and frozen and frozen.close then
            opening.close = true
            photo.frozen = "close hold"
            photo.check, photo.signal = "held close", "walking close"
            photo.handoff, photo.coverage = "close hold", "retained mesh"
            resetFight("photo handoff")
            return true
        end
        local age = elapsed - opening.start
        if age >= uiWait + lensWait or (not opening.lens and age >= uiWait)
            or (opening.lens and elapsed - opening.lens >= lensWait) then
            finishOpening("expired")
            return false
        end
        photo.handoff = "pending"
        resetFight("photo handoff")
        return true
    end

    if detached and detached.signal then
        local accepted, why = confirmDetached(w, pc, current, cam, manager, eye)
        if not accepted then
            photo.check = why
            return why == "checking lens"
        end
    end
    local entering = stage ~= photoStage or camera ~= cam or manager ~= lensManager
    if entering then
        if sameView(w, cam, manager, eye) then
            -- Re-rank the existing shortlist around the lens immediately.
            -- Keep mesh ownership and the camera reason. pedestrians(true)
            -- restores the walking and horse contact fields on this tick.
            pawn, profile, crowd = nil, nil, nil
            pawnType, mapState = "unknown", "idle"
            nextConfig, nextParts, nextCamera = 0, 0, 0
            -- A distant gameplay camera can defer searches for two seconds.
            -- That backoff belongs to the old lens, unlike a recent query.
            if queryState == "unavailable" then nextQuery = 0 end
            photo.handoff = opening and "retained" or "direct"
        else
            assert(release())
            finishOpening("cancelled")
            photo.handoff = "fresh"
        end
        world, camera, lensManager = w, cam, manager
        reason = assert(UE.ECameraIgnoreDitherReason.CameraDebugger)
        cursor = 3 -- SceneNPCActor first. Keep the existing staggered query budget.
        photo.coverage = "waiting"
    end
    if elapsed >= nextCamera then
        nextCamera = elapsed + 0.25
        assert(camera:SetIgnoreDither(true, reason) ~= false)
    end
    if elapsed >= nextConfig then
        nextConfig = elapsed + 1
        pedestrians(true)
    end
    if crowd or elapsed >= nextParts then
        assert(nearby(eye))
        if next(meshes) then photo.coverage = "nearby mesh"
        elseif photo.coverage == "waiting" then photo.coverage = "no nearby mesh" end
    end
    if entering then
        if opening then
            finishOpening("retained")
            photo.handoffs = photo.handoffs + 1
        end
        photo.starts = photo.starts + 1
        if detached and detached.revalidated then
            photo.resumed = (photo.resumed or 0) + 1
            detached.revalidated = nil
        end
        if frozen and frozen.signal then photo.frozenStarts = photo.frozenStarts + 1 end
    end
    stage, photo.check = photoStage, "requested"
    resetFight("photo")
    return true
end

local function handlePhoto(mode, self, w, pc, current, cam, dt)
    local running = stage == photoStage
    local uiCursor = combat.gate == "cursor" and background.state == "UI"
    local possible = not mode and (combat.gate == "no local player" or combat.gate == "other world state"
        or (uiCursor and (stage == "solid requested" or frozen ~= nil or (detached and detached.signal))))
    if possible and (running or opening or elapsed >= nextProbe or
        (frozen and combat.gate == "no local player")) then
        local ok, active = pcall(photoTick, self, w, pc, current, cam, dt)
        if ok and active then return true end
        if not ok then
            photo.check = "photo call failed"
            assert(release())
        end
        if photoInterruption(running, ok, w, pc, current, cam, dt) then return false end
        if frozen and photo.check ~= "cursor" and photo.check ~= "awaiting detachment" then
            frozen = nil
        end
        if photo.check ~= "waiting for movement" and photo.check ~= "settling lens" then
            detached = nil
            if running or photo.check == "outside scene" or
                (opening and photo.check ~= "awaiting detachment") then clearLensHistory() end
        end
        local tracking = detached or (frozen and frozen.result ~= "no freeze evidence")
        nextProbe = elapsed + (ok and (tracking and 0.05 or 0.20) or 2)
        if photo.check == "awaiting detachment" then nextProbe = 0 end
    elseif not possible then
        if detached and detached.deadline then clearLensHistory() end
        frozen = nil
        -- The UI can claim the cursor just before F6 releases the pawn.
        -- Allow that short handoff to carry a sample, never an active write.
        local keepSample = uiCursor
            and w == lastWorld and pc == player and origin.at and elapsed - origin.at <= 0.75
        if running or (mode ~= "exploration" and not keepSample) then clearLensHistory() end
        detached = nil
        nextProbe, nextScreen = 0, 0
    end
    if opening then finishOpening("cancelled") end
    if running then assert(release()) end
    screen, lensManager = nil, nil
    return false
end

local seatGate, seatSolid
local function tick(self, dt)
    seatSolid=false
    elapsed = elapsed + math.min(1, math.max(0, dt))
    local w = _SP.GetWorld()
    local pc = w and UE.UGameplayStatics.GetPlayerController(w, 0)
    local cam = _SP.CameraSystem
    local current = pc and pc.Pawn

    local mode = fadeMode(self, w, pc, current, cam, dt)
    mode = cursorMode(mode, w, pc, current, cam)
    if handlePhoto(mode, self, w, pc, current, cam, dt) then return end
    if not mode and stage=="paused" and (combat.gate=="other world state"
        or (combat.gate=="cursor" and background.state=="other" and w==world and pc==player
            and current==pawn and cam==camera))
        and not opening and not detached and not holdingCursor and dt<=.35 and seatGate then
        local ok,allowed=pcall(seatGate,w,pc,current,cam,combat.gate=="cursor")
        if ok and allowed then mode="seated" end
    end
    if not mode then return suspend("paused") end
    local handoff = pc ~= player or w ~= lastWorld
    if handoff then
        player, lastWorld, lastFoot = pc, w, nil
        sources = {}
    end
    if handoff or world ~= w or current ~= pawn or cam ~= camera then
        assert(release())
        reason = assert(UE.ECameraIgnoreDitherReason.CameraDebugger)
        world, pawn, camera = w, current, cam
    end
    if mode == "observe" then
        enterObserve()
    elseif stage == observeStage then
        nextCamera = 0
    end
    if elapsed >= nextCamera then
        nextCamera = elapsed + 0.25
        assert(camera:SetIgnoreDither(true, reason) ~= false)
    end

    if mode=="seated" then
        stage,seatSolid="paused",true
        return
    end
    if mode == "observe" then return markObserve() end
    if mode == "combat" then
        profile, evidence = "combat", "fight state and player tilt"
        stage = "combat solid requested"
        return
    end
    stage = "solid requested"
    if elapsed >= nextConfig then
        nextConfig = elapsed + 1
        pedestrians()
    end
    if crowd or elapsed >= nextParts then
        local worked, held = pcall(nearby)
        if not worked or not held then
            crowd, near, queryState = nil, {}, "unavailable"
            nextParts, nextQuery = elapsed + 2, elapsed + 2
            assert(restoreParts())
        end
    end
end

local function cleanup()
    for _=1,3 do if release() then return true end end
    return false
end

function Nav:OnCoreTick(dt)
    if failed then return end
    local before = stage
    if not pcall(tick, self, dt) then
        failed = true
        stage = cleanup() and "paused after error" or "restore failed, restart game"
    end
    status(failed or (before == "waiting" and stage == "solid requested"))
end

function Nav:OnUnInitialize(...)
    status(true)
    clearLensHistory()
    player, lastWorld, lastFoot = nil, nil, nil
    if not cleanup() then
        failed, stage = true, "restore failed, restart game"
        status(true)
    end
    return shutdown(self, ...)
end


do
local function observer()
-- This observer measures where gameplay stops the tilt. Read after the
-- original fade tick. Never write a controller, menu, pawn or camera property.
return function(api)
    local call,field=api.call,api.field
    local output="DragoHorse_AnglesStatus.txt"
    local clock,nextSample,nextWrite=0,0,0
    local mode,last,owner,target,manager="waiting"
    local failed=false
    local records={foot={},mount={},combat={},["observe foot"]={},["observe mount"]={}}
    local pitch,combat=api.pitch,api.combat

    local function number(n)
        if n then return ("%.1f"):format(n) end
        return "?"
    end
    local function span(row)
        return "view="..number(row.lo).." to "..number(row.hi)..
            " control="..number(row.a).." to "..number(row.b)..
            " held down="..number(row.down).." up="..number(row.up)
    end
    local function report(force)
        if not force and clock<nextWrite then return end
        nextWrite=clock+2
        local body=table.concat({"Censor Remover Aurora 0.3.3",
            "control=Aurora only","state="..mode,"units=degrees, down negative, up positive",
            "held=minimum excursion sustained across four samples",
            "foot "..span(records.foot),"mount "..span(records.mount),
            "combat "..span(records.combat),
            "observe foot "..span(records["observe foot"]),
            "observe mount "..span(records["observe mount"]),
            "observe starts="..closeView.starts,
            "last observe="..closeView.last.." profile="..closeView.profile.." fov="..number(closeView.lens),
            "last observe block="..closeView.blocked,
            "fade gate="..combat.gate, "last fight check="..combat.last,
            "combat starts="..combat.starts, "last combat exit="..combat.cut,
            lowAngleReport(),
            "last blocked tilt="..combat.blocked.." control="..number(combat.blockInput)..
            " view="..number(combat.blockPitch).." fov="..number(combat.blockLens),
            "matched pullbacks="..combat.pullbacks, "exploration returns="..combat.returns,
            "last return from="..combat.previous.." after="..number(combat.returnDelay).."s",
            "return requests="..combat.refreshes},"\n")
        if body~=last then
            local ok,done=pcall(api.write,output,body)
            if ok and done then last=body end
        end
    end

    local window={}
    local function reset(status)
        if owner then window={} end
        mode,owner,target,manager=status,nil,nil,nil
    end
    local function observe(dt,stage,profile,pc,pawn)
        clock=clock+math.max(0,math.min(1,dt))
        if stage == photoStage then return reset("photo") end
        local inspecting = stage == observeStage
        if inspecting then profile = "observe " .. (profile or "unknown")
        elseif stage=="combat solid requested" then profile="combat"
        elseif stage~="solid requested" then return reset("paused") end
        if not pc or not pawn or not records[profile] then
            return reset("paused")
        end
        if owner~=pawn or mode~=profile or dt>.25 then
            reset("waiting")
            nextSample=clock+.35
            owner,mode=pawn,profile
        end
        if clock<nextSample then return end
        nextSample=clock+.10
        local view=call(pc,"GetViewTarget")
        local mgr=field(pc,"PlayerCameraManager")
        if not (call(pc,"IsLocalController")==true and call(view,"IsValid")==true
            and call(mgr,"IsValid")==true and field(pc,"Pawn")==pawn and
            (view==pawn or api.className(view)=="SPCameraManagerProxyActor")) then
            return reset("other view")
        end
        local fov=call(mgr,"GetFOVAngle")
        if type(fov)~="number" or not (fov >= (inspecting and 59 or 70) and fov <= (inspecting and 95 or 105)) or call(pawn,"IsAiming")==true then
            return reset("special view")
        end
        if target~=view or manager~=mgr then
            window={}
            target,manager=view,mgr
        end
        local p=pitch(call(mgr,"GetCameraRotation"))
        local c=pitch(call(pc,"GetControlRotation"))
        local r=records[profile]
        if c then r.a=math.min(r.a or c,c);r.b=math.max(r.b or c,c) end
        if not p then window={};return end
        r.lo=math.min(r.lo or p,p);r.hi=math.max(r.hi or p,p)
        if #window==4 then table.remove(window,1) end
        window[#window+1]=p
        if #window==4 then
            local up=math.min(table.unpack(window))
            local down=math.max(table.unpack(window))
            if up>0 then r.up=math.max(r.up or up,up) end
            if down<0 then r.down=math.min(r.down or down,down) end
        end
    end
    return function(...)
        if failed then return end
        if not pcall(observe,...) then
            failed=true
            mode="angle measurements paused after error"
        end
        pcall(report,failed)
    end,function() pcall(report,true) end
end

end
local frame,finish=observer()({call=call,field=field,className=className,write=write,
    pitch=readPitch,combat=combat})
local update,stop=Nav.OnCoreTick,Nav.OnUnInitialize
function Nav:OnCoreTick(dt)
    if dt >= 0 and dt < 0.001 then
        local ok, delta = pcall(photoDelta, dt)
        if ok then dt = delta end
    elseif slowUI then
        slowUI, lastReal = false, nil
    end
    update(self,dt)
    frame(dt,stage,profile,player,pawn)
end
function Nav:OnUnInitialize(...)
    pcall(finish)
    return stop(self,...)
end
end

do
local function bodyPart(label)
    if type(label)~="string" or #label>96 then return false,"unknown" end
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
local function makeHome()
return require("CameraHome")

end
-- Private Camera+ investigation. Sample only at the existing two-second
-- status interval. No camera requests, file I/O or retained engine objects.
local function makeAreaCheck(api)
    local field,call=api.field,api.call
    local function read(lib,key,...)
        local fn=field(field(UE,lib),key)
        if fn then
            local ok,value=pcall(fn,...)
            if ok then return value end
        end
    end
    local function token(value)
        if type(value)=="string" and #value<=80 and value:match("^[%w_]+$") then return value end
        return "?"
    end
    local function objectName(obj)
        if obj then
            return token(read("UKismetSystemLibrary","GetObjectName",obj) or call(obj,"GetName"))
        end
        return "?"
    end
    local function floorMap(pawn)
        -- Streamed spaces can share a world. Keep only the map package
        -- basename of the supporting level, never the object or its path.
        local base=call(pawn,"GetMovementBaseActor")
        if not base or call(base,"IsValid")==false then return "?" end
        local path=read("UKismetSystemLibrary","GetPathName",base)
        if type(path)~="string" or #path>512 then return "?" end
        return token(path:match("^/Game/[%w_/]+/([%w_]+)%.[%w_]+:PersistentLevel%."))
    end
    local history={}
    local function measure(o)
        local world=_SP.GetWorld()
        if not o or o.mode~="foot" or not world or world~=o.world
            or field(o.pc,"Pawn")~=o.pawn or call(o.pawn,"IsValid")~=true then return end
        local level=read("UGameplayStatics","GetCurrentLevelName",world,true)
        local state=read("UGameplayStatics","GetGameState",world)
        local kind=state and api.className(state)
        local mode=field(state,"GameModeClass")
        return ("level=%s world=%s state=%s mode=%s floor=%s"):format(
            token(level),objectName(world),token(kind),objectName(mode),floorMap(o.pawn))
    end
    return function(out,o,exploring)
        local value="paused"
        if exploring then
            local ok,signal=pcall(measure,o)
            value=ok and signal or "unavailable"
            if ok and signal and history[1]~=signal then
                -- This is a list of changes, not evidence that an area is a quest.
                for i=6,2,-1 do history[i]=history[i-1] end
                history[1]=signal
            end
        end
        out[#out+1]="area check 1="..value
        for i,line in ipairs(history) do
            out[#out+1]=("area history %d=%s"):format(i,line)
        end
    end
end
local function makeTools()
return require("CameraSurveyTools")

end
local function makeObserver()
return require("CameraPlusProbe")

end
local api={
    field=field, call=call, cls=cls, size=size, item=item, className=className,
    write=write, bodyPart=bodyPart
}
local function makeControls()
return require("CameraControls")

end
api.controls=makeControls()(api)
explorationControls=api.controls
local function makePointer()
return require("CameraPointer")

end
api.pointer=makePointer()
local function makeBody()
return require("CameraBody")

end
api.body=makeBody()(api)
local function makeNear()
return require("CameraNear")

end
api.near=makeNear()(api)
local function makeZoom()
return require("CameraZoom")

end
api.zoom=makeZoom()(api)
local function makeMemory()
return require("CameraMemory")

end
api.newMemory=makeMemory()
api.memory=api.newMemory(api)
local function makeMode()
return require("CameraMode")

end
api.mode=makeMode()(api)
local function makeLab()
return require("CameraLab")

end
api.lab=makeLab()(api)
local function makeSeat()
return require("CameraSeat")

end
api.seat=makeSeat()(api)
local function makeProps()
return require("CameraProps")

end
api.props=makeProps()(api)
local tools=makeTools()(api,makeHome()(api))
local observer, finish=makeObserver()(api,tools)
seatGate=api.seatGate
local update,stop=Nav.OnCoreTick,Nav.OnUnInitialize
function Nav:OnCoreTick(dt)
    update(self,dt)

    local cursor = holdingCursor and field(player, "bShowMouseCursor") == true
    local blocked = opening or (not cursor and (holdingCursor or field(player, "bShowMouseCursor")))
    api.photoActive=activeFlag
    api.propLens=stage==photoStage and not failed and not opening and lensManager or nil
    api.propWorld=api.propLens and world or nil
    api.allowHold=not failed and not detached and not (opening and opening.lens) and stage~=photoStage and stage~=observeStage
    api.seatSolid=seatSolid==true and not failed
    api.seatBackground=stage=="paused" and not opening and not detached and not failed
    observer(dt,blocked and "UI" or stage,profile,player,pawn,camera,cursor)
end
function Nav:OnUnInitialize(...)
    pcall(finish)
    return stop(self,...)
end
end
return Nav
