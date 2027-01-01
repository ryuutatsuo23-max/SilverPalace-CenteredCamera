-- Single-session experiment. Only a MainBody/CharacterMesh already hidden
-- by CameraNear can participate. Never inspect assets or touch other actors.
return function(api)
    local call,field=api.call,api.field
    local wanted,showing=false,false
    local held,problem,face,safe,reason,deadline
    local guards,resumes,lastGuard=0,0,"none"
    local starts,restores,refusals=0,0,0
    local skipped,skippedTotal=0,0
    local poses,movingPoses=0,0
    local headPath="none"
    local last="idle"
    local function valid(obj) return call(obj,"IsValid")==true end
    local function owned(mesh,pawn)
        return valid(pawn) and valid(mesh) and call(mesh,"GetOwner")==pawn
    end
    local function selectMain(changed,pawn,entry)
        local found
        skipped=0
        if entry then entry.skipped=0 end
        for mesh,who in pairs(changed) do
            if who~=pawn then return nil,"owner changed" end
            if not owned(mesh,pawn) then
                -- A temporary effect can disappear while the menu is open.
                -- Only skip parts excluded at entry. Never read a stale
                -- label or remove the ownership checks in the restore path.
                if not entry or not entry.excluded[mesh] then return nil,"owner changed" end
                skipped=skipped+1
            else
                local body,name=api.bodyPart(api.meshLabel(mesh))
                if body then
                    local stem=name:gsub("_",""):gsub("%d+$","")
                    if stem=="charactermesh" or stem=="mainbody" or stem=="mainbodymesh" then
                        if found then return nil,"multiple main meshes" end
                        found=mesh
                    end
                end
            end
        end
        if not found then return nil,"no main mesh" end
        if skipped>0 then
            if found~=entry.main then return nil,"main changed" end
            entry.skipped=skipped
        end
        local main=field(pawn,"Mesh")
        if main and main~=found then return nil,"primary mesh mismatch" end
        if field(found,"bHiddenInGame")~=true or field(found,"bOwnerNoSee")~=false then
            return nil,"visibility changed"
        end
        return found
    end
    local function key(name)
        if type(name)~="string" or #name>48 then return "" end
        return name:lower():gsub("[ _%-]","")
    end
    local function skeleton(mesh)
        local op=field(field(UE,"EPhysBodyOp"),"PBO_None")
        if op==nil or not field(mesh,"HideBoneByName") or not field(mesh,"UnHideBoneByName")
            or not field(mesh,"IsBoneHiddenByName") then return nil,"bone API unavailable" end
        local n=call(mesh,"GetNumBones")
        if type(n)~="number" or n%1~=0 or n<3 or n>4096 then return nil,"skeleton unavailable" end
        -- A few exact joint names, validated against the returned hierarchy.
        -- Never scan arbitrary bones or infer a head from component order.
        for _,id in ipairs({"head","head_M","Bip001 Head","Bip01 Head","Bip001_Head","b_head","j_head"}) do
            local idx=call(mesh,"GetBoneIndex",id)
            if type(idx)=="number" and idx%1==0 and idx>0 and idx<n then
                local name=call(mesh,"GetBoneName",idx)
                local parent=call(mesh,"GetParentBone",id)
                local neck=key(parent):gsub("%d+$","")
                if key(name)~=key(id) or not (neck=="neck" or neck=="neckm" or neck=="bip001neck"
                    or neck=="bip01neck" or neck=="bneck" or neck=="jneck") then
                    return nil,"unverified head joint"
                end
                local p=call(mesh,"GetBoneIndex",parent)
                if type(p)~="number" or p<=0 or p>=idx or p%1~=0
                    or call(mesh,"IsBoneHiddenByName",name)~=false
                    or call(mesh,"IsBoneHiddenByName",parent)~=false then return nil,"head or neck unavailable" end
                return {mesh=mesh,name=name,neck=parent,idx=idx,neckIdx=p,n=n,op=op}
            end
        end
        return nil,"head not found"
    end
    -- Sample only the current pawn's primary mesh before hiding anything.
    -- Keep just the vertical distance for this view, never the pose, rotation
    -- or a bone reference. Reject displaced or implausible readings.
    local function eyeHeight(pawn)
        local mesh=field(pawn,"Mesh") or call(pawn,"GetMesh")
        if owned(mesh,pawn) and field(mesh,"GetSocketLocation") and field(mesh,"bHiddenInGame")==false then
            local rig=skeleton(mesh)
            local base=rig and call(pawn,"K2_GetActorLocation")
            local function height(name)
                local pos=call(mesh,"GetSocketLocation",name)
                local function delta(axis)
                    local a,b=field(pos,axis),field(base,axis)
                    if type(a)=="number" and type(b)=="number" then return a-b end
                end
                local x,y,z=delta("X"),delta("Y"),delta("Z")
                if x and y and z and x*x+y*y<=24*24 and z>=34 and z<=84 then return z end
            end
            if base then
                local head=height(rig.name)
                if head then
                    for _,pair in ipairs({{"eye_l","eye_r"},{"Eye_L","Eye_R"},{"LeftEye","RightEye"}}) do
                        local a,b=call(mesh,"GetBoneIndex",pair[1]),call(mesh,"GetBoneIndex",pair[2])
                        if type(a)=="number" and type(b)=="number" and a~=b and a>rig.idx and b>rig.idx
                            and a<rig.n and b<rig.n and a%1==0 and b%1==0 then
                            local l,r=height(pair[1]),height(pair[2])
                            if l and r and math.abs(l-r)<4 and (l+r)/2>=40
                                and math.abs((l+r)/2-head)<=14 then
                                return math.floor((l+r)*2+.5)/4,"eyes"
                            end
                        end
                    end
                    -- Keep the well-framed short rig. Taller rigs need
                    -- a little more clearance above the head joint.
                    local lift=math.min(3,math.max(0,(head-54)*.35))
                    if head<=78 then return math.min(84,math.floor((head+6+lift)*4+.5)/4),"head estimate" end
                end
            end
        end
        local z=field(pawn,"BaseEyeHeight")
        if type(z)=="number" and z>=40 and z<=84 then return z,"pawn" end
        return 60,"default"
    end
    local function sameRig(r)
        return owned(r.mesh,r.pawn) and call(r.mesh,"GetNumBones")==r.n
            and call(r.mesh,"GetBoneIndex",r.name)==r.idx
    end
    -- A separately hidden skeletal head can keep casting its own shadow.
    -- A hair, eye or face attachment alone is not evidence of a full head.
    -- Never turn on a disabled caster or add a component to the local pawn.
    local function separateHead(entry,pawn)
        if not entry then return end
        local found
        for mesh in pairs(entry.excluded) do
            if owned(mesh,pawn) and field(mesh,"bHiddenInGame")==true
                and field(mesh,"CastShadow")==true and field(mesh,"bCastHiddenShadow")==true then
                local name=key(api.meshLabel(mesh)):gsub("%d+$","")
                if name=="head" or name=="headmesh" or name=="characterhead" or name=="mainhead" then
                    local rig=skeleton(mesh)
                    if not rig or found then return end
                    rig.pawn=pawn
                    found=rig
                end
            end
        end
        return found
    end
    local function restoreHead()
        showing=false
        if not held then return true end
        local r=held
        if not owned(r.mesh,r.pawn) then
            held=nil
            last="owner gone"
            return true
        end
        if not sameRig(r) then
            -- Do not issue a bone write on a replacement skeleton.
            last="rig changed"
            return false
        end
        if r.separate then
            restores=restores+1
            held=nil
            return true
        end
        if call(r.mesh,"IsBoneHiddenByName",r.name)==true then
            call(r.mesh,"UnHideBoneByName",r.name)
        end
        if call(r.mesh,"IsBoneHiddenByName",r.name)~=false then
            last="head restore pending"
            return false
        end
        if r.hidden then restores=restores+1 end
        held=nil
        return true
    end
    local function fallback(why)
        face,safe,deadline,reason=false,false,nil,nil
        wanted,problem,last=false,true,why
        refusals=refusals+1
        if not held then return true end
        local m=held.mesh
        if not owned(m,held.pawn) then return false end
        if field(m,"bHiddenInGame")==false then call(m,"SetHiddenInGame",true,false) end
        if field(m,"bHiddenInGame")~=true then return false end
        return restoreHead()
    end
    local function start(changed,pawn,entry)
        local m,why=selectMain(changed,pawn,entry)
        if not m then return fallback(why) end
        local r,reason=skeleton(m)
        if not r then return fallback(reason) end
        if not owned(m,pawn) then return fallback("owner changed") end
        r.pawn=pawn
        held=r
        -- Remember ownership before the call. A rejected or unreadable
        -- hide must never be followed by revealing the component.
        r.separate=separateHead(entry,pawn)
        -- Shrinking a head joint also shrinks its shadow. On a combined
        -- casting mesh, let the lens clear the real head before restoring
        -- geometry. Separate heads keep their original hidden-shadow path.
        r.shadow=not r.separate and field(m,"CastShadow")==true and field(m,"bCastHiddenShadow")==true
        if r.shadow then
            -- The eye already hid this mesh with hidden shadows enabled.
            -- Leave the entire caster intact while the lens moves forward.
            -- Never expose the face to an unconfirmed lens.
            r.waiting=true
            headPath="waiting"
            showing,starts,last=true,starts+1,"positioning"
            skippedTotal=skippedTotal+skipped
            return true
        elseif r.separate then
            headPath="separate"
        else
            call(m,"HideBoneByName",r.name,r.op)
            if call(m,"IsBoneHiddenByName",r.name)~=true then return fallback("head hide rejected") end
            r.hidden=true
            headPath="bone"
        end
        call(m,"SetHiddenInGame",false,false)
        if field(m,"bHiddenInGame")~=false then return fallback("body reveal rejected") end
        showing,starts,last=true,starts+1,"shown"
        skippedTotal=skippedTotal+skipped
        return true
    end
    -- Read only relative distances on the verified rig. A hidden head joint
    -- can be scaled to zero, so the neck drives the initial approach.
    local function joint(r,name,base,deep)
        local p=call(r.mesh,"GetSocketLocation",name)
        local function diff(axis)
            local x,y=field(p,axis),field(base,axis)
            if type(x)=="number" and type(y)=="number" and math.abs(x-y)<140 then return x-y end
        end
        local x,y,z=diff("X"),diff("Y"),diff("Z")
        local radius=deep and 140 or 100
        if x and y and z and x*x+y*y<radius*radius and z>(deep and -100 or -40) and z<110 then return x,y,z end
    end
    local function observePose(r,speed,x,y,z)
        if not r.rest and x*x+y*y<16*16 and z>20 and (speed or 0)<180 then r.rest=z end
        local drop=r.rest and r.rest-z or 0
        if x*x+y*y>20*20 or drop>14 then
            if not r.excursion then
                poses=poses+1
                if speed and speed>3 then movingPoses=movingPoses+1 end
            end
            r.excursion=true
        elseif x*x+y*y<15*15 and drop<9 then r.excursion=nil end
    end
    -- Keep normal breathing and footfalls out of the camera. Follow only
    -- sustained height changes, without importing head pitch, roll or yaw.
    local function heightBias(r,now,z)
        local dz=z and r.rest and z-r.rest or 0
        local target=math.min(4,math.floor(math.max(0,math.abs(dz)-5)*.4+.5))
        if dz<0 then target=-target end
        if target~=r.pendingZ then r.pendingZ,r.sinceZ=target,now end
        if now-r.sinceZ>=.16 then r.lift=target end
    end
    -- Grow the lead before the peak of a stride. Hold the high point briefly
    -- so alternating footfalls cannot pump the lens back and forth.
    local function follow(r,v,now,speed,cursor,radius)
        safe=false
        local base=call(r.pawn,"K2_GetActorLocation")
        local x,y,z
        if call(r.mesh,"GetBoneIndex",r.neck)==r.neckIdx then x,y,z=joint(r,r.neck,base) end
        local yaw=field(call(r.pawn,"K2_GetActorRotation"),"Yaw")
        -- Show body looks out along the view. Face view independently
        -- anchors the lens to the pawn so a reverse look can see the face.
        local shadow=r.shadow and not face
        if shadow then yaw=v.yaw end
        r.facing=type(yaw)=="number" and math.abs(yaw)<=3600 and yaw or nil
        local a=r.facing and math.rad(r.facing)
        local c,s=a and math.cos(a),a and math.sin(a)
        local neck=x and a and x*c+y*s or nil
        r.speed,r.neckAhead,r.headAhead,r.clearance=speed,neck,nil,nil
        if not cursor then
            if x then observePose(r,speed,x,y,z) end
            heightBias(r,now,z)
        end
        -- An acrobatic idle can dip below the standing pose range. Read
        -- horizontal clearance separately. Never feed an inverted pose to
        -- the standing eye-height calibration or accept it on initial entry.
        local deep=shadow and (r.full or r.guarded)
        if deep and not neck and a and call(r.mesh,"GetBoneIndex",r.neck)==r.neckIdx then
            local nx,ny=joint(r,r.neck,base,true)
            if nx then neck=nx*c+ny*s;r.neckAhead=neck end
        end
        if (r.full or r.waiting) and neck then
            local hx,hy=joint(r,r.name,base,deep)
            if hx then r.headAhead=hx*c+hy*s end
        end
        -- An existing Face view may continue on the same verified rig while
        -- the cursor is up. Never start a new preview from the background.
        local tracking=(face or shadow) and (r.full or r.guarded)
        if not cursor or tracking then
            local moving=(speed or 0)>220
            -- When looking at the outfit, trim the spare space after the
            -- head is visible. The measured clearance test below still wins.
            local down=r.full and not moving and type(v.pitch)=="number"
                and math.max(0,math.min(1,(-v.pitch-28)/50)) or 0
            down=down*down*(3-2*down)
            local desired=math.max(moving and 56 or 44-14*down,(neck or 0)+38-6*down,(r.headAhead or 0)+32-3*down,
                (neck or 0)+(r.margin or 0)+30)
            -- The recorded bow advanced 38 units at the neck and more at
            -- the head. Anticipate only a continuing forward lean. A sudden
            -- discontinuity or an unverified joint still goes through Guard.
            if shadow then
                desired=math.max(moving and 38 or 30,(neck or 0)+(r.full and 31 or 38),
                    (r.headAhead or 0)+29,(neck or 0)+(r.margin or 0)+30)
            end
            if r.waiting and r.headAhead then desired=math.max(desired,r.headAhead+38) end
            local dt=now-(r.neckTime or now)
            local approach=neck and r.lastNeck and dt>0 and dt<=.18 and (neck-r.lastNeck)/dt or 0
            local closing=r.headAhead and r.lastHead and dt>0 and dt<=.18 and (r.headAhead-r.lastHead)/dt or 0
            r.lastHead=r.headAhead
            r.neckTime,r.lastNeck=now,neck
            local bow=r.full and not moving and neck and r.headAhead
            -- Slot 4 swung from -25 to +7 between three cursor samples.
            -- Anticipate a rapid return even before the neck passes zero.
            if shadow and bow and closing>30 and approach>20 and r.headAhead>-16 then
                desired=math.max(desired,r.headAhead+34+math.min(18,closing*.105))
            end
            if shadow and r.waiting and r.guarded and not r.headAhead then
                desired=math.max(desired,r.reach or 44)
            end
            if bow and neck>3 and approach>20 then
                desired=math.max(desired,neck+40+math.min(14,approach*.18))
            end
            desired=math.min(bow and 76 or 62,2*math.ceil(desired/2))
            if not r.reach or desired>=r.reach or now>=r.holdUntil then
                r.reach,r.holdUntil=desired,now+.35
            end
            local extra=math.min(12,math.max(moving and 6 or 0,math.floor((neck or 0)-9)))
            if not r.extra or extra>=r.extra or now>=r.extraUntil then
                r.extra,r.extraUntil=extra,now+.35
            end
        end
        -- Only approach an already visible, measured caster. Trim the
        -- neutral lead, never the head itself. An excursion, missing joint,
        -- sprint or collision immediately asks the orbit to back out.
        -- Keep the entry/guarded reveal and the separate Face view unchanged.
        r.inset=0
        if shadow and r.full and x and x*x+y*y<16*16 and neck and r.headAhead
            and math.abs(r.headAhead)<14 and r.rest and not r.excursion
            and math.abs(z-r.rest)<10 and v.collision~="true" and type(v.pitch)=="number"
            and r.reach and r.reach<=38 and (speed or 0)<220 then
            local u=math.max(0,math.min(1,(-v.pitch-44)/36))
            local spare=r.reach-math.max(18,neck+17,r.headAhead+17)
            local slow=math.min(1,(220-(speed or 0))/120)
            r.inset=math.max(0,math.min(spare,14*u*u*(3-2*u)*slow))
        end
        -- Use the last requested radius, not the measured distance, to
        -- set the floor. A wall or a lunging head cannot lower its own
        -- clearance check. Keep the smaller floor through the eased return.
        local floor=24
        if shadow and r.full and r.closeBase and radius and radius>=17 then
            floor=math.max(14,math.min(24,24+radius-r.closeBase))
        end
        if r.inset>0 then r.closeBase=r.reach
        elseif floor>=24 or (radius and radius>=28) then r.closeBase=nil end
        r.gate="off"
        if not (face or shadow) then return end
        deadline=deadline or now+1.6
        local jointAhead=(r.full or r.waiting) and r.headAhead or neck
        if not neck or ((r.full or r.waiting) and not r.headAhead) then r.gate="pose"
        elseif v.collision=="true" then r.gate="wall"
        elseif not v.back or not v.lateral or not v.yaw then r.gate="view"
        else
            local b=math.rad(v.yaw)
            local ex=-v.back*math.cos(b)+v.lateral*math.sin(b)
            local ey=-v.back*math.sin(b)-v.lateral*math.cos(b)
            r.clearance=ex*c+ey*s-jointAhead
            if not (ex*ex+ey*ey<=78*78) then r.gate="range"
            elseif not (r.clearance>=(r.full and floor or math.max(34,26+(r.margin or 0)))) then r.gate="close"
            else r.gate="clear" end
        end
        -- Slot 4's roll can take both joints out of range for ~0.45 s.
        -- Only bridge a retreat measured on this same visible, idle rig.
        -- Never invent joint samples, extend the timer on a gap, or bypass
        -- a measured approach, a wall, a turn or a missing camera.
        local still=shadow and r.full and ((speed and speed<3) or (not speed and cursor))
            and v.collision~="true" and v.back and v.lateral and a and type(v.pitch)=="number" and v.pitch<-28
        if still and r.gate=="clear" and neck < -52 and r.headAhead < -52 and r.clearance>75 then
            r.rearTime,r.rearYaw,r.rearPitch=now,v.yaw,v.pitch
        elseif still and r.gate=="pose" and r.rearTime and now-r.rearTime<=.62
            and math.abs((v.yaw-r.rearYaw+180)%360-180)<5 and math.abs(v.pitch-r.rearPitch)<5
            and (not neck or neck < -40) and -v.back>=24 and math.abs(v.lateral)<6
            and v.back*v.back+v.lateral*v.lateral<=78*78 then
            r.gate,safe,deadline="rear",true,nil
            return
        else r.rearTime=nil end
        if r.gate=="clear" then
            r.clearSince=r.clearSince or now
            safe=r.full or ((not cursor or r.guarded) and now-r.clearSince>=.10 and now>=(r.retry or 0))
            if safe then
                if r.guarded then resumes=resumes+1 end
                r.guarded,r.margin,reason,deadline=nil,nil,nil,nil
                return
            end
        else
            r.clearSince=nil
            if r.full then
                guards,lastGuard=guards+1,r.gate
                r.guarded,reason=true,"Head protected. Auto retry"
                -- A discontinuous pose must not use a predicted outward
                -- step to reveal a head whose position we can no longer read.
                r.reach=math.min(62,r.reach or 44)
                -- A bowed head can lead the neck considerably. Keep that
                -- separation while hidden so the same pose cannot flicker.
                r.margin=r.headAhead and r.headAhead-neck or nil
                r.retry=now+.35
            end
        end
        -- Give back the outfit after a prolonged gap. A previously verified
        -- caster can still recover on a later clear neck measurement. Never
        -- start tracking a rig that failed the original entry checks.
        if (not r.guarded or r.waiting) and now>deadline then
            if shadow and r.guarded then r.resumeBody=true
            elseif shadow then r.shadow=false end
            face,reason,deadline=false,"No clearance. Regular body view",nil
        end
    end
    local function reveal(changed,r,on)
        local m=r.mesh
        -- During a brief unverified idle, keep the full caster (including
        -- hair) in the shadow pass instead of scaling its head bone to zero.
        local protect=not on and wanted and r.full and r.guarded and r.shadow and not face
            and field(m,"CastShadow")==true and field(m,"bCastHiddenShadow")==true
        if r.waiting and on then
            if call(m,"IsBoneHiddenByName",r.name)~=false then return false end
            call(m,"SetHiddenInGame",false,false)
            if field(m,"bHiddenInGame")~=false then return false end
        elseif protect then
            call(m,"SetHiddenInGame",true,false)
            if field(m,"bHiddenInGame")~=true then return false end
        elseif not r.separate then
            if on then call(m,"UnHideBoneByName",r.name)
            else
                call(m,"SetHiddenInGame",true,false)
                if field(m,"bHiddenInGame")~=true then return false end
                call(m,"HideBoneByName",r.name,r.op)
            end
            if call(m,"IsBoneHiddenByName",r.name)~=(not on) then return false end
            if not on then
                call(m,"SetHiddenInGame",false,false)
                if field(m,"bHiddenInGame")~=false then return false end
            end
            r.hidden=not on
        end
        for mesh,who in pairs(changed) do
            if mesh~=m and who==r.pawn and owned(mesh,who) then
                call(mesh,"SetHiddenInGame",not on,false)
                if field(mesh,"bHiddenInGame")~=(not on) then return false end
            end
        end
        r.waiting=protect
        r.full=on
        headPath=on and "full" or protect and "casting" or r.separate and "separate" or "bone"
        return true
    end
    local function sample(changed,pawn,cursor,entry,now,speed,v,radius)
        if showing then
            local m=held.mesh
            if changed[m]~=pawn or held.pawn~=pawn or not sameRig(held) then
                return fallback("owner or rig changed")
            end
            if wanted then follow(held,v,now,speed,cursor,radius) end
            if held.waiting and wanted then
                if field(m,"bHiddenInGame")~=true then return fallback("visibility changed") end
                if not safe and (face or held.shadow) and not held.resumeBody then return true end
                held.resumeBody=nil
                -- If pose data is unavailable, retain the previous guarded
                -- body-only fallback. Never guess the face is out of frame.
                if not reveal(changed,held,safe) then return false end
                last="shown"
            end
            if held.full and (not wanted or not (face or held.shadow) or not safe) then
                if not reveal(changed,held,false) then return false end
                if held.waiting then return true end
            elseif wanted and (face or held.shadow) and safe and not held.full then
                if not reveal(changed,held,true) then return false end
            end
            if not wanted then
                face,deadline=false,nil
                -- Hide the component before returning the head at eye level.
                call(m,"SetHiddenInGame",true,false)
                if field(m,"bHiddenInGame")~=true then return false end
                last="menu off"
                return restoreHead()
            end
            local head=held.separate
            if head and (not sameRig(head) or changed[head.mesh]~=pawn
                or field(head.mesh,"bHiddenInGame")~=(not held.full) or field(head.mesh,"bCastHiddenShadow")~=true) then
                return fallback("head component changed")
            end
            if field(m,"bHiddenInGame")~=false or call(m,"IsBoneHiddenByName",held.name)~=(head==nil and not held.full) then
                return fallback("visibility changed")
            end
        elseif wanted and not cursor then
            return start(changed,pawn,entry)
        end
        return true
    end
    local function finish()
        face,safe,deadline,reason=false,false,nil,nil
        wanted,problem=false,nil
        if showing then last="view ended" end
        return restoreHead()
    end
    local function status(active)
        if held and not showing then return "Check","Check head after zooming out" end
        if not active then return "Off","Turn on First person first" end
        if problem then return "Off","Show body unavailable on this rig" end
        if showing then return "On","Switch off if the view clips" end
        if wanted then return "Pending","Release Alt to show body" end
        return "Off","Show your body in first person"
    end
    return {
        toggle=function(active)
            if active then wanted,problem=not wanted,nil end
        end,
        status=status,sample=sample,finish=finish,eyeHeight=eyeHeight,
        forward=function()return showing and (face or held.shadow) end,
        shadow=function()return showing and held.shadow and not face and held.full or false end,
        casting=function()return showing and held.waiting and held.guarded and held.shadow or false end,
        offsets=function()
            if not showing then return 44,0,0 end
            return (held.reach or 44)-(held.inset or 0),held.extra or 0,held.lift or 0,held.facing
        end,
        trace=function()
            if not showing then return end
            return held.speed,held.neckAhead,held.headAhead,held.clearance,held.gate,face and 1 or 0,
                   (face or held.shadow) and held.reach and held.reach-(held.inset or 0) or nil,held.inset
        end,
        tracking=function()
            local path=not showing and "inactive" or face and "face" or held.separate and "separate"
                or held.shadow and (held.full and "intact" or "waiting") or "bone"
            return ("face tracking=%s guards=%d resumes=%d last=%s shadow path=%s"):format(
                showing and held.gate or "off",guards,resumes,lastGuard,path)
        end,
        full=function()return held and held.full end,
        faceToggle=function()
            if showing and wanted then
                face,safe,deadline,reason=not face,false,nil,nil
                held.reach,held.lastNeck,held.lastHead,held.rearTime=nil,nil,nil,nil
                held.inset,held.closeBase=0,nil
                held.clearSince,held.retry,held.guarded,held.margin=nil,nil,nil,nil
            end
        end,
        faceLabel=function()return face and held and held.full and "On" or face and (held.guarded and "Guard" or "Moving") or "Off" end,
        faceHint=function()
            if not showing then return "Enable First person and Show body" end
            return reason or (face and "Turn back to see the face" or "Move ahead of the face. May clip")
        end,
        pendingRestore=function()return held~=nil end,
        shown=function()return showing end,
        visible=function()return showing and not held.waiting end,
        report=function()
            return ("show body=%s starts=%d restored=%d refusals=%d last=%s skipped=%d total=%d poses=%d moving poses=%d body visible=%s head=%s"):format(
                showing and "On" or held and "Check" or wanted and "Pending" or "Off",
                starts,restores,refusals,last,skipped,skippedTotal,poses,movingPoses,showing and not held.waiting and "yes" or "no",headPath)
        end
    }
end
