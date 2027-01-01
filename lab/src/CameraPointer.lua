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
