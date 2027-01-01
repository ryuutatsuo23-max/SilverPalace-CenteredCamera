"""Field-of-view boundaries and transitions at the fountain."""
import fixtures as suite
from engine import require

FOUNTAIN = {
    '1000': (966.6, 315.8, 0),
    '980': (947.1, 311.1, 0),
    '920': (887.1, 302.3, 0),
}

MISSED = b"""
    run(292);solid();status("NPC lookup=unavailable")
    assert(lookups==0 and subject.mesh.writes==0 and second.mesh.writes==0)
    state=3;pc.bShowMouseCursor=true;run(3);enter();run(10)
    eye=-110;rise=48;side=0;run(150);unheld()
    status("photo starts=0");status("photo check=no handoff")
    assert(second.mesh.DitherByCameraOption==0)
"""

READY = b"""
    local beforeQueries=lookups
    run(292);solid()
    assert(subject.mesh.DitherByCameraOption==2 and second.mesh.DitherByCameraOption==2,files[log])
    status("NPC lookup=available");status("NPC parts=adjusted")
    assert(reads==1 and lookups>beforeQueries and lookups-beforeQueries<=10)
"""

ENTER = b"""
    local check,count=continuous(),second.mesh.writes
    local function frames(n)
        for i=1,n do
            run(1);check()
            assert(second.mesh.DitherByCameraOption==2 and second.mesh.writes==count)
        end
    end
    state=3;pc.bShowMouseCursor=true;frames(3);enter();frames(10)
    eye=-110;rise=48;side=0;frames(150);covered()
    status("photo signal=detached movement");status("photo handoff=retained")
    status("photo coverage=nearby mesh");status("photo interruptions=0")
"""

FINISH = b"""
    pc.bShowMouseCursor=false;leave();run(150);solid()
    stop();unheld()
    assert(second.mesh.DitherByCameraOption==0)
    assert(remotePlayer.mesh.writes==0 and scenery.mesh.writes==0 and far.mesh.writes==0)
    assert(reads==1)
assert(keyReads==0 and preferenceReads==0 and writes==0)"""

def position(x, z, y):
    return f'eye=-{x};rise={z};side={y};'.encode()


def scene(code, base, on=True):
    state = suite.angles.stable.new_state(code, base)
    setup = suite.SURVEY_SINK
    if b'DragoHorse_CameraPlusStatus.txt' in code:
        setup = setup.replace(b'CameraPlusSurvey.txt', b'CameraPlusStatus.txt')
    setup += suite.angles.ENGINE.encode()
    # Start with the requested zoom on the very first proximity sample.
    tail = b'run(2);solid()\n'
    require(suite.photo.SETUP.endswith(tail), 'Photo fixture changed')
    state.execute(setup + suite.photo.SETUP.removesuffix(tail))
    if b'DragoHorse_CameraPlusMarker.txt' in code:
        # A private build reads the optional marker key once at startup.
        state.execute(b"""
            local load=_SP.LoadManager.LoadFileToString
            function _SP.LoadManager:LoadFileToString(file,tag,dir)
                if file=="DragoHorse_CameraPlusMarker.txt" then
                    assert(tag=="DragoHorse_CameraPlusMarker" and dir==1)
                    return nil
                end
                return load(self,file,tag,dir)
            end
        """)
    state.execute(b"""
        local load=_SP.LoadManager.LoadFileToString
        reads=0
        function _SP.LoadManager:LoadFileToString(file,tag,dir)
            if file=="DragoHorse_CameraPlusControls.txt" then
                reads=reads+1
                return "CP2 Home 1 Insert "..wide
            end
            if file=="DragoHorse_CameraPlusIndoor.txt" then
                assert(tag=="DragoHorse_CameraPlusIndoor" and dir==1)
                return nil
            end
            if file=="DragoHorse_CameraPlusZoom.txt" or file=="DragoHorse_CameraPlusHeight.txt" then return nil end
            return load(self,file,tag,dir)
        end
        local down=pc.IsInputKeyDown
        function pc:IsInputKeyDown(k)
            if k.KeyName=="Insert" then return false end
            return down(self,k)
        end
        cam.GetPhotoDummyCameraProxy=nil
        localGuy.location=0
        subject.location=45
        second=makeActor(-65,"ASceneNPCActor")
        remotePlayer=makeActor(55,"ASceneNPCActor");remotePlayer.player=true
        far=makeActor(2250,"ASceneNPCActor")
        actors={subject,second,scenery,remotePlayer,far}
        tilt=-16.7
        function manager:GetCameraLocation()return {X=eye,Y=side or 0,Z=rise or 0}end
    """)
    state.execute(b'wide=1' if on else b'wide=0')
    return state


def check_fountain(code, base, *, previous=False):
    for zoom, sample in FOUNTAIN.items():
        state = scene(code, base)
        script = MISSED if previous and zoom == '1000' else READY + ENTER
        state.execute(position(*sample) + script + FINISH, name=('fountain-' + zoom).encode())
    if previous:
        print('RC2 control reproduced loss at 1000 and retained both NPCs at 980 and 920')
        return
    cases = {
        'ordinary limit inclusive': (False, (1000, 0, 0), READY + ENTER),
        'ordinary limit unchanged': (False, (1000.1, 0, 0), MISSED),
        'just beyond ordinary': (True, (1000.1, 0, 0), READY + ENTER),
        'high pivot and shoulder': (True, (20, 1150, -64), READY + ENTER),
        'other shoulder': (True, (966.6, 375.8, 64), READY + ENTER),
        'extended limit inclusive': (True, (1200, 0, 0), READY + ENTER),
        'beyond limit': (True, (1200.1, 0, 0), MISSED),
        'diagonal beyond limit': (True, (1000, 700, 0), MISSED),
        'mount at extended zoom': (True, (1040, 90, 32),
            b'ride();localGuy=pc.Pawn;localGuy.location=0;' + READY + ENTER),
        'ordinary UI releases parts': (True, FOUNTAIN['1000'], READY + b"""
            widget("UMG_WorldMap_PC_C");state=3;pc.bShowMouseCursor=true;run(160)
            unheld();assert(second.mesh.DitherByCameraOption==0);status("photo starts=0")
        """),
        'second opening after Esc': (True, FOUNTAIN['1000'], READY + ENTER + b"""
            pc.bShowMouseCursor=false;leave()
        """ + position(*FOUNTAIN['1000']) + READY + ENTER
            + b'status("photo starts=2");status("photo handoffs=2")'),
    }
    for name, (enabled, sample, script) in cases.items():
        state = scene(code, base, enabled)
        state.execute(position(*sample) + script + FINISH, name=name.encode())
    print(len(FOUNTAIN) + len(cases), 'RC3 visibility scenarios passed')


def add_area_cases(cases):
    template = cases['repeat indoor and outdoor restores without input or new writes']
    rig, sep, _ = template.partition('zoomData="CZ1 40000 15600"')
    require(sep, 'Missing release scenario setup')
    start = rig + '''
        optData="CP2 Home 2 None 1"
        zoomData="CZ1 100000 28800"
        baseline(800,90)
        local stats,sys=UE.UGameplayStatics,UE.UKismetSystemLibrary
    '''
    finish = '''
        finish();clean()
        assert(zoomWrites==0 and zoomData=="CZ1 100000 28800" and optWrites==0)
        assert(corrections==releases)
    '''
    cases['optional area fields can fail independently'] = start + r'''
        function stats.GetCurrentLevelName() error("unknown optional binding") end
        function stats.GetGameState() error("unsupported") end
        function sys.GetObjectName(o) if o==world then return "Town" end end
        function pc.Pawn:GetMovementBaseActor() error("unsupported") end
        run(210);at(1000,90)
        has("area check 1=level=? world=Town state=? mode=? floor=?")
        cross(true,180,80);run(210);at(288,80)
        function stats.GetCurrentLevelName() return "xyz\nunsafe-identifier" end
        function sys.GetObjectName(o) if o==world then return ("x"):rep(81) end end
        run(210);has("area check 1=level=? world=? state=? mode=? floor=?")
        assert(not report:find("unsafe-identifier",1,true))
    ''' + finish
    cases['private area report observes changes without applying a quest preset'] = start + '''
        local map,ground,reads="Street","Block_A",0
        local game={GameModeClass={}}
        function game:GetClass() return {GetName=function()return "AreaState" end} end
        function stats.GetCurrentLevelName(w,strip)
            assert(w==world and strip==true);reads=reads+1;return map
        end
        function stats.GetGameState(w) assert(w==world);return game end
        function sys.GetObjectName(o)
            if o==world then return "SharedWorld" end
            if o==game.GameModeClass then return "GameClass" end
        end
        function pc.Pawn:GetMovementBaseActor() return scenery end
        function sys.GetPathName(o)
            assert(o==scenery)
            return "/Game/Maps/"..ground..".Main:PersistentLevel.PrivateActor"
        end
        run(210);at(1000,90)
        has("area check 1=level=Street world=SharedWorld state=AreaState mode=GameClass floor=Block_A")
        assert(reads>0 and reads<=5)
        map,ground="Shared","Shop"
        cross(true,180,80);run(210);at(288,80);has("floor=Shop")
        ground="Palace";run(210);at(288,80);has("area history 1=level=Shared")
        has("floor=Palace");has("area history 3=level=Street")
        assert(not report:find("PrivateActor") and not report:find("/Game/Maps/"))
        for i=1,7 do map="Change"..i;run(210) end
        has("area history 6=level=Change2");assert(not report:find("area history 7"))
        cross(false,800,90);run(210);at(1000,90)
    ''' + finish
    cases['private area check never raises the real indoor limit'] = rig + '''
        optData="CP2 Home 2 None 1";baseline(180,80,true)
        function UE.UGameplayStatics.GetCurrentLevelName() return "Fixture_Palace" end
        run(210);has("area check 1=level=Fixture_Palace")
        for i=1,8 do pulse(-12) end
        run(210);at(300,80);assert(zoomData=="CZ1 0 30000")
        finish();clean();assert(corrections==releases)
    '''
    return rig
