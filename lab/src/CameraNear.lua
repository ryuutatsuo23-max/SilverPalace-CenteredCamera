-- Local visibility policy for a confirmed eye view. The optional preview
-- may borrow one hidden mesh, but the original restore ledger stays here.
-- The view actor is a camera proxy, so owner-only visibility is unreliable.
return function(api)
    local field,call=api.field,api.call
    local changed={}
    local shadows,shadowStarts,shadowStops={},0,0
    local entry
    local owner,active,disabled=nil,false,false
    local starts,restores,count,peak,retries=0,0,0,0,0
    local phase,last="waiting","none"
    local motion,topSpeed,holds,retained="outside",0,0,false
    local candidates="eye candidates=unmeasured"
    local function classify(eligible)
        -- Count only components that actually participate in this eye view.
        -- The main mesh may include a face. Never infer that it is safe to
        -- reveal from a name alone. Do not retain labels or read mesh assets.
        local main,separate,other=0,0,0
        local parts={excluded={}}
        for mesh in pairs(eligible) do
            local label=api.meshLabel(mesh)
            local body,name=api.bodyPart(label)
            if not body then
                other=other+1
                parts.excluded[mesh]=true
            else
                local stem=name:gsub("_",""):gsub("%d+$","")
                if stem=="charactermesh" or stem=="mainbody" or stem=="mainbodymesh" then
                    main=main+1
                    parts.main=mesh
                else separate=separate+1 end
            end
        end
        if main==1 then entry=parts end
        return ("eye candidates=main %d other body %d excluded %d"):format(main,separate,other)
    end
    local function valid(obj) return call(obj,"IsValid")==true end
    -- A newly selected pawn may still be loading. Only an owned, visible
    -- mesh may start another eye session. Never borrow the outgoing rig.
    local function hasRig(pawn,visible)
        local main=field(pawn,"Mesh") or call(pawn,"GetMesh")
        if not visible and main and valid(main) and call(main,"GetOwner")==pawn then return true end
        local kind=api.cls("UMeshComponent")
        local list=kind and call(pawn,"K2_GetComponentsByClass",kind)
        local n=list and api.size(list)
        if type(n)~="number" or n<1 or n>32 or n%1~=0 then return false end
        for i=1,n do
            local m=api.item(list,i)
            if m and valid(m) and call(m,"GetOwner")==pawn and (not main or main==m)
                and field(m,"SetHiddenInGame") and field(m,"bOwnerNoSee")==false then
                local shown=field(m,"bVisible")
                if shown==nil then shown=call(m,"IsVisible") end
                if not visible or (shown==true and field(m,"bHiddenInGame")==false) then return true end
            end
        end
        return false
    end
    local function restore()
        active,retained,motion=false,false,"outside"
        entry=nil
        local headReady=api.body.finish()
        for mesh,who in pairs(changed) do
            -- A removed component or a new owner must never receive our
            -- restore. Do not propagate visibility to attached children.
            if not valid(mesh) or not valid(who) or call(mesh,"GetOwner")~=who then
                changed[mesh],shadows[mesh]=nil,nil
            else
                if shadows[mesh] then
                    if field(mesh,"bCastHiddenShadow")==true then call(mesh,"SetCastHiddenShadow",false) end
                    if field(mesh,"bCastHiddenShadow")==false then
                        shadows[mesh]=nil
                        shadowStops=shadowStops+1
                    end
                end
                if field(mesh,"bHiddenInGame")==true then call(mesh,"SetHiddenInGame",false,false) end
                if field(mesh,"bHiddenInGame")==false and not shadows[mesh] then
                    changed[mesh]=nil
                    restores=restores+1
                end
            end
        end
        if next(changed) or not headReady then
            disabled=true
            count=0
            for _ in pairs(changed) do count=count+1 end
            phase="restore pending"
            return
        end
        owner,count=nil,0
        phase=disabled and "disabled" or "outside"
    end
    local function leave(why)
        if owner then last=why end
        restore()
    end
    local function retry()
        if not active and (next(changed) or api.body.pendingRestore()) and retries<3 then
            retries=retries+1
            restore()
        end
    end
    local function hide(pawn)
        local kind=api.cls("UMeshComponent")
        local list=kind and call(pawn,"K2_GetComponentsByClass",kind)
        local n=list and api.size(list)
        if type(n)~="number" or n<1 or n>32 or n%1~=0 then return "mesh list unavailable" end
        local eligible={}
        for i=1,n do
            local mesh=api.item(list,i)
            local visible=field(mesh,"bVisible")
            if visible==nil then visible=call(mesh,"IsVisible") end
            if valid(mesh) and call(mesh,"GetOwner")==pawn and field(mesh,"bHiddenInGame")==false
                and field(mesh,"bOwnerNoSee")==false and visible==true then
                if not field(mesh,"SetHiddenInGame") then return "setter unavailable" end
                eligible[mesh]=pawn
            end
        end
        if not next(eligible) then return "no visible local meshes" end
        owner=pawn
        for mesh,who in pairs(eligible) do
            changed[mesh]=who
            call(mesh,"SetHiddenInGame",true,false)
            if field(mesh,"bHiddenInGame")~=true then return "hide rejected" end
            -- Preserve shadows of separate hidden parts where the game
            -- exposes a reversible setter. Never enable new shadow casters.
            if field(mesh,"CastShadow")==true and field(mesh,"bCastHiddenShadow")==false
                and field(mesh,"SetCastHiddenShadow") and call(mesh,"GetOwner")==pawn then
                shadows[mesh]=true
                call(mesh,"SetCastHiddenShadow",true)
                local enabled=field(mesh,"bCastHiddenShadow")
                if enabled==true then shadowStarts=shadowStarts+1
                elseif enabled==false then shadows[mesh]=nil end
            end
            count=count+1
        end
        local sampled,counts=pcall(classify,eligible)
        candidates=sampled and counts or "eye candidates=unavailable"
        active,phase,last=true,"eye view","entered"
        peak=math.max(count,peak)
        starts=starts+1
    end
    local function guard(o,v,cursor)
        local state=field(field(UE,"EWorldState"),"EWS_Normal")
        if not state or call(_SP.WorldStateSystem,"GetCurrentWorldState")~=state
            or _SP.GetWorld()~=o.world then return "world" end
        if not valid(o.pawn) or call(o.pc,"IsLocalController")~=true
            or field(o.pc,"Pawn")~=o.pawn then return "pawn" end
        local actorWorld=call(o.pawn,"GetWorld")
        if actorWorld and actorWorld~=o.world then return "owner world" end
        if field(o.pc,"bCinematicMode") or (field(o.pc,"bShowMouseCursor") and not cursor)
            or call(o.cam,"IsObserveCameraActive")~=false or field(o.cam,"bDialogueCameraActive")
            or call(o.pawn,"IsAiming")==true then return "special camera" end
        if not valid(o.manager) or field(o.manager,"PCOwner")~=o.pc
            or v.route~="proxy" or not valid(o.target) or o.route~="registry" then return "view guard" end
    end
    local function atEye(v,front,reach)
        -- The origin can still describe the underlying third-person shot.
        -- Check the final camera relative to the local pawn instead.
        -- Only an already extended Face view can use the extra bow clearance.
        local radius=active and front and reach and reach>62 and 78 or 64
        local extended=active and front and reach and reach>50 and v.back and v.lateral
            and v.back*v.back+v.lateral*v.lateral<=radius*radius
        return v.collision~="true" and v.fov and math.abs(v.fov-90)<=6
            and (extended or (v.back and math.abs(v.back)<=(active and 55 or 32)
            and v.lateral and math.abs(v.lateral)<=(front and active and 53 or 20)))
            and v.rise and math.abs(v.rise-60)<=32
    end
    local function sample(o,cursor,now,v,reach)
        if disabled then return end
        -- Cursor retention is a continuation only. Never start hiding a
        -- different pawn or acquire any new meshes while out of focus.
        if cursor and (not active or owner~=o.pawn) then
            if owner then leave("cursor handoff") end
            return
        end
        if owner and owner~=o.pawn then leave("changed pawn");return end
        if cursor and not retained then holds=holds+1 end
        retained=cursor==true
        motion=cursor and "cursor" or "unmeasured"
        local speed
        if not cursor then
            local velocity=call(o.pawn,"GetVelocity")
            local x,y=field(velocity,"X"),field(velocity,"Y")
            if type(x)=="number" and type(y)=="number" and math.abs(x)<100000 and math.abs(y)<100000 then
                speed=math.sqrt(x*x+y*y)
                motion=speed>3 and "moving" or "idle"
                topSpeed=math.max(topSpeed,speed)
            end
        end
        if active then
            local safe,ok=pcall(api.body.sample,changed,owner,cursor,entry,now,speed,v,reach)
            if not safe or not ok then leave("body guard") end
            return speed
        end
        local ok,why=pcall(hide,o.pawn)
        if not ok or why then
            disabled=true
            last=ok and why or "mesh error"
            restore()
        end
        return speed
    end
    return {
        sample=sample,leave=leave,retry=retry,hasRig=hasRig,
        guard=guard,atEye=atEye,available=function() return not disabled end,
        candidates=function() return candidates end,
        active=function() return active end,
        motion=function()
            return ("eye motion=%s peak speed=%.1f cursor holds=%d"):format(motion,topSpeed,holds)
        end,
        report=function()
            return ("first person=%s starts=%d hidden=%d peak=%d restored=%d retries=%d last=%s shadows=%d/%d"):format(
                phase,starts,api.body.full() and 0 or count-(entry and entry.skipped or 0)-(api.body.visible() and 1 or 0),
                peak,restores,retries,last,shadowStarts,shadowStops)
        end
    }
end
