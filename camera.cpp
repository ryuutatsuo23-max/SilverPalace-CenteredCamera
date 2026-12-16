// Camera-only UE4SS 4.0.0 companion. Called synchronously by the game-thread
// timer. No retained object pointers. All camera fields are resolved by name.
#include <cmath>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <string>
#include <string_view>
#include <algorithm>
#include <vector>
#include <utility>
#ifndef CAMERA_TEST
#include <windows.h>
struct lua_State;
namespace RC::LuaMadeSimple {
    // Opaque storage for v4's exported Lua wrapper, constructed and destroyed
    // by the same runtime. Only the methods below are imported.
    class alignas(16) Lua {
        std::byte storage[4096];
    public:
        __declspec(dllimport) Lua(lua_State*);
        __declspec(dllimport) ~Lua();
        __declspec(dllimport) int get_stack_size() const;
        __declspec(dllimport) bool is_integer(int) const;
        __declspec(dllimport) int64_t get_integer(int) const;
        __declspec(dllimport) void set_string(const char*, size_t) const;
    };
}
namespace RC::Unreal {
    class FProperty;
    class UObject { public: __declspec(dllimport) std::wstring GetName() const; };
    class UStruct : public UObject {
    public:
        __declspec(dllimport) FProperty*& GetPropertyLink();
        __declspec(dllimport) int& GetPropertiesSize();
    };
    class UScriptStruct : public UStruct {};
    template<class T> class TObjectPtr { public: T* value; };
    class FField {
    public:
        __declspec(dllimport) std::wstring GetName();
        __declspec(dllimport) std::wstring GetFullName();
    };
    class FProperty : public FField {
    public:
        __declspec(dllimport) int& GetOffset_Internal();
        __declspec(dllimport) int& GetElementSize();
        __declspec(dllimport) int& GetArrayDim();
        __declspec(dllimport) FProperty*& GetPropertyLinkNext();
        __declspec(dllimport) bool Identical(const void*,const void*,unsigned int);
        __declspec(dllimport) void ClearValue(void*) const;
    };
    class FStructProperty : public FProperty {
    public: __declspec(dllimport) TObjectPtr<UScriptStruct>& GetStruct();
    };
    class FBoolProperty : public FProperty {
    public: __declspec(dllimport) bool GetPropertyValueInContainer(const void*,int);
        __declspec(dllimport) void SetPropertyValue(void*,bool);
    };
}
#endif
namespace {
using namespace RC::Unreal;
using Byte = std::byte;
using Name = std::wstring_view;
struct Instance { UScriptStruct* type; Byte* data; };
static_assert(sizeof(Instance)==16);

template<typename T> T read(const void* p) {
    T value;
    std::memcpy(&value,p,sizeof value);
    return value;
}
bool aligned(const void* p) {
    return p && (reinterpret_cast<uintptr_t>(p) % 8 == 0);
}
std::string label(Name name) {
    std::string result;
    for (auto c : name.substr(0,100)) result += c >= 32 && c <= 126 ? char(c) : '?';
    return result;
}
bool kind(FProperty* p, Name prefix) {
    if (!p) return false;
    auto s=p->GetFullName();
    return s.starts_with(prefix) && (s.size()==prefix.size() || s[prefix.size()]==' ' || s[prefix.size()]==':');
}
UScriptStruct* structure(FProperty* p) {
    if (!kind(p,L"StructProperty") || p->GetArrayDim()!=1) return nullptr;
    auto* t=static_cast<FStructProperty*>(p)->GetStruct().value;
    if (!aligned(t) || t->GetPropertiesSize()<=0 || t->GetPropertiesSize()>65536 ||
        t->GetPropertiesSize()>p->GetElementSize()) return nullptr;
    return t;
}
struct Record {
    UScriptStruct* type{};
    Byte* data{};
    explicit operator bool() const {return type && data;}
    FProperty* field(Name name) const {
        if (!*this) return nullptr;
        int left=256;
        for(auto* p=type->GetPropertyLink();p && --left;p=p->GetPropertyLinkNext()){
            if(p->GetName()!=name) continue;
            const int off=p->GetOffset_Internal(), n=p->GetElementSize();
            return off>=0 && n>0 && n<=65536 && off<=type->GetPropertiesSize()-n &&
                   p->GetArrayDim()==1 ? p : nullptr;
        }
        return nullptr;
    }
    Record member(Name name) const {
        auto* p=field(name);
        auto* t=structure(p);
        return t ? Record{t,data+p->GetOffset_Internal()} : Record{};
    }
};
struct Scalar {
    Byte* data{};
    int width{};
    double value() const {
        if(!data) return NAN;
        return width==4 ? double(read<float>(data)) : read<double>(data);
    }
    bool assign(double v) const {
        if(!data || !std::isfinite(v) || !std::isfinite(value())) return false;
        if(std::abs(value()-v)>0.001) {
            if(width==4) { float f=static_cast<float>(v); std::memcpy(data,&f,4); }
            else std::memcpy(data,&v,8);
        }
        return std::abs(value()-v)<0.002;
    }
};
Scalar number(Record r, Name name) {
    auto* p=r.field(name);
    if(!p) return {};
    auto n=p->GetElementSize();
    if((n==4 && kind(p,L"FloatProperty")) || (n==8 && kind(p,L"DoubleProperty")))
        return {r.data+p->GetOffset_Internal(),n};
    return {};
}
// An explicit zoom-enabled flag distinguishes the two live exploration
// profiles from orbit, short scripted views and zero-length placeholders.
bool wheelEnabled(Record zoom) {
    auto* p=zoom.field(L"bZoomEnabled");
    return kind(p,L"BoolProperty") && p->GetElementSize()==1 &&
           static_cast<FBoolProperty*>(p)->GetPropertyValueInContainer(zoom.data,0);
}
// UE bool properties can share a byte. Use the property setter so another
// flag in that byte survives. Only the exact Global speed modifier qualifies.
std::string speedModifier(Record root) {
    auto* p=root.field(L"bEnableSpeedModify");
    if(!kind(p,L"BoolProperty") || p->GetElementSize()!=1 ||
       !root.field(L"SpeedModifyBlendRatio") || !root.member(L"DefaultCamera") ||
       !root.member(L"ZoomCfg")) return "skip unsupported speed modifier";
    auto* flag=static_cast<FBoolProperty*>(p);
    const bool active=flag->GetPropertyValueInContainer(root.data,0);
    if(active) flag->SetPropertyValue(root.data+p->GetOffset_Internal(),false);
    if(flag->GetPropertyValueInContainer(root.data,0)) return "skip speed readback";
    return active ? "speed switched off" : "speed off";
}
// Restore the old profile's in-range split. V4 tried 1.01 and the measured
// view still reversed. Zero is also used on profiles without a custom split.
constexpr double centeredSplit=0.9;
bool centerWheel(Record zoom) {
    auto split=number(zoom,L"ZoomMidValue");
    double v=split.value();
    if(!(v>=0 && v<=1)) return false;
    return split.assign(centeredSplit) && std::abs(split.value()-centeredSplit)<0.0001;
}
struct Camera {
    Scalar length, side;
    explicit Camera(Record r) : length(number(r,L"SpringLength")),side(number(r.member(L"SocketOffset"),L"Y")) {}
    bool sane() const {
        return length.value()>0 && length.value()<=5000 && std::abs(side.value())<500;
    }
    bool set(double distance) const {
        return sane() && length.assign(distance) && side.assign(0);
    }
};
// Remove only the two per-camera distance/offset curve bindings. UE owns
// all map contents. Never zero container bytes or edit shared curve assets.
struct Adjustments {
    int arm=0,side=0,lag=0,missing=0;
    void clearCurves(Record r,Name key,int& count) {
        auto* p=r.field(key);
        if(!kind(p,L"MapProperty")) {++missing;return;}
        void* value=r.data+p->GetOffset_Internal();
        if(p->Identical(value,nullptr,0)) return;
        p->ClearValue(value);
        if(p->Identical(value,nullptr,0)) ++count;
        else ++missing;
    }
    void steady(Record r) {
        if(!r || r.type->GetName()!=L"CameraBasicConfig") {missing+=2;return;}
        clearCurves(r,L"ArmLengthModifyCurves",arm);
        clearCurves(r,L"SocketOffsetModifyCurves",side);
        auto* p=r.field(L"bEnableHorizontalLag");
        if(kind(p,L"BoolProperty") && p->GetElementSize()==1) {
            auto* flag=static_cast<FBoolProperty*>(p);
            if(flag->GetPropertyValueInContainer(r.data,0)) {
                flag->SetPropertyValue(r.data+p->GetOffset_Internal(),false);
                if(!flag->GetPropertyValueInContainer(r.data,0)) ++lag;
            }
        }
    }
    std::string report() const {
        return " armCurves="+std::to_string(arm)+" sideCurves="+std::to_string(side)+
            " lagOff="+std::to_string(lag)+" unavailable="+std::to_string(missing);
    }
};
std::string describe(Record record) {
    if(!record) return "unavailable";
    std::string text=label(record.type->GetName())+"(";
    int left=32;
    for(auto* p=record.type->GetPropertyLink();p && --left;p=p->GetPropertyLinkNext())
        text+=" "+label(p->GetName());
    return text+" )";
}
bool pitchRange(Record camera) {
    Record limits=camera.member(L"PitchLimit");
    if(!limits) return false;
    for(auto pair:{std::pair{L"X",L"Y"},std::pair{L"Min",L"Max"},std::pair{L"MinPitch",L"MaxPitch"}}) {
        auto lo=number(limits,pair.first),hi=number(limits,pair.second);
        if(lo.value()>=-90.0 && lo.value()<=0.0 && hi.value()>=0 && hi.value()<=90.0 &&
           lo.value()<hi.value()) return lo.assign(-89) && hi.assign(89);
    }
    return false;
}
// Only the camera's local horizontal displacement is normalized. Collision,
// tracking, vertical framing and FOV remain under game control.
bool movementName(Name s) {
    return s==L"Sprint" || s==L"SprintCamera" || s==L"SprintCameraConfig" ||
        s==L"SprintCfg" || s==L"DashCamera" || s==L"RunCamera" ||
        s==L"WalkCamera" || s==L"FastRunCamera" || s==L"RunningCamera" ||
        s==L"SprintConfig" || s==L"RunCameraConfig" || s==L"RunningCameraConfig" ||
        s==L"SPSprintCameraStateEntryPointConfigStruct" ||
        s==L"SPRunCameraStateEntryPointConfigStruct" ||
        s==L"SPDashCameraStateEntryPointConfigStruct";
}
int moveCameras(Record r, int target, bool named, int depth=0) {
    if(!r || depth>2) return 0;
    int count=0;
    if(named && Camera(r).set(target)) ++count;
    int limit=60;
    for(auto* p=r.type->GetPropertyLink(); p && --limit; p=p->GetPropertyLinkNext()){
        const auto key=p->GetName();
        if(!movementName(key) && !(named && (key==L"DefaultCamera" || key==L"Camera" || key==L"CameraConfig"))) continue;
        auto sub=r.member(key);
        if(sub) count+=moveCameras(sub,target,true,depth+1);
    }
    return count;
}
std::string apply(FProperty* prop,Byte* data,UScriptStruct* explore,int target) {
    if(target<40 || target>800 || !aligned(prop) || !aligned(data) || !aligned(explore)) return "skip invalid request";
    auto* type=structure(prop);
    if(!type) return "skip unsupported property";
    if(type->GetName()==L"SPCameraEntryPointConfigData") {
        Record wrapper{type,data};
        auto* p=wrapper.field(L"EPConfig_V2");
        if(!p) return "skip asset wrapper";
        data+=p->GetOffset_Internal();
        type=structure(p);
        if(!type || type->GetName()!=L"InstancedStruct" || p->GetElementSize()!=sizeof(Instance)) return "skip asset type";
    }
    if(type->GetName()==L"InstancedStruct") {
        if(type->GetPropertiesSize()!=sizeof(Instance)) return "skip instance size";
        auto instance=read<Instance>(data);
        type=instance.type;
        data=instance.data;
        if(!aligned(type) || !aligned(data)) return "skip empty instance";
    }
    if(type->GetPropertiesSize()<=0 || type->GetPropertiesSize()>65536) return "skip size";
    const auto name=type->GetName();
    Record root{type,data};
    if(type==explore && name==L"SPExploreCameraStateEntryPointConfigStruct") {
        auto zoom=root.member(L"ZoomCfg"), distant=root.member(L"DefaultCamera");
        if(!zoom || !distant || !wheelEnabled(zoom)) return "skip zoom disabled";
        auto closest=zoom.member(L"CloseCamera"), middle=zoom.member(L"MidCamera");
        Camera a(closest),b(middle),c(distant);
        if(!a.sane() || !b.sane() || !c.sane()) return "skip invalid camera lengths="+
            std::to_string(a.length.value())+"/"+std::to_string(b.length.value())+"/"+std::to_string(c.length.value());
        // The game's normalized input can change independently of the wheel
        // target. Supply the same output on both sides of the split.
        if(!a.set(target) || !b.set(target) || !c.set(target)) return "skip readback";
        Adjustments mods;
        for(auto r:{closest,middle,distant}) mods.steady(r);
        int pitch=pitchRange(distant) ? 1 : 0;
        pitchRange(middle);
        pitchRange(closest);
        int movement=moveCameras(root,target,false)+moveCameras(root.member(L"StateModifyCfg"),target,false);
        bool split=centerWheel(zoom);
        return "explore pitch="+std::to_string(pitch)+" movement="+std::to_string(movement)+mods.report()+
            " profile="+label(distant.type->GetName())+
            (split ? " split=1" : " split=0 value="+std::to_string(number(zoom,L"ZoomMidValue").value()));
    }
    if(name==L"SPCameraSpeedModifyEntryPointConfigStruct") {
        auto status=speedModifier(root);
        if(status.starts_with("skip")) return status;
        // V4 disabled the speed flag, but left all three speed presets at
        // stock lengths and shoulder offsets. Align valid fallback shots too.
        auto zoom=root.member(L"ZoomCfg");
        Adjustments mods;
        int shots=0;
        for(auto r:{root.member(L"DefaultCamera"),zoom.member(L"CloseCamera"),zoom.member(L"MidCamera")}) {
            if(r && r.type->GetName()==L"CameraBasicConfig" && Camera(r).set(target)) {
                mods.steady(r);
                ++shots;
            }
        }
        return status+" presets="+std::to_string(shots)+mods.report();
    }
    if(name==L"SPSpecialMoveStateEntryPointConfigStruct" || movementName(name)) {
        int n=moveCameras(root,target,movementName(name));
        return "motion movement="+std::to_string(n)+" "+describe(root);
    }
    return "other";
}
#ifndef CAMERA_TEST
int process(lua_State* state) {
    RC::LuaMadeSimple::Lua lua(state);
    if(lua.get_stack_size()!=4) return 0;
    for(int i=1;i<=4;++i) if(!lua.is_integer(i)) return 0;
    auto* p=reinterpret_cast<FProperty*>(lua.get_integer(1));
    auto* v=reinterpret_cast<Byte*>(lua.get_integer(1));
    auto* t=reinterpret_cast<UScriptStruct*>(lua.get_integer(1));
    auto target=lua.get_integer(1);
    if(target<40 || target>800) return 0;
    auto message=apply(p,v,t,static_cast<int>(target));
    lua.set_string(message.c_str(),message.size());
    return 1;
}
int checked(lua_State* state) noexcept {
    try {return process(state);} catch(...) {return 0;}
}
#endif
}
#ifndef CAMERA_TEST
extern "C" __declspec(dllexport) int centered_camera(lua_State* state) {
    __try {return checked(state);}
    __except(GetExceptionCode()==EXCEPTION_ACCESS_VIOLATION ? EXCEPTION_EXECUTE_HANDLER : EXCEPTION_CONTINUE_SEARCH) {return 0;}
}
#endif
