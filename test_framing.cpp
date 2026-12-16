#include "framing.h"
#include <cassert>
#include <cstdio>
using namespace framing;
static void transitionTests() {
    // Both directions of the lens change, with either end of the zoom
    // range selected. Sample stock frames, including a one-frame delay
    // between reading the spring arm and seeing the new viewport.
    for (int fps:{30,60,120}) for (bool entering:{false,true}) for (double zoom:{200.,800.}) {
        const int steps=entering?fps:2*fps;
        const double start=1000-zoom;
        auto stock=[&](int i){
            double t=double(i)/steps;
            double mix=entering?t:1-t;
            double arm=zoom+(start-zoom)*mix;
            return Pose{{-arm,0,45-mix*25},0,0,0,95+20*mix,50.+double(i)/fps};
        };
        for(int i=1;i<steps;++i) {
            auto a=stock(i),b=stock(i+1);
            Pose out{};
            Request r{Boost,{},-a.eye.x,zoom,true};
            assert(!solve(r,a,b,out));
            assert(std::abs(out.eye.x+zoom)<=600./steps+.001);
            assert(out.eye.z==b.eye.z && out.fov==b.fov && out.yaw==b.yaw);
            if(zoom==800){
                r.clear=false;
                assert(solve(r,a,b,out) && same(out,b));
            }
        }
    }
    struct Sample {double arm,range,fov,zoom;};
    for(auto s:{Sample{770.9,725,114,200},Sample{320.8,306,99,200},Sample{276.5,329,112.4,800},
                Sample{457.5,491,104.3,680},Sample{701.6,700,111.7,200},Sample{394,418,101.5,200},
                Sample{210,276,95.3,200}}) {
        Pose a{{-s.range,0,0},0,0,0,s.fov,19},b=a,out{};
        b.stamp+=.016;b.fov-=.2;
        Request r{Boost,{},s.arm,s.zoom,true};
        assert(!solve(r,a,b,out) && std::abs(out.eye.x-b.eye.x-s.arm+s.zoom)<.01);
        b.fov=90;assert(solve(r,a,b,out) && same(out,b));
    }
    Pose a{{-420,70,0},0,0,0,80,40},b=a,out{};b.stamp+=.016;
    Request r{Recenter,{},420,800,false,.5};
    assert(!solve(r,a,b,out) && std::abs(side(out,{}))<36 && std::abs(side(out,{}))>34);
    r.weight=1;
    assert(!solve(r,a,b,out) && std::abs(side(out,{}))<.001);
    assert((out.eye-b.eye).length()==0 && out.pitch==b.pitch && out.fov==b.fov);
    for(int i=0;i<8;i++){
        auto cut=b;auto rec=r;
        if(i==0)cut.eye.x=-152;
        if(i==1)cut.fov=79.4;
        if(i==2)cut.roll=1.5;
        if(i==3)cut.yaw=9;
        if(i==4)cut.pitch=7;
        if(i==5)rec.weight=NAN;
        if(i==6)rec.weight=1.1;
        if(i==7)rec.mode=Combat;
        assert(solve(rec,a,cut,out) && same(out,cut));
    }
    std::puts("Boost ramp replay at 30/60/120 fps, recorded arm samples, switch yaw and cut rejection passed");
}
static void exitAndTurnTests() {
    // At 200 -> 800 a five degree turn displaces the far end of the
    // sweep by ~70. Use the extra room only when that volume was clear.
    Pose a{{-200,0,0},0,0,0,115,8},b=a,out{};
    b.stamp+=.016;
    for(double angle:{-5.,5.}){
        b.yaw=angle;b.eye=forward(b)*-200;
        Request flight{Boost,{},200,800,true};
        assert(!solve(flight,a,b,out));
        assert((out.eye-Vec{-800,0,0}).length()<=48.001 && out.eye.length()>790);
        flight.wide=true;
        assert(!solve(flight,a,b,out) && (out.eye-forward(b)*-800).length()<.001);
        flight.clear=false;
        assert(solve(flight,a,b,out) && same(out,b));
        flight.clear=true;
        b.yaw=angle*2;b.eye=forward(b)*-200;
        assert(!solve(flight,a,b,out) && (out.eye-Vec{-800,0,0}).length()<=108.001);
        b.yaw=angle*2.4;b.eye=forward(b)*-200;
        assert(!solve(flight,a,b,out) && out.eye.length()>620 && out.eye.length()<800);
        assert(std::hypot(out.eye.y,out.eye.z)<=108.001);
        b.yaw=angle*7;b.eye=forward(b)*-200;
        assert(solve(flight,a,b,out) && same(out,b));
    }
    // Pre-tick samples trail the actual viewport by one frame. Simulate
    // both recorded exits and changes across the full zoom range.
    struct Exit {double from,to,rise,lens;};
    for(auto fps:{30,60,120}) for(auto e:{Exit{180,320,55,80},Exit{800,800,60,90},
                                         Exit{800,320,55,80},Exit{180,800,60,90}}){
        auto stock=[&](int i){
            double t=std::min(1.,i/(fps*.28));
            return Pose{{-std::lerp(e.from,e.to,t),0,40-e.rise*t},0,0,0,
                         std::lerp(80.,e.lens,t),20.+double(i)/fps};
        };
        auto anchor=stock(1),last=anchor;
        for(int i=1;i<=fps*.6;++i){
            a=stock(i);b=stock(i+1);
            double t=std::min(1.,(i-1)/((e.to>e.from?.50:.42)*fps));
            double w=std::round(1e6*(1-t*t*(3-2*t)))/1e6;
            Request r{Explore,{},-a.eye.x,e.to,true,w,std::abs(e.from-e.to)>=280,
                      -anchor.eye.x,anchor.eye.z-a.eye.z,anchor.fov,-anchor.eye.x,-anchor.eye.z,true};
            if(w>0){
                const char* rejection=solve(r,a,b,out);
                if(rejection)std::fprintf(stderr,"Exit %.0f to %.0f at %d fps frame %d arm %.2f range %.2f: %s\n",
                    e.from,e.to,fps,i,r.arm,b.eye.length(),rejection);
                assert(!rejection);
                assert(out.pitch==b.pitch && out.roll==b.roll && out.yaw==b.yaw);
                assert((out.eye-b.eye).length()<=(exitShift(b,r)).length()+.001);
            }else out=b;
            assert((out.eye.x-last.eye.x)*(e.from-e.to)>=-.001);
            assert(out.eye.z<=last.eye.z+.001 && out.fov>=last.fov-.001);
            last=out;
        }
        assert(same(last,b) && last.eye.x==-e.to && last.fov==e.lens);
    }
    a={{-320,0,-15},0,0,0,80,40};b=a;b.stamp+=.02;
    for(int i=0;i<8;i++){
        Request r{Explore,{},320,320,true,.5,false,180,55,80,180,-40,true};
        auto cut=b;
        if(i==0)r.clear=false;
        if(i==1)r.rise=NAN;
        if(i==2)r.from=0;
        if(i==3)cut.fov=60;
        if(i==4)cut.eye.x=-59;
        if(i==5)cut.eye.y=100;
        if(i==6)r.weight=1.1;
        if(i==7)cut.yaw=12;
        assert(solve(r,a,cut,out) && same(out,cut));
    }
    std::puts("Combat exits and zoom reversal at 30/60/120 fps, swept boost turns and blocked paths passed");
}
static void recordedTransitions() {
    // Reconstruct the 18:14:42 turn and 18:14:43 braking geometry from
    // the measured near/far displacements. The second sweep is synthetic.
    for(double sign:{-1.,1.})for(bool tight:{false,true}){
        const double arm=tight?237.:200.,travel=tight?19.3:38.9,tip=tight?44.6:118.6;
        const double extra=800-arm,limit=tight?24.:108.;
        Pose a{{-arm,0,45},0,0,0,tight?113.7:115.,8},b=a,out{};
        b.stamp+=.016;
        b.yaw=sign*2*std::asin((tip-travel)/(2*extra))/rad;
        b.eye=a.eye+(forward(a)-forward(b))*(travel*extra/(tip-travel));
        Request r{Boost,{},arm,800,true,1,!tight};
        r.tight=tight;r.extension=extra;
        auto check=coverage(r,a,b);
        assert(std::abs(check.start-travel)<.001 && std::abs(check.end-tip)<.001);
        assert(!solve(r,a,b,out));
        assert((out.eye-(a.eye-forward(a)*extra)).length()<=limit+.001);
        assert((out.eye-b.eye).length()>extra-22 && out.fov==b.fov && out.yaw==b.yaw);
        r.clear=false;
        assert(solve(r,a,b,out) && same(out,b));
        r.clear=true;r.extension=150;b=a;b.stamp+=.016;
        assert(!solve(r,a,b,out) && (out.eye-b.eye).length()==150);
        r.extension=extra+1;
        assert(solve(r,a,b,out) && same(out,b));
        r.extension=extra;b.eye.y=limit+1;
        assert(solve(r,a,b,out) && same(out,b));
    }
    // The clip cuts from a cropped body to a full figure in one frame.
    // Replay a one-tick completion at several phases of the pullback.
    for(int fps:{30,60,75,120})for(double snap:{.01,.13,.22}){
        auto frame=[&](double t){
            double progress=t>=snap?1:t/.35;
            Pose p{{},-8.7,12*t,0,std::lerp(80.2,90.,progress),10+t};
            p.eye=forward(p)*-std::lerp(183.3,320.,progress)+vertical(p)*std::lerp(38.6,-20.,progress);
            return p;
        };
        auto last=frame(0);
        for(int i=0;i<fps*.6;++i){
            double t=double(i)/fps,linear=std::min(1.,t/.50);
            double weight=std::round(1e6*(1-linear*linear*(3-2*linear)))/1e6;
            auto a=frame(t),b=frame(double(i+1)/fps),out=b;
            Request r{Explore,{},-a.eye.dot(forward(a)),320,true,weight,false,183.3,
                      38.6-a.eye.dot(vertical(a)),80.2,183.3,-38.6,true};
            if(weight>0){
                assert(!solve(r,a,b,out));
                assert(std::abs(out.yaw-b.yaw)<.001 && out.pitch==b.pitch);
                auto cut=b;cut.fov=52;
                Pose rejected{};
                assert(solve(r,a,cut,rejected) && same(cut,rejected));
                cut=b;cut.eye.y+=75;
                assert(solve(r,a,cut,rejected) && same(cut,rejected));
                if(t<snap && double(i+1)/fps>=snap){
                    r.span=false;
                    assert(solve(r,a,b,rejected) && same(b,rejected));
                }
            }
            assert((out.eye-last.eye).length()<800./fps+2 && out.fov>=last.fov-.001);
            assert(out.fov-last.fov<50./fps+.15);
            last=out;
        }
        assert(std::abs(last.eye.dot(forward(last))+320)<.001 && last.fov==90);
    }
    std::puts("Turn edge projection, partial sweeps and one-tick 180 to 320 exits at 30/60/75/120 fps passed");
}
static void turnAndExitRegression() {
    // Recorded 18:41:50: range 312, arm 200, side -7 and 115 degree
    // lens. Reconstruct both turn directions, including the old 300 cutoff.
    for(double sign:{-1.,1.}){
        Request r{Boost,{},200,800,true,1,true};
        r.extension=600;
        double last=0;
        for(double distance:{290.,299.,300.,301.,312.,324.,312.,297.,280.}){
            Pose b{{},-3.2,sign*25,0,115,8.016},out{};
            Vec right{-std::sin(b.yaw*rad),std::cos(b.yaw*rad),0};
            b.eye=forward(b)*-std::sqrt(distance*distance-49)+right*(7*sign);
            Pose a=b;a.stamp=8;a.eye=a.eye+right*18.1;
            assert(!solve(r,a,b,out));
            double rendered=(r.pawn-out.eye).dot(forward(b));
            assert(rendered>=790 && rendered<=850 && (!last || std::abs(last-rendered)<20));
            assert(out.yaw==b.yaw && out.pitch==b.pitch && out.fov==b.fov);
            last=rendered;
            if(distance!=312)continue;
            for(int i=0;i<7;++i){
                auto bad=r;auto cut=b;
                if(i==0)bad.clear=false;
                if(i==1)cut.fov=80;
                if(i==2)cut.eye=forward(b)*-490;
                if(i==3)cut.yaw+=40;
                if(i==4)cut.stamp=a.stamp;
                if(i==5)cut.eye=forward(b)*-75;
                if(i==6)cut.eye=forward(b)*-260+right*170;
                assert(solve(bad,a,cut,out) && same(out,cut));
            }
            auto shortPath=r;shortPath.extension=100;
            assert(!solve(shortPath,a,b,out) && (out.eye-b.eye).length()<=100.001);
        }
    }
    for(double height:{-220.,-180.,120.,235.}){
        Request r{Boost,{},200,800,true,1,true};
        r.extension=600;
        Pose q{{},-3.2,0,4.4,115,7},edited{};
        q.eye=forward(q)*-std::sqrt(312.*312.-height*height-49)+vertical(q)*height+Vec{0,7,0};
        auto pre=q;pre.stamp-=.016;pre.roll=3.4;pre.yaw=-1;
        assert(!solve(r,pre,q,edited) && edited.roll==q.roll);
        assert((edited.eye-q.eye).length()<=600.01 && edited.eye.length()>760 && edited.eye.length()<870);
        pre.roll=-4;assert(solve(r,pre,q,edited) && same(q,edited));
        pre.roll=q.roll=9;assert(solve(r,pre,q,edited) && same(q,edited));
        pre.roll=q.roll=0;pre.fov=q.fov=108;
        assert(solve(r,pre,q,edited) && same(q,edited));
    }
    Request inward{Boost,{},800,200,false};
    Pose nearA{{-664,49,116},0,0,0,115,7},nearB=nearA,close{};
    nearB.stamp+=.016;
    assert(!solve(inward,nearA,nearB,close) && close.eye.x==-150);
    nearB.eye.x=-420;
    assert(solve(inward,nearA,nearB,close) && same(nearB,close));
    Pose a{{-320,0,-12},0,0,0,89,9},b=a,out{};
    Request exit{Explore,{},320,320,true,.72,false,182.6,51,80.2,182.6,-38.9,true};
    double previous=0;
    for(double arm:{320.,344.,338.,326.,320.}){
        b.stamp+=.016;b.eye.x=-arm;
        assert(!solve(exit,a,b,out));
        if(previous)assert(std::abs(out.eye.x-previous)<12);
        previous=out.eye.x;
        a=b;exit.arm=arm;exit.weight-=.05;
    }
    exit.arm=425;b.stamp+=.016;
    assert(solve(exit,a,b,out) && same(b,out));
    std::puts("Full boost across 300, clear and blocked turns, and 180-320 exit overrun passed");
}
static void settledExitTests() {
    // Use the two logged V6.15.6 heights and pitches. Reconstruct the
    // unsampled poses with a 0.42 s stock pullback and a one-frame delay.
    for(int fps:{30,60,75,120,165})for(bool low:{false,true}){
        const double z=low?36.2:40,arm=low?179.2:180;
        const auto stock=[&](double t){
            double u=std::min(1.,t/.42);
            auto k=u*u*(3-2*u);
            Pose p{{},low?.9:-10.3,25,0,80+10*k,50+t};
            p.eye=forward(p)*-std::lerp(arm,320.,k)+vertical(p)*std::lerp(z,-20.,k);
            return p;
        };
        const double first=.035;
        auto last=stock(first);
        const auto ray=forward(last),up=vertical(last);
        const double from=-last.eye.dot(ray),height=last.eye.dot(up),lens=last.fov;
        double peak=0,previous=0;
        for(int i=0;i<fps*.6;++i){
            double time=double(i)/fps,t=std::min(1.,time/.50);
            double w=std::round(1e6*(1-t)*(1-t)*(1+2*t))/1e6;
            auto a=stock(first+time),b=stock(first+time+1./fps),out=b;
            Request r{Explore,{},-a.eye.dot(ray),320,true,w,false,from,
                      height-a.eye.dot(up),lens,from,-height,true};
            r.drop=height+20;
            if(w>0){
                assert(!solve(r,a,b,out));
                assert(coverage(r,a,b).contains());
                assert(out.pitch==b.pitch && out.roll==b.roll && std::abs(out.yaw-b.yaw)<1e-8);
                assert(out.eye.dot(ray)>=b.eye.dot(ray)-1e-6);
                assert(out.eye.dot(up)>=b.eye.dot(up)-1e-6 && out.fov<=b.fov+1e-6);
            }else assert(same(out,b));
            auto delta=last.eye-out.eye;
            assert(delta.dot(ray)>=-1e-6 && delta.dot(up)>=-1e-6 && out.fov>=last.fov-1e-6);
            double step=delta.length();
            peak=std::max(peak,step);
            assert(step<=460./fps && out.fov-last.fov<=30./fps);
            // Catch whole-percent plateaus and a snap at final release.
            if(i && time<.5)assert(step>0);
            assert(std::abs(step-previous)<=3800./(fps*fps)+.001);
            if(time>=.50)assert(step<=1900./(fps*fps)+.001);
            previous=step;last=out;
        }
        std::printf("180->320 at %d fps, Z %.1f: peak step %.3f, final FOV %.1f\n",fps,z,peak,last.fov);
    }
}
int main() {
    settledExitTests();
    turnAndExitRegression();
    recordedTransitions();
    exitAndTurnTests();
    transitionTests();
    Pose p{{-775,4,0},0,0,0,115,100},q=p,out{};
    q.stamp+=.016;
    Request f{Boost,{},800,200,false};
    assert(!solve(f,p,q,out) && out.eye.x==-175 && out.eye.y==4 && out.fov==115);
    assert(same(q,q) && !same(out,q));
    for(double yaw:{0.,89.,179.,-179.,270.})for(double pitch:{-35.,0.,20.}){
        p={{},pitch,yaw,0,115,100};
        p.eye=forward(p)*-800;
        q=p;q.stamp+=.016;
        for(int n=200;n<800;n+=40){
            f.target=n;
            assert(!solve(f,p,q,out) && std::abs(out.eye.length()-n)<.001);
        }
        p.eye=forward(p)*-200;
        q=p;q.stamp+=.016;
        f.arm=200;f.target=800;
        assert(solve(f,p,q,out));
        f.clear=true;
        assert(!solve(f,p,q,out) && std::abs(out.eye.length()-800)<.001);
        q.yaw+=12;
        assert(!solve(f,p,q,out) && out.eye.length()>500);
        Vec center=p.eye-forward(p)*std::clamp((p.eye-out.eye).dot(forward(p)),0.,600.);
        assert((out.eye-center).length()<=48.001);
        q.yaw+=25;assert(solve(f,p,q,out) && same(q,out));
        f={Boost,{},800,200,false};
    }
    Request c{Combat,{},800,800,false};
    // Each partial step must use the current stock view, including when
    // the next character is on the other side of the screen.
    for (double y:{-133.,171.}){
        p={{-775,y,60},-4,0,0,80,40};q=p;q.stamp+=.02;
        const double full=std::atan2(-y,775.)/rad;
        auto step=c;
        for(double weight:{.01,.16,.50,.84,1.}){
            step.weight=weight;
            assert(!solve(step,p,q,out) && std::abs(out.yaw-full*weight)<.00001);
            assert(out.pitch==q.pitch && out.roll==q.roll && out.fov==q.fov && (out.eye-q.eye).length()==0);
        }
        for(double weight:{0.,-1.,1.01,static_cast<double>(NAN)}){
            step.weight=weight;
            assert(solve(step,p,q,out) && same(out,q));
        }
    }
    for(double y:{-180.,-112.,112.,180.}){
        p={{-775,y,60},-4,0,0,80,40}; q=p;q.stamp+=.02;
        assert(!solve(c,p,q,out) && std::abs(side(out,{}))<.001);
        assert(out.pitch==q.pitch && (out.eye-q.eye).length()==0);
        assert(solve(c,p,p,out));
        q.fov=52;assert(solve(c,p,q,out));
        q.fov=80;q.eye.x=-152;assert(solve(c,p,q,out));
        q.eye.x=NAN;assert(solve(c,p,q,out));
    }
    // V6.15, 16:41:29 after the last character handoff.
    p={{-750,118,180},-12.7,0,0,80,40};q=p;q.stamp+=.02;
    assert(!solve(c,p,q,out) && std::abs(side(out,{}))<.001);
    assert(out.pitch==q.pitch && out.eye.y==118 && out.fov==80);
    p={{-200,-3,150},-4.3,0,0,115,41};q=p;q.stamp+=.02;
    f={Boost,{},200,800,true};
    assert(!solve(f,p,q,out) && std::abs((out.eye-q.eye).length()-600)<.001);
    p={{775,10,0},-4,179,0,80,30};q=p;q.stamp+=.01;
    assert(!solve(c,p,q,out) && std::abs(out.yaw-q.yaw)<3);
    q.eye.x=152;p.eye.x=152;assert(solve(c,p,q,out));
    std::puts("Boost in/out, swept clearance, combat yaw, collision, cache and cut tests passed");
}
