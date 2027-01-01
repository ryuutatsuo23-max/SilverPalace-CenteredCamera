"""Survey 49 camera regression scenarios."""
import survey48 as previous
from survey48 import suite, require, doors, photo, check_fountain

def scenarios():
    cases={k:s.replace('T48 ', 'T49 ').replace('SURVEY 48','SURVEY 49')
           for k,s in previous.scenarios().items()}
    # A legitimate cafe rise ran for 1.37s. Keep the sustained-motion
    # failsafe test outside the longer window and verify both boundaries.
    key='47 sustained motion retires portrait'
    cases[key]=cases[key].replace('speed=130;run(70)','speed=130;run(125)')
    for label,base,n in [('sofa','48 sofa delayed release',66),
                         ('cafe','48 sofa distance only delayed release',84)]:
        cases['49 long '+label]=cases[base].replace('speed=45;run(16)',f'speed=45;run({n})')
    cases['49 close preset']=cases['49 long sofa'].replace('11000 -20 -8','5000 -35 0').replace(
        'bone.SpringArmLength==110','bone.SpringArmLength==50').replace('SocketOffset.Z==-40 and bone.SocketOffset.Y==-8',
        'SocketOffset.Z==-55 and bone.SocketOffset.Y==0').replace('SocketOffset.Y==-8 and bone.SocketOffset.Z==-40',
        'SocketOffset.Y==0 and bone.SocketOffset.Z==-55').replace('local z,y,a=-40,-8,110','local z,y,a=-55,0,50')
    # Rounded game-clock deltas at the bench, ticks 16672 through 16699.
    frames="""local intervals={.0521,.0578,.1201,.0832,.0726,.0762,.0592,.057,.0586,.0528,
        .0515,.0536,.0524,.0552,.047,.0474,.0505,.0494,.0539,.0516,.0557,.0508,.0659,
        .051,.0523,.0661,.0735,.0529}
        local changes=0
        for i,dt in ipairs(intervals) do
            mod.OnCoreTick(obj,dt)
            if bone.SpringArmLength>a then changes=changes+1 end"""
    for side in (0,64):
        bench=cases[f'48 bench delayed release 30 {side}']
        loop='for i=1,hz*2 do\n                    mod.OnCoreTick(obj,1/hz)'
        assert loop in bench
        cases[f'49 uneven bench {side}']=bench.replace(loop,frames).replace(
            'bone.SpringArmLength-a<115','bone.SpringArmLength-a<68').replace(
            'at(1000,90,side)','assert(changes>=20,report);at(1000,90,side)')

    # Emulate a registry which keeps the target vector after Stop. The
    # incoming rider must acquire the full arm on its very first update.
    start="""
        startWide(y,wide)
        local stopStart=actual.StopStateEntryPointModify
        function actual:StopStateEntryPointModify(h)
            local target=bone.TargetOffset
            local ok=stopStart(self,h)
            if ok then bone.TargetOffset=target end
            return ok
        end
        phase=1;ride()
        function pc.Pawn:GetVelocity()return {X=840,Y=0,Z=0} end
        bone.SpringArmLength=999.976;angle=90.004
        bone.SocketOffset.Z=-39.993;bone.TargetOffset={X=0,Y=0,Z=24.997}
        frame(1/hz)
    """
    sprint="""
        assert(token and token.ride==wide and bone.TargetOffset.Z==25,report)
        for i=1,hz*4 do
            local u=math.min(1,i/(hz*1.52))
            local speed=.4315*u
            angle=90+30*speed
            bone.SocketOffset.Z=-30-10*speed-10*(1-u)
            bone.SpringArmLength=wide-200*speed;bone.TargetOffset.Z=25*(1-speed)
            frame(1/hz)
            assert(token and token.ride==wide and bone.TargetOffset.Z>14,'sprint '..i..' '..report)
        end
        actual.StopStateEntryPointModify=stopStart
    """
    for hz in (30,60,144):
        base=cases[f'48 centered sprint {hz}']
        marker='function startReturn(y,wide)\n        startWide(y,wide);transfer(true,y,wide)'
        assert marker in base
        quick=base.replace(marker,f'function startReturn(y,wide)\n        local hz={hz}'+start+sprint)
        cases[f'49 quick mount and sprint landing {hz}']=quick+'has("quick mounts=1")\n'
    cases['49 first quick mount']=quick.replace('999.976;angle=90.004','999.989;angle=90.002').replace(
        '-39.993;bone.TargetOffset={X=0,Y=0,Z=24.997}', '-39.994;bone.TargetOffset={X=0,Y=0,Z=24.999}')
    after_stop=start[start.index('bone.SpringArmLength=999.976'):start.index('frame(1/hz)')]
    delayed=start.replace(after_stop,'').replace('if ok then bone.TargetOffset=target end',
        'if ok and h.regular then '+after_stop+'elseif ok then bone.TargetOffset=target end')
    cases['49 quick mount after stop']=quick.replace(start,delayed)
    for label,find,value in [('height','24.997','23.999'),('side','X=0,Y=0,Z=24.997','X=1,Y=0,Z=24.997'),
                             ('arm','999.976','925'),('pivot','-39.993','-35'),('fov','90.004','102')]:
        assert find in start
        cases['49 reject quick '+label]=quick.split(start)[0]+start.replace(find,value)+"""
            assert(not token or not token.ride,report)
        end
        startReturn(0,1000);finish();has("quick mounts=0")
        """
    # No overlap contacts and no dither list entries. The class query is
    # filtered in batches and native visibility is never changed.
    small=cases['48 props switch and restore'].split('press("Right");run(90)')[0]+"""
        collision.ActorsNeedDitherArm={};collision.ActorsNeedDitherBody={}
        list={}
        UE.AStaticMeshActor={StaticClass=function()return 'placedStatic' end}
        local original=UE.UGameplayStatics.GetAllActorsOfClass
        local queries,reads=0,0
        local lonely=prop(12,1)
        lonely.owner.otherWorld={}
        local attached=prop(22,0);attached.owner.parent=pc.Pawn
        local near={cup.owner,plant.owner,flowers.owner,wall.owner,hidden.owner,
            crowd.owner,group.owner,far.owner,lonely.owner,attached.owner,cup.owner}
        local all={}
        function all:Num()return 194+#near end
        local readAt,inFrame=-1,0
        function all:Get(i)
            if readAt~=now then readAt,inFrame=now,0 end
            reads,inFrame=reads+1,inFrame+1
            if inFrame>96 then error("slice overflow") end
            if i<=194 then far.owner.location=4400;return far.owner end
            return near[i-194]
        end
        function UE.UGameplayStatics.GetAllActorsOfClass(w,kind)
            if kind~='placedStatic' then return original(w,kind) end
            assert(w==world)
            queries=queries+1
            return all
        end
        run(48);assert(queries==0 and reads==0,report)
    """
    cases['49 collisionless static props']=small+"""
        press("Right");run(235)
        assert(cup.writes==1 and flowers.writes==1 and plant.writes==1,report)
        assert(queries==1 and reads==all:Num(),report)
        untouched();assert(lonely.writes==0 and attached.writes==0,report)
        has("source=placed")
        cup.Bounds.Origin={X=999999,Y=20,Z=30}
        run(45);assert(cup.writes==2 and cup.DitherByCameraOption==1,report)
        flowers.DitherByCameraOption=1
        press("Left");run(32)
        assert(flowers.writes==1 and plant.writes==2 and queries==1)
        endWide()
    """
    cases['49 static query budget']=small+"""
        function all:Num()return 99999 end
        press("Right");run(370);has("source=population limit")
        assert(queries==1 and reads==0 and plant.writes==0,report)
        press("Left");endWide()
    """
    cases['49 whole actor bounds']=small+"""
        cup.Bounds=nil;wall.Bounds=nil
        function cup.owner:GetActorBounds(colliding)
            assert(colliding==false);return pos,{X=4,Y=6,Z=12}
        end
        function wall.owner:GetActorBounds()return pos,{X=122,Y=100,Z=125} end
        press("Right");run(110)
        assert(cup.writes==1 and wall.writes==0,report)
        endWide();assert(cup.writes==2 and wall.writes==0)
    """
    cases['49 stop query on world state change']=small+"""
        press("Right")
        for i=1,64 do if reads>0 then break end;run(1) end
        assert(reads==96,report)
        state=3;run(60)
        assert(reads==96 and plant.writes==0,report)
        finish();clean()
    """
    cases['49 cursor in photo mode']=small+"""
        press("Right");run(80);assert(plant.writes==1,report)
        UE.EWorldState.EWS_UISystem=3
        function mgr:GetCameraLocation()return {X=1800,Y=0,Z=0} end
        function mgr:GetWorld()return nil end
        local photo={bPhotoCameraActive=true}
        function cam:GetPhotoDummyCameraProxy()return photo end
        press("Home");pc.Pawn=nil;state=3;pc.bShowMouseCursor=true
        local vase=prop(18,0);vase.owner.location=1820
        vase.Bounds.Origin={X=1820,Y=0,Z=0}
        near={vase.owner}
        run(320)
        assert(vase.writes==1 and plant.writes==2,report)
        has("view=2")
        photo.bPhotoCameraActive=false;run(72)
        assert(vase.writes==2 and vase.DitherByCameraOption==0,report)
        finish();clean()
    """
    return cases
