"""Survey 22 camera regression scenarios."""
import survey21 as prior
from engine import require

OPEN = """
    closeView()
    for i=1,30 do localGuy.location=localGuy.location+3;eye=eye+3;run(1) end
    local check=continuous()
    local calls,looked=requests,lookups
    state=3;pc.bShowMouseCursor=true
"""

CASES = {
    'stationary frozen opening never releases or reapplies the mesh': OPEN + """
        for i=1,300 do run(1);check() end
        covered();assert(requests==calls and lookups==looked)
        status("photo check=held close");status("frozen close=retained 1")
        status("photo starts=0");status("photo signal=walking close")
        pc.bShowMouseCursor=false;state=1;run(1);solid();check()
        run(145);solid();status("frozen check=ended");status("photo handoff=close released")
        stop();unheld()
    """,
    'one minute still then a short pan out and back': OPEN + """
        run(3600);check();covered();assert(requests==calls and lookups==looked)
        for i=1,30 do eye=eye+2;run(1);check() end
        approach(265);run(150);check();covered()
        status("frozen starts=1");status("photo handoffs=1")
        status("photo signal=walking freeze");status("frozen close=retained 1")
        pc.bShowMouseCursor=false;leave();stop();unheld()
    """,
    'same restaurant worker twice without panning': OPEN + """
        run(170);covered()
        pc.bShowMouseCursor=false;state=1;run(145);solid()
        for i=1,30 do localGuy.location=localGuy.location-3;eye=eye-3;run(1) end
        state=3;pc.bShowMouseCursor=true;run(160);check();covered()
        status("frozen close=retained 2");stop();unheld()
    """,
    'second distant NPC is only acquired after moving': OPEN + """
        local other=makeActor(1500,"ASceneNPCActor");actors={subject,other,scenery}
        run(300);covered();assert(other.mesh.writes==0 and lookups==looked)
        approach(1505);run(220)
        assert(other.mesh.DitherByCameraOption==2 and subject.mesh.DitherByCameraOption==0)
        stop();assert(other.mesh.DitherByCameraOption==0)
    """,
    'map appears during first half second': OPEN + """
        run(12);widget("UMG_WorldMap_PC_C");run(150);unheld()
        status("frozen close=retained 0");stop()
    """,
    'late inventory cancels the hold': OPEN + """
        run(180);covered();widget("UMG_Inventory_C");run(100);unheld();stop()
    """,
    'restoring an invalidated mesh never writes to the next owner': OPEN + """
        run(180);covered();local writes=subject.mesh.writes
        subject.mesh.other=scenery;run(45);clear();stop()
        assert(subject.mesh.writes==writes and scenery.mesh.writes==0)
    """,
    'detachment while the short opening is still covered': OPEN + """
        run(25);covered();enter();run(9);eye=240;run(145);covered();check()
        status("photo signal=detached movement");status("photo handoffs=1")
        pc.bShowMouseCursor=false;leave();stop();unheld()
    """,
    'right drag can hide the cursor without losing the NPC': OPEN + """
        run(150);check();pc.bShowMouseCursor=false;run(180);check()
        approach(220);run(145);covered();check();status("frozen starts=1")
        leave();stop();unheld()
    """,
    'a missing or invalid UI clock releases the original claim': OPEN + """
        run(150);covered();mod.OnCoreTick(obj,.55);unheld();stop()
    """,
    'held mesh follows neither a new world nor another visit': OPEN + """
        run(150);covered();world={};run(1);unheld();run(150);unheld();stop()
    """,
    'moving past an NPC in an unrelated menu cannot hold': OPEN + """
        for i=1,150 do localGuy.location=localGuy.location+3;run(1) end
        unheld();stop();status("frozen close=retained 0")
    """,
    'a contact behind the lens does not count as a close view': OPEN + """
        eye=690;run(160);unheld();stop();status("frozen close=retained 0")
    """,
    'no new owner when an actor starts outside the gameplay range': """
        counter(true);eye=565;run(180);unheld();stop();status("frozen close=retained 0")
    """,
    'invalidated actor is never written through during release': OPEN + """
        local writes=subject.mesh.writes
        subject.gone=true;run(160);clear();stop()
        assert(subject.mesh.writes==writes);status("frozen close=retained 0")
    """,
    'respect changes by the game to an existing mesh': OPEN + """
        run(155);covered();subject.mesh.DitherByCameraOption=1
        run(60);clear();assert(subject.mesh.DitherByCameraOption==1);stop()
    """,
    'owner moves away after opening': OPEN + """
        run(180);covered();subject.location=1900;run(45);unheld();stop()
    """,
    'transfer to explicit photo flag': OPEN + """
        run(160);covered();cam.bPhotoCameraActive=true;run(145);check();covered()
        status("frozen starts=1");cam.bPhotoCameraActive=false;run(1);unheld();stop()
    """,
    'a held key alone cannot authorize a stationary screen': """
        closeView();keys.F6=true;pc.bShowMouseCursor=true;state=3
        run(180);unheld();stop();status("frozen close=retained 0")
    """,
}

for hz in (15, 30, 60, 120, 144, 240):
    CASES[f'walking close handoff at {hz} Hz'] = OPEN + f"""
        for i=1,{hz*3} do now=now+1/{hz};mod.OnCoreTick(obj,1/{hz});check() end
        covered();assert(requests==calls and lookups==looked);stop();unheld()
    """

for panel in ('WorldMap_PC', 'Map', 'Menu', 'PauseMenu', 'PhotoAlbum', 'Inventory', 'Dialogue'):
    CASES['walking close while opening '+panel] = OPEN + f"""
        widget("UMG_{panel}_C");run(180);unheld();stop()
        status("frozen close=retained 0");status("photo starts=0")
    """

for dt in ('0', '.00001'):
    CASES['paused clock '+dt] = OPEN + """
        function UE.UGameplayStatics.GetRealTimeSeconds(w) assert(w==world);return now end
        for i=1,180 do now=now+1/60;mod.OnCoreTick(obj,"""+dt+""");check() end
        covered();stop();unheld()
    """

for condition in ['cam.bDialogueCameraActive=true', 'observe=true', 'pc.bCinematicMode=true',
                  'aiming=true','state=2','state=4','cam.bPhotoCameraActive=false','remote=true',
                  'pc.PlayerCameraManager=nil','localGuy.location=500','target.label="Other"',
                  'eye=9999','fov=0','eye=0/0','state=9','pc.Pawn=makePawn(85)']:
    CASES['held close must release on '+condition] = OPEN + """
        run(180);covered()
    """ + condition + ';run(20);unheld();stop()'
