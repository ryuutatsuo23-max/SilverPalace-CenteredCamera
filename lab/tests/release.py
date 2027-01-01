"""Run v6.19.0 regression cases on the supplied release module."""
from contextlib import ExitStack
from unittest.mock import patch
import re
import player as public
import survey51 as gameplay
import fixtures as suite
from boundaries import check_fountain
public_script = public.public_script

def adapt(script, edition, **kwargs):
    # The new eighth camera row shifts the ID of every button after the
    # rows by one and the start of the second widget instance by two.
    text = public_script(script, edition, rc=None)
    text = text.replace('0.3.3', '0.3.4').replace('SURVEY 51', 'V6.19.0')
    text = text.replace('survey 51', 'v6.19.0 Aurora').replace(' / 7"', ' / 8"')
    text = text.replace('for j=1,10 do press', 'for j=1,11 do press').replace('488*', '528*')
    text = text.replace('id-4+1', 'id-3+1').replace('buttons==24', 'buttons==25').replace('buttons==48', 'buttons==50')

    def move(match):
        i = int(match[2])
        return match[1] + str(i + int(i >= 11) + int(i >= 25))

    text = re.sub(r'(click\(|buttons\[)(\d+)(?=[,\]])', move, text)
    text = text.replace('0,11,16,17,1,2,3,12', '0,12,17,18,1,2,3,13')
    text = text.replace('0,11,16,17,4,5,6,7,8,9,10,13,14,15,18,19,20,21,22,23',
                        '0,12,17,18,4,5,6,7,8,9,10,11,14,15,16,19,20,21,22,23,24')
    text = text.replace('{13,222,36},{14,258,64},{15,322,36}', '{14,222,36},{15,258,64},{16,322,36}')
    text = text.replace('{13,15}', '{14,16}').replace('id==13', 'id==14')
    return text.replace('"Camera height","Shoulder offset"}) do',
                        '"Camera height","Shoulder offset","Indoor zoom"}) do')


def cases():
    menu, live = public.public_cases(), gameplay.scenarios()
    # The instant menu restores have been superseded by the three smooth
    # return tests in the 46 series. Use the current correction counts.
    for name in list(menu):
        if name.startswith(('Game stop returns on first eligible map frame',
                            'map closes at the saved close', 'talk closes at the saved close')):
            del menu[name]
        elif re.match('extended (indoors|outdoors) recovers once per (menu|dialogue)', name):
            menu[name] = live[name]
        elif name.startswith('optional exit and sensitivity'):
            menu[name] = menu[name].replace('for i=1,5 do press("Down")end;press("Right");finish()',
                                            'for i=1,6 do press("Down")end;press("Right");finish()')
        elif name.startswith('changing the range while'):
            menu[name] = menu[name].replace('enterEye();press("Up")', 'enterEye();press("Up");press("Up")')

    # Use only controls shipped to players. These tests run without the
    # private raised preset, prop scanner, marker key, trace or third tab.
    pattern = (r'51 (vertical|repeated|unrelated)|50 (long|delayed|retire|slow|recorded)|'
               r'49 (long|close|uneven|quick|first quick|reject)|48 (?!props)|'
               r'40 |41 |42 (?!restore press|preset interrupted)|4[3-7] ')
    extra = {k: v for k, v in live.items() if re.match(pattern, k)}
    for name in ('saved indoor option and shortcut', 'bind and clear indoor key'):
        extra[name] = live[name].replace('press("PageUp");for j=1,3 do press("Down") end',
                                         'for j=1,7 do press("Down") end')
    for name in ('40 seat actor', '40 seat role', '40 seat posture', '41 interaction home'):
        extra[name], count = re.subn(
            r'press\("PageDown"\);press\("Right"\);run\((?:25|30)\).*?press\("Right"\);',
            'press("PageDown");run(30);assert(not next(traces) and not token and service.w);',
            extra[name], flags=re.S)
        assert count == 1
    assert len(extra) == 266
    return menu, extra


def verify(code, base=None):
    menu, extra = cases()
    check_fountain(code, base)
    with ExitStack() as stack:
        stack.enter_context(patch.object(public, 'release_labels', lambda rc: ('V6.19.0', 'v6.19.0 Aurora')))
        stack.enter_context(patch.object(public, 'public_script', adapt))
        stack.enter_context(patch.object(public, 'public_cases', lambda: menu))
        public.check_public(code, base, rc=None)
        for owner, name in [(suite.survey, 'CAPTURE'), (suite, 'SURVEY_SINK')]:
            sink = getattr(owner, name).replace(b'CameraPlusSurvey.txt', b'CameraPlusStatus.txt')
            stack.enter_context(patch.object(owner, name, sink))
        stack.enter_context(patch.object(suite, 'tabbed_menu', adapt))
        # Base groups ran above. Only the additional scenarios need the
        # indoor and seated preference storage fixtures from edition 51.
        for group in (suite.angles.stable.CASES, suite.angles.CASES, suite.photo.observe.CASES,
                      suite.photo.CASES, suite.survey.CASES, suite.menu.EXTRA, suite.JOINT, suite.HANDOFF):
            stack.enter_context(patch.dict(group, {}, clear=True))
        suite.run(code, base, edition='51', extra=extra)
