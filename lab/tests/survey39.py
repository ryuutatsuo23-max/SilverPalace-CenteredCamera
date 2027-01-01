"""Survey 39 camera regression scenarios."""
import survey38 as previous
from survey38 import suite, require, doors, photo, check_fountain

def scenarios():
    cases={key:s.replace('T38 ', 'T39 ').replace('SURVEY 38','SURVEY 39')
           for key,s in previous.scenarios().items()}
    # At 60 Hz these straddle the three observed outdoor losses at
    # 1.271, 1.325 and 1.346 seconds. Model a proxy offset mismatch.
    for extended in (0,1):
        template=cases[f'moving doorway False persistent=True aligned 450 {extended}']
        start=template.index('indoors=false;run(27)')
        for delay in (77,80,81,132):
            cases[f'late exit {delay} extended {extended}']=template[:start]+f"""
                indoors=false
                visible({delay})
                local p=bone.TargetOffset
                bone.TargetOffset={{X=p.X-.75,Y=p.Y,Z=p.Z}}
                speed=0;visible(184);nearLength(32)
                has("resumed 0");has("late repairs=1");exitFace()
            """
        for label,approach in [('steady run','visible(270)'),('stopped','visible(60);speed=0;visible(80);speed=450;visible(20)')]:
            cases[f'late guard expired {label} {extended}']=template[:start]+f"""
                indoors=false;{approach}
                local p=bone.TargetOffset
                bone.TargetOffset={{X=p.X-.75,Y=p.Y,Z=p.Z}}
                speed=0;run(150);has("last=eye adjustment lost");has("late repairs=0");finish()
            """
        cases[f'double shift exit {extended}']=template.replace(
            'speed=0;run(220)', """
            visible(34)
            local p=bone.TargetOffset
            bone.TargetOffset={X=p.X-.75,Y=p.Y,Z=p.Z}
            speed=0;visible(220);has("late repairs=1")
            """).replace('bridges=1','bridges=2')
        cases[f'late displaced exit {extended}']=cases['moving doorway False persistent=True displaced'].replace(
            'indoors=false;run(27)','indoors=false;run(81)').replace(
            'baseline(180,80,true)',f'optData="CP2 Home 2 None {extended}";baseline(180,80,true)')
    return cases
