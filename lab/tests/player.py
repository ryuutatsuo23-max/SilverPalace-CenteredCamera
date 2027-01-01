"""Map shared camera tests to the player-facing menu."""
from contextlib import ExitStack
from functools import partial
from unittest.mock import patch
import re
import fixtures as suite
from engine import require
import survey35 as tests
import survey27 as lab
import survey28 as motion
import survey29 as tabs

def release_labels(rc):
    if rc is None:
        return 'V6.18.0', 'v6.18.0 Aurora'
    return f'V6.18 RC{rc}', f'v6.18.0-rc.{rc} Aurora'


def public_script(s, edition, *, rc='2'):
    # The fixture addresses settings by the old row IDs. Only the two
    # adjustment rows moved after removing diagnostics and the face test.
    s = s.replace('for j=2,i do press("Down")end', '''
    if i<=3 then press("PageDown")
    elseif i<=8 then i=i-3
    elseif i==13 or i==14 then i=i-7
    else error("private setting "..i) end
    for j=2,i do press("Down")end''')
    header, report = release_labels(rc)
    s = s.replace('SURVEY 35', header).replace('survey 35', report)
    s = s.replace('0.3.2','0.3.3').replace('CameraPlusSurvey.txt','CameraPlusStatus.txt')
    s = re.sub(r'has\("marks=\d+ row=', 'has("row=', s)
    s = re.sub(r'has\("marks=\d+"\)', 'has("row=")', s)
    s = s.replace('has("foot mark back=320.0")','has("fault=no")')
    s = s.replace('assert(labels["Saved to the camera report"])',
                  'assert(not labels["Saved to the camera report"])')
    s = s.replace('labels=nil;press("Left")','labels=nil;press("Down")')
    # Public page count and click regions. Retain tests for hidden rows,
    # Alt-click, keyboard edits, page bindings and the close button.
    s = s.replace('and texts.Tests','and not texts.Tests and not texts["Face view (test)"]')
    s = s.replace(' / 4"', ' / 3"')
    s = s.replace('assert(labels[">  Detailed trace"] and labels["1 / 3"])',
                  'assert(labels[">  Shoulder view"] and labels["1 / 7"])')
    s = s.replace('"Face view (test)","Detailed trace","Run checks","Marker key",', '')
    s = s.replace('i<=2 and (i+2).." / 3" or i<=5 and (i-2).." / 3" or (i-5).." / 7"',
                  'i==1 and "3 / 3" or (i-1).." / 7"')
    s = s.replace('244,284,124,164,204,244,324,364}', '244,284,324,364}')
    s = s.replace('0,15,20,21,22,1,2,3,12,16','0,11,16,17,1,2,3,12')
    s = s.replace('0,15,20,21,22,4,5,6,7,8,13,14,17,18,19,23,24,25,26,27,28',
                  '0,11,16,17,4,5,6,7,8,9,10,13,14,15,18,19,20,21,22,23')
    s = s.replace('#buttons==29','#buttons==24').replace('#buttons==58','#buttons==48')
    s = s.replace('{17,222,36},{18,258,64},{19,322,36}', '{13,222,36},{14,258,64},{15,322,36}')
    s = s.replace('{17,19}', '{13,15}').replace('id==17','id==13')

    def move(m):
        n = int(m[2])
        require(n not in (22,), 'Unexpected private tab click')
        return m[1]+str(n-5 if n>=23 else n-4 if n>=15 else n)

    return re.sub(r'(click\(|buttons\[)(\d+)(?=[,\]])', move, s)


def public_cases():
    # Keep every player regression, including the later shadow/idle rigs.
    # The automatic runner, issue recorder and reverse-face orbit are private.
    private = set(lab.CASES) | set(motion.CASES)
    private |= {"shadow caster can switch to Face view and back independently",
                "abrupt pose still protects and now recovers"}
    private |= {k for k,v in tabs.CASES.items() if 'clearFace(' in v or 'exitFace(' in v or 'bow at ' in k}
    cases = {k:s for k,s in tests.scenarios().items() if k not in private}
    for k,s in list(cases.items()):
        if k.startswith('optional exit and sensitivity'):
            # Both framing rows follow Extended zoom in this build. Check
            # row 1 exactly so an old substring cannot also match row 13.
            cases[k] = s.replace('for i=1,3 do press("Down")end;press("Right");finish()',
                                 'for i=1,5 do press("Down")end;press("Right");finish()').replace(
                                     'has("marks=1 row=1")', 'has("row=1 fault=no")')
        if k.startswith('combined shadow caster keeps'):
            cases[k] = s.replace('has("face=Off")','has("shadow path=intact")')
        if k.startswith('tab keys preserve'):
            cases[k] = s.split('menu(1);press("Down");page(')[0]+'''
        menu(1);press("Down");page("First person","Scroll out to exit","Shoulder view","2 / 4")
        press("PageDown");press("Down");page("Camera","Scroll sensitivity","Show body","2 / 7")
        press("PageDown");page("First person","Scroll out to exit","Shoulder view","2 / 4")
        press("PageUp");page("Camera","Scroll sensitivity","Show body","2 / 7")
        finish();assert(optWrites==0 and zoomWrites==0 and #traces==0 and not markerData)
        '''
        if k.startswith('only visible tab accepts'):
            cases[k] = s.split('for id=20,22 do')[0]+'''
        for id=20,21 do
            local w=buttons[id-4+1]
            assert(w.vis==4 and not w.IsFocusable and math.abs(w.position.X-(16+173*(id-20))*1.2)<.01)
            assert(math.abs(w.position.Y-96)<.01 and math.abs(w.size.X-202.8)<.01)
        end
        click(20,false);click(8,true);click(9,true)
        page("First person","First person","Shoulder view","1 / 4")
        click(20,true);click(1,true);click(2,true)
        page("Camera","Shoulder view","Show body","1 / 7")
        click(21,true);click(16,true)
        page("First person","First person","Show body","1 / 1")
        finish();has("clicks=3");assert(optWrites==0 and not heightData and #traces==0)
        '''
    require(len(cases) == 715 and tests.CASES.keys() <= cases.keys(),
            'Unexpected public coverage or missing dismount checks')
    return cases


def check_public(code, base, *, rc='2'):
    header, report = release_labels(rc)
    for token in (header.encode(), ('Camera+ ' + report).encode(),
                  b'EXPERIMENTAL', b'CameraPlusStatus.txt', b'zoom memory=',
                  b'"Shoulder key"', b'"Extended zoom"', b'frozen close=retained', b'party %d/%d',
                  b'api.tabs={"Camera","First person"}', b'dismount zoom=', b'mounted zoom='):
        require(token in code, 'Missing '+repr(token))
    for token in (b'SURVEY ', b'CameraPlusSurvey', b'markedUntil', b'CameraTrace', b'Marker key',
                  b'Face view', b'Detailed trace', b'Run checks', b'CameraPlusMarker', b'api.lab',
                  b'makeLab', b'testZoom', b'testReady', b'controls.marker', b'faceToggle', b'T35 '):
        require(token not in code, 'Private feature '+repr(token))
    with ExitStack() as stack:
        for owner, name in [(suite.survey, 'CAPTURE'), (suite, 'SURVEY_SINK')]:
            sink = getattr(owner, name).replace(b'CameraPlusSurvey.txt', b'CameraPlusStatus.txt')
            stack.enter_context(patch.object(owner, name, sink))
        stack.enter_context(patch.object(suite, 'tabbed_menu', partial(public_script, rc=rc)))
        menu = suite.menu.EXTRA.copy()
        key = '04 keyboard only, right marks without writing'
        menu[key] = menu[key].replace('for j=1,4 do press("Right");press("Down");normal() end',
                                      'for j=1,10 do press("Down");normal() end')
        stack.enter_context(patch.dict(suite.menu.EXTRA, menu))
        suite.run(code, base, edition='35', extra=public_cases(),
                  photo_extra={**tests.doors.CASES, **tests.photo.CASES})
