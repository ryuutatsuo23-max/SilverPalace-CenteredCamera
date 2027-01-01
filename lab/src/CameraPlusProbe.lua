-- Camera+ V6.18 Aurora capability check. Receives the existing fade driver's
-- validated context. On-foot tuning uses temporary camera requests.
-- No preset is written at runtime.
return function(api,tools)
    local field, call, cls = api.field, api.call, api.cls
    local output = "DragoHorse_CameraPlusSurvey.txt"
    local function slot(n)
        return {target=n, up=0, down=0, maps="pending", view="pending", boom="pending",
                body="pending", axis="?", buttons="?", source="none", visits=0,
                response="no complete scroll sample"}
    end
    local slots = {foot=slot(320), mount=slot(480), unknown=slot(0)}
    local elapsed, nextSave, nextView, nextDetail = 0, 0, 0, 0
    local nextRegistry=0
    local previous, active, lastText, keys, fault, wideView, flightView
    local nextKeys, priorView, burst = 0, nil, nil
    local lastManager,lastTarget,lastCamera,lastController
    local function clearSample()
        priorView,burst=nil,nil
        lastManager,lastTarget,lastCamera,lastController=nil,nil,nil,nil
    end
    local current = "waiting"
    local exitSource,exitCount="none",0
    local function finite(n)
        return type(n)=="number" and n==n and math.abs(n)<1000000
    end
    local function num(n)
        return finite(n) and ("%.1f"):format(n) or "?"
    end
    -- The visibility driver releases the pawn on a world-state pause.
    -- Re-resolve the local owner before allowing seat controls. Interactive also
    -- covers other actions. Only a named chair gets the Seated label.
    local nextSeat,seatEntries,seatLast=0,0,"none"
    local quietSince,quietOwner,quietPawn,quietWorld
    local function seatCheck(pc,retain)
        local state=call(field(_SP,"WorldStateSystem"),"GetCurrentWorldState")
        api.seatWorld=state
        local interactive=field(field(UE,"EWorldState"),"EWS_Interactive")
        if interactive==nil or state~=interactive then return false,"world "..num(state) end
        local w=_SP.GetWorld()
        local actor=field(pc,"Pawn")
        local system=field(_SP,"CameraSystem")
        if not w or UE.UGameplayStatics.GetPlayerController(w,0)~=pc
            or call(pc,"IsValid")~=true or call(pc,"IsLocalController")~=true
            or call(actor,"IsValid")~=true or call(actor,"GetWorld")~=w
            or field(pc,"bCinematicMode") or (not retain and field(pc,"bShowMouseCursor"))
            or field(system,"bDialogueCameraActive") or call(system,"IsObserveCameraActive")~=false
            or call(actor,"IsAiming")==true then return false,"blocked" end
        local sit=field(field(UE,"ECharacterInteractionState"),"SitChair")
        -- A missing binding or a successful empty read differs from a
        -- failed call. Never promote a getter exception to an interaction.
        local getter=field(actor,"GetCharacterInteractionState")
        local readable,value=true,nil
        if getter then
            readable,value=pcall(getter,actor)
            if not readable then value=nil end
        end
        value=value or field(actor,"CharacterInteractionState")
            or call(actor,"GetCharacterInteractionState_CPP") or call(pc,"GetPlayerInteractionState")
        if value==nil then
            local roles=field(_SP,"RoleManagerSystem")
            value=call(roles,"GetCharacterInteractionState") or call(roles,"GetCharacterInteractionState_CPP")
                or call(roles,"GetPlayerInteractionState")
        end
        if sit~=nil and value==sit then return true,"SitChair" end
        local posture=field(field(actor,"PostureComp"),"NameOfCurrentPosture")
        local name=type(posture)=="string" and posture or call(posture,"ToString")
        if name=="ChairLoop" or name=="ChairLoopPerform" then return true,name end
        -- Survey 40 on the S.T.A.T.S. sofa exposed Interactive and
        -- SitChair's enum but neither a current value nor a posture.
        -- Offer keyboard settings on explicit Home after a stable local
        -- interaction. Only the separate steep-view check may request visibility.
        if sit~=nil and value==nil and posture==nil then
            if not readable then return false,"interaction read failed" end
            if field(actor,"IsAiming") and call(actor,"IsAiming")~=false then
                return false,"aim read failed"
            end
            return "interaction","local interaction",actor,w
        end
        return false,"interactive state "..num(value).." sit "..num(sit).." posture "..(name and "other" or "?")
    end
    local seatOwner,seatActor,seatMap,seatSystem
    local protected,started,wasSolid=0,0,false
    local seatManager,seatTarget
    function api.seatGate(w,pc,actor,cam,retain)
        if fault or not (api.seated or api.interaction) or not actor or actor~=seatActor
            or pc~=seatOwner or w~=seatMap or cam~=seatSystem then return false end
        local mgr=field(pc,"PlayerCameraManager")
        local target=call(pc,"GetViewTarget")
        -- Cursor visibility can mean focus loss OR a menu. Never start a
        -- request here. Retain only the same active interaction and lens.
        if retain then
            if not api.seatSolid or not mgr or mgr~=seatManager or not target or target~=seatTarget
                or call(mgr,"IsValid")~=true or call(target,"IsValid")~=true
                or field(pc,"bShowMouseCursor")~=true then return false end
        else
            seatManager,seatTarget=mgr,target
        end
        local result=seatCheck(pc,retain)
        if api.seated then return result==true end
        -- A generic interaction can also be a non-seat. Require the exact
        -- same stable local owner plus a steep view from below. Release
        -- early on return to eye level. Do not depend on tracing or Home.
        if result~="interaction" then return false end
        local pitch=field(call(mgr,"GetCameraRotation"),"Pitch")
        return finite(pitch) and pitch>=(api.seatSolid and 30 or 40) and pitch<=90.1
    end
    local function seatFrame(pc,eligible,background)
        api.seatCursor=false
        -- A visible cursor can be Alt+Tab or a menu. Keep the existing
        -- shot only for its original, still-valid local interaction.
        -- Never poll keys, open a panel or submit a new handle in this path.
        if background and pc and pc==seatOwner and (api.seated or api.interaction)
            and field(pc,"bShowMouseCursor")==true and seatActor==field(pc,"Pawn")
            and seatSystem==field(_SP,"CameraSystem") and seatMap==_SP.GetWorld() then
            local ok,result=pcall(seatCheck,pc,true)
            if ok and ((api.seated and result==true) or (api.interaction and result=="interaction"))
                and tools.sameSeat(pc) then
                if not api.wasSeatCursor then tools.hideSeat("seat cursor") end
                api.seatCursor,api.wasSeatCursor=true,true
                if api.seatSolid then protected=protected+1 end
                tools.seatedLens(pc,elapsed)
                return
            end
        end
        if not eligible then tools.seatedLens(nil) end
        if not eligible and api.seatSolid and pc and field(pc,"bShowMouseCursor")==true then
            -- The driver revalidated this exact seat this tick. Visibility
            -- alone continues. Drop the panel and do not read any keys.
            if not api.wasSeatCursor then tools.dismiss();tools.pause("seat cursor") end
            api.seatCursor,api.wasSeatCursor=true,true
            protected=protected+1
            return
        end
        api.wasSeatCursor=nil
        local active,interactive=false,false
        if eligible and pc then
            if not api.seated and not api.interaction and elapsed<nextSeat then return end
            nextSeat=elapsed+.2
            local ok,found,why,actor,w=pcall(seatCheck,pc)
            active=ok and found==true
            seatLast=ok and why or "unavailable"
            if not ok then api.seatWorld=nil end
            if ok and found=="interaction" then
                if pc~=quietOwner or actor~=quietPawn or w~=quietWorld then
                    quietSince,quietOwner,quietPawn,quietWorld=elapsed,pc,actor,w
                end
                interactive=elapsed-quietSince>=.45
            else quietSince,quietOwner,quietPawn,quietWorld=nil,nil,nil,nil end
        else
            api.seatWorld=nil
            nextSeat=0
            quietSince,quietOwner,quietPawn,quietWorld=nil,nil,nil,nil
        end
        if active and not api.seated then seatEntries=seatEntries+1 end
        if (not active and api.seated) or (not interactive and api.interaction) then
            tools.pause("left interaction")
            nextSeat=0
        end
        -- Do not auto-open a previously requested panel in an unidentified
        -- interaction, or carry that panel back into exploration.
        if interactive~=(api.interaction==true) then tools.dismiss() end
        api.seated,api.interaction=active,interactive
        if active or interactive then
            seatOwner,seatActor,seatMap,seatSystem=pc,field(pc,"Pawn"),_SP.GetWorld(),field(_SP,"CameraSystem")
            if api.seatSolid then
                protected=protected+1
                if not wasSolid then started=started+1 end
            end
            tools.seatedLens(pc,elapsed)
            tools.frame(pc,elapsed,false,true)
        else
            if eligible then tools.seatedLens(nil) end
            seatOwner,seatActor,seatMap,seatSystem=nil,nil,nil,nil
            seatManager,seatTarget=nil,nil
        end
        wasSolid=api.seatSolid
    end
    local liveHeight
    local peakGap=0
    local function save(force,exploring)
        if not force and elapsed<nextSave then return end
        nextSave=elapsed+2
        local lines={"Camera+ V6.18 Aurora survey 53", "camera=transitions and seat controls, Censor Remover 0.3.3 integrated",
                     "state="..(api.pauseKind and "paused" or current), "wheel counts are observations; targets are simulated"}
        lines[#lines+1]=("wheel exit=signals %d last %s"):format(exitCount,exitSource)
        for _,id in ipairs({"foot","mount","unknown"}) do
            local s=slots[id]
            lines[#lines+1]=("%s in=%d out=%d simulated=%d axis=%s buttons=%s source=%s"):format(
                id,s.up,s.down,s.target,s.axis,s.buttons,s.source)
            lines[#lines+1]=id.." view "..s.view
            lines[#lines+1]=id.." maps "..s.maps
            lines[#lines+1]=id.." body "..s.body
            lines[#lines+1]=id.." components "..s.boom
            lines[#lines+1]=id.." visits="..s.visits.." last scroll "..s.response
        end
        if wideView then lines[#lines+1]="mount FOV >= 100 "..wideView end
        if flightView then lines[#lines+1]="mount steady 115 deg signature "..flightView end
        lines[#lines+1]=("seat check=%s entries %d last %s"):format(
            api.seated and "seated" or api.interaction and "interaction" or "inactive",seatEntries,seatLast)
        lines[#lines+1]=("seat protection=%s starts=%d ticks=%d"):format(api.seatSolid and "requested" or "idle",started,protected)
        lines[#lines+1]="seat cursor="..(api.seatCursor and "retained" or "no")
        lines[#lines+1]=api.seat.report()
        lines[#lines+1]=api.props.report()
        lines[#lines+1]=("input gap ms=%d"):format(math.ceil(peakGap*1000))
        lines[#lines+1]=("height readback=%s carried=%d retried=%d"):format(
            type(liveHeight)=="number" and ("%.3f"):format(liveHeight) or "-",api.eyeCarry or 0,api.eyeRetry or 0)
        lines[#lines+1]=api.seat.preference().." sprint proofs="..(api.sprintLandings or 0).." quick mounts="..(api.quickMounts or 0)
        lines[#lines+1]=("exploration holds=focus %d menu %d fallbacks %d portrait returns %d outdoor restores %d last=%s"):format(
            api.focusHolds or 0,api.menuHolds or 0,api.pauseFallbacks or 0,api.portraitReturns or 0,
            api.outdoorRestores or 0,api.holdReason or "none")
        tools.report(lines,exploring and current=="foot")
        local text=table.concat(lines,"\n")
        if text~=lastText then
            local ok,done=pcall(api.write,output,text)
            if ok and done then lastText=text end
        end
    end

    local function key(name)
        local k=field(field(UE,"EKeys"),name)
        if k then return k end
        local ok,created=pcall(function()
            local value=UE.FKey()
            value.KeyName=name
            return value
        end)
        if ok then return created end
    end
    local function wheel(pc,s,profile,pawn,cam)
        if not keys or (elapsed>=nextKeys and s.source=="none") then
            keys={key("MouseWheelAxis"),key("MouseScrollUp"),key("MouseScrollDown")}
            nextKeys=elapsed+8
        end
        local fallback=(profile=="foot" or profile=="mount") and api.mode.wheelFallback()
        if profile=="mount" and fallback~="regular" then fallback=nil end
        if fallback=="regular" then
            -- The fade driver can remain active during a special view.
            -- Never keep a second wheel reader running there.
            local normal=field(field(UE,"EWorldState"),"EWS_Normal")
            if not normal or call(_SP.WorldStateSystem,"GetCurrentWorldState")~=normal
                or field(pc,"bCinematicMode") or field(cam,"bDialogueCameraActive")
                or call(cam,"IsObserveCameraActive")~=false or call(pawn,"IsAiming")==true then
                fallback=nil
            end
        end
        local dir,count,opposite=api.zoom.poll(pc,keys,s,elapsed,fallback)
        if not dir then return end
        -- Opposite pulses can share a navigation frame in ordinary zoom.
        -- Record both sides without dispatching a synthetic reversal.
        if opposite then
            if dir=="in" then s.down=s.down+opposite else s.up=s.up+opposite end
        end
        local n=dir=="in" and 1 or -1
        if n>0 then s.up=s.up+count else s.down=s.down+count end
        if profile=="unknown" then return end
        -- Normal wheel ladder from main-v6.lua. This is diagnostic arithmetic only.
        local floor=profile=="mount" and 200 or 40
        for _=1,count-(opposite or 0) do
            local step=(s.target>200 or (s.target==200 and n<0)) and 40 or 20
            s.target=math.max(floor,math.min(800,s.target+(n>0 and -step or step)))
        end
        return dir,count-(opposite or 0),profile=="foot" and fallback=="regular"
    end

    local function component(pawn,name)
        local kind=cls(name)
        if not kind then return end
        local comp=call(pawn,"GetComponentByClass",kind)
        if comp then return comp end
        local list=call(pawn,"K2_GetComponentsByClass",kind)
        if list and (api.size(list) or 0)>0 then return api.item(list,1) end
    end
    -- Same sanity envelope as Camera::sane() in camera.cpp. A readable
    -- zero-filled default struct is not a usable zoom preset.
    local function validShot(shot)
        local length=field(shot,"SpringLength")
        local y=field(field(shot,"SocketOffset"),"Y")
        return finite(length) and length>0 and length<=5000 and finite(y) and math.abs(y)<500
    end
    local function inspect(map)
        local n=api.size(map,true)
        if not finite(n) or n<0 or n>96 or n%1~=0 then return "unavailable" end
        if n==0 then return "empty" end
        local read,wrapped,ladder,bad,zoomCount,special=0,0,0,0,0,0
        local typed,explore,speed,opaque,shots,alt,byKey=0,0,0,0,0,0,0
        local function visit(entry)
            read=read+1
            local payload=field(entry,"EPConfig_V2")
            if payload then wrapped=wrapped+1 end
            local cfg=payload or entry
            -- A wrapped FInstancedStruct often exposes the outer value but
            -- no typed payload. Never pass an untyped output to a custom thunk.
            local schema=field(cfg,"ScriptStruct") or call(cfg,"GetScriptStruct")
            local label=call(schema,"GetName") or api.className(cfg)
            if label then
                typed=typed+1
                if label=="SPExploreCameraStateEntryPointConfigStruct" then explore=explore+1 end
                if label=="SPCameraSpeedModifyEntryPointConfigStruct" then speed=speed+1 end
            end
            local nested=field(cfg,"StateConfig")
            if nested and not field(cfg,"ZoomCfg") and field(nested,"ZoomCfg") then
                cfg=nested;alt=alt+1
            end
            local zoom=field(cfg,"ZoomCfg")
            if field(cfg,"StateConfigMap") then special=special+1 end
            if validShot(field(cfg,"DefaultCamera")) then shots=shots+1
            elseif not zoom and not field(cfg,"StateConfigMap") then opaque=opaque+1 end
            if zoom then zoomCount=zoomCount+1 end
            if field(zoom,"bZoomEnabled")==true then
                if validShot(field(cfg,"DefaultCamera")) and validShot(field(zoom,"MidCamera"))
                    and validShot(field(zoom,"CloseCamera")) then ladder=ladder+1
                else bad=bad+1 end
            end
        end
        local method="pairs"
        local ok=pcall(function()
            for key,entry in pairs(map) do
                -- Compare one named map lookup with the iterator result.
                if read==0 and (type(key)=="string" or type(key)=="number") and field(map,"FindRef") then
                    local v=call(map,"FindRef",key)
                    if field(field(v,"EPConfig_V2") or v,"ZoomCfg") then byKey=1 end
                end
                visit(entry)
                if read>=n then break end
            end
        end)
        -- Some bindings expose Num and Keys but no usable pairs iterator.
        -- Read only within this call and never retain a TMap entry.
        if read==0 and field(map,"FindRef") then
            local list=call(map,"Keys")
            if list and api.size(list)==n then
                method="keys"
                for i=1,n do
                    local k=api.item(list,i)
                    if k==nil then break end
                    local entry=call(map,"FindRef",k)
                    if not entry then break end
                    visit(entry)
                end
            end
        end
        if read==0 or (not ok and method=="pairs") then return "cannot iterate" end
        return ("%d/%d wrapped=%d ladders=%d zoom=%d invalid=%d movement=%d via=%s typed=%d explore=%d speed=%d opaque=%d shots=%d nested=%d keyed=%d"):format(
            read,n,wrapped,ladder,zoomCount,bad,special,method,typed,explore,speed,opaque,shots,alt,byKey)
    end
    local function mapInfo(map)
        local ok,result=pcall(inspect,map)
        return ok and result or "cannot iterate"
    end
    local function meshLabel(mesh)
        local label=call(mesh,"GetName")
        if type(label)=="string" and label~="" then return label,"name" end
        local fname=call(mesh,"GetFName")
        label=type(fname)=="string" and fname or call(fname,"ToString")
        if type(label)=="string" and label~="" then return label,"fname" end
        local get=field(field(UE,"UKismetSystemLibrary"),"GetObjectName")
        if get then
            local ok,value=pcall(get,mesh)
            if ok and type(value)=="string" and value~="" then return value,"kismet" end
        end
    end
    api.meshLabel=meshLabel
    local function bodyInfo(pawn)
        local kind=cls("UMeshComponent")
        if not kind then return "class unavailable" end
        local components=call(pawn,"K2_GetComponentsByClass",kind)
        local n=api.size(components)
        if not finite(n) or n<0 or n>96 then return "unavailable" end
        local owned,flags,body,clear,ownerAPI=0,0,0,0,0
        local source={name=0,fname=0,kismet=0}
        for i=1,math.min(32,n) do
            local mesh=api.item(components,i)
            if call(mesh,"GetOwner")==pawn then
                owned=owned+1
                local ownerHidden,hidden=field(mesh,"bOwnerNoSee"),field(mesh,"bHiddenInGame")
                if type(ownerHidden)=="boolean" and type(hidden)=="boolean" then
                    flags=flags+1
                end
                local label,how=meshLabel(mesh)
                if how then
                    source[how]=source[how]+1
                    if api.bodyPart(label) then
                        body=body+1
                        if ownerHidden==false and hidden==false then
                            clear=clear+1
                            if field(mesh,"SetOwnerNoSee") then ownerAPI=ownerAPI+1 end
                        end
                    end
                end
            end
        end
        return ("owned=%d/%d visibility flags=%d body candidates=%d checked=%d name=%d fname=%d kismet=%d body flags clear=%d owner API=%d"):format(
            owned,n,flags,body,math.min(32,n),source.name,source.fname,source.kismet,clear,ownerAPI)
    end
    -- A camera proxy and a directly attached camera are distinct paths.
    -- Report only an unambiguous active pair owned by the current pawn.
    local function activePart(pawn,name)
        local kind=cls(name)
        if not kind then return nil,"no class" end
        local list=call(pawn,"K2_GetComponentsByClass",kind)
        local count=api.size(list)
        if not finite(count) or count<0 or count>16 or count%1~=0 then return nil,"unavailable" end
        local found
        for i=1,count do
            local part=api.item(list,i)
            if call(part,"GetOwner")==pawn and call(part,"IsActive")==true then
                if found then return nil,"multiple" end
                found=part
            end
        end
        return found,found and "one" or "none"
    end
    local function boomInfo(pawn,cam)
        local camera,c=activePart(pawn,"UCameraComponent")
        local arm,a=activePart(pawn,"USpringArmComponent")
        local pair="unconfirmed"
        if camera and arm then
            local parent=call(camera,"GetAttachParent")
            pair=parent==arm and "attached" or parent and "different" or "unconfirmed"
        end
        local spring=field(field(field(cam,"CoreModule"),"SpringArmCalculationUnit"),"CurrentSpringArm")
        local relation=arm and spring and (spring==arm and "same" or "different") or "unknown"
        return ("camera=%s arm=%s pair=%s unit=%s"):format(c,a,pair,relation)
    end
    local function viewInfo(pc,pawn,cam)
        local manager=field(pc,"PlayerCameraManager")
        local target=call(pc,"GetViewTarget")
        local route=target==pawn and "pawn" or api.className(target)=="SPCameraManagerProxyActor" and "proxy"
            or target and "other" or "unavailable"
        local core=field(cam,"CoreModule")
        local bone=field(core,"OriginCameraBoneInfo")
        local offset=field(bone,"SocketOffset")
        local spring=field(field(core,"SpringArmCalculationUnit"),"CurrentSpringArm")
        local arm=field(bone,"SpringArmLength")
        local fov=call(manager,"GetFOVAngle")
        local eye=call(manager,"GetCameraLocation")
        local base=call(pawn,"K2_GetActorLocation")
        local rotation=call(manager,"GetCameraRotation")
        local pitch,yaw=field(rotation,"Pitch"),field(rotation,"Yaw")
        local range,back,side,rise
        if base and eye then
            local function delta(axis)
                local a,b=field(base,axis),field(eye,axis)
                if type(a)=="number" and type(b)=="number" and finite(a-b) then return a-b end
            end
            local x,y,z=delta("X"),delta("Y"),delta("Z")
            if x and y and z then
                range=math.sqrt(x*x+y*y+z*z)
                rise=-z
                if finite(yaw) then
                    local c,d=math.cos(math.rad(yaw)),math.sin(math.rad(yaw))
                    back,side=x*c+y*d,y*c-x*d
                end
            end
        end
        local fixed=call(spring,"IsCollisionFixApplied")
        local collision=fixed==true and "true" or fixed==false and "false" or "?"
        local x,z=field(offset,"X"),field(offset,"Z")
        local signature=route=="proxy" and finite(fov) and math.abs(fov-115)<=0.2
            and finite(x) and math.abs(x)<=0.5 and finite(z) and math.abs(z-20)<=0.5
            and finite(arm) and arm>=199 and arm<=801
        local line=("route=%s fov=%s pitch=%s distance=%s arm=%s side=%s height=%s spring=%s"):format(
            route,num(fov),num(pitch),num(range),num(arm),num(field(offset,"Y")),num(field(offset,"Z")),
            num(field(spring,"TargetArmLength")))
        -- Like closeView in Camera+, these are pawn-relative. Do not retain
        -- world positions. Origin offsets and actual framing can diverge.
        line=line..(" back=%s lateral=%s rise=%s collision=%s"):format(
            num(back),num(side),num(rise),collision)
        return line,{route=route,fov=fov,arm=arm,back=back,lateral=side,rise=rise,pitch=pitch,yaw=yaw,collision=collision,signature=signature},manager,target
    end
    local function change(a,b)
        return finite(a) and finite(b) and num(b-a) or "?"
    end
    local traced
    local function sampleView(s,pc,pawn,cam,cursor,characterSwitch)
        local ok,line,sample,manager,target=pcall(viewInfo,pc,pawn,cam)
        if not ok then
            s.view="unavailable"
            tools.reset()
            clearSample()
            return
        end
        -- Two proxy actors can share the same class. Never compare across
        -- ownership changes, even when the displayed route string matches.
        if lastManager~=manager or lastTarget~=target or lastCamera~=cam or lastController~=pc then
            clearSample()
            lastManager,lastTarget,lastCamera,lastController=manager,target,cam,pc
        end
        s.view=line
        traced=sample
        local delay=tools.view(current,pc,pawn,cam,manager,target,sample,elapsed,cursor,characterSwitch)
        if delay then nextView=elapsed+delay end
        if current=="mount" and finite(sample.fov) and sample.fov>=100 then wideView=line end
        if current=="mount" and sample.signature and priorView and priorView.signature then flightView=line end
        if burst then
            local start=burst.start
            if sample.route~=start.route or sample.route=="other" or sample.route=="unavailable" then
                burst=nil
            elseif elapsed>=burst.stop then
                s.response=("%s route=%s armDelta=%s backDelta=%s fovDelta=%s collision=%s/%s"):format(
                    burst.direction,sample.route,change(start.arm,sample.arm),change(start.back,sample.back),
                    change(start.fov,sample.fov),start.collision,sample.collision)
                burst=nil
            end
        end
        priorView=sample
    end
    local wasCursor=false
    local function sample(dt,stage,profile,pc,pawn,cam,cursor)
        traced=nil
        liveHeight=nil
        -- The helper needs each menu key to span a poll even after a slow frame.
        peakGap=math.max(math.min(.35,dt),peakGap*.96)
        api.pauseWorld=nil
        elapsed=elapsed+math.max(0,math.min(dt,1))
        if api.props.enabled or api.props.count>0 or api.props.renderHeld then
            -- F6 releases the walking pawn. Use the validated camera manager
            -- as the local query origin in that mode.
            local lens=(stage=="photo solid requested" or stage=="UI") and api.propLens
            local walk=stage=="solid requested" and profile=="foot" and pc and cam and pawn
                and field(pc,"Pawn")==pawn and not cursor and not api.near.active() and call(pawn,"IsAiming")~=true
            local actor=dt<=.35 and (lens or walk and pawn) or nil
            api.props.tick(elapsed,actor,tools.cameraFor(actor,cam),lens,lens or field(pc,"PlayerCameraManager"))
        end
        if stage~="solid requested" or not pc or not pawn or not cam then
            if api.lab.enabled then api.pauseWorld=call(field(_SP,"WorldStateSystem"),"GetCurrentWorldState") end
            if current=="foot" and (stage=="paused" or stage=="UI") then
                local ok,kind,reason=pcall(tools.retain,pc,elapsed,dt)
                api.holdReason=ok and reason or "binding error"
                if ok and kind then
                    if not api.pauseKind then api.zoom.reset();clearSample() end
                    api.pauseKind=kind
                    nextView,wasCursor=0,false
                    if api.lab.enabled then
                        local actor,system=field(pc,"Pawn"),field(_SP,"CameraSystem")
                        local found,_,reading=pcall(viewInfo,pc,actor,system)
                        local _,live,z,x,y=tools.trace(pc,actor,system,elapsed)
                        api.lab.tick(elapsed,"paused",found and reading or nil,nil,nil,live,z,x,y)
                    end
                    save(false)
                    return
                end
            end
            api.pauseKind=nil
            if current~="paused" then tools.pause(stage or "pause",elapsed);api.zoom.reset() end
            current="paused";previous=nil;active=nil;wasCursor=false
            -- A slow frame alone must not end the interaction. Fully
            -- revalidate it, while suppressing fresh acquisition on a gap.
            local existing=api.seated or api.interaction
            local background=api.seatBackground and field(pc,"bShowMouseCursor")==true
            seatFrame(pc,stage=="paused" and not cursor and not background and (dt<=.35 or existing),background)
            local view,live
            if (api.seated or api.interaction) and api.lab.enabled then
                local ok,_,reading=pcall(viewInfo,pc,field(pc,"Pawn"),field(_SP,"CameraSystem"))
                if ok then view=reading end
                live=api.seat.live
            end
            api.lab.tick(elapsed,stage=="observe solid requested" and "observe" or current,view,nil,nil,live)
            clearSample()
            save(false)
            return
        end
        if api.pauseKind then
            api.pauseKind=nil
            api.mode.rejoin(elapsed)
        end
        if api.seated or api.interaction or quietSince or api.seatWorld~=nil then
            if not cursor and profile=="foot" then api.seat.leave(elapsed) end
            seatFrame(nil,false)
        end
        if not api.seat.clear() and not api.seat.reset() then
            save(false)
            return
        end
        nextSeat=0
        current=slots[profile] and profile or "unknown"
        local s=slots[current]
        local characterSwitch
        if previous~=pawn or active~=current then
            characterSwitch=tools.reset(current,pc,pawn,cursor or dt>.35)
            api.zoom.reset()
            previous,active=pawn,current
            nextView,nextDetail=0,elapsed+0.35
            clearSample()
            s.visits=s.visits+1
            s.maps,s.body,s.boom="settling","settling","settling"
        end
        if dt>0.35 or cursor~=wasCursor then
            api.zoom.reset()
            if cursor and not wasCursor and current=="foot" and not api.mode.busy() then
                api.memory.pause()
            end
            -- A throttled background frame still needs a fresh eye check.
            -- Do not briefly expose the head before revalidating this view.
            clearSample()
            if dt>0.35 and not api.mode.busy() then tools.reset() end
            nextView=0
            wasCursor=cursor
        end
        if cursor then
            -- Only the driver's validated exploration cursor reaches here.
            -- No wheel, Home keys, registry discovery or new eye acquisition.
            api.mode.wheel(nil,elapsed,nil,nil,false)
            if api.mode.busy() and elapsed>=nextView then
                sampleView(s,pc,pawn,cam,true)
                nextView=elapsed+.06
            end
            tools.frame(pc,elapsed,true)
            api.lab.tick(elapsed,"cursor",traced)
            save(false)
            return
        end
        local direction,count,regular=wheel(pc,s,current,pawn,cam)
        if current=="mount" and direction and count>0 and tools.rideWheel(direction,elapsed) then nextView=0 end
        if direction or dt>.35 then api.lab.cancel(direction and "wheel" or "gap") end
        if api.mode.wheel(direction,elapsed,s.source,count,regular) then
            exitSource,exitCount=s.source,exitCount+1
        end
        if direction and priorView then
            if not burst then burst={start=priorView,direction=direction} end
            if burst.direction~=direction then burst.direction="mixed" end
            burst.stop=elapsed+0.35
        end
        if elapsed>=nextView or api.mode.pending() then
            nextView=elapsed+0.25
            sampleView(s,pc,pawn,cam,false,characterSwitch)
            if api.mode.busy() then nextView=elapsed+api.mode.interval(elapsed) end
        end
        if elapsed>=nextDetail then
            nextDetail=elapsed+8
            nextRegistry=elapsed+1
            local system=tools.resolve(current,elapsed) or cam
            local proxy=field(pawn,"CameraProxyComponent")
            if not proxy then
                local ok,v=pcall(component,pawn,"USPCameraProxyComponent")
                if ok then proxy=v end
            end
            s.maps="asset "..mapInfo(field(field(proxy,"CameraEntryPointData"),"EPConfigs"))
                .." player "..mapInfo(field(proxy,"EntryPointConfigMap"))
                .." system "..mapInfo(field(system,"EntryPointConfigMap"))
            local ok,body=pcall(bodyInfo,pawn)
            s.body=ok and body or "unavailable"
            local found,boom=pcall(boomInfo,pawn,system)
            s.boom=found and boom or "unavailable"
        elseif elapsed>=nextRegistry and tools.needsRefresh() then
            nextRegistry=elapsed+1
            tools.resolve(current,elapsed)
        end
        tools.frame(pc,elapsed)
        -- Inspect on extra ticks without driving the controller more often.
        if api.lab.enabled then
            if not traced then
                local ok,_,v=pcall(viewInfo,pc,pawn,cam)
                if ok then traced=v end
            end
            local room,live,targetZ,targetX,targetY=tools.trace(pc,pawn,cam,elapsed)
            liveHeight=targetZ
            api.lab.tick(elapsed,current,traced,room,direction and (direction=="in" and -count or count),live,targetZ,targetX,targetY)
        else api.lab.tick(elapsed,current) end
        save(false,true)
    end
    return function(...)
        api.mode.retry()
        if fault then return end
        if not pcall(sample,...) then
            api.zoom.stop()
            pcall(api.props.close)
            pcall(tools.close)
            pcall(api.lab.close,elapsed)
            api.pauseKind=nil
            fault=true;current="survey stopped after error";previous=nil
            clearSample()
            pcall(save,true)
        end
    end, function()
        api.zoom.stop()
        pcall(api.props.close)
        pcall(tools.close)
        pcall(api.lab.close,elapsed)
        previous=nil
        clearSample()
        pcall(save,true)
    end
end
