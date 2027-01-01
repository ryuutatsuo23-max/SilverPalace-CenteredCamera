-- One owned camera request at a time. Never edit the game's origin, input
-- flags or zoom maps. A wheel return may need a separate third-person shot.
return function(api)
    local call,field,near=api.call,api.field,api.near
    -- Let the current game preset supply rotation lag (including after
    -- RMB or Esc). Do this on the final struct, after all bone edits.
    -- Only touch the override switch. Flight can use a different speed.
    local lag={cleared=0,off=0,missing=0,failed=0}
    local function clearRotationOverride(cfg,b)
        b.bEnableRotLagOverride=false
        cfg.BoneOverrideConfig=b
        return field(cfg.BoneOverrideConfig,"bEnableRotLagOverride")==false
    end
    local function submit(sys,ep,tag,cfg)
        local b=cfg.BoneOverrideConfig
        local flag=field(b,"bEnableRotLagOverride")
        if flag==true then
            local ok,cleared=pcall(clearRotationOverride,cfg,b)
            if ok and cleared then lag.cleared=lag.cleared+1
            else lag.failed=lag.failed+1 end
        elseif flag==false then lag.off=lag.off+1
        else lag.missing=lag.missing+1 end
        -- An optional binding failure must not break the existing camera
        -- request or cause a second handle to be submitted.
        return sys:EnableStateEntryPointModify(ep,tag,cfg,0)
    end
    local wheelExit=true
    local dial
    local tuning={close=0,custom=0,shoulder=0}
    local pending,owned,blocked,returning,prior,door
    local zoom={state="idle",fixes=0,released=0,steps=0}
    local shoulder={wanted=false,starts=0,stops=0,last="centered"}
    local crossing={kept=0,restarts=0,resumed=0,last="none"}
    local party={attempts=0,confirmed=0}
    local handoff={waited=0,retried=0,native=0,lift=0,ride=0,eye=0,swap=0,mount=0,dismount=0,settled=0,deferred=0}
    local mountZoom={moving=0,clamps=0,inward=0,outward=0}
    local dismount={waits=0,direct=0,expired=0}
    local blends={wheel=0,shoulder=0,frames=0,manual=0,lag=0,lost=0}
    local function mix(a,b,u) return a+(b-a)*u end
    local eyeHeight,eyeSource,carriedSpeed=60,"unmeasured",0
    -- Sum independent, finite wheel strokes. A later notch no longer
    -- changes the acceleration of a stroke already being displayed.
    -- Keep only unfinished strokes in the current direction.
    local strokeDuration=.392
    local function strokes(b,old,add,now,when)
        local list
        if old and old.strokes and old.delta*add>0 and #old.strokes<32 then
            list=old.strokes
            carriedSpeed=carriedSpeed+1
        else list={};add=b.delta end
        -- A longer overlap carries the lens through slightly uneven wheel
        -- spacing. Direction changes discard the old tail immediately.
        -- The previous stroke owns the time before this wheel event.
        -- Without the phase offset, later ticks get a frame's head start.
        local elapsed=math.min(.05,math.max(0,now-b.last))
        local age=when and math.min(elapsed,math.max(0,now-when)) or elapsed
        list[#list+1]={length=add,time=age-elapsed}
        b.strokes=list
    end
    -- Integrate three moving averages (196, 140 and 56 ms). Express
    -- the widths in 28 ms units. The first window is exactly half the
    -- duration, so symmetry leaves only two knots in the first half.
    local function remainingStroke(seconds)
        if seconds<=0 then return 1 end
        if seconds>=strokeDuration then return 0 end
        local x=math.min(seconds,strokeDuration-seconds)*14/strokeDuration
        local fraction=(x^3-math.max(0,x-2)^3-math.max(0,x-5)^3)/(6*2*5*7)
        return seconds<strokeDuration/2 and 1-fraction or fraction
    end
    -- Several wheel events can reach peak velocity together. Slow the
    -- shared stroke clock for that frame, preserving the unspent part of
    -- each curve. Never queue a second chase after a reversal or release.
    local function wheelTime(list,dt)
        local remaining,move,span=0,0,0
        for i=1,#list do
            local s=list[i]
            local r=remainingStroke(s.time)
            span=span+math.abs(s.length)
            remaining=remaining+s.length*r
            move=move+s.length*(r-remainingStroke(s.time+dt))
        end
        -- Allow long throws more travel so a fast roll stays responsive.
        -- The rates are per second until a frame is unusually long.
        local limit=math.min(dt*math.max(1650,span*3.55),17+math.min(34,span*.045))
        if math.abs(move)<=limit then return dt end
        -- All strokes in this list have the same sign. Only the fast
        -- path above runs for ordinary notches. No temporary tables.
        local lo,hi=0,dt
        for pass=1,7 do
            local mid,left=(lo+hi)*.5,0
            for i=1,#list do
                local s=list[i]
                left=left+s.length*remainingStroke(s.time+mid)
            end
            if math.abs(remaining-left)>limit then hi=mid else lo=mid end
        end
        return lo
    end
    local function smooth(blend,now,seconds)
        -- Count visible time only. A long background frame or delayed
        -- camera response must never jump directly to the destination.
        -- At low tick rates a close bench return took just nine changes.
        -- Budget extra steps for close portraits and late native doors.
        local interval=now-blend.last
        local limit=blend.portrait and .026 or .05
        if blend.paced then limit=math.max(.022,math.min(.04,.18*interval)) end
        local dt=math.max(0,math.min(limit,interval))
        blend.time=(blend.time or 0)+dt
        blend.last=now
        local list=blend.strokes
        if list then
            dt=wheelTime(list,dt)
            local left=0
            for i=#list,1,-1 do
                local s=list[i]
                s.time=s.time+dt
                if s.time>=strokeDuration then table.remove(list,i)
                else
                    left=left+s.length*remainingStroke(s.time)
                end
            end
            return math.max(0,math.min(1,1-left/blend.delta))
        end
        local u=math.min(1,blend.time/seconds)
        -- Cubic Hermite with zero terminal speed. Repeated wheel events
        -- inherit the displayed speed instead of braking at every notch.
        local slope=blend.slope
        blend.speed=blend.delta/seconds*(1-u)*(6*u+slope*(1-3*u))
        return u*u*(3-2*u)+slope*u*(1-u)*(1-u)
    end
    -- Both on-foot presets use the same lateral distance. The default socket
    -- heights can differ even on the same pawn at opposite sides of a door.
    local function offset() return shoulder.wanted and api.controls.width or 0 end
    local wideStats={confirmed=0,released=0,pose="none",native="none",pulses=0}
    local sync={waits=0,extra=0,held=0,kind="none",low="none",resumes=0,lastRemaining="-"}
    local sideStats={kept=0,repaired=0,wheel=0,held=0,fresh=0,delay="-"}
    local lastSwitch={count=0,path="none",centered=0}
    local lastHeight={count=0,stage="none"}
    local doors={kept=0,converted=0,fallback=0}
    local roomStarts,roomEyes,area=0,0,"unknown"
    local attempts,accepted,confirmed,stopped,failures=0,0,0,0,0
    local state,detail,last="Off","Third person   /   Wheel to zoom","idle"
    local before,after
    local moving,largest,departure=0,0,"none"
    local look={limits="untested"}
    local function angle(v)
        if type(v)=="number" and math.abs(v)<=3600 then return (v+180)%360-180 end
    end
    local function turn(track,yaw,pitch)
        yaw,pitch=angle(yaw),angle(pitch)
        if yaw then
            track.start=track.start or yaw
            track.turn=math.max(track.turn or 0,math.abs(angle(yaw-track.start)))
        end
        if pitch then
            track.lo=math.min(track.lo or pitch,pitch)
            track.hi=math.max(track.hi or pitch,pitch)
        end
    end
    local function rotation(track)
        if not track then return "?" end
        local function num(v) return v and ("%.1f"):format(v) or "?" end
        return "yaw delta "..num(track.turn).." pitch "..num(track.lo)..".."..num(track.hi)
    end
    local function reading(body,v)
        if not (v.back and v.lateral and v.rise and type(v.fov)=="number") then return "incomplete" end
        return ("arm %.1f back %.1f side %.1f rise %.1f fov %.1f"):format(
            body.length,v.back,v.lateral,v.rise,v.fov)
    end
    local function status(s,text,why)
        state,detail,last=s,text,why
    end
    local function unavailable(why)
        failures=failures+1
        status("Off","First person unavailable",why)
    end
    local function lock(why)
        blocked=true
        status("Restart","Restart the game to reset the view",why)
    end
    local function endReturn(why)
        if returning then
            returning=nil
            zoom.state=why
        end
    end
    -- During a handoff, the proxy can report a fraction of our shoulder on
    -- the outgoing socket and the rest on the horizontal world target.
    -- Snapshot only a proven decomposition, immediately before Stop. An
    -- arbitrary nonzero target (including one on the wrong axis) is foreign.
    local function blendReading(r)
        if not (r.transit or r.bridge or r.horizontal) or r.offset==0 or r.offset~=offset()
            or r.applied==0 or r.applied~=api.controls.lift or not r.liftX or not r.liftY
            or r.system~=r.context.sys or not r.probeFov then return end
        local b=field(field(r.system,"CoreModule"),"OriginCameraBoneInfo")
        local t=field(b,"TargetOffset")
        local x,y,z=field(t,"X"),field(t,"Y"),field(t,"Z")
        local side=field(field(b,"SocketOffset"),"Y")
        if type(x)~="number" or type(y)~="number" or type(z)~="number" or type(side)~="number" then return end
        local scale=1
        if r.transit and r.context.mode=="mount" and r.probeFov>90 and r.probeFov<=105 then
            scale=1-(r.probeFov-90)/30
            local length=field(b,"SpringArmLength")
            if r.rideArm and (type(length)~="number" or
                math.abs(length-mix(800,r.rideArm,scale))>2) then return end
        end
        local part=scale-side/r.offset
        if part>=-.0001 and part<=scale+.0001 and math.abs(x-r.liftX*part)<.01
            and math.abs(y-r.liftY*part)<.01 and math.abs(z-r.applied*scale)<.01 then
            return {x=x,y=y,z=z}
        end
    end
    local function release()
        local r=owned
        if not r or not r.stopping or blocked then return end
        -- A torn-down game instance cannot be replaced with a new one
        -- for cleanup. Its handle is only meaningful on the original system.
        if call(r.system,"IsValid")~=true then
            owned=nil
            lock("system lost")
            return
        end
        r.tries=r.tries+1
        local proof=r.tries==1 and (r.rideProof or blendReading(r))
        if call(r.system,"StopStateEntryPointModify",r.handle)==true then
            -- The proxy can still report our final target until next tick.
            if r.applied and r.applied~=0 and r.context.sys==r.system and r.tries==1 then
                r.context.releasedLift={x=r.liftX,y=r.liftY,z=r.applied,proof=proof,
                    transit=r.transit,rideSide=r.frame and r.confirmed and r.context.mode=="mount" and r.offset,
                    rideArm=r.frame and r.confirmed and r.context.mode=="mount" and r.rideArm,
                    groundScale=r.groundScale,startArm=r.startArm}
            end
            owned=nil
            if r.side then shoulder.stops=shoulder.stops+1
            elseif r.correction then zoom.released=zoom.released+1
            else stopped=stopped+1 end
            if r.error then unavailable(r.reason)
            else status("Off","Third person   /   Wheel to zoom",r.reason) end
        elseif r.tries>=3 then
            failures=failures+1
            lock("release unconfirmed")
        else
            status("Stopping","Restoring third person","release retry")
        end
    end
    local function suspend()
        local r=owned
        if not r or r.stopping then return end
        if r.correction and returning then
            local goal=returning.target or returning.shot
            api.memory.interrupt(r.indoor,goal and goal.length)
        elseif r.carried then api.memory.interrupt(r.indoor) end
    end
    local function exit(why,failed)
        if why=="view changed" then
            suspend()
            api.memory.reset()
        end
        dial=nil
        endReturn(why)
        prior=nil
        if door then
            door=nil
            crossing.last=why
            status("Off","Third person   /   Wheel to zoom",why)
        end
        if pending then
            pending=nil
            status("Off","Third person   /   Wheel to zoom",why)
        end
        if not owned or owned.stopping then return end
        owned.stopping,owned.reason,owned.error=true,why,failed
        if not owned.correction and not owned.side then near.leave(why) end
        release()
    end
    -- Re-entering first person at maximum can restore the endpoint
    -- directly, without a new blend to start the settling check.
    local function checkWideReturn(t)
        if not api.controls.extended and not t.indoor and math.abs(t.shot.length-800)<.01 and math.abs(t.shot.fov-90)<.1 then
            t.landing=true
            wideStats.pose="saved"
        end
    end
    local function back(why,now)
        local r=owned
        exit(why)
        if not r or not r.confirmed or owned or blocked then return end
        if not r.shot then
            -- A seamless crossing may never expose the new area's native
            -- zoom. Do not copy the other area's framing or its log values.
            zoom.state,zoom.saved,zoom.current,zoom.drift="native",nil,nil,nil
            return
        end
        zoom.state,zoom.saved,zoom.current,zoom.drift="checking",r.shot.length,nil,nil
        returning={context=r.context,system=r.system,shot=r.shot,anchor=r.shot,started=now,
                   indoor=r.indoor,allow=why=="wheel" or r.carried,manual=why=="menu" and wheelExit,
                   natural=r.party}
        if r.carried and not r.indoor then
            -- A tuned distance does not identify a native wheel slot. At
            -- 110 the game can still be nine notches short of maximum.
            -- Resume only the count, never an old blend or release timer.
            returning.remaining=r.carried.remaining or 10
            returning.scrolled=true
            sync.resumes,sync.lastRemaining=sync.resumes+1,returning.remaining
        end
    end
    local function toggle(o,cursor)
        dial=nil
        if blocked or (owned and owned.stopping) then return end
        if pending or door then exit("menu");return end
        if owned and owned.side then
            exit("first person")
            if owned or blocked then return end
        end
        if owned and not owned.correction then
            -- Switch handles together on a validated frame, including after
            -- an Alt-click. Don't wait for the centered zoom to settle first.
            if (shoulder.wanted or owned.carried) and owned.confirmed and owned.context==o then
                owned.menuExit=true
                status("Pending",cursor and "Release Alt to switch views" or "Restoring third person","shoulder return")
            else back("menu",owned.now) end
            return
        end
        if returning then
            local keep=owned and owned.confirmed and returning
            exit("new view")
            if owned or blocked then return end
            prior=keep
        end
        if not o or o.mode~="foot" then
            prior=nil
            status("Off","Go on foot to enable","not on foot")
            return
        end
        -- Wait for the next validated gameplay sample. A pointer click must
        -- never acquire a new pawn while holding Alt or switching windows.
        pending=o
        if cursor then status("Pending","Release Alt to switch views","waiting for focus")
        else status("Starting","Checking the camera","requested") end
    end
    -- Both exploration presets use these limits. Set both together in the
    -- temporary request. Do not write to the player controller or feed input.
    local function rangeKey(b,name)
        for _,k in ipairs({name,name.."Range"}) do
            local pair=field(b,k)
            local x,y=field(pair,"X"),field(pair,"Y")
            if type(x)=="number" and type(y)=="number" then return k end
        end
    end
    local function matches(v,x,y)
        return math.abs(v.X-x)<.0001 and math.abs(v.Y-y)<.0001
    end
    local function config(inherit,shot,side,amount)
        local cfg=UE.FSPCameraStateOverrideConfig()
        cfg.bZoomResetEnabled=false
        local b=cfg.BoneOverrideConfig
        local yaw,pitch=rangeKey(b,"YawLimit"),rangeKey(b,"PitchLimit")
        local y,p=field(b,"bYawLimitOverride"),field(b,"bPitchLimitOverride")
        local relative=field(b,"bIsRelativeYawLimit")
        local explicit=not inherit and yaw and pitch and type(y)=="boolean" and type(p)=="boolean"
        if explicit then
            b[yaw]=UE.FVector2D(-179.999,180)
            b[pitch]=UE.FVector2D(-89.9,89.9)
            if type(relative)=="boolean" then b.bIsRelativeYawLimit=false end
        end
        if type(y)=="boolean" then b.bYawLimitOverride=explicit==true end
        if type(p)=="boolean" then b.bPitchLimitOverride=explicit==true end
        local length,fov=shot and shot.length or 1,shot and shot.fov or 90
        local actor=shot and shot.actor
        b.bSpringArmLengthOverride=not side
        if not side then b.SpringArmLength=length end
        -- During a handoff the character height may still be blending.
        -- An arm-only request lets both native offsets finish independently.
        local free=shot and shot.natural and not shot.restoreZ and not side and amount==0
            and type(field(b,"bSocketOffsetOverride"))=="boolean"
        if shot and shot.requireFree and not free then return end
        if free then actor=nil end
        b.bActorOffsetOverride=not shot or actor~=nil
        if not shot then b.ActorOffset=UE.FVector(0,0,eyeHeight)
        elseif actor then b.ActorOffset=UE.FVector(actor.x,actor.y,actor.z) end
        b.bSocketOffsetOverride=not free
        b.SocketOffset=shot and UE.FVector(shot.x,amount,shot.z) or UE.FVector(0,0,0)
        b.bCameraFOVOverride=not side
        if not side then b.CameraFOV=fov end
        cfg.BoneOverrideConfig=b
        local check=cfg.BoneOverrideConfig
        if explicit then
            if not (check.bYawLimitOverride and check.bPitchLimitOverride
                and matches(check[yaw],-179.999,180) and matches(check[pitch],-89.9,89.9)
                and (type(relative)~="boolean" or check.bIsRelativeYawLimit==false)) then return end
        elseif (type(y)=="boolean" and check.bYawLimitOverride~=false)
            or (type(p)=="boolean" and check.bPitchLimitOverride~=false) then return end
        if cfg.bZoomResetEnabled~=false or check.bSocketOffsetOverride~=(not free) then return end
        if side then
            if check.bSpringArmLengthOverride~=false or check.bCameraFOVOverride~=false then return end
        elseif not (check.bSpringArmLengthOverride and math.abs(check.SpringArmLength-length)<.001
            and check.bCameraFOVOverride and math.abs(check.CameraFOV-fov)<.001) then return end
        if shot then
            if not matches(check.SocketOffset,shot.x,amount) or math.abs(check.SocketOffset.Z-shot.z)>.001
                or check.bActorOffsetOverride~=(actor~=nil) or (actor and (not matches(check.ActorOffset,actor.x,actor.y)
                or math.abs(check.ActorOffset.Z-actor.z)>.001)) then return end
        elseif not (check.bActorOffsetOverride and math.abs(check.ActorOffset.Z-eyeHeight)<.001
            and check.SocketOffset.Y==0) then return end
        return cfg,explicit and area or "inherited"
    end
    -- If the binding exposes a named additive mode, let the new pawn
    -- supply the entire pullback and height. Never guess enum ordinals or
    -- submit a zero-height absolute socket when the binding is missing.
    local function lateralConfig()
        local modes=field(UE,"ESPCameraStateOverrideConfigMode")
        local absolute,add=field(modes,"Override"),field(modes,"Additive")
        if type(absolute)~="number" or type(add)~="number" or absolute==add then return end
        local cfg=config(true,{x=0,z=0},true,offset())
        if not cfg then return end
        local key
        for _,name in ipairs({"Mode","OverrideMode","ConfigMode","OverrideConfigMode"}) do
            if field(cfg,name)==absolute then
                if key then return end
                key=name
            end
        end
        if not key then return end
        cfg[key]=add
        if field(cfg,key)==add then return cfg end
    end
    -- SocketOffset is one vector. Overriding it during the pullback also
    -- freezes the incoming character's partially blended height. All three
    -- on-foot presets have a separate, zero TargetOffset. Only borrow it
    -- if it is still neutral and its own override flag round-trips.
    local function neutralTarget(t)
        return t and type(field(t,"X"))=="number" and type(field(t,"Y"))=="number"
            and type(field(t,"Z"))=="number" and matches(t,0,0) and math.abs(t.Z)<=.001
    end
    local function releasedTarget(o,t)
        local old=o.releasedLift
        if not old or not t or type(field(t,"X"))~="number" or type(field(t,"Y"))~="number"
            or type(field(t,"Z"))~="number" then return false end
        if matches(t,old.x,old.y) and math.abs(t.Z-old.z)<=.001 then return true end
        local p=old.proof
        if p and old.z==api.controls.lift and matches(t,p.x,p.y) and math.abs(t.Z-p.z)<.001 then
            if not p.used then
                api.blendProofs=(api.blendProofs or 0)+1
                if p.start then api.quickMounts=(api.quickMounts or 0)+1 end
                p.used=true
            end
            return true
        end
        -- Only our own just-released horizontal handoff can leave this
        -- sub-millimetre blend residue. Keep neutral and party tests strict.
        if old.transit and old.z==api.controls.lift then
            return math.abs(t.X-old.x)<.05 and math.abs(t.Y-old.y)<.05 and math.abs(t.Z-old.z)<.05
        end
        -- On the first moving landing sample the outgoing socket AND
        -- target follow the same speed curve. Require both witnesses.
        local k=old.speedScale
        return k and matches(t,0,0) and old.x==0 and old.y==0 and math.abs(t.Z-old.z*k)<.05
    end
    local function horizontalConfig(o,yaw,current)
        local origin=field(field(o.sys,"CoreModule"),"OriginCameraBoneInfo")
        local target=field(origin,"TargetOffset")
        local ours=current and current==owned and current.context==o and current.system==o.sys
            and current.confirmed and current.applied~=0 and current.applied==api.controls.lift
            and current.offset==offset() and not current.stopping and target
            and type(field(target,"X"))=="number" and type(field(target,"Y"))=="number"
            and type(field(target,"Z"))=="number" and matches(target,current.liftX,current.liftY)
            and math.abs(target.Z-current.applied)<.001
        if not (ours or neutralTarget(target) or releasedTarget(o,target)) then return end
        local cfg=UE.FSPCameraStateOverrideConfig()
        local b=cfg.BoneOverrideConfig
        if type(field(b,"bTargetOffsetOverride"))~="boolean" then return end
        local a=math.rad(yaw)
        local x,y=-math.sin(a)*offset(),math.cos(a)*offset()
        cfg.bZoomResetEnabled=false
        b.bSocketOffsetOverride,b.bActorOffsetOverride=false,false
        b.bSpringArmLengthOverride,b.bCameraFOVOverride=false,false
        b.bYawLimitOverride,b.bPitchLimitOverride=false,false
        b.bTargetOffsetOverride=true
        b.TargetOffset=UE.FVector(x,y,0)
        cfg.BoneOverrideConfig=b
        b=cfg.BoneOverrideConfig
        if cfg.bZoomResetEnabled==false and b.bTargetOffsetOverride==true
            and b.bActorOffsetOverride==false and b.bSocketOffsetOverride==false
            and b.bCameraFOVOverride==false and b.bSpringArmLengthOverride==false
            and b.bYawLimitOverride==false and b.bPitchLimitOverride==false
            and matches(b.TargetOffset,x,y) and b.TargetOffset.Z==0 then return cfg end
    end
    -- TargetOffset is world-space. Keep the eye in front of the pawn
    -- while looking down, independent of free-look yaw. Never attach the
    -- camera to an animated head, inherit its roll, or change aim.
    local nudges,retired,maxShift=0,0,0
    local basis="idle"
    local function lean(o,r,v,now,cursor,arm)
        if r.noLean then return end
        local pitch,yaw=angle(v.pitch),angle(v.yaw)
        if not pitch or not yaw then return end
        local u=api.body.shown() and math.min(1,math.max(0,(-pitch-22)/48)) or 0
        local face=api.body.forward()
        local reach,extra,z,bodyYaw=api.body.offsets()
        local distance=face and reach or (16+extra)*u*u*(3-2*u)
        local px,py,pz=r.leanX or 0,r.leanY or 0,r.leanZ or 0
        local elapsed=math.max(0,now-(r.leanTime or now-.012))
        local dt=math.min(.025,elapsed)
        r.leanTime=now
        if distance>0 then
            local facing=angle(bodyYaw)
            if face and not facing then return end
            if facing then
                -- A real body turn follows the short arc across +/-180.
                -- The lens must not pass through the neck on a reversal.
                local a=r.facing or facing
                local delta=angle(facing-a)
                local step=math.min(math.abs(delta)*(1-math.exp(-dt/.05)),dt*310)
                r.facing=math.abs(delta)<.1 and facing or angle(a+(delta<0 and -step or step))
                yaw,basis=r.facing,"pawn"
                if math.abs(delta)>=.1 then r.leanUntil=now+.13 end
            elseif r.facing then yaw=r.facing
            else basis="view" end
        elseif px==0 and py==0 and pz==z then r.facing=nil;return end
        local x,y=distance*math.cos(math.rad(yaw)),distance*math.sin(math.rad(yaw))
        -- Follow the outside of a turn. A straight interpolation between
        -- opposite facing directions would travel through the head.
        local radius=math.sqrt(px*px+py*py)
        local orbit=face and (radius>=29 or (api.body.shadow() and radius>=17))
        if orbit then
            -- Older Lua runtimes ignore atan's second argument. Keep the
            -- quadrant on either side of the -180/180 degree boundary.
            local atan2=math.atan2 or math.atan
            local a=math.deg(atan2(py,px))
            local arc=math.max(-dt*310,math.min(dt*310,angle(yaw-a)))
            -- A throttled cursor update can span two or three game ticks.
            -- Leave room for a fast bow without speeding up the return.
            local grow=math.min(.085,elapsed)*210
            local length=radius+math.max(-dt*65,math.min(grow,distance-radius))
            x,y=length*math.cos(math.rad(a+arc)),length*math.sin(math.rad(a+arc))
        end
        local dx,dy=x-px,y-py
        local dz=z-pz
        local gap=math.sqrt(dx*dx+dy*dy)
        -- S.T.A.T.S. can reset TargetOffset after the room flag changes,
        -- even when the arm stays at eye distance. Check stationary eyes too.
        local age=r.crossed and now-r.crossed
        local late=age and age>1.25 and r.runUntil and now<=r.runUntil
        local crossingEye=age and (age<=1.25 or late) and api.body.shown()
            and r.confirmed and r.system==o.sys and not r.stopping and not r.notch and not r.menuExit
            and (px~=0 or py~=0 or pz~=0)
        local unchanged=gap<.0001 and math.abs(dz)<.0001
        if (unchanged and not crossingEye) or dt==0 then return end
        -- Filter horizontal motion together, including the return to zero.
        -- No discontinuity at yaw wrap, no change to the user's aim. Only
        -- replace a confirmed request while moving, and bound a late frame.
        local moving=gap>.045
        if moving and not orbit then
            local u=math.min(1-math.exp(-dt/.037),100*dt/gap)
            x,y=px+u*dx,py+u*dy
        end
        if math.abs(dz)>.035 then
            z=pz+math.max(-dt*16,math.min(dt*16,dz*(1-math.exp(-dt/.09))))
        end
        if moving or math.abs(dz)>.035 then r.leanUntil=now+.13 end
        local shifted=x~=0 or y~=0 or z~=0
        local resetEye,bridge=false,false
        local repairs=(late and r.lateRepairs or r.repairs) or 0
        local ok,cfg=pcall(function()
            local target=field(field(field(o.sys,"CoreModule"),"OriginCameraBoneInfo"),"TargetOffset")
            if not target or not matches(target,px,py) or math.abs(target.Z-pz)>.001 then
                -- A swap or a room change can expose the outgoing eye's
                -- offset while the proxy settles. Wait for neutral without
                -- inheriting a stale target or writing over it.
                if (r.party or r.reentry) and not r.leanX and now-r.started<1.10 then return false end
                -- Only consider a blend on the same confirmed doorway eye.
                if not crossingEye or not target then return end
                local a=math.rad(v.yaw)
                local ex=-v.back*math.cos(a)+v.lateral*math.sin(a)
                local ey=-v.back*math.sin(a)-v.lateral*math.cos(a)
                local aligned=arm and math.abs(arm-1)<.01 and radius>=17
                    and (ex-px)^2+(ey-py)^2<=16 and math.abs(v.fov-90)<1
                if not matches(target,0,0) or math.abs(target.Z)>.001 then
                    r.blendSince=r.blendSince or now
                    -- All three S.T.A.T.S. crossings still had a one-unit
                    -- arm and the requested world-space lead at the instant
                    -- the old timeout released the eye. Check the rendered
                    -- lens before replacing our own handle during the blend.
                    if aligned and not cursor and repairs<2 then
                        if now-r.blendSince<.08 then return false end
                        if r.repairedAt and now-r.repairedAt<.12 then return false end
                        bridge=true
                    else
                        -- The released camera is what makes the third-person
                        -- flash. At both observed failures the lens was still
                        -- within one unit of our lead. Keep that same handle
                        -- through the rest of the bounded crossing, without
                        -- writing a third replacement into a moving pivot.
                        if aligned and not cursor and repairs>=2 then
                            if not r.alignedHold then
                                api.eyeHolds=(api.eyeHolds or 0)+1
                                r.alignedHold=true
                            end
                            return false
                        end
                        if now-r.blendSince<.20 then return false end
                        return
                    end
                end
                -- A neutral readback can arrive one tick before the late
                -- window. Honor the existing replacement cooldown first.
                if r.repairedAt and now-r.repairedAt<.12 then return false end
                if repairs>=2 then
                    if aligned and not cursor then return false end
                    return
                end
                resetEye=true
            else
                r.blendSince=nil
                if unchanged then return true end
            end
            local c=config(look.limits=="inherited")
            local b=c.BoneOverrideConfig
            if type(field(b,"bTargetOffsetOverride"))~="boolean" then return end
            b.bTargetOffsetOverride=shifted
            b.TargetOffset=UE.FVector(x,y,z)
            c.BoneOverrideConfig=b
            b=c.BoneOverrideConfig
            if b.bTargetOffsetOverride==shifted and matches(b.TargetOffset,x,y)
                and math.abs(b.TargetOffset.Z-z)<.001 then return c end
        end)
        if ok and cfg==true then return end
        if ok and cfg==false then
            if not r.waited then handoff.eye=handoff.eye+1;r.waited=true end
            return
        end
        if not ok or not cfg then
            r.noLean=true
            -- A live shift must not remain pinned after an unexpected
            -- change in target ownership or a failed vector round trip.
            if crossingEye and r.blendSince and now-r.blendSince>=.20 and not cursor then
                -- A non-neutral blend never grants permission to replace the
                -- pivot. Release and use the normal validated room recovery.
                return "room"
            end
            if px~=0 or py~=0 or pz~=0 then exit("eye adjustment lost") end
            return
        end
        -- Replace only the camera request, keeping the same visibility
        -- ledger. A failed stop never permits a second live handle.
        if call(r.system,"StopStateEntryPointModify",r.handle)~=true then
            r.tries,r.stopping,r.reason=1,true,"eye adjustment stop"
            near.leave(r.reason)
            return
        end
        retired=retired+1
        local success,h=pcall(submit,r.system,r.ep,r.tag,cfg)
        if not success or (type(h)~="table" and type(h)~="userdata") then
            owned=nil
            near.leave("eye adjustment rejected")
            if success then lock("no release handle") else unavailable("eye adjustment rejected") end
            return
        end
        if resetEye then
            r.repairedAt,r.blendSince=now,nil
            if late then
                r.lateRepairs=repairs+1
                api.lateRepairs=(api.lateRepairs or 0)+1
            else r.repairs=repairs+1 end
            api.eyeRepairs=(api.eyeRepairs or 0)+1
            if bridge then api.eyeBridges=(api.eyeBridges or 0)+1 end
        end
        r.handle,r.leanX,r.leanY,r.leanZ=h,x,y,z
        maxShift=math.max(maxShift,math.sqrt((x-px)^2+(y-py)^2+(z-pz)^2))
        nudges=nudges+1
    end
    -- Third-person lift lives on the world-space target, never on a saved
    -- shot. Preserve any horizontal handoff already in this same request.
    -- A non-neutral game target belongs to another camera. Leave it alone.
    local liftState,rideState="default","idle"
    -- The camera proxy can still publish the last eye pose immediately
    -- after a successful stop. Accept only the three values we submitted,
    -- on the same camera and only within the call that released that eye.
    local function eyeTarget(o,t,r)
        return t and r and r.confirmed and r.context==o and r.system==o.sys and not r.noLean
            and r.leanX and r.leanY and r.leanZ and type(field(t,"X"))=="number"
            and type(field(t,"Y"))=="number" and type(field(t,"Z"))=="number"
            and matches(t,r.leanX,r.leanY) and math.abs(t.Z-r.leanZ)<.001
    end
    local function withLift(o,cfg,n,eye)
        local origin=field(field(o.sys,"CoreModule"),"OriginCameraBoneInfo")
        local t=field(origin,"TargetOffset")
        if not t then return end
        if not neutralTarget(t) then
            if eyeTarget(o,t,eye) then
                api.eyeCarry=(api.eyeCarry or 0)+1
            elseif not releasedTarget(o,t) then return end
            handoff.lift=handoff.lift+1
        end
        local b=cfg.BoneOverrideConfig
        if type(field(b,"bTargetOffsetOverride"))~="boolean" then return end
        local x,y=0,0
        if b.bTargetOffsetOverride then x,y=b.TargetOffset.X,b.TargetOffset.Y end
        b.TargetOffset=UE.FVector(x,y,n)
        b.bTargetOffsetOverride=true
        cfg.BoneOverrideConfig=b
        b=cfg.BoneOverrideConfig
        return b.bTargetOffsetOverride and matches(b.TargetOffset,x,y) and math.abs(b.TargetOffset.Z-n)<.001,x,y
    end
    local function targetOnly()
        local cfg=UE.FSPCameraStateOverrideConfig()
        local b=cfg.BoneOverrideConfig
        cfg.bZoomResetEnabled=false
        b.bSocketOffsetOverride,b.bActorOffsetOverride=false,false
        b.bCameraFOVOverride,b.bSpringArmLengthOverride=false,false
        b.bYawLimitOverride,b.bPitchLimitOverride=false,false
        cfg.BoneOverrideConfig=b
        b=cfg.BoneOverrideConfig
        if cfg.bZoomResetEnabled==false and b.bSocketOffsetOverride==false and b.bActorOffsetOverride==false
            and b.bCameraFOVOverride==false and b.bSpringArmLengthOverride==false
            and b.bYawLimitOverride==false and b.bPitchLimitOverride==false then return cfg end
    end
    local function request(o,now,indoor,shot,correction,carried,side,prepared,resuming,eye)
        local sys=o.sys
        local rideArm=side and (o.saddle or o.mode=="mount") and o.rideArm or nil
        local function reject(why)
            if rideArm then o.rideArm,o.rideBlend=nil,nil;rideState=why;return end
            if side and o.saddle then shoulder.last=why;return end
            if side and (o.mode=="mount" or not shoulder.wanted) then
                o.frameFailed=true
                if o.mode=="mount" then rideState=why else liftState=why end
                return
            end
            if side then shoulder.wanted,shoulder.last=false,why;return end
            if correction then endReturn(why);return end
            unavailable(why)
        end
        local ep=field(field(UE,"EModifyCameraStateAvailableEPID"),"VELOCITY_EXPLORE")
        local tag=field(field(UE,"EStateModifyTag"),"BattleFieldModify")
        if ep==nil or tag==nil then return reject("enum binding") end
        if not field(sys,"EnableStateEntryPointModify") or not field(sys,"StopStateEntryPointModify") then
            return reject("method binding")
        end
        local target=(correction or side) and shot or nil
        if correction and returning and returning.natural then shot.natural=true end
        local amount=(target or prepared) and offset() or 0
        -- During a resume the offsets travel with the lens. The slider
        -- values stay unchanged and never contain an intermediate pose.
        local ramp=correction and returning and returning.ramp
        if ramp then amount=mix(ramp.side,amount,ramp.u) end
        if not correction and not side then
            -- Recheck the resting height on every entry. Show body applies
            -- its small pose adjustments separately from this reference.
            -- A doorway restart retains the same guarded context and pawn.
            -- Do not recalibrate from a crouched running pose.
            if resuming and resuming.context==o and resuming.system==o.sys and resuming.height then
                eyeHeight,eyeSource=resuming.height,resuming.source
            else
                local measured,z,source=pcall(api.body.eyeHeight,o.pawn)
                if measured then eyeHeight,eyeSource=z,source
                else eyeHeight,eyeSource=60,"default" end
            end
        end
        local ok,cfg,limits=true,prepared
        if not cfg then ok,cfg,limits=pcall(config,false,target,side,amount) end
        -- A binding that cannot round-trip both vectors gets a new clean
        -- struct with both angle overrides disabled. Only submit one handle.
        if not ok or not cfg then ok,cfg,limits=pcall(config,true,target,side,amount) end
        if not ok or not cfg then return reject("config binding") end
        local lift=(correction or side) and api.controls.lift or 0
        if ramp then lift=mix(ramp.z,lift,ramp.u) end
        local applied,liftX,liftY=0
        if lift~=0 then
            local ready,acceptedLift,x,y=pcall(withLift,o,cfg,lift,eye)
            if ready and acceptedLift then
                liftX,liftY=x,y
                applied,liftState=lift,"requested"
            else
                liftState="unavailable"
                -- Never submit a partially written config after a failed
                -- readback. A zoom correction is still safe on a clean copy.
                if side and amount==0 then return reject("height unavailable") end
                if prepared then return reject("target unavailable") end
                ok,cfg,limits=pcall(config,true,target,side,amount)
                if not ok or not cfg then return reject("config binding") end
            end
        end
        -- Add distance to the same framing handle. The mount still owns
        -- speed FOV, pitch, collision and the rider's vertical pivot.
        if rideArm then
            local ready,acceptedArm=pcall(function()
                local b=cfg.BoneOverrideConfig
                b.bSpringArmLengthOverride,b.SpringArmLength=true,rideArm
                cfg.BoneOverrideConfig=b
                b=cfg.BoneOverrideConfig
                return b.bSpringArmLengthOverride==true and math.abs(b.SpringArmLength-rideArm)<.01
                    and b.bCameraFOVOverride==false and b.bActorOffsetOverride==false
            end)
            if not ready or not acceptedArm then return reject("ride arm unavailable") end
        end
        if not correction and not side then attempts=attempts+1 end
        -- Lowest tag and priority. Do not compete with skill or film cameras.
        local success,handle=pcall(submit,sys,ep,tag,cfg)
        if not success then return reject("request rejected") end
        if type(handle)~="userdata" and type(handle)~="table" then
            failures=failures+1
            endReturn("no release handle")
            return lock("no release handle")
        end
        owned={handle=handle,system=sys,context=o,started=now,now=now,tries=0,
               lift=lift,applied=applied,liftX=liftX,liftY=liftY,indoor=indoor,shot=shot,
               correction=correction,carried=carried,side=side,offset=amount,rideArm=rideArm}
        if side then
            owned.horizontal=prepared and o.height and o.height.yaw
            owned.additive=prepared~=nil and not owned.horizontal
            shoulder.starts,shoulder.last=shoulder.starts+1,"requested"
            return
        end
        if correction then
            zoom.fixes,zoom.state=zoom.fixes+1,"correcting"
            return
        end
        owned.ep,owned.tag=ep,tag
        accepted=accepted+1
        if indoor then roomStarts=roomStarts+1 end
        look={limits=limits,view={},control={}}
        status("Starting","Waiting for the eye view","waiting for eye")
    end
    -- Use the measured spring arm, never the projected distance behind the
    -- pawn. The latter changes with pitch and collision. Copy only numbers.
    local function capture(o,b,v,indoor,fromSide,previous,swapping)
        local sideOK=math.abs(b.y)<.5 or (fromSide and math.abs(b.y-offset())<.5)
        local lo,hi=indoor and 120 or 100,indoor and 180 or 800
        if swapping then
            -- The first fresh sample on a direct party change can still
            -- be between our last extended distance and a stock stop.
            -- Accept only residual motion towards center on the same side.
            lo,hi=api.zoom.bounds(indoor)
            local side=offset()
            sideOK=sideOK or (fromSide and side~=0 and b.y/side>=0 and b.y/side<=1)
        end
        if owned and owned.correction and owned.indoor==indoor then lo,hi=api.zoom.bounds(indoor) end
        -- The engine may publish the released arm one update late. Only
        -- accept the exact confirmed distance from this pawn's doorway
        -- or dismount. This sample can start a blend but is never saved.
        if previous and math.abs(b.length-previous.length)<.01 then lo,hi=previous.length,previous.length end
        if not (b.length>=lo-.1 and b.length<=hi+.1
            and sideOK and math.abs(b.x)<.5 and math.abs(b.z)<100
            and type(v.fov)=="number" and v.fov>=55 and v.fov<=95) then return end
        local shot={length=b.length,x=b.x,y=b.y,z=b.z,fov=v.fov}
        local a=field(field(field(o.sys,"CoreModule"),"OriginCameraBoneInfo"),"ActorOffset")
        local x,y,z=field(a,"X"),field(a,"Y"),field(a,"Z")
        if type(x)=="number" and type(y)=="number" and type(z)=="number"
            and math.abs(x)<1 and math.abs(y)<1 and math.abs(z)<120 then shot.actor={x=x,y=y,z=z} end
        return shot
    end
    -- Heights vary between characters. Learn a wide pose only from two
    -- matching native samples on this pawn, never from our own requests.
    local function learnWide(o,body,v,cursor)
        if o.wideSystem~=o.sys then o.widePose,o.wideCandidate,o.wideSystem=nil,nil,o.sys end
        if o.widePose or o.mode~="foot" then return end
        local old=o.wideCandidate
        o.wideCandidate=nil
        -- Indoor zoom cannot exceed 180. No extra indoor queries in passive play.
        if cursor or not body or math.abs(body.length-800)>.01 or math.abs(body.y)>.01
            or type(v.fov)~="number" or math.abs(v.fov-90)>.1 or v.collision=="true"
            or near.atEye(v) or near.guard(o,v,false) then return end
        local shot=capture(o,body,v,false)
        if not shot then return end
        if old and math.abs(old.z-shot.z)<.01 and math.abs(old.x-shot.x)<.01
            and ((not old.actor and not shot.actor) or
                (old.actor and shot.actor and math.abs(old.actor.z-shot.actor.z)<.01)) then
            o.widePose=shot
        else o.wideCandidate=shot end
    end
    local function pivot(shot,a,b,u)
        shot.x,shot.z=mix(a.x,b.x,u),mix(a.z,b.z,u)
        if a.actor and b.actor then
            shot.actor={x=mix(a.actor.x,b.actor.x,u),y=mix(a.actor.y,b.actor.y,u),
                        z=mix(a.actor.z,b.actor.z,u)}
        else shot.actor=a.actor end
        return shot
    end
    -- The native 0.1 ladder has ten steps. The first five cover identical
    -- close and middle shots, while the visible ladder only needs five.
    -- Before taking ownership, an outward drift between stops tells us the
    -- nearest possible destination in that direction. Estimate remaining
    -- travel separately from the visible shot. Never send a wheel event.
    local function remainingWide(length)
        if length<=100.01 then return 10 end
        local probe={length=100,fov=60}
        for i=1,5 do
            probe=api.zoom.advance(probe,false,1)
            if not probe then break end
            if length<=probe.length+.01 then return 5-i end
        end
        return 10
    end
    local function countTravel(t,delta)
        t.remaining=math.max(0,math.min(10,t.remaining-delta))
    end
    local function trackWheel(t,delta)
        -- Count even the pulses that leave the displayed close-up at 100.
        -- Only an isolated last step with native drift already beyond the
        -- penultimate stop qualifies for the short Survey 13 handoff.
        t.quick=not t.scrolled and t.remaining==0 and delta==1 and t.shot.length>=727.18
        t.scrolled=true
        countTravel(t,delta)
        t.quiet,t.checked=0,nil
        if delta>0 and (t.landing or (t.blend and t.blend.wide)) then
            sync.extra=sync.extra+delta
        end
    end
    local function resumeShoulder(o,now,indoor)
        -- Releasing the corrected arm may restore a different socket
        -- height immediately, especially at a doorway. Preserve that height.
        local origin=field(field(o.sys,"CoreModule"),"OriginCameraBoneInfo")
        local socket=field(origin,"SocketOffset")
        local x,z=field(socket,"X"),field(socket,"Z")
        if type(x)=="number" and math.abs(x)<.5 and type(z)=="number" and math.abs(z)<100 then
            request(o,now,indoor,{x=x,z=z},false,false,true)
        end
    end
    local function shoulderReturn(o,r,now,indoor,why)
        local shot=r.shot
        local origin=field(field(o.sys,"CoreModule"),"OriginCameraBoneInfo")
        local arm=field(origin,"SpringArmLength")
        local eye=type(arm)=="number" and math.abs(arm-1)<.01
            and eyeTarget(o,field(origin,"TargetOffset"),r) and r
        back(why,now)
        if owned or blocked then return end
        -- Run checks and the wheel test can exit twice on the same pawn.
        -- Give each verified exit its own single neutral-target retry.
        if r.confirmed and r.context==o and r.system==o.sys and r.tries==1 then
            o.repairedLift=nil
            if returning then returning.eyeExit=now end
        else eye=nil end
        -- A seamless round trip can keep the room shot but lose its
        -- correction handle. Restore it on this validated eye sample,
        -- before the native 180 stop can be displayed for half a second.
        if r.roomReturn then
            if not shot or math.abs(shot.length-r.roomReturn)>.01 then
                -- StopStateEntryPointModify may return before the engine
                -- publishes the room pivot. On that tick submit only the
                -- saved arm and room FOV. Never apply the eye's offsets.
                local origin=field(field(o.sys,"CoreModule"),"OriginCameraBoneInfo")
                local n=field(origin,"SpringArmLength")
                if type(n)~="number" then return end
                local eye=math.abs(n-1)<.01
                if not eye and not (n>=119.9 and n<=180.1) then return end
                if eye and (shoulder.wanted or api.controls.lift~=0) then return end
                local z=field(origin,"SocketOffset")
                local x,y,h=field(z,"X"),field(z,"Y"),field(z,"Z")
                if type(x)~="number" or type(y)~="number" or type(h)~="number"
                    or not (math.abs(x)<.5 and math.abs(y)<.5 and math.abs(h)<100) then return end
                shot={length=r.roomReturn,fov=api.zoom.fov(r.roomReturn,true),x=x,y=0,z=h,
                      natural=true,requireFree=eye}
                returning={context=o,system=o.sys,shot=shot,anchor=shot,started=now,
                           indoor=true,allow=true,natural=true}
                zoom.state,zoom.saved,zoom.current,zoom.drift="checking",shot.length,nil,nil
            end
            request(o,now,true,shot,true,nil,nil,nil,nil,eye)
            if owned and owned.correction then
                api.memory.enterEye(true)
                api.roomReturns=(api.roomReturns or 0)+1
            end
            return
        end
        if not shoulder.wanted and not r.carried then return end
        if why=="menu" and shoulder.wanted then tuning.shoulder=tuning.shoulder+1 end
        if returning and r.carried then
            checkWideReturn(returning)
            request(o,now,indoor,shot,true,nil,nil,nil,nil,eye)
            if why=="wheel" and shoulder.wanted and owned and owned.correction then
                sideStats.held=sideStats.held+1
            end
        else
            endReturn("shoulder")
            if shot then request(o,now,indoor,{x=shot.x,z=shot.z},false,false,true,nil,nil,eye)
            else resumeShoulder(o,now,indoor) end
            if why=="wheel" and owned and owned.side then
                -- Verify the native zoom on the next shoulder sample. Do
                -- not pin length or FOV, even for one frame of a reversal.
                owned.checkWheel=true
                sideStats.wheel=sideStats.wheel+1
            end
        end
    end
    local function finishWide(o,t,now)
        if not t.landed then
            t.landed=now
            wideStats.confirmed=wideStats.confirmed+1
            if t.remaining>0 then sync.waits=sync.waits+1 end
        end
        -- A matching 800 reading here belongs to our correction. It cannot
        -- prove the game has reached 800 behind us. While short, retain the
        -- same handle as at an intermediate stop. No per-frame resubmission.
        if t.remaining>0 then zoom.state="wide hold";return end
        -- Give the game uninterrupted foreground time after the last pulse
        -- to finish interpolating. Inward input still retargets immediately.
        local elapsed=now-(t.checked or now)
        t.checked=now
        t.quiet=(t.quiet or 0)+math.max(0,math.min(.10,elapsed))
        if t.quiet<(t.quick and .10 or 1.60) then zoom.state="settling";return end
        exit("next scroll")
        if owned or blocked then return end
        sync.held,sync.kind,sync.low=t.quiet,t.quick and "single" or "roll","pending"
        wideStats.released,wideStats.native=wideStats.released+1,"pending"
        o.checkWide={start=now,pulses=wideStats.pulses}
        if shoulder.wanted then resumeShoulder(o,now,false) end
    end
    -- Only a correction uses this path. Keep the requested stop separate
    -- from the last displayed shot so reversals start at the current lens.
    -- The normal game zoom, wall probes and camera presets are untouched.
    -- The horizontal target carries the shoulder while the new pawn or
    -- room owns pivot height. Include the arm and FOV in the same handle
    -- so the stock indoor or outdoor stop cannot appear between requests.
    local function requestShot(o,t,now,shot)
        if t.restoreZ then
            -- Restore only the socket on the original standing camera.
            -- Leave the current actor offset entirely under game control.
            shot.restoreZ,shot.actor=true,nil
        end
        local yaw=t.swapYaw or t.doorYaw
        t.swapYaw=nil
        if yaw and shoulder.wanted and not o.targetMiss then
            local ok,cfg=pcall(function()
                local c=horizontalConfig(o,yaw)
                if not c then return end
                local b=c.BoneOverrideConfig
                b.bSpringArmLengthOverride,b.bCameraFOVOverride=true,true
                b.SpringArmLength,b.CameraFOV=shot.length,shot.fov
                c.BoneOverrideConfig=b
                b=c.BoneOverrideConfig
                if b.bSpringArmLengthOverride and b.bCameraFOVOverride and b.bTargetOffsetOverride
                    and not b.bSocketOffsetOverride and not b.bActorOffsetOverride
                    and math.abs(b.SpringArmLength-shot.length)<.01 and math.abs(b.CameraFOV-shot.fov)<.01 then
                    return c
                end
            end)
            if ok and cfg then
                request(o,now,t.indoor,shot,true,false,false,cfg)
                if owned then
                    owned.bridge=angle(yaw)
                    if t.doorYaw then
                        if not t.converted then doors.converted=doors.converted+1;t.converted=true end
                    else handoff.swap=handoff.swap+1 end
                end
                return
            end
        end
        t.doorYaw=nil
        request(o,now,t.indoor,shot,true)
    end
    local function step(o,t,now)
        if t.target==false then return exit("next scroll") end
        local goal,wide=t.target or t.shot,t.wide
        t.target,t.wide=nil,nil
        if goal~=t.shot then
            t.landing,t.landed=nil,nil
            if not t.indoor and not (t.restoreZ and t.path=="door") then
                local a=t.anchor
                local target=o.wideSystem==o.sys and o.widePose
                if target and a.length<799.99 then
                    pivot(goal,a,target,math.max(0,math.min(1,(goal.length-a.length)/(800-a.length))))
                else pivot(goal,a,a,0) end
                if wide then wideStats.pose=target and "learned" or "saved" end
            end
            local add=goal.length-t.shot.length
            t.shot=goal
            zoom.saved,zoom.steps=goal.length,zoom.steps+1
            local old=t.blend
            local delta=goal.length-owned.shot.length
            local duration=math.min(.32,.16+math.abs(delta)*.0004)
            if t.restore then
                -- A map or conversation can already have shown the player
                -- a native frame. Ease from that frame, never snap to disk.
                duration=math.min(.36,.17+math.abs(delta)*.00028)
            end
            if wide and not t.indoor then duration=math.max(.27,duration) end
            -- A tangent in [0,3] is monotone. Discard old momentum on
            -- reversal, after a long frame or at a coincident endpoint.
            local slope=0
            if old and old.speed and now-old.last<.1 and math.abs(delta)>.001 then
                slope=math.min(3,math.max(0,old.speed*duration/delta))
                if slope>0 then carriedSpeed=carriedSpeed+1 end
            end
            t.blend={from=owned.shot,last=old and old.last or t.pulseTime or now,wide=wide,
                     duration=duration,delta=delta,slope=slope}
            if goal.tuned and not t.restore and math.abs(delta)>.001 then
                strokes(t.blend,old,add,now,t.pulseTime)
            end
            t.pulseTime=nil
            blends.wheel=blends.wheel+1
        end
        local shot=t.shot
        local b=t.blend
        if b then
            local u=smooth(b,now,b.duration)
            -- From a close portrait even a small arm change looks large.
            -- Ease the initial part of the same curve on every axis.
            if b.portrait and b.delta>0 then u=.5*u*(1+u) end
            if t.ramp then
                t.ramp.u=u
                if u>=1 then t.ramp=nil end
            end
            if u<1 then
                zoom.state="blending"
                if u==0 then return end
                local length=mix(b.from.length,shot.length,u)
                local fov=api.controls.extended and not t.restore and api.zoom.fov(length,t.indoor)
                    or mix(b.from.fov,shot.fov,u)
                shot=pivot({length=length,fov=fov},b.from,shot,u)
            else
                t.blend=nil
                if b.wide and t.indoor and not t.restoringRoom then return exit("next scroll") end
                if b.wide and not t.indoor then t.landing=true end
            end
        elseif not owned.bridge and owned.offset==offset() and owned.lift==api.controls.lift then
            if t.landing then return finishWide(o,t,now) end
            return
        end
        -- Only replace a measured request, at a bounded cadence. A refused
        -- stop ends the blend and follows the original release retry policy.
        exit("next scroll")
        if owned or blocked then return end
        t.started=now
        returning=t
        zoom.current=nil
        blends.frames=blends.frames+1
        requestShot(o,t,now,shot)
    end
    -- Survey 28 recorded a second, engine-driven interpolation across
    -- doorways. For example, an arm request of 972 from 1000 first read
    -- 999.4. The FOV advanced by the same fraction. Dropping that handle
    -- after 150 ms let the engine finish at 180 before restoring 300.
    -- Recognize two samples of partial progress on the same request,
    -- then choose a single early handoff or paced steps for late samples.
    local nativeDoors,menuReturns=0,0
    local threshold={equal=0,early=0,partial=0,speed=0}
    api.threshold=threshold
    local function onFoot(o,now)
        if not o.motionAt or now-o.motionAt>=.08 then
            local v=call(o.pawn,"GetVelocity")
            local x,y=field(v,"X"),field(v,"Y")
            o.speed=type(x)=="number" and type(y)=="number" and math.sqrt(x*x+y*y) or 0
            o.motionAt=now
        end
        return o.speed
    end
    -- The arm can already be easing towards the other native preset
    -- before IsIndoorCameraActive changes. Require both axes to describe
    -- the same interpolation. Never treat a shortened wall shot as a door.
    local function crossingArm(from,length,fov,room)
        local span=(room and 180 or 800)-from.length
        if math.abs(span)<1 or type(fov)~="number" then return false end
        local u=(length-from.length)/span
        return u>0 and u<1 and math.abs(fov-mix(from.fov,room and 80 or 90,u))<.25
    end
    local function nativeDoor(o,t,body,v,now)
        local origin=t.departure
        local raised=t.doorYaw and owned and owned.bridge and owned.offset==offset()
            and owned.offset~=0 and owned.applied==api.controls.lift and v.lateral
            and math.abs(v.lateral+owned.offset)<2 and body.y/owned.offset>=-.01
            and body.y/owned.offset<=1.01
        if not origin or t.path~="door" or not t.restore or not owned or not owned.correction
            or (not raised and (owned.offset~=0 or shoulder.wanted or math.abs(body.y)>.5))
            or v.collision=="true" or not v.back or not v.rise
            or near.atEye(v) or math.abs(body.x)>.5 or math.abs(body.z)>=100
            or type(v.fov)~="number" or v.fov<55 or v.fov>95 then return end
        local target=owned.shot
        local span=target.length-origin.length
        -- At equal zoom, the street still uses a different FOV. Let a
        -- verified native lens finish following our final request without
        -- dropping the arm back to 180 or 800. Bound stalls and reversals.
        if t.equal and math.abs(span)<.01 and math.abs(body.length-target.length)<.01
            and not t.blend and not t.target and now-t.entry<=2.25 then
            local u=(v.fov-origin.fov)/(target.fov-origin.fov)
            if u>=0 and u<=1 and u>=(t.lens or 0)-.001 then
                if not t.lens or u>t.lens+.0001 then t.lens,t.changed=u,now end
                return now-t.changed<.24
            end
        end
        if math.abs(span)<.01 then return end
        local u=(body.length-origin.length)/span
        if t.native then
            -- Bound both total duration and stalls. Never refresh the
            -- request here, even if a different camera takes over.
            if now-t.entry>2.25 or u<0 or u>1.001 or u<t.native-.002 then return end
            if u>t.native+.0001 then t.native,t.advanced=u,now end
            return now-t.advanced<.24
        end
        -- The requested blend may start several slow frames after the
        -- threshold. Time the two matching observations from that request.
        if not t.blend or now-owned.started>.82 or u<=0 or u>=1
            or math.abs(v.fov-mix(origin.fov,target.fov,u))>.20 then return end
        if t.blend.paced then
            if now-t.entry>2.25 or u<=t.fraction+.0001 then return end
            t.fraction,t.miss=u,nil
            step(o,t,now)
            return true
        end
        if now-t.entry>1.40 or (u>=.90 and not t.probe) then return end
        if t.probe~=target then
            t.probe,t.fraction=target,u
            return true
        end
        if u<=t.fraction+.0001 then return end
        -- A late promotion straight to the endpoint multiplies the arm
        -- change by the accumulated native fraction. Continue in measured
        -- steps instead. Stop advancing on a stall, reversal or FOV mismatch.
        if u>.12 or now-t.entry>.40 then
            t.blend.paced,t.fraction,t.miss=true,u,nil
            api.pacedDoors=(api.pacedDoors or 0)+1
            nativeDoors=nativeDoors+1
            step(o,t,now)
            return true
        end
        exit("next scroll")
        if owned or blocked then return true end
        t.native,t.advanced,t.started=0,now,now
        t.miss,t.probe,t.blend=nil,nil,nil
        returning=t
        nativeDoors=nativeDoors+1
        zoom.current=nil
        requestShot(o,t,now,t.shot)
        return true
    end
    -- Alt permits verification but no new requests. Apply the latest
    -- edit in one replacement when the player releases the cursor.
    local function deferEdit(r,cursor)
        if not cursor then return false end
        if not r.deferred then handoff.deferred=handoff.deferred+1 end
        r.deferred=true
        return true
    end
    local function compare(o,body,v,now,cursor)
        local t=returning
        local expected=owned and owned.shot or t.shot
        local delta=body.length-expected.length
        zoom.current=body.length
        local match=math.abs(delta)<.01 and type(v.fov)=="number" and math.abs(v.fov-expected.fov)<.25
        if owned then
            -- A focus lens can interpolate back to an existing exploration
            -- endpoint. Do not compare the intermediate view to a final stop
            -- and then start a second zoom. Never refresh a handle in UI.
            if t.rejoin then
                if match or cursor or t.target or t.blend or v.collision=="true" then
                    t.rejoin=nil
                elseif now<t.rejoin and body.length>=90 and body.length<=1001
                    and type(v.fov)=="number" and v.fov>=55 and v.fov<=96 then
                    return
                else
                    t.rejoin=nil
                    -- A lost handle must go through the normal guarded
                    -- restore path. Retry only on the next exploration view.
                    suspend()
                    api.memory.reset()
                    api.pauseFallbacks=(api.pauseFallbacks or 0)+1
                    return exit("exploration resumed")
                end
            end
            -- The proxy reports the rendered FOV, which can trail the
            -- requested arm during a door transition or an ordinary roll.
            -- Only advance an acknowledged arm in a bounded exploration
            -- blend. Still require both final readings before confirming.
            local transitioning=t.path and now-t.entry<(t.native and 2.25 or 1.10)
            local blending=t.blend or t.target
            local progress=not match and blending and not cursor and math.abs(delta)<.02
                and type(v.fov)=="number" and v.fov>=55 and v.fov<=95 and v.collision~="true"
                and (transitioning or (now-owned.started<.15 and math.abs(v.fov-expected.fov)<6))
            if progress then blends.lag=blends.lag+1 end
            if cursor then
                t.lastCursor=now
                if t.blend then t.blend.last=now end
                if t.landing then t.quiet,t.checked=0,nil end
            end
            if match or progress then
                t.miss,t.preDoor=nil,nil
                owned.confirmed=true
                if t.natural and owned.offset==0 then
                    local measured=capture(o,body,v,t.indoor)
                    if measured then
                        expected.x,expected.z,expected.actor=measured.x,measured.z,measured.actor
                        expected.requireFree=nil
                    end
                end
                zoom.state="held"
                if cursor and (owned.offset~=offset() or owned.lift~=api.controls.lift) then
                    deferEdit(owned,cursor)
                else owned.deferred=nil end
                if match and t.restore and not t.blend and not t.target and math.abs(t.restore-body.length)<.01 then
                    api.memory.confirm()
                    t.restore,t.native,t.departure,t.doorYaw=nil,nil,nil,nil
                    t.equal,t.lens=nil,nil
                end
                if owned.bridge and not cursor and v.collision~="true" then
                    -- Keep the new pawn's actor and vertical socket free
                    -- until its own preset has converged. Finish on the
                    -- regular camera-relative shoulder before free look.
                    local turn=angle(v.yaw)
                    local steady=owned.lastZ and math.abs(body.z-owned.lastZ)<.05
                    owned.lastZ=body.z
                    if t.doorYaw and (not turn or math.abs(angle(turn-t.doorYaw))>4
                        or owned.offset~=offset() or owned.lift~=api.controls.lift) then t.doorYaw=nil end
                    if not t.doorYaw and math.abs(body.x)<.5 and math.abs(body.z)<100 and
                        ((steady and now-owned.started>=.25) or now-owned.started>.55 or
                         not turn or math.abs(angle(turn-owned.bridge))>4 or t.target or
                         owned.offset~=offset() or owned.lift~=api.controls.lift) then
                        expected.x,expected.z,expected.actor=body.x,body.z,nil
                        return step(o,t,now)
                    end
                end
                if not cursor and (t.target~=nil or t.blend or t.landing or owned.offset~=offset() or owned.lift~=api.controls.lift) then
                    if v.collision=="true" then return exit("collision") end
                    return step(o,t,now)
                end
            else
                if not cursor and nativeDoor(o,t,body,v,now) then return end
                if not cursor and owned.confirmed and owned.correction and owned.offset==0
                    and not (t.restore or t.target or t.blend or shoulder.wanted or t.landing)
                    and v.collision~="true" and v.back and v.rise and not near.atEye(v)
                    and math.abs(body.x)<.5 and math.abs(body.y)<.5 and math.abs(body.z)<100
                    and api.memory.preferred(not t.indoor) and onFoot(o,now)>300
                    and crossingArm(expected,body.length,v.fov,not t.indoor) then
                    if not t.preDoor then
                        t.preDoor=now
                        threshold.early=threshold.early+1
                    end
                    if now-t.preDoor<.14 then return end
                end
                -- A character blend can outlast the normal miss window.
                -- Only wait for an arm approaching this same saved stop.
                -- Do not issue another handle or extend the deadline.
                if owned.bridge and not owned.confirmed and not cursor and not t.target
                    and v.collision~="true" and now-owned.started<.45 then
                    local gap=math.abs(delta)
                    if not owned.gap or gap<owned.gap-.01 then
                        owned.gap=gap
                        t.miss=now
                        return
                    end
                end
                t.miss=t.miss or now
                if transitioning and not cursor and now-t.miss<.15 then return end
                if not transitioning and not t.native and not owned.confirmed and now-owned.started<1.25 then return end
                -- Some menus keep the exploration proxy and reset its arm
                -- without changing world state. Recover once after control
                -- returns. A lost request in ordinary gameplay stays lost.
                if cursor or (t.lastCursor and now-t.lastCursor<.5) then
                    suspend()
                    api.memory.reset()
                elseif t.path and (transitioning or t.restore) then
                    api.memory.recheck(t.indoor)
                end
                blends.lost=blends.lost+1
                exit("correction lost")
            end
            return
        end
        local age=now-t.started
        if age>1.25 then return endReturn(match and "matched" or "unconfirmed") end
        if match then
            if age>=.55 then endReturn("matched") end
        elseif (t.allow or (t.manual and delta>.01)) and not cursor and v.collision~="true" and
            (delta>.01 or (age>=.55 and body.length>=99)) then
            -- A Home exit can also reveal a native scroll missed by both
            -- samplers. Require a recognizable saved stop and an on-curve
            -- outward drift before treating it as a missed wheel exit.
            if not t.allow then
                local stop=api.zoom.advance(t.shot,t.indoor,0)
                local f=t.indoor and 80 or 60+30*(body.length-100)/700
                if not stop or not v.fov or math.abs(f-v.fov)>.4
                    or body.length>(t.indoor and 180.1 or 800.1) then return end
                blends.manual=blends.manual+1
            end
            zoom.drift=body.length
            if not t.indoor then
                -- An early native reading may still be interpolating. Use
                -- it to extend the wait, never to shorten a carried count.
                t.remaining=math.max(t.remaining or 0,remainingWide(body.length))
                checkWideReturn(t)
            end
            request(o,now,t.indoor,t.shot,true)
        end
    end
    local function switchConfig(o,h,b,v,indoor)
        if not (b.length>=.99 and b.length<=(indoor and 180.1 or 800.1)
            and (math.abs(b.y)<.5 or (h.source=="third" and offset()~=0 and b.y/offset()>=0 and b.y/offset()<=1))
            and math.abs(b.x)<.5 and math.abs(b.z)<100
            and type(v.fov)=="number" and v.fov>=55 and v.fov<=95
            and v.back and v.rise and v.lateral and angle(v.yaw)) then return end
        h.checked=true
        local ok,cfg=pcall(horizontalConfig,o,v.yaw)
        if ok and cfg then
            h.stage,h.yaw="target",angle(v.yaw)
            return cfg
        end
        if h.source=="eye" and math.abs(v.lateral)<20 then
            ok,cfg=pcall(lateralConfig)
            if ok and cfg then h.stage="additive";return cfg end
        end
        h.stage="waiting"
    end
    -- Sample only the current pawn. A valid arm length alone is not
    -- enough: the arm can reach 100 well before the height has settled.
    local function settled(h,b,v,indoor,now)
        if near.atEye(v) or v.collision=="true" or math.abs(b.y)>=.5
            or b.length<(indoor and 119.9 or 99.9) or b.length>(indoor and 180.1 or 800.1)
            or type(v.fov)~="number" or v.fov<55 or v.fov>95
            or (indoor and math.abs(v.fov-80)>1) then h.since=nil;return false end
        if not h.since or h.indoor~=indoor or now-h.tick>.4
            or math.abs(h.arm-b.length)>.1 or math.abs(h.z-b.z)>.05 or math.abs(h.fov-v.fov)>.1 then
            h.since,h.arm,h.z,h.fov,h.indoor=now,b.length,b.z,v.fov,indoor
        end
        h.tick=now
        if now-h.start<.32 or now-h.since<.06 then return false end
        h.native=b.z
        return true
    end
    -- An absolute socket freezes all three components, including the last
    -- room's Z. Move just the horizontal component onto a neutral target
    -- once at the boundary, before the next camera sample. Never overlap
    -- handles or modify a non-neutral target. Corrections also own arm/FOV
    -- and must relinquish them here even if this binding isn't available.
    local function doorTarget(o,r,b,v,now,indoor)
        local yaw=angle(v.yaw)
        if not yaw or r.additive or o.targetMiss or near.atEye(v) or math.abs(b.x)>.5
            or math.abs(b.z)>=100 or not v.lateral or not v.back or not v.rise
            or type(v.fov)~="number" or v.fov<55 or v.fov>95
            or (math.abs(b.y-r.offset)>.5 and math.abs(b.y)>.5) then return end
        local ok,cfg=pcall(horizontalConfig,o,yaw,r)
        if not ok or not cfg then return end
        local h=r.height or {count=lastHeight.count,source="door",initial=b.z}
        exit("shoulder doorway")
        if owned or blocked then return true end
        h.start,h.since,h.yaw,h.checked,h.stage=now,nil,yaw,true,"door"
        h.before,h.after,h.native,h.missing=nil,nil,nil,nil
        o.height,lastHeight=h,h
        request(o,now,indoor,nil,false,false,true,cfg)
        if owned and owned.side then
            owned.height=h
            doors.converted=doors.converted+1
        end
        return true
    end
    -- A target offset can be world-relative. Confirm the final framing
    -- against the local camera and hand off once on a turn, never refresh
    -- a handle every frame. A failed or delayed stop cannot overlap a new one.
    local function followTarget(o,r,b,v,now,cursor,indoor)
        local h=r.height
        if cursor then h.since=nil;return end
        if r.indoor~=indoor then
            -- The same target is valid on both sides. Releasing it while
            -- the arm is blending leaves the player centered for several
            -- frames. Keep the handle and sample the new height instead.
            r.indoor,r.started=indoor,now
            h.stage,h.since,h.native,h.missing="door",nil,nil,nil
            h.start=now
            doors.kept=doors.kept+1
            blends.shoulder=blends.shoulder+1
        end
        local ready=settled(h,b,v,indoor,now)
        local yaw=angle(v.yaw)
        local turned=not yaw or math.abs(angle(yaw-r.horizontal))>4
        local matched=v.lateral and math.abs(v.lateral+r.offset)<1
        if matched then
            r.confirmed=true
            shoulder.last="applied"
            h.missing=nil
        elseif now-r.started>.3 then h.missing=h.missing or now end
        local missed=h.missing and now-h.missing>=.08
        if not (turned or missed) then return end
        -- Small steering corrections at the boundary can exceed four
        -- degrees while the character is still framed correctly. Keep the
        -- measured shoulder until we can hand off at a stable height.
        if h.stage=="door" and not ready and matched and yaw
            and math.abs(angle(yaw-r.horizontal))<=14 and now-h.start<.65 then return end
        if missed and not turned then o.targetMiss=true end
        h.stage=turned and "turn" or "miss"
        exit("shoulder "..h.stage)
        if owned or blocked or not ready then return end
        if not capture(o,b,v,indoor) then return end
        request(o,now,indoor,{x=b.x,z=b.z},false,false,true)
        if owned and owned.side then owned.height=h end
        o.height=nil
    end
    local function measureSwitch(o,body,v,now,cursor)
        local s=o.switch
        if not s then return end
        local elapsed=now-s.start
        if elapsed>.5 or cursor or v.collision=="true" or not shoulder.wanted
            or (owned and not owned.side) then o.switch=nil;return end
        if s.request and math.abs(body.y-offset())<.5 then s.socket=s.socket or elapsed end
        -- The camera manager can trail the requested socket. Record a
        -- separate pawn-relative measurement, never infer a rendered frame.
        if type(v.lateral)=="number" and not near.atEye(v) then
            if s.request and math.abs(v.lateral+offset())<1 then s.view=s.view or elapsed end
            if not s.view and math.abs(v.lateral)<1 then s.centered=s.centered+1 end
        end
        if s.socket and s.view then o.switch=nil end
    end
    local function sideView(o,body,v,now,cursor,indoor)
        measureSwitch(o,body,v,now,cursor)
        local r=owned
        if r then
            if not shoulder.wanted then
                if r.height then
                    r.height.before=body.z
                    o.compareHeight={height=r.height,time=now,length=body.length,indoor=indoor}
                end
                o.height,o.switch=nil,nil
                return exit("shoulder off")
            end
            if r.horizontal then return followTarget(o,r,body,v,now,cursor,indoor) end
            if r.indoor~=indoor then
                if cursor then return end
                blends.shoulder=blends.shoulder+1
                if doorTarget(o,r,body,v,now,indoor) then return end
                doors.fallback=doors.fallback+1
                r.indoor=indoor
                if r.confirmed then
                    r.crossing,r.started=true,now
                    r.missing=nil
                end
            end
            if math.abs(body.y-r.offset)<.5 then
                r.confirmed=true
                shoulder.last="applied"
                if r.checkWheel then
                    zoom.current=body.length
                    zoom.state=math.abs(body.length-800)<.01 and "matched" or "native"
                    r.checkWheel=nil
                end
                r.missing=nil
                if r.crossing and now-r.started>=.35 then
                    sideStats.kept=sideStats.kept+1
                    r.crossing=nil
                end
            elseif r.additive and not r.confirmed and now-r.started>=.35
                and not cursor and v.collision~="true" and not near.atEye(v)
                and capture(o,body,v,indoor) and (not indoor or math.abs(v.fov-80)<=1) then
                -- Some builds can expose a config member yet ignore the
                -- delta. Stop it before trying the regular socket once.
                exit("shoulder delta ignored")
                if owned or blocked then return end
                if o.switch then o.switch.path="retry" end
                resumeShoulder(o,now,indoor)
            elseif now-r.started>1.25 then
                shoulder.wanted,shoulder.last=false,"offset unavailable"
                exit("shoulder unavailable")
            elseif r.crossing then
                -- A real preset reset can clear the socket. Ignore isolated
                -- samples and allow only one repair after the new view settles.
                if cursor or v.collision=="true" or near.atEye(v) or math.abs(body.y)>=.5 then
                    r.missing=nil
                    return
                end
                local shot=capture(o,body,v,indoor)
                if not shot or (indoor and math.abs(v.fov-80)>1) then r.missing=nil;return end
                r.missing=r.missing or now
                if now-r.missing<.08 then return end
                exit("shoulder reset")
                if owned or blocked then return end
                sideStats.repaired=sideStats.repaired+1
                request(o,now,indoor,{x=shot.x,z=shot.z},false,false,true)
            end
        elseif not cursor and v.collision~="true" then
            local fresh=o.sideStart and now-o.sideStart<=.35
            local s=o.switch
            local shot,prepared
            if not near.atEye(v) and (not indoor or (type(v.fov)=="number" and math.abs(v.fov-80)<=1)) then
                shot=capture(o,body,v,indoor,fresh,nil,fresh and o.height and o.height.source=="third")
            end
            local h=o.height
            if h then
                h.initial=h.initial or body.z
                if fresh and not h.checked and (s or shot) then
                    prepared=switchConfig(o,h,body,v,indoor)
                    if prepared then
                        shot=nil
                        if s then s.path=h.stage end
                    end
                end
                if not prepared then
                    if h.source=="eye" or h.yaw then
                        if not settled(h,body,v,indoor,now) then return end
                        if s then s.path="settled" end
                    end
                    if not shot then return end
                    h.native=body.z
                    if h.stage=="waiting" or h.stage=="pending" then h.stage="socket" end
                    o.height=nil
                elseif not h.yaw then o.height=nil end
            end
            if not (shot or prepared) then return end
            -- A horizontal request has no socket override at all. The
            -- camera-relative fallback copies only the settled socket.
            request(o,now,indoor,shot and {x=shot.x,z=shot.z},false,false,true,prepared)
            if owned and owned.side then
                owned.height=h
                if fresh then
                    sideStats.fresh=sideStats.fresh+1
                    sideStats.delay=("%.3f"):format(now-o.sideStart)
                end
                if s and not s.request then
                    s.request=now-s.start
                    s.pose=("%.1f/%.1f"):format(body.length,body.z)
                    if s.path=="waiting" then s.path="settled" end
                end
            end
            o.sideStart=nil
        end
    end
    -- A doorway may hand back the saved extended stop before its indoor
    -- flag changes. Never widen capture() for an arbitrary gameplay camera.
    local function savedDoor(room,body,v,waiting)
        if not api.controls.extended or not body or type(v.fov)~="number" or v.collision=="true" then return end
        local length=api.memory.preferred(room)
        local lo,hi=api.zoom.bounds(room)
        if length and length>=lo and length<=hi and math.abs(body.length-length)<.01 then
            -- The FOV can still be blending on the first frame. The arm
            -- alone may start a wait, never a camera or visibility request.
            if waiting and v.fov>=55 and v.fov<=95 then return true end
            if math.abs(v.fov-api.zoom.fov(length,room))<=.4 then return {length=length} end
        end
    end
    local function waitForRoom(r,indoor,now,awaitFlag)
        -- If the proxy actually leaves the eye, restore visibility NOW.
        -- Reacquire only after two safe samples from the same world and pawn.
        local resume={context=r.context,system=r.system,indoor=indoor,started=now,
                      preview=api.body.shown(),shots=r.shots,awaitFlag=awaitFlag,
                      height=eyeHeight,source=eyeSource}
        if awaitFlag then
            resume.shots=resume.shots or {}
            resume.shots[r.indoor]=r.shot
        end
        exit("doorway")
        if owned or blocked or not near.available() then return end
        door=resume
        crossing.last="settling"
        status("Starting","Waiting for the doorway","doorway")
    end
    local function resumeRoom(o,body,v,now,cursor,indoor)
        local d=door
        if d.awaitFlag then
            -- Bound both orders of the area/arm handoff to the same window.
            if now-d.started>.65 then
                exit("left eye view")
                return unavailable("left eye view")
            end
            if indoor~=d.indoor then return end
            d.awaitFlag=false
        end
        if d.indoor~=indoor or now-d.started>2 then return exit("doorway cancelled") end
        if cursor or near.atEye(v) or v.collision=="true" or not v.back or not v.rise then
            d.length=nil
            return
        end
        local shot=capture(o,body,v,indoor,false,savedDoor(indoor,body,v))
        if not shot or (indoor and math.abs(v.fov-80)>1) then d.length=nil;return end
        local priorLength=d.length
        d.length=shot.length
        if not priorLength or math.abs(priorLength-shot.length)>.5 then return end
        door=nil
        crossing.restarts,crossing.last=crossing.restarts+1,"restarting"
        request(o,now,indoor,shot,false,nil,nil,nil,d)
        if owned then
            owned.restorePreview,owned.reentry,owned.shots=d.preview,true,d.shots
        end
    end
    -- Only intercept a validated on-foot wheel pulse. The Game setting
    -- allows the native arm to start moving first. At the close end several
    -- native slots share 100, so one outward tick can otherwise do nothing.
    local function adjust(o,body,v,now,cursor,indoor)
        local d=dial
        dial=nil
        if not d or cursor or v.collision=="true" or near.atEye(v) or not v.back or not v.rise
            or now-d.start>.35 or (owned and (not owned.confirmed or owned.indoor~=indoor)) then return end
        local current=capture(o,body,v,indoor,shoulder.wanted)
        if not current then return end
        local expected=indoor and 80 or 60+30*(body.length-100)/700
        if math.abs(v.fov-expected)>.5 then return end
        local shot=current
        if d.level==0 then
            -- In Game, leave the original stops native. At an endpoint
            -- the next outward or inward movement can enter the extra range.
            local beyond=api.controls.extended and
                ((d.delta<0 and body.length<=(indoor and 120.01 or 100.01))
                or (d.delta>0 and body.length>=(indoor and 179.99 or 799.99)))
            if not beyond then
                if indoor or d.delta<=0 or math.abs(body.length-100)>.01 then return end
                if now-d.start<.055 then dial=d;return true end
            end
        elseif o.native and o.native.system==o.sys and o.native.indoor==indoor
            and now-o.native.time<.4 then
            shot=o.native.shot
        end
        local target,wide=api.zoom.advance(shot,indoor,d.delta,d.level)
        if not target or target==shot then return end
        -- The native camera may already be moving at the first custom
        -- tick. Count from the previous stop, but never rewind the lens
        -- to it before the blend starts.
        if shot~=current and (current.length-shot.length)*d.delta>0
            and (target.length-current.length)*d.delta>=0 then shot=current end
        local t={context=o,system=o.sys,indoor=indoor,started=now,shot=shot,anchor=shot,target=target,wide=wide,
                 pulseTime=target.tuned and d.start or nil}
        if not indoor then
            t.remaining=remainingWide(shot.length)
            trackWheel(t,d.delta)
        end
        if owned then
            exit("zoom")
            if owned or blocked then return true end
        end
        o.native=nil
        returning=t
        zoom.saved,zoom.current,zoom.drift=shot.length,nil,nil
        request(o,now,indoor,shot,true)
        if owned and owned.correction then
            if d.level==0 then tuning.close=tuning.close+1 else tuning.custom=tuning.custom+1 end
        end
        return true
    end
    local function remember(o,body,v,now,indoor,regular,from)
        local corrected=owned and owned.correction and owned.confirmed and returning
            and not returning.blend and not returning.target
        local current,path,length
        local standing=regular and api.seat.pending(now)
        local quick=regular and (api.memory.quick(indoor) or standing)
        -- Some proxy cameras expose no collision flag. A much shorter
        -- horizontal reach near level is a reason to defer, never a zoom.
        local reach=from and math.min(from.length,body.length) or body.length
        local obstructed=v.collision=="?" and type(v.pitch)=="number" and math.abs(v.pitch)<40
            and v.back and v.back<reach*math.cos(math.rad(v.pitch))*.70
        if (regular or corrected) and not dial and not near.atEye(v) and v.collision~="true"
            and not obstructed and v.back and v.rise and (quick or now>=(o.ready or 0))
            and (not owned or (owned.confirmed and owned.indoor==indoor)) then
            local seatBase=standing and not owned and not from and api.seat.released(o,indoor,now,body)
            current=capture(o,seatBase or body,v,indoor,shoulder.wanted,from,quick and api.memory.party(indoor))
            if not current and quick and from and not from.rideArm and not shoulder.wanted
                and not api.memory.party(indoor) and onFoot(o,now)>300
                and crossingArm(from,body.length,v.fov,indoor) then
                -- The outgoing stop was confirmed on this same pawn. The
                -- released arm is in flight, outside both native ranges.
                -- Accept its current pivot only, never save its distance.
                current=capture(o,body,v,indoor,false,{length=body.length})
                if current then threshold.partial=threshold.partial+1 end
            end
            if seatBase and current then api.seatEarly=(api.seatEarly or 0)+1 end
        end
        if quick and current and not (owned and owned.horizontal and owned.indoor~=indoor) then
            length,path=api.memory.take(indoor,now,current,shoulder.wanted or api.controls.lift~=0)
        else length=api.memory.observe(indoor,now,current,corrected) end
        local home=standing and current and api.seat.take(o,indoor,now)
        if home and not length and not path and not dial and not from
            and (home.shot or math.abs(home.length-current.length)>.35 or
                (home.seatZ and math.abs(current.z-home.seatZ)<.5 and math.abs(current.z-home.z)>.1)) then
            local preferred=api.memory.preferred(indoor)
            if not preferred or math.abs(preferred-home.length)<.5 then
                length,path=home.length,"resume"
            end
        end
        if not length then return end
        -- Restore once through the same measured request path as a wheel
        -- blend. Only the distance is from disk. Use this pawn's own pivot.
        local target={length=length,fov=api.zoom.fov(length,indoor),
                      x=current.x,y=current.y,z=current.z,actor=current.actor,tuned=true}
        if owned then
            exit("zoom")
            if owned or blocked then return true end
        end
        o.native=nil
        local remaining=not indoor and remainingWide(current.length) or nil
        local start=current
        local ramp,restoreZ,portrait
        -- A close seat can leave its vertical socket behind even after
        -- zoom and the target lift recover. Match both sides of the handoff.
        if home and path=="resume" and home.seatZ and math.abs(current.z-home.seatZ)<.5
            and math.abs(home.length-length)<.5 and math.abs(current.z-home.z)>.1 then
            target.z,restoreZ=home.z,true
            -- The underlying outdoor wheel slot can still be the bench
            -- close-up on a later doorway. Only carry this confirmed pair
            -- on the current controller, lens, owner and saved zoom.
            if not indoor then o.seatOutdoor={length=length,z=home.z} end
        end
        if home and path=="resume" and home.shot and math.abs(home.length-length)<.5 then
            local p=home.shot
            if now-p.time<.40 and math.abs(current.length-p.base)<.5 and math.abs(current.z-p.z0)<.5
                and math.abs(current.y-p.y0)<.5 and math.abs(current.x-p.x)<.5 then
                -- The seat did not override FOV. Retire its handle and
                -- rebuild the last visible pose on the exploration route
                -- in this same update, before easing all axes together.
                start={length=p.length,x=p.x,y=p.y,z=p.z,fov=current.fov}
                portrait=true
                target.z=home.z
                api.portraitReturns=(api.portraitReturns or 0)+1
            end
        end
        if path=="resume" and from and from.rideArm==length and not indoor then
            -- The dismount already validated this measured frame. Put the
            -- exact saved distance and shoulder on the new pawn together.
            -- Never make a separate wheel stroke for the last fraction.
            start=target
            dismount.direct=dismount.direct+1
        elseif path=="resume" and not (o.landed and now-o.landed<3 and length>800) then
            local distance=math.abs(length-current.length)
            local targetOffset=field(field(field(o.sys,"CoreModule"),"OriginCameraBoneInfo"),"TargetOffset")
            local z=field(targetOffset,"Z")
            local lift=api.controls.lift
            if type(z)~="number" or math.abs(z-lift)>.01 then z=0 end
            if portrait or restoreZ or distance>.35 or math.abs(lift-z)>.01
                or math.abs(current.y-offset())>.5 or math.abs(current.fov-target.fov)>.25 then
                ramp={z=z,side=start.y,u=0}
            elseif api.zoom.native(current,indoor) then
                start=target
                menuReturns=menuReturns+1
            end
        elseif path=="party" or math.abs(current.length-length)<.01 then
            start=target
        end
        if path=="door" and from then
            if indoor then
                -- An indoor seat may be the first interaction of the run.
                -- The outgoing shot is evidence only for this one visit.
                local b=o.testBody
                local preferred=api.memory.preferred(false)
                o.beforeRoom=nil
                if b and preferred and math.abs(b.length-preferred)<.5
                    and math.abs(from.length-preferred)<.5 and math.abs(b.z)<100
                    and math.abs(b.x)<.5 and now-o.sampleTime<.2 then
                    o.beforeRoom={length=preferred,z=b.z}
                end
            end
            threshold.speed=onFoot(o,now)
            if math.abs(from.length-length)>.1 or math.abs(from.fov-target.fov)>.25 then
                start={length=from.length,fov=from.fov,x=current.x,y=current.y,z=current.z,actor=current.actor}
            end
        end
        local outside=o.seatOutdoor
        if outside and not indoor and path=="door" and math.abs(outside.length-length)<.5 then
            target.z,restoreZ=outside.z,true
            api.outdoorRestores=(api.outdoorRestores or 0)+1
        end
        returning={context=o,system=o.sys,indoor=indoor,started=now,shot=start,anchor=current,
                   target=start~=target and target or nil,remaining=remaining,natural=true,
                   wide=not indoor and length==800 and not api.controls.extended,restore=length,
                   restoringRoom=indoor,path=path,entry=now,departure=path=="door" and from or nil,
                   restoreZ=restoreZ or portrait}
        if path=="door" and from and start~=target and math.abs(from.length-length)<.01
            and math.abs(from.fov-target.fov)>.25 then
            returning.equal=true
            threshold.equal=threshold.equal+1
        end
        if ramp then
            -- Start the clock on the first valid exploration sample. A
            -- prebuilt blend avoids waiting an extra frame at the native
            -- stop. A delayed or rejected lens must still pass compare().
            local t=returning
            local delta=length-start.length
            t.shot,t.target,t.ramp=target,nil,ramp
            local duration=math.min(.44,.19+math.abs(delta)*.0004)
            if portrait then duration=math.min(.7,.30+math.abs(delta)*.00045) end
            local slope=0
            local prior=o.testBody
            local dt=prior and o.sampleTime and now-o.sampleTime
            if dt and dt>0 and dt<.1 and math.abs(delta)>1 and not home and
                o.collision~="true" and prior.length>=99 and prior.length<=801 then
                -- Retain outward motion from the native RMB blend. A
                -- reversal or a paused map always starts at zero velocity.
                slope=math.min(2,math.max(0,(start.length-prior.length)*duration/(dt*delta)))
            end
            t.blend={from=start,last=now,duration=duration,delta=delta,slope=slope,portrait=portrait}
            api.smoothReturns=(api.smoothReturns or 0)+1
            if restoreZ then api.seat.restores=api.seat.restores+1 end
        end
        zoom.saved,zoom.current,zoom.drift=returning.shot.length,nil,nil
        local yaw=angle(v.yaw)
        if path=="party" and shoulder.wanted and yaw and not o.targetMiss then
            returning.swapYaw=yaw
        elseif path=="door" and from and from.raised then
            returning.doorYaw=yaw
            blends.shoulder=blends.shoulder+1
        end
        requestShot(o,returning,now,start)
        return true
    end
    -- Survey 33 ground rides blended the 90 degree, Z -30 camera toward
    -- a faster preset. At 99.1 degrees, 139.3 of a 200 unit extension
    -- remained. Check the socket and the distance independently so that
    -- acceleration can be the first acknowledgement of a new request.
    local function movingArm(b,fov,arm)
        if not arm or arm<=800 or fov<=90 or fov>105 or b.length<=800
            or b.length>arm+1 or math.abs(b.x)>1 then return false end
        local speed=(fov-90)/30
        return math.abs(b.z+30+10*speed)<.25
            and math.abs(b.length-mix(arm,800,speed))<2
    end
    -- Read all three values before Stop can reset just the arm. On quick
    -- starts 999.976 and 24.997 were the same fraction of 1000 and +25
    -- above the native 800 and 0. Require that relationship on the outgoing
    -- centered shot. The incoming system must still match this exact vector.
    local function startLift(arm,n,length,z,fov,h)
        if not arm or arm<=800 or arm>1000 or type(fov)~="number" or type(h)~="number" then return end
        local scale=(length-800)/(arm-800)
        if scale>=.985 and scale<1 and math.abs(fov-90)<.12 and math.abs(z+40)<.3
            and math.abs(h-n*scale)<.003 then return {x=0,y=0,z=h,start=true} end
    end
    local function rideProof(r,arm,start)
        if not arm or arm<=800 or arm>1000 or r.offset~=0 or r.applied==0
            or r.applied~=api.controls.lift or r.liftX~=0 or r.liftY~=0
            or r.system~=r.context.sys or r.context.collision=="true" then return end
        local b=field(field(r.system,"CoreModule"),"OriginCameraBoneInfo")
        local s,t=field(b,"SocketOffset"),field(b,"TargetOffset")
        local length,y,z=field(b,"SpringArmLength"),field(s,"Y"),field(s,"Z")
        local x,h=field(s,"X"),field(t,"Z")
        local fov=call(r.context.manager,"GetFOVAngle")
        if type(fov)~="number" or type(h)~="number" or type(length)~="number"
            or type(z)~="number" or x~=0 or y~=0 or field(t,"X")~=0 or field(t,"Y")~=0 then return end
        if start then
            if length==arm and h==r.applied and math.abs(z+40)<.1 and math.abs(fov-90)<.01 then
                -- Some proxies publish the first blended sample only after Stop.
                r.startArm=arm
            end
            return startLift(arm,r.applied,length,z,fov,h)
        elseif movingArm({length=length,x=x,z=z},fov,arm)
            and math.abs(h-r.applied*(1-(fov-90)/30))<.05 then
            return {x=0,y=0,z=h}
        end
    end
    -- Fade just the carried distance. The game's own wheel is already
    -- moving the underlying arm during an inward roll. Near the upper
    -- stop the trace measured 24 units/degree (737.6 at 87.4). Account
    -- for speed only on the matching ground camera. The mount animation
    -- itself can also lower the socket, without changing FOV.
    local function rideStep(o,b,v,now,cursor)
        local slide=o.rideBlend
        if cursor or v.collision=="true" then slide.last=now;return end
        if slide.ground==nil then
            slide.ground=math.abs(b.z+30+math.max(0,v.fov-90)/3)<.25 and v.fov<=105
        end
        local u=smooth(slide,now,strokeDuration)
        if u==0 then return end
        local target=o.rideLimit
        if slide.direction<0 then
            local speed=slide.ground and (-30-b.z)/10 or 0
            if speed<.01 or speed>.5 then speed=0 end
            target=math.max(200,math.min(800,800+24*(v.fov-90-30*speed)/(1-speed)))
        end
        if u<1 then
            o.rideArm=mix(slide.from,target,u)
        elseif slide.direction<0 then
            o.rideArm,o.rideBlend=nil,nil
            mountZoom.inward=mountZoom.inward+1
        else
            o.rideArm,o.rideBlend,o.rideLimit=target,nil,nil
            mountZoom.outward=mountZoom.outward+1
        end
    end
    -- A single handle covers height, shoulder and carried distance.
    -- Never write the native wheel, actor, rotation or FOV.
    local function framing(o,b,v,now,cursor,room)
        local riding=o.mode=="mount"
        local r=owned
        local n,side=api.controls.lift,offset()
        if not api.controls.extended then o.rideArm,o.rideLimit,o.rideBlend=nil,nil,nil end
        local sliding=riding and o.rideBlend
        local arm=riding and o.rideArm or nil
        -- Ground riding reached 99.1 degrees. The special flight camera
        -- has a separate positive socket and a 115 degree preset.
        local boost=riding and type(v.fov)=="number" and v.fov>=110
        if o.lastLift~=n or o.lastSide~=side or o.lastBoost~=boost then
            o.lastLift,o.lastSide,o.lastBoost=n,side,boost
            o.frameFailed,o.frameProbe=nil,nil
        end
        if r and (not r.frame or r.context~=o or r.system~=o.sys or (r.socket and r.boost~=boost)) then
            exit("framing changed")
            return
        end
        if not r and o.frameFailed then o.rideBlend,o.rideArm=nil,nil;return end
        if not r and side==0 and n==0 and not arm and not sliding then return end
        local limit=(arm or (r and r.rideArm)) and 1001 or 801
        if not b or not near.available() or call(o.sys,"IsValid")~=true or near.guard(o,v,cursor)
            or not v.fov or v.fov<50 or v.fov>116 or (riding and (b.length<199 or b.length>limit)) then
            if sliding then o.rideBlend,o.rideArm=nil,nil end
            if r then exit("framing paused") end
            return
        end
        if sliding then
            rideStep(o,b,v,now,cursor)
            arm=o.rideArm
            if not r and not arm and side==0 and n==0 then return end
        end
        local replacing
        local moving=riding and movingArm(b,v.fov,arm)
        local armOK=not arm or math.abs(b.length-arm)<=1 or moving or
            (r and r.confirmed and r.rideArm==arm and v.fov>90 and not boost
            and b.length>800 and b.length>=800+.4*(arm-800) and b.length<=arm)
        if r and arm and r.rideArm==arm and not cursor and not armOK then
            r.armMiss=r.armMiss or now
            if now-r.armMiss>.8 then
                o.rideArm,arm=nil,nil
                mountZoom.clamps=mountZoom.clamps+1
            end
        elseif r then r.armMiss=nil end
        if r and (r.offset~=side or r.lift~=n or r.rideArm~=arm) then
            if (side~=0 or arm) and v.collision~="true" and deferEdit(r,cursor) then return end
            replacing=r
            exit("framing changed")
            if blocked or owned or (side==0 and n==0 and not arm) then return end
            r=nil
        end
        if r then
            r.deferred=nil
            local origin=field(field(o.sys,"CoreModule"),"OriginCameraBoneInfo")
            local z=field(field(origin,"TargetOffset"),"Z")
            -- In both ground runs the speed camera narrowed the side
            -- offset as its FOV widened. Keep one handle through the blend,
            -- including deceleration. A missing or reversed offset still fails.
            local ratio=riding and side~=0 and b.y/side or 0
            local scaled=riding and ratio>=.40 and ratio<=1.02 and math.abs(b.y-side)>=.5
            local raised=r.applied==0 or type(z)=="number" and
                (math.abs(z-n)<.1 or (scaled and math.abs(z-n*ratio)<.5)
                or (moving and math.abs(z-n*(1-(v.fov-90)/30))<.5))
            if (math.abs(b.y-side)<.5 or scaled) and raised then
                if moving and not r.confirmed and not r.moving then
                    mountZoom.moving=mountZoom.moving+1
                    r.moving=true
                end
                r.confirmed,r.missed=armOK,nil
                if scaled and not r.scaled then handoff.ride=handoff.ride+1 end
                r.scaled=scaled
                if riding then rideState=(scaled or moving) and "speed" or boost and "boost" or "riding" end
                if n~=0 and r.applied==n then liftState="applied" end
                if side~=0 then shoulder.last="applied" end
            elseif not cursor then
                r.missed=r.missed or now
                if now-r.missed>1.25 then
                    o.frameFailed=true
                    if riding then rideState="ignored" else liftState="ignored" end
                    exit("framing ignored")
                end
            end
            return
        end
        if cursor or v.collision=="true" or (math.abs(b.y)>.5 and not replacing) then return end
        local ok,cfg,socket
        if side==0 then ok,cfg=pcall(targetOnly)
        else
            -- An absolute length on an additive config would add 1000
            -- to the native arm. Use only a verified absolute socket here.
            if not arm then ok,cfg=pcall(lateralConfig) end
            if not ok or not cfg then
                -- Only borrow a stable native X/Z. Never freeze part of a
                -- mount transition or use an on-foot socket on a rider.
                local p=o.frameProbe
                o.frameProbe={x=b.x,z=b.z,fov=v.fov}
                local same=replacing and (replacing.confirmed or sliding) and replacing.socket and replacing.boost==boost
                if same or moving then p=o.frameProbe end
                if not p or math.abs(b.x)>1 or math.abs(b.z)>120 or math.abs(p.x-b.x)>.05
                    or math.abs(p.z-b.z)>.05 or math.abs(p.fov-v.fov)>.25
                    or (boost and (math.abs(v.fov-115)>.25 or math.abs(b.z-20)>.6))
                    or (not boost and b.z>=0 and b.z<19) then return end
                socket=same and replacing.socket or {x=b.x,z=moving and -30 or b.z}
                ok,cfg=pcall(config,true,socket,true,side)
            end
        end
        if not ok or not cfg then
            o.frameFailed=true
            if riding then rideState="unavailable" else liftState="unavailable" end
            return
        end
        if riding then rideState="checking" end
        request(o,now,room,nil,false,false,true,cfg)
        if owned then
            owned.frame,owned.socket,owned.boost=true,socket,boost
            owned.horizontal,owned.additive=nil,nil
        end
    end
    -- The horse animation blends the old socket into the new one for up
    -- to two seconds. Supply the incoming side through the neutral target
    -- and let the game interpolate height, FOV and position. Only a
    -- confirmed extended outdoor distance can cross the usual 800 cap.
    -- Never carry the outgoing pawn's handle, camera or socket.
    -- On moving landings the FOV can be within .05 degrees of rest
    -- while the horizontal target is still sharing the shoulder offset
    -- with the outgoing socket. Don't exchange that request for a
    -- shoulder-only one and let Z fall to zero. Wait for the live vector
    -- to converge *before* Stop, without widening the ownership check.
    local function landingReady(o,r,b,v,h,now)
        if o.mode~="foot" or not r.applied or r.applied==0 or r.applied~=api.controls.lift then return true end
        local t=field(field(field(o.sys,"CoreModule"),"OriginCameraBoneInfo"),"TargetOffset")
        local function close(value,want)
            return type(value)=="number" and type(want)=="number" and math.abs(value-want)<.02
        end
        if math.abs(b.y)<.01 and close(field(t,"X"),r.liftX) and close(field(t,"Y"),r.liftY)
            and close(field(t,"Z"),r.applied)
            and (not r.rideArm or math.abs(v.fov-api.zoom.fov(r.rideArm,false))<.004) then return true end
        if not h.tail then
            h.tail=now
            handoff.tails=(handoff.tails or 0)+1
        end
        -- A camera with its own resting offset must eventually go back
        -- through normal ownership validation. Keep the 2.65s deadline.
        return now-h.tail>=.45
    end
    local function saddle(o,b,v,now,cursor)
        local h,r=o.saddle,owned
        local riding=o.mode=="mount"
        local age=now-h.start
        local side,yaw=offset(),angle(v.yaw)
        if not api.controls.extended and not h.native then o.rideArm=nil end
        local function finish(reason)
            o.saddle=nil
            if not riding then
                if reason=="ride settled" and r and r.rideArm and not h.native then
                    -- capture() matches the exact sample being released.
                    -- Keep the requested stop separate from the measurement.
                    o.rideReturn={length=b.length,rideArm=r.rideArm}
                end
                o.rideArm=nil
            end
            if r and r.transit then exit(reason) end
            return blocked or owned~=nil
        end
        if not b and not r and age<.3 then return true end
        if not b or not yaw or not v.lateral or not v.back or not v.rise or near.atEye(v)
            or not near.available() or near.guard(o,v,cursor) or call(o.sys,"IsValid")~=true
            or (not riding and call(o.sys,"IsIndoorCameraActive")~=false)
            or (side==0 and not o.rideArm and api.controls.lift==0) or h.cancelled or dial or v.collision=="true" or type(v.fov)~="number" or v.fov<50 or v.fov>105
            or b.length<79 or b.length>1001 or math.abs(b.x)>1 or math.abs(b.z)>=100
            or (math.abs(b.y)>.5 and (side==0 or b.y/side<0 or b.y/side>1.03)) then
            return finish("ride interrupted")
        end
        if not r then
            if cursor or age>.35 then return finish("ride unavailable") end
            local ok,cfg=pcall(side==0 and targetOnly or horizontalConfig,o,yaw)
            if not ok or not cfg then
                if math.abs(b.y)>.5 and age<.25 then return true end
                return finish("ride target busy")
            end
            local arm=o.rideArm
            request(o,now,false,nil,false,false,true,cfg)
            if not owned and not blocked and arm and not o.rideArm and side~=0 then
                -- A rejected arm never costs a frame of shoulder tracking.
                -- Rebuild a clean target rather than reusing a partial config.
                ok,cfg=pcall(horizontalConfig,o,yaw)
                if ok and cfg then request(o,now,false,nil,false,false,true,cfg) end
            end
            if not owned then return finish("ride unavailable") end
            owned.transit,owned.additive=true,nil
            h.yaw=yaw
            if h.native and owned.rideArm then handoff.native=handoff.native+1 end
            if riding then handoff.mount=handoff.mount+1 else handoff.dismount=handoff.dismount+1 end
            return true
        end
        if not r.transit or r.system~=o.sys or r.context~=o then return finish("ride changed") end
        if age>2.65 or (side~=0 and math.abs(angle(yaw-h.yaw))>18) or r.rideArm~=o.rideArm then
            if age>2.65 and h.waited then dismount.expired=dismount.expired+1 end
            return finish("ride ended")
        end
        if cursor then h.since=nil;return true end
        local p=h.prev
        h.prev={x=b.x,z=b.z,fov=v.fov,length=b.length}
        local lo,hi=api.zoom.bounds(false)
        if riding then lo,hi=200,o.rideArm or 800 end
        local moving=riding and movingArm(b,v.fov,o.rideArm)
        -- During a moving dismount the speed camera can briefly plateau
        -- at 984/92.4 before returning to 1000/90. Frame-to-frame stability
        -- alone would release both the arm and shoulder at that plateau.
        -- Wait within the existing deadline, on this outgoing request only.
        if not riding and r.rideArm then
            if math.abs(b.length-r.rideArm)>.25 or math.abs(v.fov-api.zoom.fov(r.rideArm,false))>.05 then
                if not h.waited then dismount.waits=dismount.waits+1;h.waited=true end
                h.since=nil
                return true
            end
        end
        if not p or math.abs(b.y)>.25 or b.length<lo-.1 or b.length>hi+.1 or math.abs(p.x-b.x)>.05
            or (not moving and (math.abs(p.length-b.length)>.1 or math.abs(p.fov-v.fov)>.25
            or math.abs(p.z-b.z)>.05)) then h.since=nil;return true end
        h.since=h.since or now
        if age<(h.native and .60 or .32) or now-h.since<.08 then return true end
        if not landingReady(o,r,b,v,h,now) then return true end
        -- A sprint can already be in progress when the rider settles.
        -- Preserve the measured lift across the change to regular framing.
        if moving then r.rideProof=rideProof(r,r.rideArm,false) end
        if finish("ride settled") then return true end
        -- Replace in this sample, using this pawn's own settled socket
        -- or a pending on-foot zoom. The two handles never overlap.
        if riding then
            o.lastLift,o.lastSide,o.lastBoost=api.controls.lift,side,false
            o.frameProbe=h.prev
        end
        handoff.settled=handoff.settled+1
        return false
    end
    -- A new actor can inherit a single stale reading from our released
    -- target or spend several ticks blending its own. Never claim the latter.
    local function settleLift(o,b,v,now,cursor)
        local n,r=api.controls.lift,owned
        local age=o.liftStart and now-o.liftStart
        local old=o.previousLift
        o.previousLift=nil
        if n==0 or pending or door or near.active() or (r and not (r.side or r.correction)) then
            o.liftStart=nil
            return
        end
        if not age and not (r and r.applied==0 and not o.repairedLift and r.lift==n
            and now-r.started<=1.8) then return end
        if age and age>1.8 then o.liftStart=nil;return end
        if cursor or v.collision=="true" or not o.sys or near.guard(o,v,false) then return end
        if old and age and age<.10 and old.system==o.sys then
            local last=old.value
            o.releasedLift=last
            if o.saddle and o.mode=="mount" and b and b.x==0 and b.y==0 and last and last.z==n
                and last.startArm and last.startArm==o.rideArm and offset()==0 then
                local t=field(field(field(o.sys,"CoreModule"),"OriginCameraBoneInfo"),"TargetOffset")
                if field(t,"X")==0 and field(t,"Y")==0 then
                    last.proof=startLift(last.startArm,n,b.length,b.z,v.fov,field(t,"Z"))
                end
            end
            if o.saddle and o.mode=="foot" and b and last and last.z==n
                and last.rideSide==offset()
                and type(v.fov)=="number" and v.fov>90 and v.fov<=105 then
                local factor=1-(v.fov-90)/30
                if last.rideSide~=0 then
                    local k=b.y/last.rideSide
                    if k>=.5 and k<1 and math.abs(k-factor)<.005 then last.speedScale=k end
                elseif last.rideArm and last.rideArm==o.rideArm and math.abs(b.y)<.01
                    and last.groundScale and math.abs(last.groundScale-factor)<.005
                    and last.x==0 and last.y==0 then
                    -- In a centered sprint there is no shoulder ratio. Use
                    -- the independently measured ground arm and Z curve.
                    local t=field(field(field(o.sys,"CoreModule"),"OriginCameraBoneInfo"),"TargetOffset")
                    local z=field(t,"Z")
                    if type(z)=="number" and math.abs(z-n*last.groundScale)<.05
                        and field(t,"X")==0 and field(t,"Y")==0 then
                        last.speedScale=last.groundScale
                        api.sprintLandings=(api.sprintLandings or 0)+1
                    end
                end
            end
        end
        local t=field(field(field(o.sys,"CoreModule"),"OriginCameraBoneInfo"),"TargetOffset")
        local clear=neutralTarget(t)
        if not r then
            if not clear and not releasedTarget(o,t) and age and age<.60 then
                if not o.waitLift then handoff.waited=handoff.waited+1;o.waitLift=true end
                liftState="settling"
                return true
            end
            if clear and o.waitLift then
                if o.saddle and age<.60 then o.saddle.start=now end
                o.frameFailed,o.waitLift=nil,nil
            end
            return
        end
        if r.context~=o or r.system~=o.sys or r.transit or r.stopping or r.lift~=n or o.repairedLift then return end
        local lateralOnly=r.applied==n and r.horizontal and t and type(field(t,"Z"))=="number"
            and math.abs(t.Z)<.001 and type(field(t,"X"))=="number" and type(field(t,"Y"))=="number"
            and matches(t,r.liftX,r.liftY)
        if not (clear or lateralOnly) or now-r.started<.1 then r.neutralSince=nil;return end
        r.neutralSince=r.neutralSince or now
        if now-r.neutralSince<.06 then return end
        -- Rebuild via the ordinary edit path. A shoulder-only fallback
        -- cannot permanently count as a successful height request.
        if r.frame or (r.side or r.correction) and r.confirmed then
            if returning and returning.eyeExit and now-returning.eyeExit<=1.8 then
                api.eyeRetry=(api.eyeRetry or 0)+1
            end
            o.repairedLift,r.lift=true,nil
            handoff.retried=handoff.retried+1
        end
    end
    local function sample(o,body,v,now,cursor)
        o.releasedLift,o.rideReturn=nil,nil
        if blocked or (owned and owned.stopping) then return end
        if owned then
            owned.probeFov=owned.context==o and not cursor and v.collision~="true"
                and type(v.fov)=="number" and v.fov or nil
        end
        if settleLift(o,body,v,now,cursor) then return end
        local mounting=o.saddle and o.mode=="mount" and owned and owned.transit and owned.applied~=0
        if o.saddle and saddle(o,body,v,now,cursor) then return end
        if o.mode~="mount" then rideState="idle" end
        if o.mode=="mount" then
            dial=nil
            if pending or door or returning then exit("riding");return end
            -- Recheck once after a busy final blend. Never clear binding
            -- errors or retry a rejected engine call.
            if o.retrySaddle then
                local retry=o.retrySaddle
                o.retrySaddle=nil
                if now<=retry.untilTime and o.sys==retry.system and o.frameFailed and not owned
                    and not cursor and body and math.abs(body.y)<.5 and v.collision~="true"
                    and retry.lift==api.controls.lift and retry.side==offset()
                    and neutralTarget(field(field(field(o.sys,"CoreModule"),"OriginCameraBoneInfo"),"TargetOffset")) then
                    o.frameFailed=nil
                    handoff.retried=handoff.retried+1
                end
            end
            framing(o,body,v,now,cursor,false)
            if mounting and o.releasedLift and o.frameFailed and not owned
                and (rideState=="target unavailable" or rideState=="height unavailable") then
                o.retrySaddle={system=o.sys,lift=api.controls.lift,side=offset(),untilTime=now+.35}
            end
            return
        end
        local passive=not pending and not owned and not returning and not door
        local check=o.checkWide
        if check then
            -- Observe only the first third of a second after release. Stop
            -- attributing movement to the handoff on any new wheel input.
            if now-check.start<.5 and body and not cursor and type(v.fov)=="number"
                and check.pulses==wideStats.pulses and v.collision~="true"
                and (passive or (owned and owned.side)) and not near.guard(o,v,false)
                and call(o.sys,"IsIndoorCameraActive")==false then
                if not check.low then
                    wideStats.native=("%.3f/%.2f/%.2f"):format(body.length,v.fov,body.z)
                end
                check.low=math.min(check.low or body.length,body.length)
                sync.low=("%.3f"):format(check.low)
                if now-check.start>=.32 then o.checkWide=nil end
            else
                if not check.low then wideStats.native,sync.low="skipped","skipped" end
                o.checkWide=nil
            end
        end
        if passive then learnWide(o,body,v,cursor) else o.wideCandidate=nil end
        local regular=passive or (owned and owned.side)
        if not regular or (passive and not shoulder.wanted) then o.height,o.switch=nil,nil end
        local checkHeight=o.compareHeight
        if checkHeight then
            -- After a toggle compare only the same unmodified view. Do
            -- not report a zoom, a doorway or a new request as height drift.
            if not passive or cursor or shoulder.wanted or now-checkHeight.time>1 or not body
                or math.abs(body.length-checkHeight.length)>.1 or v.collision=="true"
                or near.guard(o,v,false) or call(o.sys,"IsIndoorCameraActive")~=checkHeight.indoor then
                o.compareHeight=nil
            elseif now-checkHeight.time>=.32 and math.abs(body.y)<.5 then
                checkHeight.height.after=body.z
                o.compareHeight=nil
            end
        end
        local custom=api.controls.level~=0 and o.mode=="foot"
        if passive and o.mode=="foot" and field(o.cam,"bDialogueCameraActive") then
            api.memory.pause()
        end
        if not regular or cursor or not custom then o.native=nil end
        if not regular or cursor or o.mode~="foot" then dial=nil end
        local memory=o.mode=="foot" and not cursor and (api.memory.active(now,body,v) or api.seat.pending(now))
        if o.party and (cursor or dial or not passive) then o.party=nil end
        if passive and not o.party and ((not shoulder.wanted and api.controls.lift==0) or o.mode~="foot" or cursor) and not dial and not custom and not memory then return end
        if pending and cursor then return end
        local r=owned
        local ref=pending or (passive and o) or (r or returning or door).context
        pending=nil
        local rejected=near.guard(o,v,cursor)
        if o~=ref or o.mode~="foot" or not body or not near.available()
            or call(o.sys,"IsValid")~=true or (r and o.sys~=r.system)
            or (returning and o.sys~=returning.system) or (door and o.sys~=door.system)
            then rejected="camera context" end
        local indoor
        if not rejected then
            indoor=call(o.sys,"IsIndoorCameraActive")
            if type(indoor)~="boolean" then rejected="indoor binding"
            else
                area=indoor and "indoor" or "outdoor"
                api.memory.visit(indoor,now)
                -- Pure vertical framing owns no arm or room-specific socket.
                -- A door must still be able to consume the new zoom memory.
                if r and r.frame then r.indoor=indoor end
                if (r or returning) and not (r and r.side) and (r or returning).indoor~=indoor then
                    if r and r.correction and r.confirmed and not cursor and not shoulder.wanted
                        and api.memory.quick(indoor) and v.collision~="true" and not near.atEye(v) then
                        local from=r.shot
                        exit(area)
                        if owned or blocked then return end
                        -- Re-read the released native arm instead of using
                        -- a previous-room socket or a transient camera FOV.
                        local origin=field(field(o.sys,"CoreModule"),"OriginCameraBoneInfo")
                        local z=field(origin,"SocketOffset")
                        local n,x,y,h=field(origin,"SpringArmLength"),field(z,"X"),field(z,"Y"),field(z,"Z")
                        if type(n)=="number" and type(x)=="number" and type(y)=="number" and type(h)=="number"
                            and v.back and v.rise and type(v.fov)=="number" and v.fov>=55 and v.fov<=95 then
                            local native={length=n,x=x,y=y,z=h}
                            remember(o,native,v,now,indoor,true,from)
                        end
                        return
                    elseif r and r.confirmed and not r.correction and not r.side and not r.notch
                        and not r.menuExit and not r.wideExit then
                        -- Both areas accept VELOCITY_EXPLORE. If the same eye
                        -- is still live, keep its handle and visibility ledger.
                        r.shots=r.shots or {}
                        r.shots[r.indoor]=r.shot
                        local reach=r.leanX and math.sqrt(r.leanX^2+r.leanY^2)
                        if not near.atEye(v,reach and reach>16,reach) then return waitForRoom(r,indoor,now) end
                        r.indoor,r.shot,r.carried=indoor,r.shots[indoor],false
                        r.crossed,r.repairs,r.repairedAt,r.blendSince=now,0,nil,nil
                        r.runUntil,r.lateRepairs,r.alignedHold=nil,0,nil
                        crossing.kept,crossing.last=crossing.kept+1,area
                        look.limits=area
                        status("On",indoor and "First person   /   Indoors" or "First person   /   Outdoors","doorway")
                    elseif r and r.correction and shoulder.wanted and r.offset~=0 and not cursor
                        and v.collision~="true" and math.abs(body.x)<=.5 and math.abs(body.z)<100 then
                        -- A confirmed raised shoulder already owns its target.
                        -- Carry the measured departure into the normal saved
                        -- distance blend before releasing that room's socket.
                        if r.confirmed and r.applied~=0 and r.applied==api.controls.lift
                            and r.offset==offset() and not r.bridge and not r.additive
                            and not o.targetMiss and angle(v.yaw) and api.memory.quick(indoor)
                            and math.abs(body.length-r.shot.length)<.01 and math.abs(body.y-r.offset)<.5
                            and not near.atEye(v) and v.lateral and v.back and v.rise
                            and type(v.fov)=="number" and v.fov>=55 and v.fov<=95 then
                            local ok,cfg=pcall(horizontalConfig,o,v.yaw,r)
                            if ok and cfg then
                                local from={length=body.length,fov=v.fov,raised=true}
                                exit(area)
                                if owned or blocked then return end
                                if remember(o,body,v,now,indoor,true,from) then return end
                                resumeShoulder(o,now,indoor)
                                return
                            end
                        end
                        -- Drop the previous area's corrected arm and FOV at
                        -- the boundary. Carry only the shoulder into the room.
                        blends.shoulder=blends.shoulder+1
                        if doorTarget(o,r,body,v,now,indoor) then return end
                        doors.fallback=doors.fallback+1
                        exit(area)
                        if owned or blocked then return end
                        resumeShoulder(o,now,indoor)
                        return
                    else rejected=area end
                end
            end
        end
        if rejected then
            o.party=nil
            if not (rejected=="special camera" and call(o.pawn,"IsAiming")==true) then suspend() end
            api.memory.reset()
            prior=nil
            dial,o.native=nil,nil
            if passive then return end
            if r or returning or door then return exit(rejected) end
            return unavailable(rejected)
        end
        if door then return resumeRoom(o,body,v,now,cursor,indoor) end
        if o.party then
            local intent=o.party
            if indoor~=intent.room or v.collision=="true" or not v.back or not v.rise
                or type(v.fov)~="number" or v.fov<55 or v.fov>95 then o.party=nil
            elseif not near.hasRig(o.pawn,true) then return
            else
                o.party=nil
                local shot=capture(o,body,v,indoor)
                -- A seamless doorway inside first person may not have
                -- exposed a third-person arm on this side of the door.
                local length=intent.length or api.memory.preferred(indoor) or (shot and shot.length)
                local lo,hi=api.zoom.bounds(indoor)
                if (not length or (length>=lo and length<=hi)) and math.abs(body.z)<100 and math.abs(body.x)<.5 then
                    -- Measure a fresh eye from this rig. Use only its own
                    -- pivot on exit, even if the previous lens is still at 1.
                    if length then
                        shot=shot or {x=body.x,y=0,z=body.z}
                        shot.length,shot.fov,shot.tuned=length,api.zoom.fov(length,indoor),true
                    end
                    before,after=reading(body,v),nil
                    request(o,now,indoor,shot,false,shot and {remaining=intent.remaining})
                    if owned then
                        owned.party,owned.restorePreview=true,intent.preview
                        api.memory.enterEye(indoor)
                    end
                    return
                end
            end
        end
        if memory and (regular or (r and r.correction)) and remember(o,body,v,now,indoor,regular,o.rideReturn) then return end
        if regular then
            if dial and adjust(o,body,v,now,cursor,indoor) then return end
            if custom and not cursor and v.collision~="true" then
                local shot=capture(o,body,v,indoor,shoulder.wanted)
                local expected=indoor and 80 or 60+30*(body.length-100)/700
                if shot and math.abs(shot.fov-expected)<.5 then
                    o.native={system=o.sys,time=now,indoor=indoor,shot=shot}
                else o.native=nil end
            else o.native=nil end
            if (r and r.frame) or (not shoulder.wanted and not r) then
                return framing(o,body,v,now,cursor,indoor)
            end
            if r and (r.lift~=api.controls.lift or (shoulder.wanted and r.offset~=offset())) then
                if shoulder.wanted and v.collision~="true" and deferEdit(r,cursor) then return end
                exit("framing changed")
                if owned or blocked or cursor or v.collision=="true" then return end
                if shoulder.wanted and r.confirmed and r.indoor==indoor then
                    local shot=r.shot
                    -- A party change can leave the side on a world target
                    -- until the next turn. Use only this pawn's verified Z.
                    if r.horizontal and r.height and r.height.native
                        and math.abs(r.height.native-body.z)<.1 then
                        shot=capture(o,body,v,indoor)
                        if shot then o.height=nil end
                    elseif r.additive then
                        local ok,cfg=pcall(lateralConfig)
                        if ok and cfg then return request(o,now,indoor,nil,false,false,true,cfg) end
                    end
                    if shot then return request(o,now,indoor,{x=shot.x,z=shot.z},false,false,true) end
                end
                if not shoulder.wanted then return framing(o,body,v,now,cursor,indoor) end
                return
            end
            if r then r.deferred=nil end
            if r or shoulder.wanted then return sideView(o,body,v,now,cursor,indoor) end
            return
        end
        if returning then return compare(o,body,v,now,cursor) end
        if not r then
            local keep=prior
            prior=nil
            if keep and (keep.context~=o or keep.system~=o.sys or keep.indoor~=indoor) then
                return status("Off","Wait for the camera to settle","changing view")
            end
            -- Do not mistake a compressed third-person camera for success.
            if v.collision=="true" or near.atEye(v) or not v.back or not v.rise then
                return status("Off","Move into open space and retry","baseline obstructed")
            end
            local shot=keep and keep.shot or capture(o,body,v,indoor,shoulder.wanted)
            if indoor and (not shot or type(v.fov)~="number" or math.abs(v.fov-80)>1) then
                return status("Off","Wait for the indoor view to settle","indoor settling")
            end
            before,after=reading(body,v),nil
            local carry=keep and {remaining=keep.remaining}
            return request(o,now,indoor,shot,false,carry)
        end
        r.now=now
        local reach=r.confirmed and r.leanX and math.sqrt(r.leanX^2+r.leanY^2)
        local front=reach and reach>16
        if r.wideExit then
            if cursor or (r.roomReturn and v.collision=="true") or not near.atEye(v,front,reach) then
                return back("wheel",now)
            end
            return shoulderReturn(o,r,now,indoor,"wheel")
        end
        if r.menuExit and not cursor and near.atEye(v,front,reach) then
            if v.collision=="true" then return exit("collision") end
            return shoulderReturn(o,r,now,indoor,"menu")
        end
        if not r.confirmed then after=reading(body,v) end
        if not near.atEye(v,front,reach) or (cursor and not r.confirmed) then
            if r.confirmed then
                if r.notch then return back("wheel",now) end
                if r.menuExit then return back("menu",now) end
                if r.crossed and now-r.crossed<=.65 then return waitForRoom(r,indoor,now) end
                departure=reading(body,v)
                -- Some blends move the lens before the area flag flips.
                -- Show the model immediately. No retry without a real flip.
                local possibleRoom=not indoor and body.length>=119.9 and body.length<=180.1
                    and type(v.fov)=="number" and math.abs(v.fov-80)<=1
                local possibleStreet=indoor and body.length>=99.9 and body.length<=800.1
                if not cursor and (possibleRoom or possibleStreet or savedDoor(not indoor,body,v,true)) then
                    return waitForRoom(r,not indoor,now,true)
                end
                return exit("left eye view",true)
            end
            if now-r.started>=1.25 then
                departure=after
                return exit("no eye response",true)
            end
            return
        end
        local speed=near.sample(o,cursor,now,v,reach)
        -- Running entries and exits can settle after the initial 1.25 s. Arm only
        -- during that crossing, then allow the final lead change at stop.
        -- Never renew after expiry, or follow a runner indefinitely.
        if r.crossed and api.body.shown() and speed and speed>300
            and not cursor and (now-r.crossed<=1.25 or (r.runUntil and now<=r.runUntil)) then
            r.runUntil=math.min(r.crossed+4,now+.65)
        end
        if speed and speed>3 and near.active() then
            moving=moving+1
            largest=math.max(largest,math.abs(v.back))
        end
        if not near.active() then return exit("visibility failed",true) end
        if not cursor then
            turn(look.view,v.yaw,v.pitch)
            local rot=call(o.pc,"GetControlRotation")
            turn(look.control,field(rot,"Yaw"),field(rot,"Pitch"))
        end
        if r.confirmed and not r.notch and not r.menuExit and
            (not cursor or (api.body.forward() and r.leanX and
                (reach>=29 or ((api.body.shadow() or api.body.casting()) and reach>=17)))) then
            if lean(o,r,v,now,cursor,body.length)=="room" then return waitForRoom(r,indoor,now) end
        end
        if not r.confirmed then
            r.confirmed=true
            confirmed=confirmed+1
            if indoor then roomEyes=roomEyes+1 end
            if r.party then
                party.confirmed=party.confirmed+1
                if r.restorePreview then api.body.toggle(true) end
            elseif r.reentry then
                crossing.resumed,crossing.last=crossing.resumed+1,"resumed"
                if r.restorePreview then api.body.toggle(true) end
            end
            status("On",indoor and "First person   /   Indoors" or "First person   /   Outdoors","eye confirmed")
        end
    end
    local function wheel(direction,now,source,count,regular)
        if direction and count==0 then return end
        local landing=owned and owned.transit and owned.context.saddle
        if direction and landing and landing.native then landing.cancelled=true end
        if direction then
            api.seat.cancelHome()
            wideStats.pulses=wideStats.pulses+1
            if owned and not owned.indoor then owned.context.seatOutdoor,owned.context.beforeRoom=nil,nil end
        end
        if direction and not blocked and (regular or (owned and owned.correction and not owned.stopping)) then
            api.memory.turn(now)
        end
        if regular and direction and not blocked and not returning and not pending and not door
            and (not owned or (owned.side and not owned.stopping)) then
            local level=api.controls.level
            if level~=0 or direction=="out" or api.controls.extended then
                dial=dial or {start=now,delta=0,level=level}
                dial.delta=math.max(-12,math.min(12,dial.delta+(direction=="out" and 1 or -1)*(count or 1)))
            else dial=nil end
            return
        end
        if direction or regular==false then dial=nil end
        if blocked or (owned and (owned.stopping or owned.side)) then return end
        if direction and owned and owned.carried and owned.carried.remaining and not owned.notch then
            -- The game can keep processing wheel events behind the eye view.
            -- Track each observed pulse once, including the exit notch.
            countTravel(owned.carried,(direction=="in" and -1 or 1)*(count or 1))
        end
        if returning then
            if direction then
                if owned then
                    local delta=(direction=="in" and -1 or 1)*(count or 1)
                    local t=returning
                    t.restore,t.path,t.native,t.departure=nil,nil,nil,nil
                    if not t.indoor then trackWheel(t,delta) end
                    -- Clamp each pulse at the requested destination before
                    -- accepting the next one. Excess steps at either limit
                    -- cannot cancel a quick reversal between camera samples.
                    if t.target~=false then
                        local target,wide=api.zoom.advance(t.target or t.shot,t.indoor,delta,api.controls.level)
                        t.target,t.wide=target or false,wide
                        t.pulseTime=target and target.tuned and now or nil
                    end
                else exit("next scroll") end
            end
        elseif owned and owned.notch then
            -- Keep the first-person request for the input frame. Neither
            -- clear player input nor send a synthetic compensating notch.
            local signal=owned.notch
            -- At the native ceiling an outward notch cannot move zoom.
            -- Queue a direct return on the next validated eye sample for
            -- a room shot above 180, even after a seamless round trip.
            local shot=owned.shot
            if owned.confirmed and owned.indoor and (owned.crossed or owned.reentry) and not owned.carried
                and api.controls.extended and direction~="in" and (direction or regular~=false) then
                -- A restarted eye may have captured the game's 180 limit
                -- during the handoff. Keep the saved room distance instead.
                local length=shot and shot.length
                if not length or length<=180.1 then length=api.memory.preferred(true) end
                local lo,hi=api.zoom.bounds(true)
                if length and length>180.1 and length>=lo and length<=hi
                    and (not shot or math.abs(shot.fov-api.zoom.fov(length,true))<.4) then
                    owned.roomReturn,owned.wideExit=length,true
                    return
                end
            end
            -- A carried correction can still have outstanding native travel.
            -- Keep that hold rather than exposing the underlying zoom.
            if owned.confirmed and shot and (owned.carried or
                (shoulder.wanted and not owned.indoor and math.abs(shot.length-800)<.01 and math.abs(shot.fov-90)<.1))
                and (direction or regular~=false) and not (owned.carried and direction=="in") then
                owned.wideExit=true
                return
            end
            back("wheel",now)
            -- One notch may arrive on the axis and button in successive
            -- frames. A new direction or a second full pulse is deliberate.
            if direction=="in" or (direction and signal==source) then endReturn("continued scroll") end
        elseif direction=="out" and wheelExit and (pending or owned or door) then
            if owned and owned.confirmed then owned.notch=source else exit("wheel") end
            return true
        end
    end
    local function flipShoulder()
        shoulder.wanted=not shoulder.wanted
        shoulder.last=shoulder.wanted and "selected" or "centered"
    end
    local function rangeChanged(forceTrim)
        api.memory.restrict()
        if (api.controls.extended and not forceTrim) or blocked then return end
        local function trim(shot,room)
            if not shot then return end
            local lo,hi=api.zoom.bounds(room)
            local n=math.min(hi,math.max(lo,shot.length))
            if n==shot.length then return shot end
            return {length=n,fov=api.zoom.fov(n,room),x=shot.x,y=shot.y,z=shot.z,actor=shot.actor,tuned=true}
        end
        local t=returning
        if t and owned and owned.correction then
            local goal=t.target or t.shot
            local limited=trim(goal,t.indoor)
            if limited~=goal then
                t.target,t.wide,t.restore=limited,false,nil
                t.blend=nil
            end
        elseif owned and not owned.side then
            owned.shot=trim(owned.shot,owned.indoor)
            if owned.shots then
                owned.shots[false]=trim(owned.shots[false],false)
                owned.shots[true]=trim(owned.shots[true],true)
            end
        end
    end
    local function heightUnavailable()
        return api.controls.lift~=0 and not near.active()
            and (liftState=="unavailable" or liftState=="ignored" or liftState=="height unavailable")
    end
    return {
        toggle=toggle,sample=sample,exit=exit,wheel=wheel,
        submit=submit,
        rotationReport=function()
            return ("rotation lag override=cleared %d already off %d missing %d failed %d"):format(
                lag.cleared,lag.off,lag.missing,lag.failed)
        end,
        liftHint=function()
            if near.active() then return "Third person only" end
            if heightUnavailable() then
                return "Height unavailable on this camera"
            end
            return "Click the number to reset"
        end,
        framing=function()
            return api.controls.lift,owned and owned.applied or 0,
                owned and owned.frame and owned.context.mode=="mount" and owned.confirmed and owned.offset or 0,
                owned and owned.scaled,owned and owned.bridge,owned and owned.waited and not owned.leanX,
                owned and owned.transit,owned and owned.deferred,owned and owned.rideArm,
                owned and owned.context.rideBlend and owned.context.rideBlend.direction or 0,
                owned and owned.transit and owned.context.saddle and owned.context.saddle.waited,
                heightUnavailable()
        end,
        framingReport=function()
            local n,applied,ride=api.mode.framing()
            return ("camera height=%d requested=%.6g state=%s mounted side=%d ride=%s shoulder width=%d"):format(
                n,applied,n==0 and "default" or liftState,ride,rideState,api.controls.width)..
                ("\nraised handoff=waits %d retries %d stock landings %d settling %d blends %d"):format(handoff.waited,handoff.retried,handoff.native,handoff.tails or 0,api.blendProofs or 0)
        end,
        handoffs=function()
            return ("handoffs=height %d speed %d eye waits %d early swaps %d mount %d dismount %d settled %d deferred %d"):format(
                handoff.lift,handoff.ride,handoff.eye,handoff.swap,handoff.mount,handoff.dismount,
                handoff.settled,handoff.deferred)..
                ("\nmounted zoom=moving %d clamps %d eased in %d out %d"):format(
                    mountZoom.moving,mountZoom.clamps,mountZoom.inward,mountZoom.outward)..
                ("\ndismount zoom=waits %d direct %d expired %d"):format(
                    dismount.waits,dismount.direct,dismount.expired)
        end,
        trace=function()
            local goal=returning and (returning.target or returning.shot)
            local shot=owned and owned.shot
            return goal and goal.length,shot and shot.length,blends.lost,owned and owned.leanX,owned and owned.leanY,
                   owned and owned.offset or 0,owned and owned.leanZ,returning and returning.native,
                   door and (door.awaitFlag and 1 or 2) or 0
        end,
        testReady=function(allowLift)
            -- Only run the additional +25 case on a proven centered handle.
            -- The temporary ride profile still requires an unmodified start.
            local lift=api.controls.lift
            if lift~=0 and not (allowLift and lift==25 and owned and owned.applied==lift) then return false end
            if pending or blocked or door or dial or shoulder.wanted or api.raised or near.active() then return false end
            if not owned then return not returning end
            if owned.stopping or not owned.confirmed then return false end
            if owned.side then return allowLift and lift==25 and owned.offset==0 and not returning end
            return owned.correction and returning and not returning.blend and not returning.target
        end,
        -- Lab strokes use the actual custom ladder and blend. Do not feed
        -- the input sampler, change the user's sensitivity or arm a save.
        testZoom=function(o,now,room,level,delta,original)
            if not api.mode.testReady(true) or not o.testBody or not o.testView then return end
            local shot=capture(o,o.testBody,o.testView,room,false)
            if not shot or math.abs(shot.fov-api.zoom.fov(shot.length,room))>.5 then return end
            local goal
            if level then goal=api.zoom.advance(shot,room,delta,level)
            else goal={length=original,x=shot.x,y=shot.y,z=shot.z,actor=shot.actor,
                       fov=api.zoom.fov(original,room),tuned=true} end
            if not goal or math.abs(shot.length-goal.length)<.01 then return end
            if owned then exit("zoom") end
            if owned or blocked then return end
            returning={context=o,system=o.sys,indoor=room,started=now,shot=shot,anchor=shot,
                       target=goal,pulseTime=now,remaining=not room and remainingWide(shot.length) or nil}
            request(o,now,room,shot,true)
            if owned and owned.correction then return goal.length end
        end,
        partyIntent=function()
            local r=owned
            if not r or r.stopping or not r.confirmed or r.side or r.correction or r.menuExit
                or r.notch or r.wideExit or blocked or not near.active() then return end
            party.attempts=party.attempts+1
            return {room=r.indoor,preview=api.body.shown(),length=r.shot and r.shot.length,
                    remaining=r.carried and r.carried.remaining}
        end,
        flipShoulder=flipShoulder,rangeChanged=rangeChanged,
        shortcut=function()
            if not (blocked or pending or door) and (not owned or
                (not owned.stopping and (owned.side or owned.correction))) then flipShoulder() end
        end,
        shoulder=function()
            if not shoulder.wanted then
                if shoulder.last~="centered" then return "Off","Shoulder view unavailable" end
                return "Off","On foot and mounted"
            end
            if not owned and (rideState=="ignored" or rideState=="unavailable") then
                return "On","Waiting for riding camera"
            end
            if owned and not owned.stopping and owned.offset~=0 then
                return "On","Switch off to center"
            end
            return "On","Third person on foot and mounted"
        end,
        sideReport=function()
            return ("shoulder=%s offset=%.1f starts=%d released=%d last=%s"):format(
                shoulder.wanted and "On" or "Off",owned and owned.offset or 0,
                shoulder.starts,shoulder.stops,shoulder.last)
        end,
        needsShoulder=function() return shoulder.wanted and not (owned or pending or blocked or returning or door) end,
        canTransfer=function(o)
            if not (owned and owned.context==o and owned.confirmed
                and (owned.side or owned.correction) and owned.offset==offset()
                and not (owned.stopping or blocked or pending or door or near.active())) then return end
            local arm
            if api.controls.extended then
                if o.mode=="foot" and owned.correction and owned.indoor==false and returning
                    and not returning.target and not returning.blend and owned.shot then
                    arm=owned.shot.length
                    if arm==api.memory.preferred(false) then owned.rideProof=rideProof(owned,arm,true) end
                elseif o.mode=="mount" and owned.frame and owned.rideArm==api.memory.preferred(false) then
                    arm=owned.rideArm
                    -- Stop can reset the arm before the scaled target. Read
                    -- the outgoing values together while we own the handle.
                    if arm and owned.offset==0 and type(owned.applied)=="number" and owned.applied~=0
                        and not o.boost and o.collision~="true" then
                        local fov=call(o.manager,"GetFOVAngle")
                        local b=field(field(o.sys,"CoreModule"),"OriginCameraBoneInfo")
                        local s=field(b,"SocketOffset")
                        local a={x=field(s,"X"),z=field(s,"Z"),length=field(b,"SpringArmLength")}
                        local t=field(b,"TargetOffset")
                        local z=field(t,"Z")
                        if type(fov)=="number" and type(z)=="number" and type(a.x)=="number"
                            and type(a.z)=="number" and type(a.length)=="number"
                            and movingArm(a,fov,arm) and type(field(s,"Y"))=="number" and matches(s,0,0)
                            and field(t,"X")==0 and field(t,"Y")==0
                            and math.abs(z-owned.applied*(1-(fov-90)/30))<.1 then
                            owned.groundScale=z/owned.applied
                        end
                    end
                end
            end
            if not arm or arm<=800 or arm>1000 then arm=nil end
            -- A raised stock view can collapse while the outgoing ride
            -- hands back to exploration. Only bridge a witnessed wide stop.
            local native=not api.controls.extended and api.controls.lift~=0 and o.mode=="mount"
                and owned.frame and not o.boost and o.collision~="true" and o.fov and o.fov<=105
                and o.length and math.abs(o.length-800)<.5
            if native then arm=800 end
            if shoulder.wanted or arm or api.controls.lift~=0 then return {ride=true,arm=arm,native=native} end
        end,
        targetActive=function(o)
            return owned and (owned.horizontal or owned.transit) and owned.context==o and not owned.stopping
        end,
        beginSwitch=function(o,now,source)
            lastHeight={count=lastHeight.count+1,start=now,stage="pending",source=source}
            o.height=lastHeight
            if source~="eye" then return end
            lastSwitch={count=lastSwitch.count+1,start=now,path="waiting",centered=0}
            o.switch=lastSwitch
        end,
        doorReport=function()
            return ("shoulder doors=kept %d converted %d fallback %d"):format(
                doors.kept,doors.converted,doors.fallback)
        end,
        heightReport=function()
            local h=lastHeight
            local function num(v) return v and ("%.2f"):format(v) or "-" end
            return ("shoulder height=%d from=%s path=%s initial=%s native=%s before=%s after=%s"):format(
                h.count,h.source or "-",h.stage,num(h.initial),num(h.native),num(h.before),num(h.after))
        end,
        switchReport=function()
            local s=lastSwitch
            local function seconds(n) return n and ("%.3f"):format(n) or "-" end
            return ("eye switch=%d path=%s request=%s socket=%s view=%s centered=%d arm/z=%s"):format(
                s.count,s.path,seconds(s.request),seconds(s.socket),seconds(s.view),s.centered,s.pose or "-")
        end,
        sideReturns=function()
            return ("shoulder return=wide wheel %d held %d fresh %d delay %s"):format(
                sideStats.wheel,sideStats.held,sideStats.fresh,sideStats.delay)
        end,
        blends=function()
            return ("camera blends=zoom %d shoulder %d updates %d manual restores %d speed carried %d delayed FOV %d lost %d native doors %d direct returns %d paced doors %d"):format(
                blends.wheel,blends.shoulder,blends.frames,blends.manual,carriedSpeed,blends.lag,blends.lost,nativeDoors,menuReturns,api.pacedDoors or 0)
                ..(" equal zoom %d early arms %d partial arms %d last speed %.1f"):format(
                    threshold.equal,threshold.early,threshold.partial,threshold.speed)
        end,
        continuity=function()
            return ("wide return=confirmed %d released %d pivot %s native %s shoulder kept %d repairs %d"):format(
                wideStats.confirmed,wideStats.released,wideStats.pose,wideStats.native,sideStats.kept,sideStats.repaired)
        end,
        sync=function()
            local t=returning
            return ("wide sync=remaining %s waits %d extra %d last %s quiet %.2f minimum %s resumes %d carried %s"):format(
                t and t.remaining or "-",sync.waits,sync.extra,sync.kind,sync.held,sync.low,
                sync.resumes,sync.lastRemaining)
        end,
        handoff=function()
            return ("doorway=kept %d retries %d resumed %d last %s late repairs=%d"):format(
                crossing.kept,crossing.restarts,crossing.resumed,crossing.last,api.lateRepairs or 0)
        end,
        scroll=function() return wheelExit end,
        flipScroll=function() wheelExit=not wheelExit end,
        status=function() return state,detail end,
        tuning=function()
            return ("zoom tuning=close %d custom %d shoulder returns %d"):format(
                tuning.close,tuning.custom,tuning.shoulder)
        end,
        pending=function()
            return pending~=nil or dial~=nil or (owned and (owned.menuExit or owned.wideExit
                or (owned.confirmed and returning and returning.target and not returning.blend)))
        end,
        wheelFallback=function()
            -- A shoulder-only request leaves zoom entirely with the game.
            -- Don't carry a native tick into an eye request or a release.
            if not (blocked or pending or returning or door) and
                (not owned or (owned.side and not owned.stopping)) then return "regular" end
            if owned and not owned.stopping and not owned.side and not owned.notch then
                if owned.correction then return "both" end
                if wheelExit then return "out" end
            elseif door and wheelExit then return "out" end
        end,
        busy=function() return pending~=nil or door~=nil or returning~=nil or (owned~=nil and not owned.stopping) end,
        -- Only a confirmed, settled third-person exploration request
        -- can stay registered while the game uses a different lens.
        holdable=function(o)
            local r,t=owned,returning
            return r and r.confirmed and r.context==o and r.system==o.sys
                and r.offset==offset() and r.applied==api.controls.lift
                and not (blocked or pending or door or dial or near.active() or r.stopping or r.bridge or r.transit)
                and ((r.correction and t and not (t.blend or t.target~=nil or t.landing or t.miss))
                    or (r.side and not t and not r.horizontal and not r.missed))
                and call(o.sys,"IsIndoorCameraActive")==r.indoor
        end,
        rejoin=function(now)
            if returning then returning.rejoin=now+.48 end
        end,
        seatAvailable=function() return not (blocked or owned or pending or door or returning or near.active()) end,
        -- Use the same round-tripped socket construction as riding. Camera
        -- structs can default to an enabled target override on a live build.
        seatConfig=function(v)
            local y,z=v.y+v.side,v.z+v.height
            local cfg=config(true,{x=v.x,z=z},true,y)
            if not cfg then return nil,"Seat socket unavailable" end
            local b=cfg.BoneOverrideConfig
            if type(field(b,"bTargetOffsetOverride"))=="boolean" then b.bTargetOffsetOverride=false end
            b.bSpringArmLengthOverride=true
            b.SpringArmLength=v.distance
            cfg.BoneOverrideConfig=b
            b=cfg.BoneOverrideConfig
            if field(b,"bTargetOffsetOverride") or b.bActorOffsetOverride~=false
                or b.bCameraFOVOverride~=false or cfg.bZoomResetEnabled~=false
                or field(b,"bYawLimitOverride") or field(b,"bPitchLimitOverride") then
                return nil,"Seat preset conflict"
            end
            if b.bSpringArmLengthOverride~=true or math.abs(b.SpringArmLength-v.distance)>.001
                or b.bSocketOffsetOverride~=true or not matches(b.SocketOffset,v.x,y)
                or math.abs(b.SocketOffset.Z-z)>.001 then return nil,"Seat readback failed" end
            return cfg
        end,
        seatFault=function() lock("seat release unconfirmed") end,
        -- Check the first few frames of the transition without waiting for
        -- the regular survey poll. Return to the stable eye rate immediately.
        interval=function(now)
            if owned and owned.frame and owned.context.rideBlend and owned.context.collision~="true" then return .004 end
            if returning and not owned then return .015 end
            if owned and owned.leanUntil and now<owned.leanUntil then return .004 end
            if owned and owned.confirmed and api.body.forward() then return .012 end
            if owned and returning and (returning.blend or returning.target~=nil) then
                -- A 4 ms gate skips every other short tick around 240 Hz.
                -- Sample once per navigation tick only during wheel motion.
                return returning.blend and returning.blend.strokes and 0 or .006
            end
            if owned and (not owned.confirmed or owned.context.switch) and now-owned.started<.15 then return 0 end
            -- Sample a running threshold before a complete native step.
            -- Leave stationary views and special cameras at the usual rate.
            if owned and returning and owned.correction and owned.confirmed and owned.context.mode=="foot"
                and onFoot(owned.context,now)>300 then return .012 end
            return .04
        end,
        zoom=function()
            local function num(v) return v and ("%.3f"):format(v) or "-" end
            return ("zoom return=%s saved=%s measured=%s drift=%s fixes=%d released=%d steps=%d"):format(
                zoom.state,num(zoom.saved),num(zoom.current),num(zoom.drift),zoom.fixes,zoom.released,zoom.steps)
        end,
        placement=function()
            return ("eye placement=%s height %.2f forward %.1f updates %d stops %d support %s max shift %.2f basis %s party %d/%d"):format(
                eyeSource,eyeHeight,owned and owned.leanX and math.sqrt(owned.leanX^2+owned.leanY^2) or 0,
                nudges,retired,owned and owned.noLean and "unavailable" or owned and owned.leanX and "target" or "idle",maxShift,basis,
                party.confirmed,party.attempts)
        end,
        area=function()
            return ("eye area=%s indoor requests=%d confirmed=%d"):format(area,roomStarts,roomEyes)
        end,
        response=function()
            return ("eye response=before %s after %s"):format(before or "-",after or "-")
        end,
        travel=function()
            return ("eye travel=moving samples %d max depth %.1f last loss %s"):format(moving,largest,departure)
        end,
        look=function()
            return "eye look=limits "..look.limits.." view "..rotation(look.view).." control "..rotation(look.control)
        end,
        retry=function()
            if owned and owned.stopping and not blocked then release() end
            near.retry()
        end,
        report=function()
            return ("override=%s attempts=%d handles=%d confirmed=%d released=%d failures=%d last=%s"):format(
                state,attempts,accepted,confirmed,stopped,failures,last)
        end
    }
end
