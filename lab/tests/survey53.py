"""Survey 53 camera regression scenarios."""
import survey52 as prior
from survey52 import suite

def scenarios():
    cases = {k:s.replace('T52 ', 'T53 ').replace('SURVEY 52', 'SURVEY 53')
             for k,s in prior.scenarios().items()}
    prefix = cases['52 renderer F6 and photo cursor'].split('        press("Right");run(60);press("Home")')[0]
    cases['53 F6 lens displacement without scenery changes'] = prefix + """
        for i=1,4 do press("Up") end
        press("Right");run(60);press("Home")
        pc.Pawn=nil;state=3;pc.bShowMouseCursor=true
        run(260)
        function mgr:GetCameraLocation()return {X=1800,Y=46,Z=75} end
        function mgr:GetFOVAngle()return 71 end
        run(40)
        assert(table.concat(traces):find(",0.000,46.000,75.000,0.000,71.000",1,true),report)
        photo.bPhotoCameraActive=false;run(90)
        assert(flag==1 and requests==0 and resets==0,report)
        finish();clean()
    """
    return cases
