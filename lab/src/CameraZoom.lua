-- Only the player's own controller can supply a wheel signal. Never bind a
-- global key, consume a game action or synthesize the opposite wheel input.
return function(api)
    local call,field=api.call,api.field
    local last,when,kind,quiet=nil,-1,"none",true
    local pulses,extra,duplicates=0,0,0
    local latest="none"
    -- A short pulse can fall between OnCoreTick samples. Sample the local
    -- controller in the world's timer phase as well. This callback
    -- only buffers wheel data. The normal navigation path still validates the
    -- view and owns all camera changes, mesh changes and input dispatch.
    local tap,disabled
    local ticks,caught,paired,invalid=0,0,0,0
    local normal={frames=0,inward=0,outward=0,recovered=0}
    local phase="idle"
    local function flush(t)
        t.buffer,t.mirror,t.echo=0,nil,nil
        t.inward,t.outward=0,0
    end
    local function stop()
        local t=tap
        if not t then return end
        tap=nil
        phase="idle"
        local ok=pcall(t.clear,t.pc,t.handle)
        if not ok then disabled,phase=true,"clear failed" end
    end
    local function reset()
        stop()
        last,when,kind,quiet=nil,-1,"none",true
    end
    local function validAxis(n)
        return type(n)=="number" and math.abs(n)<1e6
    end
    local function steps(n)
        return math.min(12,math.max(1,math.floor(math.abs(n)+.5)))
    end
    local function value(pc,keys)
        local axis=keys[1] and call(pc,"GetInputAnalogKeyState",keys[1])
        if validAxis(axis) and math.abs(axis)>.001 then return axis end
        local up=keys[2] and call(pc,"WasInputKeyJustPressed",keys[2])
        local down=keys[3] and call(pc,"WasInputKeyJustPressed",keys[3])
        if up~=down and (up==true or down==true) then return up and 1 or -1 end
    end
    local function tick(t)
        local f=t.frame()
        if type(f)~="number" or f<t.seen or f-t.seen>90 then
            stop()
            return
        end
        if f==t.sampled then return end
        t.sampled=f
        local pc=t.pc
        if f-t.seen>10 or field(pc,"bShowMouseCursor")~=false or field(pc,"bCinematicMode")
            or field(pc,"Pawn")~=t.pawn or call(pc,"IsLocalController")~=true
            or _SP.GetWorld()~=t.world then
            flush(t)
            return
        end
        ticks=ticks+1
        if t.regular then normal.frames=normal.frames+1 end
        local n=value(pc,t.keys)
        if not n then return end
        -- The controller may expose the same input before and after the
        -- navigation update. Match one observation, never debounce a run of
        -- successive axis pulses from the same phase.
        local mirror=t.mirror
        t.mirror=nil
        if mirror and mirror*n>0 and f-t.seen<=1 then
            paired=paired+1
            -- A button can report one notch from a longer axis burst.
            if not t.regular or steps(n)<=steps(mirror) then return end
            n=(n>0 and 1 or -1)*(steps(n)-steps(mirror))
        end
        if t.regular then
            if n>0 then t.inward=math.min(12,t.inward+n)
            else t.outward=math.min(12,t.outward-n) end
        else
            t.buffer=math.max(-12,math.min(12,t.buffer+n))
        end
    end
    local function listen(pc,keys,regular)
        if disabled then return end
        if tap and (tap.pc~=pc or tap.pawn~=field(pc,"Pawn") or tap.world~=_SP.GetWorld()) then stop() end
        if not tap then
            local lib=field(UE,"UKismetSystemLibrary")
            local start=field(lib,"K2_SetTimerDelegate")
            local clear=field(lib,"K2_ClearTimerHandle") or field(lib,"K2_ClearAndInvalidateTimerHandle")
            local frame=field(lib,"GetFrameCount")
            if not start or not clear or not frame then
                disabled,phase=true,"unavailable"
                return
            end
            local ok,f=pcall(frame)
            if not ok or type(f)~="number" then
                disabled,phase=true,"unavailable"
                return
            end
            local t={pc=pc,pawn=field(pc,"Pawn"),world=_SP.GetWorld(),frame=frame,clear=clear,
                     keys=keys,first=f,seen=f,buffer=0}
            local function capture()
                if tap~=t then return end
                if not pcall(tick,t) then
                    stop()
                    disabled,phase=true,"timer error"
                end
            end
            -- bMaxOncePerFrame limits catch-up work. The frame check also
            -- protects older bindings. Unbind only this delegate's handle.
            local success,h=pcall(start,{pc,capture},.004,true,true,0,0)
            if not success or (type(h)~="userdata" and type(h)~="table") then
                disabled,phase=true,"rejected"
                return
            end
            t.handle,t.callback=h,capture
            tap,phase=t,"armed"
        end
        if tap.regular~=regular then
            flush(tap)
            tap.regular=regular
        end
        -- Key handles are refreshed on an idle controller. Keep any pulse
        -- already seen for this player in the same sampling mode.
        tap.keys=keys
        local ok,f=pcall(tap.frame)
        if not ok or type(f)~="number" or f<tap.seen or f-tap.seen>10 then
            invalid=invalid+1
            stop()
            return
        end
        if f>tap.seen then
            if tap.sampled and f-tap.sampled<=1 then phase="active" end
            if f-(tap.sampled or tap.first)>45 then
                stop()
                disabled,phase=true,"inactive"
                return
            end
        end
        tap.seen=f
        return tap
    end
    local function positive(n)
        return type(n)=="number" and n>0 and n<1000
    end
    local function fallback(pc,key)
        if not key then return end
        if call(pc,"WasInputKeyJustReleased",key)==true then return "release" end
        if call(pc,"IsInputKeyDown",key)==true then return "held" end
        -- Some frames expose a button value without a MouseWheelAxis event.
        if positive(call(pc,"GetInputAnalogKeyState",key)) then return "button value" end
        if positive(call(pc,"GetInputKeyTimeDown",key)) then return "duration" end
    end
    -- Count the union of the two readers for regular zoom,
    -- keeping opposite turns separate even when their net distance is zero.
    -- No held-key or release inference in this mode.
    local function merge(t,source,n)
        local up,down=t.inward,t.outward
        t.inward,t.outward,t.mirror=0,0,nil
        local echo=t.echo
        t.echo=nil
        if up==0 and down==0 then
            if n and echo and echo*n>0 and t.seen-t.echoAt<=1 then
                paired=paired+1
                if steps(n)<=steps(echo) then return end
                n=(n>0 and 1 or -1)*(steps(n)-steps(echo))
            end
            t.mirror=n
            return source,n
        end
        if n then
            if (n>0 and up>0) or (n<0 and down>0) then paired=paired+1 end
            up,down=math.max(up,n),math.max(down,-n)
        end
        local a,b=up>0 and steps(up) or 0,down>0 and steps(down) or 0
        local gained=a+b-(n and steps(n) or 0)
        if gained>0 then
            normal.recovered=normal.recovered+gained
            caught=caught+1
            source="timer"
            if not n and a*b==0 then t.echo,t.echoAt=a-b,t.seen end
        end
        if a>=b then return source,a,b end
        return source,-b,a
    end
    local function poll(pc,keys,s,now,mode)
        local regular=mode=="regular"
        local extraReads=not regular and mode
        if not mode then stop() end
        local axis=keys[1] and call(pc,"GetInputAnalogKeyState",keys[1])
        local valid=validAxis(axis)
        s.axis=valid and "readable" or "unavailable"
        local source,n,opposite
        if valid and math.abs(axis)>.001 then
            source,n="axis",axis
        else
            local up=keys[2] and call(pc,"WasInputKeyJustPressed",keys[2])
            local down=keys[3] and call(pc,"WasInputKeyJustPressed",keys[3])
            s.buttons=type(up)=="boolean" and type(down)=="boolean" and "readable" or "unavailable"
            if up==true and down==true then
                if not regular then
                    if tap then flush(tap) end
                    return
                end
                up,down=false,false
            end
            if up==true or down==true then
                source,n="buttons",up==true and 1 or -1
            elseif extraReads then
                local delta=call(pc,"GetMouseWheelDelta")
                if validAxis(delta) and math.abs(delta)>.001 then source,n="delta",delta end
            end
            if not source and extraReads then
                local out=fallback(pc,keys[3])
                local inward=extraReads=="both" and fallback(pc,keys[2])
                if out and inward then return end
                if out or inward then source,n=out or inward,out and -1 or 1 end
            end
        end
        local t=mode and listen(pc,keys,regular)
        if t and regular then
            source,n,opposite=merge(t,source,n)
        elseif t then
            local pending=t.buffer
            t.buffer,t.mirror=0,nil
            if pending~=0 then
                t.echo=nil
                if source and n*pending>0 then
                    paired=paired+1
                    if math.abs(pending)>math.abs(n) then n=pending end
                elseif not source or (source~="axis" and source~="buttons" and source~="delta") then
                    source,n="timer",pending
                    caught=caught+1
                    t.echo,t.echoAt=n,t.seen
                end
            elseif source then
                if t.echo and t.echo*n>0 and t.seen-t.echoAt<=1 then
                    t.echo=nil
                    paired=paired+1
                    return
                end
                t.mirror=n
            end
        end
        if not source then
            quiet=true
            if now-when>.075 then last,kind=nil,"none" end
            return
        end
        local direction=n>0 and "in" or "out"
        local secondary=source~="axis" and source~="buttons" and source~="timer" and source~="delta"
        -- Axis pulses in successive frames can be intentional fast scrolling.
        -- Do not count a trailing button or a sustained hold as another step.
        local repeatRelease=quiet and source=="release" and kind=="release"
        local trailing=secondary and not repeatRelease or
            (kind~=source and now-when<=.035 and source~="timer" and kind~="timer")
        if direction==last and now-when<=.075 and trailing then
            duplicates=duplicates+1
            if source=="held" or source=="duration" or source=="button value" then when=now end
            return
        end
        last,when,kind,quiet=direction,now,source,false
        pulses=pulses+1
        if secondary then extra=extra+1 end
        latest=direction.." "..source
        s.source=source
        local count=steps(n)
        if regular then
            normal.inward=normal.inward+(n>0 and count or opposite or 0)
            normal.outward=normal.outward+(n<0 and count or opposite or 0)
        end
        return direction,count,opposite
    end

    -- The pinned room and outdoor curves use a 0.1 step and a 0.5 midpoint.
    -- The outdoor close and middle shots coincide. Match measured stops only,
    -- never a collision-shortened camera or an arbitrary point in a blend.
    local function distance(i,room)
        local t=(room and i>5 and i-5 or i)/5
        local weight=t*t*(3-2*t)
        if room then return (i>5 and 150 or 120)+30*weight,80 end
        return 100+700*weight,60+30*weight
    end
    -- Optional extra travel is confined to the exploration request. Keep
    -- the original FOV at both ends, including in rooms with a fixed lens.
    local function bounds(room)
        if api.controls.extended then return room and 90 or 80,room and not api.wideIndoor and 300 or 1000 end
        return room and 120 or 100,room and 180 or 800
    end
    local function fov(length,room)
        return room and 80 or math.min(90,math.max(60,60+30*(length-100)/700))
    end
    local function native(shot,room)
        for i=0,room and 10 or 5 do
            local length,angle=distance(i,room)
            if math.abs(length-shot.length)<=.35 and math.abs(angle-shot.fov)<=.25 then return length end
        end
    end
    -- The classic presets use finer steps up close. Round in the travel
    -- direction so changing the setting never moves the lens by itself.
    local function tuned(shot,room,steps,level)
        local min,max=bounds(room)
        local direction=steps>0 and 1 or -1
        local length=shot.length
        local origin=room and 120 or 200
        for _=1,math.abs(steps) do
            local far=length>200 or (length==200 and direction>0)
            local unit=(room and 2 or far and 20 or 10)*2^(level-1)
            if room and max>300 and (length>300 or (length==300 and direction>0)) then
                unit=20*2^(level-1)
                origin=300
            else origin=room and 120 or 200 end
            local position=(length-origin)/unit
            local nextIndex=direction>0 and math.floor(position+.0001)+1 or math.ceil(position-.0001)-1
            length=math.max(min,math.min(max,origin+nextIndex*unit))
        end
        local wide=length==max and not api.controls.extended
        if math.abs(length-shot.length)<.001 then return shot,wide end
        return {length=length,fov=fov(length,room),x=shot.x,y=shot.y,z=shot.z,actor=shot.actor,tuned=true},wide
    end
    local function advance(shot,room,steps,level)
        if level and level>0 and steps~=0 then return tuned(shot,room,steps,level) end
        local wide=room and 10 or 5
        if level==0 and steps~=0 and api.controls.extended then
            local lo,hi=bounds(room)
            local stops=room and {lo,100,110} or {lo,90}
            for i=0,wide do stops[#stops+1]=distance(i,room) end
            for x=room and 190 or 850,room and math.min(hi,300) or hi,room and 10 or 50 do stops[#stops+1]=x end
            if room then for x=350,hi,50 do stops[#stops+1]=x end end
            local x=shot.length
            for _=1,math.abs(steps) do
                if steps>0 then
                    for _,s in ipairs(stops) do if s>x+.02 then x=s;break end end
                else
                    for i=#stops,1,-1 do if stops[i]<x-.02 then x=stops[i];break end end
                end
            end
            if x==shot.length then return shot,false end
            return {length=x,fov=fov(x,room),x=shot.x,y=shot.y,z=shot.z,actor=shot.actor,tuned=true},false
        end
        for i=0,wide do
            local length,fov=distance(i,room)
            -- On returning to Game from an intermediate custom distance,
            -- choose the nearest native stop in the direction of travel.
            if level==0 and shot.tuned and steps~=0 and length>shot.length+.02 then
                local j=math.max(0,math.min(wide,i+steps-(steps>0 and 1 or 0)))
                local arm,angle=distance(j,room)
                return {length=arm,fov=angle,x=shot.x,y=shot.y,z=shot.z,actor=shot.actor},j==wide
            end
            if math.abs(length-shot.length)<.02 and math.abs(fov-shot.fov)<.3 then
                local j=math.max(0,math.min(wide,i+steps))
                local arm,angle=distance(j,room)
                if j==i then return shot,j==wide end
                -- Retain the saved character pivot. Never borrow another
                -- character's offsets or derive a height from camera pitch.
                return {length=arm,fov=angle,x=shot.x,y=shot.y,z=shot.z,actor=shot.actor},j==wide
            end
        end
    end
    return {poll=poll,reset=reset,stop=stop,advance=advance,bounds=bounds,fov=fov,native=native,phase=function()
        return ("wheel sampler=%s frames %d recovered %d paired %d stale %d"):format(
            phase,ticks,caught,paired,invalid)
    end,regular=function()
        return ("regular wheel=in %d out %d recovered %d frames %d"):format(
            normal.inward,normal.outward,normal.recovered,normal.frames)
    end,report=function()
        return ("wheel input=pulses %d extra %d duplicates %d last %s"):format(pulses,extra,duplicates,latest)
    end}
end
