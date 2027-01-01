-- CP1 stays readable and writable when the optional controls are unused.
return function(api)
    local file,tag="DragoHorse_CameraPlusControls.txt","DragoHorse_CameraPlusControls"
    local choices={"Game","Fine","Normal","Fast"}
    local supported={"Home","Insert","End","PageUp","PageDown","Delete","Pause",
        "LeftBracket","RightBracket","Comma","Period","Semicolon","Slash","Backslash","Hyphen","Equals"}
    for i=1,12 do if i~=6 then supported[#supported+1]="F"..i end end
    for i=0,9 do supported[#supported+1]="NumPad"..i end
    for c in ("BCEFGHIJKLMNOPQRTUVXYZ"):gmatch(".") do supported[#supported+1]=c end
    local short={PageDown="PgDn",PageUp="PgUp",LeftBracket="[",RightBracket="]",Semicolon=";",
        Backslash="\\",Comma=",",Period=".",Slash="/",Hyphen="-",Equals="="}
    for i=0,9 do short["NumPad"..i]="Num "..i end
    local allowed={}
    for _,v in ipairs(supported) do allowed[v]=true end
    local opt={lift=0,width=32,key="Home",level=0,folded=false,extended=false}
    local loaded,storage,notice,untilTime,resetAt=false,"default",nil,0,nil
    -- Separate from CP1/CP2 so a rollback retains the user's bindings.
    local markFile="DragoHorse_CameraPlusMarker.txt"
    local heightFile="DragoHorse_CameraPlusHeight.txt"
    local indoorFile="DragoHorse_CameraPlusIndoor.txt"
    local function readIndoor()
        local dir=api.field(api.field(api.field(_SP,"PathUtil"),"DirectoryType"),"Saved")
        if not dir then return end
        local s=api.call(_SP.LoadManager,"LoadFileToString",indoorFile,"DragoHorse_CameraPlusIndoor",dir)
        if type(s)=="string" and #s<=32 then return s:match("^%s*CI1 ([01]) (%w+)%s*$") end
    end
    local function readLift()
        local dir=api.field(api.field(api.field(_SP,"PathUtil"),"DirectoryType"),"Saved")
        if not dir then return end
        local text=api.call(_SP.LoadManager,"LoadFileToString",heightFile,"DragoHorse_CameraPlusHeight",dir)
        if type(text)~="string" or #text>24 then return end
        local height,width=text:match("^%s*CH1 (%-?%d+) (%-?%d+)%s*$")
        local h
        for i=-40,60,5 do if height==("%d"):format(i) then h=i end end
        for i=-64,64,8 do if i~=0 and width==("%d"):format(i) then return h,i end end
    end
    local function readMark()
        local dir=api.field(api.field(api.field(_SP,"PathUtil"),"DirectoryType"),"Saved")
        if not dir then return end
        local s=api.call(_SP.LoadManager,"LoadFileToString",markFile,"DragoHorse_CameraPlusMarker",dir)
        if type(s)=="string" and #s<=32 then return s:match("^%s*MK1 (%w+)%s*$") end
    end
    local function read()
        local dir=api.field(api.field(api.field(_SP,"PathUtil"),"DirectoryType"),"Saved")
        if not dir then return end
        local text=api.call(_SP.LoadManager,"LoadFileToString",file,tag,dir)
        if type(text)=="string" and #text<=64 then
            return text:match("^%s*(CP1 %w+ [0-3])%s*$") or text:match("^%s*(CP2 %w+ [0-3] %w+ [01])%s*$")
        end
    end
    local function loadMain()
        if loaded then return end
        loaded=true
        local data=read()
        if not data then return end
        local key,level=data:match("^CP1 (%w+) ([0-3])$")
        if not key then
            local shoulder,extended
            key,level,shoulder,extended=data:match("^CP2 (%w+) ([0-3]) (%w+) ([01])$")
            if not allowed[key] then return end
            if shoulder~="None" and allowed[shoulder] and shoulder~="Home" and shoulder~=key then
                opt.shoulder=shoulder
            end
            opt.extended=extended=="1"
        end
        -- The navigation Lua environment may omit tonumber.
        local levels={["0"]=0,["1"]=1,["2"]=2,["3"]=3}
        if allowed[key] and levels[level] then opt.key,opt.level,storage=key,levels[level],"loaded" end
    end
    function opt.load()
        if loaded then return end
        loadMain()
        local h,w=readLift()
        if h and w then opt.lift,opt.width=h,w end
        local name=readMark()
        if allowed[name] and name~="Home" and name~=opt.key and name~=opt.shoulder then opt.marker=name end
        local enabled,key=readIndoor()
        opt.indoor=enabled=="1"
        if allowed[key] and key~="Home" and key~=opt.key and key~=opt.shoulder and key~=opt.marker then
            opt.indoorKey=key
        end
    end
    local function message(now,s)
        notice,untilTime=s,now+2.2
    end
    local function saveIndoor(now)
        local flag,key=opt.indoor and "1" or "0",opt.indoorKey or "None"
        local ok,done=pcall(api.write,indoorFile,"CI1 "..flag.." "..key)
        local stored,binding=readIndoor()
        if not ok or not done or stored~=flag or binding~=key then
            message(now,"Indoor zoom for this session only")
        end
    end
    function opt.toggleIndoor(now)
        opt.indoor=not opt.indoor
        saveIndoor(now)
    end
    function opt.indoorLabel() return short[opt.indoorKey] or opt.indoorKey or "Unbound" end
    function opt.framing(now,step,side)
        local h,w=opt.lift,opt.width
        if side then
            w=step==0 and 32 or math.max(-64,math.min(64,w+8*step))
            if w==0 then w=8*step end
        else h=step==0 and 0 or math.max(-40,math.min(60,h+5*step)) end
        if h==opt.lift and w==opt.width then return end
        opt.lift,opt.width=h,w
        local ok,done=pcall(api.write,heightFile,("CH1 %d %d"):format(h,w))
        local stored,width=readLift()
        if not ok or not done or stored~=h or width~=w then message(now,"Framing for this session only") end
    end
    function opt.markLabel() return short[opt.marker] or opt.marker or "Unbound" end
    function opt.markKey(now,name)
        opt.marker=name
        local ok,done=pcall(api.write,markFile,"MK1 "..(name or "None"))
        if ok and done and readMark()==(name or "None") then
            message(now,name and "Marker key set to "..opt.markLabel() or "Marker key cleared")
        else message(now,"Marker key for this session only") end
    end
    local function save(now)
        local data=("CP1 %s %d"):format(opt.key,opt.level)
        if opt.shoulder or opt.extended then
            data=("CP2 %s %d %s %d"):format(opt.key,opt.level,opt.shoulder or "None",opt.extended and 1 or 0)
        end
        local ok,done=pcall(api.write,file,data)
        if ok and done and read()==data then
            storage="saved"
        else
            storage="session"
            message(now,"Save unavailable. Session only")
        end
    end
    function opt.sensitivity() return choices[opt.level+1] end
    function opt.change(dir,now)
        opt.level=(opt.level+dir)%#choices
        notice=nil
        save(now)
    end
    function opt.label() return short[opt.key] or opt.key end
    function opt.shoulderLabel() return short[opt.shoulder] or opt.shoulder or "Unbound" end
    function opt.unbind(now)
        if not opt.shoulder then return end
        opt.shoulder=nil
        message(now,"Shoulder key cleared")
        save(now)
    end
    function opt.extend(now)
        opt.extended=not opt.extended
        notice=nil
        save(now)
    end
    function opt.cancel()
        opt.listening,resetAt=nil,nil
    end
    function opt.listen(now,shoulder,marker,indoor)
        notice=nil
        opt.listening={deadline=now+12,shoulder=shoulder,marker=marker,indoor=indoor}
    end
    local function choose(name,now)
        local side=opt.listening and opt.listening.shoulder
        local mark=opt.listening and opt.listening.marker
        local indoor=opt.listening and opt.listening.indoor
        opt.cancel()
        if indoor then
            if name=="Home" or name==opt.key or name==opt.shoulder or name==opt.marker then
                message(now,"Key in use. Choose another")
            else
                opt.indoorKey=name
                message(now,"Indoor zoom key: "..opt.indoorLabel())
                saveIndoor(now)
            end
            return
        end
        if name==opt.indoorKey then message(now,"Key in use. Choose another");return end
        if mark then
            if name=="Home" or name==opt.key or name==opt.shoulder then message(now,"Key in use. Choose another")
            else opt.markKey(now,name) end
            return
        end
        if name==opt.marker or (side and (name=="Home" or name==opt.key)) or (not side and name==opt.shoulder) then
            message(now,"Key in use. Choose another")
            return
        end
        if side then
            opt.shoulder=name
            message(now,"Shoulder key set to "..opt.shoulderLabel())
        else
            opt.key=name
            message(now,"Menu key set to "..opt.label())
        end
        save(now)
    end
    -- Only read candidate keys while the user is actively rebinding in
    -- this panel. Ignore held keys on entry and suspend during Alt.
    function opt.capture(pc,now,edge)
        local l=opt.listening
        if not l then return end
        if now>=l.deadline or edge(pc,"Escape") then
            opt.cancel()
            message(now,l.indoor and "Indoor key unchanged" or l.marker and "Marker key unchanged" or l.shoulder and "Shoulder key unchanged" or "Menu key unchanged")
            return "cancelled"
        end
        if l.next and now<l.next then return "waiting" end
        l.next=now+.025
        for _,name in ipairs(supported) do
            local down=edge(pc,name)
            if l.ready and down then
                if l.indoor and name=="Delete" then
                    opt.cancel()
                    opt.indoorKey=nil
                    message(now,"Indoor zoom key cleared")
                    saveIndoor(now)
                else choose(name,now) end
                return "bound"
            end
        end
        l.ready=true
        return "waiting"
    end
    function opt.resetHeld(held,now)
        if opt.key=="Home" or not held then resetAt=nil;return end
        resetAt=resetAt or now
        if now-resetAt>=1.25 then choose("Home",now);return true end
    end
    function opt.note(now,cursor)
        if opt.listening then
            if opt.listening.indoor and not cursor then return "Press key / Del clears / Esc cancels" end
            return cursor and "Release Alt, then press a key" or "Press a key   /   Esc cancels"
        end
        if now<untilTime then return notice end
    end
    function opt.report()
        return ("controls=key %s sensitivity %s group %s save %s binding %s shoulderKey %s extended %s"):format(
            opt.key,opt.sensitivity(),opt.folded and "closed" or "open",storage,opt.listening and "yes" or "no",
            opt.shoulder or "none",opt.extended and "On" or "Off")
    end
    return opt
end
