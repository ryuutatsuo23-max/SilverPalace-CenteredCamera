"""Run the v5 Lua driver against mock UE4SS input, movement, collections and camera."""
from pathlib import Path
from lupa.lua54 import LuaRuntime

src = Path(__file__).with_name("main.lua").read_text(encoding="utf-8")
lua = LuaRuntime()
lua.execute(r'''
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
''')
lua.execute(src, name=r"@D:\Mods\CenteredCamera\Scripts\main.lua")
lua.execute('''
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
''')
print("Lua camera checks passed")
