-- Opt-in, session-only. Some decorations have no collision. Ask for the
-- placed static mesh class once per settled area and filter in small slices.
-- Never edit shared assets, multi-instance batches or visibility flags.
return function(api)
    local field,call=api.field,api.call
    local props={enabled=false,count=0}
    local held,skip={},{}
    local batch,anchor,settled,cache=nil,nil,nil,{}
    local lookup,nextQuery="idle",0
    local nextScan,lastPawn,lastWorld=0
    local status,lists,nearby,small,changes,restored,failures="Off",0,0,0,0,0,0
    local function valid(obj) return call(obj,"IsValid")==true end
    local function owned(m,h)
        return valid(m) and valid(h.owner) and call(m,"GetOwner")==h.owner
            and call(h.owner,"GetWorld")==h.world
    end
    local function release(keep)
        for m,h in pairs(held) do
            local ours=owned(m,h) and field(m,"DitherByCameraOption")==h.wrote
            local drop=not ours
            if not ours then
                skip[m]=true
            elseif not keep[m] then
                call(m,"SetDitherByCameraOption",h.old)
                if field(m,"DitherByCameraOption")==h.old then
                    restored,drop=restored+1,true
                else
                    failures,h.tries=failures+1,h.tries+1
                    drop=h.tries>=3
                    skip[m]=true
                end
            end
            if drop then held[m]=nil;props.count=props.count-1 end
        end
        for m in pairs(skip) do if not keep[m] then skip[m]=nil end end
    end
    local sweepState,lastClass="idle","-"
    local function resetSight()
        props.sweeps,props.hits,props.grouped,props.instances=0,0,0,0
        sweepState,lastClass="idle","-"
    end
    local bins
    local function resetBins(at)
        bins=at and {next=at+.25,kind=1,seen={},near={},status="waiting",queries=0} or nil
        props.containers,props.meshes,props.localMeshes,props.shared,props.singles=0,0,0,0,0
    end
    local function clear()
        resetBins()
        resetSight()
        lastWorld,lastPawn,nextScan=nil,nil,0
        batch,anchor,settled,cache=nil,nil,nil,{}
        props.path,props.examined,props.nearCount,props.small=0,0,0,0
        if props.count>0 then release({}) end
        skip={}
    end
    -- This flag affects the renderer, including objects without collision or
    -- an exposed mesh. Never persist it. Only a verified 1 -> 0 belongs to
    -- us. A missing variable may also read as zero on a shipping build.
    local render={state="idle",next=0,writes=0,restores=0,failed=0}
    local function readFlag()
        local k=field(UE,"UKismetSystemLibrary")
        local get=field(k,"GetConsoleVariableIntValue")
        local send=field(k,"ExecuteConsoleCommand")
        if not get then return end
        local ok,n=pcall(get,"r.DitherByCamera")
        if ok and (n==0 or n==1) then return n,send end
    end
    local function localView(w)
        local ok,world,pc=pcall(function()
            local current=_SP.GetWorld()
            if current and (not w or current==w) then
                return current,UE.UGameplayStatics.GetPlayerController(current,0)
            end
        end)
        if ok and world and valid(pc) and call(pc,"IsLocalController")==true then return world,pc end
    end
    local function retire(now)
        if not props.renderHeld or (now and now<render.retry) then return end
        local n,send=readFlag()
        props.flag=n
        if n==1 then
            -- Someone else already changed it, or the test was rejected.
            props.renderHeld=false
            render.state="released"
            return
        end
        local w,pc=localView()
        if n==0 and send and w then
            pcall(send,w,"r.DitherByCamera 1",pc)
            props.flag=readFlag()
            if props.flag==1 then
                props.renderHeld=false
                render.restores=render.restores+1
                render.state="restored"
                return
            end
        end
        render.state="restore pending"
        render.retry=(now or 0)+1
        render.failed=render.failed+1
        if render.failed>=3 then
            props.renderHeld=false
            render.state,render.block="restart game",true
        end
    end
    local function renderer(now,w)
        if props.renderHeld and render.state=="restore pending" then
            retire(now)
            return true
        end
        if render.block then return false end
        if props.renderHeld and now<render.next then return true end
        local n,send=readFlag()
        props.flag=n
        if props.renderHeld then
            if n==0 then
                render.state,render.next="confirmed",now+.5
                return true
            end
            if n==nil then
                retire(now)
                render.block=true
                return props.renderHeld
            end
            -- Do not fight the engine if it rejected or undid the change.
            props.renderHeld=false
            render.state,render.block="declined",true
            return false
        end
        if n~=1 or not send then
            render.state,render.block=n==0 and "zero or absent" or "unavailable",true
            return false
        end
        local world,pc=localView(w)
        if not world then return true end
        render.failed,render.retry=0,0
        render.writes=render.writes+1
        props.renderHeld=true
        pcall(send,world,"r.DitherByCamera 0",pc)
        props.flag=readFlag()
        render.state=props.flag==0 and "confirmed" or "checking"
        render.next=now+.4
        return true
    end
    function props.set(on)
        if not on then retire() end
        if not props.renderHeld and render.state~="restart game" then
            render.block=false
            if on then render.state,props.flag="waiting",nil end
        end
        props.enabled=on
        status=on and "Waiting for a view" or "Off"
        clear()
        lookup,nextQuery="idle",0
    end
    function props.close()
        props.set(false)
        for i=1,2 do
            if props.count>0 then clear() end
            retire()
        end
    end
    function props.hint()
        if render.state=="restart game" then return "Reset failed / restart game" end
        if render.state=="restore pending" then return "Restoring scene fade" end
        if not props.enabled then return "Right tests scene-wide fade" end
        if render.state=="confirmed" then return "Renderer 0 / Left restores" end
        if render.state=="checking" then return "Checking renderer" end
        if render.block and props.count==0 then return "Mesh only / Left off" end
        if props.count>0 then return ("Active on %d / Left off"):format(props.count) end
        return status
    end
    function props.report()
        return ("props=%s status=%s lists=%d nearby=%d small=%d active=%d changed=%d restored=%d failures=%d"):format(
            props.enabled and "On" or "Off",status,lists,nearby,small,props.count,changes,restored,failures)
            ..(" source=%s checked=%d local=%d view=%d"):format(lookup,props.examined or 0,props.nearCount or 0,props.path or 0)
            ..(" sight=%s sweeps=%d hits=%d grouped=%d instances=%d"):format(sweepState,
                props.sweeps or 0,props.hits or 0,props.grouped or 0,props.instances or 0).." sample="..lastClass
            ..(" groups=%s queries=%d actors=%d components=%d localMeshes=%d shared=%d singles=%d"):format(
                bins and bins.status or "idle",bins and bins.queries or 0,props.containers or 0,
                props.meshes or 0,props.localMeshes or 0,props.shared or 0,props.singles or 0)
            ..(" renderer=%s flag=%s owned=%d requests=%d resets=%d"):format(render.state,
                props.flag or "-",props.renderHeld and 1 or 0,render.writes,render.restores)
    end
    local function point(p)
        return p and type(field(p,"X"))=="number" and type(field(p,"Y"))=="number" and type(field(p,"Z"))=="number"
    end
    local function close(p,q,limit)
        if not point(p) or not point(q) then return false end
        local x,y,z=p.X-q.X,p.Y-q.Y,p.Z-q.Z
        return x*x+y*y+z*z<=(limit or 420)^2
    end
    -- GetAllActorsOfClass uses the same native class lookup as the NPC
    -- driver. Never fall back to AActor. Drop the array once filtered and
    -- recheck every cached mesh's owner, bounds and world before each use.
    local function placed(now,w,center)
        if not point(center) then return end
        if not anchor or not close(center,anchor,settled and 30 or 150) then
            anchor={X=center.X,Y=center.Y,Z=center.Z}
            settled,batch,cache=now+.25,nil,{}
            resetBins(now)
            props.examined,props.nearCount=0,0
            lookup="settling"
        end
        if not settled or now<settled or now<nextQuery then return end
        settled,nextQuery=nil,now+3
        local kind=api.cls("AStaticMeshActor")
        local query=field(UE.UGameplayStatics,"GetAllActorsOfClass")
        if not kind or not query then lookup="unavailable";return end
        local ok,items=pcall(query,w,kind)
        if not ok or not items then lookup="query failed";return end
        local n=api.size(items)
        if type(n)~="number" or n<0 or n>8192 then lookup="population limit";return end
        lookup=n==0 and "empty" or "reading"
        if n>0 then batch={items=items,n=n,index=1,last=now,found={}} end
    end
    local function advance(now)
        local q=batch
        if not q or now<q.last then return end
        q.last=now+.025
        for i=q.index,math.min(q.n,q.index+95) do
            local a=api.item(q.items,i)
            if a and valid(a) and close(call(a,"K2_GetActorLocation"),anchor,620) then
                q.found[#q.found+1]=a
            end
            props.examined=i
            if #q.found>=64 or i==q.n then
                cache,batch=q.found,nil
                props.nearCount,lookup=#cache,"placed"
                nextScan=0
                return
            end
        end
        q.index=q.index+96
    end
    local function bounds(m,owner)
        local b=field(m,"Bounds") or call(m,"GetBounds")
        if b and field(b,"SphereRadius") then return field(b,"Origin"),field(b,"SphereRadius") end
        local get=field(UE.UKismetSystemLibrary,"GetComponentBounds")
        if get then
            local ok,origin,_,radius=pcall(get,m)
            if ok and origin and type(radius)=="number" then return origin,radius end
            if field(UE,"FVector") then
                ok,origin,_,radius=pcall(get,m,UE.FVector(0,0,0),UE.FVector(0,0,0),0)
                if ok and origin and type(radius)=="number" then return origin,radius end
            end
        end
        -- Some bindings expose only the placed actor's box. Include parts
        -- without collision and use the enclosing radius, never just one axis.
        if api.className(owner)~="StaticMeshActor" then return end
        local box=field(owner,"GetActorBounds")
        if box then
            local ok,origin,e=pcall(box,owner,false)
            if ok and point(origin) and point(e) and e.X>=0 and e.Y>=0 and e.Z>=0 then
                return origin,math.sqrt(e.X^2+e.Y^2+e.Z^2)
            end
        end
    end
    local function overlap(w,p,c,kind)
        local types=UE.TArray(0)
        types:Add(UE.EObjectTypeQuery.ObjectTypeQuery1)
        types:Add(UE.EObjectTypeQuery.ObjectTypeQuery2)
        local ignore,out=UE.TArray(UE.AActor),UE.TArray(UE.UPrimitiveComponent)
        ignore:Add(p)
        local a,b=UE.UKismetSystemLibrary.SphereOverlapComponents(w,c,270,types,kind,ignore,out)
        if a==false or b==false then return {} end
        if a and a~=true then return a end
        if b and b~=true then return b end
        return out
    end
    -- Trace visibility and camera channels separately. A multi-trace can
    -- return false for no blocking hit while still returning overlap hits.
    local function sweep(w,p,eye,aim,channel)
        local ignore=UE.TArray(UE.AActor)
        local ok,out=pcall(UE.TArray,UE.FHitResult)
        if not ok or not out then out=UE.TArray(UE.FHitResult()) end
        ignore:Add(p)
        local a,b=UE.UKismetSystemLibrary.SphereTraceMulti(w,eye,aim,32,channel,false,
            ignore,UE.EDrawDebugTrace.None,out,true)
        if a and a~=true then return a end
        if b and b~=true then return b end
        return out
    end
    local function sight(w,p,lens,manager,center,visit,hit)
        sweepState="unavailable"
        if not (field(UE.UKismetSystemLibrary,"SphereTraceMulti") and UE.FHitResult
            and UE.ETraceTypeQuery and UE.EDrawDebugTrace and UE.EDrawDebugTrace.None~=nil
            and valid(manager)) then return end
        local eye=call(manager,"GetCameraLocation")
        if not close(eye,center,1400) then return end
        local aim
        if lens then
            local rotation=call(manager,"GetCameraRotation")
            local x,y=field(rotation,"Pitch"),field(rotation,"Yaw")
            if not (type(x)=="number" and type(y)=="number" and math.abs(x)<=360 and math.abs(y)<=360) then return end
            x,y=math.rad(x),math.rad(y)
            local length=380*math.cos(x)
            aim=UE.FVector(eye.X+length*math.cos(y),eye.Y+length*math.sin(y),eye.Z+380*math.sin(x))
        else
            aim=UE.FVector(center.X,center.Y,center.Z+50)
        end
        sweepState="binding"
        for _,name in ipairs({"TraceTypeQuery1","TraceTypeQuery2"}) do
            local channel=field(UE.ETraceTypeQuery,name)
            if channel~=nil then
                local ok,hits=pcall(sweep,w,p,eye,aim,channel)
                if ok and hits then
                    local read,n=pcall(visit,hits,16,hit)
                    if read and n then
                        props.sweeps=props.sweeps+1
                        props.hits=props.hits+math.min(n,16)
                        sweepState="ready"
                    end
                end
            end
        end
    end
    -- A table, flower bed or decorative group can own several meshes.
    -- Restrict grouped props to known scenery, never arbitrary game actors.
    local function scenery(owner)
        local name=api.className(owner)
        if name=="StaticMeshActor" then return true end
        if name=="Actor" or name=="LevelInstance" or name=="PackedLevelActor" then return true end
        return type(name)=="string" and (name:match("^BP_Decoration_") or name:match("^BP_Flower_")
            or name:match("^BP_Furniture_") or name:match("^BP_Planter_"))
    end
    -- Unlike a placed actor, a packed actor can have its pivot far from
    -- every visible part. Discover components by class, without requiring
    -- collision, and test their own world bounds. Never query AActor.
    local classes={"APackedLevelActor","AInstancedFoliageActor","ALevelInstance","AISMPartitionActor"}
    local function instanced(name)
        return name=="InstancedStaticMeshComponent" or name=="HierarchicalInstancedStaticMeshComponent"
            or name=="FoliageInstancedStaticMeshComponent"
    end
    local function container(a)
        local name=api.className(a)
        if name=="PackedLevelActor" or name=="LevelInstance" or name=="InstancedFoliageActor"
            or name=="ISMPartitionActor" then return true end
        -- Packed Level Blueprints use generated class names. A name alone
        -- cannot establish that an arbitrary blueprint is packed scenery.
        if type(name)=="string" and name:match("_C$") then
            local kind=api.cls("APackedLevelActor")
            return kind and call(a,"IsA",kind)==true
        end
    end
    local function finishBins(q,state)
        q.actors,q.parts,q.owner,q.seen,q.done,q.status=nil,nil,nil,nil,true,state
    end
    local function queryBins(q,w,now)
        local get=field(UE.UGameplayStatics,"GetAllActorsOfClass")
        if not get then return finishBins(q,"unavailable") end
        while classes[q.kind] do
            local kind=api.cls(classes[q.kind])
            q.kind=q.kind+1
            if kind then
                q.next=now+.45
                local ok,list=pcall(get,w,kind)
                local n=ok and list and api.size(list)
                if type(n)=="number" and n>=0 and n<=2048 then
                    q.queries=q.queries+1
                    q.actors,q.at,q.n=list,1,n
                else q.incomplete=true end
                return
            end
        end
        finishBins(q,q.incomplete and "partial" or q.queries>0 and "done" or "unavailable")
    end
    local function remember(q,m)
        if not valid(q.owner) or not valid(m) or call(m,"GetOwner")~=q.owner then return end
        local name=api.className(m)
        if name~="StaticMeshComponent" and not instanced(name) then return end
        local center,radius=bounds(m,q.owner)
        if not point(center) or type(radius)~="number" or not (radius>0) then return end
        -- Allow for movement within the anchor. Only the live 420-unit
        -- check below can authorize a write. Count nearby shared instances
        -- for diagnostics without changing an entire planter or street.
        if not close(center,anchor,radius+570) then return end
        if instanced(name) then
            local n=call(m,"GetInstanceCount")
            if n~=1 then
                if type(n)=="number" and n>1 and n<=4096 then
                    local sphere=UE.FVector(anchor.X,anchor.Y,anchor.Z)
                    local ids=call(m,"GetInstancesOverlappingSphere",sphere,420,true)
                    local nearbyCount=ids and api.size(ids)
                    if type(nearbyCount)=="number" and nearbyCount>0 then props.shared=props.shared+1 end
                end
                return
            end
        end
        if radius>140 or not close(center,anchor,570) then return end
        q.near[#q.near+1]={owner=q.owner,mesh=m}
        props.localMeshes=#q.near
    end
    local function advanceBins(now,w)
        local q=bins
        if not q or q.done or settled or now<(q.resume or 0) then return end
        if not q.actors then
            if now<q.next then return end
            q.status="reading"
            queryBins(q,w,now)
            return
        end
        q.resume=now+.025
        local kind=api.cls("UStaticMeshComponent")
        if not kind then return finishBins(q,"unavailable") end
        for i=1,24 do
            if props.meshes>=12288 or #q.near>=48 or props.containers>=1024 then
                return finishBins(q,"limit")
            end
            if q.parts then
                local m=api.item(q.parts,q.part)
                props.meshes=props.meshes+1
                remember(q,m)
                q.part=q.part+1
                if q.part>q.total then q.parts,q.owner=nil,nil end
            elseif q.at<=q.n then
                local a=api.item(q.actors,q.at)
                q.at=q.at+1
                if valid(a) and not q.seen[a] and container(a) and call(a,"GetWorld")==w then
                    q.seen[a]=true
                    props.containers=props.containers+1
                    local list=call(a,"K2_GetComponentsByClass",kind) or call(a,"GetComponentsByClass",kind)
                    local n=list and api.size(list)
                    if type(n)~="number" or n<0 or n>4096 then q.incomplete=true
                    elseif n>0 then q.parts,q.part,q.total,q.owner=list,1,n,a end
                    return
                end
            else
                q.actors=nil
                return
            end
        end
    end
    local function scan(w,p,sys,lens,now,manager)
        resetSight()
        local options,kind=UE.EDitherByCameraOption,api.cls("UStaticMeshComponent")
        local center=call(p,lens and "GetCameraLocation" or "K2_GetActorLocation")
        lists,nearby,small,props.small,props.singles=0,0,0,0,0
        if not kind or not center or not options or options.ForceOff==nil or options.FollowMesh==nil
            or options.ForceOn==nil or options.ForceOff==options.FollowMesh or options.ForceOff==options.ForceOn then
            status="Mesh API unavailable";return release({})
        end
        local keep,seen={},{}
        local function consider(m)
            if not m or seen[m] or not valid(m) then return end
            seen[m]=true
            local name=api.className(m)
            local single=instanced(name)
            if single then
                props.instances=props.instances+1
                if call(m,"GetInstanceCount")~=1 then return end
            elseif name~="StaticMeshComponent" then return end
            local owner=call(m,"GetOwner")
            if not valid(owner) or owner==p or call(owner,"GetWorld")~=w
                or not (scenery(owner) or container(owner)) or call(owner,"GetAttachParentActor")
                or field(owner,"bHidden")==true or field(m,"bVisible")==false
                or field(m,"bHiddenInGame")==true or field(m,"bOwnerNoSee")==true then return end
            local origin,radius=bounds(m,owner)
            if type(radius)~="number" or not (radius>0 and radius<=140)
                or not close(origin or call(m,"K2_GetComponentLocation"),center) then return end
            if api.className(owner)~="StaticMeshActor" then props.grouped=props.grouped+1 end
            if single then props.singles=props.singles+1 end
            small=small+1
            keep[m]=true
            if held[m] or skip[m] or props.count>=24 then return end
            local old=field(m,"DitherByCameraOption")
            if (old~=options.FollowMesh and old~=options.ForceOn) or not field(m,"SetDitherByCameraOption") then return end
            local h={world=w,owner=owner,old=old,wrote=options.ForceOff,tries=0}
            held[m]=h;props.count=props.count+1
            call(m,"SetDitherByCameraOption",h.wrote)
            if field(m,"DitherByCameraOption")==h.wrote then changes=changes+1
            else failures=failures+1;skip[m]=true;held[m]=nil;props.count=props.count-1 end
        end
        local function visit(items,limit,fn)
            if not items then return end
            local n=api.size(items)
            for i=1,math.min(n,limit) do fn(api.item(items,i)) end
            return n
        end
        local collision=field(field(sys,"CoreModule"),"CollisionModule")
        local groups,budget={},6
        local function actor(a)
            if not field(a,"GetClass") then a=call(a,"Get") end
            if not valid(a) or a==p or groups[a] or not scenery(a) or call(a,"GetWorld")~=w then return end
            groups[a]=true
            if api.className(a)=="StaticMeshActor" then
                local m=field(a,"StaticMeshComponent") or call(a,"GetComponentByClass",kind) or field(a,"RootComponent")
                if m and call(m,"GetOwner")==a then consider(m) end
            elseif budget>0 and not call(a,"GetAttachParentActor") and field(a,"bHidden")~=true then
                budget=budget-1
                local components=call(a,"K2_GetComponentsByClass",kind)
                pcall(visit,components,16,function(m)
                    if call(m,"GetOwner")==a then consider(m) end
                end)
            end
        end
        local function hit(result)
            local m=field(result,"Component") or call(result,"GetComponent")
            if not field(m,"GetClass") then m=call(m,"Get") end
            local a=field(result,"Actor") or call(result,"GetActor")
            if not valid(m) then
                -- Some builds only expose the weak references as outputs
                -- ten and eleven of the engine's Break Hit Result node.
                local split=field(UE.UKismetSystemLibrary,"BreakHitResult")
                if split then
                    local ok,_,_,_,_,_,_,_,_,_,owner,component=pcall(split,result)
                    if ok then a,m=owner or a,component end
                end
            end
            if valid(m) then
                a=call(m,"GetOwner")
                if lastClass=="-" and valid(a) and a~=p then
                    local name=api.className(a)
                    if type(name)=="string" and name:match("^[%w_]+$") then lastClass=name:sub(1,64) end
                end
                consider(m)
            end
            actor(a)
        end
        if not pcall(sight,w,p,lens,manager,center,visit,hit) then sweepState="unavailable" end
        for _,name in ipairs({"ActorsNeedDitherBody","ActorsNeedDitherArm"}) do
            local list=field(collision,name)
            if list and field(list,"ToArray") and not field(list,"Get") then list=call(list,"ToArray") end
            local ok,n=pcall(visit,list,24,actor)
            if ok and n then lists=lists+n end
        end
        local ok,items=pcall(overlap,w,p,center,kind)
        local read,n=pcall(visit,ok and items,80,function(m)
            consider(m)
            if valid(m) then actor(call(m,"GetOwner")) end
        end)
        nearby=read and n or -1
        if not pcall(placed,now,w,center) then lookup="query error";settled=nil end
        for _,a in ipairs(cache) do actor(a) end
        if bins then
            for _,entry in ipairs(bins.near) do
                if call(entry.mesh,"GetOwner")==entry.owner then consider(entry.mesh) end
            end
        end
        props.small=small
        release(keep)
        status=small>0 and "No adjustable fade" or (batch or settled or (bins and not bins.done)) and "Checking nearby props"
            or nearby<0 and lists==0 and "No local mesh readings" or "No small objects nearby"
    end
    function props.tick(now,p,sys,lens,manager)
        if not props.enabled and props.count==0 and not props.renderHeld then return end
        local w=p and call(p,"GetWorld")
        if lens and lens==p then
            if w and w~=api.propWorld then p=nil else w=api.propWorld end
        end
        if p~=lastPawn or w~=lastWorld then clear() end
        if not props.enabled or not w or not valid(p) then
            retire(now)
            if props.count>0 then clear() end
            if props.enabled then status="Paused" end
            return
        end
        props.path=lens and 2 or 1
        if renderer(now,w) then
            lastPawn,lastWorld=p,w
            status=render.state
            return
        end
        if batch and not pcall(advance,now) then batch=nil;lookup="array error" end
        if bins and not bins.done and not pcall(advanceBins,now,w) then finishBins(bins,"binding error") end
        if now<nextScan then return end
        lastPawn,lastWorld,nextScan=p,w,now+.20
        if not pcall(scan,w,p,sys,lens,now,manager) then
            props.close();status="Mesh lookup failed";failures=failures+1
        end
    end
    return props
end
