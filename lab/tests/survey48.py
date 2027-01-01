"""Survey 48 camera regression scenarios."""
import re
import survey47 as previous
from survey47 import suite, require, doors, photo, check_fountain

def scenarios():
    cases={k:v.replace('T47 ', 'T48 ').replace('SURVEY 47','SURVEY 48')
           for k,v in previous.scenarios().items()}
    # Row IDs stay in place. The new fifth Tests row moves auxiliary
    # pointer controls (close, tabs, steppers) by one.
    for key,s in cases.items():
        s=s.replace('"Marker key","Indoor zoom",','"Marker key","Indoor zoom","Keep small props",')
        s=s.replace('i<=6 and (i-2).." / 4" or (i-6)', 'i<=7 and (i-2).." / 5" or (i-7)')
        s=s.replace('labels[">  Detailed trace"] and labels["1 / 4"]','labels[">  Detailed trace"] and labels["1 / 5"]')
        s=re.sub(r'(page\("Tests",[^\n]+) / 4"',r'\1 / 5"',s)
        if 'buttons[' in s or 'click(' in s:
            s=s.replace('#buttons==30','#buttons==31').replace('#buttons==60','#buttons==62')
            s=re.sub(r'(click\(|buttons\[)(\d+)',lambda m:m[1]+str(int(m[2])+(int(m[2])>=(16 if m[1]=='click(' else 17))),s)
            s=re.sub(r'ipairs\(\{0,16,[^}]+}',lambda m:re.sub(r'\d+',lambda n:str(int(n[0])+(int(n[0])>=16)),m[0]),s)
            s=s.replace('{18,20}', '{19,21}').replace('id==18','id==19').replace('id-21','id-22').replace('id=21,23','id=22,24')
            s=s.replace('{18,222,36},{19,258,64},{20,322,36}', '{19,222,36},{20,258,64},{21,322,36}')
        cases[key]=s
    # In game, Stop succeeded but the very first OriginCameraBoneInfo still
    # matched the portrait. A missing replacement rendered a stock frame.
    for hz in (30,60,144):
        for side in (0,64):
            base=cases[f'47 close bench get up at {hz}Hz and side {side}']
            old='assert(token==h);token=nil;normalView(100,60);bone.SocketOffset.Z=-18;return true'
            assert old in base
            late=base.replace(old,'assert(token==h);token=nil;return true')
            cases[f'48 bench delayed release {hz} {side}']=late+'has("early=1")\n'
    sofa=cases['47 outdoor socket after sofa alone']
    late=sofa.replace('if yes then','if yes and not h.portrait then').replace(
        'token=nil;normalView(100,60);bone.SocketOffset.Z=-18;return true','token=nil;return true')
    cases['48 sofa delayed release']=late+'has("early=1")\n'
    cases['48 sofa distance only delayed release']=late.replace('11000 -20 -8','10000 0 0').replace(
        'bone.SocketOffset.Z==-40 and bone.SocketOffset.Y==-8','bone.SocketOffset.Z==-20 and bone.SocketOffset.Y==0').replace(
        'bone.SocketOffset.Y==-8 and bone.SocketOffset.Z==-40','bone.SocketOffset.Y==0 and bone.SocketOffset.Z==-20').replace(
        'bone.SpringArmLength==110','bone.SpringArmLength==100').replace('local z,y,a=-40,-8,110','local z,y,a=-20,0,100')+'has("early=1")\n'
    # The actual bench and sofa reported only Interactive. Test an opt-in
    # crossing, restart, explicit Off and an unrecognized lens separately.
    sofaStart=sofa.split('press("Home");press("Right");run(75)')[-2]
    base=sofaStart+'run(90)\n'
    cases['48 previous preset needs opt in']=base+"""
        assert(not token and not modeWrites,report)
        press("Home");press("Right");run(40)
        assert(seatMode=="SM1 1" and token.portrait,report)
        press("Right");run(50)
        assert(seatMode=="SM1 0" and not token and modeWrites==2,report)
        finish();clean()
    """
    auto='seatMode="SM1 1";'+base.replace('assert(not token and bone.SpringArmLength==180,report)','')
    cases['48 auto load after restart']=auto+"""
        assert(token and token.portrait and not modeWrites and not seatWrites,report)
        assert(bone.SpringArmLength==110 and bone.SocketOffset.Y==-8,report)
        has("recalls=1")
        finish();clean()
    """
    cases['48 remember on across bench and sofa']=cases['47 outdoor socket after bench and sofa'].replace(
        'press("Home");press("Right");run(75)\n        assert(token and token.portrait and bone.SocketOffset.Z==-40',
        'run(75);assert(modeWrites==1 and seatMode=="SM1 1",report)\n        assert(token and token.portrait and bone.SocketOffset.Z==-40').replace(
        'press("Home");speed=45','speed=45').replace('run(140)\n        assert(not token and bone.SpringArmLength==180,report)','run(140)\n        assert(token and token.portrait,report)')+'has("recalls=1")\n'
    # The second seat now recalls automatically. Toggle it off before
    # replaying the old manual activation and outdoor return assertions.
    key='47 outdoor socket after bench and sofa'
    cases[key]=cases[key].replace('state=17;run(140)\n        assert(not token',
        'state=17;run(140);assert(token and token.portrait,report)\n'
        '        press("Home");press("Right");press("Home");run(45)\n        assert(not token')
    for label,code in [('disabled',auto.replace('SM1 1','SM1 0')),
                       ('malformed',auto.replace('SM1 1','SM1 1x')),
                       ('other interaction',auto.replace('state=17;run(140)','state=17;run(2);bone.SocketOffset.Z=-9;run(140)').replace('assert(not token and bone.SpringArmLength==180,report)','assert(not token,report)'))]:
        cases['48 skip '+label]=code+'assert(not token and not modeWrites and not seatWrites,report);finish();clean()'
    cases['48 auto save denied']=base+"""
        rejectMode=true;press("Home");press("Right");run(80)
        assert(token and not seatMode,report);has("seat auto=On saved=no")
        finish();clean()
    """
    ride=cases['landing from 0.304 with side 0 and arm 1000 at 144 Hz'].replace(
        'heightData="CH1 0 "','heightData="CH1 25 "').replace('phase=0;heading=165.54;run(1)',"""
        phase=0;heading=165.54
        local stop=actual.StopStateEntryPointModify
        function actual:StopStateEntryPointModify(h)
            local target=bone.TargetOffset
            local ok=stop(self,h)
            if ok and h.ride and target.Z<24 then bone.TargetOffset=target end
            return ok
        end
        bone.TargetOffset={X=0,Y=0,Z=14.2125}
        bone.SocketOffset.Z=-34.315;bone.SpringArmLength=913.7;angle=102.945
        run(1);assert(token and token.ride==1000 and bone.TargetOffset.Z==25,report)
        """)
    for hz in (30,60,144):
        cases[f'48 centered sprint {hz}']=ride.replace('landing(0,1000,144,0.304)',f'landing(0,1000,{hz},0.4315)')+'has("sprint proofs=1")\n'
    for label,needle,value in [('arm','913.7','820'),('height','14.2125','17.5'),
                               ('lateral','X=0,Y=0,Z=14.2125','X=1,Y=0,Z=14.2125')]:
        bad=ride.split('run(1);assert(token and token.ride==1000 and bone.TargetOffset.Z==25')[0]
        assert needle in bad
        cases['48 decline sprint '+label]=bad.replace(needle,value)+"""
            run(1);assert(not token or bone.TargetOffset.Z~=25,report)
        end
        startReturn(0,1000);finish();has("sprint proofs=0")
        """
    small=cases['45 raised direct doors'].split('        startWide(64,1000)')[0]+"""
        startWide(0,1000)
        local pos=pc.Pawn:K2_GetActorLocation()
        UE.UStaticMeshComponent={StaticClass=function()return 'StaticMeshComponent' end}
        UE.EDitherByCameraOption={FollowMesh=0,ForceOn=1,ForceOff=2}
        function prop(radius,old)
            local actor=makeActor(0,"Prop")
            actor.label="StaticMeshActor"
            local m=makeActor(0,"Component")
            m.label="StaticMeshComponent"
            m.Bounds={Origin=pos,SphereRadius=radius}
            m.owner=actor;m.DitherByCameraOption=old;m.writes=0
            function m:GetOwner()return self.owner end
            function m:SetDitherByCameraOption(n)self.writes=self.writes+1;self.DitherByCameraOption=n end
            actor.StaticMeshComponent=m
            return m
        end
        local cup,flowers,plant=prop(6,1),prop(40,0),prop(110,1)
        local wall,hidden,crowd,group,far=prop(500,1),prop(45,0),prop(45,1),prop(15,1),prop(8,1)
        hidden.bHiddenInGame=true;crowd.owner.label="SPCharacter"
        group.label="InstancedStaticMeshComponent";far.Bounds.Origin={X=999999,Y=20,Z=30}
        local collision={ActorsNeedDitherArm={cup.owner},ActorsNeedDitherBody={{Get=function()return flowers.owner end}}}
        actual.CoreModule.CollisionModule=collision
        local calls=0
        local list={flowers,plant,wall,hidden,crowd,group,far}
        UE.EObjectTypeQuery={ObjectTypeQuery1=0,ObjectTypeQuery2=1}
        UE.TArray=function() return {Add=table.insert} end
        UE.UKismetSystemLibrary=UE.UKismetSystemLibrary or {}
        function UE.UKismetSystemLibrary.SphereOverlapComponents(w,c,r,types,k,ignore,out)
            assert(w==world and r==270 and k=='StaticMeshComponent' and ignore[1]==pc.Pawn and #types==2)
            calls=calls+1
            return true,list
        end
        function untouched()
            for _,m in ipairs({wall,hidden,crowd,group,far}) do assert(m.writes==0) end
        end
        press("Home");press("PageUp");for i=1,4 do press("Down")end
        assert(labels[">  Keep small props"] and labels["5 / 5"] and calls==0 and cup.writes==0,report)
    """
    enable='press("Right");run(90)\n'
    cases['48 props switch and restore']=small+enable+"""
        assert(calls>0 and calls<=10 and cup.writes==1 and flowers.writes==1 and plant.writes==1,report)
        assert(cup.DitherByCameraOption==2 and plant.DitherByCameraOption==2 and flowers.DitherByCameraOption==2)
        untouched()
        press("Right");run(60)
        assert(cup.DitherByCameraOption==1 and flowers.DitherByCameraOption==0 and plant.DitherByCameraOption==1)
        local n=calls;run(60);assert(n==calls)
        endWide();has("props=Off");has("changed=3 restored=3")
    """
    cases['48 props respect other writers']=small+enable+"""
        flowers.DitherByCameraOption=1
        cup.owner=plant.owner;list={}
        run(95)
        assert(cup.writes==1 and flowers.writes==1 and flowers.DitherByCameraOption==1 and plant.writes==2,report)
        press("Left");run(60);untouched();endWide()
        assert(cup.writes==1 and flowers.writes==1)
    """
    cases['48 props collision lists only']=small+'UE.TArray=nil;'+enable+"""
        assert(cup.writes==1 and flowers.writes==1 and plant.writes==0,report)
        state=3;run(4);assert(cup.writes==2 and flowers.writes==2,report)
        finish();clean()
    """
    cases['48 props bounds and unload']=small+"""
        cup.Bounds=nil
        UE.FVector=function(x,y,z)return {X=x,Y=y,Z=z}end
        function UE.UKismetSystemLibrary.GetComponentBounds(m)return pos,pos,10 end
        press("Right");run(60);untouched()
        assert(cup.writes==1,report)
        endWide()
        assert(cup.writes==2 and flowers.writes==2 and plant.writes==2,report)
    """
    cases['48 props unsupported']=small+"""
        UE.UStaticMeshComponent=nil
        press("Right");run(80);assert(calls==0 and cup.writes==0)
        run(100);has("Mesh API unavailable");endWide()
    """
    cases['48 props cap and rejected setter']=small+"""
        function cup:SetDitherByCameraOption(n)self.writes=self.writes+1;error("unavailable") end
        for i=1,80 do list[#list+1]=prop(30,0) end
        press("Right");run(120)
        local active=0
        for _,m in ipairs(list)do if m.writes==1 then active=active+1 end end
        assert(active==24 and cup.writes==1,report)
        press("Left");run(60);untouched();endWide();has("changed=24 restored=24 failures=1")
    """
    cases['48 props detached photo lens']=small+enable+"""
        UE.EWorldState.EWS_UISystem=3
        local eye=1800
        function mgr:GetCameraLocation()return {X=eye,Y=0,Z=0} end
        local photo={bPhotoCameraActive=true}
        function cam:GetPhotoDummyCameraProxy()return photo end
        press("Home");pc.Pawn=nil;state=3
        list={prop(22,0)}
        list[1].Bounds.Origin={X=1820,Y=0,Z=0}
        function UE.UKismetSystemLibrary.SphereOverlapComponents(w,c,r,types,k,ignore,out)
            assert(ignore[1]==mgr and c.X==eye)
            return list,true
        end
        run(170);assert(list[1].writes==1 and plant.writes==2,report)
        eye=2600;run(90);assert(list[1].writes==2,report)
        finish();clean()
    """
    return cases
