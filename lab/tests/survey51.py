"""Survey 51 camera regression scenarios."""
import survey50 as previous
from survey50 import suite, require, doors, photo, check_fountain

def scenarios():
    cases={k:s.replace('T50 ', 'T51 ').replace('SURVEY 50','SURVEY 51')
           for k,s in previous.scenarios().items()}
    eye=cases['45 raised native doors 60'].split('        startWide(64,1000)')[0]
    # A busy target gets a fresh zoom-only config with inherited limits.
    eye=eye.replace('assert(b.bYawLimitOverride and b.bPitchLimitOverride)',
                    'assert(b.bYawLimitOverride==b.bPitchLimitOverride)')
    eye=eye.replace('y==0 and 32','y==0 and 64').replace('Home 1 Insert 1','Home 2 Insert 1')+"""
        startWide(0,1000)
        function pc.Pawn:GetVelocity()return {X=0,Y=0,Z=0} end
        local neck=44
        function body:GetSocketLocation(k)
            local p=pc.Pawn:K2_GetActorLocation()
            return {X=p.X,Y=p.Y,Z=p.Z+(k=="head" and neck+10 or neck)}
        end
        local releaseEye=actual.StopStateEntryPointModify
        local stale
        function actual:StopStateEntryPointModify(handle)
            local last=bone.TargetOffset
            local ok=releaseEye(self,handle)
            if ok and stale then
                bone.TargetOffset=stale=="last" and last or stale
                stale=nil
            end
            return ok
        end
        press("Home");press("PageDown")
        function previewExit()
            neck=44
            press("Right");run(120)
            press("Down");press("Down");press("Right");run(180)
            press("Home");run(110)
            assert(bone.SpringArmLength==1,report)
        end
    """
    cases['51 vertical pose passes directly to raised view']=eye+"""
        previewExit()
        neck=28;run(150)
        assert(bone.TargetOffset.Z==-4,report)
        stale="last";notch()
        assert(bone.TargetOffset.Z==25,report)
        run(120);has("carried=1 retried=0")
        endWide()
    """
    cases['51 repeated releases on one pawn get independent repairs']=eye+"""
        for i=1,2 do
            if i==2 then press("Home");press("Up");press("Up") end
            previewExit()
            stale={X=1,Y=-2,Z=-4};notch()
            assert(bone.TargetOffset.Z==-4,report)
            bone.TargetOffset={X=0,Y=0,Z=0}
            run(120);assert(bone.TargetOffset.Z==25,report)
            has("carried=0 retried="..i)
        end
        endWide()
    """
    cases['51 unrelated offset with same Z is never claimed']=eye+"""
        previewExit()
        neck=28;run(150)
        stale={X=1,Y=0,Z=-4};notch()
        run(240);assert(bone.TargetOffset.Z==-4 and bone.TargetOffset.X==1,report)
        bone.TargetOffset={X=0,Y=0,Z=0}
        run(240);assert(bone.TargetOffset.Z==0,report)
        has("carried=0 retried=0")
        endWide()
    """
    packed=cases['50 camera sweeps and grouped decorations'].split('        assert(sweepCalls==0)')[0]+"""
        UE.UKismetSystemLibrary.SphereTraceMulti=nil
        UE.APackedLevelActor={StaticClass=function()return 'packed' end}
        UE.AInstancedFoliageActor={StaticClass=function()return 'foliage' end}
        UE.ALevelInstance={StaticClass=function()return 'levels' end}
        local original=UE.UGameplayStatics.GetAllActorsOfClass
        local queries,reads=0,0
        holder.label="PackedLevelActor"
        holder.location=99999
        local foliage=group.owner
        foliage.label="InstancedFoliageActor"
        local shared,unreadable=prop(30,0),prop(40,1)
        shared.owner,unreadable.owner=foliage,foliage
        shared.label,unreadable.label="FoliageInstancedStaticMeshComponent","HierarchicalInstancedStaticMeshComponent"
        group.amount=1
        function group:GetInstanceCount()return self.amount end
        function shared:GetInstanceCount()return 99 end
        function shared:GetInstancesOverlappingSphere(p,r,worldSpace)
            assert(r==420 and worldSpace and p.X==pos.X)
            return {5,22,32}
        end
        function foliage:K2_GetComponentsByClass()return {group,shared,unreadable} end
        local parts={cup,flowers,missing,plant,wall,hidden,far}
        wall.owner,hidden.owner,far.owner=holder,holder,holder
        local perTick,stamp=0,-1
        local wrapped={}
        function wrapped:Num()return 103 end
        function wrapped:Get(i)
            if stamp~=now then stamp,perTick=now,0 end
            reads,perTick=reads+1,perTick+1
            assert(perTick<=24)
            if i<=96 then return far end
            return parts[i-96]
        end
        function holder:K2_GetComponentsByClass()return wrapped end
        function UE.UGameplayStatics.GetAllActorsOfClass(w,kind)
            if kind~='packed' and kind~='foliage' and kind~='levels' then return original(w,kind) end
            assert(w==world)
            queries=queries+1
            if kind=='foliage' then return {foliage} end
            return {holder,crowd.owner}
        end
        run(80)
        assert(queries==0 and reads==0)
    """
    cases['51 collisionless group and foliage bounds']=packed+"""
        press("Right");run(310)
        assert(queries==3 and reads==103 and sweepCalls==0,report)
        assert(cup.writes==1 and flowers.writes==1 and group.writes==1,report)
        has("groups=done queries=3 actors=2 components=106 localMeshes=4 shared=1 singles=1")
        for _,m in ipairs({wall,hidden,crowd,far,missing,shared,unreadable,plant}) do assert(m.writes==0) end
        group.amount=2
        run(45)
        assert(group.writes==2 and group.DitherByCameraOption==1,report)
        flowers.DitherByCameraOption=1
        press("Left");run(80)
        assert(queries==3 and reads==103 and cup.writes==2 and cup.DitherByCameraOption==1)
        assert(flowers.writes==1 and flowers.DitherByCameraOption==1)
        endWide()
    """
    cases['51 generated packed blueprint requires a native class match']=packed+"""
        holder.label="PLA_Cafe_Table_C"
        holder.GetComponentsByClass=holder.K2_GetComponentsByClass
        holder.K2_GetComponentsByClass=nil
        local packed=true
        function holder:IsA(k)return packed and k=="packed" end
        press("Right");run(300)
        assert(cup.writes==1 and flowers.writes==1,report)
        packed=false;run(65)
        assert(cup.writes==2 and flowers.writes==2,report)
        press("Left");endWide()
    """
    cases['51 broken group binding and foreign world']=packed+"""
        function holder:GetWorld()return {} end
        function foliage:K2_GetComponentsByClass()error("not bound") end
        press("Right");run(300)
        assert(queries==3 and reads==0 and cup.writes==0 and group.writes==0,report)
        has("groups=partial")
        press("Left");endWide()
    """
    cases['51 switching off cancels an unfinished scan']=packed+"""
        press("Right");run(31);press("Left")
        local count=queries
        run(300)
        assert(queries==count and count==1,report)
        assert(group.writes==0 and cup.DitherByCameraOption==1 and flowers.DitherByCameraOption==0)
        endWide()
    """
    return cases
