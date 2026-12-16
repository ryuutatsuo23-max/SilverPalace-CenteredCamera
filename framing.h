#pragma once
#include <algorithm>
#include <cmath>
#include <numbers>

namespace framing {
struct Vec {
    double x{},y{},z{};
    Vec operator-(Vec b) const {return {x-b.x,y-b.y,z-b.z};}
    Vec operator+(Vec b) const {return {x+b.x,y+b.y,z+b.z};}
    Vec operator*(double k) const {return {x*k,y*k,z*k};}
    double dot(Vec b) const {return x*b.x+y*b.y+z*b.z;}
    double length() const {return std::sqrt(dot(*this));}
};
struct Pose {
    Vec eye{};
    double pitch{},yaw{},roll{},fov{},stamp{};
};
enum Mode { Boost=1, Combat=2, Recenter=3, Explore=4 };
struct Request {
    Mode mode{};
    Vec pawn{};
    double arm{},target{};
    bool clear{};
    double weight{1};
    bool wide{};
    double from{},rise{},lens{80};
    // Exit anchor in camera space. The pawn and eye are sampled again at render time.
    double depth{},height{};
    bool span{},tight{};
    // Outward boost may use just a freshly checked prefix of the requested path.
    double extension{};
    // Vertical travel remaining at the first verified exit sample.
    double drop{60};
};
constexpr double rad=std::numbers::pi/180.0;
inline Vec forward(const Pose& p) {
    double h=std::cos(p.pitch*rad);
    return {h*std::cos(p.yaw*rad),h*std::sin(p.yaw*rad),std::sin(p.pitch*rad)};
}
inline double side(const Pose& p,Vec pawn) {
    Vec d=pawn-p.eye;
    return d.y*std::cos(p.yaw*rad)-d.x*std::sin(p.yaw*rad);
}
inline Vec vertical(Pose p) {p.pitch+=90;return forward(p);}
// Let the stock view advance up to the eased distance. Multiplying its
// entire motion by the elapsed fraction still transmits a mid-blend snap.
// Natural lag beyond the expected endpoint fades out with the blend.
inline double heldBack(double moved,double goal,double weight,bool pullback) {
    auto bounded=[](double n,double end){return std::clamp(n,std::min(0.,end),std::max(0.,end));};
    double inside=bounded(moved,goal);
    if(pullback && goal>0 && moved>0){
        // A hard min switches velocity abruptly when the game's motion
        // crosses the eased path. Round that corner, staying behind BOTH
        // limits. Narrow the overlap to zero at either end for exact release.
        const double t=1-weight,step=goal*t;
        const double width=goal*std::min({.12,t,weight});
        const double overlap=std::max(0.,width-std::abs(inside-step));
        const double travel=std::min(inside,step)-(width>0?overlap*overlap/(4*width):0);
        // Keep a brief overrun out of the middle of the pullback.
        return moved-travel-(moved-inside)*t*t*t*t;
    }
    // Let excess travel back in more slowly than the planned movement.
    // At weight zero the exact, current game view is still restored.
    double tail=moved>goal && goal>0 ? weight*(2-weight) : weight;
    return inside-bounded(inside,goal*(1-weight))+(moved-inside)*tail;
}
// Measure BOTH axes on the rendered pose. The spring arm can still describe
// the previous frame when the game finishes the pullback in a single tick.
inline Vec exitShift(const Pose& p,const Request& r) {
    Vec d=r.pawn-p.eye,ray=forward(p),up=vertical(p);
    const bool pullback=r.target>r.from;
    return ray*heldBack(d.dot(ray)-r.depth,r.target-r.from,r.weight,pullback)
        +up*heldBack(d.dot(up)-r.height,r.drop,r.weight,pullback);
}
struct Sweep {
    double start,end,limit;
    bool contains() const {return start<=limit && end<=limit;}
};
inline Sweep coverage(const Request& r,const Pose& a,const Pose& b) {
    const double limit=r.wide?108.:r.tight?24.:48.;
    if(r.mode==Explore){
        // Match the exact segment swept by Lua. A capsule is convex, so if
        // both ends fit, the line between them fits with 12 units to spare.
        auto ray=forward(a),up=vertical(a);
        auto start=r.span?a.eye+ray*(r.arm-r.target)+up*(r.rise-r.drop):a.eye;
        auto segment=a.eye+ray*(r.arm-r.from)+up*r.rise-start;
        auto gap=[&](Vec p){
            auto d=p-start;
            auto t=std::clamp(d.dot(segment)/std::max(1.e-9,segment.dot(segment)),0.,1.);
            return (d-segment*t).length();
        };
        return {gap(b.eye),gap(b.eye+exitShift(b,r)),limit};
    }
    double extra=r.extension>0?r.extension:r.target-r.arm;
    return {(b.eye-a.eye).length(),((b.eye-forward(b)*extra)-(a.eye-forward(a)*extra)).length(),limit};
}
inline bool valid(const Pose& p,double rollLimit=3.) {
    return p.eye.length()<1.e9 && std::abs(p.pitch)<1.e5 && std::abs(p.yaw)<1.e5 &&
        std::abs(std::remainder(p.roll,360.))<rollLimit && p.fov>10 && p.fov<170 &&
        p.stamp>0 && std::isfinite(p.stamp);
}
inline bool same(const Pose& a,const Pose& b) {
    return a.stamp==b.stamp && a.eye.x==b.eye.x && a.eye.y==b.eye.y && a.eye.z==b.eye.z &&
        a.pitch==b.pitch && a.yaw==b.yaw && a.roll==b.roll && a.fov==b.fov;
}
// A bank changes the horizon, not the forward axis. Only allow a mild,
// continuous bank in the verified fast flight view. Never edit rotation.
inline bool fullBoost(const Request& r,const Pose& a,const Pose& b) {
    return r.mode==Boost && a.fov>=113 && a.fov<=116 && b.fov>=113 && b.fov<=116 &&
        std::abs(std::remainder(a.roll-b.roll,360.))<=2;
}
inline double rangeTolerance(const Request& r) {
    return std::max(100.,.17*r.arm);
}
// A null result means the adjustment is valid. Work from the fresh stock pose,
// never integrate wheel input, previous corrections, or the measured distance.
inline const char* solve(Request r,Pose before,Pose now,Pose& out) {
    out=now;
    const bool fast=fullBoost(r,before,now);
    const double rollLimit=fast?8.:3.;
    if(!valid(now,rollLimit) || !valid(before,rollLimit) || !(r.pawn.length()<1.e9) ||
       !(r.arm>=175 && r.arm<=850 && r.target>=180 && r.target<=800)) return "invalid";
    if(now.stamp<=before.stamp || now.stamp-before.stamp>0.20) return "timing";
    auto d=r.pawn-now.eye;
    double range=d.length(),pitch=std::remainder(now.pitch,360.);
    bool largeStep=(now.eye-before.eye).length()>std::max(115.,r.arm*0.55);
    if(std::abs(pitch)>76 || std::abs(std::remainder(now.yaw-before.yaw,360.))>32 ||
       (r.mode!=Explore && (std::abs(now.fov-before.fov)>1.5 || largeStep))) return "cut";
    if(r.mode==Explore){
        // Permit a large step only at the predicted centered exploration
        // endpoint, inside a full sweep. A cutaway must still win immediately.
        double advance=d.dot(forward(now))-r.depth;
        double lift=d.dot(vertical(now))-r.height;
        bool arrived=r.span && std::abs(range-r.target)<35 && std::abs(side(now,r.pawn))<12 &&
            std::abs(advance-(r.target-r.from))<25 && lift>=20 && lift<=90 &&
            (now.fov>=89 || std::abs(now.fov-before.fov)<=1.);
        double outward=r.wide?std::min(85.,std::max(0.,r.target-r.arm)):0.;
        // The script passes the real arm for coverage even on a small
        // overrun. Accept only the centered, already lowering exit shot.
        bool settling=r.target>r.from && r.rise>=12 && std::abs(side(now,r.pawn))<12 &&
            r.arm>r.target && r.arm<=r.target+32 && std::abs(range-r.target)<65;
        if(!(r.weight>0 && r.weight<=1 && r.from>=175 && r.from<=805 && r.lens>=79.5 && r.lens<=90.5 &&
             std::abs(r.depth-r.from)<=std::max(45.,r.from*.15) && std::abs(r.height)<=140 &&
             r.rise>=0 && r.rise<=95 && r.drop>=20 && r.drop<=61 && r.arm>=std::min(r.target,r.from)-6 &&
             (settling || r.arm<=std::max(r.target,r.from)+6)) ||
           before.fov<79.5 || before.fov>90.5 || now.fov<79.5 || now.fov>90.5 ||
           std::abs(pitch)>55 || std::abs(std::remainder(now.pitch-before.pitch,360.))>6 ||
           std::abs(std::remainder(now.yaw-before.yaw,360.))>10 ||
           std::abs(side(now,r.pawn))>r.arm*.28 ||
           (!arrived && (largeStep || std::abs(now.fov-before.fov)>3 || range<r.arm*.8 ||
                         range>r.arm+std::max(r.arm*.25,outward))))
            return "cut";
        if(!r.clear) return "obstructed";
        if(!coverage(r,before,now).contains()) return "turn";
        Vec candidate=now.eye+exitShift(now,r);
        auto relative=r.pawn-candidate;
        if(relative.dot(forward(now))<100 || std::hypot(relative.x,relative.y)<90) return "compressed";
        double angle=std::remainder(std::atan2(relative.y,relative.x)/rad-now.yaw,360.);
        if(std::abs(angle)>26) return "cut";
        out.eye=candidate;
        out.yaw=now.yaw+angle*r.weight;
        out.fov=now.fov-heldBack(now.fov-r.lens,90-r.lens,r.weight,r.target>r.from);
        return nullptr;
    }
    if(r.mode==Combat || r.mode==Recenter){
        // A returning character can still be on the game's shorter arm.
        // Only rotate a stable gameplay view. Never move the eye to match
        // the saved zoom or apply a frame of the previous character's yaw.
        if(!(r.weight>0 && r.weight<=1)) return "weight";
        if(r.mode==Recenter){
            if(std::abs(now.fov-80)>.6 ||
               std::abs(before.fov-80)>.6 || std::abs(now.fov-before.fov)>.4 ||
               std::abs(pitch)>50 || std::abs(std::remainder(now.pitch-before.pitch,360.))>5 ||
               std::abs(std::remainder(now.yaw-before.yaw,360.))>8 ||
               std::abs(std::remainder(now.roll,360.))>1 || range<.90*r.arm || range>1.12*r.arm ||
               (now.eye-before.eye).length()>r.arm*.18) return "handoff cut";
        }else if(std::abs(now.fov-80)>1.5 || std::abs(before.fov-80)>1.5 ||
                 std::abs(r.arm-r.target)>5 || range<0.82*r.arm || range>1.20*r.arm) return "combat view";
        if(std::hypot(d.x,d.y)<90) return "combat view";
        // Look horizontally at the active character. The eye stays on the
        // collision-tested side of walls. Leave the controller and pitch alone.
        double angle=std::remainder(std::atan2(d.y,d.x)/rad-now.yaw,360.);
        if(std::abs(angle)>(r.mode==Recenter?18:26)) return "cut";
        if(std::abs(angle)<0.12) return "centered";
        out.yaw=now.yaw+angle*r.weight;
        return nullptr;
    }
    // Lua verifies the flight socket against the 95..115 degree lens blend.
    // Keep correcting the residual on both ramps, including the last frame
    // that arrives at normal FOV. The stock arm itself tapers the correction.
    Vec ray=forward(now);
    double depth=d.dot(ray);
    // 18:41:50: the stock 200 arm reached range 312 during a turn.
    // Separate forward depth from radial distance. Extra distance is
    // accepted only on an outward sweep at full boost, never a close cut.
    bool outwardTurn=fast && r.clear && r.target>r.arm && depth>=r.arm-75 &&
        std::abs(d.dot(vertical(now)))<=250 && range<=r.arm+180;
    if(r.mode!=Boost || r.target<200 || now.fov<94.9 || now.fov>116 ||
       before.fov<=95 || before.fov>116 || (std::abs(range-r.arm)>rangeTolerance(r) && !outwardTurn) ||
       std::abs(side(now,r.pawn))>165) return "flight view";
    double delta=r.arm-r.target;
    if(std::abs(delta)<2) return "matched";
    // Preserve the mount pivot, vertical lift and selected shoulder. The arm
    // snapshot is a length along the viewing axis, not a pawn-to-eye radius.
    // At 18:41:08 a turn compressed the 800 arm to 676 while zooming in.
    // Shorten the inward move before it reaches the near cutout. Never
    // move the eye farther out to compensate for an already close view.
    if(fast && delta>0 && depth>=r.arm-180 && depth>150)
        delta=std::min(delta,depth-150);
    if(depth-delta<75) return "compressed";
    Vec candidate=now.eye+ray*delta;
    if(delta<0){
        if(!r.clear) return "obstructed";
        if(!(r.extension>=0 && r.extension<=-delta+.015)) return "invalid";
        // If the mount is already farther forward during a turn, consume
        // that excess gradually instead of adding it to the full zoom.
        // This only shortens the tested segment and never changes the preset.
        double extra=r.extension>0?r.extension:-delta;
        if(outwardTurn)extra=std::min(extra,r.target+40-depth);
        if(extra<1)return "matched";
        candidate=now.eye-ray*extra;
        auto check=coverage(r,before,now);
        if(check.start>check.limit) return "turn";
        if(check.end>check.limit){
            // At 18:14:42 the tip moved 118.6 with 108 checked. Stay in
            // this tick's end sphere instead of dropping a 600-unit zoom.
            // On a larger turn, shorten the path continuously. The distance
            // between corresponding points is bounded by the interpolation
            // of the endpoint distances. Limit the sideways correction to 32.
            const double allowance=std::min(32.,extra*.1);
            const double fraction=std::min(1.,(check.limit+allowance-check.start)/(check.end-check.start));
            const double reach=extra*fraction;
            Vec center=before.eye-forward(before)*reach;
            Vec offset=(now.eye-ray*reach)-center;
            const double gap=offset.length();
            candidate=center+offset*(check.limit/std::max(check.limit,gap));
            if((now.eye-candidate).dot(ray)<1) return "turn";
        }
    }
    out.eye=candidate;
    return nullptr;
}
}
