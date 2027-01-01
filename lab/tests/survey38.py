"""Survey 38 camera regression scenarios."""
import survey37 as previous
from survey37 import suite, require, doors, photo, check_fountain

def scenarios():
    cases = {}
    for key, script in previous.scenarios().items():
        s = script.replace('T37 ', 'T38 ').replace('SURVEY 37', 'SURVEY 38').replace('Mind Palace zoom','Indoor zoom')
        if key.startswith('palace opt-in'):
            s=s.replace('run(160);at(300,80)','run(160);at(1000,80)')
        if key=='return to ordinary room with opt-in still enabled':
            s=s.replace('run(240);at(300,80)','run(240);at(1000,80)')
        if key.startswith('moving doorway') and key.endswith('True'):
            # A displaced lens must still use the validated recovery path.
            cases[key+' displaced']=s.replace('pivot.X-.75','pivot.X-8')
            for speed in (150,450):
                for extended in (0,1):
                    replay=s.replace(
                        'speed=450;run(150)',f'speed={speed};run(150)').replace(
                        'baseline(800,90)',f'optData="CP2 Home 2 None {extended}";baseline(800,90)').replace(
                        'baseline(180,80,true)',f'optData="CP2 Home 2 None {extended}";baseline(180,80,true)').replace(
                        'run(18)\n                else', 'for i=1,18 do run(1);assert(token and not token.regular and not body.bHiddenInGame,report) end\n                else').replace(
                        'has("resumed 1")','has("resumed 0");has("bridges=1")')
                    require(f'optData="CP2 Home 2 None {extended}"' in replay and
                            'for i=1,18 do' in replay, 'Missing doorway fixture')
                    cases[f'{key} aligned {speed} {extended}']=replay
            continue
        cases[key]=s
    wide=cases['palace opt-in MindPalaceFinal_P MindPalaceFinal_P']
    start=wide.index('press("Home");press("PageUp");')
    end=wide.index('for i=1,20 do pulse',start)
    saved='bindFixture=true;indoorData="CI1 1 Insert";'+wide[:start]+wide[end:]
    cases['saved indoor option and shortcut']=saved.replace(
        'press("Home");press("Right");press("Home");','press("Insert");assert(indoorData=="CI1 0 Insert",report);')
    cases['bind and clear indoor key']='bindFixture=true;'+wide[:end]+"""
        assert(indoorData=="CI1 1 None","save "..tostring(indoorData))
        press("Home");press("Left");run(10);keys.Insert=true;run(6);keys.Insert=false;run(10)
        assert(indoorData=="CI1 1 Insert","bind "..tostring(indoorData))
        press("Left");run(10);keys.Delete=true;run(6);keys.Delete=false;run(10)
        assert(indoorData=="CI1 1 None","save "..tostring(indoorData))
        press("Home");finish();clean()
    """
    cases['indoor binding respects existing shoulder']=cases['saved indoor option and shortcut'].replace('Home 2 None 1','Home 2 Insert 1').replace(
        'press("Insert");assert(indoorData=="CI1 0 Insert",report);run(200);at(300,80)',
        'has("bridges=0 key=Unbound");at(1000,80)')
    cases['invalid indoor preference']='indoorData="bad";'+cases['Palace remains capped until opt-in']
    cases['indoor session if save refused']='rejectIndoor=true;'+wide
    return cases
