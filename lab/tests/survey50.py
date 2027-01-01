"""Survey 50 camera regression scenarios."""
import survey49 as previous
from survey49 import suite, require, doors, photo, check_fountain

def scenarios():
    cases={k:s.replace('T49 ', 'T50 ').replace('SURVEY 49','SURVEY 50')
           for k,s in previous.scenarios().items()}
    # At tick 1936 the camera still held our portrait after a 187 ms gap.
    bench=cases['49 uneven bench 0'].replace('11000 -20 -8','5000 -35 0').replace(
        '==-38','==-75').replace('==-8','==0').replace('==110','==50').replace(
        '110,-38,-8','50,-75,0').replace('math.abs(b.Z-z)<1','math.abs(b.Z-z)<5')
    frames="""local intervals={.186685,.163497,.158911,.170748,.158967,.149790,.148659,
        .098873,.141618,.134717,.088860,.092797,.133864,.043751,.132594,.126986,.042627,
        .148037,.092111,.136506,.096349,.150538,.091442,.143165,.096373,.091243,.090709,
        .135746,.087387,.080028}
        """
    bench=bench.replace('normalView(100,60);bone.SocketOffset.Z=-18',
        'normalView(800,90);bone.SocketOffset.Z=-40')
    cases['50 delayed bench']=bench[:bench.index('local intervals=')]+frames+bench[
        bench.index('local changes='):].replace('changes>=20','changes>=24')
    # The ten rising updates and first 21 exploring updates at the cafe.
    cafe=cases['49 close preset'].replace('speed=45;run(66)',"""
        speed=45
        for _,dt in ipairs({.209350,.225948,.226202,.293254,.210519,.146798,
            .221034,.210095,.283302,.138320}) do mod.OnCoreTick(obj,dt) end""").replace(
        'speed=0;state=1;run(1)','speed=0;state=1;mod.OnCoreTick(obj,.214191)').replace(
        'for i=1,130 do\n            run(1)',"""for _,dt in ipairs({.217835,.305767,.305812,.294629,
            .213759,.206174,.214159,.197374,.194262,.210530,.208672,.138037,.216367,.143544,
            .139124,.216128,.220897,.209106,.212155,.070692}) do
            mod.OnCoreTick(obj,dt)""")
    cases['50 long cafe animation']=cafe.replace('bone.SpringArmLength-a<36','bone.SpringArmLength-a<30')
    cases['50 retire prolonged motion']=cases['47 sustained motion retires portrait'].replace(
        'speed=130;run(125)','speed=130;for i=1,16 do mod.OnCoreTick(obj,.21) end')
    for fps in (5,6,8):
        door=cases['45 raised native doors 60'].replace('for i=1,2*fps','for i=1,2*fps+16').replace(
            'doorway(true,60);doorway(false,60)',
            f'doorway(true,{fps});doorway(false,{fps})').replace('math.abs(arm-last)<55','math.abs(arm-last)<710/fps')
        for side in (0,64):
            cases[f'50 slow doors {fps} {side}']=door.replace('startWide(64,1000)',f'startWide({side},1000)').replace(
                'projected()-64',f'projected()-{side}').replace('at(target,shiftFov,64)',f'at(target,shiftFov,{side})')
    # Reconstruct the outgoing native blend. The first two partial
    # readings used 336.758 as the endpoint. After release it was 800.
    replay=cases['50 slow doors 6 0'].replace('local x=math.min(i/(1.6*fps),stall and .36 or 1)',"""
            local dt=({.177158,.162954,.153502,.153818,.155075,.160777,.176919,.166357,
                .157253,.203264,.151989,.175246,.182054,.178715,.175928,.169178,.153995,
                .093348,.098545,.153441})[i] or .15""").replace('local u=x*x*(3-2*x)',"""
            local u=({0,.02225,.08255,.18145,.31027,.486,.68225,.8245,.9283,.99225})[i] or 1
            if room then
                local x=math.min(i/(1.6*fps),1);u=x*x*(3-2*x)
            elseif i==4 then assert(math.abs(desired-336.758)<.01,desired) end""").replace(
        'now=now+1/fps;mod.OnCoreTick(obj,1/fps)','now=now+dt;mod.OnCoreTick(obj,dt)').replace(
        'doorway(true,6);doorway(false,6);endWide()',"""
            doorway(true,6);doorway(false,6);has("paced doors 2");endWide()""")
    cases['50 recorded street return']=replay
    # No hits from the previous lists or overlap. One sweep sees a grouped
    # table collider, the other returns weak mesh handles but no blocking hit.
    sight=cases['48 props switch and restore'].split('press("Right");run(90)')[0]+"""
        collision.ActorsNeedDitherArm={};collision.ActorsNeedDitherBody={};list={}
        UE.ETraceTypeQuery={TraceTypeQuery1=0,TraceTypeQuery2=1}
        UE.FHitResult={};UE.EDrawDebugTrace={None=0}
        local holder=cup.owner
        holder.label="BP_Furniture_Table_C"
        flowers.owner=holder
        local missing=prop(18,1);missing.owner=holder;missing.Bounds=nil
        function holder:GetActorBounds()return pos,{X=1,Y=1,Z=1} end
        function holder:K2_GetComponentsByClass(kind)
            assert(kind=="StaticMeshComponent")
            return {cup,flowers,missing,far}
        end
        local sweepCalls=0
        local photoMode=false
        function UE.UKismetSystemLibrary.SphereTraceMulti(w,eye,aim,r,channel,complex,ignore,debug,out,self)
            assert(w==world and r==32 and not complex and debug==0 and self)
            if photoMode then
                assert(ignore[1]==mgr and eye.X==1800 and math.abs(aim.X-2180)<.1)
            else
                assert(ignore[1]==pc.Pawn and math.abs(aim.Z-pos.Z-50)<.1)
            end
            sweepCalls=sweepCalls+1
            if channel==0 then
                return false,{{Component={Get=function()return plant end}},{Component=group},{Component=crowd}}
            end
            out:Add({Actor=holder});out:Add({Component=wall});out:Add({Component=hidden});out:Add({Component=far})
            return true
        end
    """
    cases['50 camera sweeps and grouped decorations']=sight+"""
        assert(sweepCalls==0)
        press("Right");run(180)
        assert(cup.writes==1 and flowers.writes==1 and plant.writes==1 and missing.writes==0,report)
        assert(sweepCalls>0 and sweepCalls<=34,report)
        has("sight=ready sweeps=2 hits=7 grouped=2 instances=1")
        untouched()
        UE.UKismetSystemLibrary.SphereTraceMulti=function()error("unavailable") end
        run(150)
        assert(cup.DitherByCameraOption==1 and flowers.DitherByCameraOption==0 and plant.DitherByCameraOption==1)
        has("active=0 changed=3 restored=3")
        press("Left");endWide()
    """
    cases['50 weak results via break node']=sight+"""
        function UE.UKismetSystemLibrary.SphereTraceMulti()return true,{{hit=true}} end
        function UE.UKismetSystemLibrary.BreakHitResult(hit)
            assert(hit.hit)
            return true,false,.5,20,pos,pos,pos,pos,nil,plant.owner,plant
        end
        press("Right");run(150)
        assert(plant.writes==1 and plant.DitherByCameraOption==2 and cup.writes==0,report)
        has("sample=StaticMeshActor")
        press("Left");run(45);assert(plant.writes==2 and plant.DitherByCameraOption==1)
        endWide()
    """
    cases['50 sweep from F6']=sight+"""
        UE.EWorldState.EWS_UISystem=3
        function mgr:GetCameraLocation()return {X=1800,Y=0,Z=0} end
        function mgr:GetCameraRotation()return {Pitch=0,Yaw=0} end
        function mgr:GetWorld()return nil end
        local photo={bPhotoCameraActive=true}
        function cam:GetPhotoDummyCameraProxy()return photo end
        plant.Bounds.Origin={X=1820,Y=0,Z=0}
        press("Right");press("Home")
        pc.Pawn=nil;state=3;pc.bShowMouseCursor=true;photoMode=true
        run(290)
        assert(plant.writes==1 and plant.DitherByCameraOption==2,report)
        has("view=2 sight=ready sweeps=2")
        photo.bPhotoCameraActive=false;run(75)
        assert(plant.writes==2 and plant.DitherByCameraOption==1)
        finish();clean()
    """
    return cases
