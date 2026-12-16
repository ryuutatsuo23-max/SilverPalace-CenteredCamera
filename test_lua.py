"""V6 uses the same engine fixture and camera assertions as the live-tested V5."""
from pathlib import Path
from lupa.lua54 import LuaRuntime

root = Path(__file__).parent
driver = (root / "main.lua").read_text(encoding="utf-8")
fixture = r'''
events={}
function print(msg) table.insert(events,msg) end
time=0
os.clock=function() return time end
function LoopInGameThreadAfterFrames(frames,fn) assert(frames==1); tick=fn; return 1 end
calls={}
io.open=function(path,mode)
    assert(mode=="rb")
    local n=path:match("UE4SS.dll$") and 20713984 or 222477112
    return {seek=function() return n end,close=function() end}
end
package.loadlib=function(path,name)
    assert(name=="centered_camera" and path:match("CenteredCamera\\centered%-v5%.dll$"))
    return function(p,d,t,z)
        assert(t==5 and p==1 and z>=40 and z<=800)
        table.insert(calls,{d,z})
        if fail then return nil end
        if d==2 then return "explore pitch=1 movement=0 armCurves=3 sideCurves=3 lagOff=2 unavailable=0 profile=CameraBasicConfig split=1" end
        if d==3 then return "motion movement=1 Sprint" end
        if d==4 then return "speed switched off presets=3 armCurves=2 sideCurves=3 lagOff=0 unavailable=0" end
        return "other"
    end
end
local function obj(t)
    t=t or {}
    t.IsValid=function() return true end
    t.GetAddress=function() return 5 end
    t.IsActive=function() return true end
    return t
end
function StaticFindObject(name) return obj({name=name}) end
local function param(v) return {get=function() return v end} end
local function entry(i)
    return param({GetPropertyAddress=function() return 1 end,GetStructAddress=function() return i end})
end
local function records(d)
    return {1,2,ForEach=function(self,fn)
        if fn(1,entry(10))==true then return end
        assert(fn(2,entry(d))==nil,"ForEach must continue with nil")
    end}
end
local proxy=obj({CameraEntryPointData=obj({EPConfigs=records(2)}),EntryPointConfigMap=records(3)})
arm=obj({TargetArmLength=280,SocketOffset={Y=80}})
local cam=obj({GetAttachParent=function() return arm end})
speed=0
pawn=obj({K2_GetComponentsByClass=function(self,cls)
    if cls.name:match("SpringArmComponent") then return {param(arm)} end
    if cls.name:match("Engine.CameraComponent") then return {param(cam)} end
    return {param(proxy)}
end,GetVelocity=function() return {X=speed,Y=0} end,
K2_GetActorLocation=function() return {X=0,Y=0,Z=0} end})
local manager=obj({GetCameraLocation=function() return {X=-arm.TargetArmLength,Y=arm.SocketOffset.Y,Z=0} end,
GetCameraRotation=function() return {Yaw=0,Pitch=-12} end})
function FName(s) return s end
axis=0
controller=obj({Pawn=pawn,PlayerCameraManager=manager,GetViewTarget=function() return pawn end,
 GetInputAnalogKeyState=function(self,k) assert(k.KeyName=="MouseWheelAxis");return axis end,
 WasInputKeyJustPressed=function(self,k) return k.KeyName==button end})
system=obj({EntryPointConfigMap=records(4)})
function FindFirstOf(s) if s=="SPPlayerController" then return controller end;return system end
function frame(seconds,delta)
    time=time+seconds;axis=delta or 0;tick()
end
function check(n)
    assert(calls[#calls][2]==n,"unexpected zoom target")
    assert(arm.TargetArmLength==n and arm.SocketOffset.Y==0)
end
'''


regression = '''
frame(1)
assert(#calls==6)
assert(events[1]:find("started v5"))
assert(events[#events]:find("entries=6 centered=1 pitch=1 movement=1 target=800 split=1 speedOff=1 presets=3"))
frame(0.01,-1);check(800)
frame(0.45);frame(0.85)
assert(events[#events]:find("view target=800 range=800 side=0 speed=0 pitch=-12.0",1,true))
assert(events[#events-1]:find("view target=800"))
system.CoreModule={OriginCameraBoneInfo={SpringArmLength=275,SocketOffset={Y=70}}}
controller.PlayerCameraManager.GetFOVAngle=function() return 90 end
frame(12.1);check(800)
assert(events[#events]:find("fov=90.0 arm=275.0 socketY=70.0",1,true))
system.CoreModule=nil
frame(0.02,1);check(760)
for _,n in ipairs({140,500,980,0}) do
    speed=n;arm.TargetArmLength=230;arm.SocketOffset.Y=45
    frame(0.6);check(760)
end
frame(0.1,-1);check(800)
for i=1,30 do frame(0.02,1) end
check(40)
frame(0.02,-1);check(60)
controller.bShowMouseCursor=true;frame(0.02,-4);check(60)
controller.bShowMouseCursor=false;controller.bCinematicMode=true;frame(0.02,-3);check(60)
controller.bCinematicMode=false
for i=1,30 do frame(0.02,-1) end
check(800)
button="MouseScrollUp";frame(0.02,1);check(760)
controller.GetInputAnalogKeyState=nil;frame(0.02);check(720)
button=nil;controller.Pawn=nil;local before=#calls;frame(1);assert(#calls==before)
controller.Pawn=pawn;frame(1);frame(0.02);check(720)
fail=true;frame(1);local n=#calls;frame(1);assert(#calls==n)
assert(events[#events]:find("disabled: failed native"))
'''
fixture = fixture.replace('centered%-v5%', 'centered%-v6157%').replace(
    'z>=40 and z<=800', '(z==1 or (z>=40 and z<=800))')
fixture = fixture.replace('function(p,d,t,z)', 'function(p,d,t,z,y,h,lo,hi,distance,side,down,rear,battle,motion,angles,override,additive,modes,start,loop)').replace(
    'table.insert(calls,{d,z})', 'assert(lo and hi and distance and side and down and rear and battle);assert(motion and angles and override and additive and modes);assert(start and loop);boostKeys={start,loop};modeMask=modes;flightModes={motion,angles,override,additive};requested=battle;assert(battle==0 or (battle>=180 and battle<=800 and distance==0 and h==0));assert(math.abs(down)<=89 and rear>=0 and rear<=44);assert((down==0 and rear==0) or (z==1 and h>0));assert(h~=6 or (rear<=34 and (rear==0 or down>35)));tilt={down,rear};air={lo,hi,distance,side};if h==-1 then restored=(restored or 0)+1;return "restore only" end;assert(y>=0 and y<=math.min(70,z//4));assert(h==0 or (z==1 and (h==6 or h==35 or h==55 or h==75)));table.insert(calls,{d,z,y,h})')
fixture = fixture.replace('local proxy=obj', 'proxy=obj')
fixture = fixture.replace('if d==3 then return', 'if d==3 and not noMovement then return')
fixture = fixture.replace('EPConfigs=records(2)', '''EPConfigs={ForEach=function(self,fn)
    local count=unknown and 64 or mounted and 63 or (footEntries or 85)-4
    for i=1,count do
        if fn(i,entry(i<=6 and 2 or i<=(mounted and 9 or 7) and 4 or 10)) then return end
    end
end}''')
regression = regression.replace('#calls==6', '#calls==85').replace(
    'entries=6 centered=1 pitch=1', 'entries=85 centered=6 pitch=6').replace(
    'split=1 speedOff=1 presets=3', 'split=6 speedOff=2 presets=6')
mock = r'''
local find=StaticFindObject
function StaticFindObject(name)
    if name:find("Default__KismetSystemLibrary",1,true) then
        return {IsValid=function() return true end,SphereTraceSingle=function(self,owner,eye,dest,radius,channel)
            if traceError then error("sweep unsupported") end
            traces=(traces or 0)+1
            lastSweep={owner=owner,eye=eye,dest=dest,radius=radius}
            assert(channel==1)
            if owner==pawn then
                assert(radius==60 or radius==120)
            else
                assert(owner==mount and (radius==36 or radius==60 or radius==120) and dest.X<eye.X)
            end
            if badTrace then return nil end
            if obstacle then return math.sqrt((dest.X-eye.X)^2+(dest.Y-eye.Y)^2+(dest.Z-eye.Z)^2)>obstacle end
            return wall==true or (radius==120 and narrow==true) or (radius>=60 and tight==true)
        end}
    end
    local socket=name:match("ESocketOffsetControlMode")
    if socket or name:match("ESPCameraStateOverrideConfigMode") then
        if noEnum then return nil end
        return {IsValid=function() return true end,ForEachName=function(self,fn)
            if socket then
                fn({ToString=function() return name.."::OtherMovement" end},2)
                fn({ToString=function() return name.."::ESocketOffsetControlMode_MAX" end},5)
            end
            fn({ToString=function() return name.."::"..(socket and "YawPitch" or "Override") end},socket and 3 or 9)
            fn({ToString=function() return name.."::"..(socket and "MovementAndViewRot" or "Additive") end},socket and 0 or 4)
        end}
    end
    if not name:match("ECameraSpecialMovementTypes") then return find(name) end
    if noEnum then return nil end
    return {IsValid=function() return true end,ForEachName=function(self,fn)
        local function emit(key,k)
            fn({ToString=function() return "ECameraSpecialMovementTypes::CSMT_"..key end},k)
        end
        emit("Vehicle_Fly",5);emit("Vehicle_Fly_SprintLoop",68)
        emit("TrackFlyLoop",3);emit("Vehicle_Drift",9);emit("Vehicle_Fly_New",8)
    end}
end
function FindObject() return nil end
local camera = package.loadlib
package.loadlib=function(path,name)
    if name=="centered_viewport" then
        assert(mode~="baseline")
        return function(...)
            if select("#",...)==0 then return "ready" end
            if select("#",...)==2 then
                local manager,enabled=...
                assert(manager==controller.PlayerCameraManager:GetAddress() and mode~="baseline")
                visibilityCalls=(visibilityCalls or 0)+1
                lastVisibility=enabled
                if enabled==1 then enabledCalls=(enabledCalls or 0)+1 end
                return visibilityResult or (enabled==1 and "applied" or "ready")
            end
            assert(select("#",...)==((...)==4 and 18 or (...)==1 and 13 or 12))
            lateRequest={...}
            assert(lateRequest[12]>=1 and lateRequest[12]<=((...)==4 and 1000000 or 100))
            assert(math.type(lateRequest[12])=="integer")
            return viewportReport or "queued"
        end
    end
    if name=="centered_baseline" then
        return function(p,d,...)
            if not p then return mode or "normal" end
            if p==9 then
                assert(d==17 and (...)==18)
                return coreReport
            end
            if p==11 or (p==1 and d and select("#",...)==2) then
                assert(mode~="baseline" and d==proxy.CameraEntryPointData:GetAddress())
                local comp,sys=...
                assert(comp==proxy:GetAddress() and sys==system:GetAddress())
                if p==11 then return "owners" end
                scope=2;audits=(audits or 0)+1;return "audit"
            end
            if p==7 or p==10 then
                assert(mode~="baseline" and d==1)
                local args={d,...}
                assert(#args==3*(mounted and 67 or footEntries or 85))
                assert(args[#args-2]==4 and args[#args-8]==2)
                if p==10 then
                    returning=(returning or 0)+1
                    return returnResult or "restored fields=43 maps=2 deferred=8"
                end
                resets=(resets or 0)+1
                if restoreError then error("underlying verification failed") end
                return restoreResult or "restored fields=98 maps=4"
            end
            if not d then
                if p==4 or p==8 then scoped=p==8 end
                if p==8 then flyingScans=(flyingScans or 0)+1;p=4 end
                assert(mode~="baseline" and p>=1 and p<=5)
                audits=(audits or 0)+1
                if p==1 then scope=2;return "audit" end
                if p>=3 then assert(scope==p-1);scope=p;return "scope" end
                assert(scope==5)
                return "curve links=4 present=4 resolved=4 conflicts=0 unverified=0"
            end
            assert(mode=="baseline" and p==1)
            inspected=(inspected or 0)+1
            if failedRead then return nil end
            return d==2 and "explore enabled=1 split=0.5" or "other"
        end
    end
    if name~="centered_menu" then
        assert(mode~="baseline","baseline tried to load the camera editor")
        local adjust=camera(path,name)
        return function(...)
            local result=adjust(...)
            local _,d,_,_,_,_,_,_,distance=...
            if simulateFlight and d==3 and scope==4 and distance and distance>=200 then
                local old=playerZoom or 330
                playerZoom=distance
                return ("flight array groups=3 shots=9 boostPreset=%d/%d/%d requested=%d boostRefresh=%s"):format(
                    old,old,old,distance,scoped and "scoped" or "shared")
            end
            return result
        end
    end
    assert(path:match("CenteredCamera\\menu%-v6164%.dll$"))
    if unavailable then return nil,"missing test panel" end
    return function(op,row,zoom,start,level,enabled,active,first,shoulder,tab,riding,mmax,mzoom,mstep,mside,mfirst,lift,bmax,bstart,bstep,bon,state,current,keep,support)
        if op==10 then return keepPref or "0" end
        if op==7 then return battlePrefs end
        if op==6 then return mountPrefs end
        if op==0 then return prefs end
        if op==1 then visible=false;return "closed" end
        if op==4 then return lostFocus and "hidden" or click or (alt and "mouse" or "visible") end
        if op==8 or op==9 then
            style=((style or 2)+(op==9 and 1 or -1))%3
            op=3
        end
        assert(op==2 or op==3 or op==5)
        visible=true; screen={row=row,zoom=zoom,start=start,level=level,enabled=enabled,active=active,first=first,shoulder=shoulder,
            tab=tab,riding=riding,mmax=mmax,mzoom=mzoom,mstep=mstep,mside=mside,mfirst=mfirst,lift=lift,
            bmax=bmax,bstart=bstart,bstep=bstep,bon=bon,state=state,current=current,keep=keep,support=support}
        if op==3 or op==5 then
            if noWrite then return "unsaved" end
            keepPref=tostring(keep)
            battlePrefs=("%d %d %d %d"):format(bmax,bstart,bstep,bon)
            mountPrefs=("%d %d %d %d %d %d"):format(mmax,mzoom,mstep,mside,mfirst,lift)
            prefs=("%d %d %d %d %d %d"):format(start,level,enabled,zoom,first,shoulder)
        end
        return "visible"
    end
end
function key(k)
    button=k;frame(0.03);button=nil;frame(0.03)
end
function tap(row,change)
    click=("click %d %d"):format(row,change);frame(.03);click=nil;frame(.03)
end
local components=pawn.K2_GetComponentsByClass
other={IsValid=function() return true end,GetAddress=function() return 200 end}
other.IsA=function() return true end
pawn.IsLocallyControlled=function() return not remote end
cameraActor={IsValid=function() return true end,GetAddress=function() return 201 end,
    IsA=function() return false end}
controller.IsLocalController=function() return not remote end
controller.GetViewTarget=function() if noTarget then return nil end; return external and other or alternate and cameraActor or pawn end
function mesh(id,owner,hidden)
    return {IsValid=function() return true end,GetAddress=function() return id end,
        GetOwner=function() return owner end,bOwnerNoSee=hidden,bHiddenInGame=hidden,writes=0,
        SetHiddenInGame=function(self,b,propagate)
            assert(propagate==false)
            self.writes=self.writes+1
            if self.reject then error("proxy visibility unavailable") end
            self.bHiddenInGame=b
        end,
        SetOwnerNoSee=function(self,b)
            self.writes=self.writes+1
            if self.reject then error("visibility unavailable") end
            self.bOwnerNoSee=b
        end}
end
body=mesh(10,pawn,false);hair=mesh(11,pawn,false);prehidden=mesh(12,pawn,true)
foreign=mesh(13,other,false)
meshes={body,hair,prehidden,foreign}
pawn.K2_GetComponentsByClass=function(self,cls)
    if cls.name:match("Engine%.MeshComponent$") then return meshes end
    return components(self,cls)
end
local function class(name)
    return function() return {GetFName=function() return {ToString=function() return name end} end} end
end
cameraActor.GetClass=class("SPCameraManagerProxyActor")
controller.PlayerCameraManager.GetClass=class("SPPlayerCameraManager")
mount=setmetatable({GetAddress=function() return 55 end},{__index=pawn})
proxy.GetOwner=function() return mount end
saddle=mesh(16,mount,false)
mount.K2_GetComponentsByClass=function(self,cls)
    if cls.name:match("Engine%.MeshComponent$") then return {saddle} end
    return components(self,cls)
end
function ride(yes)
    mounted=yes;controller.Pawn=yes and mount or pawn
    frame(.1);frame(.1)
end
function cameraAt(length,x,y,z)
    system.CoreModule={OriginCameraBoneInfo={SpringArmLength=length}}
    controller.PlayerCameraManager.GetCameraLocation=function() return {X=x,Y=y,Z=z} end
end
function applied(z,y,h)
    local c=calls[#calls]
    assert(c[2]==z and c[3]==(y or 0) and c[4]==(h or 0),table.concat(c,','))
end
function checkMeshes(hidden)
    assert(body.bOwnerNoSee==hidden and hair.bOwnerNoSee==hidden)
    assert(prehidden.bOwnerNoSee and prehidden.writes==0)
    assert(not foreign.bOwnerNoSee and foreign.writes==0)
end
'''


def launch(prefs="800 2 1 800 0 0", unavailable=False, mount_prefs="800 480 2 0 0 3", mode=None, battle_prefs="800 420 2 1", keep_pref="0"):
    env = LuaRuntime()
    env.execute(fixture)
    env.globals().mode = mode
    env.globals().battlePrefs = battle_prefs
    env.globals().mountPrefs = mount_prefs
    env.globals().prefs = prefs
    env.globals().keepPref = keep_pref
    env.globals().unavailable = unavailable
    env.execute(mock)
    env.execute(driver, name=r"@D:\Mods\CenteredCamera\Scripts\main.lua")
    return env


launch().execute("""
frame(1);frame(1);frame(1)
local _,hits=table.concat(events):gsub("off audit profile=foot curve links=4","")
assert(hits==1 and audits>=6)
ride(true)
assert(table.concat(events):find("off audit profile=mount"))
""")
launch("800 2 0 800 2 0").execute("frame(1);frame(1);assert(not audits and #calls==0)")
launch().execute(regression.replace("started v5", "started v6"))
env = launch()
env.execute('''
frame(1);frame(.02);check(800)
controller.bCinematicMode=true;key("Home");assert(not visible)
controller.bCinematicMode=false;key("Home");assert(visible and screen.row==1)
key("Left");check(760);assert(prefs=="760 2 1 760 0 0")
key("Down");key("Right");assert(screen.start==760)
key("Left");assert(prefs=="720 2 1 760 0 0");check(760)
key("Down");key("Left");assert(prefs=="720 1 1 760 0 0")
frame(.02,1);check(740);assert(screen.zoom==760)
key("Right");key("Right");assert(prefs=="720 3 1 760 0 0")
frame(.02,1);check(680)
for _,row in ipairs({5,6,7,12,13,4}) do key("Down");assert(screen.row==row) end
key("Left");assert(screen.active==1 and prefs=="720 3 0 760 0 0")
key("Home");assert(not visible)
speed=701;frame(1);check(680)
key("Home");lostFocus=true;frame(1);assert(not visible)
''')
off = launch(env.globals().prefs)
off.execute('''
frame(1);frame(1,1);key("Home")
assert(visible and screen.row==4 and screen.active==0 and screen.start==720)
key("Right");assert(prefs=="720 3 1 760 0 0")
frame(1);assert(#calls>0 and screen.active==1);check(720)
''')
# Exercise direct option jumps, the shared toggle and style changes through
# the same message protocol as the native click tests.
launch().execute("""
alternate=true;noMovement=true
frame(1);frame(.6);key("Home")
tap(5,2);assert(screen.first==2);tap(5,-2);assert(screen.first==0)
tap(3,1);tap(3,-2);assert(screen.level==1)
tap(1,-2);assert(screen.zoom==800)
tap(9,0);tap(6,-2);assert(screen.lift==1)
tap(6,2);assert(screen.lift==3)
for _,tab in ipairs({1,2,0}) do
    tap(tab+8,0)
    local saved=prefs..mountPrefs..battlePrefs
    tap(12,1);assert(style==0 and screen.tab==tab and screen.row==12)
    key("Left");assert(style==2 and prefs..mountPrefs..battlePrefs==saved)
    key("Down");assert(screen.row==13);key("Down");assert(screen.row==(tab==0 and 4 or 11))
    tap(11,-1);assert(screen.tab==tab and screen.active==0 and screen.enabled==0)
    key("Right");frame(.7);assert(screen.tab==tab and screen.active==1 and screen.enabled==1)
    assert(prefs..mountPrefs..battlePrefs==saved)
end
""")
for count in (85,87):
    preview=launch("440 2 1 800 2 0")
    preview.globals().footEntries=count
    preview.execute("""
    alternate=true;noMovement=true
    frame(1);frame(.6);frame(.1,1);applied(400)
    key("Home");controller.bShowMouseCursor=true
    for i=1,3 do
        tap(4,-1)
        assert(resets==i and screen.active==0 and screen.enabled==0)
        local before=#calls
        frame(1,1);frame(1,-1)
        assert(#calls==before and requested==0)
        tap(4,1)
        assert(screen.active==1 and screen.enabled==1 and #calls>before)
        applied(400)
    end
    restoreResult="restart expired or changed curve"
    tap(4,-1);assert(resets==4 and screen.active==1 and screen.enabled==0)
    assert(table.concat(events):find("live off restart expired or changed curve",1,true))
    tap(4,1);assert(screen.active==1 and screen.enabled==1)
    restoreError=true;tap(4,-1);assert(screen.active==1 and screen.enabled==0)
    assert(table.concat(events):find("live off restart verification unavailable",1,true))
    """)
for condition in ("remote=true","external=true","unknown=true",
                  "proxy.GetAddress=function() return 55 end","noTarget=true"):
    launch().execute("""
    alternate=true;noMovement=true;frame(1);frame(.6)
    """+condition+"""
    key("Home");tap(4,-1)
    assert(not resets and screen.active==1 and screen.enabled==0)
    """)
print("Live toggle, saved zoom, rejected restores, owner checks and restart fallback passed")
# Active, previously visited and brand new owners while Off. A switch
# must not turn default gameplay into another stream of camera edits.
# Exercise direct option jumps, the shared toggle and style changes through
# the same message protocol as the native click tests.
launch().execute("""
alternate=true;noMovement=true
frame(1);frame(.6);key("Home")
tap(5,2);assert(screen.first==2);tap(5,-2);assert(screen.first==0)
tap(3,1);tap(3,-2);assert(screen.level==1)
tap(1,-2);assert(screen.zoom==800)
tap(9,0);tap(6,-2);assert(screen.lift==1)
tap(6,2);assert(screen.lift==3)
for _,tab in ipairs({1,2,0}) do
    tap(tab+8,0)
    local saved=prefs..mountPrefs..battlePrefs
    tap(12,1);assert(style==0 and screen.tab==tab and screen.row==12)
    key("Left");assert(style==2 and prefs..mountPrefs..battlePrefs==saved)
    key("Down");assert(screen.row==13);key("Down");assert(screen.row==(tab==0 and 4 or 11))
    tap(11,-1);assert(screen.tab==tab and screen.active==0 and screen.enabled==0)
    key("Right");frame(.7);assert(screen.tab==tab and screen.active==1 and screen.enabled==1)
    assert(prefs..mountPrefs..battlePrefs==saved)
end
""")
for count in (85,87):
    for on_mount in (False,True):
        preview=launch("440 2 1 800 2 0")
        preview.globals().footEntries=count
        preview.globals().onMount=on_mount
        preview.execute("""
        alternate=true;noMovement=true;frame(1);frame(.6)
        local char=1
        pawn.GetAddress=function() return 100+char end
        proxy.GetAddress=function() return mounted and 901 or 200+char end
        proxy.CameraEntryPointData.GetAddress=function() return mounted and 902 or 300+char end
        for i=1,4 do char=i;frame(.6);frame(.6) end
        ride(true);frame(.7)
        if not onMount then ride(false);frame(.7) end
        key("Home")
        if onMount then tap(8,0) end
        restoreResult="restored fields=56 maps=4 deferred=24"
        tap(4,-1)
        assert(screen.active==0 and screen.enabled==0 and resets==1)
        local before=#calls
        frame(.65,1)
        assert(not returning)
        if onMount then ride(false) end
        char=3;frame(.65)
        assert(returning==1 and #calls==before)
        frame(.65);assert(returning==1)
        remote=true;char=2;frame(.7)
        assert(returning==1)
        remote=false;returnResult="restored fields=43 maps=2";frame(.7)
        assert(returning==2)
        char=1;frame(.7)
        assert(returning==2 and #calls==before)
        tap(4,1);frame(.7)
        assert(screen.active==1 and screen.enabled==1 and #calls>before)
        applied(440)
        """)
launch(mount_prefs="800 480 2 0 1 3").execute("""
alternate=true;noMovement=true;frame(1);ride(true);frame(.65)
frame(.15,-3);applied(600)
key("Home");tap(8,0);tap(4,-1)
assert(screen.active==0 and resets==1)
key("Home");key("Home");assert(screen.tab==0 and screen.row==4)
tap(4,1);assert(screen.active==1);applied(600)
assert(air[3]==600)
tap(4,-1);assert(screen.active==0 and resets==2)
""")
print("Four character switches, mounted Off, dismounted Off and return while disabled passed")
again = launch(off.globals().prefs)
again.execute('''
frame(1);frame(.02);check(720)
key("Home");key("Up");assert(screen.row==4)
key("Up");assert(screen.row==13);key("Up");assert(screen.row==12);key("Up");assert(screen.row==7)
key("Right");check(800);assert(prefs=="800 2 1 800 0 0")
key("Down");key("Down");key("Down");key("Down");noWrite=true;key("Left")
assert(prefs=="800 2 1 800 0 0" and table.concat(events):find("could not be saved"))
''')
launch().execute('''
frame(1);frame(.02);key("Home")
controller.bShowMouseCursor=true;alt=true;frame(.03,1);check(800);assert(visible)
tap(1,-1);assert(screen.zoom==760 and screen.start==760 and prefs=="760 2 1 760 0 0")
tap(2,-1);tap(3,1);tap(4,-1);assert(prefs=="720 3 0 760 0 0")
tap(7,0);assert(screen.row==7 and prefs=="720 3 0 760 0 0")
alt=false;controller.bShowMouseCursor=false;frame(.03);check(760)
frame(.03,1);check(680)
alt=true;controller.bShowMouseCursor=true;tap(1,1)
assert(prefs=="720 3 0 800 0 0")
alt=false;controller.bShowMouseCursor=false;frame(.03);check(680)
tap(7,1);check(800);assert(prefs=="800 2 1 800 0 0")
controller.bShowMouseCursor=true;frame(.03);assert(visible)
controller.bCinematicMode=true;frame(.03);assert(not visible)
''')
for mode in (1, 2, 3):
    launch(f"520 {mode} 1 600 0 0").execute('''
    frame(1);frame(.05)
    for i=1,90 do frame(.03,1) end
    check(40)
    for i=1,90 do frame(.03,-1) end
    check(600)
    key('Home');key('Right');check(600);assert(screen.zoom==640 and screen.start==520)
    frame(.03,-4);check(640)
    for i=1,40 do key('Left') end
    check(40);assert(screen.start==40 and screen.zoom==40)
    frame(.03,-5);check(40)
    ''')
    launch(f"60 {mode} 1 600 1 0").execute('''
    frame(1);frame(.02);check(60);checkMeshes(false)
    frame(.03,12);check(40);checkMeshes(false)
    frame(.03,1);check(1);checkMeshes(true)
    for _,n in ipairs({140,500,980,0}) do
        speed=n;frame(.6);check(1);checkMeshes(true)
    end
    assert(body.writes==1 and hair.writes==1)
    frame(.03,-12);check(40);checkMeshes(false)
    frame(.03,-1);assert(arm.TargetArmLength>40)
    for i=1,20 do frame(.03,-12) end
    check(600)
    ''')
short = launch("40 2 1 600 0 0")
short.execute('''
frame(1);frame(.02,1);check(40);checkMeshes(false)
key("Home");tap(5,1);assert(screen.first==1 and prefs=="40 2 1 600 1 0")
controller.bShowMouseCursor=true;frame(.03,1);check(40);checkMeshes(false)
controller.bShowMouseCursor=false;key("Home");frame(.03,1);check(1)
key("Home");tap(5,-1);check(40);checkMeshes(false)
key("Right");frame(.03,1);check(1);checkMeshes(true)
''')
launch(short.globals().prefs).execute("frame(1);frame(.03);check(40);checkMeshes(false)")
short.execute('''
tap(7,1);check(800);checkMeshes(false);assert(prefs=="800 2 1 800 0 0")
''')
for switch in ("controller.bCinematicMode=true", "external=true", "remote=true",
               "controller.Pawn=nil", "controller.Pawn=other", "meshes={}"):
    launch("40 2 1 600 1 0").execute('''
    frame(1);frame(.02);frame(.02,1);check(1);checkMeshes(true)
    ''' + switch + '''
    frame(.6);checkMeshes(false)
    controller.bCinematicMode=false;external=false;remote=false;controller.Pawn=pawn
    frame(.6);frame(.1);check(40)
    ''')
launch("40 2 1 600 1 0").execute('''
frame(1);frame(.05)
external=true;frame(.05,1);check(40);checkMeshes(false)
external=false;hair.reject=true;frame(.05,1);check(40);checkMeshes(false)
hair.reject=false;frame(.05,1);check(1);checkMeshes(true)
extra=mesh(14,pawn,false);table.insert(meshes,extra);frame(.6);assert(extra.bOwnerNoSee)
controller.PlayerCameraManager.GetCameraLocation=function() return {X=-260,Y=0,Z=50} end
frame(.7);frame(.03);check(40);checkMeshes(false);assert(not extra.bOwnerNoSee)
controller.PlayerCameraManager.GetCameraLocation=function() return {X=-40,Y=0,Z=50} end
frame(.03,1);check(1);fail=true;frame(.6);checkMeshes(false)
''')
launch("bad").execute("frame(1);frame(.05);check(800)")
launch(unavailable=True).execute("frame(1);frame(.05);key('Home');check(800)")
shoulder = launch("800 2 1 800 1 0")
shoulder.execute('''
frame(1);frame(.03);key("Home");tap(6,1)
assert(prefs=="800 2 1 800 1 1" and screen.shoulder==1)
assert(arm.SocketOffset.Y==70 and calls[#calls][3]==70 and arm.TargetArmLength==800)
for _,n in ipairs({140,500,980,0}) do
    speed=n;frame(.6);assert(arm.SocketOffset.Y==70 and calls[#calls][3]==70)
end
for i=1,23 do frame(.03,1) end
assert(arm.TargetArmLength==40 and arm.SocketOffset.Y==10)
frame(.03,1);check(1);checkMeshes(true)
frame(.03,-1);assert(arm.TargetArmLength==40 and arm.SocketOffset.Y==10)
tap(6,-1);check(40);checkMeshes(false)
tap(6,1);tap(7,1);check(800);assert(prefs=="800 2 1 800 0 0")
''')
proxy_fixture = '''
alternate=true
local manager=controller.PlayerCameraManager
back=180
manager.GetCameraLocation=function() return {X=-back,Y=0,Z=48} end
system.CoreModule={OriginCameraBoneInfo={SpringArmLength=40}}
frame(1);frame(.02);frame(.02,1);assert(calls[#calls][2]==40 and not body.bHiddenInGame)
'''
for condition in ("alternate=true", "noTarget=true"):
    launch("40 2 1 800 1 1").execute(proxy_fixture.replace("alternate=true",condition)+'''
    back=40;frame(.1)
    assert(body.bHiddenInGame and hair.bHiddenInGame and not body.bOwnerNoSee)
    assert(not foreign.bHiddenInGame and prehidden.writes==0)
    assert(calls[#calls][2]==1 and calls[#calls][3]==0)
    back=1;system.CoreModule.OriginCameraBoneInfo.SpringArmLength=1
    frame(.6);assert(body.bHiddenInGame)
    frame(.03,-1);assert(not body.bHiddenInGame and not hair.bHiddenInGame)
    assert(prehidden.bHiddenInGame and calls[#calls][2]==40 and calls[#calls][3]==10)
    ''')
for cancel in ("external=true", "controller.bCinematicMode=true", "remote=true", "frame(.03,-1)",
               "frame(1.7)", "hair.reject=true", "alternate=false"):
    launch("40 2 1 800 1 0").execute(proxy_fixture+cancel+'''
    back=40;frame(.2)
    assert(not body.bHiddenInGame and not hair.bHiddenInGame and prehidden.writes==0)
    assert(calls[#calls][2]==40)
    ''')
launch("40 2 1 800 1 0").execute(proxy_fixture+'''
back=40;frame(.2);assert(body.bHiddenInGame)
external=true;frame(.02)
assert(not body.bHiddenInGame and not hair.bHiddenInGame and calls[#calls][2]==40)
''')
# Reproduce the 10:52:17 transition. Touching a mesh asset is unsafe even
# inside pcall, so count lookup attempts independently of raised Lua errors.
for proxy_view in ("true", "false"):
    launch("800 3 1 800 2 0").execute("alternate="+proxy_view+"""
    local probes=0
    local function named(m,label)
        m.GetFName=function()
            if not label then error("missing component name") end
            return {ToString=function() return label end}
        end
        setmetatable(m,{__index=function(_,k)
            if k=="GetSkinnedAsset" or k=="StaticMesh" or k=="SkeletalMesh" then
                probes=probes+1;error("asset access")
            end
        end})
        return m
    end
    named(body,"CharacterMesh0");named(hair,"SkeletalMeshComponent_2")
    local unknown=named(mesh(51,pawn,false),nil)
    local face=named(mesh(52,pawn,false),"Body_Face_01")
    local boots=named(mesh(53,pawn,false),"SK_Boots_03")
    local leg=named(mesh(54,pawn,false),"LegsMesh")
    local hat=named(mesh(55,pawn,false),"Body_Hat")
    for _,m in ipairs({unknown,face,boots,leg,hat}) do table.insert(meshes,m) end
    local pitch=-26.7
    controller.PlayerCameraManager.GetCameraRotation=function() return {Yaw=0,Pitch=pitch} end
    local function hidden(m) return alternate and m.bHiddenInGame or m.bOwnerNoSee end
    frame(1)
    for i=1,20 do frame(.03,1) if calls[#calls][2]==40 then break end end
    cameraAt(40,-44.6,0,55.9);frame(.05,1);applied(1,0,6)
    cameraAt(1,-9.6,0,40.9);frame(.38)
    assert(hidden(body) and hidden(boots))
    pitch=-82.8;cameraAt(1,-19.9,0,54.8);frame(.1);applied(1,0,6)
    assert(hidden(body) and hidden(boots) and tilt[1]==83)
    cameraAt(1,14,0,64)
    frame(.06);frame(.06)
    for i=1,6 do
        pitch=-62;frame(.1);applied(1,0,6)
        assert(probes==0,"mesh asset lookup attempted")
        assert(not hidden(body) and not hidden(boots) and not hidden(leg))
        assert(hidden(hair) and hidden(unknown) and hidden(face) and hidden(hat))
        pitch=-89;frame(.6);assert(not hidden(body))
        pitch=-50;frame(.1);assert(not hidden(leg))
        pitch=-17;frame(.1);assert(hidden(body) and hidden(boots) and hidden(leg))
    end
    assert(table.concat(events):find("body view visible=3",1,true))
    pitch=-80;frame(.2);assert(not hidden(leg))
    cameraAt(1,3,0,65);frame(.1);assert(hidden(leg))
    cameraAt(1,16,24,65);frame(.1);assert(hidden(body))
    cameraAt(1,16,0,22);frame(.1);assert(hidden(body))
    cameraAt(1,16,0,65);frame(.1);assert(not hidden(body))
    frame(.03,-1);applied(40)
    for _,m in ipairs(meshes) do if m~=prehidden then assert(not hidden(m)) end end
    assert(prehidden.writes==0 and foreign.writes==0 and saddle.writes==0 and probes==0)
    """)
print("V6.8 body clearance and look-down replay passed on both routes with zero mesh asset lookups")

# Only the player's previously visible meshes may reappear. A pre-hidden
# part, foreign mesh and mount are untouched even if the player changes aim.
for proxy_view in ("true", "false"):
    launch("40 2 1 800 1 0").execute("alternate="+proxy_view+"""
    local function named(label)
        return function() return {ToString=function() return label end} end
    end
    body.GetFName=named("CharacterMesh0")
    hair.GetFName=named("Skinned_2")
    hair.GetSkinnedAsset=function() error("unexpected asset lookup") end
    local face=mesh(50,pawn,false);face.GetFName=named("Face")
    table.insert(meshes,face)
    local down=0
    controller.PlayerCameraManager.GetCameraRotation=function() return {Yaw=0,Pitch=down} end
    cameraAt(40,-40,0,45);frame(1);frame(.1,1);applied(1)
    cameraAt(1,-1,0,45)
    local function hidden(m) return alternate and m.bHiddenInGame or m.bOwnerNoSee end
    assert(hidden(body) and hidden(hair))
    key("Home");tap(5,1);assert(screen.first==2 and prefs=="40 2 1 800 2 0")
    cameraAt(1,17,0,64);down=289;frame(.2);frame(.06);frame(.06);applied(1,0,6)
    assert(not hidden(body) and hidden(hair) and hidden(face))
    local writes=body.writes
    down=-51;frame(.2);assert(not hidden(body) and body.writes==writes)
    down=-5;frame(.2);assert(hidden(body))
    down=-75;frame(.2);assert(not hidden(body))
    tap(5,-1);frame(.2);applied(1);assert(hidden(body) and screen.first==1)
    tap(5,1);frame(.2);frame(.06);frame(.06);assert(not hidden(body))
    frame(.2,-1);applied(40);checkMeshes(false)
    assert(not hidden(face) and prehidden.writes==0 and foreign.writes==0 and saddle.writes==0)
    """)
launch("40 2 1 800 2 0").execute("""
frame(1);frame(.02);key("Home");assert(screen.first==2)
tap(7,1);assert(screen.first==0)
""")
print("First-person body, pitch hysteresis, hair, local ownership and reset passed")
# Mounted settings are independent of the current wheel zoom and the on-foot profile.
# Footage from three character sizes. An invalid arm, a single transitional
# reading or a previous character's height must never authorize a reveal.
launch("40 2 1 800 2 0").execute("""
alternate=true
body.GetFName=function() return {ToString=function() return "CharacterMesh0" end} end
controller.PlayerCameraManager.GetCameraRotation=function() return {Yaw=0,Pitch=-85} end
frame(1)
for _,h in ipairs({63.6,38.6,3.7,0,-1.2,62.7}) do
    cameraAt(40,-40,0,h-10);frame(.12,1);applied(1,0,6)
    cameraAt(150,19,0,h);frame(.1);frame(.1);frame(.1);assert(body.bHiddenInGame)
    cameraAt(1,19,0,h+25);frame(.08);assert(body.bHiddenInGame)
    for j=1,3 do
        cameraAt(1,19,0,h+1-j);frame(.06)
        assert(body.bHiddenInGame==(j<3) and hair.bHiddenInGame)
    end
    cameraAt(1,19,0,h-16.6);frame(.1);assert(not body.bHiddenInGame)
    cameraAt(1,19,0,h+16.6);frame(.1);assert(not body.bHiddenInGame)
    cameraAt(1,19,0,h+24);frame(.1);frame(.1);frame(.1);assert(body.bHiddenInGame)
    cameraAt(1,19,0,h+1);frame(.1);assert(not body.bHiddenInGame)
    frame(.08,-1);applied(40);assert(not hair.bHiddenInGame)
end
assert(foreign.writes==0 and prehidden.writes==0)
""")
launch("440 2 1 800 1 0").execute("""
alternate=true;frame(1);ride(true);applied(480)
footEntries=87;ride(false);applied(440)
cameraAt(40,-40,0,45);frame(.12,12);frame(.12,12);applied(40)
frame(.12,1);applied(1);assert(body.bHiddenInGame)
frame(.1,-1);footEntries=86;frame(.8);frame(.1,1);applied(40);assert(not body.bHiddenInGame)
""")
print("Body height calibration, clearance loss, and 67 to 87 dismount passed")
# Model one camera update of delay. Start at both ends of each character's
# recorded height range and turn with no change in horizontal speed.
for stand, jog, fast, top, reach in ((63.6,68.4,68.1,699,22), (38.6,38.4,38.6,700,22),
                                    (3.7,4.0,3.8,724,14), (63.5,79.8,84.4,787,34)):
    for moving in (False, True):
        env=launch("40 2 1 800 2 0")
        g=env.globals()
        g.stand,g.jog,g.fast,g.top,g.reach,g.moving=stand,jog,fast,top,reach,moving
        env.execute("""
        alternate=true
        body.GetFName=function() return {ToString=function() return "CharacterMesh0" end} end
        local pitch,yaw=-89,0
        controller.PlayerCameraManager.GetCameraRotation=function() return {Yaw=yaw,Pitch=pitch} end
        cameraAt(40,-40,0,45);frame(1);frame(.08,1)
        local function update(v,z,dir,delay)
            speed,yaw=v,dir or 0
            local d,a=20+tilt[2],math.rad(yaw)
            cameraAt(1,d*math.cos(a),d*math.sin(a),z);frame(delay or .06)
            applied(1,0,6)
        end
        for i=1,7 do update(moving and top or 0,moving and fast or stand) end
        assert(tilt[2]==(moving and reach or 0) and not body.bHiddenInGame)
        local writes=body.writes
        for i=1,8 do update(0,stand) end
        assert(tilt[2]==0 and not body.bHiddenInGame)
        for i=1,7 do update(450,jog) end
        assert(tilt[2]>0 and tilt[2]<reach)
        for i=1,7 do update(top,fast) end
        assert(tilt[2]==reach and not body.bHiddenInGame)
        for _,dir in ipairs({45,90,135,180,-135,-90,-45,0}) do
            update(top,fast,dir)
            assert(tilt[2]==reach and not body.bHiddenInGame)
        end
        update(0,stand,90)
        assert(tilt[2]==reach)
        pawn.GetVelocity=function() return {X=0,Y=speed} end
        pitch=-75;update(top,fast,0,.2)
        assert(tilt[2]==reach and not body.bHiddenInGame and hair.bHiddenInGame)
        for i=1,8 do update(0,stand) end
        assert(tilt[2]==0 and body.writes==writes and not body.bHiddenInGame)
        assert(table.concat(events):find("pace=sprint",1,true))
        -- A transient height error is different from real obstruction.
        update(0,stand+24);update(0,stand+24);update(0,stand)
        assert(body.writes==writes)
        cameraAt(1,20,17,stand);frame(.06);assert(body.bHiddenInGame)
        update(0,stand);assert(not body.bHiddenInGame)
        cameraAt(1,5,0,stand);frame(.06);assert(body.bHiddenInGame)
        update(0,stand);assert(not body.bHiddenInGame)
        for i=1,7 do update(top,fast) end
        pitch=-10;update(top,fast)
        assert(tilt[2]==0 and body.bHiddenInGame)
        frame(.1,-1);applied(40);assert(not hair.bHiddenInGame)
        """)
print("Adaptive Body at four heights, both entry speeds, turns, brief gaps and obstruction passed")
# The fourth character's first reference was elevated even at rest. The
# camera settles before acceleration and may lag behind the next two steps.
launch("40 2 1 800 2 0").execute("""
alternate=true
body.GetFName=function() return {ToString=function() return "CharacterMesh0" end} end
local pitch=-24
controller.PlayerCameraManager.GetCameraRotation=function() return {Yaw=0,Pitch=pitch} end
cameraAt(40,-40,0,45);frame(1);frame(.08,1)
cameraAt(1,20,0,81.4);frame(.06);frame(.06);frame(.06)
assert(body.bHiddenInGame)
pitch=-58;cameraAt(1,23.3,0,63.1);frame(.06);assert(not body.bHiddenInGame)
local writes=body.writes
pitch=-89
for _,h in ipairs({63.6,63.4,62.9,63.5,62.7}) do
    cameraAt(1,20,0,h);frame(.06)
end
speed=507;cameraAt(1,20.6,0,77.3);frame(.06)
speed=787;cameraAt(1,21.6,0,78.4);frame(.06)
for _,h in ipairs({81.1,84.5,84.4,83.7,84.8,84.4}) do
    cameraAt(1,20+tilt[2],0,h);frame(.06)
end
assert(body.writes==writes and tilt[2]==34)
-- If the requested eye never arrives, give up the brief grace period.
cameraAt(1,20,0,84.4);frame(.06);frame(.06);assert(body.writes==writes)
frame(.1);assert(body.bHiddenInGame)
cameraAt(1,54,0,84.4);frame(.06);assert(not body.bHiddenInGame)
cameraAt(40,54,0,84.4);frame(.06);assert(body.bHiddenInGame)
""")
print("Fourth character settling, acceleration and blocked forward view passed")
switch_view = """
controller.GetViewTarget=function() return external and other or alternate and cameraActor or controller.Pawn end
proxy.GetOwner=function() return controller.Pawn end
function shadowPart(id,owner,hidden)
    local part=mesh(id,owner,hidden)
    part.CastShadow=true;part.bCastHiddenShadow=false
    part.SetCastHiddenShadow=function(self,on) self.bCastHiddenShadow=on end
    return part
end
function party(id,armLength)
    controller.Pawn=setmetatable({GetAddress=function() return id end},{__index=pawn})
    footEntries=id==74 and 87 or 85
    local head=shadowPart(id+100,controller.Pawn,false)
    local torso=shadowPart(id+200,controller.Pawn,false)
    torso.GetFName=function() return {ToString=function() return "CharacterMesh0" end} end
    meshes={head,torso}
    cameraAt(armLength,-armLength,0,45)
    frame(.08)
    return head,torso
end
local already=shadowPart(21,pawn,false);already.bCastHiddenShadow=true
local off=shadowPart(22,pawn,false);off.CastShadow=false
local private=shadowPart(23,pawn,true)
local missing=shadowPart(24,pawn,false);missing.SetCastHiddenShadow=nil
old=shadowPart(25,pawn,false)
meshes={already,off,private,missing,old}
cameraAt(40,-40,0,45);frame(1);frame(.08,1);applied(1,0,6)
assert(old.bCastHiddenShadow and already.bCastHiddenShadow and not off.bCastHiddenShadow)
assert(not private.bCastHiddenShadow and private.writes==0 and not missing.bCastHiddenShadow)
function restoredOld()
    assert(not old.bCastHiddenShadow and not old.bHiddenInGame and not old.bOwnerNoSee)
    assert(already.bCastHiddenShadow and not off.CastShadow and not private.bCastHiddenShadow)
end
"""
for route in ("true", "false"):
    launch("40 2 1 800 2 0").execute("alternate="+route+"\n"+switch_view+"""
    local previous=old
    local heights={83.6,38.8,3.7,68.6,83.6}
    for i,id in ipairs({71,72,73,74,71}) do
        local head,torso=party(id,i%2==0 and 40 or 1)
        applied(1,0,6);restoredOld()
        assert(not previous.bCastHiddenShadow and not previous.bHiddenInGame and not previous.bOwnerNoSee)
        assert(head.bCastHiddenShadow and torso.bCastHiddenShadow)
        controller.PlayerCameraManager.GetCameraRotation=function() return {Yaw=0,Pitch=-85} end
        cameraAt(1,19,0,heights[i]);frame(.06);frame(.06);assert(torso.bCastHiddenShadow)
        frame(.06);assert(not torso.bCastHiddenShadow and head.bCastHiddenShadow)
        previous=head
    end
    frame(.08,-1);applied(40);assert(not previous.bCastHiddenShadow)
    """)
for condition in ("remote=true", "external=true", "controller.bCinematicMode=true", "unknown=true",
                  "controller.PlayerCameraManager.GetAddress=function() return 303 end"):
    launch("40 2 1 800 2 0").execute("alternate=true\n"+switch_view+condition+"""
    local head=party(74,40);frame(.15);frame(2.2);restoredOld()
    assert(head.writes==0 and not head.bCastHiddenShadow)
    """)
launch("40 2 1 800 2 0").execute("alternate=true\n"+switch_view+"""
local head=party(74,150);restoredOld();assert(head.writes==0)
cameraAt(40,-40,0,45);frame(.12);applied(1,0,6);assert(head.bCastHiddenShadow)
head=party(72,150);frame(.1,-1);applied(60)
cameraAt(40,-40,0,45);frame(.2);assert(head.writes==0)
""")
print("First-person party handoff, height reset, shadow ownership and cancellation passed")

tabs = launch("600 2 1 800 1 0")
tabs.execute('''
frame(1);frame(.02,1);check(560)
key("Home");assert(screen.tab==0 and screen.riding==0)
key("PageDown");assert(screen.tab==1 and screen.mzoom==480 and screen.row==1)
tap(1,-1);tap(2,1);tap(3,1);tap(4,1);tap(5,1);tap(6,1)
assert(mountPrefs=="760 520 3 1 1 3" and prefs=="600 2 1 800 1 0")
tap(8,0);assert(screen.tab==0);tap(9,0);assert(screen.tab==1)
key("PageUp");assert(screen.tab==0)
ride(true);assert(screen.riding==1 and screen.tab==1)
applied(520,70);frame(.03,1);applied(440,70)
tap(8,0);tap(3,-1);applied(440,70)
assert(mountPrefs=="760 520 3 1 1 3" and prefs=="600 1 1 800 1 0")
ride(false);check(560);assert(screen.tab==0)
''')
launch(tabs.globals().prefs, mount_prefs=tabs.globals().mountPrefs).execute('''
frame(1);ride(true);applied(520,70)
key("Home");assert(screen.mstep==3 and screen.mfirst==1 and screen.lift==3)
tap(7,1);applied(480);assert(mountPrefs=="800 480 2 0 0 3" and prefs=="600 1 1 800 1 0")
for i=1,30 do tap(1,-1) end
frame(.1,5);frame(.1,1);applied(200);assert(screen.mzoom==200 and screen.mmax==200)
ride(false);check(600)
''')
trial = '''
alternate=true;cameraAt(40,-40,0,45)
frame(1);frame(.02,1);applied(1);assert(body.bHiddenInGame)
ride(true);applied(480);assert(not body.bHiddenInGame and saddle.writes==0)
frame(.03,12);applied(200)
cameraAt(200,-164,0,88);frame(.03,1);applied(1,0,55)
cameraAt(1,96,0,133);frame(.7);frame(.4);applied(1,0,55);assert(saddle.writes==0)
'''
launch("40 2 1 800 1 0", mount_prefs="800 480 2 0 1 2").execute(trial+'''
cameraActor.GetAddress=function() return 202 end
cameraAt(40,-40,0,45);ride(false);assert(restored and restored>0)
frame(.45);frame(.3);applied(1);assert(body.bHiddenInGame)
''')
for ending in ("", "frame(.03,-1);applied(200)", "key('Home');tap(5,-1);applied(480)",
               "cameraAt(1,35,0,78);frame(.25);frame(.3);applied(480)",
               "cameraAt(330,-330,0,82);frame(.25);frame(.3);applied(480)",
               "key('Home');tap(6,1);applied(1,0,75);tap(7,1);applied(480)"):
    launch("40 2 1 800 1 0", mount_prefs="800 480 2 0 1 2").execute(trial+ending+'''
    cameraAt(40,-40,0,45);ride(false);applied(40)
    frame(.45);frame(.3);applied(1)
    assert(body.bHiddenInGame and not saddle.bHiddenInGame and saddle.writes==0)
    frame(.05,-1);applied(40);assert(not body.bHiddenInGame)
    ''')
launch("40 2 1 800 1 0").execute('''
frame(1);frame(.05);frame(.05,1);check(1);ride(true)
frame(.1,12);frame(.1,1);applied(200)
key("Home");tap(8,0);tap(5,-1);ride(false);frame(1);frame(1);check(40);checkMeshes(false)
''')
launch("40 2 1 800 1 0", mount_prefs="800 480 2 0 1 2").execute('''
alternate=true;frame(1);ride(true);frame(.05,12);cameraAt(470,-470,0,65)
frame(.05,1);frame(1.7);applied(480);assert(saddle.writes==0)
''')
indoor = '''
alternate=true;cameraAt(40,-40,0,45)
frame(1);frame(.03,1);applied(1);assert(body.bHiddenInGame)
cameraAt(150,-150,40,44);frame(1.1);applied(40);assert(not body.bHiddenInGame)
for i=1,30 do frame(.4) end
applied(40);assert(body.writes==2)
cameraAt(40,-40,0,45)
'''
launch("40 2 1 800 1 0").execute(indoor+'''
frame(.35);applied(40);frame(.3);applied(1);assert(body.bHiddenInGame)
cameraAt(150,-150,40,44);frame(1.1);applied(40)
cameraAt(40,-40,0,45);frame(.4);frame(.4);applied(40)
''')
for cancel in ("frame(.02,-1)", "key('Home');tap(5,-1)", "external=true;frame(.3);external=false",
               "controller.bCinematicMode=true;frame(.1);controller.bCinematicMode=false"):
    launch("40 2 1 800 1 0").execute(indoor+cancel+'''
    frame(.4);frame(.4);assert(not body.bHiddenInGame and body.writes==2)
    ''')
launch("40 2 1 800 1 0").execute('''
unknown=true;frame(1);frame(.03,1);applied(40);checkMeshes(false)
''')
# Replay the observed stationary camera, while keeping the mesh visible until close.
for cancel in (False, True):
    launch("40 2 1 800 1 0").execute('''
    alternate=true;cameraAt(150,-150,2,43)
    frame(1);frame(.03,1);frame(1.7);frame(12);applied(40)
    assert(not body.bHiddenInGame and table.concat(events):find("waiting for close view"))
    '''+("frame(.1,-1)" if cancel else "")+'''
    cameraAt(40,-40,0,45);frame(.31);assert(not body.bHiddenInGame)
    frame(.31)
    '''+("applied(60);assert(not body.bHiddenInGame)" if cancel else "applied(1);assert(body.bHiddenInGame)"))

flight_test = '''
alternate=true
function flying(distance,fov,x,z)
    cameraAt(distance,-distance,0,90)
    system.CoreModule.OriginCameraBoneInfo.SocketOffset={X=x,Y=0,Z=z}
    controller.PlayerCameraManager.GetFOVAngle=function() return fov end
end
frame(1);ride(true)
assert(table.concat(flightModes,",")=="0,3,9,4" and modeMask==13)
assert(boostKeys[1]==-1 and boostKeys[2]==68)
assert(air[1]==32 and air[2]==16 and air[3]==800 and air[4]==0)
flying(200,80,0,-30);frame(.03,12);frame(.03,3);applied(200);frame(.03,1);applied(1,0,75)
cameraAt(1,33.9,-25.9,144.8);frame(.7);frame(.4);applied(1,0,75)
flying(88,85,39.8,45);frame(.22);applied(800)
flying(800,95,0,45);frame(.8);applied(800)
assert(table.concat(events):find("takeoff"))
'''
# Replay the 520-unit sprint camera with fresh movement offsets every frame.
# Sampling and per-frame correction are separate. Collision, pitch and field
# of view are still the game's, including during acceleration and landing.
fly_replay = """
alternate=true
function airborne(length,y,z,fov,dt,wheel)
    cameraAt(length,-length,y,90)
    local bone=system.CoreModule.OriginCameraBoneInfo
    bone.SocketOffset={X=0,Y=y,Z=z}
    controller.PlayerCameraManager.GetFOVAngle=function() return fov end
    frame(dt,wheel)
    assert(bone.SocketOffset.X==0 and bone.SocketOffset.Z==z)
    assert(controller.PlayerCameraManager:GetFOVAngle()==fov)
    assert(controller.PlayerCameraManager:GetCameraLocation().Y==y)
    return bone.SpringArmLength,bone.SocketOffset.Y
end
frame(1);ride(true)
"""
# Follow the last flight from the V6.12 clip. Keep the requested zoom
# independent of throttle. A held input must be reported even if writing
# the current arm succeeded on the previous frame.
launch(mount_prefs="800 800 2 0 1 3").execute("simulateFlight=true;"+fly_replay+"""
assert(not scoped)
speed=959;airborne(800,0,45,95,.2)
assert(scoped and playerZoom==800)
speed=1207;airborne(800,0,20,115,.2,4)
speed=1263;airborne(800,0,20,115,.05,11)
assert(scoped and playerZoom==200)
for i=1,11 do airborne(800,0,20,115,.06) end
local report=table.concat(events)
assert(report:find("boost player before=200/200/200 requested=200 refresh=scoped",1,true))
assert(report:find("flight boost mismatch arm=800.0 selected=200",1,true))
speed=1280;airborne(200,0,20,115,.4)
assert(table.concat(events):find("flight boost matched arm=200.0 selected=200",1,true))
airborne(200,0,20,115,.04,-7);airborne(480,0,20,115,.04,-8)
assert(playerZoom==800 and scoped)
speed=1299;airborne(800,0,20,115,.4,6);assert(playerZoom==560)
speed=1000;airborne(791.2,0,20.9,114.3,.16)
airborne(617,0,39.1,99.8,.16);airborne(560,0,45,95,.16,9)
assert(playerZoom==200 and scoped)
airborne(200,0,45,95,.2,-12);airborne(680,0,45,95,.05,-3)
assert(playerZoom==800 and scoped)
airborne(800,0,-30,90,.2);assert(not scoped)
""")
print("Flight replay at 95 and 115 degrees, stall detection, recovery and release passed")
for shoulder in (0,1):
    env=launch("440 2 1 800 2 0",mount_prefs=f"800 520 2 {shoulder} 1 3")
    env.globals().side=70*shoulder
    env.execute(fly_replay+"""
    local a,b=airborne(520,107.2,45,95,.2);assert(a==520 and b==side)
    a,b=airborne(520,120.3,20,115,.2);assert(a==520 and b==side)
    a,b=airborne(520,39.4,20,115,.02,-7);assert(a==800 and b==side);applied(800,side)
    for i=1,20 do
        a,b=airborne(520,87.2+i,20,115,.016,0);assert(a==800 and b==side)
    end
    a,b=airborne(520,side,20,115,.1);assert(a==800 and b==side)
    assert(table.concat(events):find("flight boost mismatch arm=520.0 selected=800",1,true))
    a,b=airborne(800,side,20,115,.4);assert(a==800 and b==side)
    assert(table.concat(events):find("flight boost matched arm=800.0 selected=800",1,true))
    a,b=airborne(520,96.6,20,115,.02,12);assert(a==320 and b==side)
    a,b=airborne(520,111.1,20,115,.02,3);assert(a==200 and b==math.min(50,side))
    a,b=airborne(520,176.2,20,115,.02,-12);assert(a==680 and b==side)
    a,b=airborne(528.7,172.1,25.4,110.7,.02,-3);assert(a==800 and b==side)
    a,b=airborne(520,102,45,95,.2);assert(a==800 and b==side)
    for _,s in ipairs({{150,80,20,115},{520,76,-30,90},{520,32,8,95},{520,42,45,120}}) do
        a,b=airborne(s[1],s[2],s[3],s[4],.02);assert(a==s[1] and b==s[2])
    end
    controller.bCinematicMode=true
    a,b=airborne(520,55,20,115,.02);assert(a==520 and b==55)
    controller.bCinematicMode=false;external=true
    a,b=airborne(520,55,20,115,.02);assert(a==520 and b==55)
    external=false;remote=true
    a,b=airborne(520,55,20,115,.2);assert(a==520 and b==55)
    remote=false;airborne(800,0,-30,90,.25);airborne(800,0,-30,90,.5)
    assert(table.concat(events):find("flight end"))
    ride(false);applied(440)
    """)
launch().execute("noEnum=true;"+fly_replay+"""
local a,b=airborne(330,120,20,115,.25);assert(a==330 and b==120)
""")
print("Normal and fast flight input replay, transitions, shoulder setting and dismount passed")

# Model two independent values. The previous frame's origin is discarded by
# the engine each tick. Only a change to the typed goal can move this view.
boost = fly_replay + """
local function prop(field,schema)
    return {
        GetFName=function() return {ToString=function() return field end} end,
        GetFullName=function() return "StructProperty Core."..field end,
        GetStruct=function() return schema end
    }
end
local info={GetFName=function() return {ToString=function() return wrong and "OtherInfo" or "SPCameraBoneInfo" end} end}
local function describe()
    return {ForEachProperty=function(self,fn)
        if wrapperOnly then return end
        if broken then error("no metadata") end
        fn(prop("OriginCameraBoneInfo",info))
        fn(prop("LastCameraBoneInfo",info))
        if not missing then fn(prop(desired and "DesiredCameraBoneInfo" or "TargetCameraBoneInfo",info)) end
        if ambiguous then fn(prop("DesiredCameraBoneInfo",info)) end
    end}
end
system.GetClass=function()
    return {ForEachProperty=function(self,fn) fn(prop("CoreModule",describe())) end}
end
function freshGoal(n)
    goal={SpringArmLength=n,SocketOffset={X=0,Y=0,Z=20}}
end
function fly(n,dt,wheel,fov,z)
    cameraAt(n,-n+30,0,90)
    local core=system.CoreModule
    if wrapperOnly then
        core.GetPropertyAddress=function() return 17 end
        core.GetStructAddress=function() return 18 end
    end
    if not structCore then
        core.GetClass=function()
            return {ForEachProperty=function(self,fn) fn(prop("LastCameraBoneInfo",info)) end,
                    GetSuperStruct=describe}
        end
    end
    if desired then core.DesiredCameraBoneInfo=goal else core.TargetCameraBoneInfo=goal end
    core.LastCameraBoneInfo={SpringArmLength=n,SocketOffset={X=0,Y=0,Z=20}}
    core.OriginCameraBoneInfo.SocketOffset={X=0,Y=0,Z=z or 20}
    controller.PlayerCameraManager.GetFOVAngle=function() return fov or 115 end
    frame(dt,wheel)
    assert(core.LastCameraBoneInfo.SpringArmLength==n and goal.SocketOffset.Z==(goalZ or 20))
    assert(controller.PlayerCameraManager:GetCameraLocation().X==-n+30)
    assert(not table.concat(events):find("check: "))
end
function requests()
    local _,n=table.concat(events):gsub("flight boost request field","")
    return n
end
"""
# The camera core in V6.13 exposed only the origin and a separate
# calculation unit. Recreate an origin that gets replaced every frame.
spring = boost.replace('local core=system.CoreModule','local core=system.CoreModule;core.SpringArmCalculationUnit=unit').replace(
    'fn(prop("OriginCameraBoneInfo",info))','''fn(prop("OriginCameraBoneInfo",info))
        fn({GetFName=function() return {ToString=function() return "SpringArmCalculationUnit" end} end,
            GetFullName=function() return struct and "StructProperty Core.Unit" or "ObjectProperty Core.Unit" end,
            GetStruct=function() return unit:GetClass() end})''') + """
missing=true
unit={CurrentSpringArm=initial,SolvedSpringArmLength=initial,CachedLastCameraBoneInfo=initial,
    GetAddress=function() return id or 901 end,IsValid=function() return not invalid end}
unit.GetClass=function()
    return {GetFName=function() return {ToString=function() return different and "OtherUnit" or "SPSpringArmCalculationUnit" end} end,
        ForEachProperty=function(self,fn)
            for _,key in ipairs({"CurrentSpringArm","SolvedSpringArmLength","CachedLastCameraBoneInfo",extra and "TargetArmLength" or nil}) do
                fn({GetFName=function() return {ToString=function() return key end} end,
                    GetFullName=function() return (integer and "IntProperty" or "FloatProperty").." Arm."..key end})
            end
        end}
end
freshGoal(initial)
fly(initial,.2)
fly(initial,.02,12*dir);fly(initial,.02,3*dir)
"""
for condition in ("", "struct=true", "extra=true", "integer=true", "different=true",
                  "invalid=true", "unit.CurrentSpringArm=325", "remote=true", "controller.bCinematicMode=true",
                  "controller.bShowMouseCursor=true", "swapUnit=true", "lowFov=109"):
    for initial,expected,direction in ((800,200,1),(200,800,-1)):
        env=launch(mount_prefs=f"800 {initial} 2 0 1 3")
        g=env.globals()
        g.initial,g.expected,g.dir=initial,expected,direction
        g.allowed=condition in ("","struct=true")
        env.execute(spring+condition+"""
        local before=unit.CurrentSpringArm
        for i=1,12 do
            if swapUnit then id=901+i end
            fly(initial,.05,nil,lowFov)
            if i<=2 then assert(unit.CurrentSpringArm==before) end
        end
        assert(unit.CurrentSpringArm==(allowed and expected or before))
        local _,requestsMade=table.concat(events):gsub("flight spring request field","")
        assert(requestsMade==(allowed and 1 or 0) and goal.SpringArmLength==initial)
        assert(unit.SolvedSpringArmLength==initial and unit.CachedLastCameraBoneInfo==initial)
        if allowed then
            for i=1,10 do fly(unit.CurrentSpringArm,.05) end
            assert(table.concat(events):find("flight boost matched arm="..expected))
        end
        """)
print("Spring unit boost replay, both directions, ownership and ambiguous input checks passed")
component = spring.replace('integer and "IntProperty" or "FloatProperty"',
                           'key=="CurrentSpringArm" and "ObjectProperty" or "FloatProperty"').replace(
    'freshGoal(initial)', """
child={TargetArmLength=initial,GetAddress=function() return 333 end,
       GetOwner=function() return foreignArm and other or cameraActor end,
       IsActive=function() return not inactive end,IsValid=function() return true end,
       IsA=function(self,cls) return not wrongType and cls.name=="/Script/Engine.SpringArmComponent" end}
unit.CurrentSpringArm=child
freshGoal(initial)""")
for condition in ("", "foreignArm=true", "inactive=true", "wrongType=true", "newValue=true"):
    env=launch(mount_prefs="800 800 2 0 1 3")
    g=env.globals()
    g.initial,g.dir=800,1
    env.execute(component+condition+"""
    for i=1,10 do fly(800,.05) end
    local expected=(inactive or foreignArm or wrongType) and 800 or 200
    assert(child.TargetArmLength==expected)
    if newValue then child.TargetArmLength=490 end
    fly(200,.2,0,95,45)
    assert(child.TargetArmLength==(newValue and 490 or 800))
    """)
print("Local spring component, foreign owner, inactive arm and release checks passed")

for initial, expected, direction in ((200,800,-1),(800,200,1)):
    env=launch(mount_prefs=f"800 {initial} 2 0 1 3")
    g=env.globals()
    g.initial,g.expected,g.dir=initial,expected,direction
    g.structCore,g.desired=direction==1,direction==1
    env.execute(boost+"""
    freshGoal(initial);fly(initial,.2)
    fly(initial,.02,12*dir);fly(initial,.02,3*dir)
    applied(expected)
    fly(initial,.05);fly(initial,.05);assert(goal.SpringArmLength==initial)
    fly(initial,.05);assert(goal.SpringArmLength==expected and requests()==1)
    for i=1,8 do fly(initial,.05) end
    assert(flyingScans>0 and requests()==1 and table.concat(events):find("flight boost mismatch"))
    for i=1,8 do fly(goal.SpringArmLength,.05) end
    assert(table.concat(events):find("flight boost matched") and requests()==1)
    fly(expected,.02,-dir);fly(expected,.08);fly(expected,.08)
    assert(goal.SpringArmLength==expected+40*dir and requests()==2)
    """)
for report,count in (("input=TargetCameraBoneInfo CameraCore",1),("no core struct",0),
                     ("input=LastCameraBoneInfo CameraCore",0),("CameraCore origin=unknown",0)):
    env=launch(mount_prefs="800 800 2 0 1 3")
    env.globals().coreReport=report
    env.globals().expected=count
    env.execute(boost+"""
    wrapperOnly=true;freshGoal(800);fly(800,.2)
    fly(800,.02,12);fly(800,.02,3)
    for i=1,10 do fly(800,.05) end
    assert(requests()==expected and goal.SpringArmLength==(expected==1 and 200 or 800))
    """)
for skip in ("missing=true", "wrong=true", "ambiguous=true", "broken=true",
             "remote=true", "external=true", "controller.bCinematicMode=true",
             "goal.SocketOffset.Z=45;goalZ=45", "goal.SocketOffset.X=5",
             "goal.SocketOffset.Y=70", "goal.SpringArmLength=440",
             "testFov=112", "testZ=40", "noEnum=true", "controller.bShowMouseCursor=true"):
    env=launch(mount_prefs="800 200 2 0 1 3")
    env.execute((("noEnum=true;" if skip=="noEnum=true" else "")+boost+"""
    freshGoal(200);fly(200,.2);fly(200,.02,-12);fly(200,.02,-3)
    """+skip+"""
    local prior=goal.SpringArmLength
    for i=1,14 do fly(200,.05,nil,testFov,testZ) end
    assert(prior==goal.SpringArmLength and requests()==0)
    """))
launch(mount_prefs="800 200 2 0 1 3").execute(boost+"""
freshGoal(200);fly(200,.2);fly(200,.02,-12);fly(200,.02,-3)
for i=1,12 do freshGoal(200+i);fly(200+i,.05) end
assert(requests()==0)
freshGoal(212);fly(212,.05);fly(212,.05,0,90,-30);fly(212,.05)
assert(requests()==0)
""")
print("Boost replay in both directions, delayed match, changing arms and target exclusions passed")

# A stationary mount can stay at the real 200 stop for more than a second.
parked = trial.split("cameraAt(1,96",1)[0]+"""
function stopCamera(back)
    cameraAt(200,-back,0,110)
    system.CoreModule.OriginCameraBoneInfo.SocketOffset={X=0,Y=0,Z=-25}
    controller.PlayerCameraManager.GetFOVAngle=function() return 65 end
end
stopCamera(161);frame(.7);frame(.5);stopCamera(241);frame(.5);applied(1,0,55)
"""
for finish in ("""
    cameraAt(1,96,0,133);frame(.2);frame(.25);applied(1,0,55)
    stopCamera(161);frame(.2);frame(.3);applied(480)
    """, "frame(.2,-1);applied(200)", "frame(3.6);applied(200)",
    "cameraAt(1,12,0,78);frame(.2);frame(.25);applied(480)"):
    launch("40 2 1 800 1 0",mount_prefs="800 480 2 0 1 2").execute(parked+finish)
launch("400 2 1 800 1 0",mount_prefs="800 800 2 0 1 3").execute(
    flight_test.replace("88,85,39.8,45","126.9,82.4,47.8,48.4")+"""
    flying(800,90,0,-30);frame(.2);frame(.55);applied(200)
    flying(200,80,0,-30);frame(.2);applied(1,0,75)
    """)
print("Delayed mount entry, cancellation, timeout, clearance and early takeoff passed")
for action in ("", "scroll", "off", "swap", "cinematic", "view"):
    env=launch("400 2 1 800 1 0", mount_prefs="800 800 2 0 1 3")
    env.execute(flight_test)
    if action=="scroll":
        env.execute('''
        frame(.1,2);applied(720);assert(air[3]==720)
        key("Home");tap(4,1);applied(720,70);assert(air[4]==70)
        tap(4,-1);frame(.03,-2);applied(800)
        ''')
    if action=="off": env.execute("key('Home');tap(5,-1)")
    if action=="cinematic": env.execute("controller.bCinematicMode=true;frame(.3);controller.bCinematicMode=false")
    if action=="view": env.execute("external=true")
    if action=="swap":
        env.execute("ride(false);applied(400);assert(air[3]==0);ride(true)")
    env.execute("flying(800,90,0,-30);frame(.2);frame(.55)")
    if action:
        env.execute("frame(.3);applied(800);assert(saddle.writes==0)")
    else:
        env.execute('''
        applied(200);flying(200,80,0,-30);frame(.2);applied(1,0,75)
        assert(table.concat(events):find("resuming after landing") and saddle.writes==0)
        ''')
launch("400 2 1 800 1 0", mount_prefs="800 800 2 0 1 3").execute('''
noEnum=true;frame(1);ride(true);applied(800)
assert(air[3]==0 and table.concat(events):find("movement names unavailable"))
''')
launch("40 2 1 800 1 0", mount_prefs="800 480 2 0 1 2").execute(trial+'''
local pitch,yaw=-75,179
mount.K2_GetActorRotation=function() return {Yaw=0} end
controller.PlayerCameraManager.GetCameraRotation=function() return {Yaw=yaw,Pitch=pitch} end
cameraAt(1,-60,0,132);frame(.2);frame(.3);applied(1,0,55)
assert(tilt[1]==75 and tilt[2]==44)
local before=#calls
for i=1,10 do frame(.01) end
assert(#calls==before)
for _,a in ipairs({-89,-45,-1,0,49,89,287}) do
    pitch=a;frame(.15);applied(1,0,55)
    local expected=-(a>180 and a-360 or a)
    assert(math.abs(tilt[1]-expected)<=1 and tilt[2]==44)
end
mount.K2_GetActorRotation=function() return {Yaw=-178} end
pitch=0;frame(.2);assert(tilt[1]==0 and tilt[2]==0)
mount.K2_GetActorRotation=nil;pitch=-60;frame(.2)
assert(tilt[1]==60 and tilt[2]==0)
cameraAt(1,35,0,78);frame(.25);frame(.3);applied(480)
assert(tilt[1]==0 and tilt[2]==0)
''')
# Readings from the Global camera-off session, decimated to focus on
# transitions. Replay at fixed intervals to test routing, not rendered motion.
fight = r'''
alternate=true
function scene(length,range,y,z,fov)
    cameraAt(length,-range,0,0)
    system.CoreModule.OriginCameraBoneInfo.SocketOffset={X=0,Y=y or 0,Z=z or 40}
    controller.PlayerCameraManager.GetFOVAngle=function() return fov or 80 end
end
frame(1)
'''
launch("560 2 1 800 1 0").execute(fight + '''
-- arm, range, lateral, height, FOV, expected native combat request
local readings={
    {221.8,227.9,68,-32.8,78.8,0},
    {303.2,305.1,20,18.5,82.9,0},
    {398.2,398.1,0,40,80,0},
    {414.1,414.8,0,40,80,420},
    {418.4,419.4,0,40,80,420},
    {419.6,420.7,0,40,80,420},
    {246.4,265.2,0,40,80,420},
    {183.7,193.5,0,40,80,420},
    {454.5,409.1,0,40,80,420},
    {420,408.5,0,40,80,420},
    {420,28.4,0,40,54.4,0},
    {420,34.7,0,40,55.7,0},
    {420,37.8,0,40,57.1,0},
    {420,41.1,0,40,58.9,0},
    {420,47.3,0,40,62.1,0},
    {420,63.5,0,40,66.4,0},
    {420,84.6,0,40,70.6,0},
    {420,108.5,0,40,73,0},
    {420,238,0,40,80,0},
    {420,310.1,0,40,80,0},
    {331,337.2,31.1,6.6,84.4,0},
    {220.1,240.5,70,-35,90,0},
    {220,247.3,70,-35,90,0},
}
for i,r in ipairs(readings) do
    scene(table.unpack(r,1,5));frame(.25)
    assert(requested==r[6],"unexpected combat request at sample "..i.." got "..tostring(requested))
    applied(560)
end
frame(.1,1);applied(520)
local trace=table.concat(events)
assert(trace:find("combat start") and trace:find("combat paused") and trace:find("combat end"))
assert(not trace:find("combat resumed"))
''')
# Close zoom, first person and combat can all use narrow fields of view.
launch("40 2 1 800 1 0").execute(fight+"""
scene(420,420);frame(.2);frame(.2);assert(requested==420)
scene(40,70,0,-19,60);frame(.2);frame(.6);frame(.2,-1)
applied(60)
""")
launch("40 2 1 800 1 0").execute(fight+"""
scene(40,40,0,-19,60);frame(.2,1);applied(1);assert(body.bHiddenInGame)
scene(420,420);frame(.2);frame(.2);assert(requested==420 and not body.bHiddenInGame)
scene(420,28,0,40,54.4);frame(.01,2);assert(requested==0)
scene(40,40,0,-19,60);frame(.2);frame(.35);frame(.35)
applied(1);assert(body.bHiddenInGame)
""")
fight_menu=launch("560 2 1 800 1 0")
fight_menu.execute(fight + '''
key("Home");tap(10,0);assert(screen.tab==2 and screen.state==0 and screen.current==420)
for _,row in ipairs({11,13,12,5}) do key("Up");assert(screen.row==row) end
for _,row in ipairs({12,13,11,1}) do key("Down");assert(screen.row==row) end
key("PageDown");assert(screen.tab==0);key("PageUp");assert(screen.tab==2)
tap(1,-1);tap(2,1);tap(3,1)
assert(battlePrefs=="760 440 3 1" and prefs=="560 2 1 800 1 0" and mountPrefs=="800 480 2 0 0 3")
key("Home")
scene(420,420);frame(.2);frame(.2);assert(requested==440)
key("Home");assert(screen.tab==2 and screen.riding==2)
frame(.2,-12);assert(requested==760 and screen.current==760 and screen.state==3)
applied(560);assert(battlePrefs=="760 440 3 1")
scene(760,310);frame(.2);frame(.3);assert(screen.state==3)
scene(760,762);frame(.2);frame(.3);assert(screen.state==4)
scene(760,28,0,40,54.4);frame(.2,12);assert(requested==0 and screen.state==2)
scene(760,310);frame(.2,1);assert(requested==0 and screen.current==760)
scene(760,750);frame(.2);assert(requested==0);frame(.25);assert(requested==0);frame(.26);assert(requested==760)
tap(4,-1);frame(.2,1);assert(requested==0 and screen.current==760);applied(560)
tap(4,1);frame(.2,12);assert(requested==180 and screen.current==180);applied(560)
frame(.2,1);assert(requested==180 and not body.bHiddenInGame)
tap(5,1);assert(requested==420 and battlePrefs=="800 420 2 1")
controller.bCinematicMode=true;frame(.01,-1);assert(requested==0 and not visible)
controller.bCinematicMode=false;scene(560,550,0,-35,90);frame(.2);frame(.2)
key("Home");assert(screen.tab==0);applied(560)
tap(10,0);tap(2,1);tap(3,-1);tap(4,-1);assert(battlePrefs=="800 440 1 0")
ride(true);assert(requested==0 and screen.tab==1);applied(480)
''')
launch(battle_prefs=fight_menu.globals().battlePrefs).execute(fight + '''
scene(410,410);frame(.2);frame(.2);frame(.2,-4);assert(requested==0);applied(800)
key("Home");assert(screen.tab==2 and screen.current==440 and screen.bstep==1 and screen.bon==0)
tap(4,1);frame(.2,1);assert(requested==420)
for i=1,20 do tap(1,-1) end
assert(screen.current==180 and screen.bstart==180 and screen.bmax==180)
''')
for override in ("remote=true","external=true","alternate=false","unknown=true","noTarget=true",
                 "scene(420,420,70,40,80)","scene(420,420,0,-35,80)","scene(420,420,0,40,90)"):
    launch().execute(fight + 'scene(420,420);'+override+';frame(.6);frame(.2);frame(.2);assert(requested==0)')
print("Combat menu, profile isolation, measured close-up replay, resume and cinematic exit passed")
# During a player-confirmed animation the wheel reached the on-foot profile.
# The arm, range and FOV samples are from V6.6. V6.6 stopped logging the
# vertical offset on exit, so sweep plausible values and both local routes.
for assumed_z in (-15, 0, 10, 19, 40):
    for direct in (True, False):
        animation = launch("800 3 1 800 1 0", battle_prefs="800 800 3 1")
        animation.globals().simZ = assumed_z
        animation.globals().direct = direct
        animation.execute(fight + """
        scene(800,800,0,40,80);frame(.2);frame(.2);assert(requested==800)
        scene(342.3,397,0,40,68.4);frame(.2);assert(requested==0)
        scene(340,198,0,40,80);frame(.2);assert(requested==0)
        alternate=not direct
        scene(440,455,0,simZ,80);frame(.2)
        scene(490,490,0,simZ,70);frame(.2)
        scene(520,520,10,simZ,70);frame(.2)
        for i=1,12 do frame(.03,1) end
        scene(274.4,273,-6.3,simZ,81.9);frame(.2)
        applied(800);assert(requested==0)
        alternate=true
        scene(800,817,0,-35,90);frame(.2);frame(.4);frame(.2,1)
        applied(760);assert(requested==0)
        """)
print("Animation wheel isolation passed at five simulated heights and both local view routes")
# Confirmed Ultimate at 10:36:48. Ordinary-looking frames appeared
# briefly between camera cuts. Keep the saved choice through all three.
launch("560 2 1 800 0 0", battle_prefs="800 800 3 1").execute(fight+"""
scene(800,800);frame(.2);frame(.2);assert(requested==800)
scene(310,69,0,39.8,62.3);frame(.2);assert(requested==0)
for _,cut in ipairs({{310,166,0,45.3,85.2},{837.2,541,0,43.2,87.4},{310,297,0,79.3,80}}) do
    scene(310,305);frame(.12);frame(.12);frame(.12);frame(.12,-1);assert(requested==0)
    scene(table.unpack(cut));frame(.12);assert(requested==0);applied(560)
end
scene(310,307,0,47.5,80);frame(.12);assert(requested==0)
scene(310,307);frame(.12);frame(.26);frame(.26);assert(requested==800);applied(560)
""")
# V6.7.1 replay. Short stretches of ordinary FOV at 11:06:30 and
# 11:06:34 used to release the selected zoom before a combo finished.
launch("800 3 1 800 2 0", battle_prefs="800 800 3 1").execute(fight + """
scene(800,796);frame(.2);frame(.2);assert(requested==800)
for _,brief in ipairs({.210,.214,.312}) do
    scene(280,277,15,40,100);frame(.15);assert(requested==0)
    scene(280,278);frame(.1);frame(.18,1);frame(brief,1);assert(requested==0)
    applied(800)
end
scene(280,277,15,40,100);frame(.15)
assert(not table.concat(events):find("combat resumed"))
scene(280,278);frame(.15);frame(.26);frame(.26);assert(requested==800)
scene(800,254);frame(.15);frame(.2);frame(.2)
local _,hits=table.concat(events):gsub("combat close view selected=800","")
assert(hits==1 and requested==800)
scene(800,774);frame(.15);frame(.25)
local trace=table.concat(events)
assert(trace:find("combat close view ended") and trace:find("zoom confirmed"))
assert(requested==800)
scene(800,810,0,-30,90);frame(.2);applied(800);assert(requested==0)
""")
print("Short combo cuts, wheel isolation and 800 to 254 distance mismatch passed")
# 11:31:11 switch into a different character's Ultimate. Even a long burst
# of wheel input before the close-up must leave both profiles intact.
swap = fight + """
scene(760,767);frame(.2);frame(.2);assert(requested==760)
scene(180,162,15,20,95);frame(.2);assert(requested==0)
controller.Pawn=setmetatable({GetAddress=function() return 77 end},{__index=pawn})
footEntries=87;frame(.1)
scene(318,335,15,0,72.9)
for i=1,10 do frame(.03,1);applied(440);assert(requested==0) end
scene(236,213,32.7,-2.7,71.9);frame(.3,1);applied(440)
"""
for enabled in (0,1):
    env=launch("440 2 1 800 2 0",battle_prefs=f"800 760 2 {enabled}")
    env.globals().custom=enabled==1
    env.execute(swap.replace("assert(requested==760)","assert(requested==(custom and 760 or 0))")+"""
    lateRequest=nil
    scene(200,214,75,-10,80);frame(.2,1);frame(.2,1)
    local bone=system.CoreModule.OriginCameraBoneInfo
    assert(bone.SpringArmLength==200 and bone.SocketOffset.Y==75)
    frame(.35,1);applied(440)
    for i=1,80 do frame(.2,1) end
    assert(bone.SpringArmLength==200 and bone.SocketOffset.Y==75 and bone.SocketOffset.Z==-10)
    assert(not lateRequest and requested==0 and table.concat(events):find("combat aim held"))
    applied(440)
    for _,cut in ipairs({{420,58,0,40,69.6},{230,85,15,0,90.8},{230,84,15,0,67.2},{230,224,15,0,80}}) do
        scene(table.unpack(cut));frame(.7,-1);applied(440);assert(requested==0)
        assert(system.CoreModule.OriginCameraBoneInfo.SpringArmLength==cut[1])
    end
    scene(420,420);frame(.1);frame(.25,1);applied(440);assert(requested==0)
    frame(.3);assert(requested==(custom and 760 or 0));applied(440)
    scene(760,760);frame(.15);frame(.3);frame(.12,1);assert(requested==(custom and 720 or 0))
    scene(440,452,0,-35,90);frame(.2);applied(440)
    """)
for finish in ("""
    scene(440,453,0,-9,90);frame(.2,1);applied(440);frame(.32);frame(.1,1);applied(400)
    ""","""
    ride(true);applied(480);ride(false);applied(440)
    ""","""
    scene(200,214,75,-10,80);external=true;frame(.3);frame(.7,1);applied(440)
    assert(system.CoreModule.OriginCameraBoneInfo.SocketOffset.Y==75)
    external=false;scene(230,216,15,0,80);frame(16);frame(.1,1);applied(400)
    """):
    launch("440 2 1 800 2 0",battle_prefs="800 760 2 1").execute(swap+finish)
print("Character switch, shoulder view, second Ultimate, independent zoom and recovery passed")
# Repeat fights, close-ups and remounts with the saved player settings.
cycles = launch("800 3 1 800 1 0",mount_prefs="800 800 2 0 1 3")
cycles.execute(fight + """
math.randomseed(2048)
key("Home")
for i=1,100 do
    scene(420,420);frame(.2);frame(.2)
    assert(requested>=180 and requested<=800)
    for k=1,30 do
        local chosen=requested
        scene(chosen,chosen)
        frame(.13,math.random(-12,12))
        assert(requested>=180 and requested<=800 and screen.current==requested)
        applied(800)
    end
    local prev=requested
    scene(prev,40,0,40,54.4);frame(.2,-1);assert(requested==0)
    scene(prev,prev,0,40,80)
    if i%2==0 then
        frame(.2);frame(.25);frame(.26);assert(requested==prev)
    end
    scene(800,800,0,-35,90);frame(.2);assert(requested==0);applied(800)
    assert(screen.current==prev and screen.state==0 and screen.riding==0)
    if i%10==0 then ride(true);applied(800);ride(false);applied(800) end
end
assert(visible)
assert(not table.concat(events):find("error"))
""")
print("100 cycles passed, 3000 random scroll inputs, 10 mount transitions")

baseline = launch(mode="baseline")
baseline.execute('''
local saved=prefs
cameraAt(260,-260,92,50)
system.CoreModule.OriginCameraBoneInfo.SocketOffset={X=0,Y=92,Z=45}
controller.PlayerCameraManager.GetFOVAngle=function() return 95 end
frame(1,1);assert(inspected==85 and #calls==0)
key("Home");assert(visible and screen.active==0 and screen.enabled==1)
frame(.4,-1);frame(.4,12)
assert(inspected==85 and #calls==0 and prefs==saved and body.writes==0)
assert(arm.TargetArmLength==280 and arm.SocketOffset.Y==80)
assert(table.concat(events):find("baseline asset explore enabled=1 split=0.5 count=6",1,true))
assert(table.concat(events):find("arm=260.0",1,true))
remote=true;frame(10);assert(inspected==85)
remote=false;ride(true);frame(.4);assert(inspected==152 and saddle.writes==0)
failedRead=true;frame(9);assert(#calls==0 and prefs==saved)
assert(table.concat(events):find("baseline measurement unavailable",1,true))
''')
launch(baseline.globals().prefs).execute("frame(1);frame(.02);check(800)")
launch(mode="error").execute('assert(not tick and #calls==0)')
print("Baseline one launch, no camera writes, menu status, failed reads and return to On passed")
print("V5 and V6.16 controls, flight settings, landing, cancellation, fallback and on-foot recovery passed")

# V6.15 routes. Keep ownership, cinematic gates and collision separate
# from native geometry tests. Each command is for exactly one viewport.
launch(mount_prefs="800 800 2 0 1 3").execute("simulateFlight=true;"+fly_replay+"""
speed=1234
airborne(800,0,45,95,.2)
airborne(800,0,20,115,.2,12);airborne(800,0,20,115,.05,3)
assert(lateRequest and lateRequest[1]==1 and lateRequest[4]==55)
assert(lateRequest[9]==80000 and lateRequest[10]==20000 and lateRequest[11]==1)
lateRequest=nil
airborne(200,0,20,115,.05);assert(not lateRequest)
airborne(200,0,20,115,.05,-12);airborne(200,0,20,115,.05,-3)
assert(lateRequest[9]==20000 and lateRequest[10]==80000 and lateRequest[11]==2 and traces==2)
assert(lastSweep.radius==120)
narrow=true;airborne(200,0,20,115,.05)
assert(lateRequest[11]==1 and traces==4 and lastSweep.radius==60)
narrow=false;badTrace=true;airborne(200,0,20,115,.05);assert(lateRequest[11]==0)
badTrace=false
wall=true;airborne(200,0,20,115,.05);assert(lateRequest[11]==0)
traceError=true;airborne(200,0,20,115,.05);assert(lateRequest[11]==0)
lateRequest=nil
airborne(200,0,45,95,.2);assert(not lateRequest)
controller.bCinematicMode=true;airborne(200,0,20,115,.2);assert(not lateRequest)
controller.bCinematicMode=false;external=true;airborne(200,0,20,115,.2);assert(not lateRequest)
""")
launch("800 2 1 800 2 0",battle_prefs="800 800 2 1").execute(fight + """
scene(800,800);frame(.15);frame(.15);for i=1,10 do frame(.03) end
assert(lateRequest and lateRequest[1]==2 and lateRequest[4]==5)
for id=71,74 do
    lateRequest=nil
    controller.Pawn=setmetatable({GetAddress=function() return id end},{__index=pawn})
    frame(.12);assert(not lateRequest)
    scene(800,152);frame(.2);assert(not lateRequest)
    scene(800,800);frame(.2);frame(.25);assert(not lateRequest)
    frame(.3);frame(.05);assert(lateRequest and lateRequest[1]==2 and lateRequest[4]==id)
    assert(lateRequest[12]>0 and lateRequest[12]<25)
    assert(lateRequest[9]==80000 and lateRequest[10]==80000)
    lateRequest=nil
    scene(800,800,0,40,52);frame(.02);assert(not lateRequest)
end
scene(800,152);frame(.2);assert(not lateRequest)
scene(800,800,0,-30,90);frame(.2);assert(not lateRequest)
""")
launch("800 2 1 800 2 0",battle_prefs="800 800 2 0").execute(fight+"""
scene(800,800);frame(.2);frame(.2);frame(.4);assert(not lateRequest)
""")
print("V6.15 viewport routing, sweep, boost limits, combat cuts and four handoffs passed")
# Recorded Global 16:57:58, 16:58:15 and 16:59:00. Both ramps must
# participate, with a new clearance check on every outward adjustment.
launch(mount_prefs="800 800 2 0 1 3").execute(fly_replay+"""
airborne(800,0,45,95,.2)
local function checkView(held,z,fov,wheel,target,safe)
    lateRequest=nil
    local old=traces or 0
    airborne(held,0,z,fov,.033,wheel)
    if not target then assert(not lateRequest);return end
    assert(lateRequest and lateRequest[1]==1 and lateRequest[9]==math.floor(held*100+.5))
    assert(lateRequest[10]==target*100 and lateRequest[11]==safe and lateRequest[12]==100)
    assert((traces or 0)-old==(target>held and (wall and 5 or 1) or 0))
end
checkView(800,44.2,95.6,12,320,1)
checkView(800,33.4,104.3,3,200,1)
checkView(800,23.9,111.9,0,200,1)
checkView(800,20,115,0,200,1)
for _,s in ipairs({{770.9,21.2,114},{701.6,24.1,111.7},{394,36.9,101.5},{320.8,40,99},{210,44.6,95.3}}) do
    checkView(s[1],s[2],s[3],0,200,1)
end
checkView(200,45,95,0)
checkView(200,43.75,96,-12,680,2)
checkView(200,27.5,109,-3,800,2)
checkView(200,20,115,0,800,2)
checkView(276.5,23.2,112.4,0,800,2)
wall=true;checkView(457.5,33.4,104.3,3,680,0)
wall=false;checkView(634.2,42.6,96.9,0,680,1)
checkView(200,45,95,0)
checkView(200,37.5,95.4,0)
checkView(200,20,104.3,0)
checkView(200,10.9,98.8,0)
controller.bCinematicMode=true;checkView(200,33.4,104.3,0)
controller.bCinematicMode=false;external=true;checkView(200,33.4,104.3,0)
""")
print("V6.15.2 boost entry, braking, reverse wheel, landing and obstruction replay passed")
launch(mount_prefs="800 800 2 0 1 3").execute(fly_replay+"""
airborne(800,0,45,95,.2)
tight=true
airborne(237,0,21.6,113.7,.016)
assert(lateRequest[11]==3 and lateRequest[13]==56300 and lastSweep.radius==36)
tight=false;obstacle=390
local before=traces
airborne(200,0,20,115,.016)
assert(traces-before==6 and lateRequest[10]==80000 and lateRequest[11]==1 and lateRequest[13]==37500)
obstacle=nil
for _,extra in ipairs({423,471,519,567,600}) do
    airborne(200,0,20,115,.016)
    assert(lateRequest[10]==80000 and lateRequest[13]==extra*100)
    assert(math.abs(lastSweep.dest.X-lastSweep.eye.X+extra*math.cos(math.rad(-12)))<.01)
end
wall=true;airborne(200,0,20,115,.016)
assert(lateRequest[11]==0 and lateRequest[13]==0)
wall=false;airborne(200,0,20,115,.016,1)
assert(lateRequest[10]==76000 and lateRequest[13]==56000)
badTrace=true;airborne(200,0,20,115,.016)
assert(lateRequest[11]==0 and lateRequest[13]==0)
""")
print("V6.15.5 tight turns, bounded partial clearance, outward recovery and new wheel input passed")
handoff = swap + """
function follow(length,range,y,z,fov,lag,dt)
    scene(length,range,y,z,fov)
    local bone=system.CoreModule.OriginCameraBoneInfo
    bone.RelLocationLagOffset={Y=lag}
    lateRequest=nil
    frame(dt or .025,1)
    assert(requested==0 and bone.SpringArmLength==length and bone.SocketOffset.Y==y)
    applied(440)
    if lateRequest then
        assert(lateRequest[1]==3 and lateRequest[4]==77 and lateRequest[10]==76000)
        assert(lateRequest[9]==math.floor(length*100+.5))
        return lateRequest[12]
    end
end
"""
launch("440 2 1 800 2 0",battle_prefs="800 760 2 1").execute(handoff+"""
-- Shoulder shot, then interpolation to normal combat. Ignore wheel input
-- during the entire sequence without leaving the player on the left.
for i=1,20 do assert(not follow(515.6-i*3,521-i*3,70,-30,80,0)) end
local w=follow(455,461,70,-30,80,0,.065)
assert(w and w<100)
for i=1,10 do w=follow(446.7,453,70,-30,80,0) end
assert(w==100)
assert(follow(446.2,453,36.3,3.7,80,0)==100)
assert(follow(420,441,0,40,80,20.8)==100)
assert(not follow(420,115,0,40,80,0))
assert(not follow(420,441,0,40,80,0))
scene(420,441);for i=1,24 do frame(.025) end
assert(requested==760)
""")
launch("440 2 1 800 2 0",battle_prefs="800 760 2 1").execute(handoff+"""
speed=699
for _,cut in ipairs({{458,93,0,14.4,50},{294,124,0,0,68},{540,593,0,220,85},
                     {490,490,0,20,70},{800,152,0,40,80},{446,453,36,4,80}}) do
    for i=1,23 do assert(not follow(table.unpack(cut))) end
end
for i=1,16 do assert(not follow(420,421,0,40,80,0)) end
assert(not follow(420,98,0,40,68,0))
for i=1,6 do assert(not follow(420,406,0,40,80,21.6)) end
local w=follow(420,406,0,40,80,21.6)
assert(w and w<100)
for i=1,9 do w=follow(420,406,0,40,80,21.6) end
assert(w==100)
controller.bCinematicMode=true;assert(not follow(420,406,0,40,80,21.6))
controller.bCinematicMode=false;assert(not follow(420,406,0,40,80,21.6))
assert(not follow(420,152,0,40,80,21.6))
scene(420,420);for i=1,24 do frame(.025) end
assert(requested==760 and table.concat(events):find("switch centering moving"))
""")
print("V6.15.2 shoulder and moving recovery, interrupted returns, wheel isolation and cinematic replay passed")
launch("440 2 1 800 2 0",battle_prefs="800 760 2 1").execute(handoff+"""
-- Simulate a dip below 400 between the observed 520 and 416 samples.
-- One continuous shoulder return can only acquire centering once.
for i=1,36 do follow(520-i*2,525-i*2,70,-30,80,0) end
for _,len in ipairs({420,398,381,372,398,416,470,462}) do
    assert(follow(len,len+6,70,-30,80,0)==100)
end
for i=1,50 do assert(follow(462,468,70,-30,80,0)==100) end
assert(follow(417.4,416,52.1,-12.1,80,0)==100)
assert(not follow(304.5,62,15.2,12.4,85.7,0))
for i=1,40 do assert(not follow(462,468,70,-30,80,0)) end
local _,starts=table.concat(events):gsub("switch centering shoulder","")
assert(starts==1)
""")
launch("440 2 1 800 2 0",battle_prefs="800 760 2 1").execute(handoff+"""
for i=1,35 do follow(462,468,70,-30,80,0) end
for i=1,23 do follow(420,421,0,40,80,0,.02) end
scene(420,421);frame(.06)
assert(requested==760)
scene(760,761);lateRequest=nil;frame(.02)
assert(lateRequest and lateRequest[1]==2 and lateRequest[12]==100)
""")
for fps in (30,60,120):
    for choice in (180,800):
        env=launch("440 2 1 800 2 0",battle_prefs=f"800 {choice} 2 1")
        env.globals().fps,env.globals().choice=fps,choice
        env.execute(fight+"""
        local dt=1/fps
        function holdAim()
            scene(200,214,75,-10,80)
            for i=1,fps do
                lateRequest=nil;frame(dt,1)
                assert(not lateRequest and requested==0)
                local b=system.CoreModule.OriginCameraBoneInfo
                assert(b.SpringArmLength==200 and b.SocketOffset.Y==75 and b.SocketOffset.Z==-10)
            end
            applied(440)
        end
        function settle()
            scene(choice,choice)
            local w,first=0,nil
            for i=1,fps do
                lateRequest=nil;frame(dt)
                if lateRequest then
                    assert(lateRequest[1]==2 and lateRequest[10]==choice*100)
                    first=first or i
                    local level=lateRequest[12]
                    assert(level>=w and level-w<=math.ceil(750/fps)+1)
                    w=level
                    if i-first>=fps*.2 then assert(w==100) end
                else assert(not first) end
            end
            assert(w==100 and requested==choice)
        end
        holdAim();settle();holdAim()
        -- Normal-looking gaps inside an Ultimate cannot start the ramp.
        for i=1,3 do
            scene(choice,choice)
            for j=1,math.floor(fps*.4) do frame(dt,1);assert(not lateRequest and requested==0) end
            scene(420,59,0,40,72.1);frame(dt,1);assert(not lateRequest and requested==0)
        end
        settle()
        """)
print("V6.15.3 aim isolation, single shoulder return, continuous handoff and 180/800 easing at 30/60/120 fps passed")
# Endpoints from the 17:47 fights. Intervening frames are synthetic.
exit_setup=fight+"""
local dt=1/fps
scene(startZoom,startZoom)
for i=1,fps do frame(dt) end
assert(requested==startZoom and lateRequest[1]==2 and lateRequest[12]==100)
function leaving(t,scroll)
    local len=startZoom+(endZoom-startZoom)*t
    scene(len,len,0,40-lift*t,80+wide*t)
    lateRequest=nil
    frame(dt,scroll)
    return lateRequest
end
"""
def exit_replay(start=180,end=320,lift=55,wide=0,fps=60):
    env=launch(f"{end} 2 1 800 2 0",battle_prefs=f"800 {start} 2 1")
    g=env.globals()
    g.startZoom,g.endZoom,g.lift,g.wide,g.fps=start,end,lift,wide,fps
    env.execute(exit_setup)
    return env

for fps in (30,60,120):
    for pair in ((180,320,55,0),(800,800,60,10),(800,320,55,0)):
        exit_replay(*pair,fps).execute("""
        local previous,count=1000000,0
        for i=1,fps do
            local t=math.min(1,i/(fps*.28))
            local command=leaving(t)
            if command then
                local wideSweep=math.abs(startZoom-endZoom)>=280
                assert(command[1]==4 and command[10]==endZoom*100 and command[11]==(wideSweep and 4 or 3))
                local initial=1/(fps*.28)
                assert(command[12]<=previous and command[13]==math.floor((startZoom+(endZoom-startZoom)*initial)*100+.5))
                assert(command[14]==math.floor(lift*(t-initial)*100+.5))
                assert(command[15]==math.floor((80+wide*initial)*100+.5))
                assert(lastSweep.owner==pawn and lastSweep.radius==(wideSweep and 120 or 60))
                assert(system.CoreModule.OriginCameraBoneInfo.SpringArmLength==startZoom+(endZoom-startZoom)*t)
                previous,count=command[12],count+1
            end
        end
        local duration=endZoom>startZoom and .50 or .42
        assert(math.abs(count-duration*fps)<1.01 and previous<=20000 and not lateRequest)
        assert(requested==0)
        applied(endZoom)
        """)
for interruption in ("scene(200,214,75,-10,80)", "scene(420,59,0,40,72.1)",
                     "controller.bCinematicMode=true", "external=true", "remote=true",
                     "cameraActor.GetAddress=function() return 202 end", "controller.Pawn=mount",
                     "wall=true", "traceError=true", "badTrace=true", "scene(185,185,0,39.8,80)"):
    exit_replay().execute("""
    assert(leaving(.2)[1]==4)
    scene(250,250,0,12.5,80)
    lateRequest=nil
    """+interruption+"""
    frame(.016)
    assert(not lateRequest)
    """)
exit_replay().execute("assert(leaving(.2)[1]==4 and not leaving(.6,1))")
exit_replay().execute("assert(not leaving(1))")
exit_replay().execute("""
assert(leaving(.2)[1]==4)
viewportReport="exit turn arm=240 selected=320"
leaving(.4)
assert(not leaving(.6))
""")
exit_replay().execute("""
scene(420,59,0,40,72.1);frame(.02);assert(not leaving(.2))
""")
exit_replay(lift=60,wide=10,fps=75).execute("""
controller.PlayerCameraManager.GetCameraRotation=function() return {Yaw=0,Pitch=0} end
local first=leaving(3.3/140)
assert(first[16]==18330 and first[17]==0 and first[11]==3)
assert(math.abs(lastSweep.eye.X+320)<.01 and math.abs(lastSweep.dest.X+183.3)<.01)
for i=1,37 do
    local nextRequest=leaving(1)
    assert(nextRequest[1]==4 and nextRequest[16]==first[16] and nextRequest[17]==first[17])
end
for i=1,5 do leaving(1) end
assert(not lateRequest and table.concat(events):find("combat exit complete"))
""")
exit_replay().execute("""
obstacle=30
assert(leaving(.05)[11]==1)
assert(not leaving(.75))
assert(table.concat(events):find("combat exit blocked"))
""")
print("V6.15.5 gradual and abrupt combat exits, aim, cut, wheel, owner and obstacle cancellation passed")
# 18:38:33: pausing the combat camera restored its keyframes one tick
# before the arm went outside the blend. The excursion length was not logged.
for fps in (30,60,75,120):
    exit_replay(lift=60,wide=10,fps=fps).execute("""
    for i=1,math.floor(fps*.20) do
        assert(leaving(i/(fps*.34))[1]==4)
        assert(requested==180,"combat keys released during the exit")
    end
    assert(table.concat(events):find("combat paused"))
    for _,arm in ipairs({344,338,326,320}) do
        scene(arm,arm,0,-12,89)
        lateRequest=nil;frame(1/fps)
        assert(lateRequest and lateRequest[1]==4 and lateRequest[10]==32000)
    end
    for i=1,fps do leaving(1) end
    assert(requested==0 and not lateRequest and table.concat(events):find("combat exit complete"))
    """)
for interruption in ("scene(200,214,75,-10,80)", "scene(420,59,0,40,72.1)",
                     "controller.bCinematicMode=true", "wall=true", "scene(500,500,0,-18,90)",
                     "controller.Pawn=mount", "external=true", "scene(168,168,0,16,84)"):
    exit_replay(lift=60,wide=10).execute("""
    for i=1,10 do assert(leaving(i/22)[1]==4) end
    assert(requested==180)
    lateRequest=nil
    """+interruption+"""
    frame(.016)
    assert(not lateRequest and requested==0,"interruption kept the combat hold")
    """)
print("V6.15.6 combat key release, overshoot, zoom bounds and same-tick interruptions passed")
# 18:55:11 held 179.2 / Z 36.2 after aim. At 19:00:07 the other
# exit started at 182.8 / Z 38.8. Intervening frames are synthetic.
for fps in (30,60,75,120,165):
    for arm,z in ((179.2,36.2),(180,40)):
        env=exit_replay(fps=fps)
        env.globals().restArm,env.globals().restZ=arm,z
        env.execute("""
        local dt=1/fps
        scene(200,214,75,-10,80)
        for i=1,math.ceil(.35*fps) do
            lateRequest=nil;frame(dt)
            assert(not lateRequest or lateRequest[1]~=4)
        end
        scene(restArm,182,0,restZ,80)
        for i=1,math.ceil(1.4*fps) do
            lateRequest=nil;frame(dt)
            assert(not lateRequest or lateRequest[1]~=4)
        end
        assert(requested==180 and lateRequest[1]==2 and lateRequest[12]==100)
        local first,last,drop
        for i=1,fps do
            local t=math.min(1,i/(.42*fps))
            local len=restArm+(320-restArm)*t
            local height=restZ-(restZ+20)*t
            scene(len,len,0,height,80+10*t)
            lateRequest=nil;frame(dt)
            if lateRequest and lateRequest[1]==4 then
                first=first or i
                drop=drop or math.floor(100*(height+20)+.5)
                local u=(i-first)*dt/.5
                assert(lateRequest[18]==drop and lateRequest[10]==32000 and requested==180)
                assert(lateRequest[12]==math.floor(1000000*(1-u)^2*(1+2*u)+.5))
                assert(not last or lateRequest[12]<last)
                last=lateRequest[12]
            elseif first then
                assert((i-first)*dt>=.5-1e-6 and requested==0)
            end
        end
        assert(first and first<=3 and not lateRequest and requested==0)
        assert(table.concat(events):find("combat exit complete"))
        """)
exit_replay().execute("""
-- A suspension on the first step must not release the presets first.
scene(204,207,0,29,81.7)
lateRequest=nil;frame(.099)
assert(lateRequest and lateRequest[1]==4 and requested==180)
assert(table.concat(events):find("combat exit deferring preset restore"))
scene(200,214,75,-10,80)
lateRequest=nil;frame(.015)
assert(not lateRequest and requested==0)
""")
print("V6.15.7 verified post-aim and normal exits at 30/60/75/120/165 fps and first-tick restore ordering passed")
visibility_fixture = r"""
local find=StaticFindObject
local world={IsValid=function() return true end,GetAddress=function() return 901 end}
local function configure(m,n)
    m.DitherByCameraOption=n
    m.edits=0
    m.IsA=function(self,cls) return cls.name=="/Script/Engine.SkinnedMeshComponent" end
    m.SetDitherByCameraOption=function(self,k)
        assert(k==0 or k==4 or k==9)
        self.edits=self.edits+1
        self.DitherByCameraOption=k
        if self.fail then self.fail=false;error("test setter interrupted") end
    end
    return m
end
configure(body,0);configure(hair,4);configure(foreign,0);configure(prehidden,4);configure(saddle,0)
pawn.GetWorld=function() return world end
function newNPC(id,x)
    local a={bHidden=false,x=x}
    a.IsValid=function(self) return not self.expired end
    a.GetAddress=function() return id end
    a.IsA=function(self,c)
        if c.npc then return (self.kind or "SceneNPCActor")==c.kind end
        return c.name=="/Script/Engine.Actor" or (not self.prop and c.name=="/Script/Engine.Pawn")
    end
    a.IsPlayerControlled=function(self) return self.player==true end
    a.GetWorld=function(self) return self.world or world end
    a.K2_GetActorLocation=function(self) return {X=self.x,Y=self.y or 0,Z=self.z or 0} end
    a.part=configure(mesh(1000+id,a,false),0)
    a.K2_GetComponentsByClass=function(self,cls) return {self.part} end
    return a
end
npc=newNPC(31,-120);far=newNPC(32,1000);peer=newNPC(33,30);peer.player=true
hiddenNpc=newNPC(34,-120);hiddenNpc.bHidden=true
elsewhere=newNPC(35,-120);elsewhere.world={IsValid=world.IsValid,GetAddress=function() return 902 end}
already=newNPC(36,-120);already.part.DitherByCameraOption=9
citizens={npc,far,peer,hiddenNpc,elsewhere,already}
function FindObject(kind,name)
    assert(kind=="Class")
    return {npc=true,kind=name,IsValid=world.IsValid,GetFName=function() return {ToString=function() return name end} end}
end
function StaticFindObject(path)
    if path:find("EDitherByCameraOption",1,true) then
        return {IsValid=world.IsValid,ForEachName=function(self,fn)
            for name,index in pairs({FollowMesh=0,ForceOn=4,ForceOff=9}) do
                if not missingEnum or index~=9 then
                    fn({ToString=function()return "EDitherByCameraOption::"..name end}, index)
                end
            end
        end}
    end
    if path:find("Default__GameplayStatics",1,true) then
        return {IsValid=world.IsValid,GetAllActorsOfClass=function(self,owner,cls,out)
            assert(owner==controller.Pawn and cls.npc)
            queries=(queries or 0)+1
            if badNpc then error("test unsupported NPC lookup") end
            for _,a in ipairs(citizens) do if a:IsA(cls) then out[#out+1]=a end end
        end}
    end
    return find(path)
end
local function reflection(name,kind)
    return {IsValid=function() return true end,
            GetFName=function() return {ToString=function() return name end} end,
            GetFullName=function() return (kind or "Class").." /Script/SPGameFramework."..name end}
end
local command=reflection("SetIgnoreDither","Function")
command.ForEachProperty=function(self,fn)
    local flag=reflection("In_IgnoreDither",badType and "IntProperty" or "BoolProperty")
    local reason=reflection("InReason","EnumProperty")
    if order==2 then fn(reason) end
    fn(flag)
    if order==1 then fn(reason) end
    if unknownArg then fn(reflection("Other","IntProperty")) end
end
local schema=reflection("SPCameraGameSystem")
schema.ForEachFunction=function(self,fn) if not missingCommand then fn(command) end end
system.GetClass=function() return schema end
local enumReason=reflection("ECameraIgnoreDitherReason","Enum")
enumReason.ForEachName=function(self,fn)
    fn(reflection("ECameraIgnoreDitherReason::Dialogue").GetFName(),1)
    if not badReason then fn(reflection("ECameraIgnoreDitherReason::CameraDebugger").GetFName(),11) end
end
ignoreCalls={}
function system:SetIgnoreDither(a,b)
    if order==2 then a,b=b,a end
    assert(type(a)=="boolean" and ((not order and b==nil) or (order and b==11)))
    self.ignoring=a
    table.insert(ignoreCalls,a)
    if rejectCommand or (rejectRelease and not a) then
        rejectCommand,rejectRelease=false,false
        error("camera control interrupted")
    end
end
-- The live game exposed a value without IsValid on this route. NPCs
-- should use camera and mesh controls even with no pedestrian manager.
local oldFind=FindFirstOf
flowLookups=0
function FindFirstOf(s)
    if s=="NPCFlowManager" or s=="NPCDataManager" then
        flowLookups=flowLookups+1
        return {NPCDataManager={NPCFlowConfig={CameraHideCheckRadius=92.5}}}
    end
    return oldFind(s)
end
function setupFlow(kind,number)
    flowFixture=true
    local schema=reflection("NPCFlowManager")
    schema.ForEachProperty=function(self,fn)
        fn(reflection("NPCFlowConfig",kind or "ObjectProperty"))
    end
    local cfgClass=reflection("NPCFlowConfig")
    cfgClass.ForEachProperty=function(self,fn)
        fn(reflection("CameraHideCheckRadius",number or "FloatProperty"))
        if not missingRatio then fn(reflection("CollisionFadeRatio",ratioKind or "FloatProperty")) end
    end
    cfg=reflection("ActiveFlow")
    cfg.GetAddress=function() return 191 end
    cfg.GetClass=function() return cfgClass end
    cfg.CameraHideCheckRadius=92.5
    cfg.CollisionFadeRatio=0.25
    cfg.CameraAroundCheckRadius=177
    cfg.PlayerStationaryCheckRadius=31
    data=reflection("ActiveData")
    data.GetAddress=function() return 190 end
    data.NPCFlowConfig=cfg
    data.GetClass=function() return schema end
    data.GetWorld=function() return world end
    local findClass,findInstance=FindObject,FindFirstOf
    function FindObject(category,name)
        if name=="NPCFlowManager" then return schema end
        return findClass(category,name)
    end
    function FindFirstOf(name)
        if name=="NPCFlowManager" then flowLookups=flowLookups+1;return data end
        return findInstance(name)
    end
end
local oldStatic=StaticFindObject
function StaticFindObject(path)
    if path:find("SPCameraGameSystem:SetIgnoreDither",1,true) then
        if not missingCommand and not classLookup then return command end
        return nil
    end
    if path:find("ECameraIgnoreDitherReason",1,true) then return enumReason end
    return oldStatic(path)
end
function verifyControls(cam)
    assert((system.ignoring or false)==cam,table.concat(events," "):sub(-400))
    assert((flowFixture or flowLookups==0) and not enabledCalls)
    assert(not table.concat(events):find("method 'IsValid'",1,true))
end
function startVisible(route)
    alternate=route~=false;noMovement=true
    frame(1);frame(.2);key("Home")
    assert(screen.keep==0 and not visibilityCalls)
    tap(13,-1)
    assert(screen.keep==1 and keepPref=="1" and not enabledCalls)
end
function untouched()
    assert(foreign.edits==0 and prehidden.edits==0 and already.part.edits==0)
    assert(peer.part.edits==0 and hiddenNpc.part.edits==0 and elsewhere.part.edits==0 and far.part.edits==0)
end
"""


def close_test(code, prefs="120 2 1 800 2 0"):
    env=launch(prefs, mount_prefs="800 200 2 0 1 3")
    env.execute(visibility_fixture)
    env.execute(code)


close_test("""
visibilityResult="unavailable OnAudioFadeChangeEvent bHidden"
startVisible()
assert(screen.support==1 and lastVisibility==0)
assert(body.DitherByCameraOption==9 and hair.DitherByCameraOption==9 and npc.part.DitherByCameraOption==9)
for i=1,60 do frame(.01) end
assert(queries==2 and body.edits==1 and npc.part.edits==1)
untouched()
npc.x=700;frame(.2);assert(npc.part.DitherByCameraOption==0)
npc.x=-120;frame(.2);assert(npc.part.DitherByCameraOption==9)
controller.bCinematicMode=true;frame(.01)
assert(body.DitherByCameraOption==0 and hair.DitherByCameraOption==4 and npc.part.DitherByCameraOption==0)
controller.bCinematicMode=false;frame(.2);key("Home")
tap(9,0);assert(screen.tab==1);tap(13,1)
assert(screen.keep==0 and keepPref=="0" and body.DitherByCameraOption==0)
tap(10,0);tap(13,-1);assert(screen.tab==2 and body.DitherByCameraOption==9)
tap(8,0);tap(7,1);assert(screen.keep==1)
tap(4,-1);assert(screen.active==0 and npc.part.DitherByCameraOption==0 and hair.DitherByCameraOption==4)
untouched()
""")
close_test("""
cameraAt(40,-40,0,45);startVisible();key("Home");frame(.03,1);applied(1);assert(body.bHiddenInGame)
assert(body.DitherByCameraOption==0 and npc.part.DitherByCameraOption==9)
frame(.03,-1);assert(not body.bHiddenInGame);frame(.2)
assert(body.DitherByCameraOption==9)
ride(true);cameraAt(200,-200,0,45);frame(.3)
assert(body.DitherByCameraOption==0 and saddle.DitherByCameraOption==9 and npc.part.DitherByCameraOption==9)
frame(.03,1);applied(1,0,75)
cameraAt(1,33.9,-25.9,144.8);frame(.7);frame(.4);applied(1,0,75)
assert(saddle.DitherByCameraOption==0 and npc.part.DitherByCameraOption==9)
key("Home");tap(13,1);assert(npc.part.DitherByCameraOption==0 and screen.keep==0)
untouched()
""","40 2 1 800 1 0")
close_test("""
startVisible();npc.part.DitherByCameraOption=4
frame(.2);frame(.2);tap(13,1)
assert(npc.part.DitherByCameraOption==4 and npc.part.edits==1)
tap(13,-1);remote=true;frame(.01)
assert(body.DitherByCameraOption==0 and npc.part.DitherByCameraOption==4)
remote=false;frame(.2);external=true;frame(.01);assert(body.DitherByCameraOption==0)
""")
for setup, expected in (('visibilityResult="external"',3),('body.fail=true',4)):
    close_test(setup+f"""
    startVisible();assert(screen.support=={expected})
    assert(body.DitherByCameraOption==0 and npc.part.edits==0 and not queries)
    tap(13,1);assert(screen.keep==0)
    """)
close_test("""
badNpc=true;startVisible();assert(body.DitherByCameraOption==9 and npc.part.edits==0)
tap(13,1);assert(hair.DitherByCameraOption==4)
""")
close_test("""
-- No extra actors are included simply because they are near the mount.
startVisible();key("Home");cameraAt(200,-200,0,45);ride(true)
assert(saddle.DitherByCameraOption==9 and hair.DitherByCameraOption==4)
pawn.bHidden=false
pawn.GetAttachParentActor=function() return mount end
pawn.GetController=function() return other end
frame(.2);assert(hair.DitherByCameraOption==4)
pawn.GetController=function() return nil end
frame(.2);assert(hair.DitherByCameraOption==9)
pawn.GetAttachParentActor=function() return nil end
frame(.2);assert(hair.DitherByCameraOption==4)
cameraAt(800,-800,0,45);frame(.2)
assert(saddle.DitherByCameraOption==0 and npc.part.DitherByCameraOption==9)
npc.x=120;frame(.2);assert(npc.part.DitherByCameraOption==0)
untouched()
""")
close_test("""
startVisible();npc.expired=true;frame(.2)
assert(npc.part.edits==1 and body.DitherByCameraOption==9)
-- An incomplete actor query may not keep changing a previously seen NPC.
citizens={};frame(1.5)
cameraAt(800,-800,0,45);frame(.2)
assert(body.DitherByCameraOption==0 and hair.DitherByCameraOption==4)
""")
close_test("""
startVisible();hair.fail=true;tap(13,1);frame(.2)
assert(hair.DitherByCameraOption==4 and body.DitherByCameraOption==0 and npc.part.DitherByCameraOption==0)
""")
close_test("""
startVisible();controller.bCinematicMode=true;frame(.02);frame(.6)
assert(hair.DitherByCameraOption==4 and npc.part.DitherByCameraOption==0)
controller.bCinematicMode=false;frame(.2)
assert(hair.DitherByCameraOption==9 and npc.part.DitherByCameraOption==9)
key("Home");restoreResult="restart test rejection";tap(4,-1)
assert(screen.active==1 and screen.enabled==0 and hair.DitherByCameraOption==4 and npc.part.DitherByCameraOption==0)
""")
close_test("""
missingEnum=true;startVisible();verifyControls(true)
for i=1,60 do frame(.01) end
assert(#ignoreCalls==1 and body.edits==0 and npc.part.edits==0)
missingEnum=false;frame(3.1)
assert(screen.support==1 and npc.part.DitherByCameraOption==9)
""")
close_test(fight + """
startVisible();key("Home")
scene(420,420);frame(.2);frame(.2)
assert(requested==420 and hair.DitherByCameraOption==4 and npc.part.DitherByCameraOption==0)
scene(420,28,0,40,54.4);frame(.02,2)
assert(requested==0 and body.DitherByCameraOption==0 and npc.part.DitherByCameraOption==0)
""")
close_test("""
body.SetDitherByCameraOption=nil
startVisible();assert(body.edits==0 and hair.DitherByCameraOption==9 and npc.part.DitherByCameraOption==9)
tap(13,1);assert(hair.DitherByCameraOption==4 and npc.part.DitherByCameraOption==0)
""")
print("V6.16 global switch, NPC scope, mounted and on-foot first person, conflicts and restoration passed")
for setup in ("", "order=1", "order=2;classLookup=true"):
    close_test(setup+"""
    startVisible();verifyControls(true)
    for i=1,25 do frame(.1) end
    assert(#ignoreCalls==1)
    tap(13,1);verifyControls(false)
    tap(13,-1);verifyControls(true)
    key("Home");cameraAt(800,-800,0,45);frame(.2);verifyControls(true)
    assert(body.DitherByCameraOption==0 and npc.part.DitherByCameraOption==9)
    npc.x=-810;frame(.2);verifyControls(true)
    npc.x=-120;frame(.2);verifyControls(true)
    npc.x=120;frame(.2);verifyControls(true);assert(npc.part.DitherByCameraOption==0)
    npc.x=-120
    cameraAt(40,-40,0,45);frame(.2);verifyControls(true)
    frame(.03,1);applied(1,0,6);verifyControls(false)
    frame(.03,-1);frame(.2);verifyControls(true)
    ride(true);cameraAt(200,-200,0,45);frame(.3);verifyControls(true)
    assert(saddle.DitherByCameraOption==9)
    frame(.03,1);applied(1,0,75);assert(not system.ignoring)
    cameraAt(1,33.9,-25.9,144.8);frame(.7);frame(.4);verifyControls(false)
    frame(.03,-1);cameraAt(200,-200,0,45);frame(.3);verifyControls(true)
    key("Home");tap(11,-1);verifyControls(false)
    ""","40 2 1 800 2 0")
for setup in ("badType=true","unknownArg=true","missingCommand=true","order=1;badReason=true"):
    close_test(setup+"""
    startVisible();verifyControls(false);assert(screen.support==2 and #ignoreCalls==0)
    tap(13,1);verifyControls(false)
    """)
for pause in ("controller.bCinematicMode=true","remote=true","noTarget=true","external=true",
              "visibilityResult='external'","controller.Pawn=nil","controller.bShowMouseCursor=true"):
    close_test("""
    startVisible();key("Home");verifyControls(true)
    """+pause+"""
    frame(.2);verifyControls(false)
    """)
close_test("""
startVisible();verifyControls(true)
assert(npc.part.DitherByCameraOption==9 and queries>0)
tap(13,1);verifyControls(false);assert(npc.part.DitherByCameraOption==0)
""")
close_test("""
rejectCommand=true;startVisible();verifyControls(false);assert(#ignoreCalls==2)
tap(13,1);verifyControls(false)
""")
close_test("""
startVisible();rejectRelease=true;tap(13,1);frame(.1)
verifyControls(false);assert(#ignoreCalls==3)
""")
close_test(fight+"""
startVisible();key("Home");verifyControls(true)
scene(420,420);frame(.2);frame(.2);verifyControls(false)
scene(420,28,0,40,54.4);frame(.02,2);verifyControls(false)
""")
close_test("""
cameraAt(40,-40,0,45);startVisible();key("Home");verifyControls(true)
frame(.03,1);applied(1);verifyControls(false);assert(body.bHiddenInGame)
key("Home");tap(13,1);verifyControls(false);assert(body.bHiddenInGame)
""","40 2 1 800 1 0")
close_test("""
visibilityResult="external";startVisible();verifyControls(false);assert(#ignoreCalls==0)
""")
close_test("""
system.CoreModule={CollisionModule={ActorsNeedDitherBody={1,2},ActorsNeedDitherArm={},ActorsNeedHide={3}}}
startVisible();assert(table.concat(events):find("body/arm/hide=2/0/1",1,true))
assert(#system.CoreModule.CollisionModule.ActorsNeedDitherBody==2)
""")
close_test("""
startVisible();key("Home");verifyControls(true)
controller.Pawn=setmetatable({GetAddress=function() return 77 end},{__index=pawn})
frame(.3);frame(.3);assert(#ignoreCalls==3 and ignoreCalls[2]==false)
controller.bCinematicMode=true;frame(.01);verifyControls(false)
""")
print("V6.16.1 third-person camera, both first-person routes, unknown signatures, conflicts and cleanup passed")

for route in ("true", "false"):
    close_test("order=1;alternate="+route+"""
    body.GetFName=function() return {ToString=function() return "CharacterMesh0" end} end
    hair.GetFName=function() return {ToString=function() return "Hair" end} end
    hair.CastShadow=true;hair.bCastHiddenShadow=false
    hair.SetCastHiddenShadow=function(self,on) self.bCastHiddenShadow=on end
    local function hidden(m) return alternate and m.bHiddenInGame or m.bOwnerNoSee end
    local pitch=-15
    controller.PlayerCameraManager.GetCameraRotation=function() return {Yaw=0,Pitch=pitch} end
    cameraAt(40,-40,0,45)
    startVisible(alternate);key("Home");verifyControls(true)
    frame(.03,1);applied(1,0,6);verifyControls(false)
    assert(hidden(body) and hidden(hair) and hair.bCastHiddenShadow)
    pitch=-84;cameraAt(1,-19,0,55);frame(.12);verifyControls(false)
    assert(hidden(body))
    cameraAt(1,17,0,64);frame(.06);frame(.06);frame(.06)
    assert(not hidden(body) and hidden(hair) and hair.bCastHiddenShadow)
    verifyControls(true)
    assert(body.DitherByCameraOption==9 and hair.DitherByCameraOption==4)
    assert(npc.part.DitherByCameraOption==9)
    assert(table.concat(events):find("camera=1 body=1",1,true))
    local edits,requests=body.edits,#ignoreCalls
    for i=1,20 do frame(.05) end
    assert(edits==body.edits and #ignoreCalls==requests)
    key("Home");tap(13,1);verifyControls(false)
    assert(body.DitherByCameraOption==0 and not hidden(body) and hidden(hair) and hair.bCastHiddenShadow)
    tap(13,-1);verifyControls(true);assert(body.DitherByCameraOption==9)
    tap(5,-1);frame(.06);verifyControls(false)
    assert(hidden(body) and hidden(hair) and body.DitherByCameraOption==0)
    tap(5,1);frame(.2);frame(.06);frame(.06);verifyControls(true)
    pitch=-5;frame(.06);verifyControls(false)
    assert(hidden(body) and body.DitherByCameraOption==0 and npc.part.DitherByCameraOption==9)
    pitch=-81;frame(.2);verifyControls(true)
    cameraAt(1,-20,0,45);frame(.2);verifyControls(false)
    assert(hidden(body) and body.DitherByCameraOption==0)
    cameraAt(1,17,0,64);frame(.2);frame(.06);frame(.06);verifyControls(true)
    key("Home");frame(.03,-1);frame(.2);verifyControls(true)
    assert(not hidden(hair) and not hair.bCastHiddenShadow and hair.DitherByCameraOption==9)
    untouched()
    ""","40 2 1 800 2 0")

close_test("""
order=1;cameraAt(40,-40,0,45);startVisible();key("Home")
controller.GetViewTarget=function() return cameraActor end
proxy.GetOwner=function() return controller.Pawn end
local function part(id,owner,name)
    local p=mesh(id,owner,false)
    p.GetFName=function() return {ToString=function() return name end} end
    p.IsA=body.IsA;p.SetDitherByCameraOption=body.SetDitherByCameraOption
    p.CastShadow=true;p.bCastHiddenShadow=false;p.edits=0;p.DitherByCameraOption=0
    p.SetCastHiddenShadow=function(self,on) self.bCastHiddenShadow=on end
    return p
end
frame(.03,1);applied(1,0,6)
controller.PlayerCameraManager.GetCameraRotation=function() return {Yaw=0,Pitch=-85} end
local old,oldHead
for i,height in ipairs({83.6,38.8,3.7,68.6}) do
    local id=70+i
    controller.Pawn=setmetatable({GetAddress=function() return id end},{__index=pawn})
    footEntries=id==74 and 87 or 85
    local head=part(id+100,controller.Pawn,"Head")
    local torso=part(id+200,controller.Pawn,"CharacterMesh0")
    meshes={head,torso};cameraAt(1,-1,0,45);frame(.08)
    applied(1,0,6);verifyControls(false)
    if old then
        assert(old.DitherByCameraOption==0 and not old.bHiddenInGame)
        assert(not oldHead.bCastHiddenShadow and not oldHead.bHiddenInGame)
    end
    cameraAt(1,19,0,height);frame(.06);frame(.06);frame(.06);verifyControls(true)
    assert(torso.DitherByCameraOption==9 and not torso.bHiddenInGame)
    assert(head.bHiddenInGame and head.bCastHiddenShadow and head.edits==0)
    old,oldHead=torso,head
end
controller.bCinematicMode=true;frame(.02);verifyControls(false)
assert(old.DitherByCameraOption==0 and not oldHead.bHiddenInGame)
""","40 2 1 800 2 0")
print("V6.16.2 Body, Hidden, four character heights, shadow restoration and NPCs without flow data passed")

close_test("""
-- Cross at the middle of an 800 arm, between both class scans.
cameraAt(800,-800,0,45)
walker=newNPC(40,-385);walker.kind="HumanFlowActor";walker.y=210
citizens={walker,far,peer,elsewhere,hiddenNpc}
startVisible();verifyControls(true)
assert(walker.part.edits==0 and body.edits==0)
walker.y=40;frame(.44)
assert(walker.part.DitherByCameraOption==9 and queries==2)
walker.y=-200;frame(.2);assert(walker.part.DitherByCameraOption==0)
walker.y=0;walker.x=145;frame(.2);assert(walker.part.edits==2)
walker.x=-410;frame(.7);assert(walker.part.edits==3)
assert(table.concat(events):find("walkers=1 between=1",1,true))
walker.z=400;frame(.2);assert(walker.part.DitherByCameraOption==0)
assert(#ignoreCalls==1)
untouched();tap(13,1);verifyControls(false)
""")
close_test("""
-- A moving walker takes precedence over eight nearby, off-axis NPCs.
cameraAt(800,-800,0,10)
citizens={}
for i=1,10 do
    local a=newNPC(i+60,-790);a.y=115;citizens[i]=a
end
walker=newNPC(42,-350);walker.kind="HumanFlowActor";walker.y=180;citizens[11]=walker
startVisible()
assert(walker.part.edits==0)
walker.y=0;frame(.44)
assert(walker.part.DitherByCameraOption==9)
local count=0
for _,a in ipairs(citizens) do if a.part.DitherByCameraOption==9 then count=count+1 end end
assert(count==8)
walker.bHidden=true;frame(.2);assert(walker.part.DitherByCameraOption==0)
""")
close_test("""
cameraAt(800,-800,0,45)
wallActor=newNPC(50,-390);wallActor.prop=true
wallActor.part.IsA=function(self,c) return c.name=="/Script/Engine.StaticMeshComponent" end
door=newNPC(51,-410);door.prop=true
door.part.DitherByCameraOption=4
shared=newNPC(52,-400);shared.prop=true
shared.part.IsA=function(self,c)
    return c.name=="/Script/Engine.StaticMeshComponent" or c.name=="/Script/Engine.InstancedStaticMeshComponent"
end
local hideOnly=newNPC(53,-380)
local arm={door,peer,hiddenNpc,elsewhere,shared,wallActor,pawn}
arm.ForEach=function(self,fn)
    for i,a in ipairs(self) do if fn(i,{get=function() return a end}) then break end end
end
local lists={ActorsNeedDitherBody={{Get=function() return wallActor end},99},
    ActorsNeedDitherArm=arm,ActorsNeedHide={hideOnly}}
system.CoreModule.CollisionModule=lists
startVisible()
-- Even when the game identifies a blocker, leave its normal fading intact.
assert(wallActor.part.edits==0 and door.part.DitherByCameraOption==4 and body.edits==0)
assert(hideOnly.part.edits==0 and shared.part.edits==0 and #arm==7)
assert(table.concat(events):find("body/arm/hide=2/7/1",1,true))
untouched();frame(.2)
lists.ActorsNeedDitherArm={};frame(.2)
lists.ActorsNeedDitherBody={};frame(.2)
lists.ActorsNeedDitherBody={wallActor};frame(.2)
controller.bCinematicMode=true;frame(.01)
assert(wallActor.part.edits==0 and door.part.edits==0)
verifyControls(false)
""")
close_test("""
setupFlow()
cameraAt(40,-40,0,45);startVisible();key("Home")
assert(cfg.CameraHideCheckRadius==1 and flowLookups==1,table.concat(events," "):sub(-940))
local wallActor=newNPC(60,-20)
system.CoreModule.CollisionModule={ActorsNeedDitherBody={wallActor}}
frame(.2);assert(wallActor.part.edits==0 and cfg.CollisionFadeRatio==1)
frame(.03,1);applied(1,0,6);verifyControls(false)
assert(cfg.CameraHideCheckRadius==1 and cfg.CollisionFadeRatio==1 and wallActor.part.edits==0)
frame(.03,-1);frame(.2);verifyControls(true)
assert(cfg.CameraHideCheckRadius==1)
ride(true);cameraAt(200,-200,0,45);frame(.3);verifyControls(true)
assert(cfg.CameraHideCheckRadius==1 and cfg.CollisionFadeRatio==0.25 and saddle.DitherByCameraOption==9)
frame(.03,1);applied(1,0,75);assert(cfg.CameraHideCheckRadius==92.5)
cameraAt(1,33.9,-25.9,144.8);frame(.7);frame(.4);verifyControls(false)
assert(cfg.CameraHideCheckRadius==92.5 and saddle.DitherByCameraOption==0)
assert(cfg.CameraAroundCheckRadius==177 and cfg.PlayerStationaryCheckRadius==31)
""","40 2 1 800 2 0")
close_test("""
setupFlow("WeakObjectProperty","DoubleProperty")
data.NPCFlowConfig={Get=function() return cfg end}
data.GetOuter=data.GetWorld;data.GetWorld=nil
startVisible();verifyControls(true)
assert(cfg.CameraHideCheckRadius==1)
for i=1,40 do frame(.2) end
assert(flowLookups==1 and cfg.CameraHideCheckRadius==1)
tap(13,1);assert(cfg.CameraHideCheckRadius==92.5)
tap(13,-1);assert(cfg.CameraHideCheckRadius==1)
cfg.CameraHideCheckRadius=57;frame(.2);frame(6);tap(13,1)
assert(cfg.CameraHideCheckRadius==57 and cfg.CollisionFadeRatio==0.25)
""")
for bad in ('setupFlow("StructProperty")', 'setupFlow(nil,"IntProperty")',
            'setupFlow();data.GetWorld=elsewhere.GetWorld;data.world=elsewhere.world',
            'setupFlow();data.NPCFlowConfig={CameraHideCheckRadius=92.5}',
            'setupFlow();cfg.GetFName=function() return {ToString=function() return "Default__NPCFlowConfig" end} end',
            'setupFlow();data={NPCFlowConfig=cfg}'):
    close_test(bad+"""
    startVisible();verifyControls(true)
    assert(cfg.CameraHideCheckRadius==92.5 and body.DitherByCameraOption==9)
    tap(13,1);verifyControls(false)
    """)
close_test(fight+"""
setupFlow();startVisible();key("Home");assert(cfg.CameraHideCheckRadius==1)
scene(420,420);frame(.2);frame(.2)
assert(cfg.CameraHideCheckRadius==92.5 and cfg.CollisionFadeRatio==0.25);verifyControls(false)
scene(420,28,0,40,54.4);frame(.02,2)
assert(cfg.CameraHideCheckRadius==92.5);verifyControls(false)
""")
close_test("""
setupFlow();startVisible();assert(cfg.CameraHideCheckRadius==1)
data.NPCFlowConfig=nil;frame(.2)
assert(cfg.CameraHideCheckRadius==92.5)
""")
print("V6.16.4 walker crossings, scenery left to game, pedestrian radius, camera handoffs and restore passed")

close_test("""
-- One class lookup per update and at most 24 new candidates per callback.
local reads=0
citizens={}
for i=1,144 do
    local actor=newNPC(400+i,2200)
    local read=actor.K2_GetActorLocation
    actor.K2_GetActorLocation=function(self) reads=reads+1;return read(self) end
    citizens[i]=actor
end
startVisible()
assert(queries==1 and reads==48) -- tap() handles the button press and release in two frames
for i=1,4 do frame(.01);assert(queries==1 and reads==24*(i+2)) end
frame(.44);assert(queries==2)
frame(.44);assert(queries==3)
frame(.44);assert(queries==4 and reads==168)
tap(13,1)
local total=reads
for i=1,30 do frame(.1) end
assert(reads==total and queries==4)
assert(table.concat(events):find("timing keep=1 ",1,true))
""")
close_test("""
local get=StaticFindObject
function StaticFindObject(name)
    local gs=get(name)
    if name:find("Default__GameplayStatics",1,true) then
        local f=gs.GetAllActorsOfClass
        gs.GetAllActorsOfClass=function(...) time=time+.008;return f(...) end
    end
    return gs
end
startVisible()
for i=1,10 do frame(.1) end
assert(queries==1)
frame(.4);assert(queries==2)
tap(13,1)
assert(table.concat(events):find("scans=2 scanMax=8.0",1,true))
for i=1,16 do frame(1) end
assert(table.concat(events):find("scans=0 scanMax=0.0",1,true))
""")
close_test("""
local prop=newNPC(51,-35);prop.prop=true;prop.part.fail=true
system.CoreModule={CollisionModule={ActorsNeedDitherBody={prop}}}
startVisible();verifyControls(true)
assert(prop.part.DitherByCameraOption==0 and body.DitherByCameraOption==9)
tap(13,1);verifyControls(false)
""")
print("V6.16.3 multi-frame NPC search, slow-query backoff, timing summaries and isolated blocker errors passed")

close_test("""
-- No borrowed parameter may be dereferenced once the first tick ends.
local active=true
local saved=StaticFindObject
local selected=newNPC(199,-110)
function StaticFindObject(name)
    local result=saved(name)
    if name:find("Default__GameplayStatics",1,true) then
        result.GetAllActorsOfClass=function(self,p,cls,out)
            if cls.kind~="SceneNPCActor" then return end
            for i=1,24 do out[i]=newNPC(300+i,2000) end
            out[25]={get=function() assert(active);return selected end}
        end
    end
    return result
end
alternate=true;noMovement=true;frame(1);frame(.2);key("Home")
click="click 13 -1";frame(.03);click=nil;active=false
assert(selected.part.edits==0)
frame(.03);frame(.2)
assert(selected.part.DitherByCameraOption==9)
tap(13,1);assert(selected.part.DitherByCameraOption==0)
""")
print("V6.16.3 borrowed actor parameters resolved before deferring position checks")

close_test("""
-- No more repeated missing NPC class probes, including after profile changes.
local lookup,static=FindObject,StaticFindObject
local missing,unwanted=0,0
function FindObject(kind,name)
    if name=="NPCCharacter" then unwanted=unwanted+1;time=time+.032;return nil end
    if name=="HumanFlowActor" then missing=missing+1;return nil end
    return lookup(kind,name)
end
function StaticFindObject(path)
    if path:find("NPCCharacter",1,true) then unwanted=unwanted+1;time=time+.032;return nil end
    return static(path)
end
startVisible()
for i=1,240 do frame(.2) end
tap(13,1);tap(13,-1)
for i=1,100 do frame(.2) end
assert(missing==1 and unwanted==0 and queries>30)
assert(npc.part.DitherByCameraOption==9)
assert(not table.concat(events):find("slow NPC lookup",1,true))
""")
saved_visibility=launch(keep_pref="1")
saved_visibility.execute(visibility_fixture)
saved_visibility.execute("""
-- Existing KeepVisible=1 loads as Censor Off, with arrow and click controls.
setupFlow();alternate=true;noMovement=true
frame(1);frame(.2);key("Home")
assert(screen.keep==1 and cfg.CollisionFadeRatio==1)
key("Up");key("Up");assert(screen.row==13)
key("Right");assert(screen.keep==0 and keepPref=="0" and cfg.CollisionFadeRatio==.25)
key("Left");assert(screen.keep==1 and keepPref=="1" and cfg.CollisionFadeRatio==1)
tap(13,1);assert(screen.keep==0 and cfg.CollisionFadeRatio==.25 and cfg.CameraHideCheckRadius==92.5)
assert(table.concat(events):find("censor=on",1,true))
""")
close_test("""
setupFlow()
cameraAt(800,-800,0,45)
walker=newNPC(44,-360);walker.kind="HumanFlowActor";citizens={walker}
startVisible();frame(.45);verifyControls(true)
assert(walker.part.edits==1)
for _,x in ipairs({-90,-20,0,30,85,110}) do
    walker.x=x;frame(.2)
    assert(walker.part.edits==1 and walker.part.DitherByCameraOption==9)
    assert(cfg.CameraHideCheckRadius==1 and cfg.CollisionFadeRatio==1)
end
assert(table.concat(events):find("contactNear=1 flow=1 contactOverride=1",1,true))
walker.x=165;frame(.2);assert(walker.part.edits==2 and walker.part.DitherByCameraOption==0)
cfg.CollisionFadeRatio=.62;frame(.2);tap(13,1);tap(13,-1)
assert(cfg.CollisionFadeRatio==.62 and cfg.CameraHideCheckRadius==1)
tap(13,1);assert(cfg.CameraHideCheckRadius==92.5 and cfg.CollisionFadeRatio==.62)
""")
for unsupported in ('missingRatio=true','ratioKind="IntProperty"','cfg.CollisionFadeRatio=1.2','cfg.CollisionFadeRatio=-1'):
    close_test('setupFlow();'+unsupported+"""
    local prior=cfg.CollisionFadeRatio
    startVisible();verifyControls(true)
    assert(cfg.CameraHideCheckRadius==1 and cfg.CollisionFadeRatio==prior)
    tap(13,1);assert(cfg.CameraHideCheckRadius==92.5 and cfg.CollisionFadeRatio==prior)
    """)
for pause in ("controller.bCinematicMode=true","remote=true","noTarget=true","external=true",
              "visibilityResult='external'","controller.Pawn=nil","controller.bShowMouseCursor=true"):
    close_test("""
    setupFlow();startVisible();key("Home")
    assert(cfg.CollisionFadeRatio==1 and cfg.CameraHideCheckRadius==1)
    """+pause+"""
    frame(.2);verifyControls(false)
    assert(cfg.CollisionFadeRatio==.25 and cfg.CameraHideCheckRadius==92.5)
    """)
print("V6.16.4 contact, Censor controls, unchanged preferences, missing-class and interruption tests passed")
