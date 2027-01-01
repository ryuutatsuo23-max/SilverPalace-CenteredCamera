"""Survey 29 camera regression scenarios."""
import survey28 as previous
from survey28 import POSE, RIG, doors, photo, require, suite

BOW = POSE + """
    local points={{0,-8,-13},{.2,2,-2},{.32,10,7},{.44,17,15},{.56,19,20},
        {.64,24,27},{.72,34.6,40.5},{.76,38.5,45.5},{.91,36,43},
        {1.5,31,37},{2,14,20},{2.6,0,0}}
    local function pose(t)
        for i=2,#points do
            local a,b=points[i-1],points[i]
            if t<=b[1] then
                local u=(t-a[1])/(b[1]-a[1])
                neckLead=a[2]+(b[2]-a[2])*u
                headLead=a[3]+(b[3]-a[3])*u
                return
            end
        end
        neckLead,headLead=0,0
    end
    local function bow(fps,cursor,pitch)
        tilt=pitch;run(110)
        local h=hides
        pc.bShowMouseCursor=cursor
        local peakLead=0
        for i=1,5*fps do
            pose(i/fps)
            positions=0;now=now+1/fps;mod.OnCoreTick(obj,1/fps)
            peak=math.max(peak,positions)
            assert(not headHidden and hides==h and not hair.bHiddenInGame and token,
                "bow "..i.."/"..fps.." lead "..bone.TargetOffset.X.." head "..headLead)
            peakLead=math.max(peakLead,bone.TargetOffset.X)
        end
        assert(peakLead>=70 and peakLead<=76 and not unsafe,report)
        pc.bShowMouseCursor=false;run(80);clearFace()
    end
"""

DOOR = """
    bindFixture=true;optData="CP2 Home 1 Insert 1";zoomData="CZ1 100000 30000"
    baseline(800,90);run(150);at(1000,90)
    local enable=actual.EnableStateEntryPointModify
    local desired,fov
    function actual:EnableStateEntryPointModify(ep,tag,cfg,priority)
        local h=enable(self,ep,tag,cfg,priority)
        desired,fov=bone.SpringArmLength,angle
        return h
    end
    local function doorway(room,fps,stall)
        local from,oldFov=bone.SpringArmLength,angle
        desired,fov=from,oldFov
        local target=room and 300 or 1000
        indoors=room;shift=room and 180 or 800;shiftFov=room and 80 or 90
        local last=from
        for i=1,2*fps do
            local x=math.min(i/(1.6*fps),stall and .36 or 1)
            local u=x*x*(3-2*x)
            local arm=from+u*((token and desired or shift)-from)
            normalView(arm,oldFov+u*((token and fov or shiftFov)-oldFov))
            if not stall then
                assert((arm-last)*(room and -1 or 1)>=-.001 and math.abs(arm-last)<55,
                    "door "..i.." "..last.." to "..arm)
                assert(arm>=299.99 and arm<=1000.01 and token,report)
            end
            last=arm
            positions=0;now=now+1/fps;mod.OnCoreTick(obj,1/fps)
            peak=math.max(peak,positions)
        end
        if not stall then
            assert(math.abs(last-target)<.01)
            run(60);at(target,shiftFov)
        end
    end
"""

CASES = {
    'Game stop returns on first eligible map frame and a matching view stays native': """
        zoomData="CZ1 34640 0";baseline(346.4,70.56);run(150)
        state=3;run(45);state=1;run(90)
        assert(not token and corrections==0 and zoomWrites==0)
        state=3;run(45);normalView(800,90);state=1;run(1);at(346.4,70.56)
        run(120);assert(corrections==1 and zoomWrites==0)
        finish();clean();has("direct returns 1")
    """,
    'passive menu resume yields to new wheel input': """
        zoomData="CZ1 34640 0";baseline(346.4,70.56);run(150)
        state=3;run(45);state=1;axis=1;normalView(800,90);run(1)
        axis=0;normalView(727.2,86.88);run(180)
        assert(not token and corrections==0 and zoomData=="CZ1 72720 0")
        finish();clean()
    """,
    'cursor can restore an already visible face after a blocked pose': POSE+"""
        pc.bShowMouseCursor=true;run(15)
        neckLead=47;headLead=56;run(65)
        assert(headHidden and not body.bHiddenInGame and token)
        neckLead=0;headLead=0;run(80);clearFace()
        local n=hides;run(120);clearFace();assert(hides==n)
        pc.bShowMouseCursor=false;run(30);exitFace();has("guards=1 resumes=1")
    """,
    'missing joints under cursor never authorize a blind reveal': POSE+"""
        pc.bShowMouseCursor=true;noPose=true;run(100)
        assert(headHidden and hair.bHiddenInGame and not body.bHiddenInGame)
        noPose=false;run(80);clearFace()
        pc.bShowMouseCursor=false;run(40);exitFace()
    """,
    'face view approaches the outfit but keeps the head on a full turn': POSE+"""
        for i=1,80 do
            tilt=-89.9*i/80;run(1);clearFace()
        end
        run(120);assert(bone.TargetOffset.X==32)
        for i=1,180 do heading=i;run(1);clearFace() end
        tilt=0;run(120);assert(bone.TargetOffset.X==44)
        clearFace();exitFace();has("guards=0")
    """,
    'look down with resting joints from the tall character': POSE+"""
        neckLead=-6;headLead=-5;tilt=-89.9;run(120);clearFace()
        assert(bone.TargetOffset.X==30)
        local n=starts;run(120);assert(starts==n)
        tilt=0;run(90);clearFace();assert(bone.TargetOffset.X==44)
        exitFace()
    """,
    'a stalled engine transition yields and restores only once': DOOR+"""
        doorway(true,60,true);normalView(180,80);run(180);at(300,80)
        normalView(180,80);run(100);local n=corrections;run(180)
        assert(not token and n==corrections and zoomWrites==0)
        finish();clean();has("rechecks 1");has("native doors 1")
    """,
}

for fps in (24,30,60,120,144,240):
    CASES[f'game interpolates both doors at {fps} Hz'] = DOOR+f"""
        doorway(true,{fps},false);doorway(false,{fps},false)
        assert(zoomWrites==0);finish();clean();has("lost 0 native doors 2")
        assert(corrections==releases)
    """
    for cursor in ('true','false'):
        CASES[f'bow at {fps} Hz with cursor {cursor}'] = BOW+f"""
            bow({fps},{cursor},-5);bow({fps},{cursor},-89.9)
            exitFace();has("guards=0")
        """

for action, start, end in (('map','state=3','state=1'),
                           ('talk','cam.bDialogueCameraActive=true','cam.bDialogueCameraActive=false')):
    CASES[f'{action} closes at the saved close-up on first request'] = f"""
        bindFixture=true;optData="CP2 Home 1 Insert 1";zoomData="CZ1 100000 9000"
        baseline(120,80,true);run(180);at(90,80)
        {start};run(60);assert(not token and corrections==releases)
        normalView(120,80);local n=corrections;{end}
        for i=1,40 do run(1);if token then at(90,80);break end end
        assert(token and corrections==n+1)
        run(100);at(90,80);assert(zoomWrites==0)
        finish();clean();has("direct returns 1");assert(corrections==releases)
    """

def navigate(name, script):
    """Port row counts, coordinates and gestures from the single-page survey."""
    for old,new in (('1 / 12','1 / 4'), ('2 / 12','2 / 4'), ('3 / 12','3 / 4'),
                    ('5 / 12','2 / 5'), ('3 / 10','2 / 5'),
                    ('Hold Alt to click a row or drag the title','PgUp/PgDn   Tabs      Hold Alt to click or drag'),
                    ('for i=1,3 do press("Up") end','press("Down")'),
                    ('press("Up");press("Up");press("Up");enterEye()', 'press("PageDown");enterEye()'),
                    ('press("Up");press("Up");press("Up");preview()', 'press("PageDown");preview()'),
                    ('for i=1,8 do press("Up") end;', 'press("PageUp");press("Down");'),
                    ('for i=1,8 do press("Down") end;', 'press("PageDown");'),
                    ('if show then press("Down") else press("Down");press("Down");press("Down") end',
                     'press("PageUp")'),
                    ('press("Down");press("Down");press("Down")','press("PageUp")')):
        script = script.replace(old,new)
    if name.startswith('keyboard layout'):
        script = script.replace('press("Down");press("Right");run(45)', 'press("PageUp");press("Right");run(45)')
    if name.startswith('optional exit and'):
        script = script.replace('press("PageUp");press("Right")','press("PageUp");press("Down");press("Right")')
        script = script.replace('for i=1,7 do press("Down")end','for i=1,3 do press("Down")end')
    if name.startswith('fold skips'):
        script = script.replace('1 / 10','1 / 1').replace('2 / 10','1 / 3').replace('>  Shoulder view','>  Detailed trace')
    if name.startswith('early shoulder off'):
        script = script.replace('frame(45,-2);press("Down")','frame(45,-2);press("PageUp")')
    if name.startswith('changing the range while'):
        script = script.replace('for i=1,5 do press("Up") end','press("Up")')
    if name.startswith('ducking while'):
        script = script.replace('for i=1,3 do press("Down")end','press("Up")')
    if name.startswith('new label arrow'):
        start = script.index('for i,name in ipairs')
        end = script.index('press("Down");press("Left")',start)
        script = script[:start]+"""
        for i,name in ipairs({"Show body","Face view (test)","Detailed trace","Run checks","Marker key",
                              "Shoulder view","Scroll sensitivity","Menu key","Shoulder key","Extended zoom"}) do
            labels={};press("Down")
            local row=i<=2 and (i+2).." / 4" or i<=5 and (i-2).." / 3" or (i-5).." / 5"
            assert(labels[">  "..name] and labels[row])
        end
        """+script[end:]
    if 'function cursorOn()' not in script:
        return script
    on_camera = name.startswith(('Alt-click shoulder','close button','click binding','left click from',
        'all sensitivity stops','slower arrow','press and release off','holding the arrow',
        'new menu rows','interrupted press'))
    if on_camera:
        script = script.replace('menu(1);local panel=service.w','menu(4);local panel=service.w')
    enabled = '4,5,6,7,8,15,16,17' if on_camera else '1,2,3,12,14'
    script = script.replace('#buttons==18','#buttons==21').replace(
        'for _,b in ipairs(buttons) do assert(not b.IsFocusable and b.vis==4) end', f"""
        local visible={{}}
        for _,id in ipairs({{0,13,18,19,20,{enabled}}}) do visible[id]=true end
        for i,b in ipairs(buttons) do
            assert(not b.IsFocusable and b.vis==(visible[i-1] and 4 or 2), "button "..(i-1))
        end""")
    script = script.replace('+722*','+408*').replace('#buttons==36','#buttons==42').replace(
        'buttons[19].parent','buttons[22].parent').replace(
        '100,140,180,224,292,332,372,412,480,520,560,600','124,164,204,124,164,204,244,284,124,164,204,244')
    if name.startswith('cursor clicks select'):
        script = script.replace('click(5,false)','click(18,true);click(5,false)').replace('clicks=2','clicks=3')
    if name.startswith('collapsing moves'):
        script = script.replace('math.abs(buttons[5].position.Y-144*1.2)<.01','buttons[13].vis==2 and buttons[5].vis==2')
    if name.startswith('arrow targets'):
        script = script.replace('check(292);click(14,true);check(212)',
            'click(18,true);check(164);click(19,true);click(14,true);click(18,true);check(164)').replace(
            'click(14,true);check(292)','click(19,true);click(14,true);click(18,true);check(164)')
    if name.startswith('left arrow still'):
        script = script.replace('click(14,true)','click(14,true);click(18,true)').replace('clicks=2','clicks=3')
    return script

PANEL = """
    setup();screen();wheelInput()
    UE.ESlateVisibility.SelfHitTestInvisible=3
    UE.ESlateVisibility.Visible=4
    UE.UButton={}
    buttons,widgets={},{}
    local original=UE.NewObject
    function UE.NewObject(kind,owner)
        local w=original(kind,owner)
        widgets[#widgets+1]=w
        w.kind=kind
        if kind==UE.UButton then
            buttons[#buttons+1]=w
            w.IsFocusable=true
            function w:IsPressed()return self.down==true end
            function w:IsHovered()return self.over==true end
            function w:SetBackgroundColor(c)assert(c[4]==0) end
        end
        function w:SetText(value) self.text=value end
        function w:SetColorAndOpacity(c) self.color=c.SpecifiedColor or c end
        function w:AddChild(child)
            child.parent=self
            return {SetPosition=function(_,p) child.position=p end,
                    SetSize=function(_,p) child.size=p end,SetZOrder=function(_,z) child.z=z end}
        end
        return w
    end
    function shown(w)
        while w do
            if w.vis==2 then return false end
            w=w.parent
        end
        return true
    end
    function page(title,row,other,count)
        run(145)
        has("panel tab="..title)
        local texts={}
        for _,w in ipairs(widgets) do
            if w.text and shown(w) then texts[w.text]=true end
        end
        assert(texts.Camera and texts["First person"] and texts.Tests)
        assert(texts[">  "..row] and texts[count] and not texts["    "..other] and not texts[">  "..other])
    end
    function click(id,inside)
        local b=buttons[id+1]
        b.down=true;run(3)
        b.down,b.over=false,inside;run(4);b.over=false
    end
"""

TABS = {
    'tab keys preserve each selection and wrap without toggles': """
        menu(1);press("Down");page("First person","Scroll out to exit","Run checks","2 / 4")
        press("PageDown");press("Down");page("Tests","Run checks","Shoulder view","2 / 3")
        press("PageDown");press("Down");page("Camera","Scroll sensitivity","Run checks","2 / 5")
        press("PageUp");page("Tests","Run checks","Face view (test)","2 / 3")
        press("PageUp");page("First person","Scroll out to exit","Shoulder view","2 / 4")
        finish();has("private tests=Off checks=Start");assert(optWrites==0 and zoomWrites==0)
    """,
    'only visible tab accepts clicks, drag off cancels and hidden buttons stay inert': """
        menu(1);pc.bShowMouseCursor=true;run(7)
        for id=18,20 do
            local w=buttons[id+1]
            assert(w.vis==4 and not w.IsFocusable and math.abs(w.position.X-(16+115*(id-18))*1.2)<.01)
            assert(math.abs(w.position.Y-96)<.01 and math.abs(w.size.X-134.4)<.01)
        end
        click(18,false);click(8,true);click(9,true)
        page("First person","First person","Shoulder view","1 / 4")
        click(20,true);click(1,true);click(15,true);click(14,true)
        page("Tests","Detailed trace","Show body","1 / 3")
        click(18,true);click(9,true);click(12,true)
        page("Camera","Shoulder view","Run checks","1 / 5")
        click(19,true);click(14,true)
        page("First person","First person","Face view (test)","1 / 1")
        finish();has("clicks=4");has("private tests=Off checks=Start");assert(optWrites==0)
    """,
    'bound page down still closes Home instead of switching tabs': """
        bindFixture=true;optData="CP1 PageDown 0";run(60);press("PageDown")
        page("First person","First person","Detailed trace","1 / 4")
        press("PageDown");assert(not service.w);finish();has("row=1 fault=no")
    """,
    'page keys are ignored while the cursor is over the panel': """
        menu(1);pc.bShowMouseCursor=true;run(8);keys.PageDown=true;run(10)
        pc.bShowMouseCursor=false;run(10);keys.PageDown=false;run(4)
        page("First person","First person","Detailed trace","1 / 4");finish()
    """,
}

def scenarios():
    cases = {}
    for name, script in previous.scenarios().items():
        script = script.replace('SURVEY 28','SURVEY 29').replace('T28 ','T29 ')
        if 'recovers once per' in name:
            # A confirmed native menu reset now uses one immediate request.
            script = script.replace('corrections>n+1 and corrections<n+40', 'corrections==n+1')
        cases[name] = script
    require(not cases.keys() & (CASES.keys() | TABS.keys()), 'Duplicate case')
    cases.update({k:RIG+v for k,v in CASES.items()})
    cases = {name:navigate(name,script) for name,script in cases.items()}
    cases.update({k:PANEL+v for k,v in TABS.items()})
    return cases
