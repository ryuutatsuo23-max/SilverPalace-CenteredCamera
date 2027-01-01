-- An explicit Home edit or saved opt-in on a recognized seat can
-- borrow a camera request. No writes to the pose, the
-- exploration zoom slots, standing settings, lens FOV or input bindings.
return function(api)
    local field,call=api.field,api.call
    local seat={status="Game camera",edits=0,stops=0,misses=0}
    local active,request,locked
    local file="DragoHorse_CameraPlusSeat.txt"
    local modeFile="DragoHorse_CameraPlusSeatMode.txt"
    local modeLoaded,enabled,modeSaved,recalls=false,false,true,0
    local function preference()
        local dir=field(field(field(_SP,"PathUtil"),"DirectoryType"),"Saved")
        if not dir then return end
        local text=call(_SP.LoadManager,"LoadFileToString",modeFile,"DragoHorse_CameraPlusSeatMode",dir)
        if type(text)=="string" and #text<=12 then return text:match("^%s*(SM1 [01])%s*$") end
    end
    local function rememberMode(on)
        modeLoaded,enabled=true,on
        local text=on and "SM1 1" or "SM1 0"
        local ok,done=pcall(api.write,modeFile,text)
        modeSaved=ok and done and preference()==text
        if not modeSaved then seat.status="Seat switch not saved" end
    end
    function seat.enabled() return enabled end
    function seat.preference()
        return ("seat auto=%s saved=%s recalls=%d early=%d"):format(
            not modeLoaded and "unread" or enabled and "On" or "Off",modeSaved and "yes" or "no",recalls,api.seatEarly or 0)
    end
    local saved,loaded,storage=nil,false,"default"
    seat.writes,seat.restores=0,0
    local function read()
        local dir=field(field(field(_SP,"PathUtil"),"DirectoryType"),"Saved")
        if not dir then return end
        local text=call(_SP.LoadManager,"LoadFileToString",file,"DragoHorse_CameraPlusSeat",dir)
        if type(text)=="string" and #text<=36 then return text:match("^%s*(CS1 %d+ %-?%d+ %-?%d+)%s*$") end
    end
    -- Navigation can omit tonumber. Decode only bounded decimal integers.
    local function integer(s,limit)
        local minus=s:sub(1,1)=="-"
        if minus then s=s:sub(2) end
        if #s>6 then return end
        local n=0
        for i=1,#s do n=n*10+("0123456789"):find(s:sub(i,i),1,true)-1 end
        if n<=limit then return minus and -n or n end
    end
    local function load()
        if loaded then return end
        loaded=true
        local text=read()
        if not text or text=="CS1 0 0 0" then return end
        local d,h,y=text:match("^CS1 (%d+) (%-?%d+) (%-?%d+)$")
        d,h,y=integer(d,100000),integer(h,80),integer(y,96)
        if d and d>=3000 and h and h%5==0 and y and y%8==0 then
            saved,storage={distance=d/100,height=h,side=y},"loaded"
        else storage="invalid" end
    end
    local function save(v)
        local text=v and ("CS1 %d %d %d"):format(math.floor(v.distance*100+.5),v.height,v.side) or "CS1 0 0 0"
        local ok,done=pcall(api.write,file,text)
        if ok and done and read()==text then
            saved=v and {distance=v.distance,height=v.height,side=v.side} or nil
            seat.writes,storage=seat.writes+1,"verified"
        else storage="unavailable" end
    end
    local function valid(obj) return call(obj,"IsValid")==true end
    local function finite(v) return type(v)=="number" and math.abs(v)<10000 end
    local function near(x,y,epsilon) return finite(x) and finite(y) and math.abs(x-y)<epsilon end
    -- Keep only the measured standing pose for the current player. Never
    -- copy a seat socket back into the exploration zoom slots or a new pawn.
    local home
    function seat.depart(o,now)
        home=nil
        local b=o and o.testBody
        local v=o and o.testView
        if not b or not v or o.mode~="foot" or not o.sys or not valid(o.sys)
            or v.collision=="true" or api.near.active() or api.raised or api.lab.running()
            or math.abs(b.x)>.5 or math.abs(b.z)>=100 or now-o.sampleTime>.6 then return end
        local room=call(o.sys,"IsIndoorCameraActive")
        if type(room)~="boolean" then return end
        local lo,hi=api.zoom.bounds(room)
        if b.length<lo or b.length>hi or not finite(v.fov) or math.abs(v.fov-api.zoom.fov(b.length,room))>.5 then return end
        home={world=o.world,pc=o.pc,pawn=o.pawn,cam=o.cam,manager=o.manager,sys=o.sys,target=o.target,
              room=room,z=b.z,length=b.length,untilTime=now+4,
              outdoor=room and o.beforeRoom or o.seatOutdoor}
    end
    local function same(c)
        return home and home.pc==c.pc and home.pawn==c.pawn and home.world==c.world
            and home.cam==c.cam and home.manager==c.manager and home.sys==c.sys
    end
    function seat.cancelHome() home=nil end
    -- Preserve the visual starting point before Stop restores the underlying
    -- seat. Only a recent confirmed shot can seed a standing transition.
    function seat.leave(now)
        local b,v=seat.live,seat.values
        if not (home and active and same(active) and request and request.confirmed
            and b and v and not request.miss and request.measured and now-request.measured<=.40
            and near(b.length,v.distance,.5) and near(b.y,v.y+v.side,.5)
            and near(b.z,v.z+v.height,.5) and math.abs(b.x)<.5
            and math.abs(b.z)<150 and math.abs(b.y)<=96.5) then return end
        -- A long frame can separate the last seated update from the first
        -- foot update. Recheck the live pose before trusting older samples.
        if now-request.measured>.18 then
            local bone=field(field(active.sys,"CoreModule"),"OriginCameraBoneInfo")
            local socket=field(bone,"SocketOffset")
            if not (near(field(bone,"SpringArmLength"),b.length,.1)
                and near(field(socket,"X"),b.x,.1) and near(field(socket,"Y"),b.y,.1)
                and near(field(socket,"Z"),b.z,.1)) then return end
        end
        home.shot={length=b.length,x=b.x,y=b.y,z=b.z,base=v.base,y0=v.y,z0=v.z,time=now}
    end
    function seat.pending(now)
        if home and now>home.untilTime then home=nil end
        return home and home.visited
    end
    -- Stop can succeed while the camera proxy still publishes our portrait.
    -- Use its verified underlying seat for this one comparison. Waiting for
    -- the native pose to become visible causes a 1-2 tick flash on Get Up.
    function seat.released(o,room,now,b)
        local p=home and home.shot
        if not (p and not request and not locked and same(o) and home.target==o.target
            and home.room==room and now-p.time<.40 and near(b.length,p.length,.1)
            and near(b.z,p.z,.1) and near(b.y,p.y,.1) and near(b.x,p.x,.1)) then return end
        return {length=p.base,x=p.x,y=p.y0,z=p.z0}
    end
    function seat.take(o,room,now)
        if not seat.pending(now) then return end
        local ok=same(o) and home.target==o.target and home.room==room
        local result=home
        home=nil
        if ok then
            o.seatOutdoor=result.outdoor
            return result
        end
    end
    local function release()
        if not request then return not locked end
        local r=request
        if locked then return false end
        if not valid(r.sys) or r.tries>=3 then
            locked,request=true,nil
            api.mode.seatFault()
            seat.status="Camera reset needed"
            return false
        end
        r.tries=r.tries+1
        if call(r.sys,"StopStateEntryPointModify",r.handle)~=true then
            seat.status="Restoring camera"
            return false
        end
        request=nil
        if seat.status=="Restoring camera" then seat.status="Game camera" end
        seat.stops=seat.stops+1
        return true
    end
    function seat.reset(reason)
        if active and not locked then seat.status=reason or "Game camera" end
        seat.rising=nil
        active,seat.values=nil,nil
        return release()
    end
    function seat.clear() return not request end
    local function identifiable(c)
        return c and api.mode.seatAvailable() and not api.raised and not api.lab.running()
            and valid(c.sys) and valid(c.manager) and valid(c.target) and field(c.manager,"PCOwner")==c.pc
            and (c.target==c.pawn or api.className(c.target)=="SPCameraManagerProxyActor")
            and call(c.sys,"IsObserveCameraActive")~=true and not field(c.sys,"bDialogueCameraActive")
    end
    local function guarded(c) return identifiable(c) and api.lab.stationary(c) end
    local function apply(now)
        local v,c=seat.values,active
        local tag=field(field(UE,"EStateModifyTag"),"BattleFieldModify")
        local ep=field(field(UE,"EModifyCameraStateAvailableEPID"),"VELOCITY_EXPLORE")
        if not guarded(c) then return seat.reset("Seat camera changed") end
        if tag==nil or ep==nil then return seat.reset("Seat route unavailable") end
        if not field(c.sys,"StopStateEntryPointModify") or not field(c.sys,"EnableStateEntryPointModify") then
            return seat.reset("Seat API unavailable")
        end
        seat.lastError=nil
        local ok,cfg,why=pcall(api.mode.seatConfig,v)
        if not ok then
            seat.lastError=type(cfg)=="string" and cfg:gsub("[%c]"," "):sub(1,150) or type(cfg)
            return seat.reset("Seat binding error")
        end
        if not cfg then return seat.reset(why) end
        if not release() then active,seat.values=nil,nil;return end
        local accepted,h=pcall(api.mode.submit,c.sys,ep,tag,cfg)
        if not accepted or h==false then return seat.reset("Seat request rejected") end
        if type(h)~="userdata" and type(h)~="table" then
            locked=true
            api.mode.seatFault()
            seat.status="Camera reset needed"
            return seat.reset()
        end
        request={sys=c.sys,handle=h,tries=0,start=now}
        seat.edits=seat.edits+1
        seat.status="Checking seat framing"
    end
    -- Named chairs can use their own camera. For generic Interact require a
    -- direct return path and a stable native bench or sofa lens from Survey 47.
    local function recall(c,now,b)
        if c.tried or locked or api.seatCursor then return end
        if not modeLoaded then enabled=preference()=="SM1 1";modeLoaded=true end
        if not enabled then return end
        if not b or not guarded(c) or field(c.pc,"bShowMouseCursor")~=false
            or field(c.pc,"bCinematicMode") or call(c.pawn,"IsAiming")==true then c.since=nil;return end
        local room=call(c.sys,"IsIndoorCameraActive")
        local named=c.named==true
        local standard=api.interaction and same(c) and home.target==c.target and home.room==room
            and near(b.x,0,.1) and near(b.y,0,.1) and (
                (room and near(b.length,180,.5) and near(b.z,-20,.5))
                or (room==false and ((near(b.length,800,.5) and near(b.z,-40,.5))
                    or (near(b.length,100,.5) and near(b.z,-18,.5)))))
        if not named and not standard then c.since=nil;return end
        if not c.since or not near(b.length,c.base,.1) or not near(b.z,c.z,.1) or not near(b.y,c.y,.1) then
            c.since,c.base,c.z,c.y=now,b.length,b.z,b.y
            return
        end
        if now-c.since<.35 then return end
        c.tried=true
        seat.edit(c,now,4,1,true)
        if active then recalls=recalls+1 end
    end
    -- Check the native arm and socket independently of the menu. A valid
    -- handle alone does not prove a scenario camera uses the requested EP.
    function seat.watch(c,now,b)
        seat.live=b
        if home then
            if now>home.untilTime or (c.sys and not same(c)) then home=nil
            elseif b and same(c) then
                home.visited,home.untilTime=true,now+1.5
                if not request then home.seatZ=b.z end
            end
        end
        if not active then
            if request then release() else recall(c,now,b) end
            return
        end
        if c~=active or not identifiable(c) or not b then return seat.reset("Seat camera changed") end
        local v=seat.values
        -- During Get Up the pawn starts moving before Interactive ends.
        -- Keep a proven shot briefly, without issuing any new camera edits.
        if not api.lab.stationary(c) then
            local velocity=call(c.pawn,"GetVelocity")
            local x,y=field(velocity,"X"),field(velocity,"Y")
            if not (home and request and request.confirmed and not api.seatCursor and not request.miss
                and same(c) and finite(x) and finite(y) and x*x+y*y<=600*600
                and near(b.length,v.distance,.5) and near(b.y,v.y+v.side,.5)
                and near(b.z,v.z+v.height,.5)) then return seat.reset("Seat camera changed") end
            request.rising=request.rising or now
            -- The cafe can report Interactive for 1.96s at five updates/s.
            -- Allow up to three late frames, with a hard limit on motion.
            request.gap=math.max(request.gap or 0,now-(request.measured or now))
            if now-request.rising>1.85+math.min(.70,3*request.gap) then return seat.reset("Seat motion") end
            seat.rising=true
            request.measured=now
            return
        elseif request then request.rising,request.gap,seat.rising=nil,nil,nil end
        if not request then
            -- The native wheel is still available before the first edit.
            if b.length<30 or b.length>1000 or math.abs(b.x)>150
                or math.abs(b.y)>200 or math.abs(b.z)>250 then return seat.reset("Seat camera changed") end
            v.base,v.distance,v.x,v.y,v.z=b.length,b.length,b.x,b.y,b.z
            return
        end
        local matches=near(b.length,v.distance,.5) and near(b.y,v.y+v.side,.5) and near(b.z,v.z+v.height,.5)
        -- A backgrounded game can publish the native lens again. Never
        -- compete with it in the background. Reapply once on focus only
        -- for the exact original camera and a previously confirmed shot.
        if api.seatCursor and request.confirmed then
            request.away,request.miss=true,nil
            return
        end
        if request.away then
            request.away=nil
            if not matches and near(b.length,v.base,.5) and near(b.x,v.x,.5)
                and near(b.y,v.y,.5) and near(b.z,v.z,.5) then return apply(now) end
        end
        if matches then
            request.miss,request.confirmed,request.measured=nil,true,now
            -- Persist only after the actual arm and both offsets agree.
            if v.dirty then v.dirty=nil;save(v) end
            seat.status=storage=="unavailable" and "Seat save unavailable" or "Seat framing"
        else
            request.miss=request.miss or now
            if now-request.miss>.75 then
                seat.misses=seat.misses+1
                seat.reset("Game kept seat camera")
            end
        end
    end
    function seat.edit(c,now,id,delta,automatic)
        if request and request.rising then return end
        if id==4 and delta<0 then
            if not seat.reset() then return end
            if c then c.tried=true end
            rememberMode(false)
            loaded=true
            save(nil)
            seat.status=storage=="verified" and "Seat settings cleared" or "Seat save unavailable"
            return
        end
        if id==4 and active then
            if automatic then return end
            if c then c.tried=true end
            seat.reset()
            rememberMode(false)
            return
        end
        if locked then return end
        local b=seat.live
        if id==4 then
            if not guarded(c) or not b or b.length<30 or b.length>1000 or math.abs(b.x)>150
                or math.abs(b.y)>200 or math.abs(b.z)>250 or request then
                seat.status="Seat control unavailable"
                return
            end
            c.tried=true
            active=c
            seat.values={x=b.x,y=b.y,z=b.z,base=b.length,distance=b.length,side=0,height=0}
            seat.status="Seat controls ready"
            load()
            if saved and (math.abs(saved.distance-b.length)>.01 or saved.side~=0 or saved.height~=0) then
                seat.values.distance,seat.values.height,seat.values.side=saved.distance,saved.height,saved.side
                apply(now)
            end
            if active and not automatic then rememberMode(true) end
            return
        end
        if not active or not b or active~=c then return end
        local v=seat.values
        local key=id==5 and "distance" or id==13 and "height" or "side"
        local value=id==5 and v.base or 0
        if id==5 and delta~=0 then
            -- Reversible stops include the original shot even if it is fractional.
            local here=v.distance
            local step=(here>200 or (here==200 and delta>0)) and 40 or 10
            local index=(here-200)/step
            local nextStop=delta>0 and math.floor(index)+1 or math.ceil(index)-1
            value=math.max(30,math.min(1000,200+step*nextStop))
            if (here-v.base)*(value-v.base)<0 then value=v.base end
        elseif delta~=0 then
            local limit,step=id==13 and 80 or 96,id==13 and 5 or 8
            value=math.max(-limit,math.min(limit,v[key]+step*delta))
        end
        if v[key]==value then return end
        v[key],v.dirty=value,true
        if v.height==0 and v.side==0 and v.distance==v.base then
            if release() then
                v.dirty=nil
                save(nil)
                seat.status=storage=="verified" and "Seat controls ready" or "Seat save unavailable"
            else active,seat.values=nil,nil end
        else apply(now) end
    end
    function seat.report()
        local v,b=seat.values,seat.live
        return ("seat framing=%s edits=%d releases=%d misses=%d desired=%s live=%s"):format(
            seat.status,seat.edits,seat.stops,seat.misses,v and ("%.1f/%d/%d"):format(v.distance,v.height,v.side) or "-",
            b and ("%.1f/%.1f/%.1f"):format(b.length,b.z,b.y) or "-")..(seat.lastError and " detail="..seat.lastError or "")
            ..("\nseat memory=%s writes=%d standing restores=%d smooth returns=%d"):format(
                storage,seat.writes,seat.restores,api.smoothReturns or 0)
    end
    return seat
end
