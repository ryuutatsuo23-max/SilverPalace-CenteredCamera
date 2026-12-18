-- Camera+ for Aurora. Appended to the shared visibility module before its final return.
do
local function bodyPart(label)
    if type(label)~="string" or #label>96 then return false,"unknown" end
    local name=label:lower()
    if not name:match("^[%w_]+$") then return false,"unknown" end
    for _,token in ipairs({"head","face","hair","brow","lash","eye","helmet","hat","mask","bangs","neck","wig"}) do
        if name:find(token,1,true) then return false,name end
    end
    -- CharacterMesh0 is the conventional main mesh. Keep anonymous numbered
    -- pieces hidden since they can also be hair, an accessory or a face.
    local stem=name:gsub("_",""):gsub("%d+$","")
    if stem=="charactermesh" or stem=="mainbody" or stem=="mainbodymesh" then return true,name end
    for word in name:gmatch("[a-z]+") do
        local part=word:gsub("mesh$","")
        if part=="body" or part=="lowerbody" or part=="leg" or part=="legs" or
           part=="pants" or part=="shorts" or part=="skirt" or part=="feet" or
           part=="boots" or part=="shoes" then return true,name end
    end
    return false,name
end
local function makeHome()
-- One panel per navigation instance. It never requests focus,
-- changes input mode or makes a hidden game widget visible.
return function(api)
    local call,field=api.call,api.field
    local pointer,mouse=api.pointer(api)
    local controls=api.controls
    local container,viewport,root,paint,controller,host,pin
    local losses,lastLoss,routeHint,pinMode=0,"none",false,"unused"
    local lastDrop,burst=-10,0
    local cached,held={},{}
    local step,last,opens,keyState="idle","unused",0,"waiting"
    -- Intent survives view changes. Only Home, close and shutdown dismiss the
    -- panel. Do not retain widget references across a controller change.
    local wanted,reason,miss,retry,failures,resumes=false,"initial",nil,0,0,0
    local function valid(w) return call(w,"IsValid")==true end
    local function static(class,method,...)
        local fn=field(field(UE,class),method)
        if fn then
            local ok,result=pcall(fn,...)
            if ok then return result end
        end
    end
    local function close()
        mouse=nil
        pointer.clear()
        local panel,service,keep=container,viewport,pin
        paint,controller,container,viewport,root,host=nil,nil,nil,nil,nil,nil
        if valid(panel) then
            call(panel,"SetVisibility",field(field(UE,"ESlateVisibility"),"Collapsed"))
            if valid(service) then call(service,"RemoveWidget",panel) end
            call(panel,"RemoveFromParent")
        end
        -- Only this mod's root is pinned. Release the UnLua reference proxy
        -- after removal. Never root a player, world or a borrowed HUD panel.
        if keep and field(UnLua,"Unref") then pcall(UnLua.Unref,panel) end
        pin=nil
    end
    local function visible()
        if not valid(container) then return false,"released" end
        if viewport then
            if not valid(viewport) then return false,"service" end
            if call(viewport,"IsWidgetAdded",container)==false then return false,"detached" end
        elseif not valid(host) or not valid(root) or call(container,"GetParent")~=root then
            return false,"parent"
        elseif call(host,"IsVisible")==false or call(root,"IsVisible")==false then
            return false,"hidden"
        end
        return call(container,"IsVisible")~=false,"hidden"
    end
    local function edge(pc,name)
        local k=cached[name]
        if not k then
            k=field(field(UE,"EKeys"),name)
            if not k and field(UE,"FKey") then
                local ok,v=pcall(function() local a=UE.FKey();a.KeyName=name;return a end)
                if ok then k=v end
            end
            cached[name]=k
        end
        local down=k and call(pc,"IsInputKeyDown",k)
        local prior=held[name]
        if type(down)~="boolean" then down=k and call(pc,"WasInputKeyJustPressed",k) end
        if name=="Home" then keyState=type(down)=="boolean" and "readable" or "unavailable" end
        held[name]=down
        return prior==false and down==true
    end
    local function canvas(w)
        if not valid(w) or call(w,"IsVisible")==false then return end
        -- A HUD element can be a small UUserWidget inside a screen-sized
        -- canvas. Prefer the outer panel so the menu is not clipped to a label.
        local node=field(w,"RootPanel") or field(field(w,"WidgetTree"),"RootWidget")
            or call(w,"GetRootWidget") or field(w,"Txt_UIDContent") or w
        local found
        local function walk(current)
            for _=1,10 do
                if not valid(current) then break end
                if call(current,"IsVisible")==false then return false end
                if field(current,"AddChildToCanvas") or api.className(current)=="CanvasPanel" then found=current end
                current=call(current,"GetParent")
            end
            return true
        end
        if walk(node) and (node==w or walk(w)) then return found end
    end
    local function findPanel(pc,namedOnly)
        local ui=field(_SP,"UIManager")
        for _,id in ipairs({"UMG_Common_BottomPlayerInfo","UMG_Common_Operation","UMG_Navigation_TrackPanel",
                "UMG_MiniMap","UMG_TaskDisplay_area_New","UMG_MainHeadList_PC"}) do
            local host=call(ui,"GetUserWidgetByAssetName",id)
            local target=canvas(host)
            if target then return host,target,"HUD" end
        end
        if namedOnly then return end
        -- Only on attachment. Look for an existing top-level canvas when
        -- the game UI manager does not publish an individual HUD widget.
        local kind=api.cls("UUserWidget")
        if not kind then return end
        local widgets=static("UWidgetBlueprintLibrary","GetAllWidgetsOfClass",pc,nil,kind,true)
        local n=api.size(widgets)
        if not n then return end
        for i=1,math.min(24,n) do
            local w=api.item(widgets,i)
            local target=canvas(w)
            local owner=call(w,"GetOwningPlayer")
            if target and (not owner or owner==pc) and call(w,"IsInViewport")==true then
                return w,target,"screen panel"
            end
        end
    end
    local function build(pc,direct,namedOnly)
        step="host"
        local route
        if direct then
            local kind=api.cls("UGameViewportSubsystem")
            if not kind then return false end
            viewport=static("USubsystemBlueprintLibrary","GetEngineSubsystem",kind)
            if not valid(viewport) or not field(viewport,"RemoveWidget") then return false end
            host,route=pc,"viewport"
        else
            host,root,route=findPanel(pc,namedOnly)
            if not root then return false end
        end
        step="layout"
        local screen=static("UWidgetLayoutLibrary","GetViewportSize",pc)
        local dpi=static("UWidgetLayoutLibrary","GetViewportScale",pc)
        if not (screen and dpi and dpi>0 and screen.X>0 and screen.Y>0) then return false end
        local w,h=screen.X/dpi,screen.Y/dpi
        local s=math.min(1.2,w/620,h/550)
        if s<0.6 then return false end
        local function new(t)
            local item=assert(UE.NewObject(t,host))
            item:SetVisibility(UE.ESlateVisibility.HitTestInvisible)
            return item
        end
        local function place(parent,child,x,y,width,height,z)
            local slot=assert(parent:AddChild(child))
            slot:SetPosition(UE.FVector2D(x*s,y*s))
            slot:SetSize(UE.FVector2D(width*s,height*s))
            slot:SetZOrder(z)
            return slot
        end
        step="canvas"
        container=new(UE.UCanvasPanel)
        -- Lua userdata alone need not keep an unattached UObject alive.
        -- Retain the viewport root across collections. HUD children already
        -- have a strong parent and must follow the game's HUD lifetime.
        pinMode=direct and "weak" or "parent"
        if direct and field(UnLua,"Ref") then
            local ok,ref=pcall(UnLua.Ref,container)
            if ok and ref then pin=ref;pinMode="ref" end
        end
        local x0,y0=pointer.origin(w/s,h/s)
        local panel=new(UE.UCanvasPanel)
        local panelSlot=place(container,panel,x0,y0,374,api.panelHeight,1)
        local color=UE.FLinearColor
        local navy=color(.006,.012,.022,.986)
        local tile=color(.018,.034,.054,1)
        local active=color(.017,.119,.133,1)
        local hover=color(.040,.080,.110,1)
        local gold=color(1,.70,.34,1)
        local mint=color(.22,.91,.77,1)
        local white=color(.95,.96,.96,1)
        local dim=color(.51,.63,.74,1)
        local line=color(.076,.124,.163,1)
        local off=color(.088,.138,.185,1)
        local warn=color(.124,.077,.032,1)
        -- Two drawing layers keep the children and everything below them
        -- together. Hit targets remain siblings so dragging still works.
        local branch,tail=new(UE.UCanvasPanel),new(UE.UCanvasPanel)
        place(panel,branch,0,0,374,api.panelHeight,3)
        local lower=place(panel,tail,0,0,374,api.panelHeight,3)
        local function layer(y)
            return y>=224 and tail or y>=140 and y<220 and branch or panel
        end
        local function box(x,y,width,height,c,z)
            local shape=new(UE.UImage)
            shape:SetColorAndOpacity(c)
            return shape,place(layer(y),shape,x,y,width,height,z or 1)
        end
        local function text(x,y,width,size,c)
            local item=new(UE.UTextBlock)
            local font=item.Font
            font.Size=math.floor(size*.75*s+.5)
            item:SetFont(font)
            local tint=UE.FSlateColor()
            tint.SpecifiedColor=c
            item:SetColorAndOpacity(tint)
            place(layer(y),item,x,y,width,size+10,5)
            local previous
            local function write(value)
                if previous~=value then item:SetText(value);previous=value end
            end
            return write,item
        end
        step="labels"
        local _,background=box(0,0,374,api.panelHeight,navy,0)
        box(0,0,374,2,gold)
        -- Viewfinder mark made from plain UMG shapes. No icon font or
        -- externally loaded texture is needed on the player's machine.
        for _,x in ipairs({19,45}) do
            for _,y in ipairs({18,42}) do
                box(x==19 and x or x-6,y,8,2,gold)
                box(x,y==18 and y or y-6,2,8,gold)
            end
        end
        box(27,30,12,2,mint)
        box(32,25,2,12,mint)
        text(59,15,127,24,white)("Camera+")
        text(182,23,106,12,dim)("V6.17.0")
        local closeBox=box(327,15,30,30,tile)
        text(336,19,21,17,white)("X")
        local mode=text(18,54,78,14,mint)
        box(97,55,1,16,line)
        local info=text(109,54,253,14,dim)
        local function heading(y,name,x)
            text(18,y,113,12,gold)(name)
            box(x,y+8,358-x,1,line)
        end
        heading(80,"CAMERA",83)
        heading(269,"CONTROLS",104)
        local foldIcon=text(27,104,22,22,mint)
        local rows,values,titles,labels,switches,knobs={},{},{},{},{},{}
        local names=api.rows
        local slowerBox,fasterBox
        for i=1,#names do
            local x,y,width,height=16,api.rowY[i],342,36
            rows[i]=box(x,y,width,height,tile)
            local child=i==2 or i==3
            if child then box(33,y,2,36,mint,2) end
            titles[i],labels[i]=text(i==1 and 48 or child and 43 or 25,y+7,i==1 and 114 or 197,i==1 and 16 or 17,white)
            if i==1 then
                box(162,y+7,105,22,warn,2)
                text(169,y+11,98,11,gold)("EXPERIMENTAL")
            end
            if i>=5 then
                if i==5 then
                    local left=api.hitbox(api.slower)
                    local right=api.hitbox(api.faster)
                    slowerBox=box(left+3,y+4,30,28,navy,2)
                    fasterBox=box(right+3,y+4,30,28,navy,2)
                    text(left+12,y+7,16,17,mint)("<")
                    text(right+12,y+7,16,17,mint)(">")
                    values[i]=text(left+41,y+8,59,15,white)
                else
                    box(244,y+5,104,26,navy,2)
                    values[i]=text(260,y+8,88,15,mint)
                end
            else
                switches[i]=box(312,y+9,34,18,off,2)
                local thumb,slot=box(315,y+12,12,12,white,3)
                knobs[i]={shape=thumb,slot=slot}
                values[i]=text(276,y+8,72,15,white)
            end
        end
        local count=text(18,379,50,14,mint)
        local note=text(67,379,295,14,white)
        box(17,403,340,1,line)
        text(18,410,340,14,mint)("Hold Alt to click a row or drag the title")
        local function keycap(x,width,key,action)
            box(x,430,width,19,tile)
            local write=text(x+6,431,width-6,12,white)
            write(key)
            text(x+width+6,430,54,13,dim)(action)
            return write
        end
        keycap(18,70,"Up/Down","Select")
        keycap(149,48,"Right","Apply")
        local menuKey=keycap(247,59,controls.label(),"Close")
        mouse=pointer.bind(pc,container,panel,panelSlot,new,place,s,w/s,h/s)
        local previous,over,shown,folded=nil,nil,{},nil
        local function set(i,value)
            if shown[i]==value then return end
            shown[i]=value
            if i==1 then
                local tint=UE.FSlateColor()
                tint.SpecifiedColor=value=="On" and white or dim
                labels[3]:SetColorAndOpacity(tint)
            end
            if switches[i] then
                local binary=value=="On" or value=="Off"
                local visibility=binary and UE.ESlateVisibility.HitTestInvisible or UE.ESlateVisibility.Collapsed
                switches[i]:SetVisibility(visibility)
                switches[i]:SetColorAndOpacity(value=="On" and mint or off)
                knobs[i].shape:SetVisibility(visibility)
                knobs[i].shape:SetColorAndOpacity(value=="On" and navy or white)
                knobs[i].slot:SetPosition(UE.FVector2D((value=="On" and 331 or 315)*s,(api.rowY[i]+12)*s))
            end
            values[i](value)
        end
        paint=function(index,state,details,status,first,scroll,preview,shoulder)
            local hot=pointer.hover()
            local hoverRow=hot
            if hot==#names+2 then hoverRow=1
            elseif hot and hot>=api.slower then hoverRow=5 end
            if folded~=controls.folded then
                folded=controls.folded
                local shift=folded and 80 or 0
                branch:SetVisibility(folded and UE.ESlateVisibility.Collapsed or UE.ESlateVisibility.HitTestInvisible)
                lower:SetPosition(UE.FVector2D(0,-shift*s))
                background:SetSize(UE.FVector2D(374*s,(api.panelHeight-shift)*s))
                foldIcon(folded and "+" or "-")
                previous=nil
            end
            if previous~=index or over~=hot then
                for i,v in ipairs(rows) do
                    v:SetColorAndOpacity(i==index and active or i==hoverRow and hover or tile)
                    titles[i]((i==index and ">  " or "    ")..names[i])
                end
                closeBox:SetColorAndOpacity(hot==#names+1 and active or tile)
                slowerBox:SetColorAndOpacity(hot==api.slower and hover or navy)
                fasterBox:SetColorAndOpacity(hot==api.faster and hover or navy)
                count((folded and index>=4 and index-2 or index).." / "..(folded and 4 or #names))
                previous,over=index,hot
            end
            mode(state)
            info(details)
            set(1,first)
            set(2,scroll)
            set(3,preview)
            set(4,shoulder)
            set(5,controls.sensitivity())
            set(6,controls.listening and "Press key" or controls.label())
            menuKey(controls.label())
            note(status)
        end
        step="attach"
        if direct then
            local slot=UE.FGameViewportWidgetSlot()
            slot.ZOrder=1040
            local anchors=slot.Anchors
            anchors.Minimum=UE.FVector2D(0,0)
            anchors.Maximum=UE.FVector2D(1,1)
            slot.Anchors=anchors
            slot.Offsets=UE.FMargin()
            slot.Alignment=UE.FVector2D(0,0)
            assert(viewport:AddWidget(container,slot)==true)
        else
            place(root,container,0,0,w/s,h/s,1040)
        end
        call(container,"ForceVolatile",true)
        if not visible() then step="hidden";return false end
        controller=pc
        last=route
        opens=opens+1
        return true
    end
    local function hide(why)
        controls.cancel()
        if paint then close() end
        held,miss={},nil
        reason=why
    end
    local function failed(now)
        failures=failures+1
        retry=now+math.min(4,failures*.6)
        if failures>=3 then wanted=false end
    end
    local function poll(pc,now,cursor)
        if not pc then hide("inactive");return end
        if controller and controller~=pc then hide("controller") end
        controls.load()
        if cursor then
            -- Continue only an existing panel. The UI gets the wheel and
            -- keyboard. Re-arm key edges on return to prevent a phantom action.
            if next(held) then held={} end
            controls.resetHeld(false,now)
            if controls.listening then controls.listening.ready=nil end
            if paint and not miss and visible() then
                local action=mouse(true)
                if action then controls.cancel() end
                if action=="close" then wanted=false;hide("button") end
                return action
            end
            return
        end
        if paint then mouse(false) end
        if controls.listening and paint and visible() then
            local action=controls.capture(pc,now,edge)
            if action~="waiting" then held={};return action end
            return
        end
        local home=edge(pc,"Home")
        local pressed=controls.key=="Home" and home or (controls.key~="Home" and edge(pc,controls.key))
        if controls.resetHeld(held.Home,now) then
            held={}
            wanted,retry,failures,reason=true,0,0,"requested"
        elseif pressed then
            wanted=not wanted
            if not wanted then hide("Home");return "close" end
            retry,failures,reason=0,0,"requested"
        end
        if not wanted then return end
        if paint then
            local ok,why=visible()
            if not ok then
                -- Let temporary layout visibility changes settle. A released
                -- or detached root can be replaced in the same update.
                if why=="hidden" then
                    miss=miss or now
                    if now-miss<.30 then return end
                end
                losses,lastLoss=losses+1,why
                burst=now-lastDrop<2 and burst+1 or 1
                lastDrop=now
                routeHint=viewport~=nil
                hide("lost-"..why)
                if burst>=3 then retry=now+math.min(3,.25*(burst-2)) end
            else miss=nil end
        end
        if not paint and now>=retry then
            local attempts={}
            local preferParent=routeHint or (not field(UnLua,"Ref") and field(_SP,"UIManager"))
            for _,route in ipairs(preferParent and {"named","viewport","fallback"} or {"viewport","fallback"}) do
                local ok,attached=pcall(build,pc,route=="viewport",route=="named")
                if ok and attached then
                    routeHint=not viewport
                    if reason~="requested" then resumes=resumes+1 end
                    for _,k in ipairs({"Up","Down","Left","Right"}) do edge(pc,k) end
                    return "open"
                end
                attempts[#attempts+1]=step
                close()
            end
            last="unavailable "..table.concat(attempts,"/")
            failed(now)
        elseif paint then
            local action
            for _,k in ipairs({"Up","Down","Left","Right"}) do
                if edge(pc,k) and not action then action=k end
            end
            return action
        end
    end
    local function draw(now,...)
        if paint and not miss then
            if pcall(paint,...) then failures=0;return end
            last="display failed"
            hide("render")
            failed(now)
        end
    end
    return {poll=poll,hide=hide,pointerReport=pointer.report,close=function() wanted=false;hide("shutdown") end,
        open=function()return paint~=nil and not miss end,draw=draw,
        report=function()return ("Home=%s menu=%s host=%s opens=%d resumes=%d reason=%s pin=%s losses=%d lastLoss=%s"):format(
            keyState,paint and "open" or wanted and "pending" or "closed",last,opens,resumes,reason,
            pinMode,losses,lastLoss) end}
end

end
local function makeTools()
-- Resolve named camera routes from the current local game instance. All
-- preset maps are diagnostic only. Never keep a borrowed struct between ticks.
return function(api,ui)
    local call,field,cls=api.call,api.field,api.cls
    local profiles={foot={},mount={}}
    local context,index,nextPaint=nil,1,0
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
    local function reset(mode,pc,pawn,skip)
        -- Only pass a one-frame flag across a direct local character
        -- switch. A pause, cursor or incomplete cleanup cancels it.
        local switched=mode=="foot" and not skip and context and context.mode=="foot"
            and context.pc==pc and context.pawn~=pawn and context.world==_SP.GetWorld()
            and (api.near.active() and "eye" or "third")
        api.mode.exit("view changed")
        context=nil
        if switched and api.mode.needsShoulder() and api.near.available() then return switched end
    end
    local function close()
        reset()
        for _=1,3 do api.mode.retry() end
        ui.close()
    end
    local function pause(why)
        reset()
        ui.hide(why)
    end
    -- A character change releases the old request before this view runs.
    -- Resolve only the registry on the first new gameplay tick. Leave the
    -- component survey on its normal schedule. Never reuse a pawn, camera
    -- handle, zoom correction or socket height across this boundary.
    local function prepareShoulder(o,now,cursor)
        if cursor or o.mode~="foot" or not api.mode.needsShoulder() then return end
        if not valid(o.pawn) or call(o.pawn,"GetWorld")~=o.world then return end
        if api.className(o.pawn)~="SPCharacter" then
            local character=cls("ASPCharacter")
            if not character or call(o.pawn,"IsA",character)~=true then return end
        end
        o.sideStart=now
    end
    local function view(mode,pc,pawn,cam,manager,target,v,now,cursor,characterSwitch)
        local slot=profiles[mode]
        if not slot then reset();return end
        local o=context
        if not o or o.pc~=pc or o.pawn~=pawn or o.cam~=cam or o.manager~=manager
            or o.target~=target or o.mode~=mode then
            reset()
            o={mode=mode,pc=pc,pawn=pawn,world=_SP.GetWorld(),manager=manager,cam=cam,target=target}
            context=o
            refresh=true
            slot.manager,slot.branch,slot.live="settling",nil,nil
            prepareShoulder(o,now,cursor)
            if o.sideStart and characterSwitch then api.mode.beginSwitch(o,now,characterSwitch) end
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
        o.back,o.side,o.fov,o.pitch=v.back,v.lateral,v.fov,v.pitch
        local body=snapshot(source(o))
        api.mode.sample(o,body,v,now,cursor)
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
        if o.sideStart and o.switch then return 0 end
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
    api.rows={"First person","Scroll out to exit","Show body","Shoulder view","Scroll sensitivity","Menu key"}
    api.panelHeight=454
    api.rowY={100,140,180,224,292,332}
    -- The label, the two arrows and the value have disjoint buttons. The
    -- label and value still cycle forward, just like pressing Right.
    local slower,value,faster=#api.rows+3,#api.rows+4,#api.rows+5
    api.slower,api.faster=slower,faster
    api.hidden=function(i) return controls.folded and (i==2 or i==3) end
    api.hitbox=function(i)
        if i==0 then return 0,0,320,58 end
        if i==#api.rows+1 then return 322,10,40,40 end
        if i==#api.rows+2 then return 16,100,34,36 end
        if i==1 then return 50,100,308,36 end
        local y=api.rowY[i>=slower and 5 or i]-(controls.folded and i>=4 and 80 or 0)
        if i==5 then return 16,y,206,36 end
        if i==slower then return 222,y,36,36 end
        if i==value then return 258,y,64,36 end
        if i==faster then return 322,y,36,36 end
        return 16,y,342,36
    end
    local hints={"Left or - to collapse options","One notch returns to third person"}
    local feel={"Game zoom with close-up assist","Small steps for precise framing",
                "Medium steps on foot","Large steps on foot"}
    local function label(b) return b and "On" or "Off" end
    local function update(pc,now,cursor)
        local action=ui.poll(pc,now,cursor)
        if not ui.open() then return end
        local o=context
        if action==slower or action==value or action==faster then
            index,action=5,action==slower and "Left" or "Right"
        elseif type(action)=="number" and action>=1 and action<=#api.rows and not api.hidden(action) then
            index=action
            action="Right"
        end
        if action=="fold" or (action=="Left" and index==1) then
            controls.folded=not controls.folded
            index=1
        elseif action=="Up" or action=="Down" then
            repeat
                index=((index-1+(action=="Up" and -1 or 1))%#api.rows)+1
            until not api.hidden(index)
        elseif (action=="Right" or action=="Left") and index==5 then
            controls.change(action=="Right" and 1 or -1,now)
        elseif action=="Right" then
            if index==1 then api.mode.toggle(o,cursor)
            elseif index==2 then api.mode.flipScroll()
            elseif index==3 then api.body.toggle(api.near.active())
            elseif index==4 then api.mode.flipShoulder()
            elseif index==6 then controls.listen(now) end
        end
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
        elseif index==6 then note=controls.key=="Home" and "Choose a free key with Right" or "Hold Home to reset the key" end
        if not o or not o.length then note="Waiting for camera readings" end
        if status=="Off" and o and o.mode=="mount" then detail="Mounted zoom   /   200 to 800" end
        if index==5 and o and o.mode=="mount" then note="On foot only. Riding uses game zoom" end
        note=controls.note(now,cursor) or note
        ui.draw(now,index,title,detail,note,status,label(api.mode.scroll()),preview,side)
    end
    local function frame(pc,now,cursor)
        if not menuFault and not pcall(update,pc,now,cursor) then
            menuFault=true
            pcall(ui.close)
        end
    end
    local function report(out)
        out[#out+1]=ui.report()..(" row=%d fault=%s"):format(index,menuFault and "yes" or "no")
        out[#out+1]=api.near and api.near.report() or "first person=off"
        if api.near then out[#out+1]=api.near.motion() end
        out[#out+1]=ui.pointerReport()
        out[#out+1]="settings=first person "..api.mode.status().." wheel exit="..label(api.mode.scroll())
        out[#out+1]=controls.report()
        out[#out+1]=api.mode.tuning()
        out[#out+1]=api.mode.report()
        out[#out+1]=api.mode.area()
        out[#out+1]=api.mode.zoom()
        out[#out+1]=api.mode.handoff()
        out[#out+1]=api.mode.sideReport()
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
        out[#out+1]=api.near.candidates()
        out[#out+1]=("ride settled idle=%s..%s moving=%s..%s"):format(
            val(riding.idle.lo),val(riding.idle.hi),val(riding.moving.lo),val(riding.moving.hi))
        for _,id in ipairs({"foot","mount","boost"}) do
            local p,r=profiles[id],ranges[id]
            if p then
                for _,k in ipairs({"manager","branch","live","fast"}) do
                    if p[k] then out[#out+1]=id.." "..k.." "..p[k] end
                end
            end
            if r.lo then
                out[#out+1]=("%s sampled arm=%s..%s last offset=%s centered=%s"):format(
                    id,val(r.lo),val(r.hi),val(r.side),r.centered and "yes" or "no")
            end
        end
    end
    return {view=view,resolve=resolve,frame=frame,report=report,close=close,pause=pause,
        reset=reset,needsRefresh=function()return refresh end}
end

end
local function makeObserver()
-- Camera+ V6.17 Aurora capability check. Receives the existing fade driver's
-- validated context. On-foot tuning uses temporary camera requests.
-- No preset is written at runtime.
return function(api,tools)
    local field, call, cls = api.field, api.call, api.cls
    local output = "DragoHorse_CameraPlusStatus.txt"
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
    local function save(force)
        if not force and elapsed<nextSave then return end
        nextSave=elapsed+2
        local lines={"Camera+ v6.17.0 Aurora", "Censor Remover 0.3.3 integrated",
                     "state="..current, "wheel counts are observations; targets are simulated"}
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
        tools.report(lines)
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
        elapsed=elapsed+math.max(0,math.min(dt,1))
        if stage~="solid requested" or not pc or not pawn or not cam then
            if current~="paused" then tools.pause(stage or "pause");api.zoom.reset() end
            current="paused";previous=nil;active=nil;wasCursor=false
            clearSample()
            save(false)
            return
        end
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
            save(false)
            return
        end
        local direction,count,regular=wheel(pc,s,current,pawn,cam)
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
        save(false)
    end
    return function(...)
        api.mode.retry()
        if fault then return end
        if not pcall(sample,...) then
            api.zoom.stop()
            pcall(tools.close)
            fault=true;current="camera stopped after error";previous=nil
            clearSample()
            pcall(save,true)
        end
    end, function()
        api.zoom.stop()
        pcall(tools.close)
        previous=nil
        clearSample()
        pcall(save,true)
    end
end

end
local api={
    field=field, call=call, cls=cls, size=size, item=item, className=className,
    write=write, bodyPart=bodyPart
}
local function makeControls()
-- Two local preferences. Never persist an active camera, pawn or mesh.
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
    local opt={key="Home",level=0,folded=false}
    local loaded,storage,notice,untilTime,resetAt=false,"default",nil,0,nil
    local function read()
        local dir=api.field(api.field(api.field(_SP,"PathUtil"),"DirectoryType"),"Saved")
        if not dir then return end
        local text=api.call(_SP.LoadManager,"LoadFileToString",file,tag,dir)
        if type(text)=="string" and #text<=64 then return text:match("^%s*(CP1 %w+ [0-3])%s*$") end
    end
    function opt.load()
        if loaded then return end
        loaded=true
        local data=read()
        if not data then return end
        local key,level=data:match("^CP1 (%w+) ([0-3])$")
        -- The navigation Lua environment may omit tonumber.
        local levels={["0"]=0,["1"]=1,["2"]=2,["3"]=3}
        if allowed[key] and levels[level] then opt.key,opt.level,storage=key,levels[level],"loaded" end
    end
    local function message(now,s)
        notice,untilTime=s,now+2.2
    end
    local function save(now)
        local data=("CP1 %s %d"):format(opt.key,opt.level)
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
    function opt.cancel()
        opt.listening,resetAt=nil,nil
    end
    function opt.listen(now)
        notice=nil
        opt.listening={deadline=now+12}
    end
    local function choose(name,now)
        opt.cancel()
        opt.key=name
        message(now,"Menu key set to "..opt.label())
        save(now)
    end
    -- Only read candidate keys while the user is actively rebinding in
    -- this panel. Ignore held keys on entry and suspend during Alt.
    function opt.capture(pc,now,edge)
        local l=opt.listening
        if not l then return end
        if now>=l.deadline or edge(pc,"Escape") then
            opt.cancel()
            message(now,"Menu key unchanged")
            return "cancelled"
        end
        if l.next and now<l.next then return "waiting" end
        l.next=now+.025
        for _,name in ipairs(supported) do
            local down=edge(pc,name)
            if l.ready and down then
                choose(name,now)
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
            return cursor and "Release Alt, then press a key" or "Press a key   /   Esc cancels"
        end
        if now<untilTime then return notice end
    end
    function opt.report()
        return ("controls=key %s sensitivity %s group %s save %s binding %s"):format(
            opt.key,opt.sensitivity(),opt.folded and "closed" or "open",storage,opt.listening and "yes" or "no")
    end
    return opt
end

end
api.controls=makeControls()(api)
local function makePointer()
-- Home uses the game's own exploration cursor. Native buttons receive the
-- press, so no global mouse hook, focus change or synthetic input is needed.
return function(api)
    local field,call=api.field,api.call
    local clicks,drags,mode=0,0,"idle"
    local fx,fy,hover
    local function origin(w,h)
        if fx then return fx*(w-374),fy*(h-api.panelHeight) end
        return w-398,math.max(18,(h-api.panelHeight)*.40)
    end
    local function bind(pc,root,panel,slot,new,place,scale,w,h)
        local closeId,foldId=#api.rows+1,#api.rows+2
        local slots,folded={},nil
        local visibility=UE.ESlateVisibility
        local through=visibility.HitTestInvisible
        local pass=field(visibility,"SelfHitTestInvisible")
        local shown=field(visibility,"Visible")
        local controls,enabled,pressed,drag=nil,false,nil,nil
        local x,y=origin(w,h)
        local function static(class,method,...)
            local fn=field(field(UE,class),method)
            if fn then
                local ok,v=pcall(fn,...)
                if ok then return v end
            end
        end
        local function position()
            -- GetMousePositionOnViewport is already in local Slate units.
            -- Apply our own drawing scale once, independent of screen DPI.
            local p=static("UWidgetLayoutLibrary","GetMousePositionOnViewport",pc)
            if not p then
                -- Convert desktop coordinates through the full-screen root,
                -- never through the moving title bar or raw monitor pixels.
                local screen=static("UWidgetLayoutLibrary","GetMousePositionOnPlatform")
                local geometry=screen and call(root,"GetCachedGeometry")
                if geometry then p=static("USlateBlueprintLibrary","AbsoluteToLocal",geometry,screen) end
            end
            local a,b=field(p,"X"),field(p,"Y")
            if type(a)=="number" and type(b)=="number" and math.abs(a)<1e5 and math.abs(b)<1e5 then
                return a/scale,b/scale
            end
        end
        local function create()
            assert(pass and shown and field(UE,"UButton"))
            local buttons={}
            for i=0,api.faster do
                local button=new(UE.UButton)
                assert(field(button,"IsPressed") and field(button,"IsHovered"))
                if field(button,"SetIsFocusable") then button:SetIsFocusable(false)
                elseif type(field(button,"IsFocusable"))=="boolean" then button.IsFocusable=false
                elseif type(field(button,"bIsFocusable"))=="boolean" then button.bIsFocusable=false
                else error("no nonfocusable button") end
                button:SetBackgroundColor(UE.FLinearColor(0,0,0,0))
                button:SetVisibility(visibility.Collapsed)
                local left,top,width,height=api.hitbox(i)
                slots[i]=place(panel,button,left,top,width,height,8)
                buttons[i]=button
            end
            controls=buttons
        end
        local function stop()
            root:SetVisibility(through)
            panel:SetVisibility(through)
            enabled,pressed,drag=false,nil,nil
            if controls then
                for i=0,api.faster do controls[i]:SetVisibility(visibility.Collapsed) end
            end
        end
        local function poll(cursor)
            if not cursor then
                if enabled then stop();mode="idle" end
                return
            end
            if not enabled or folded~=api.controls.folded then
                if not controls then create() end
                folded=api.controls.folded
                for i=0,api.faster do
                    local left,top=api.hitbox(i)
                    slots[i]:SetPosition(UE.FVector2D(left*scale,top*scale))
                    controls[i]:SetVisibility(api.hidden(i) and visibility.Collapsed or shown)
                end
                panel:SetVisibility(pass)
                root:SetVisibility(pass)
                enabled,mode=true,"ready"
            end
            if pressed==nil then
                for i=0,api.faster do
                    if not api.hidden(i) and controls[i]:IsPressed() then
                        pressed=i
                        if i==0 then
                            local ok,a,b=pcall(position)
                            if ok and a then drag={x=a-x,y=b-y}
                            else mode="no position" end
                        end
                        break
                    end
                end
            elseif not controls[pressed]:IsPressed() then
                local row=pressed
                pressed,drag=nil,nil
                if row>0 and controls[row]:IsHovered()==true then
                    clicks=clicks+1
                    return row==closeId and "close" or row==foldId and "fold" or row
                end
            elseif drag then
                local ok,a,b=pcall(position)
                if not ok or not a then drag=nil;mode="no position";return end
                local nx=math.min(w-374,math.max(0,a-drag.x))
                local ny=math.min(h-api.panelHeight,math.max(0,b-drag.y))
                if math.abs(nx-x)+math.abs(ny-y)<.5 then return end
                slot:SetPosition(UE.FVector2D(nx*scale,ny*scale))
                x,y=nx,ny
                fx,fy=x/(w-374),y/(h-api.panelHeight)
                if not drag.moved then drags=drags+1;drag.moved=true end
            end
        end
        local failed=false
        -- Query hover only when Home repaints. It never changes selection.
        hover=function()
            if enabled and not failed and not drag then
                for i=1,api.faster do
                    if not api.hidden(i) and call(controls[i],"IsHovered")==true then return i end
                end
            end
        end
        return function(cursor)
            if failed then return end
            local ok,row=pcall(poll,cursor)
            if ok then return row end
            -- A missing optional UMG binding must leave the panel transparent
            -- to input and the original keyboard controls available.
            failed,mode=true,"keyboard only"
            pcall(stop)
        end
    end
    return {origin=origin,bind=bind,hover=function() if hover then return hover() end end,
        clear=function() mode,hover="idle",nil end,
        report=function()return ("pointer=%s clicks=%d drags=%d"):format(mode,clicks,drags) end}
end

end
api.pointer=makePointer()
local function makeBody()
-- Single-session experiment. Only a MainBody/CharacterMesh already hidden
-- by CameraNear can participate. Never inspect assets or touch other actors.
return function(api)
    local call,field=api.call,api.field
    local wanted,showing=false,false
    local held,problem
    local starts,restores,refusals=0,0,0
    local skipped,skippedTotal=0,0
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
                return {mesh=mesh,name=name,idx=idx,n=n,op=op}
            end
        end
        return nil,"head not found"
    end
    local function sameRig(r)
        return owned(r.mesh,r.pawn) and call(r.mesh,"GetNumBones")==r.n
            and call(r.mesh,"GetBoneIndex",r.name)==r.idx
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
        call(m,"HideBoneByName",r.name,r.op)
        if call(m,"IsBoneHiddenByName",r.name)~=true then return fallback("head hide rejected") end
        r.hidden=true
        call(m,"SetHiddenInGame",false,false)
        if field(m,"bHiddenInGame")~=false then return fallback("body reveal rejected") end
        showing,starts,last=true,starts+1,"shown"
        skippedTotal=skippedTotal+skipped
        return true
    end
    local function sample(changed,pawn,cursor,entry)
        if showing then
            local m=held.mesh
            if changed[m]~=pawn or held.pawn~=pawn or not sameRig(held) then
                return fallback("owner or rig changed")
            end
            if not wanted then
                -- Hide the component before returning the head at eye level.
                call(m,"SetHiddenInGame",true,false)
                if field(m,"bHiddenInGame")~=true then return false end
                last="menu off"
                return restoreHead()
            end
            if field(m,"bHiddenInGame")~=false or call(m,"IsBoneHiddenByName",held.name)~=true then
                return fallback("visibility changed")
            end
        elseif wanted and not cursor then
            return start(changed,pawn,entry)
        end
        return true
    end
    local function finish()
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
        status=status,sample=sample,finish=finish,
        pendingRestore=function()return held~=nil end,
        shown=function()return showing end,
        report=function()
            return ("show body=%s starts=%d restored=%d refusals=%d last=%s skipped=%d total=%d"):format(
                showing and "On" or held and "Check" or wanted and "Pending" or "Off",
                starts,restores,refusals,last,skipped,skippedTotal)
        end
    }
end

end
api.body=makeBody()(api)
local function makeNear()
-- Local visibility policy for a confirmed eye view. The optional preview
-- may borrow one hidden mesh, but the original restore ledger stays here.
-- The view actor is a camera proxy, so owner-only visibility is unreliable.
return function(api)
    local field,call=api.field,api.call
    local changed={}
    local entry
    local owner,active,disabled=nil,false,false
    local starts,restores,count,peak,retries=0,0,0,0,0
    local phase,last="waiting","none"
    local motion,topSpeed,holds,retained="outside",0,0,false
    local candidates="eye candidates=unmeasured"
    local function classify(eligible)
        -- Count only components that actually participate in this eye view.
        -- The main mesh may include a face. Never infer that it is safe to
        -- reveal from a name alone. Do not retain labels or read mesh assets.
        local main,separate,other=0,0,0
        local parts={excluded={}}
        for mesh in pairs(eligible) do
            local label=api.meshLabel(mesh)
            local body,name=api.bodyPart(label)
            if not body then
                other=other+1
                parts.excluded[mesh]=true
            else
                local stem=name:gsub("_",""):gsub("%d+$","")
                if stem=="charactermesh" or stem=="mainbody" or stem=="mainbodymesh" then
                    main=main+1
                    parts.main=mesh
                else separate=separate+1 end
            end
        end
        if main==1 then entry=parts end
        return ("eye candidates=main %d other body %d excluded %d"):format(main,separate,other)
    end
    local function valid(obj) return call(obj,"IsValid")==true end
    local function restore()
        active,retained,motion=false,false,"outside"
        entry=nil
        local headReady=api.body.finish()
        for mesh,who in pairs(changed) do
            -- A removed component or a new owner must never receive our
            -- restore. Do not propagate visibility to attached children.
            if not valid(mesh) or not valid(who) or call(mesh,"GetOwner")~=who then
                changed[mesh]=nil
            else
                if field(mesh,"bHiddenInGame")==true then call(mesh,"SetHiddenInGame",false,false) end
                if field(mesh,"bHiddenInGame")==false then
                    changed[mesh]=nil
                    restores=restores+1
                end
            end
        end
        if next(changed) or not headReady then
            disabled=true
            count=0
            for _ in pairs(changed) do count=count+1 end
            phase="restore pending"
            return
        end
        owner,count=nil,0
        phase=disabled and "disabled" or "outside"
    end
    local function leave(why)
        if owner then last=why end
        restore()
    end
    local function retry()
        if not active and (next(changed) or api.body.pendingRestore()) and retries<3 then
            retries=retries+1
            restore()
        end
    end
    local function hide(pawn)
        local kind=api.cls("UMeshComponent")
        local list=kind and call(pawn,"K2_GetComponentsByClass",kind)
        local n=list and api.size(list)
        if type(n)~="number" or n<1 or n>32 or n%1~=0 then return "mesh list unavailable" end
        local eligible={}
        for i=1,n do
            local mesh=api.item(list,i)
            local visible=field(mesh,"bVisible")
            if visible==nil then visible=call(mesh,"IsVisible") end
            if valid(mesh) and call(mesh,"GetOwner")==pawn and field(mesh,"bHiddenInGame")==false
                and field(mesh,"bOwnerNoSee")==false and visible==true then
                if not field(mesh,"SetHiddenInGame") then return "setter unavailable" end
                eligible[mesh]=pawn
            end
        end
        if not next(eligible) then return "no visible local meshes" end
        owner=pawn
        for mesh,who in pairs(eligible) do
            changed[mesh]=who
            call(mesh,"SetHiddenInGame",true,false)
            if field(mesh,"bHiddenInGame")~=true then return "hide rejected" end
            count=count+1
        end
        local sampled,counts=pcall(classify,eligible)
        candidates=sampled and counts or "eye candidates=unavailable"
        active,phase,last=true,"eye view","entered"
        peak=math.max(count,peak)
        starts=starts+1
    end
    local function guard(o,v,cursor)
        local state=field(field(UE,"EWorldState"),"EWS_Normal")
        if not state or call(_SP.WorldStateSystem,"GetCurrentWorldState")~=state
            or _SP.GetWorld()~=o.world then return "world" end
        if not valid(o.pawn) or call(o.pc,"IsLocalController")~=true
            or field(o.pc,"Pawn")~=o.pawn then return "pawn" end
        local actorWorld=call(o.pawn,"GetWorld")
        if actorWorld and actorWorld~=o.world then return "owner world" end
        if field(o.pc,"bCinematicMode") or (field(o.pc,"bShowMouseCursor") and not cursor)
            or call(o.cam,"IsObserveCameraActive")~=false or field(o.cam,"bDialogueCameraActive")
            or call(o.pawn,"IsAiming")==true then return "special camera" end
        if not valid(o.manager) or field(o.manager,"PCOwner")~=o.pc
            or v.route~="proxy" or not valid(o.target) or o.route~="registry" then return "view guard" end
    end
    local function atEye(v)
        -- The origin can still describe the underlying third-person shot.
        -- Check the final camera relative to the local pawn instead.
        return v.collision~="true" and v.fov and math.abs(v.fov-90)<=6
            and v.back and math.abs(v.back)<=(active and 55 or 32)
            and v.lateral and math.abs(v.lateral)<=20 and v.rise and math.abs(v.rise-60)<=32
    end
    local function sample(o,cursor)
        if disabled then return end
        -- Cursor retention is a continuation only. Never start hiding a
        -- different pawn or acquire any new meshes while out of focus.
        if cursor and (not active or owner~=o.pawn) then
            if owner then leave("cursor handoff") end
            return
        end
        if owner and owner~=o.pawn then leave("changed pawn");return end
        if cursor and not retained then holds=holds+1 end
        retained=cursor==true
        motion=cursor and "cursor" or "unmeasured"
        local speed
        if not cursor then
            local velocity=call(o.pawn,"GetVelocity")
            local x,y=field(velocity,"X"),field(velocity,"Y")
            if type(x)=="number" and type(y)=="number" and math.abs(x)<100000 and math.abs(y)<100000 then
                speed=math.sqrt(x*x+y*y)
                motion=speed>3 and "moving" or "idle"
                topSpeed=math.max(topSpeed,speed)
            end
        end
        if active then
            local safe,ok=pcall(api.body.sample,changed,owner,cursor,entry)
            if not safe or not ok then leave("body guard") end
            return speed
        end
        local ok,why=pcall(hide,o.pawn)
        if not ok or why then
            disabled=true
            last=ok and why or "mesh error"
            restore()
        end
        return speed
    end
    return {
        sample=sample,leave=leave,retry=retry,
        guard=guard,atEye=atEye,available=function() return not disabled end,
        candidates=function() return candidates end,
        active=function() return active end,
        motion=function()
            return ("eye motion=%s peak speed=%.1f cursor holds=%d"):format(motion,topSpeed,holds)
        end,
        report=function()
            return ("first person=%s starts=%d hidden=%d peak=%d restored=%d retries=%d last=%s"):format(
                phase,starts,count-(entry and entry.skipped or 0)-(api.body.shown() and 1 or 0),
                peak,restores,retries,last)
        end
    }
end

end
api.near=makeNear()(api)
local function makeZoom()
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
    -- The classic presets use finer steps up close. Round in the travel
    -- direction so changing the setting never moves the lens by itself.
    local function tuned(shot,room,steps,level)
        local min,max=room and 120 or 100,room and 180 or 800
        local direction=steps>0 and 1 or -1
        local length=shot.length
        local origin=room and 120 or 200
        for _=1,math.abs(steps) do
            local far=length>200 or (length==200 and direction>0)
            local unit=(room and 2 or far and 20 or 10)*2^(level-1)
            local position=(length-origin)/unit
            local nextIndex=direction>0 and math.floor(position+.0001)+1 or math.ceil(position-.0001)-1
            length=math.max(min,math.min(max,origin+nextIndex*unit))
        end
        if math.abs(length-shot.length)<.001 then return shot,length==max end
        local angle=room and 80 or 60+30*(length-100)/700
        return {length=length,fov=angle,x=shot.x,y=shot.y,z=shot.z,actor=shot.actor,tuned=true},length==max
    end
    local function advance(shot,room,steps,level)
        if level and level>0 and steps~=0 then return tuned(shot,room,steps,level) end
        local wide=room and 10 or 5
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
    return {poll=poll,reset=reset,stop=stop,advance=advance,phase=function()
        return ("wheel sampler=%s frames %d recovered %d paired %d stale %d"):format(
            phase,ticks,caught,paired,invalid)
    end,regular=function()
        return ("regular wheel=in %d out %d recovered %d frames %d"):format(
            normal.inward,normal.outward,normal.recovered,normal.frames)
    end,report=function()
        return ("wheel input=pulses %d extra %d duplicates %d last %s"):format(pulses,extra,duplicates,latest)
    end}
end

end
api.zoom=makeZoom()(api)
local function makeMode()
-- One owned camera request at a time. Never edit the game's origin, input
-- flags or zoom maps. A wheel return may need a separate third-person shot.
return function(api)
    local call,field,near=api.call,api.field,api.near
    local wheelExit=true
    local dial
    local tuning={close=0,custom=0,shoulder=0}
    local pending,owned,blocked,returning,prior,door
    local zoom={state="idle",fixes=0,released=0,steps=0}
    local shoulder={wanted=false,starts=0,stops=0,last="centered"}
    local crossing={kept=0,restarts=0,resumed=0,last="none"}
    local blends={wheel=0,shoulder=0,frames=0,manual=0}
    local function mix(a,b,u) return a+(b-a)*u end
    local function smooth(blend,now,seconds)
        -- Count visible time only. A long background frame or delayed
        -- camera response must never jump directly to the destination.
        blend.time=(blend.time or 0)+math.max(0,math.min(.05,now-blend.last))
        blend.last=now
        local u=math.min(1,blend.time/seconds)
        return u*u*(3-2*u)
    end
    -- Both on-foot presets use the same lateral distance. The default socket
    -- heights can differ even on the same pawn at opposite sides of a door.
    local function offset() return shoulder.wanted and 32 or 0 end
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
        if call(r.system,"StopStateEntryPointModify",r.handle)==true then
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
    local function exit(why,failed)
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
        if not t.indoor and math.abs(t.shot.length-800)<.01 and math.abs(t.shot.fov-90)<.1 then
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
                   indoor=r.indoor,allow=why=="wheel" or r.carried,manual=why=="menu" and wheelExit}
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
            if shoulder.wanted and owned.confirmed and owned.context==o then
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
        b.bActorOffsetOverride=not shot or actor~=nil
        if not shot then b.ActorOffset=UE.FVector(0,0,60)
        elseif actor then b.ActorOffset=UE.FVector(actor.x,actor.y,actor.z) end
        b.bSocketOffsetOverride=true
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
        if cfg.bZoomResetEnabled~=false or not check.bSocketOffsetOverride then return end
        if side then
            if check.bSpringArmLengthOverride~=false or check.bCameraFOVOverride~=false then return end
        elseif not (check.bSpringArmLengthOverride and math.abs(check.SpringArmLength-length)<.001
            and check.bCameraFOVOverride and math.abs(check.CameraFOV-fov)<.001) then return end
        if shot then
            if not matches(check.SocketOffset,shot.x,amount) or math.abs(check.SocketOffset.Z-shot.z)>.001
                or check.bActorOffsetOverride~=(actor~=nil) or (actor and (not matches(check.ActorOffset,actor.x,actor.y)
                or math.abs(check.ActorOffset.Z-actor.z)>.001)) then return end
        elseif not (check.bActorOffsetOverride and check.ActorOffset.Z==60 and check.SocketOffset.Y==0) then return end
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
    local function horizontalConfig(o,yaw)
        local origin=field(field(o.sys,"CoreModule"),"OriginCameraBoneInfo")
        local target=field(origin,"TargetOffset")
        if not target or not matches(target,0,0) or math.abs(target.Z)>.001 then return end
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
    local function request(o,now,indoor,shot,correction,carried,side,prepared)
        local sys=o.sys
        local function reject(why)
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
        local amount=(target or prepared) and offset() or 0
        local ok,cfg,limits=true,prepared
        if not cfg then ok,cfg,limits=pcall(config,false,target,side,amount) end
        -- A binding that cannot round-trip both vectors gets a new clean
        -- struct with both angle overrides disabled. Only submit one handle.
        if not ok or not cfg then ok,cfg,limits=pcall(config,true,target,side,amount) end
        if not ok or not cfg then return reject("config binding") end
        if not correction and not side then attempts=attempts+1 end
        -- Lowest tag and priority. Do not compete with skill or film cameras.
        local success,handle=pcall(function()
            return sys:EnableStateEntryPointModify(ep,tag,cfg,0)
        end)
        if not success then return reject("request rejected") end
        if type(handle)~="userdata" and type(handle)~="table" then
            failures=failures+1
            endReturn("no release handle")
            return lock("no release handle")
        end
        owned={handle=handle,system=sys,context=o,started=now,now=now,tries=0,
               indoor=indoor,shot=shot,correction=correction,carried=carried,side=side,offset=amount}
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
        accepted=accepted+1
        if indoor then roomStarts=roomStarts+1 end
        look={limits=limits,view={},control={}}
        status("Starting","Waiting for the eye view","waiting for eye")
    end
    -- Use the measured spring arm, never the projected distance behind the
    -- pawn. The latter changes with pitch and collision. Copy only numbers.
    local function capture(o,b,v,indoor,fromSide)
        local sideOK=math.abs(b.y)<.5 or (fromSide and math.abs(b.y-offset())<.5)
        if not (b.length>=(indoor and 119.9 or 99.9) and b.length<=(indoor and 180.1 or 800.1)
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
        -- penultimate stop qualifies for the short zoom handoff.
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
        back(why,now)
        if owned or blocked or not shoulder.wanted then return end
        if why=="menu" then tuning.shoulder=tuning.shoulder+1 end
        if returning and r.carried then
            checkWideReturn(returning)
            request(o,now,indoor,shot,true)
            if why=="wheel" and owned and owned.correction then
                sideStats.held=sideStats.held+1
            end
        else
            endReturn("shoulder")
            if shot then request(o,now,indoor,{x=shot.x,z=shot.z},false,false,true)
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
    local function step(o,t,now)
        if t.target==false then return exit("next scroll") end
        local goal,wide=t.target or t.shot,t.wide
        t.target,t.wide=nil,nil
        if goal~=t.shot then
            t.landing,t.landed=nil,nil
            if not t.indoor then
                local a=t.anchor
                local target=o.wideSystem==o.sys and o.widePose
                if target and a.length<799.99 then
                    pivot(goal,a,target,math.max(0,math.min(1,(goal.length-a.length)/(800-a.length))))
                else pivot(goal,a,a,0) end
                if wide then wideStats.pose=target and "learned" or "saved" end
            end
            t.shot=goal
            zoom.saved,zoom.steps=goal.length,zoom.steps+1
            t.blend={from=owned.shot,last=t.blend and t.blend.last or now,wide=wide,
                     duration=math.min(.32,.16+math.abs(goal.length-owned.shot.length)*.0004)}
            if wide and not t.indoor then t.blend.duration=math.max(.27,t.blend.duration) end
            blends.wheel=blends.wheel+1
        end
        local shot=t.shot
        local b=t.blend
        if b then
            local u=smooth(b,now,b.duration)
            if u<1 then
                zoom.state="blending"
                if u==0 then return end
                shot=pivot({length=mix(b.from.length,shot.length,u),
                            fov=mix(b.from.fov,shot.fov,u)},b.from,shot,u)
            else
                t.blend=nil
                if b.wide and t.indoor then return exit("next scroll") end
                if b.wide then t.landing=true end
            end
        elseif owned.offset==offset() then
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
        request(o,now,t.indoor,shot,true)
    end
    local function compare(o,body,v,now,cursor)
        local t=returning
        local expected=owned and owned.shot or t.shot
        local delta=body.length-expected.length
        zoom.current=body.length
        local match=math.abs(delta)<.01 and type(v.fov)=="number" and math.abs(v.fov-expected.fov)<.25
        if owned then
            if cursor then
                if t.blend then t.blend.last=now end
                if t.landing then t.quiet,t.checked=0,nil end
            end
            if match then
                owned.confirmed=true
                zoom.state="held"
                if not cursor and (t.target~=nil or t.blend or t.landing or owned.offset~=offset()) then
                    if v.collision=="true" then return exit("collision") end
                    return step(o,t,now)
                end
            elseif owned.confirmed or now-owned.started>=1.25 then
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
            and (math.abs(b.y)<.5 or (h.source=="third" and math.abs(b.y-offset())<.5))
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
        local ok,cfg=pcall(horizontalConfig,o,yaw)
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
                shot=capture(o,body,v,indoor,fresh)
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
    local function waitForRoom(r,indoor,now,awaitFlag)
        -- If the proxy actually leaves the eye, restore visibility NOW.
        -- Reacquire only after two safe samples from the same world and pawn.
        local resume={context=r.context,system=r.system,indoor=indoor,started=now,
                      preview=api.body.shown(),shots=r.shots,awaitFlag=awaitFlag}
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
            if now-d.started>.30 then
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
        local shot=capture(o,body,v,indoor)
        if not shot or (indoor and math.abs(v.fov-80)>1) then d.length=nil;return end
        local priorLength=d.length
        d.length=shot.length
        if not priorLength or math.abs(priorLength-shot.length)>.5 then return end
        door=nil
        crossing.restarts,crossing.last=crossing.restarts+1,"restarting"
        request(o,now,indoor,shot,false)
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
            if indoor or d.delta<=0 or math.abs(body.length-100)>.01 then return end
            if now-d.start<.055 then dial=d;return true end
        elseif o.native and o.native.system==o.sys and o.native.indoor==indoor
            and now-o.native.time<.4 then
            shot=o.native.shot
        end
        local target,wide=api.zoom.advance(shot,indoor,d.delta,d.level)
        if not target or target==shot then return end
        local t={context=o,system=o.sys,indoor=indoor,started=now,shot=shot,anchor=shot,target=target,wide=wide}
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
    local function sample(o,body,v,now,cursor)
        if blocked or (owned and owned.stopping) then return end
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
        if not regular or cursor or not custom then o.native=nil end
        if not regular or cursor or o.mode~="foot" then dial=nil end
        if passive and (not shoulder.wanted or o.mode~="foot" or cursor) and not dial and not custom then return end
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
                if (r or returning) and not (r and r.side) and (r or returning).indoor~=indoor then
                    if r and r.confirmed and not r.correction and not r.side and not r.notch then
                        -- Both areas accept VELOCITY_EXPLORE. If the same eye
                        -- is still live, keep its handle and visibility ledger.
                        r.shots=r.shots or {}
                        r.shots[r.indoor]=r.shot
                        if not near.atEye(v) then return waitForRoom(r,indoor,now) end
                        r.indoor,r.shot,r.carried=indoor,r.shots[indoor],false
                        r.crossed=now
                        crossing.kept,crossing.last=crossing.kept+1,area
                        look.limits=area
                        status("On",indoor and "First person   /   Indoors" or "First person   /   Outdoors","doorway")
                    elseif r and r.correction and shoulder.wanted and r.offset>0 and not cursor
                        and v.collision~="true" and math.abs(body.x)<=.5 and math.abs(body.z)<100 then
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
            prior=nil
            dial,o.native=nil,nil
            if passive then return end
            if r or returning or door then return exit(rejected) end
            return unavailable(rejected)
        end
        if door then return resumeRoom(o,body,v,now,cursor,indoor) end
        if regular then
            if dial and adjust(o,body,v,now,cursor,indoor) then return end
            if custom and not cursor and v.collision~="true" then
                local shot=capture(o,body,v,indoor,shoulder.wanted)
                local expected=indoor and 80 or 60+30*(body.length-100)/700
                if shot and math.abs(shot.fov-expected)<.5 then
                    o.native={system=o.sys,time=now,indoor=indoor,shot=shot}
                else o.native=nil end
            else o.native=nil end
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
        if r.wideExit then
            if cursor or not near.atEye(v) then return back("wheel",now) end
            return shoulderReturn(o,r,now,indoor,"wheel")
        end
        if r.menuExit and not cursor and near.atEye(v) then
            if v.collision=="true" then return exit("collision") end
            return shoulderReturn(o,r,now,indoor,"menu")
        end
        if not r.confirmed then after=reading(body,v) end
        if not near.atEye(v) or (cursor and not r.confirmed) then
            if r.confirmed then
                if r.notch then return back("wheel",now) end
                if r.crossed and now-r.crossed<=.65 then return waitForRoom(r,indoor,now) end
                departure=reading(body,v)
                -- Some blends move the lens before the area flag flips.
                -- Show the model immediately. No retry without a real flip.
                local possibleRoom=not indoor and body.length>=119.9 and body.length<=180.1
                    and type(v.fov)=="number" and math.abs(v.fov-80)<=1
                local possibleStreet=indoor and body.length>=99.9 and body.length<=800.1
                if not cursor and (possibleRoom or possibleStreet) then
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
        local speed=near.sample(o,cursor)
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
        if not r.confirmed then
            r.confirmed=true
            confirmed=confirmed+1
            if indoor then roomEyes=roomEyes+1 end
            if r.reentry then
                crossing.resumed,crossing.last=crossing.resumed+1,"resumed"
                if r.restorePreview then api.body.toggle(true) end
            end
            status("On",indoor and "First person   /   Indoors" or "First person   /   Outdoors","eye confirmed")
        end
    end
    local function wheel(direction,now,source,count,regular)
        if direction and count==0 then return end
        if direction then wideStats.pulses=wideStats.pulses+1 end
        if regular and direction and not blocked and not returning and not pending and not door
            and (not owned or (owned.side and not owned.stopping)) then
            local level=api.controls.level
            if level~=0 or direction=="out" then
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
                    if not t.indoor then trackWheel(t,delta) end
                    -- Clamp each pulse at the requested destination before
                    -- accepting the next one. Excess steps at either limit
                    -- cannot cancel a quick reversal between camera samples.
                    if t.target~=false then
                        local target,wide=api.zoom.advance(t.target or t.shot,t.indoor,delta,api.controls.level)
                        t.target,t.wide=target or false,wide
                    end
                else exit("next scroll") end
            end
        elseif owned and owned.notch then
            -- Keep the first-person request for the input frame. Neither
            -- clear player input nor send a synthetic compensating notch.
            local signal=owned.notch
            -- At the native outdoor ceiling an outward notch cannot move
            -- zoom. Waiting for the matched-zoom timeout shows the centered
            -- view for .55 s. Swap on this tick's validated camera sample.
            -- A carried correction can still have outstanding native travel.
            -- Keep that hold rather than exposing the underlying zoom.
            local shot=owned.shot
            if shoulder.wanted and owned.confirmed and not owned.indoor
                and shot and math.abs(shot.length-800)<.01 and math.abs(shot.fov-90)<.1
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
    return {
        toggle=toggle,sample=sample,exit=exit,wheel=wheel,
        flipShoulder=function()
            shoulder.wanted=not shoulder.wanted
            shoulder.last=shoulder.wanted and "selected" or "centered"
        end,
        shoulder=function()
            if not shoulder.wanted then
                if shoulder.last~="centered" then return "Off","Shoulder view unavailable" end
                return "Off","Right shoulder on foot"
            end
            if owned and not owned.stopping and owned.offset~=0 then
                return "On","Switch off to center"
            end
            return "On","For third person on foot"
        end,
        sideReport=function()
            return ("shoulder=%s offset=%.1f starts=%d released=%d last=%s"):format(
                shoulder.wanted and "On" or "Off",owned and owned.offset or 0,
                shoulder.starts,shoulder.stops,shoulder.last)
        end,
        needsShoulder=function() return shoulder.wanted and not (owned or pending or blocked or returning or door) end,
        targetActive=function(o)
            return owned and owned.horizontal and owned.context==o and not owned.stopping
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
            return ("camera blends=zoom %d shoulder %d updates %d manual restores %d"):format(
                blends.wheel,blends.shoulder,blends.frames,blends.manual)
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
            return ("doorway=kept %d retries %d resumed %d last %s"):format(
                crossing.kept,crossing.restarts,crossing.resumed,crossing.last)
        end,
        scroll=function() return wheelExit end,
        flipScroll=function() wheelExit=not wheelExit end,
        status=function() return state,detail end,
        tuning=function()
            return ("zoom tuning=close %d custom %d shoulder returns %d"):format(
                tuning.close,tuning.custom,tuning.shoulder)
        end,
        pending=function() return pending~=nil or dial~=nil or (owned and (owned.menuExit or owned.wideExit)) end,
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
        -- Check the first few frames of the transition without waiting for
        -- the regular survey poll. Return to the stable eye rate immediately.
        interval=function(now)
            if returning and not owned then return .015 end
            if owned and returning and (returning.blend or returning.target~=nil) then
                if returning.blend and returning.blend.wide and not returning.indoor then return .015 end
                return .032
            end
            if owned and (not owned.confirmed or owned.context.switch) and now-owned.started<.15 then return 0 end
            return .04
        end,
        zoom=function()
            local function num(v) return v and ("%.3f"):format(v) or "-" end
            return ("zoom return=%s saved=%s measured=%s drift=%s fixes=%d released=%d steps=%d"):format(
                zoom.state,num(zoom.saved),num(zoom.current),num(zoom.drift),zoom.fixes,zoom.released,zoom.steps)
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

end
api.mode=makeMode()(api)
local tools=makeTools()(api,makeHome()(api))
local observer, finish=makeObserver()(api,tools)
local update,stop=Nav.OnCoreTick,Nav.OnUnInitialize
function Nav:OnCoreTick(dt)
    update(self,dt)

    local cursor = holdingCursor and field(player, "bShowMouseCursor") == true
    local blocked = opening or (not cursor and (holdingCursor or field(player, "bShowMouseCursor")))
    observer(dt,blocked and "UI" or stage,profile,player,pawn,camera,cursor)
end
function Nav:OnUnInitialize(...)
    pcall(finish)
    return stop(self,...)
end
end
return Nav
