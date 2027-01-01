-- Private Survey 53 only. Camera actions run on the existing local camera
-- route. There is no input playback, process control or video access in Lua.
return function(api)
    local lab={enabled=false}
    local rows,serial,frame,marks,errors={},0,0,0,0
    local last,untilTime,msg,mark,run=0,0,nil,nil,nil
    local result,phase="Start","idle"
    local function say(now,s) msg,untilTime=s,now+2.5 end
    function lab.notice(now) if now<untilTime then return msg end end
    function lab.running() return run~=nil end
    function lab.button() return run and "Stop" or result end
    function lab.hint()
        return run and ("Stop with Right   /   "..phase) or (api.raised and "Left to restore your camera" or
            lab.enabled and "Right to run   /   Left for +35 test" or "Stand still, centered. Right to run")
    end
    function lab.report()
        return ("private tests=%s checks=%s stage=%s trace=%d frames=%d marks=%d errors=%d face=%s"):format(
            lab.enabled and "On" or "Off",result,phase,serial,frame,marks,errors,api.body.faceLabel())
    end
    -- Eight rotating, complete blocks. The helper uses the file write
    -- timestamp of each block as a fresh anchor for its final tick.
    local function flush(now,status)
        if #rows==0 then return end
        local id=serial+1
        local head=("T53 %d %.6f %s %d\n"):format(id,now,status,#rows)
        local ok,done=pcall(api.write,"DragoHorse_CameraTrace"..(id%8)..".txt",
            head..table.concat(rows,"\n").."\nEND "..id)
        if ok and done then serial=id
        else
            errors=errors+1
            say(now,"Trace write failed")
            if errors>=3 then lab.enabled=false;lab.restore();lab.cancel("storage") end
        end
        last,rows=now,{}
    end
    function lab.toggle(now)
        if lab.enabled then lab.restore() end
        lab.enabled=not lab.enabled
        if lab.enabled then errors,last=0,now end
        lab.edge=lab.enabled and "start" or "stop"
        say(now,lab.enabled and "Trace on. Use PC helper to archive" or "Trace off")
    end
    function lab.mark(now)
        marks=marks+1
        mark=marks
        say(now,"Issue marked  #"..marks)
    end
    local function num(v)
        if type(v)=="number" and math.abs(v)<100000 then return ("%.3f"):format(v) end
        return ""
    end
    -- Read only the driver's confirmed F6 manager during Detailed trace.
    -- Save relative displacement, never the level origin or world position.
    local lens,ox,oy,oz
    local function photo()
        local m=lab.enabled and api.propLens or nil
        if lens~=m then lens,ox,oy,oz=m,nil,nil,nil end
        if not m then return end
        local pos=api.call(m,"GetCameraLocation")
        if not pos then return end
        local x,y,z=api.field(pos,"X"),api.field(pos,"Y"),api.field(pos,"Z")
        if not (type(x)=="number" and type(y)=="number" and type(z)=="number"
            and math.abs(x)<1e9 and math.abs(y)<1e9 and math.abs(z)<1e9) then return end
        if not ox then ox,oy,oz=x,y,z end
        local rot=api.call(m,"GetCameraRotation")
        return x-ox,y-oy,z-oz,rot and api.field(rot,"Pitch"),api.call(m,"GetFOVAngle")
    end
    function lab.tick(now,state,v,room,delta,live,targetZ,targetX,targetY)
        if not lab.enabled and not mark and not lab.edge then return end
        frame=frame+1
        local goal,request,lost,x,y,side,z,progress,door=api.mode.trace()
        local speed,neck,head,clearance,gate,wanted,lead,inset=api.body.trace()
        v=v or {}
        local area=room==true and "indoor" or room==false and "outdoor" or ""
        local fp=api.near.active()
        local height,lift,ride,scaled,bridge,waiting,transit,deferred,rideArm,rideBlend,rideWait,blockedHeight=api.mode.framing()
        local shadow=api.body.shadow()
        local preview=not shadow and api.body.full() and "face" or api.body.shown() and "body" or fp and "hidden" or "normal"
        local event=lab.edge or (lab.enabled and "data" or "single")
        local seat=api.seat and api.seat.values
        local dx,dy,dz,pitch,fov=photo()
        rows[#rows+1]=table.concat({frame,("%.6f"):format(now),state,area,phase,delta or 0,
            num(live and live.length or v.arm),num(v.back),num(v.lateral),num(v.rise),num(v.fov),num(v.pitch),num(v.yaw),
            v.collision or "",num(goal),num(request),lost,num(x),num(y),num(side),fp and 1 or 0,
            preview,mark or 0,api.controls.level,room~=nil and num(api.memory.preferred(room)) or "",
            num(live and live.z),num(live and live.y),num(speed),num(neck),num(head),
            num(clearance),gate or "",wanted or 0,num(z),num(lead),num(progress),
            height,lift%1==0 and lift or num(lift),ride,shadow and 1 or 0,scaled and 1 or 0,bridge and 1 or 0,
            waiting and 1 or 0,api.body.shown() and not api.body.visible() and 1 or 0,
            transit and 1 or 0,deferred and 1 or 0,api.body.casting() and 1 or 0,num(rideArm),rideBlend or 0,rideWait and 1 or 0,
            door or 0,num(inset),api.wideIndoor and 1 or 0,api.eyeRepairs or 0,api.eyeBridges or 0,api.lateRepairs or 0,
            api.seated and 1 or 0,num(api.seatWorld),num(targetZ),blockedHeight and 1 or 0,api.controls.width or 0,
            api.interaction and 1 or 0,api.eyeHolds or 0,api.roomReturns or 0,
            api.seatSolid and 1 or 0,api.raised and 1 or 0,api.partySwaps or 0,api.landings or 0,
            api.seatCursor and 1 or 0,num(targetX),num(targetY),num(seat and seat.distance),
            num(seat and seat.height),num(seat and seat.side),api.blendProofs or 0,api.seat and api.seat.edits or 0,
            api.smoothReturns or 0,api.seat and api.seat.restores or 0,api.seat and api.seat.writes or 0,
            api.pauseKind or 0,api.pauseFallbacks or 0,api.portraitReturns or 0,api.outdoorRestores or 0,
            num(api.pauseWorld),api.seat and api.seat.rising and 1 or 0,
            api.seatEarly or 0,api.sprintLandings or 0,api.seat and api.seat.enabled and api.seat.enabled() and 1 or 0,
            api.props and api.props.count or 0,api.quickMounts or 0,api.props and api.props.path or 0,
            api.props and api.props.examined or 0,api.props and api.props.nearCount or 0,api.props and api.props.small or 0,
            api.props and api.props.sweeps or 0,api.props and api.props.hits or 0,
            api.props and api.props.grouped or 0,api.props and api.props.instances or 0,api.pacedDoors or 0,
            api.eyeCarry or 0,api.eyeRetry or 0,api.props and api.props.containers or 0,
            api.props and api.props.meshes or 0,api.props and api.props.localMeshes or 0,
            api.props and api.props.shared or 0,api.props and api.props.singles or 0,
            num(api.props and api.props.flag),api.props and api.props.renderHeld and 1 or 0,
            api.threshold and api.threshold.equal or 0,api.threshold and api.threshold.early or 0,
            api.threshold and api.threshold.partial or 0,num(api.threshold and api.threshold.speed),
            num(dx),num(dy),num(dz),num(pitch),num(fov)},",")
        if mark or lab.edge or #rows>=40 or now-last>=.25 then flush(now,event) end
        mark,lab.edge=nil,nil
    end
    function lab.close(now)
        lab.restore()
        if lab.enabled or #rows>0 then
            lab.enabled,lab.edge=false,"stop"
            lab.tick(now,"closed")
        end
    end
    local function standing(o)
        local v=api.call(o.pawn,"GetVelocity")
        local x,y,z=api.field(v,"X"),api.field(v,"Y"),api.field(v,"Z")
        return type(x)=="number" and type(y)=="number" and x*x+y*y<=9 and (z==nil or math.abs(z)<3)
    end
    lab.stationary=standing
    local function eligible(o,cursor)
        if not o or o.mode~="foot" or cursor or not o.testView or not o.length or o.collision=="true"
            or api.near.guard(o,o.testView,false) or not standing(o) then return end
        local room=api.call(o.sys,"IsIndoorCameraActive")
        if type(room)=="boolean" then return room end
    end
    -- Keep both user zoom slots and the session-only indoor slot outside
    -- this simulation. No preference write, even on a wheel or area change.
    function lab.restore()
        local saved=api.raised
        if not saved then return end
        api.mode.exit("end raised test")
        if api.mode.shoulder()~="Off" then api.mode.flipShoulder() end
        local c=api.controls
        c.level,c.extended,c.lift,c.width=saved.level,saved.extended,saved.lift,saved.width
        api.memory,api.wideIndoor,api.raised=saved.memory,saved.wide,nil
        api.memory.interrupt(false)
    end
    function lab.profile(o,now,cursor)
        if api.raised then lab.restore();say(now,"Original settings restored");return end
        if not lab.enabled or run or eligible(o,cursor)~=false or not api.mode.testReady()
            or not api.memory.testReady(false) or not o.offset or math.abs(o.offset)>.5 then
            say(now,"Trace on, stand centered outdoors")
            return
        end
        local c=api.controls
        local preview=api.newMemory(api,true)
        api.mode.exit("begin raised test")
        if api.mode.busy() or not api.near.available() then return end
        api.raised={level=c.level,extended=c.extended,lift=c.lift,width=c.width,
            memory=api.memory,wide=api.wideIndoor}
        c.level,c.extended,c.lift,c.width=0,false,35,56
        api.memory,api.wideIndoor=preview,false
        api.mode.flipShoulder()
        say(now,"Test +35 / +56. Left to restore")
    end
    function lab.start(o,now,cursor)
        if cursor then
            lab.armed=now+3
            say(now,"Release Alt to begin checks")
            return
        end
        if api.controls.lift~=0 and api.controls.lift~=25 then say(now,"Set Camera height to 0 first");return end
        local room=eligible(o,cursor)
        if room==nil or not api.mode.testReady(true) or not api.memory.testReady(room) then
            say(now,cursor and "Release Alt and use Right" or "Stand still in centered third person")
            return
        end
        local lo,hi=api.zoom.bounds(room)
        if o.length<lo-.01 or o.length>hi+.01 or not o.offset or math.abs(o.offset)>.5 then
            say(now,"Wait for the camera to settle");return
        end
        if not lab.enabled then lab.toggle(now) end
        run={room=room,start=o.length,next=now+.65,step=0,sign=o.length>(lo+hi)/2 and -1 or 1}
        result,phase="Running","ready"
        say(now,"Keep still. Right or Home stops")
    end
    function lab.cancel(why,reset)
        lab.armed=nil
        if not run then return end
        local r=run
        run=nil
        phase,result=why,"Stopped"
        if r.side and api.mode.shoulder()=="On" then api.mode.flipShoulder() end
        if not reset then
            api.mode.exit("lab stop")
            api.memory.pause()
        end
    end
    local stages={"shoulder","center","eye","body","return","fine","reset1","normal","reset2","fast","reset3","done"}
    function lab.advance(o,now,cursor)
        local r=run
        if not r then return end
        if eligible(o,cursor)~=r.room then return lab.cancel("interrupted") end
        if now<r.next then return end
        local i=r.step+1
        local ready=true
        if i==2 then ready=o.offset and math.abs(o.offset-api.controls.width)<.5
        elseif i==4 then ready=api.near.active()
        elseif i==5 then ready=api.body.shown()
        elseif i>=3 then ready=api.mode.testReady(true) and math.abs(o.length-(r.goal or r.start))<.1 end
        if not ready then
            if now-r.next>1.8 then lab.cancel("timeout") end
            return
        end
        r.step,r.next,phase=i,now+1.15,stages[i]
        if i<=2 then
            api.mode.flipShoulder()
            r.side=i==1
        elseif i==3 or i==5 then api.mode.toggle(o,false)
        elseif i==4 then api.body.toggle(true)
        elseif i<=11 then
            local level=i%2==0 and (i-4)/2 or nil
            r.goal=api.mode.testZoom(o,now,r.room,level,r.sign*3,r.start)
            if not r.goal then return lab.cancel("zoom") end
        else
            result,run="Complete",nil
            say(now,"Checks complete. Trace stays on")
        end
    end
    return lab
end
