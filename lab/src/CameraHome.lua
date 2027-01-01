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
        text(182,23,106,12,dim)("SURVEY 53")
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
            text(x+({30,12,38})[i],y+6,width-8,15,white)(name)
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
            if (i>=5 and i<=7) or i==10 or i==11 or i==13 or i==14 then
                if i==5 or i==13 or i==14 then
                    local lower=i==5 and api.slower or api.lower+(i-13)*3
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
                labels[12]:SetColorAndOpacity(tint)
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
        local seatNames={[4]="Seat framing",[5]="Seat distance",[13]="Seat height",[14]="Seat side"}
        local wasSeated
        paint=function(index,state,details,status,first,scroll,preview,shoulder,seated)
            if seated~=wasSeated then previous,wasSeated=nil,seated end
            local hot=pointer.hover()
            local hoverRow=hot
            if hot==#names+2 then hoverRow=1
            elseif hot and hot>=api.slower and hot<=api.faster then hoverRow=5
            elseif hot and hot>=api.lower then hoverRow=hot>api.raise and 14 or 13 end
            if folded~=controls.folded or page~=api.tab() then
                folded,page=controls.folded,api.tab()
                for i,p in ipairs(pages) do
                    p:SetVisibility(i==page and UE.ESlateVisibility.HitTestInvisible or UE.ESlateVisibility.Collapsed)
                end
                local shift=(7-(page==2 and folded and 1 or #api.pages[page]))*40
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
            set(6,listen and not listen.shoulder and not listen.marker and not listen.indoor and "Press key" or controls.label())
            set(7,listen and listen.shoulder and "Press key" or controls.shoulderLabel())
            set(8,controls.extended and "On" or "Off")
            set(9,api.lab.enabled and "On" or "Off")
            set(10,api.lab.button())
            set(11,listen and listen.marker and "Press key" or controls.markLabel())
            set(12,api.body.faceLabel())
            local height=seated and (v and v.height or 0) or controls.lift
            local width=seated and (v and v.side or 0) or controls.width
            set(13,height==0 and "0" or ("%+d"):format(height))
            set(14,width==0 and "0" or ("%+d"):format(width))
            set(15,listen and listen.indoor and "Press key" or controls.indoor and "On" or "Off")
            set(16,api.props.enabled and "On" or "Off")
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
            if k~=controls.key and k~=controls.shoulder and k~=controls.marker and k~=controls.indoorKey and edge(pc,k) and not action then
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
        local mark=controls.marker and edge(pc,controls.marker)
        if controls.resetHeld(held.Home,now) then
            held={}
            wanted,retry,failures,reason=true,0,0,"requested"
        elseif pressed then
            wanted=not wanted
            if not wanted then hide("Home");return "close" end
            retry,failures,reason=0,0,"requested"
        elseif indoor then
            return "indoorZoom"
        elseif mark then
            return "marker"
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
