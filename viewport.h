#pragma once
// Local V6.15 preview. Use UE4SS's exported callback API only. No Lua calls
// from the callbacks and no hot reload. The pre-tick hands off one request.
// A fresh viewport sample must still have the same owner, view and lens.
#include "framing.h"
#include <functional>
#include <optional>
#include <cstdio>

namespace RC::Unreal {
    class UEngine;
    class UGameViewportClient;
    namespace Hook {
        __declspec(dllimport) void RegisterGameViewportClientTickPostCallback(std::function<void(UGameViewportClient*,float)>);
        __declspec(dllimport) void RegisterEngineTickPostCallback(std::function<void(UEngine*,float)>);
    }
}
namespace viewport {
using namespace RC::Unreal;
using namespace framing;
struct Link {
    FObjectPropertyBase* p{};
    int offset{};
    UObject* get(const void* owner) const {
        return owner && p ? p->GetObjectPropertyValue(static_cast<const Byte*>(owner)+offset) : nullptr;
    }
};
static FProperty* field(UObject* owner,const wchar_t* name) {
    auto* p=owner->GetPropertyByNameInChain(name);
    if(!p || p->GetArrayDim()!=1)return nullptr;
    auto off=p->GetOffset_Internal(),size=p->GetElementSize();
    auto* cls=owner->GetClassPrivate();
    if(!cls || off<0 || size<1 || size>65536 || off>cls->GetPropertiesSize()-size)return nullptr;
    return p;
}
static Link linkTo(FProperty* p,int base=0) {
    if(!p || p->GetElementSize()!=sizeof(void*) ||
       (!kind(p,L"ObjectProperty") && !kind(p,L"ObjectPtrProperty")))return {};
    return {static_cast<FObjectPropertyBase*>(p),base+p->GetOffset_Internal()};
}
static Record member(UObject* owner,const wchar_t* name) {
    auto* p=field(owner,name);
    auto* t=structure(p);
    return t ? Record{t,reinterpret_cast<Byte*>(owner)+p->GetOffset_Internal()} : Record{};
}
// Reuse only validated field descriptors for the same reflected classes.
// Re-resolve every object through its weak reference before a late access.
struct Layout {
    UClass *pcClass{},*managerClass{},*pawnClass{},*rootClass{};
    Link pawn,manager,target,root;
    int x{},y{},z{},pitch{},yaw{},roll{},fov{},stamp{},rx{},ry{},rz{};
    int fovWidth{},stampWidth{};
    char diagnostic[160]{};
    // FName spelling is case-insensitive. A cooked game can intern
    // TimeStamp as Timestamp or FOV as Fov. Still check type and bounds.
    static FProperty* named(Record r,Name key) {
        if(!r)return nullptr;
        int left=256;
        for(auto* p=r.type->GetPropertyLink();p && --left;p=p->GetPropertyLinkNext()){
            auto actual=p->GetName();
            if(CompareStringOrdinal(actual.data(),static_cast<int>(actual.size()),
                                    key.data(),static_cast<int>(key.size()),TRUE)!=CSTR_EQUAL)continue;
            return r.field(actual);
        }
        return nullptr;
    }
    static Record nested(Record r,Name key){
        auto* p=named(r,key);
        auto* t=structure(p);
        return t ? Record{t,r.data+p->GetOffset_Internal()} : Record{};
    }
    static int offset(UObject* o,Record rec,Name name,int width) {
        auto* p=named(rec,name);
        if(!p || p->GetElementSize()!=width ||
           !kind(p,width==4?L"FloatProperty":L"DoubleProperty"))return 0;
        return static_cast<int>(rec.data-reinterpret_cast<Byte*>(o))+p->GetOffset_Internal();
    }
    static int lensOffset(UObject* o,Record rec,Name name,int& width){
        auto* p=named(rec,name);
        width=p?p->GetElementSize():0;
        if(width!=4 && width!=8)return 0;
        return offset(o,rec,name,width);
    }
    const char* problem(Record rec,Name key){
        auto* p=named(rec,key);
        auto kindName=p?p->GetFullName():L"absent";
        auto type=rec?label(rec.type->GetName()):"missing";
        std::snprintf(diagnostic,sizeof diagnostic,"field %s.%s type=%s width=%d",
            type.c_str(),label(key).c_str(),label(kindName.substr(0,kindName.find_first_of(L" :"))).c_str(),
            p?p->GetElementSize():0);
        return diagnostic;
    }
    const char* resolve(UObject* pc,UObject* m,UObject* actor) {
        if(pcClass && pcClass==pc->GetClassPrivate() && managerClass==m->GetClassPrivate() &&
           pawnClass==actor->GetClassPrivate())return nullptr;
        *this={};
        pawn=linkTo(field(pc,L"Pawn"));
        manager=linkTo(field(pc,L"PlayerCameraManager"));
        if(!pawn.p || !manager.p)return "controller fields";
        auto view=member(m,L"ViewTarget");
        if(!view)return "view target";
        target=linkTo(view.field(L"Target"),static_cast<int>(view.data-reinterpret_cast<Byte*>(m)));
        if(!target.p)return "view actor";
        auto cache=member(m,L"CameraCachePrivate"),pov=nested(cache,L"POV");
        if(!cache)return "cache unavailable";
        if(!pov)return problem(cache,L"POV");
        auto loc=nested(pov,L"Location"),rot=nested(pov,L"Rotation");
        if(!loc)return problem(pov,L"Location");
        if(!rot)return problem(pov,L"Rotation");
        stamp=lensOffset(m,cache,L"TimeStamp",stampWidth);
        fov=lensOffset(m,pov,L"FOV",fovWidth);
        x=offset(m,loc,L"X",8);y=offset(m,loc,L"Y",8);z=offset(m,loc,L"Z",8);
        pitch=offset(m,rot,L"Pitch",8);yaw=offset(m,rot,L"Yaw",8);roll=offset(m,rot,L"Roll",8);
        if(!stamp)return problem(cache,L"TimeStamp");
        if(!fov)return problem(pov,L"FOV");
        if(!x || !y || !z)return problem(loc,!x?L"X":!y?L"Y":L"Z");
        if(!pitch || !yaw || !roll)return problem(rot,!pitch?L"Pitch":!yaw?L"Yaw":L"Roll");
        root=linkTo(field(actor,L"RootComponent"));
        if(auto* r=root.get(actor)){
            auto locRoot=member(r,L"RelativeLocation");
            rx=offset(r,locRoot,L"X",8);ry=offset(r,locRoot,L"Y",8);rz=offset(r,locRoot,L"Z",8);
            if(rx && ry && rz)rootClass=r->GetClassPrivate();
        }
        managerClass=m->GetClassPrivate();pawnClass=actor->GetClassPrivate();pcClass=pc->GetClassPrivate();
        return nullptr;
    }
    Vec position(UObject* actor,Vec old) const {
        auto* r=root.get(actor);
        if(!r || !rootClass || r->GetClassPrivate()!=rootClass)return old;
        auto* b=reinterpret_cast<Byte*>(r);
        Vec fresh{read<double>(b+rx),read<double>(b+ry),read<double>(b+rz)};
        // A rider can be attached. Only accept world-like root coordinates.
        return (fresh-old).length()<60 ? fresh : old;
    }
    Pose sample(UObject* m) const {
        auto* b=reinterpret_cast<Byte*>(m);
        return {{read<double>(b+x),read<double>(b+y),read<double>(b+z)},
            read<double>(b+pitch),read<double>(b+yaw),read<double>(b+roll),Scalar{b+fov,fovWidth}.value(),Scalar{b+stamp,stampWidth}.value()};
    }
    void apply(UObject* m,Mode mode,const Pose& p) const {
        auto* b=reinterpret_cast<Byte*>(m);
        if(mode==Combat || mode==Recenter || mode==Explore)std::memcpy(b+yaw,&p.yaw,8);
        if(mode==Boost || mode==Explore){
            std::memcpy(b+x,&p.eye.x,8);std::memcpy(b+y,&p.eye.y,8);std::memcpy(b+z,&p.eye.z,8);
        }
        if(mode==Explore){
            // lensOffset validated the numeric type and bounds. Restore the
            // exact original lens, including changes smaller than 0.001.
            if(fovWidth==4){
                float lens=static_cast<float>(p.fov);
                std::memcpy(b+fov,&lens,4);
            }else std::memcpy(b+fov,&p.fov,8);
        }
    }
};
struct Work {
    FWeakObjectPtr pc,manager,pawn,view;
    Request request;
    Pose before,original{},edited{};
    bool changed=false;
    UObject* owner(const Layout& l) const {
        auto* m=manager.Get();auto* c=pc.Get();auto* a=pawn.Get();auto* v=view.Get();
        if(!m || !c || !a || !v || m->GetClassPrivate()!=l.managerClass || c->GetClassPrivate()!=l.pcClass ||
           a->GetClassPrivate()!=l.pawnClass || l.pawn.get(c)!=a || l.manager.get(c)!=m || l.target.get(m)!=v)
            return nullptr;
        return m;
    }
};
#include "visibility.h"
struct Session {
    Layout layout;
    std::optional<Work> work;
    bool disabled=false;
    char report[240]{};
    void finish() {
        if(!work)return;
        auto& w=*work;
        if(!w.changed)std::snprintf(report,sizeof report,"no viewport sample");
        else if(auto* m=w.manager.Get();m && m->GetClassPrivate()==layout.managerClass &&
                same(layout.sample(m),w.edited)){
            layout.apply(m,w.request.mode,w.original);
            if(!same(layout.sample(m),w.original)){disabled=true;std::snprintf(report,sizeof report,"restore failed");}
        }else std::snprintf(report,sizeof report,"view replaced before end");
        work.reset();
    }
    void adjust() {
        if(!work || work->changed || disabled)return;
        auto& w=*work;
        auto* m=w.owner(layout);
        if(!m){work.reset();std::snprintf(report,sizeof report,"owner changed");return;}
        auto& r=w.request;
        auto& p=w.original;
        p=layout.sample(m);
        r.pawn=layout.position(w.pawn.Get(),r.pawn);
        const char* why=solve(r,w.before,p,w.edited);
        if(!why){
            if(r.mode==Explore && layout.fovWidth==4)w.edited.fov=static_cast<float>(w.edited.fov);
            w.changed=true;
            layout.apply(m,r.mode,w.edited);
            if(!same(layout.sample(m),w.edited)){
                std::snprintf(report,sizeof report,"readback failed");disabled=true;return;
            }
        }
        const bool swept=(r.mode==Boost && r.target>r.arm) || r.mode==Explore;
        auto check=swept?coverage(r,w.before,p):Sweep{};
        const char* result=why?why:"adjusted";
        const auto distance=(r.pawn-p.eye).length();
        if(!why && r.mode==Boost && r.target>r.arm){
            if(r.extension>0 && r.extension<r.target-r.arm-.02)result="limited";
            else if(distance-r.arm>rangeTolerance(r))result="tracking";
            else if(check.end>check.limit)result="edge";
        }
        std::snprintf(report,sizeof report,"%s %s arm=%.0f selected=%.0f range=%.0f->%.0f side=%.0f->%.0f fov=%.1f weight=%.2f",
            r.mode==Boost?"boost":r.mode==Recenter?"recenter":r.mode==Explore?"exit":"combat",result,r.arm,r.target,
            distance,(r.pawn-w.edited.eye).length(),side(p,r.pawn),side(w.edited,r.pawn),p.fov,r.weight);
        if(swept){
            auto n=std::strlen(report);
            std::snprintf(report+n,sizeof report-n," travel=%.1f tip=%.1f limit=%.0f lens=%.1f",
                check.start,check.end,check.limit,w.edited.fov);
        }
        if(r.mode==Explore && !why){
            // Report the corrected pose along the two axes that moved.
            // Radial range alone mixes camera height and distance.
            const auto offset=r.pawn-w.edited.eye;
            auto n=std::strlen(report);
            std::snprintf(report+n,sizeof report-n," depth=%.2f height=%.2f",
                offset.dot(forward(w.edited)),-offset.dot(vertical(w.edited)));
        }
        if(r.mode==Boost && (why || distance-r.arm>rangeTolerance(r))){
            auto n=std::strlen(report);
            std::snprintf(report+n,sizeof report-n," depth=%.0f roll=%.1f/%.1f",
                (r.pawn-p.eye).dot(forward(p)),w.before.roll,p.roll);
        }
        if(why)work.reset();
    }
};
// UE4SS dispatches both callbacks on the game thread. An invocation on a
// different thread has no request. No owner, script or state survives a frame.
static thread_local Session session;
static void callback(bool end) noexcept {
    try {
        if(end){visibility.restore();session.finish();}
        else session.adjust();
    }
    catch(...){session.disabled=true;session.work.reset();}
}
static void protectedTick(bool end) noexcept {
    __try {callback(end);}
    __except(GetExceptionCode()==EXCEPTION_ACCESS_VIOLATION ? EXCEPTION_EXECUTE_HANDLER : EXCEPTION_CONTINUE_SEARCH) {
        session.disabled=true;
        session.work.reset();
    }
}
static void viewportPost(UGameViewportClient*,float){protectedTick(false);}
static void enginePost(UEngine*,float){protectedTick(true);}
#ifdef CAMERA_TEST
}
#else
static int command(lua_State* state) noexcept {
    try {
        RC::LuaMadeSimple::Lua lua(state);
        auto reply=[&](const char* msg){lua.set_string(msg,std::strlen(msg));return 1;};
        auto n=lua.get_stack_size();
        if(n==0){
            static const bool installed=[](){
                try {
                    Hook::RegisterEngineTickPostCallback(enginePost);
                    Hook::RegisterGameViewportClientTickPostCallback(viewportPost);
                    return true;
                }catch(...){return false;}
            }();
            return reply(installed?"ready":"unavailable");
        }
        auto& s=session;
        s.finish();
        if(s.disabled)return reply("disabled");
        if(n==2 && lua.is_integer(1) && lua.is_integer(2)){
            auto* m=reinterpret_cast<UObject*>(lua.get_integer(1));
            const auto enable=lua.get_integer(1);
            if(!aligned(m) || (enable!=0 && enable!=1))return 0;
            auto status=visibility.update(m,enable==1,GetModuleHandleW(L"sp-greendamn.asi")!=nullptr);
            if(std::strcmp(status,"unavailable")==0){
                auto info=std::string(status)+visibility.details;
                return reply(info.c_str());
            }
            return reply(status);
        }
        if(n!=12 && n!=13 && n!=18)return 0;
        for(int i=1;i<=n;++i)if(!lua.is_integer(i))return 0;
        auto mode=lua.get_integer(1);
        auto ptr=[&](){return reinterpret_cast<UObject*>(lua.get_integer(1));};
        auto* c=ptr();auto* m=ptr();auto* a=ptr();auto* v=ptr();
        if((mode!=Boost && mode!=Combat && mode!=Recenter && mode!=Explore) ||
           n!=(mode==Explore?18:mode==Boost?13:12) || !aligned(c) || !aligned(m) || !aligned(a) || !aligned(v))return 0;
        auto coord=[&](){return static_cast<double>(lua.get_integer(1))/100.;};
        Request r{static_cast<Mode>(mode),{coord(),coord(),coord()},coord(),coord()};
        auto clearance=lua.get_integer(1);
        if(clearance<0 || clearance>(mode==Explore?4:mode==Boost?3:1))return 0;
        r.clear=clearance!=0;
        r.wide=clearance==2 || clearance==4;
        r.tight=mode==Boost && clearance==3;
        r.span=mode==Explore && clearance>=3;
        r.weight=mode==Explore?static_cast<double>(lua.get_integer(1))/1000000.:coord();
        if(mode==Explore){
            r.from=coord();r.rise=coord();r.lens=coord();r.depth=coord();r.height=coord();
            r.drop=coord();
        }else if(mode==Boost){
            r.extension=coord();
            if(r.clear && r.target>r.arm && r.extension<=0)return 0;
        }
        // The script receives the previous frame's result with this request.
        // A rejected exit must not get a second chance to pull the view back.
        if(mode==Explore && std::strncmp(s.report,"exit ",5)==0 &&
           std::strncmp(s.report,"exit adjusted ",14)!=0){
            auto result=reply(s.report);
            s.report[0]=0;
            return result;
        }
        if(auto* err=s.layout.resolve(c,m,a))return reply(err);
        s.work.emplace(Work{FWeakObjectPtr(c),FWeakObjectPtr(m),FWeakObjectPtr(a),FWeakObjectPtr(v),
            r,s.layout.sample(m)});
        if(s.work->owner(s.layout)!=m){s.work.reset();return reply("owner mismatch");}
        auto result=reply(s.report[0]?s.report:"queued");
        s.report[0]=0;
        return result;
    } catch(...) {session.disabled=true;session.work.reset();return 0;}
}
}
extern "C" __declspec(dllexport) int centered_viewport(lua_State* state) {
    __try {return viewport::command(state);}
    __except(GetExceptionCode()==EXCEPTION_ACCESS_VIOLATION ? EXCEPTION_EXECUTE_HANDLER : EXCEPTION_CONTINUE_SEARCH) {
        viewport::session.disabled=true;
        return 0;
    }
}
#endif
