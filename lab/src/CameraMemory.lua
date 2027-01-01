-- Persist only two on-foot arm lengths, in hundredths. A character, camera
-- handle, pivot, FOV or a shortened wall distance never belongs in this file.
return function(api,preview)
    local file,tag="DragoHorse_CameraPlusZoom.txt","DragoHorse_CameraPlusZoom"
    local m={}
    local saved,pending={},{}
    local loaded,dirty,candidate
    local area,switched,resume,fast
    local normalIndoor,sessionIndoor
    local returns,doors,parties,lastPath=0,0,0,"none"
    local rechecks=0
    local state,writes,restores="default",0,0
    local last="idle"
    local function read()
        if preview then return "CZ1 80000 18000" end
        local dir=api.field(api.field(api.field(_SP,"PathUtil"),"DirectoryType"),"Saved")
        if not dir then return end
        local data=api.call(_SP.LoadManager,"LoadFileToString",file,tag,dir)
        if type(data)=="string" and #data<=32 then return data:match("^%s*(CZ1 %d+ %d+)%s*$") end
    end
    local function decode(s,lo,hi)
        if not s or #s>6 then return end
        if s=="0" then return 0 end
        -- tonumber is optional in the navigation environment.
        local value=0
        for i=1,#s do
            value=value*10+("0123456789"):find(s:sub(i,i),1,true)-1
        end
        if value>=lo and value<=hi then return value end
    end
    local function load()
        if loaded then return end
        api.controls.load()
        loaded=true
        local data=read()
        if not data then return end
        local a,b=data:match("^CZ1 (%d+) (%d+)$")
        local min,max=api.zoom.bounds(false)
        a=decode(a,min*100,max*100)
        min,max=api.zoom.bounds(true)
        b=decode(b,min*100,max*100)
        if not a or not b then state="invalid";return end
        if a>0 then saved[false],pending[false]=a,a end
        if b>0 then saved[true],pending[true]=b,b end
        state="loaded"
    end
    local function save(a,b)
        if preview then saved[false],saved[true]=a,b;return end
        if saved[false]==a and saved[true]==b then last="unchanged";return end
        -- Even an outdoor wheel event during a map handoff must write
        -- only the regular indoor slot to disk.
        local diskIndoor=b
        if api.wideIndoor then diskIndoor=normalIndoor end
        local data=("CZ1 %d %d"):format(a or 0,diskIndoor or 0)
        local ok,done=pcall(api.write,file,data)
        if ok and done and read()==data then
            saved[false],saved[true],state,writes=a,b,"saved",writes+1
            last="verified"
        else state,last="save unavailable","write failed" end
    end
    -- Use a separate volatile indoor slot when expanded zoom is enabled.
    -- Never decode or serialize an extended quest distance as a normal room.
    function m.indoorRange(active)
        active=active==true
        if active==(api.wideIndoor==true) then return end
        load()
        if active then
            normalIndoor=saved[true]
            saved[true]=sessionIndoor or normalIndoor
        else
            sessionIndoor,saved[true]=saved[true],normalIndoor
        end
        api.wideIndoor=active
        pending[true]=saved[true]
        if resume and resume.room then resume=nil end
        if dirty and dirty.room~=false then dirty=nil end
        if fast and fast.room then fast=nil end
        candidate=nil
    end
    function m.restrict()
        if api.controls.extended then return end
        m.indoorRange(false)
        sessionIndoor=nil
        local function trim(room)
            local lo,hi=api.zoom.bounds(room)
            local function clamp(x) return x and math.min(hi*100,math.max(lo*100,x)) end
            pending[room]=clamp(pending[room])
            return clamp(saved[room])
        end
        -- Both slots change together. Keep the active session in range
        -- even when the storage service refuses the write.
        local outside,inside=trim(false),trim(true)
        save(outside,inside)
        saved[false],saved[true]=outside,inside
        if resume then
            local lo,hi=api.zoom.bounds(resume.room)
            resume.value=math.min(hi*100,math.max(lo*100,resume.value))
        end
    end
    function m.reset()
        if dirty then last="interrupted" end
        dirty,candidate=nil,nil
    end
    -- Preserve only a number from the last verified exploration request.
    -- A menu may arrive before the wheel's save delay expires. In that case
    -- wait for confirmation after the interruption before writing anything.
    function m.interrupt(room,length)
        if type(room)~="boolean" then return end
        local value=saved[room]
        if dirty and type(length)=="number" then
            local lo,hi=api.zoom.bounds(room)
            if length>=lo and length<=hi then value=math.floor(length*100+.5) end
        end
        if value then resume={room=room,value=value} end
    end
    -- In Game sensitivity an ordinary native stop owns no correction.
    -- Wake on the first exploration sample after a menu, but leave a
    -- matching native stop alone. Never promote a pending startup restore.
    function m.pause()
        if area~=nil and not resume and not dirty and not fast then
            if saved[area] and not pending[area] then
                resume={room=area,value=saved[area],passive=true}
            end
            pending[area]=saved[area]
            candidate=nil
        end
    end
    function m.switch() switched=true end
    function m.preferred(room) return saved[room] and saved[room]/100 end
    function m.enterEye(room)
        pending[room],fast,resume,candidate=nil,nil,nil,nil
    end
    function m.wake() return resume or (dirty and dirty.wake) or (switched and (saved[false] or saved[true])) end
    function m.quick(room) return fast and fast.room==room and pending[room] and not dirty end
    function m.party(room) return m.quick(room) and fast.path=="party" end
    function m.waiting(now)
        return fast and now-fast.start<.65 and not dirty
    end
    -- If the game's own transition supersedes a request, re-arm just
    -- the saved scalar for two stable native samples. The slow path has
    -- no further retry. A subsequent wheel event always takes precedence.
    function m.recheck(room)
        if dirty or not saved[room] or room~=area then return end
        pending[room],candidate,fast=saved[room],nil,nil
        rechecks,state=rechecks+1,"rechecking"
    end
    -- Do not sample game-owned menu or dialogue shots. The camera guard
    -- calls visit only after it recognizes the local exploration view.
    function m.visit(room,now)
        if switched or (area~=nil and room~=area) then
            candidate=nil
            if dirty and dirty.room~=nil and dirty.room~=room then dirty=nil end
            pending[room]=saved[room]
            local nativeWide=pending[room]==(room and 18000 or 80000)
            fast=pending[room] and not nativeWide and {room=room,path=switched and "party" or "door",start=now}
        elseif resume and resume.room==room and not dirty then
            candidate=nil
            pending[room]=resume.value
            fast={room=room,path="resume",start=now,passive=resume.passive}
        end
        if fast and (dirty or now-fast.start>1.5) then fast=nil end
        area,switched,resume=room,false,nil
    end
    function m.take(room,now,shot,framing)
        if not m.quick(room) then return end
        local goal,path=pending[room],fast.path
        if fast.passive then
            local stop=api.zoom.native(shot,room)
            if not stop then return end
            if math.abs(goal-stop*100)<=1 and not framing then
                fast,pending[room],candidate,state=nil,nil,nil,"matched"
                return
            end
        end
        fast,pending[room],candidate=nil,nil,nil
        if path=="resume" then returns=returns+1
        elseif path=="door" then doors=doors+1
        else parties=parties+1 end
        if goal~=saved[room] then dirty={room=room,time=now} end
        restores,state,lastPath=restores+1,"requested",path
        return goal/100,path
    end
    function m.testReady(room)
        return not dirty and not fast and not resume and not switched and not pending[room]
    end
    function m.turn(now)
        -- Wheel input on the very first frame back still needs early
        -- registry resolution, even though it cancels the saved target.
        local wake=resume~=nil or (dirty and dirty.wake)
        if resume then pending[resume.room]=nil end
        fast,resume=nil,nil
        dirty,candidate,last={time=now,wake=wake},nil,"waiting for stable zoom"
    end
    function m.active(now,body,v)
        load()
        -- Survey 24 timed out while a native 553.6 stop was still at
        -- 553.3. Keep the two matching samples, including the FOV check.
        if dirty and now-dirty.time>(dirty.tracking and 5 or 2.1) then
            local why=last
            m.reset()
            last="timeout "..why
        end
        -- Avoid waking the registry checks for a wall, a special FOV or
        -- a pending indoor preference while exploring the street.
        if body and type(v.fov)=="number" and v.collision~="true" then
            if resume or fast then return true end
            local track=dirty or switched or saved[false] or saved[true]
            if track and (dirty or switched or area~=false or pending[false])
                and math.abs(v.fov-api.zoom.fov(body.length,false))<=.4 then return true end
            if track and (dirty or switched or area~=true or pending[true])
                and body.length<=(api.wideIndoor and 1000.1 or 300.1) and math.abs(v.fov-80)<=.4 then return true end
        end
        candidate=nil
    end
    -- Caller has already verified the live exploration camera and owner.
    -- A deliberate scroll wins even if it arrives during startup.
    function m.observe(room,now,shot,corrected)
        if dirty then
            if dirty.room~=nil and dirty.room~=room then m.reset();return end
            dirty.room=room
            pending[room]=nil
            if now-dirty.time<.45 then return end
        elseif corrected or not pending[room] then candidate=nil;return end
        if not shot or math.abs(shot.fov-api.zoom.fov(shot.length,room))>.4 then
            if dirty then last="view obstructed or settling" end
            candidate=nil;return
        end
        -- Native interpolation can approach 346.4 without ever repeating
        -- the same hundredth. Compare against a known stop on both axes.
        if dirty then dirty.tracking=true end
        local length=corrected and shot.length or api.zoom.native(shot,room)
        if not length then last="between stops";candidate=nil;return end
        local value=math.floor(length*100+.5)
        local lo,hi=api.zoom.bounds(room)
        if value<lo*100 or value>hi*100 then candidate=nil;return end
        if not candidate or candidate.room~=room or candidate.value~=value then
            candidate={time=now,room=room,value=value}
            return
        end
        if now-candidate.time<(dirty and .15 or .24) then return end
        candidate=nil
        if dirty then
            dirty=nil
            if room and api.wideIndoor then
                saved[true],last=value,"Indoor session"
            elseif room then save(saved[false],value) else save(value,saved[true]) end
            return
        end
        local goal=pending[room]
        pending[room],fast=nil,nil
        if math.abs(goal-value)<=1 then state="matched";return end
        restores,state=restores+1,"requested"
        return goal/100
    end
    function m.confirm() state="restored" end
    function m.report()
        return ("zoom memory=%s outdoor %.2f indoor %.2f writes %d requests %d last wheel=%s resumes %d doors %d parties %d path %s rechecks %d"):format(
            state,(saved[false] or 0)/100,(saved[true] or 0)/100,writes,restores,last,
            returns,doors,parties,lastPath,rechecks)
    end
    return m
end
