"""Survey 6 camera regression scenarios."""
import survey05 as previous
from engine import require

EYE = {
    'walk run idle and gentle turn stay hidden at the measured eye': """
        enterEye()
        function pc.Pawn:GetVelocity()return pos(speed)end
        for _,v in ipairs({170,640,220,0}) do
            speed=v;heading=v/4;run(145)
            assert(body.bHiddenInGame and hair.bHiddenInGame and hair.changes==1)
            if v>0 then has("eye motion=moving") end
        end
        has("peak speed=640.0");bone.SpringArmLength=320;run(7)
        assert(not hair.bHiddenInGame and body.changes==2);finish()
    """,
    'repeat Alt-Tab with a throttled tick keeps eye without re-hiding': """
        wheelInput();enterEye()
        for i=1,3 do
            local w,h=reads,homeReads
            pc.bShowMouseCursor=true;axis=2;run(14)
            mod.OnCoreTick(obj,.6);run(140)
            assert(reads==w and homeReads==h and hair.changes==1 and body.bHiddenInGame)
            has("eye motion=cursor");has("cursor holds="..i)
            axis=0;pc.bShowMouseCursor=false;run(35)
            assert(body.changes==1 and hair.bHiddenInGame)
        end
        untouched();finish();has("starts=1 hidden=0 peak=2 restored=2")
    """,
    'a background cursor cannot initiate eye visibility': """
        bone.SpringArmLength=320;run(120)
        pc.bShowMouseCursor=true;bone.SpringArmLength=1;run(150)
        assert(body.changes==0);pc.bShowMouseCursor=false;enterEye();finish()
    """,
    'cursor and zoom exit restore once without subsequent background edits': """
        enterEye();pc.bShowMouseCursor=true;run(30)
        bone.SpringArmLength=120;run(9);assert(not body.bHiddenInGame and hair.changes==2)
        bone.SpringArmLength=1;run(90);assert(body.changes==2);finish()
    """,
}

for reason, event in {
    'dialogue':'cam.bDialogueCameraActive=true', 'aim':'aim=true', 'cinematic':'pc.bCinematicMode=true',
    'Observe':'observe=true', 'proxy change':'target=makeActor(4);target.label="SPCameraManagerProxyActor"',
    'new pawn':'pc.Pawn=makePawn(84)', 'non-local':'remote=true', 'lens drift':'eyeX=300',
    'UI':'state=3', 'missing camera':'_SP.CameraSystem=nil', 'fight':'state=2',
}.items():
    EYE['background eye releases on '+reason] = """
        enterEye();pc.bShowMouseCursor=true;run(16);assert(body.bHiddenInGame)
    """ + event + """
        run(10);assert(not body.bHiddenInGame and not hair.bHiddenInGame and hair.changes==2)
        untouched();finish()
    """

BUTTONS = """
    setup();screen();wheelInput();buttons={}
    UE.ESlateVisibility.SelfHitTestInvisible=3
    UE.ESlateVisibility.Visible=4
    UE.UButton={}
    local normalNew=UE.NewObject
    function UE.NewObject(kind,owner)
        local w=normalNew(kind,owner)
        if kind==UE.UButton then
            w.IsFocusable=true
            buttons[#buttons+1]=w
            function w:IsPressed()return self.down==true end
            function w:IsHovered()return self.over==true end
            function w:SetBackgroundColor(c)assert(c[4]==0) end
        end
        if kind==UE.UCanvasPanel then
            local put=w.AddChild
            function w:AddChild(child)
                local slot=put(self,child)
                function slot:SetPosition(p) child.position=p end
                return slot
            end
        end
        return w
    end
    mouse={X=2200,Y=325}
    function UE.UWidgetLayoutLibrary.GetMousePositionOnViewport(controller)
        assert(controller==pc);return mouse
    end
    menu(1);local panel=service.w
    function cursorOn()
        pc.bShowMouseCursor=true;run(6)
        assert(service.w==panel and panel.vis==3 and #buttons==5)
        for _,b in ipairs(buttons) do assert(not b.IsFocusable and b.vis==4) end
    end
    function click(i,inside)
        local b=buttons[i+1];b.down=true;run(3)
        b.down,b.over=false,inside;run(4)
    end
"""

POINTER = {
    'cursor clicks select and mark without keyboard or wheel reads': """
        local n,h=reads,homeReads;axis=3;cursorOn()
        click(2,true);assert(labels[">  Shoulder offset"] and labels["2 / 4"])
        click(4,false);click(4,true);run(150);has("clicks=2 drags=0")
        has("marks=1 row=4");assert(reads==n and homeReads==h)
        keys.Home=true;axis=0;pc.bShowMouseCursor=false;run(5)
        assert(panel.vis==1 and panel==service.w and buttons[2].vis==2)
        keys.Home=false;run(2);press("Home");assert(not service.w);finish()
    """,
    'title drag preserves grab offset and clamps the whole panel on both sides': """
        cursorOn()
        local title=buttons[1];local inner=title.parent
        local p=inner.position
        title.down=true;run(2);mouse.X=2100;mouse.Y=333;run(2)
        assert(math.abs(inner.position.X-p.X+100)<.01 and math.abs(inner.position.Y-p.Y-8)<.01)
        mouse.X=8000;mouse.Y=8000;run(2)
        assert(math.abs(inner.position.X+374*1.2-3440/1.3)<.01)
        assert(math.abs(inner.position.Y+348*1.2-1440/1.3)<.01)
        mouse.X=-9999;mouse.Y=-9999;run(2);title.down=false;run(1)
        assert(inner.position.X==0 and inner.position.Y==0)
        pc.bShowMouseCursor=false;run(3);press("Home");press("Home")
        pc.bShowMouseCursor=true;run(8)
        assert(#buttons==10 and buttons[6].parent.position.X==0 and buttons[6].parent.position.Y==0)
        finish();has("clicks=0 drags=1");has("losses=0")
    """,
    'interrupted press cannot click through a return from UI': """
        cursorOn();buttons[5].down=true;run(3);state=3;run(10);assert(not service.w)
        state=1;pc.bShowMouseCursor=false;run(90);assert(service.w)
        finish();has("marks=0");has("clicks=0")
    """,
    'missing position API leaves native clicks and keyboard available': """
        UE.UWidgetLayoutLibrary.GetMousePositionOnViewport=nil
        cursorOn();click(0,true);click(3,true);run(150);has("pointer=no position clicks=1")
        pc.bShowMouseCursor=false;run(3);press("Right");finish();has("marks=1 row=3 fault=no")
    """,
    'platform pointer fallback uses root geometry and respects screen offsets': """
        UE.UWidgetLayoutLibrary.GetMousePositionOnViewport=function()error("not bound")end
        UE.UWidgetLayoutLibrary.GetMousePositionOnPlatform=function()return mouse end
        function panel:GetCachedGeometry()return self end
        UE.USlateBlueprintLibrary={AbsoluteToLocal=function(geometry,pt)
            assert(geometry==panel)
            return {X=(pt.X+1920)/2,Y=(pt.Y-200)/2}
        end}
        cursorOn();local title=buttons[1];local inner=title.parent;local p=inner.position
        title.down=true;run(2);mouse.X=2060;mouse.Y=445;run(2)
        assert(math.abs(inner.position.X-p.X+70)<.01 and math.abs(inner.position.Y-p.Y-60)<.01)
        title.down=false;run(1);finish();has("clicks=0 drags=1")
    """,
    'missing button bindings keep one visible keyboard panel': """
        UE.UButton=nil;pc.bShowMouseCursor=true;run(140)
        assert(panel==service.w and panel.vis==1);has("pointer=keyboard only")
        pc.bShowMouseCursor=false;run(4);press("Down");finish();has("marks=0 row=2 fault=no")
    """,
}
