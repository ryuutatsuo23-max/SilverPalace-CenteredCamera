-- Resolve named camera routes from the current local game instance. All
-- preset maps are diagnostic only. Never keep a borrowed struct between ticks.
return function(api,ui)
    local call,field,cls=api.call,api.field,api.cls
    local profiles={foot={},mount={}}
    local context,index,nextPaint,marks,markedUntil=nil,4,0,0,0
    local refresh,menuFault=false,false
    local ranges={foot={},mount={},boost={}}
    local riding={idle={},moving={}}
    local walking={idle={},moving={}}
    local function finite(v) return type(v)=="number" and v==v and math.abs(v)<100000 end
    local function val(n) return finite(n) and ("%.1f"):format(n) or "?" end
    local function valid(obj) return call(obj,"IsValid")==true end
    local function typed(o,name)
        if not valid(o) then return false end
        local kind=cls("U"..name)
        return (kind and call(o,"IsA",kind)==true) or api.className(o)==name
    end
    local function registry(world)
        local instance=field(world,"OwningGameInstance") or field(_SP,"OwningGameInstance")
        if not instance or (field(_SP,"OwningGameInstance") and _SP.OwningGameInstance~=instance)
            or (field(instance,"IsValid") and not valid(instance)) then return nil,"instance unavailable" end
        local get=field(field(UE,"USPGameSystemManager"),"Get")
        local kind=cls("USPCameraGameSystem")
        if not kind or not get then return nil,"class unavailable" end
        local ok,systems=pcall(get,instance)
        if not ok or not systems then return nil,"registry unavailable" end
        local sys=call(systems,"GetGameSystem",kind)
        if not typed(sys,"SPCameraGameSystem") then return nil,"no camera system" end
        local w=call(sys,"GetWorld")
        if w and w~=world then return nil,"world mismatch" end
        return sys,"found"
    end
    local function origin(sys) return field(field(sys,"CoreModule"),"OriginCameraBoneInfo") end
    local function snapshot(o)
        local offset=field(o,"SocketOffset")
        local length=field(o,"SpringArmLength") or field(o,"TargetArmLength")
        local x,y,z=field(offset,"X"),field(offset,"Y"),field(offset,"Z")
        if finite(length) and length>0 and length<=5000 and finite(x) and finite(y) and finite(z) then
            return {length=length,x=x,y=y,z=z}
        end
    end
    local function describe(obj)
        local b=snapshot(obj)
        return b and ("%s/%s/%s/%s"):format(val(b.length),val(b.x),val(b.y),val(b.z))
            or (obj and "opaque" or "absent")
    end
    local function systemInfo(sys)
        local core=field(sys,"CoreModule")
        if not core then return "no core" end
        local unit=field(core,"SpringArmCalculationUnit")
        return "origin="..describe(origin(sys)).." target="..describe(field(core,"TargetCameraBoneInfo"))
            .." desired="..describe(field(core,"DesiredCameraBoneInfo"))
            .." unit="..describe(field(unit,"CurrentSpringArm"))
    end
    local function verifyPair(owner)
        local ck,ak=cls("UCameraComponent"),cls("USpringArmComponent")
        if not ck or not ak or not valid(owner) then return nil,"unavailable" end
        local function pick(k)
            local list=call(owner,"K2_GetComponentsByClass",k)
            local n=api.size(list)
            if not finite(n) or n<0 or n>16 then return nil,"?" end
            local item
            for i=1,n do
                local c=api.item(list,i)
                if valid(c) and call(c,"GetOwner")==owner and call(c,"IsActive")==true then
                    if item then return nil,"many" end
                    item=c
                end
            end
            return item,item and "one" or "none"
        end
        local camera,c=pick(ck)
        local arm,a=pick(ak)
        local match=camera and arm and call(camera,"GetAttachParent")==arm
        return match and arm or nil,("camera=%s arm=%s attached=%s"):format(c,a,match and "yes" or "no"),camera
    end
    local function discover(o,slot)
        local sys,reason=registry(o.world)
        local direct=o.cam
        local sysType=api.className(direct) or "wrapper"
        local owner=field(o.manager,"PCOwner")
        local linked=field(o.manager,"CameraGameSystem") or field(o.target,"CameraGameSystem")
        local route,selected="unresolved",nil
        if sys and snapshot(origin(sys)) then selected,route=sys,"registry"
        elseif typed(direct,"SPCameraGameSystem") and snapshot(origin(direct)) then
            selected,route=direct,"direct"
        elseif typed(linked,"SPCameraGameSystem") and snapshot(origin(linked)) then
            selected,route=linked,"manager"
        end
        local ok,arm,pair,part=pcall(verifyPair,o.target)
        if not ok then pair,arm="unavailable",nil end
        if not selected and arm and snapshot(arm) then route="view arm" end
        o.sys,o.arm,o.part,o.route=selected,arm,part,route
        local ref=selected or sys or linked or direct
        slot.manager=("class=%s local=%s target=%s %s"):format(
            api.className(o.manager) or "unknown",owner==o.pc and "yes" or owner and "other" or "?",
            api.className(o.target) or "unknown",pair)
        slot.branch=("registry=%s direct=%s same=%s via=%s core %s"):format(reason,sysType,
            sys and (sys==direct and "yes" or "no") or "?",route,systemInfo(ref))
        return ref
    end
    local function source(o)
        if o.sys then
            if valid(o.sys) then return origin(o.sys) end
        elseif o.arm and valid(o.arm) and call(o.arm,"GetOwner")==o.target and
            call(o.arm,"IsActive")==true then return o.arm end
    end
    local chair
    local function sameSeat(pc)
        return chair and chair.pc==pc and chair.manager==field(pc,"PlayerCameraManager")
            and chair.target==call(pc,"GetViewTarget") and valid(chair.manager) and valid(chair.target)
            and valid(chair.sys) and api.lab.stationary(chair)
    end
    local function seatedLens(pc,now)
        if not pc then
            chair,api.seat.live=nil,nil
            return api.seat.reset()
        end
        local pawn,manager,target=field(pc,"Pawn"),field(pc,"PlayerCameraManager"),call(pc,"GetViewTarget")
        local world,cam=_SP.GetWorld(),field(_SP,"CameraSystem")
        if chair and (chair.pc~=pc or chair.pawn~=pawn or chair.world~=world or chair.cam~=cam
            or chair.manager~=manager or chair.target~=target or chair.named~=api.seated) then
            api.seat.reset("Seat camera changed")
            chair=nil
        end
        if not chair then
            chair={pc=pc,pawn=pawn,world=world,cam=cam,manager=manager,target=target,named=api.seated,refresh=0}
        end
        if now>=chair.refresh then
            local sys=registry(world)
            if not sys and typed(cam,"SPCameraGameSystem") then sys=cam end
            if chair.sys~=sys then api.seat.reset("Seat camera changed") end
            chair.sys,chair.refresh=sys,now+.5
        end
        local b=chair.sys and valid(chair.sys) and snapshot(origin(chair.sys))
        api.seat.watch(chair,now,b)
    end
    local transferLift,landing
    local function reset(mode,pc,pawn,skip)
        transferLift=nil
        -- Only carry value settings across a direct local swap. Never
        -- transfer a camera handle, component, pivot or visibility ledger.
        local switched=mode=="foot" and not skip and context and context.mode=="foot"
            and context.pc==pc and context.pawn~=pawn and context.world==_SP.GetWorld()
            and (api.near.active() and "eye" or "third")
        local saddle=not skip and context and context.pc==pc and context.world==_SP.GetWorld()
            and ((mode=="mount" and context.mode=="foot") or (mode=="foot" and context.mode=="mount"))
            and api.mode.canTransfer(context)
        api.lab.cancel("view",true)
        local eye=switched=="eye" and api.mode.partyIntent()
        if switched then api.partySwaps=(api.partySwaps or 0)+1 end
        landing=mode=="foot" and context and context.pc==pc and context.mode=="mount"
            and context.world==_SP.GetWorld() and not skip
        if landing then
            api.landings=(api.landings or 0)+1
        end
        if context then context.releasedLift=nil end
        api.mode.exit("view changed")
        if (switched=="third" or saddle) and api.controls.lift~=0 and not api.mode.busy() and api.near.available() then
            -- One verified registry comparison only. Never reuse the previous request.
            transferLift={system=context.sys,value=context.releasedLift}
        end
        context=nil
        if switched then api.memory.switch() end
        if eye and api.near.available() and not api.mode.busy() then return eye end
        if saddle and not api.mode.busy() and api.near.available() then return saddle end
        if switched and api.mode.needsShoulder() and api.near.available() then return switched end
    end
    local function close()
        for _=1,3 do if seatedLens(nil) then break end end
        reset()
        for _=1,3 do api.mode.retry() end
        ui.close()
    end
    local function pause(why,now)
        if now then api.seat.depart(context,now) end
        if context and context.mode=="foot" then api.memory.pause() end
        reset()
        ui.hide(why)
    end
    -- Menus and free look are temporary views over VELOCITY_EXPLORE.
    -- Retain the already verified entry only. No replacement requests,
    -- wheel sampling, Home input or player visibility changes while away.
    local function retain(pc,now,dt)
        local o=context
        if not api.allowHold or not o or o.mode~="foot" or o.pc~=pc or not pc
            or dt>.35 or api.lab.running() or api.raised or not o.sampleTime
            or (not api.pauseKind and now-o.sampleTime>.25) or o.collision=="true" then return nil,"context" end
        local states=field(UE,"EWorldState")
        local state=call(field(_SP,"WorldStateSystem"),"GetCurrentWorldState")
        if state==nil then return nil,"unavailable" end
        local focus=state==field(states,"EWS_Focus")
        -- Tick 9849 in Survey 46 lost the cursor one tick before leaving
        -- the UI world. Do not drop the lens in that final interval.
        local cursor=field(pc,"bShowMouseCursor")
        local menu=state==field(states,"EWS_UISystem") and (cursor==true or
            (cursor==false and api.pauseKind==2 and o.menuCursor and now-o.menuCursor<.16))
        if not focus and not menu then return nil,"world state" end
        if o.world~=_SP.GetWorld() or o.cam~=field(_SP,"CameraSystem") or not valid(o.sys)
            or not valid(pc) or call(pc,"IsLocalController")~=true
            or UE.UGameplayStatics.GetPlayerController(o.world,0)~=pc
            or o.pawn~=field(pc,"Pawn") or not valid(o.pawn) or call(o.pawn,"GetWorld")~=o.world then return nil,"owner" end
        if field(pc,"bCinematicMode") or field(o.cam,"bDialogueCameraActive") or api.photoActive(o.cam)==true
            or call(o.cam,"IsObserveCameraActive")~=false then return nil,"special lens" end
        if call(o.pawn,"IsAiming")==true then return nil,"aiming" end
        if o.manager~=field(pc,"PlayerCameraManager") or not valid(o.manager)
            or field(o.manager,"PCOwner")~=pc or not valid(o.target)
            or call(pc,"GetViewTarget")~=o.target or o.viewRoute~="proxy" then return nil,"target" end
        if not api.mode.holdable(o) then return nil,"unsettled" end
        local kind=focus and 1 or 2
        if menu and cursor then o.menuCursor=now end
        if api.pauseKind~=kind then
            ui.hide("exploration held")
            if focus then api.focusHolds=(api.focusHolds or 0)+1
            else api.menuHolds=(api.menuHolds or 0)+1 end
        end
        return kind,focus and "focus" or "menu"
    end
    -- A character change releases the old request before this view runs.
    -- Resolve only the registry on the first new gameplay tick. Leave the
    -- component survey on its normal schedule. Never reuse a pawn, camera
    -- handle, zoom correction or socket height across this boundary.
    local function prepareShoulder(o,now,cursor,eye)
        if cursor or o.mode~="foot" or (not eye and not api.mode.needsShoulder()) then return end
        if not valid(o.pawn) or call(o.pawn,"GetWorld")~=o.world then return end
        if api.className(o.pawn)~="SPCharacter" then
            local character=cls("ASPCharacter")
            if not character or call(o.pawn,"IsA",character)~=true then return end
        end
        if eye and (api.near.hasRig(o.pawn) or field(o.pawn,"GetMesh")) then
            eye.start=now
            o.party=eye
        elseif api.mode.needsShoulder() then o.sideStart=now end
    end
    -- Only indoor bounds consult this preference. The normal indoor
    -- distance remains on disk while the wider slot lives in this session.
    local function scope()
        local active=api.controls.indoor and api.controls.extended
        local trim=api.wideIndoor and not active
        api.memory.indoorRange(active)
        if trim then api.mode.rangeChanged(true) end
    end
    local function view(mode,pc,pawn,cam,manager,target,v,now,cursor,characterSwitch)
        local slot=profiles[mode]
        if not slot then reset();return end
        local o=context
        if not o or o.pc~=pc or o.pawn~=pawn or o.cam~=cam or o.manager~=manager
            or o.target~=target or o.mode~=mode then
            -- The pause already retired a missing context. Resetting it
            -- twice would discard a wheel input on the first frame back.
            if o then reset() end
            o={mode=mode,pc=pc,pawn=pawn,world=_SP.GetWorld(),manager=manager,cam=cam,target=target,since=now}
            context=o
            refresh=true
            slot.manager,slot.branch,slot.live="settling",nil,nil
            local eye=type(characterSwitch)=="table" and characterSwitch
            if landing then o.landed,landing=now,nil end
            if transferLift then
                o.previousLift,o.liftStart,transferLift=transferLift,now,nil
            end
            if eye and eye.ride then o.saddle,o.rideArm={start=now,native=eye.native},eye.arm
            else prepareShoulder(o,now,cursor,eye) end
            if o.sideStart and characterSwitch then api.mode.beginSwitch(o,now,eye and "eye" or characterSwitch) end
        end
        scope()
        -- On return, resolve the same verified registry route before the
        -- slow component survey. Do not retain the previous camera object.
        if o.party and (cursor or now-o.party.start>.45) then o.party=nil end
        if (o.party or o.saddle or o.liftStart) and not o.sys and (not o.nextAttempt or now>=o.nextAttempt) then
            o.nextAttempt=now+.04
            local ok,sys=pcall(registry,o.world)
            if ok and sys then o.sys,o.route=sys,"registry" end
        elseif not o.sys and mode=="foot" and not cursor and (api.memory.wake() or api.seat.pending(now)) and not o.early then
            o.early=true
            local ok,sys=pcall(registry,o.world)
            if ok and sys then o.sys,o.route=sys,"registry" end
        end
        if o.sideStart then
            if cursor or now-o.sideStart>.35 or not api.mode.needsShoulder() then
                o.sideStart=nil
            elseif not o.sys and (not o.sideRetry or now>=o.sideRetry) then
                o.sideRetry=now+((o.switch and now-o.sideStart<.06) and .016 or .10)
                local ok,sys=pcall(registry,o.world)
                if ok and sys then o.sys,o.route=sys,"registry" end
            end
        end
        o.back,o.side,o.fov,o.pitch,o.viewRoute=v.back,v.lateral,v.fov,v.pitch,v.route
        local body=snapshot(source(o))
        if not o.party or body then api.mode.sample(o,body,v,now,cursor) end
        -- Numeric snapshots only. Never hold an engine struct for the next update.
        o.testBody,o.testView,o.sampleTime=body,v,now
        o.collision=v.collision
        o.length,o.offset=body and body.length,body and body.y
        local line=("back=%s side=%s fov=%s pitch=%s live=%s"):format(
            val(o.back),val(o.side),val(o.fov),val(v.pitch),describe(source(o)))
        slot.live=line
        local wide=mode=="mount" and finite(o.fov) and math.abs(o.fov-115)<=.25
        o.boost=wide and o.wide and body and math.abs(body.z-20)<=.6 and math.abs(body.x)<=1
        if wide and o.wide then
            slot.fast=line.." confirmed="..(o.boost and "yes" or "no")
        end
        o.wide=wide
        -- Capture a range even when the panel is closed. Separate the sprint
        -- from the rest of the ride and skip blends into and out of it.
        if body and v.route=="proxy" and finite(o.fov)
            and (o.boost or o.fov<100) and now>=(o.ready or 0) then
            local r=ranges[o.boost and "boost" or mode]
            r.lo=math.min(r.lo or body.length,body.length)
            r.hi=math.max(r.hi or body.length,body.length)
            -- A horizontal target leaves the native socket centered.
            -- In that case report the actual view relative to the pawn.
            r.side=api.mode.targetActive(o) and finite(v.lateral) and -v.lateral or body.y
            r.centered=math.abs(r.side)<.5
            -- Two samples in the same speed band. Exclude first person and
            -- its transition so the eye request never sets the regular minimum.
            local regular=mode=="foot" and not api.mode.busy() and not cursor and body.length>=99
            if regular or (mode=="mount" and not o.boost and body.z<0) then
                local velocity=call(pawn,"GetVelocity")
                local x,y=field(velocity,"X"),field(velocity,"Y")
                local speed=finite(x) and finite(y) and math.sqrt(x*x+y*y)
                local phase=speed and (speed<3 and "idle" or speed>40 and "moving")
                if phase and phase==o.phase and math.abs(o.armLast-body.length)<1 then
                    local t=(regular and walking or riding)[phase]
                    t.lo=math.min(t.lo or body.length,body.length)
                    t.hi=math.max(t.hi or body.length,body.length)
                end
                o.phase,o.armLast=phase,body.length
            else o.phase=nil end
        else o.phase=nil
        end
        if o.saddle or o.liftStart or o.retrySaddle then return .025 end
        if o.rideBlend and not o.frameFailed and v.collision~="true" then return .004 end
        if o.party or (o.sideStart and o.switch) then return 0 end
        if not cursor and api.memory.waiting(now) then return .015 end
        if o.height and now-o.height.start<1.25 then return .025 end
        if o.checkWide or o.sideStart then return .025 end
    end
    local function resolve(mode,now)
        local o=context
        local slot=profiles[mode]
        if not o or not slot then return end
        if refresh then o.ready=now+.35 end
        refresh=false
        local ok,sys=pcall(discover,o,slot)
        if not ok then
            o.sys,o.arm=nil,nil
            slot.branch="lookup rejected"
            return
        end
        return sys
    end
    -- Drawing and pointer hit tests share the same logical Slate rectangles.
    local controls=api.controls
    api.rows={"First person","Scroll out to exit","Show body","Shoulder view","Scroll sensitivity","Menu key",
              "Shoulder key","Extended zoom","Detailed trace","Run checks","Marker key","Face view (test)","Camera height","Shoulder offset","Indoor zoom","Keep scenery solid"}
    -- IDs stay stable for diagnostics. Tab order drives both drawing and
    -- navigation, including the wrap from the last row to the next page.
    api.tabs={"Camera","First person","Tests"}
    api.pages={{4,5,6,7,8,13,14},{1,2,3,12},{9,10,11,15,16}}
    api.panelHeight=488
    api.rowY,api.pageOf,api.lineOf={},{},{}
    local order,position,last={},{},{}
    for tab,page in ipairs(api.pages) do
        last[tab]=page[1]
        for line,row in ipairs(page) do
            order[#order+1]=row
            position[row],api.pageOf[row],api.lineOf[row]=#order,tab,line
            api.rowY[row]=124+(line-1)*40
        end
    end
    api.tab=function() return api.pageOf[index] end
    local function folded(row)
        return controls.folded and api.pageOf[row]==2 and row~=1
    end
    -- The label, the two arrows and the value have disjoint buttons. The
    -- label and value still cycle forward, just like pressing Right.
    local slower,value,faster=#api.rows+3,#api.rows+4,#api.rows+5
    api.slower,api.faster=slower,faster
    local tabsEnd=faster+#api.tabs
    api.lower,api.raise=tabsEnd+1,tabsEnd+3
    api.lastButton=api.raise+3
    api.hidden=function(i)
        if i>api.raise then i=14 elseif i>=api.lower then i=13 elseif i==#api.rows+2 then i=1 elseif i>=slower and i<=faster then i=5 end
        return api.pageOf[i]~=nil and (api.pageOf[i]~=api.tab() or folded(i))
    end
    api.hitbox=function(i)
        if i==0 then return 0,0,320,58 end
        if i==#api.rows+1 then return 322,10,40,40 end
        if i==#api.rows+2 then return 16,api.rowY[1],34,36 end
        if i==1 then return 50,api.rowY[1],308,36 end
        if i>faster and i<=tabsEnd then return 16+(i-faster-1)*115,80,112,34 end
        local y=api.rowY[i>api.raise and 14 or i>=api.lower and 13 or i>=slower and 5 or i]
        if i>=api.lower then i=slower+(i-api.lower)%3 end
        if i==5 or i==13 or i==14 then return 16,y,206,36 end
        if i==slower then return 222,y,36,36 end
        if i==value then return 258,y,64,36 end
        if i==faster then return 322,y,36,36 end
        return 16,y,342,36
    end
    local hints={"Left or - to collapse options","One notch returns to third person"}
    local feel={"Game zoom with close-up assist","Small steps for precise framing",
                "Medium steps on foot","Large steps on foot"}
    local function label(b) return b and "On" or "Off" end
    local function needsStanding(row)
        return row==1 or row==3 or row==4 or row==10 or row==12 or row==16
    end
    local function update(pc,now,cursor,seated)
        local action=ui.poll(pc,now,cursor)
        if api.lab.armed then
            if action or now>api.lab.armed then api.lab.armed=nil
            elseif not cursor then api.lab.armed=nil;api.lab.start(context,now,false) end
        end
        if action=="marker" then api.lab.mark(now);action=nil end
        if api.raised and (action=="shoulder" or action=="indoorZoom") then action=nil end
        if api.lab.running() then
            if action and action~="Up" and action~="Down" then
                api.lab.cancel("cancelled")
                action=nil
            else api.lab.advance(context,now,cursor) end
        end
        if action=="indoorZoom" then
            local o=context
            if o and o.mode=="foot" and not cursor and o.pc==pc and controls.extended
                and not api.near.guard(o,{route=o.viewRoute},false) then
                controls.toggleIndoor(now)
                scope()
            end
        end
        if action=="shoulder" then
            local o=context
            if o and (o.mode=="foot" or o.mode=="mount") and not cursor and not api.near.active()
                and o.pc==pc and not api.near.guard(o,{route=o.viewRoute},false) then
                api.mode.shortcut()
            end
        end
        if not ui.open() then return end
        local o=context
        if type(action)=="number" and api.hidden(action) then return end
        local tab
        if action=="PageUp" or action=="PageDown" then
            tab=(api.tab()-1+(action=="PageUp" and -1 or 1))%#api.tabs+1
        elseif type(action)=="number" and action>faster and action<=tabsEnd then
            tab=action-faster
        end
        if tab then
            index=last[tab]
        elseif type(action)=="number" and action>=api.lower and action<=api.lastButton then
            local part=(action-api.lower)%3
            index=action>api.raise and 14 or 13
            action=part==0 and "Left" or part==2 and "Right" or "Reset"
        elseif action==slower or action==value or action==faster then
            index,action=5,action==slower and "Left" or "Right"
        elseif type(action)=="number" and action>=1 and action<=#api.rows and not api.hidden(action) then
            index=action
            action="Right"
        end
        if api.raised and (action=="Right" or action=="Left" or action=="Reset")
            and not (index==9 and action=="Right" or index==10 and action=="Left") then action=nil end
        -- Reuse the three numeric controls without touching saved walking
        -- settings. Enabling framing and adjusting a value are separate.
        if seated and (index==4 or index==5 or index==13 or index==14)
            and (action=="Left" or action=="Right" or action=="Reset") then
            if index~=4 or action=="Right" or action=="Left" then
                api.seat.edit(chair,now,index,action=="Reset" and 0 or action=="Right" and 1 or -1)
            end
            nextPaint=0
            action=nil
        end
        if seated and action=="Right" and needsStanding(index) then action=nil end
        if action then markedUntil=0 end
        if action=="fold" or (action=="Left" and index==1) then
            controls.folded=not controls.folded
            index=1
        elseif action=="Up" or action=="Down" then
            repeat
                index=order[(position[index]-1+(action=="Up" and -1 or 1))%#order+1]
            until not folded(index)
        elseif (action=="Right" or action=="Left") and index==5 then
            controls.change(action=="Right" and 1 or -1,now)
        elseif (index==13 or index==14) and (action=="Left" or action=="Right" or action=="Reset") then
            controls.framing(now,action=="Reset" and 0 or action=="Right" and 1 or -1,index==14)
        elseif action=="Left" and index==10 and not seated then api.lab.profile(o,now,cursor)
        elseif action=="Left" and index==16 then api.props.set(false)
        elseif action=="Left" and index==15 then controls.listen(now,false,false,true)
        elseif action=="Left" and index==11 then controls.markKey(now,nil)
        elseif action=="Left" and index==7 then controls.unbind(now)
        elseif action=="Right" then
            if index==1 then api.mode.toggle(o,cursor)
            elseif index==2 then api.mode.flipScroll()
            elseif index==3 then api.body.toggle(api.near.active())
            elseif index==4 then api.mode.flipShoulder()
            elseif index==6 or index==7 then controls.listen(now,index==7)
            elseif index==8 then
                controls.extend(now)
                api.mode.rangeChanged()
                scope()
            elseif index==16 then api.props.set(not api.props.enabled)
            elseif index==15 then
                controls.toggleIndoor(now)
                scope()
            elseif index==9 then api.lab.toggle(now)
            elseif index==10 then api.lab.start(o,now,cursor)
            elseif index==11 then controls.listen(now,false,true)
            elseif index==12 then api.body.faceToggle()
            end
        elseif action=="Left" and o then
            -- Private survey shortcut, kept out of the public controls.
            marks=marks+1
            profiles[o.mode].mark=profiles[o.mode].live
            markedUntil=now+1.4
        end
        last[api.tab()]=index
        if not action and now<nextPaint then return end
        nextPaint=now+.15
        local title=o and (o.mode=="foot" and "On foot" or o.boost and "Boost" or "Mounted") or "Changing"
        local preview,hint=api.body.status(api.near.active())
        local side,sideHint=api.mode.shoulder()
        local status,detail=api.mode.status()
        local note=hints[index] or hint
        if index==1 then
            if controls.folded then note="Left or + to expand options"
            elseif status=="On" then
                note=api.mode.scroll() and "Scroll out once to exit" or "Switch Off to return to third person"
            elseif o and o.mode=="mount" then note="Dismount to use first person" end
        elseif index==2 and not api.mode.scroll() then note="Use First person to switch back"
        elseif index==4 then note=sideHint
        elseif index==5 then note=feel[controls.level+1]
        elseif index==6 then note=controls.key=="Home" and "Choose a free key with Right" or "Hold Home to reset the key"
        elseif index==7 then note="Right to bind, Left to clear"
        elseif index==8 then note="On foot, indoors and outdoors"
        elseif index==9 then note="Local data only. Video via PC helper"
        elseif index==10 then note=api.lab.hint()
        elseif index==11 then note="Right to bind, Left to clear"
        elseif index==12 then note=api.body.faceHint()
        elseif index==16 then note=api.props.hint()
        elseif index==15 then note=not controls.extended and "Requires Extended zoom"
            or "Max 1000 / Left: key ("..controls.indoorLabel()..")"
        elseif index==13 then note=api.mode.liftHint()
        elseif index==14 then note=side=="On" and "Negative left, positive right" or "Turn on Shoulder view to preview" end
        if now<markedUntil then note="Saved to the camera report" end
        if seated then
            title,detail=api.interaction and "Interact" or "Seated",api.seat.status
            if index==4 then note=api.seat.values and "Right off / Left clears save" or "Right on + remember / Left clear"
            elseif index==5 or index==13 or index==14 then
                note=not api.seat.values and "Enable Seat framing first"
                    or index==5 and "Left closer, Right farther"
                    or index==13 and "Left lowers, Right raises"
                    or "Left or Right to shift"
            elseif needsStanding(index) then note="Stand up to use this option" end
        elseif not o or not o.length then note="Waiting for camera readings" end
        if status=="Off" and o and o.mode=="mount" then
            detail=o.rideBlend and "Mounted zoom   /   Adjusting"
                or o.rideArm and "Mounted zoom   /   Extended" or "Mounted zoom   /   200 to 800"
            if index==5 or index==8 then
                note=o.rideArm and "Scroll in to return to game zoom"
                    or o.rideLimit and "Scroll past 800 to return to wide" or "Mount above 800 to keep wide zoom"
            end
        end
        note=controls.note(now,cursor) or api.lab.notice(now) or note
        ui.draw(now,index,title,detail,note,status,label(api.mode.scroll()),preview,side,seated)
    end
    local function frame(pc,now,cursor,seated)
        if not menuFault and not pcall(update,pc,now,cursor,seated) then
            if seated then api.seat.reset("Seat panel closed") end
            api.lab.cancel("panel")
            menuFault=true
            pcall(ui.close)
        end
    end
    local areaCheck=makeAreaCheck(api)
    local function report(out,exploring)
        if not pcall(areaCheck,out,context,exploring) then out[#out+1]="area check 1=error" end
        out[#out+1]=api.lab.report()
        out[#out+1]="raised test="..label(api.raised)
        out[#out+1]="ride test="..(api.raised and context and context.rideReady or "waiting")
        out[#out+1]=("party swaps=%d landings=%d"):format(api.partySwaps or 0,api.landings or 0)
        out[#out+1]=ui.report()..(" marks=%d row=%d fault=%s"):format(marks,index,menuFault and "yes" or "no")
        out[#out+1]="panel tab="..api.tabs[api.tab()].." line="..api.lineOf[index]
        out[#out+1]=api.near and api.near.report() or "first person=off"
        if api.near then out[#out+1]=api.near.motion() end
        out[#out+1]=ui.pointerReport()
        out[#out+1]="settings=first person "..api.mode.status().." wheel exit="..label(api.mode.scroll())
        out[#out+1]=controls.report()
        out[#out+1]=api.mode.tuning()
        out[#out+1]=api.mode.report()
        out[#out+1]=api.mode.rotationReport()
        out[#out+1]=api.mode.area()
        out[#out+1]=api.mode.zoom()
        out[#out+1]=api.memory.report()
        out[#out+1]=("Indoor zoom=%s active=%s eye repairs=%d bridges=%d key=%s"):format(label(controls.indoor),label(api.wideIndoor),api.eyeRepairs or 0,api.eyeBridges or 0,controls.indoorLabel())
        out[#out+1]=("aligned holds=%d direct indoor returns=%d"):format(api.eyeHolds or 0,api.roomReturns or 0)
        out[#out+1]=api.mode.placement()
        out[#out+1]=api.mode.handoff()
        out[#out+1]=api.mode.sideReport()
        out[#out+1]=api.mode.framingReport()
        out[#out+1]=api.mode.handoffs()
        out[#out+1]=api.mode.sideReturns()
        out[#out+1]=api.mode.switchReport()
        out[#out+1]=api.mode.heightReport()
        out[#out+1]=api.mode.doorReport()
        out[#out+1]=api.zoom.report()
        out[#out+1]=api.zoom.phase()
        out[#out+1]=api.zoom.regular()
        out[#out+1]=api.mode.blends()
        out[#out+1]=api.mode.continuity()
        out[#out+1]=api.mode.sync()
        out[#out+1]=api.mode.response()
        out[#out+1]=api.mode.travel()
        out[#out+1]=api.mode.look()
        out[#out+1]=("foot settled idle=%s..%s moving=%s..%s"):format(
            val(walking.idle.lo),val(walking.idle.hi),val(walking.moving.lo),val(walking.moving.hi))
        out[#out+1]=api.body.report()
        out[#out+1]=api.body.tracking()
        out[#out+1]=api.near.candidates()
        out[#out+1]=("ride settled idle=%s..%s moving=%s..%s"):format(
            val(riding.idle.lo),val(riding.idle.hi),val(riding.moving.lo),val(riding.moving.hi))
        for _,id in ipairs({"foot","mount","boost"}) do
            local p,r=profiles[id],ranges[id]
            if p then
                for _,k in ipairs({"manager","branch","live","mark","fast"}) do
                    if p[k] then out[#out+1]=id.." "..k.." "..p[k] end
                end
            end
            if r.lo then
                out[#out+1]=("%s sampled arm=%s..%s last offset=%s centered=%s"):format(
                    id,val(r.lo),val(r.hi),val(r.side),r.centered and "yes" or "no")
            end
        end
    end
    -- The public camera wrapper can have no CoreModule. Match the same
    -- source and timing as "foot live", including between controller ticks.
    local function trace(pc,pawn,cam,now)
        local o=context
        if o then o.rideReady=nil end
        if not o or o.pc~=pc or o.pawn~=pawn or o.cam~=cam or not valid(o.sys)
            or o.target~=call(pc,"GetViewTarget") then return end
        local b=o.sampleTime==now and o.testBody or snapshot(source(o))
        local room=call(o.sys,"IsIndoorCameraActive")
        if type(room)~="boolean" then room=nil end
        -- Observe the live origin independently of our requested height.
        -- The game can still be blending or replacing the previous pawn.
        local target=field(origin(o.sys),"TargetOffset")
        local z=field(target,"Z")
        -- Only acknowledge a stationary outdoor view. Wait beyond the
        -- animation where 42 lost its offsets before permitting a return.
        if api.raised and b and room==false and not o.saddle and o.testView
            and o.collision~="true" and math.abs(b.length-800)<.5 and o.fov and math.abs(o.fov-90)<.5
            and api.lab.stationary(o) and not api.near.guard(o,o.testView,false) then
            if o.mode=="foot" and finite(z) and math.abs(z-35)<.1 and math.abs(b.y-56)<.5 then
                o.rideReady="foot"
            elseif o.mode=="mount" and now-o.since>=4 then
                o.rideReady="mount"
            end
        end
        return room,b,z,field(target,"X"),field(target,"Y")
    end
    -- Keep the original cap separate from the moving request. Repeated
    -- ticks still reach the game without restarting the camera blend.
    local function rideWheel(direction,now)
        local o=context
        if not o or o.mode~="mount" or not api.controls.extended or o.frameFailed then return end
        local sign=direction=="in" and -1 or 1
        if o.rideBlend and o.rideBlend.direction==sign then return end
        if sign<0 then
            if not o.rideArm and not o.rideBlend then return end
            o.rideLimit=o.rideLimit or o.rideArm
        else
            if not o.rideLimit or o.saddle or not o.length or now-o.sampleTime>=.35
                or o.collision=="true" or not valid(o.sys) or api.near.guard(o,o.testView,false) then return end
            -- The last cached sample can precede release by a frame. Check
            -- the actual native stop on this tick, even on a quick reversal.
            local length=field(origin(o.sys),"SpringArmLength")
            if not o.rideBlend and (not finite(length) or math.abs(length-800)>=.1) then return end
        end
        local from=o.rideArm or 800
        o.rideBlend={direction=sign,last=now,from=from,delta=(sign<0 and 800 or o.rideLimit)-from,slope=0}
        return true
    end
    local function cameraFor(pawn,cam)
        if context and context.pawn==pawn and context.sys then return context.sys end
        return cam
    end
    return {cameraFor=cameraFor,trace=trace,rideWheel=rideWheel,seatedLens=seatedLens,sameSeat=sameSeat,retain=retain,
        view=view,resolve=resolve,frame=frame,report=report,close=close,pause=pause,dismiss=ui.close,hideSeat=ui.hide,
        reset=reset,needsRefresh=function()return refresh end}
end
