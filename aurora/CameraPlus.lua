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
        local s=math.min(1.2,w/620,h/(api.panelHeight+36))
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
        -- Build once. Only the selected tab and its active hit boxes show.
        local layer=panel
        local function box(x,y,width,height,c,z)
            local shape=new(UE.UImage)
            shape:SetColorAndOpacity(c)
            return shape,place(layer,shape,x,y,width,height,z or 1)
        end
        local function text(x,y,width,size,c)
            local item=new(UE.UTextBlock)
            local font=item.Font
            font.Size=math.floor(size*.75*s+.5)
            item:SetFont(font)
            local tint=UE.FSlateColor()
            tint.SpecifiedColor=c
            item:SetColorAndOpacity(tint)
            place(layer,item,x,y,width,size+10,5)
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
        text(182,23,106,12,dim)("V6.19.0")
        local closeBox=box(327,15,30,30,tile)
        text(336,19,21,17,white)("X")
        local mode=text(18,54,78,14,mint)
        box(97,55,1,16,line)
        local info=text(109,54,253,14,dim)
        local tabs,rules,pages={},{},{}
        for i,name in ipairs(api.tabs) do
            local x,y,width,height=api.hitbox(api.faster+i)
            tabs[i]=box(x,y,width,height,tile)
            rules[i]=box(x,y+height-2,width,2,line,2)
            text(x+(i==1 and 58 or 40),y+6,width-60,15,white)(name)
            pages[i]=new(UE.UCanvasPanel)
            place(panel,pages[i],0,0,374,api.panelHeight,3)
            pages[i]:SetVisibility(UE.ESlateVisibility.Collapsed)
        end
        local branch=new(UE.UCanvasPanel)
        place(pages[2],branch,0,0,374,api.panelHeight,3)
        layer=pages[2]
        local foldIcon=text(27,api.rowY[1]+4,22,22,mint)
        local rows,values,titles,labels,switches,knobs={},{},{},{},{},{}
        local names=api.rows
        local arrows={}
        for i=1,#names do
            local x,y,width,height=16,api.rowY[i],342,36
            local child=api.pageOf[i]==2 and i~=1
            layer=child and branch or pages[api.pageOf[i]]
            rows[i]=box(x,y,width,height,tile)
            if child then box(33,y,2,36,mint,2) end
            titles[i],labels[i]=text(i==1 and 48 or child and 43 or 25,y+7,i==1 and 114 or 197,i==1 and 16 or 17,white)
            if i==1 then
                box(162,y+7,105,22,warn,2)
                text(169,y+11,98,11,gold)("EXPERIMENTAL")
            end
            if (i>=5 and i<=7) or i==9 or i==10 then
                if i==5 or i==9 or i==10 then
                    local lower=i==5 and api.slower or api.lower+(i-9)*3
                    local left=api.hitbox(lower)
                    local right=api.hitbox(lower+2)
                    arrows[lower]=box(left+3,y+4,30,28,navy,2)
                    arrows[lower+2]=box(right+3,y+4,30,28,navy,2)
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
        layer=new(UE.UCanvasPanel)
        local lower=place(panel,layer,0,0,374,api.panelHeight,3)
        local footer=api.panelHeight-75
        local count=text(18,footer,50,14,mint)
        local note=text(67,footer,295,14,white)
        box(17,footer+24,340,1,line)
        text(18,footer+31,340,13,mint)("PgUp/PgDn   Tabs      Hold Alt to click or drag")
        local function keycap(x,width,key,action)
            box(x,footer+51,width,19,tile)
            local write=text(x+6,footer+52,width-6,12,white)
            write(key)
            text(x+width+6,footer+51,54,13,dim)(action)
            return write
        end
        keycap(18,70,"Up/Down","Select")
        keycap(149,48,"Right","Apply")
        local menuKey=keycap(247,59,controls.label(),"Close")
        mouse=pointer.bind(pc,container,panel,panelSlot,new,place,s,w/s,h/s)
        local previous,over,shown,folded,page=nil,nil,{},nil,nil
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
        local seatNames={[4]="Seat framing",[5]="Seat distance",[9]="Seat height",[10]="Seat side"}
        local wasSeated
        paint=function(index,state,details,status,first,scroll,preview,shoulder,seated)
            if seated~=wasSeated then previous,wasSeated=nil,seated end
            local hot=pointer.hover()
            local hoverRow=hot
            if hot==#names+2 then hoverRow=1
            elseif hot and hot>=api.slower and hot<=api.faster then hoverRow=5
            elseif hot and hot>=api.lower then hoverRow=hot>api.raise and 10 or 9 end
            if folded~=controls.folded or page~=api.tab() then
                folded,page=controls.folded,api.tab()
                for i,p in ipairs(pages) do
                    p:SetVisibility(i==page and UE.ESlateVisibility.HitTestInvisible or UE.ESlateVisibility.Collapsed)
                end
                local shift=(8-(page==2 and folded and 1 or #api.pages[page]))*40
                branch:SetVisibility(folded and UE.ESlateVisibility.Collapsed or UE.ESlateVisibility.HitTestInvisible)
                lower:SetPosition(UE.FVector2D(0,-shift*s))
                background:SetSize(UE.FVector2D(374*s,(api.panelHeight-shift)*s))
                foldIcon(folded and "+" or "-")
                previous=nil
            end
            if previous~=index or over~=hot then
                for i,t in ipairs(tabs) do
                    t:SetColorAndOpacity(i==page and active or hot==api.faster+i and hover or tile)
                    rules[i]:SetColorAndOpacity(i==page and mint or line)
                end
                for i,v in ipairs(rows) do
                    v:SetColorAndOpacity(i==index and active or i==hoverRow and hover or tile)
                    titles[i]((i==index and ">  " or "    ")..(seated and seatNames[i] or names[i]))
                end
                closeBox:SetColorAndOpacity(hot==#names+1 and active or tile)
                for id,arrow in pairs(arrows) do
                    arrow:SetColorAndOpacity(hot==id and hover or navy)
                end
                count(api.lineOf[index].." / "..(page==2 and folded and 1 or #api.pages[page]))
                previous,over=index,hot
            end
            mode(state)
            info(details)
            set(1,first)
            set(2,scroll)
            set(3,preview)
            local v=seated and api.seat.values
            set(4,seated and (v and "On" or "Off") or shoulder)
            set(5,seated and (v and ("%.0f"):format(v.distance) or "-") or controls.sensitivity())
            local listen=controls.listening
            set(6,listen and not listen.shoulder and not listen.indoor and "Press key" or controls.label())
            set(7,listen and listen.shoulder and "Press key" or controls.shoulderLabel())
            set(8,controls.extended and "On" or "Off")
            local height=seated and (v and v.height or 0) or controls.lift
            local width=seated and (v and v.side or 0) or controls.width
            set(9,height==0 and "0" or ("%+d"):format(height))
            set(10,width==0 and "0" or ("%+d"):format(width))
            set(11,listen and listen.indoor and "Press key" or controls.indoor and "On" or "Off")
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
    local navigation={"Up","Down","Left","Right","PageUp","PageDown"}
    local function navigate(pc)
        local action
        for _,k in ipairs(navigation) do
            if k~=controls.key and k~=controls.shoulder and k~=controls.indoorKey and edge(pc,k) and not action then
                action=k
            end
        end
        return action
    end
    local function poll(pc,now,cursor)
        if not pc then hide("inactive");return end
        if controller and controller~=pc then hide("controller") end
        controls.load()
        if cursor then
            -- Continue only an existing panel. The UI gets the wheel and
            -- keyboard. Re-arm key edges on return to prevent a phantom mark.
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
        local shoulder=controls.shoulder and edge(pc,controls.shoulder)
        local indoor=controls.indoorKey and edge(pc,controls.indoorKey)
        if controls.resetHeld(held.Home,now) then
            held={}
            wanted,retry,failures,reason=true,0,0,"requested"
        elseif pressed then
            wanted=not wanted
            if not wanted then hide("Home");return "close" end
            retry,failures,reason=0,0,"requested"
        elseif indoor then
            return "indoorZoom"
        elseif shoulder then
            return "shoulder"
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
                    navigate(pc)
                    return "open"
                end
                attempts[#attempts+1]=step
                close()
            end
            last="unavailable "..table.concat(attempts,"/")
            failed(now)
        elseif paint then
            return navigate(pc)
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
    local context,index,nextPaint=nil,4,0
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
            and valid(chair.sys) and api.stationary(chair)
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
            or dt>.35 or not o.sampleTime
            or (not api.pauseKind and now-o.sampleTime>.25) or o.collision=="true" then return nil,"context" end
        local states=field(UE,"EWorldState")
        local state=call(field(_SP,"WorldStateSystem"),"GetCurrentWorldState")
        if state==nil then return nil,"unavailable" end
        local focus=state==field(states,"EWS_Focus")
        -- Tick 9849 in prior testing lost the cursor one tick before leaving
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
    -- component sample on its normal schedule. Never reuse a pawn, camera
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
        -- slow component sample. Do not retain the previous camera object.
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
        o.frameBody,o.frameView,o.sampleTime=body,v,now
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
              "Shoulder key","Extended zoom","Camera height","Shoulder offset","Indoor zoom"}
    -- IDs stay stable for diagnostics. Tab order drives both drawing and
    -- navigation, including the wrap from the last row to the next page.
    api.tabs={"Camera","First person"}
    api.pages={{4,5,6,7,8,9,10,11},{1,2,3}}
    api.panelHeight=528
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
        if i>api.raise then i=10 elseif i>=api.lower then i=9 elseif i==#api.rows+2 then i=1 elseif i>=slower and i<=faster then i=5 end
        return api.pageOf[i]~=nil and (api.pageOf[i]~=api.tab() or folded(i))
    end
    api.hitbox=function(i)
        if i==0 then return 0,0,320,58 end
        if i==#api.rows+1 then return 322,10,40,40 end
        if i==#api.rows+2 then return 16,api.rowY[1],34,36 end
        if i==1 then return 50,api.rowY[1],308,36 end
        if i>faster and i<=tabsEnd then return 16+(i-faster-1)*173,80,169,34 end
        local y=api.rowY[i>api.raise and 10 or i>=api.lower and 9 or i>=slower and 5 or i]
        if i>=api.lower then i=slower+(i-api.lower)%3 end
        if i==5 or i==9 or i==10 then return 16,y,206,36 end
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
        return row==1 or row==3 or row==4
    end
    local function update(pc,now,cursor,seated)
        local action=ui.poll(pc,now,cursor)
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
            index=action>api.raise and 10 or 9
            action=part==0 and "Left" or part==2 and "Right" or "Reset"
        elseif action==slower or action==value or action==faster then
            index,action=5,action==slower and "Left" or "Right"
        elseif type(action)=="number" and action>=1 and action<=#api.rows and not api.hidden(action) then
            index=action
            action="Right"
        end
        -- Reuse the three numeric controls without touching saved walking
        -- settings. Enabling framing and adjusting a value are separate.
        if seated and (index==4 or index==5 or index==9 or index==10)
            and (action=="Left" or action=="Right" or action=="Reset") then
            if index~=4 or action=="Right" or action=="Left" then
                api.seat.edit(chair,now,index,action=="Reset" and 0 or action=="Right" and 1 or -1)
            end
            nextPaint=0
            action=nil
        end
        if seated and action=="Right" and needsStanding(index) then action=nil end
        if action=="fold" or (action=="Left" and index==1) then
            controls.folded=not controls.folded
            index=1
        elseif action=="Up" or action=="Down" then
            repeat
                index=order[(position[index]-1+(action=="Up" and -1 or 1))%#order+1]
            until not folded(index)
        elseif (action=="Right" or action=="Left") and index==5 then
            controls.change(action=="Right" and 1 or -1,now)
        elseif (index==9 or index==10) and (action=="Left" or action=="Right" or action=="Reset") then
            controls.framing(now,action=="Reset" and 0 or action=="Right" and 1 or -1,index==10)
        elseif action=="Left" and index==11 then controls.listen(now,false,true)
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
            elseif index==11 then
                controls.toggleIndoor(now)
                scope()
            end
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
        elseif index==8 then note="Indoors, outdoors and on mounts"
        elseif index==11 then note=not controls.extended and "Requires Extended zoom"
            or "Max 1000 / Left: key ("..controls.indoorLabel()..")"
        elseif index==9 then note=api.mode.liftHint()
        elseif index==10 then note=side=="On" and "Negative left, positive right" or "Turn on Shoulder view to preview" end
        if seated then
            title,detail=api.interaction and "Interact" or "Seated",api.seat.status
            if index==4 then note=api.seat.values and "Right off / Left clears save" or "Right on + remember / Left clear"
            elseif index==5 or index==9 or index==10 then
                note=not api.seat.values and "Enable Seat framing first"
                    or index==5 and "Left closer, Right farther"
                    or index==9 and "Left lowers, Right raises"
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
        note=controls.note(now,cursor) or note
        ui.draw(now,index,title,detail,note,status,label(api.mode.scroll()),preview,side,seated)
    end
    local function frame(pc,now,cursor,seated)
        if not menuFault and not pcall(update,pc,now,cursor,seated) then
            if seated then api.seat.reset("Seat panel closed") end
            menuFault=true
            pcall(ui.close)
        end
    end
    local function report(out,exploring)
        out[#out+1]=("party swaps=%d landings=%d"):format(api.partySwaps or 0,api.landings or 0)
        out[#out+1]=ui.report()..(" row=%d fault=%s"):format(index,menuFault and "yes" or "no")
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
                or o.collision=="true" or not valid(o.sys) or api.near.guard(o,o.frameView,false) then return end
            -- The last cached sample can precede release by a frame. Check
            -- the actual native stop on this tick, even on a quick reversal.
            local length=field(origin(o.sys),"SpringArmLength")
            if not o.rideBlend and (not finite(length) or math.abs(length-800)>=.1) then return end
        end
        local from=o.rideArm or 800
        o.rideBlend={direction=sign,last=now,from=from,delta=(sign<0 and 800 or o.rideLimit)-from,slope=0}
        return true
    end
    return {rideWheel=rideWheel,seatedLens=seatedLens,sameSeat=sameSeat,retain=retain,
        view=view,resolve=resolve,frame=frame,report=report,close=close,pause=pause,dismiss=ui.close,hideSeat=ui.hide,
        reset=reset,needsRefresh=function()return refresh end}
end

end
local function makeObserver()
-- Camera+ v6.19.0 Aurora capability check. Receives the existing fade driver's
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
        -- prior testing on the S.T.A.T.S. sofa exposed Interactive and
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
    local peakGap=0
    local function save(force,exploring)
        if not force and elapsed<nextSave then return end
        nextSave=elapsed+2
        local lines={"Camera+ v6.19.0 Aurora", "camera=transitions and seat controls, Censor Remover 0.3.4 integrated",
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
        lines[#lines+1]=("height recovery carried=%d retried=%d"):format(api.eyeCarry or 0,api.eyeRetry or 0)
        lines[#lines+1]=("input gap ms=%d"):format(math.ceil(peakGap*1000))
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
        peakGap=math.max(math.min(.35,dt),peakGap*.96)
        elapsed=elapsed+math.max(0,math.min(dt,1))
        if stage~="solid requested" or not pc or not pawn or not cam then
            if current=="foot" and (stage=="paused" or stage=="UI") then
                local ok,kind,reason=pcall(tools.retain,pc,elapsed,dt)
                api.holdReason=ok and reason or "binding error"
                if ok and kind then
                    if not api.pauseKind then api.zoom.reset();clearSample() end
                    api.pauseKind=kind
                    nextView,wasCursor=0,false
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
            save(false)
            return
        end
        local direction,count,regular=wheel(pc,s,current,pawn,cam)
        if current=="mount" and direction and count>0 and tools.rideWheel(direction,elapsed) then nextView=0 end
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
        save(false,true)
    end
    return function(...)
        api.mode.retry()
        if fault then return end
        if not pcall(sample,...) then
            api.zoom.stop()
            pcall(tools.close)
            api.pauseKind=nil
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
        local enabled,key=readIndoor()
        opt.indoor=enabled=="1"
        if allowed[key] and key~="Home" and key~=opt.key and key~=opt.shoulder then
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
    function opt.listen(now,shoulder,indoor)
        notice=nil
        opt.listening={deadline=now+12,shoulder=shoulder,indoor=indoor}
    end
    local function choose(name,now)
        local side=opt.listening and opt.listening.shoulder
        local indoor=opt.listening and opt.listening.indoor
        opt.cancel()
        if indoor then
            if name=="Home" or name==opt.key or name==opt.shoulder then
                message(now,"Key in use. Choose another")
            else
                opt.indoorKey=name
                message(now,"Indoor zoom key: "..opt.indoorLabel())
                saveIndoor(now)
            end
            return
        end
        if name==opt.indoorKey then message(now,"Key in use. Choose another");return end
        if (side and (name=="Home" or name==opt.key)) or (not side and name==opt.shoulder) then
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
            message(now,l.indoor and "Indoor key unchanged" or l.shoulder and "Shoulder key unchanged" or "Menu key unchanged")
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

end
api.controls=makeControls()(api)
explorationControls=api.controls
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
        local slots,folded,page={},nil,nil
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
            for i=0,api.lastButton do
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
                for i=0,api.lastButton do controls[i]:SetVisibility(visibility.Collapsed) end
            end
        end
        local function poll(cursor)
            if not cursor then
                if enabled then stop();mode="idle" end
                return
            end
            if not enabled or folded~=api.controls.folded or page~=api.tab() then
                if not controls then create() end
                folded,page=api.controls.folded,api.tab()
                for i=0,api.lastButton do
                    local left,top=api.hitbox(i)
                    slots[i]:SetPosition(UE.FVector2D(left*scale,top*scale))
                    controls[i]:SetVisibility(api.hidden(i) and visibility.Collapsed or shown)
                end
                panel:SetVisibility(pass)
                root:SetVisibility(pass)
                enabled,mode=true,"ready"
            end
            if pressed==nil then
                for i=0,api.lastButton do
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
                if row>0 and not api.hidden(row) and controls[row]:IsHovered()==true then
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
                for i=1,api.lastButton do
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
        -- Show body looks out along the view. reverse view independently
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
        -- An existing reverse view may continue on the same verified rig while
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
        -- Keep the entry/guarded reveal and the separate reverse view unchanged.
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
        tracking=function()
            local path=not showing and "inactive" or face and "face" or held.separate and "separate"
                or held.shadow and (held.full and "intact" or "waiting") or "bone"
            return ("face tracking=%s guards=%d resumes=%d last=%s shadow path=%s"):format(
                showing and held.gate or "off",guards,resumes,lastGuard,path)
        end,
        full=function()return held and held.full end,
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

end
api.body=makeBody()(api)
local function makeNear()
-- Local visibility policy for a confirmed eye view. The optional preview
-- may borrow one hidden mesh, but the original restore ledger stays here.
-- The view actor is a camera proxy, so owner-only visibility is unreliable.
return function(api)
    local field,call=api.field,api.call
    local changed={}
    local shadows,shadowStarts,shadowStops={},0,0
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
    -- A newly selected pawn may still be loading. Only an owned, visible
    -- mesh may start another eye session. Never borrow the outgoing rig.
    local function hasRig(pawn,visible)
        local main=field(pawn,"Mesh") or call(pawn,"GetMesh")
        if not visible and main and valid(main) and call(main,"GetOwner")==pawn then return true end
        local kind=api.cls("UMeshComponent")
        local list=kind and call(pawn,"K2_GetComponentsByClass",kind)
        local n=list and api.size(list)
        if type(n)~="number" or n<1 or n>32 or n%1~=0 then return false end
        for i=1,n do
            local m=api.item(list,i)
            if m and valid(m) and call(m,"GetOwner")==pawn and (not main or main==m)
                and field(m,"SetHiddenInGame") and field(m,"bOwnerNoSee")==false then
                local shown=field(m,"bVisible")
                if shown==nil then shown=call(m,"IsVisible") end
                if not visible or (shown==true and field(m,"bHiddenInGame")==false) then return true end
            end
        end
        return false
    end
    local function restore()
        active,retained,motion=false,false,"outside"
        entry=nil
        local headReady=api.body.finish()
        for mesh,who in pairs(changed) do
            -- A removed component or a new owner must never receive our
            -- restore. Do not propagate visibility to attached children.
            if not valid(mesh) or not valid(who) or call(mesh,"GetOwner")~=who then
                changed[mesh],shadows[mesh]=nil,nil
            else
                if shadows[mesh] then
                    if field(mesh,"bCastHiddenShadow")==true then call(mesh,"SetCastHiddenShadow",false) end
                    if field(mesh,"bCastHiddenShadow")==false then
                        shadows[mesh]=nil
                        shadowStops=shadowStops+1
                    end
                end
                if field(mesh,"bHiddenInGame")==true then call(mesh,"SetHiddenInGame",false,false) end
                if field(mesh,"bHiddenInGame")==false and not shadows[mesh] then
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
            -- Preserve shadows of separate hidden parts where the game
            -- exposes a reversible setter. Never enable new shadow casters.
            if field(mesh,"CastShadow")==true and field(mesh,"bCastHiddenShadow")==false
                and field(mesh,"SetCastHiddenShadow") and call(mesh,"GetOwner")==pawn then
                shadows[mesh]=true
                call(mesh,"SetCastHiddenShadow",true)
                local enabled=field(mesh,"bCastHiddenShadow")
                if enabled==true then shadowStarts=shadowStarts+1
                elseif enabled==false then shadows[mesh]=nil end
            end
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
    local function atEye(v,front,reach)
        -- The origin can still describe the underlying third-person shot.
        -- Check the final camera relative to the local pawn instead.
        -- Only an already extended reverse view can use the extra bow clearance.
        local radius=active and front and reach and reach>62 and 78 or 64
        local extended=active and front and reach and reach>50 and v.back and v.lateral
            and v.back*v.back+v.lateral*v.lateral<=radius*radius
        return v.collision~="true" and v.fov and math.abs(v.fov-90)<=6
            and (extended or (v.back and math.abs(v.back)<=(active and 55 or 32)
            and v.lateral and math.abs(v.lateral)<=(front and active and 53 or 20)))
            and v.rise and math.abs(v.rise-60)<=32
    end
    local function sample(o,cursor,now,v,reach)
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
            local safe,ok=pcall(api.body.sample,changed,owner,cursor,entry,now,speed,v,reach)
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
        sample=sample,leave=leave,retry=retry,hasRig=hasRig,
        guard=guard,atEye=atEye,available=function() return not disabled end,
        candidates=function() return candidates end,
        active=function() return active end,
        motion=function()
            return ("eye motion=%s peak speed=%.1f cursor holds=%d"):format(motion,topSpeed,holds)
        end,
        report=function()
            return ("first person=%s starts=%d hidden=%d peak=%d restored=%d retries=%d last=%s shadows=%d/%d"):format(
                phase,starts,api.body.full() and 0 or count-(entry and entry.skipped or 0)-(api.body.visible() and 1 or 0),
                peak,restores,retries,last,shadowStarts,shadowStops)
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

end
api.zoom=makeZoom()(api)
local function makeMemory()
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
        -- prior testing timed out while a native 553.6 stop was still at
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

end
api.memory=makeMemory()(api)
local function makeMode()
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
        local x=math.min(seconds,strokeDuration-seconds)*14/strokeDuration
        local fraction=(x^3-math.max(0,x-2)^3-math.max(0,x-5)^3)/(6*2*5*7)
        return seconds<strokeDuration/2 and 1-fraction or fraction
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
        -- penultimate stop qualifies for the short handoff.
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
        -- First person can exit twice on the same pawn.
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
    -- prior testing recorded a second, engine-driven interpolation across
    -- doorways. For example, an arm request of 972 from 1000 first read
    -- 999.4. The FOV advanced by the same fraction. Dropping that handle
    -- after 150 ms let the engine finish at 180 before restoring 300.
    -- Recognize two samples of partial progress on the same request,
    -- then choose a single early handoff or paced steps for late samples.
    local nativeDoors,menuReturns=0,0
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
                t.miss=nil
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
                local b=o.frameBody
                local preferred=api.memory.preferred(false)
                o.beforeRoom=nil
                if b and preferred and math.abs(b.length-preferred)<.5
                    and math.abs(from.length-preferred)<.5 and math.abs(b.z)<100
                    and math.abs(b.x)<.5 and now-o.sampleTime<.2 then
                    o.beforeRoom={length=preferred,z=b.z}
                end
            end
            if math.abs(from.length-length)>.1 then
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
            local prior=o.frameBody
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
    -- In testing, ground rides blended the 90 degree, Z -30 camera toward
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
        -- the regular sample poll. Return to the stable eye rate immediately.
        interval=function(now)
            if owned and owned.frame and owned.context.rideBlend and owned.context.collision~="true" then return .004 end
            if returning and not owned then return .015 end
            if owned and owned.leanUntil and now<owned.leanUntil then return .004 end
            if owned and owned.confirmed and api.body.forward() then return .012 end
            if owned and returning and (returning.blend or returning.target~=nil) then
                -- Follow high refresh rates for tuned wheel rolls only.
                -- Native handoffs retain their existing request budget.
                return returning.blend and returning.blend.strokes and .004 or .006
            end
            if owned and (not owned.confirmed or owned.context.switch) and now-owned.started<.15 then return 0 end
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

end
api.mode=makeMode()(api)
    function api.stationary(o)
        local v=api.call(o.pawn,"GetVelocity")
        local x,y,z=api.field(v,"X"),api.field(v,"Y"),api.field(v,"Z")
        return type(x)=="number" and type(y)=="number" and x*x+y*y<=9 and (z==nil or math.abs(z)<3)
    end
local function makeSeat()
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
        local b=o and o.frameBody
        local v=o and o.frameView
        if not b or not v or o.mode~="foot" or not o.sys or not valid(o.sys)
            or v.collision=="true" or api.near.active()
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
        return c and api.mode.seatAvailable()
            and valid(c.sys) and valid(c.manager) and valid(c.target) and field(c.manager,"PCOwner")==c.pc
            and (c.target==c.pawn or api.className(c.target)=="SPCameraManagerProxyActor")
            and call(c.sys,"IsObserveCameraActive")~=true and not field(c.sys,"bDialogueCameraActive")
    end
    local function guarded(c) return identifiable(c) and api.stationary(c) end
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
    -- direct return path and a stable native bench or sofa lens from prior testing.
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
        if not api.stationary(c) then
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
        local key=id==5 and "distance" or id==9 and "height" or "side"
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
            local limit,step=id==9 and 80 or 96,id==9 and 5 or 8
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

end
api.seat=makeSeat()(api)
local tools=makeTools()(api,makeHome()(api))
local observer, finish=makeObserver()(api,tools)
seatGate=api.seatGate
local update,stop=Nav.OnCoreTick,Nav.OnUnInitialize
function Nav:OnCoreTick(dt)
    update(self,dt)

    local cursor = holdingCursor and field(player, "bShowMouseCursor") == true
    local blocked = opening or (not cursor and (holdingCursor or field(player, "bShowMouseCursor")))
    api.photoActive=activeFlag
    api.allowHold=not failed and not detached and not (opening and opening.lens) and stage~=photoStage and stage~=observeStage
    api.seatSolid=seatSolid==true and not failed
    api.seatBackground=stage=="paused" and not opening and not detached and not failed
    observer(dt,blocked and "UI" or stage,profile,player,pawn,camera,cursor)
end
function Nav:OnUnInitialize(...)
    pcall(finish)
    return stop(self,...)
end
end
return Nav
