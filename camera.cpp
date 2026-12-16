// Camera-only UE4SS 4.0.0 companion. Called synchronously by the game-thread
// timer. Camera fields are resolved by name. Detached map copies are
// usable only while the matching weak references still resolve.
#include <cmath>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <string>
#include <string_view>
#include <algorithm>
#include <vector>
#include <utility>
#if defined(CAMERA_TEST) && defined(CAMERA_FLIGHT) && defined(_WIN32)
#define NOMINMAX
#include <windows.h>
#endif
#ifndef CAMERA_TEST
#define NOMINMAX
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
#ifdef CAMERA_VIEWPORT
    class UClass;
    class UObjectBase {
    public:
        __declspec(dllimport) UClass*& GetClassPrivate();
    };
    class UObject : public UObjectBase {
    public:
        __declspec(dllimport) FProperty* GetPropertyByNameInChain(const wchar_t*);
#else
    class UObject {
    public:
#endif
        __declspec(dllimport) std::wstring GetName() const;
#ifdef CAMERA_FLIGHT
        __declspec(dllimport) std::wstring GetPathName(UObject*) const;
#endif
    };
    class UStruct : public UObject {
    public:
        __declspec(dllimport) FProperty*& GetPropertyLink();
        __declspec(dllimport) int& GetPropertiesSize();
    };
    class UScriptStruct : public UStruct {};
#ifdef CAMERA_VIEWPORT
    class UClass : public UStruct {};
#endif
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
#ifdef CAMERA_FLIGHT
        __declspec(dllimport) void InitializeValue(void*) const;
        __declspec(dllimport) void CopyCompleteValue(void*,const void*) const;
        __declspec(dllimport) void DestroyValue(void*) const;
#endif
    };
    class FStructProperty : public FProperty {
    public: __declspec(dllimport) TObjectPtr<UScriptStruct>& GetStruct();
    };
#ifdef CAMERA_CURVE_TYPES
#ifdef CAMERA_FLIGHT
    struct FScriptMapLayout {
        int valueOffset,hashNext,hashIndex,size,sparseSize,alignment;
    };
    class FArrayProperty : public FProperty {
    public:
        __declspec(dllimport) FProperty*& GetInner();
    };
    class UEnum : public UObject {};
    class FObjectPropertyBase : public FProperty {
    public: __declspec(dllimport) UObject* GetObjectPropertyValue(const void*) const;
    };
    struct FWeakObjectPtr {
        alignas(8) std::byte opaque[32]{};
        __declspec(dllimport) explicit FWeakObjectPtr(const UObject*);
        __declspec(dllimport) UObject* Get() const;
    };
    class FEnumProperty : public FProperty {
    public: __declspec(dllimport) TObjectPtr<UEnum>& GetEnum();
    };
    class FByteProperty : public FProperty {
    public: __declspec(dllimport) TObjectPtr<UEnum>& GetEnum();
    };
#endif
    class FMapProperty : public FProperty {
    public:
#ifdef CAMERA_FLIGHT
        __declspec(dllimport) FScriptMapLayout& GetMapLayout();
#endif
        __declspec(dllimport) FProperty*& GetKeyProp();
        __declspec(dllimport) FProperty*& GetValueProp();
    };
#endif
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
    bool set(double distance,double lateral) const {
        return sane() && length.assign(distance) && side.assign(lateral);
    }
};
// Remove only the two per-camera distance/offset curve bindings. UE owns
// all map contents. Never zero container bytes or edit shared curve assets.
#ifdef CAMERA_FLIGHT
// Lua resolves the enum and named flight keys for this client. No numeric
// movement IDs and no pointers into live map entries survive this call.
struct AirSettings {
    uint64_t bits[2]{};
    int distance{},side{};
    int motion=-1,angles=-1,absolute=-1,additive=-1;
    uint64_t socketModes{};
    int sprintStart=-1,sprintLoop=-1;
    bool contains(unsigned k) const {return k<128 && (bits[k/64]&(uint64_t{1}<<(k%64)))!=0;}
};
// Only accept the compact Win64 inline allocation used by this preview.
// Sparse, externally allocated and unfamiliar maps stay untouched.
struct InlineMap {
    Byte* entries;
    int count,capacity;
    uint32_t occupied[4];
    void* extra;
    int bits,bitCapacity,freeHead,freeCount;
};
static_assert(sizeof(InlineMap)==56);
bool compactMap(const InlineMap& m) {
    if(!aligned(m.entries) || m.count<1 || m.count>128 || m.count>m.capacity ||
       m.capacity>4096 || m.extra || m.bits!=m.count || m.bitCapacity!=128 || m.freeCount!=0 ||
       m.freeHead!=-1) return false;
    for(int i=0;i<m.count;++i)
        if(!(m.occupied[i/32]&(uint32_t{1}<<(i%32))))return false;
    return true;
}
bool mapSizeOK(FScriptMapLayout layout,int keyBytes,int valueBytes) {
    return keyBytes>0 && keyBytes<=8 && valueBytes>0 && valueBytes<=65536 &&
        layout.valueOffset>=keyBytes && layout.valueOffset<=16 &&
        layout.hashNext>=layout.valueOffset+valueBytes && layout.hashNext<=layout.valueOffset+valueBytes+16 &&
        layout.hashIndex==layout.hashNext+4 && layout.size>=layout.hashIndex+4 && layout.size<=layout.hashIndex+20 &&
        (layout.sparseSize==layout.size || layout.alignment==layout.size) && layout.size%4==0;
}
// Off research. Keep weak observations only. Never pin, restore or dereference
// a curve through an old map entry. Unknown or sparse maps are counted as gaps.
struct CurveWatch {
    std::vector<FWeakObjectPtr> observed;
    // A weak reference can expire after we clear the last binding. Test
    // whether the game later presents a fresh object at the same asset
    // path for this field and key. Do not retain, load or rebind assets.
    struct Trace { std::wstring path,field; float key; size_t index; bool renewed; };
    std::vector<Trace> traces;
    int skipped=0,bindings=0;
    // A single curve can serve several camera maps. A live object is
    // insufficient if a destination has disappeared or been repopulated.
    // Track numeric identities only. Revisit through a current reflected
    // property, never by dereferencing an address from a previous scan.
    struct Link {
        uintptr_t destination,property;
        float key;
        size_t index;
        bool visited,conflict;
        unsigned origin,seen;
    };
    std::vector<Link> links;
    // Keep an inventory by collection without retaining any UE owner. A
    // missing destination and a collected curve are different obstacles.
    unsigned collection=0;
    void beginScan(){
        collection=0;
        for(auto& link:links){link.visited=false;link.seen=0;}
    }
    void touch(Link& link)const{
        link.visited=true;
        link.seen|=collection;
    }
    void visit(FProperty* field,const void* source){
        const auto address=reinterpret_cast<uintptr_t>(source);
        const auto property=reinterpret_cast<uintptr_t>(field);
        for(auto& link:links)if(link.destination==address && link.property==property)touch(link);
    }
    void note(FProperty* field,const void* source,float key,size_t index){
        const auto address=reinterpret_cast<uintptr_t>(source);
        const auto property=reinterpret_cast<uintptr_t>(field);
        for(auto& link:links){
            if(link.destination!=address || link.property!=property || link.key!=key)continue;
            touch(link);
            if(index!=link.index)link.conflict=true;
            return;
        }
        if(links.size()>=128){++skipped;return;}
        links.push_back({address,property,key,index,true,false,collection,collection});
    }
    std::string audit()const{
        size_t present=0,resolved=0,conflict=0,absent=0,lost=0,reused=0,unknown=0;
        size_t visible[3]{},total[3]{};
        for(auto& link:links){
            if(link.conflict)++conflict;
            const bool live=observed[link.index].Get()!=nullptr;
            if(!link.origin)++unknown;
            for(unsigned i=0;i<3;++i){
                if(link.origin==(1u<<i))++total[i];
                if((link.seen&link.origin)==(1u<<i))++visible[i];
            }
            if(!link.visited){
                if(!live)++absent;
                continue;
            }
            ++present;
            if(!live)++lost;
            if(link.seen!=link.origin)++reused;
            if(!link.conflict && live && link.seen==link.origin && link.origin)++resolved;
        }
        auto counts=[&](unsigned i){return std::to_string(visible[i])+"/"+std::to_string(total[i]);};
        return "curve links="+std::to_string(links.size())+" present="+std::to_string(present)+
            " resolved="+std::to_string(resolved)+" conflicts="+std::to_string(conflict)+
            " unverified="+std::to_string(skipped)+" asset="+counts(0)+" player="+counts(1)+
            " system="+counts(2)+" absent="+std::to_string(links.size()-present)+
            " expiredAbsent="+std::to_string(absent)+" expiredHere="+std::to_string(lost)+
            " scopeChanged="+std::to_string(reused)+" unscoped="+std::to_string(unknown);
    }
    void remember(FProperty* p,float key,size_t index){
        auto* current=observed[index].Get();
        if(!current){++skipped;return;}
        const auto field=p->GetName();
        for(const auto& old:traces)
            if(old.index==index && old.field==field && old.key==key)return;
        if(traces.size()>=64){++skipped;return;}
        auto path=current->GetPathName(nullptr);
        if(path.size()>512 || path.find(L':')!=std::wstring::npos ||
           (!path.starts_with(L"/Game/") && !path.starts_with(L"/Engine/")))path.clear();
        if(!path.empty()){
            for(auto& old:traces){
                if(old.path==path && old.field==field && old.key==key && !observed[old.index].Get())
                    old.renewed=true;
            }
        }
        traces.push_back({std::move(path),field,key,index,false});
    }
    void inspect(FProperty* p,const void* source) {
        if(p->GetElementSize()!=80 || !kind(p,L"MapProperty")) {++skipped;return;}
        auto* map=static_cast<FMapProperty*>(p);
        auto* k=map->GetKeyProp();
        auto* v=map->GetValueProp();
        if(!kind(k,L"FloatProperty") || k->GetElementSize()!=4 || !kind(v,L"ObjectProperty") ||
           v->GetElementSize()!=sizeof(void*)) {++skipped;return;}
        const auto m=read<InlineMap>(source);
        const auto layout=map->GetMapLayout();
        if(!compactMap(m) || !mapSizeOK(layout,4,8) || layout.valueOffset!=8 || layout.size%8!=0) {
            ++skipped;return;
        }
        for(int i=0;i<m.count;++i){
            const auto key=read<float>(m.entries+i*layout.size);
            if(!std::isfinite(key)) {++skipped;continue;}
            auto* slot=m.entries+i*layout.size+layout.valueOffset;
            auto* curve=static_cast<FObjectPropertyBase*>(v)->GetObjectPropertyValue(slot);
            if(!aligned(curve)) {++skipped;continue;}
            ++bindings;
            size_t index=0;
            while(index<observed.size() && observed[index].Get()!=curve)++index;
            if(index==observed.size()){
                if(index>=16){++skipped;return;}
                observed.emplace_back(curve);
            }
            note(p,source,key,index);
            remember(p,key,index);
        }
    }
    std::string report() const {
        const auto expired=std::count_if(observed.begin(),observed.end(),[](const auto& w){return !w.Get();});
        const auto named=std::count_if(traces.begin(),traces.end(),[](const auto& t){return !t.path.empty();});
        const auto renewed=std::count_if(traces.begin(),traces.end(),[](const auto& t){return t.renewed;});
        return " curvesWatched="+std::to_string(observed.size())+" expired="+std::to_string(expired)+
               " unverified="+std::to_string(skipped)+" bindingsSeen="+std::to_string(bindings)+
               " namedLinks="+std::to_string(named)+" renewedLinks="+std::to_string(renewed);
    }
};
CurveWatch curveWatch;

// A live reset is all-or-nothing. The long-lived journal holds field IDs,
// values, and independent UE map copies. The copies are NOT GC roots.
// Only use them after every original binding passes its weak-object check.
// The actual destinations exist only during one local, game-thread call.
// Match the group keys as well as the shot addresses on each return.
bool flightMembers(Record root,const AirSettings& air,std::vector<Record>& shots,std::vector<unsigned>& keys);
struct FootUndo {
    struct Field {
        Scalar scalar{};
        Record parent{};
        FProperty* property{};
        const char* prefix="";
        int pitch=0,modeBytes=0;
        Byte* address()const{return scalar.data?scalar.data:parent.data+property->GetOffset_Internal();}
        double get()const{
            if(modeBytes==4)return read<uint32_t>(address());
            if(modeBytes==2)return read<uint16_t>(address());
            if(modeBytes==1)return read<uint8_t>(address());
            return scalar.data?scalar.value():
                double(static_cast<FBoolProperty*>(property)->GetPropertyValueInContainer(parent.data,0));
        }
        bool set(double n)const{
            if(modeBytes){
                if(!(n>=0 && n<=255))return false;
                const auto mode=static_cast<uint32_t>(n);
                std::memcpy(address(),&mode,static_cast<size_t>(modeBytes));
                return get()==n;
            }
            if(scalar.data)return scalar.assign(n) && scalar.value()==n;
            static_cast<FBoolProperty*>(property)->SetPropertyValue(address(),n!=0);
            return get()==n;
        }
    };
    struct Layout {
        std::vector<Field> fields;
        std::vector<Field> maps;
        std::vector<unsigned> keys;
        explicit Layout(Record root,const AirSettings& air={}){
            if(root.type->GetName()!=L"SPSpecialMoveStateEntryPointConfigStruct"){
                add(root);return;
            }
            std::vector<Record> nested;
            auto* p=root.field(L"bCalculatedOverTime");
            if(!kind(p,L"BoolProperty") || p->GetElementSize()!=1 || !flightMembers(root,air,nested,keys))return;
            fields.push_back({{},root,p});
            for(auto state:nested)add(state);
        }
        void add(Record root){
            const char* path="";
            auto numberField=[&](Record r,Name name,int direction=0){
                auto n=number(r,name);
                if(n.data)fields.push_back({n,r,r.field(name),path,direction});
            };
            auto boolean=[&](Record r,Name name){
                auto* p=r.field(name);
                if(kind(p,L"BoolProperty") && p->GetElementSize()==1)fields.push_back({{},r,p,path});
            };
            auto zoom=root.member(L"ZoomCfg");
            path="ZoomCfg.";
            numberField(zoom,L"ZoomMidValue");
            boolean(zoom,L"bZoomEnabled");
            path="";
            boolean(root,L"bEnableSpeedModify");
            static constexpr const char* names[][3]={
                {"DefaultCamera.","DefaultCamera.SocketOffset.","DefaultCamera.PitchLimit."},
                {"CloseCamera.","CloseCamera.SocketOffset.","CloseCamera.PitchLimit."},
                {"MidCamera.","MidCamera.SocketOffset.","MidCamera.PitchLimit."}};
            int index=0;
            for(auto shot:{root.member(L"DefaultCamera"),zoom.member(L"CloseCamera"),zoom.member(L"MidCamera")}){
                const auto& paths=names[index++];
                path=paths[0];
                numberField(shot,L"SpringLength");
                auto* mode=shot.field(L"SocketControlMode");
                if(kind(mode,L"EnumProperty") || kind(mode,L"ByteProperty")){
                    const auto width=mode->GetElementSize();
                    if(width==1 || width==2 || width==4)fields.push_back({{},shot,mode,path,0,width});
                }
                path=paths[1];
                auto socket=shot.member(L"SocketOffset");
                for(auto axis:{L"X",L"Y",L"Z"})numberField(socket,axis);
                path=paths[2];
                auto pitch=shot.member(L"PitchLimit");
                for(auto axis:{L"X",L"Min",L"MinPitch"})numberField(pitch,axis,-1);
                for(auto axis:{L"Y",L"Max",L"MaxPitch"})numberField(pitch,axis,1);
                path=paths[0];
                boolean(shot,L"bEnableHorizontalLag");
                for(auto name:{L"ArmLengthModifyCurves",L"SocketOffsetModifyCurves"}){
                    auto* p=shot.field(name);
                    if(kind(p,L"MapProperty") && p->GetElementSize()==80)maps.push_back({{},shot,p});
                }
            }
        }
    };
    struct Value {uintptr_t address,property; int width; double original,last;};
    struct Saved {
        uintptr_t address,type;
        unsigned scope;
        std::vector<Value> values;
        size_t owner{};
        bool seen{};
        AirSettings air{};
        std::vector<unsigned> keys{};
    };
    struct Present {Record root; unsigned scope;};
    struct MapCopy {
        uintptr_t address{},property{};
        unsigned scope{};
        int count{};
        uintptr_t root{};
        alignas(8) Byte storage[80]{};
    };
    std::vector<Saved> saved;
    // UE map buffers never move while initialized. Free individual slots
    // only after a complete transaction for their current owner.
    static constexpr size_t capacity=96;
    MapCopy copies[capacity]{};
    uintptr_t pendingRoot{};
    std::vector<FWeakObjectPtr> owners;
    size_t active[5]{};
    bool bind(UObject* asset,UObject* proxy,UObject* system,bool scan){
        if(!aligned(asset) || !aligned(proxy) || !aligned(system) ||
           asset==proxy || proxy==system || asset==system)return false;
        unsigned scope=1;
        for(auto* obj:{asset,proxy,system}){
            size_t i=0;
            while(i<owners.size() && owners[i].Get()!=obj)++i;
            if(i==owners.size()){
                if(i>=128){reject("owner limit");return false;}
                owners.emplace_back(obj);
            }
            if(owners[i].Get()!=obj)return false;
            active[scope]=i+1;scope*=2;
        }
        if(scan){
            for(auto& row:saved)row.seen=false;
            pendingRoot=0;
            tracking=true;
        }
        return true;
    }
    size_t used=0;
    bool tracking=false;
    const char* reason=nullptr;
    static uintptr_t id(const void* ptr){return reinterpret_cast<uintptr_t>(ptr);}
    void reject(const char* why){if(!reason)reason=why;}
    // The game can finish configuring a character after our first scan.
    // Keep an updated baseline for fields the mod has not touched and for
    // the wider pitch limits seen in the unmodified Global camera.
    std::string changes;
    unsigned noted=0;
    bool reconcile(Saved& old,const Layout& now,Record root){
        if(now.keys!=old.keys || now.fields.size()!=old.values.size())return false;
        for(size_t i=0;i<now.fields.size();++i){
            const auto& a=old.values[i];
            const auto& b=now.fields[i];
            if(id(b.address())!=a.address || id(b.property)!=a.property || b.scalar.width!=a.width)return false;
        }
        bool safe=true;
        for(size_t i=0;i<now.fields.size();++i){
            auto& a=old.values[i];
            const auto& b=now.fields[i];
            const double n=b.get();
            if(n==a.last)continue;
            const bool wider=(b.pitch==-1 && a.last==-89 && n>=-90 && n<=-89) ||
                             (b.pitch==1 && a.last==89 && n>=89 && n<=90);
            const bool accept=std::isfinite(n) && (wider || n==a.original || a.original==a.last);
            const auto source=old.scope==1?"asset":old.scope==2?"player":"system";
            const auto where=root.type->GetName()==L"SPCameraSpeedModifyEntryPointConfigStruct"?"speed":"explore";
            if(noted<6 || !accept){
                const auto msg=" "+std::string(source)+"."+where+"."+b.prefix+label(b.property->GetName())+
                    "("+std::to_string(a.last)+"->"+std::to_string(n)+","+
                    (accept?"game":"conflict")+")";
                if(!accept && changes.size()>540)changes.clear();
                changes+=msg;++noted;
            }
            if(!accept){safe=false;break;}
            a.original=n;a.last=n;
        }
        return safe;
    }
    void before(Record root,const AirSettings& air={}){
        if(!tracking || reason)return;
        if(!curveWatch.collection){reject("unknown collection");return;}
        pendingRoot=id(root.data);
        Layout now(root,air);
        for(auto& row:saved)if(row.address==id(root.data)){
            row.seen=true;
            if(row.type!=id(root.type) || row.scope!=curveWatch.collection || row.owner!=active[row.scope])reject("profile owner changed");
            else if(!reconcile(row,now,root))reject("profile changed");
            return;
        }
        if(saved.size()>=128 || now.fields.empty()){reject("unexpected profiles");return;}
        Saved row{id(root.data),id(root.type),curveWatch.collection,{}};
        row.owner=active[row.scope];row.seen=true;row.air=air;row.keys=now.keys;
        for(auto& field:now.fields){
            double n=field.get();
            if(!std::isfinite(n)){reject("invalid preset");return;}
            row.values.push_back({id(field.address()),id(field.property),field.scalar.width,n,n});
        }
        saved.push_back(std::move(row));
    }
    void after(Record root){
        if(!tracking || reason)return;
        for(auto& row:saved)if(row.address==id(root.data)){
            Layout now(root,row.air);
            if(now.fields.size()!=row.values.size()){reject("layout changed");return;}
            for(size_t i=0;i<row.values.size();++i)row.values[i].last=now.fields[i].get();
            return;
        }
        reject("untracked profile");
    }
    bool bindingsOK(const MapCopy& copy,bool returning=false)const{
        int count=0;
        for(const auto& link:curveWatch.links){
            if(link.destination!=copy.address || link.property!=copy.property)continue;
            if(link.conflict || link.origin!=copy.scope || (!returning && (link.seen!=copy.scope || !link.visited)) ||
               !curveWatch.observed[link.index].Get())return false;
            ++count;
        }
        return count==copy.count && count>0;
    }
    void stash(FProperty* p,void* source){
        if(!tracking || reason)return;
        if(!pendingRoot || used>=capacity || curveWatch.skipped || p->GetElementSize()!=80 || !aligned(source)){
            reject("unsupported curve map");return;
        }
        size_t slot=capacity;
        for(size_t i=0;i<capacity;++i){
            if(copies[i].address==id(source)){reject("curve replaced");return;}
            if(!copies[i].address && slot==capacity)slot=i;
        }
        if(slot==capacity){reject("backup limit");return;}
        auto& copy=copies[slot];
        copy.root=pendingRoot;
        copy.address=id(source);copy.property=id(p);copy.scope=curveWatch.collection;
        copy.count=read<InlineMap>(source).count;
        if(!bindingsOK(copy)){reject("unverified binding");return;}
        p->InitializeValue(copy.storage);
        p->CopyCompleteValue(copy.storage,source);
        if(!p->Identical(source,copy.storage,0)){
            p->DestroyValue(copy.storage);reject("backup failed");return;
        }
        ++used;
    }
    std::string audit()const{
        return " records="+std::to_string(saved.size())+" current="+std::to_string(std::count_if(saved.begin(),saved.end(),[](auto& row){return row.seen;}))+
            " backups="+std::to_string(used)+
            " restore="+(reason?reason:"candidate")+(changes.empty()?"":" drift="+changes);
    }
    std::string restore(const std::vector<Present>& current,size_t expected=8,bool returning=false){
        if(reason)return std::string("restart ")+reason;
        if(!tracking || curveWatch.skipped || (!returning &&
           static_cast<size_t>(std::count_if(saved.begin(),saved.end(),[](auto& row){return row.seen;}))!=expected))return "restart incomplete capture";
        struct Edit {Field field;Value change;};
        std::vector<Edit> edits;
        Field destination[capacity]{};
        std::vector<size_t> slots;
        std::vector<uintptr_t> selected;
        for(auto& old:saved){
            Record root{};
            for(auto& item:current)if(id(item.root.data)==old.address){
                if(root || id(item.root.type)!=old.type || item.scope!=old.scope)return "restart owner changed";
                root=item.root;
            }
            if(!root){
                if(!returning && old.seen)return "restart missing profile";
                continue;
            }
            if(old.owner!=active[old.scope] || (!returning && !old.seen))return "restart owner changed";
            selected.push_back(old.address);
            Layout now(root,old.air);
            if(!reconcile(old,now,root))return "restart preset changed";
            for(size_t i=0;i<old.values.size();++i){
                const auto& v=old.values[i];
                if(v.original!=v.last)edits.push_back({now.fields[i],v});
            }
            for(const auto& field:now.maps){
                if(!field.property->Identical(field.address(),nullptr,0))return "restart curve replaced";
                for(size_t i=0;i<capacity;++i){
                    const auto& copy=copies[i];
                    if(id(field.address())!=copy.address)continue;
                    if(destination[i].property || id(field.property)!=copy.property || copy.scope!=old.scope ||
                       copy.root!=old.address || !bindingsOK(copy,returning))return "restart expired or changed curve";
                    destination[i]=field;
                    slots.push_back(i);
                }
            }
        }
        if(selected.empty())return "unchanged";
        const auto included=[&](uintptr_t root){return std::find(selected.begin(),selected.end(),root)!=selected.end();};
        for(size_t i=0;i<capacity;++i)
            if(included(copies[i].root) && !destination[i].property)return "restart missing curve map";
        if(selected.size()==saved.size() && slots.size()!=used)return "restart unmatched bindings";
        // Preflight is complete. If any verification fails, put every
        // edited field and empty map back in its pre-toggle state.
        size_t mapsWritten=0,fieldsWritten=0;
        auto rollback=[&]{
            bool ok=true;
            while(fieldsWritten){
                auto& edit=edits[--fieldsWritten];
                if(!edit.field.set(edit.change.last))ok=false;
            }
            while(mapsWritten){
                auto& dest=destination[slots[--mapsWritten]];
                dest.property->ClearValue(dest.address());
                if(!dest.property->Identical(dest.address(),nullptr,0))ok=false;
            }
            reject(ok?"restore rolled back":"rollback failed");
            return std::string("restart ")+reason;
        };
        for(auto i:slots){
            auto& dest=destination[i];
            ++mapsWritten;
            dest.property->CopyCompleteValue(dest.address(),copies[i].storage);
            if(!dest.property->Identical(dest.address(),copies[i].storage,0))return rollback();
        }
        for(auto& edit:edits){
            ++fieldsWritten;
            if(!edit.field.set(edit.change.original))return rollback();
        }
        for(auto i:slots){
            auto& copy=copies[i];
            destination[i].property->DestroyValue(copy.storage);
            std::erase_if(curveWatch.links,[&](const auto& link){
                return link.destination==copy.address && link.property==copy.property;
            });
            copy=MapCopy{};--used;
        }
        std::erase_if(saved,[&](const Saved& row){return included(row.address);});
        noted=0;changes.clear();pendingRoot=0;
        if(saved.empty()){
            tracking=false;curveWatch=CurveWatch{};
            owners.clear();for(auto& n:active)n=0;
        }
        return "restored fields="+std::to_string(fieldsWritten)+" maps="+std::to_string(mapsWritten)+
            (saved.empty()?"":" deferred="+std::to_string(saved.size()));
    }
} footUndo;
#endif
struct Adjustments {
    int arm=0,side=0,lag=0,missing=0;
#ifdef CAMERA_CURVE_TYPES
    // Report the reflected schema before curve removal.
    std::string schemas;
    static std::string typeLabel(FProperty* p) {
        if(!aligned(p))return "unknown";
        if(auto* t=structure(p))return "struct."+label(t->GetName());
        const auto text=p->GetFullName();
        return label(text.substr(0,text.find_first_of(L" :")));
    }
    void describeCurve(FProperty* p,Name key) {
        auto* map=static_cast<FMapProperty*>(p);
        auto description=" "+label(key)+"="+typeLabel(map->GetKeyProp())+"->"+typeLabel(map->GetValueProp());
        if(schemas.find(description)==std::string::npos)schemas+=description;
    }
#endif
    void clearCurves(Record r,Name key,int& count) {
        auto* p=r.field(key);
        if(!kind(p,L"MapProperty")) {++missing;return;}
        void* value=r.data+p->GetOffset_Internal();
#ifdef CAMERA_FLIGHT
        curveWatch.visit(p,value);
#endif
        if(p->Identical(value,nullptr,0)) return;
#ifdef CAMERA_CURVE_TYPES
        describeCurve(p,key);
#ifdef CAMERA_FLIGHT
        curveWatch.inspect(p,value);
        footUndo.stash(p,value);
#endif
#endif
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
        std::string result=" armCurves="+std::to_string(arm)+" sideCurves="+std::to_string(side)+
            " lagOff="+std::to_string(lag)+" unavailable="+std::to_string(missing);
#ifdef CAMERA_CURVE_TYPES
        result+=schemas;
#endif
        return result;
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
#ifdef CAMERA_FLIGHT
// Reflected TArray headers only. A 16-byte property does not identify a
// camera. Validate the inner property, reflected stride and count separately.
struct ListHeader { Byte* data{}; int count{},capacity{}; };
static_assert(sizeof(ListHeader)==16);
struct ListView {
    ListHeader list{};
    FProperty* inner{};
    UScriptStruct* type{};
    int stride{};
    explicit operator bool() const { return inner && list.count>0; }
    Record row(int i) const {
        if(!type || i<0 || i>=list.count)return {};
        return {type,list.data+i*stride};
    }
};
ListView listOf(Record r,Name field,int maxCount) {
    auto* p=r.field(field);
    if(!kind(p,L"ArrayProperty") || p->GetElementSize()!=sizeof(ListHeader))return {};
    auto* inner=static_cast<FArrayProperty*>(p)->GetInner();
    if(!aligned(inner) || inner->GetArrayDim()!=1)return {};
    const int stride=inner->GetElementSize();
    if(stride<1 || stride>65536)return {};
    const auto list=read<ListHeader>(r.data+p->GetOffset_Internal());
    if(!aligned(list.data) || list.count<=0 || list.count>maxCount ||
       list.count>list.capacity || list.capacity>4096)return {};
    auto* t=structure(inner);
    if(t && (t->GetPropertiesSize()!=stride || stride%4!=0))return {};
    return {list,inner,t,stride};
}
bool enumByte(FProperty* p,Name expected) {
    if(!p || p->GetElementSize()!=1 || p->GetArrayDim()!=1)return false;
    UEnum* e=nullptr;
    if(kind(p,L"EnumProperty"))e=static_cast<FEnumProperty*>(p)->GetEnum().value;
    if(kind(p,L"ByteProperty"))e=static_cast<FByteProperty*>(p)->GetEnum().value;
    return aligned(e) && e->GetName()==expected;
}
bool movementEnum(FProperty* key) {return enumByte(key,L"ECameraSpecialMovementTypes");}
// SocketControlMode may be a wider enum than the byte-sized movement
// keys. Do not truncate a wide or unknown mode into a valid byte value.
bool steadyFlight(Record shot,const AirSettings& air,std::string* diagnostic=nullptr){
    auto* p=shot.field(L"SocketControlMode");
    if(!p || air.motion<0 || air.angles<0 || air.motion==air.angles ||
       air.angles>255 || air.motion>255)return false;
    const int width=p->GetElementSize();
    if(width!=1 && width!=2 && width!=4)return false;
    UEnum* e=nullptr;
    if(kind(p,L"EnumProperty"))e=static_cast<FEnumProperty*>(p)->GetEnum().value;
    else if(width==1 && kind(p,L"ByteProperty"))e=static_cast<FByteProperty*>(p)->GetEnum().value;
    if(!aligned(e))return false;
    const auto name=e->GetName();
    auto* at=shot.data+p->GetOffset_Internal();
    const auto current=[&]()->uint32_t{
        if(width==1)return read<uint8_t>(at);
        if(width==2)return read<uint16_t>(at);
        return read<uint32_t>(at);
    };
    const auto mode=current();
    if(diagnostic){
        *diagnostic+=" socketMode="+label(name)+"/"+std::to_string(width)+"/"+std::to_string(mode);
    }
    if(name!=L"ESocketOffsetControlMode" || mode>255)return false;
    const auto selected=static_cast<uint32_t>(air.angles);
    if(mode==selected)return true;
    if(mode!=static_cast<uint32_t>(air.motion) &&
       (mode>=64 || !(air.socketModes&(uint64_t{1}<<mode))))return false;
    // Win64 stores these unsigned, non-negative enum values little endian.
    std::memcpy(at,&selected,static_cast<size_t>(width));
    return current()==selected;
}
int overrideMode(Record state){
    // Use enum identity rather than relying on a particular member name.
    int n=48;
    for(auto* p=state.type->GetPropertyLink();p && --n;p=p->GetPropertyLinkNext()){
        if(!enumByte(p,L"ESPCameraStateOverrideConfigMode") || state.field(p->GetName())!=p)continue;
        return read<uint8_t>(state.data+p->GetOffset_Internal());
    }
    return -1;
}
bool enabledOverride(Record r,Name field){
    auto* p=r.field(field);
    return kind(p,L"BoolProperty") && p->GetElementSize()==1 &&
        static_cast<FBoolProperty*>(p)->GetPropertyValueInContainer(r.data,0);
}
int flightOverride(Record bone,int mode,const AirSettings& air,std::string& detail){
    if(!bone || bone.type->GetName()!=L"SPCameraBoneOverrideConfig")return 0;
    const bool lengthOn=enabledOverride(bone,L"bSpringArmLengthOverride");
    const bool offsetOn=enabledOverride(bone,L"bSocketOffsetOverride");
    const bool known=mode>=0 && air.absolute!=air.additive && (mode==air.absolute || mode==air.additive);
    const bool additive=known && mode==air.additive;
    auto length=number(bone,L"SpringArmLength"),y=number(bone.member(L"SocketOffset"),L"Y");
    int changed=0;
    // In additive states the base profile already supplies the requested
    // distance and side. Do not double them. Leave unused overrides alone.
    if(lengthOn && known && std::abs(length.value())<=2000 &&
       length.assign(additive?0:air.distance))++changed;
    if(offsetOn && (known || !air.side) && std::abs(y.value())<500 &&
       y.assign(additive?0:air.side))++changed;
    if(detail.size()<750){
        detail+=" mode="+std::string(known?(additive?"add":"absolute"):"unknown")+
            " length="+std::to_string(lengthOn)+" offset="+std::to_string(offsetOn)+
            " fields="+std::to_string(changed);
    }
    return changed>0?1:0;
}
bool flightOnly(Record row,const AirSettings& air,bool sprintOnly=false) {
    const auto accepted=[&](uint8_t key){
        return air.contains(key) && (!sprintOnly || key==air.sprintStart || key==air.sprintLoop);
    };
    auto* p=row.field(L"TypeGroup");
    if(movementEnum(p))return accepted(read<uint8_t>(row.data+p->GetOffset_Internal()));
    const auto types=listOf(row,L"TypeGroup",32);
    if(!types || types.list.count==0 || !movementEnum(types.inner))return false;
    for(int i=0;i<types.list.count;++i)
        if(!accepted(read<uint8_t>(types.list.data+i)))return false;
    return true;
}
// The wheel-disabled mount preset matched a single record on each side
// of the player/asset pair. Keep the unmodified axes and split as checks
// on every pass and recognize only our previous distance and Y values.
std::string airPreset(Record root,Record zoom,Record close,Record mid,Record farShot,const AirSettings& air) {
    if(air.distance<200 || air.distance>800 || air.side<0 || air.side>std::min(70,air.distance/4))return {};
    auto* enabled=zoom.field(L"bZoomEnabled");
    if(!kind(enabled,L"BoolProperty") || enabled->GetElementSize()!=1 ||
       wheelEnabled(zoom) || !(std::abs(number(zoom,L"ZoomMidValue").value()-0.3)<0.001))return {};
    Record records[]={close,mid,farShot};
    const int base[]={280,280,260};
    struct Last {uintptr_t id;int arm,y;};
    static Last written[12]{};
    const auto id=reinterpret_cast<uintptr_t>(farShot.data);
    if(!id)return {};
    Last* prior=nullptr;
    Last* freeSlot=nullptr;
    for(auto& edit:written) {
        if(edit.id==id)prior=&edit;
        if(!edit.id)freeSlot=&edit;
    }
    bool stock=true,ours=prior!=nullptr;
    for(int i=0;i<3;i++){
        auto r=records[i];
        if(!r || r.type->GetName()!=L"CameraBasicConfig")return {};
        const auto v=r.member(L"SocketOffset");
        if(number(v,L"X").value()!=0 || number(v,L"Z").value()!=(i==2?45:30))return {};
        Camera camera(r);
        stock=stock && camera.length.value()==base[i] && camera.side.value()==100;
        ours=ours && camera.length.value()==prior->arm && camera.side.value()==prior->y;
    }
    if(!stock && !ours)return "flight skip preset changed";
    if(!prior)prior=freeSlot;
    if(!prior)return "flight skip preset limit";
    footUndo.before(root);
    for(auto shot:records)if(!Camera(shot).set(air.distance,air.side))return "flight skip preset readback";
    *prior={id,air.distance,air.side};
    int steady=0;
    Adjustments mods;
    for(auto r:records){
        if(steadyFlight(r,air))++steady;
        mods.steady(r);
    }
    footUndo.after(root);
    return "flight mount preset shots=3 steady="+std::to_string(steady)+
        " socket="+Adjustments::typeLabel(farShot.field(L"SocketControlMode"))+mods.report();
}
// Keep a bounded, scalar-only record of the specific combat keyframes.
// An address is compared only with a newly validated row. Never dereference
// a previous array, edit a camera curve, or touch a skill/animation record.
struct BattleEdit {
    uintptr_t owner{},rows{};
    int count{},last{};
    double original[64]{};
};
std::string battleCamera(Record root,int zoom) {
    if(zoom && (zoom<180 || zoom>800))return "battle skip invalid zoom";
    auto list=listOf(root,L"KeyPoints",64);
    if(!list || !list.type || list.type->GetName()!=L"InBattleCameraKeyPoint"){
        return "battle skip keys="+Adjustments::typeLabel(root.field(L"KeyPoints"))+
               " inner="+Adjustments::typeLabel(list.inner)+" "+describe(root);
    }
    static BattleEdit edits[32]{};
    const auto id=reinterpret_cast<uintptr_t>(root.data);
    const auto entries=reinterpret_cast<uintptr_t>(list.list.data);
    BattleEdit *edit=nullptr,*available=nullptr;
    for(auto& item:edits){
        if(!item.owner)available=&item;
        if(item.owner==id){
            if(item.rows==entries && item.count==list.list.count)edit=&item;
            else {item={};available=&item;}
        }
    }
    Scalar arms[64]{};
    int curves=0,invalid=0;
    for(int i=0;i<list.list.count;++i){
        auto row=list.row(i),shot=row.member(L"CameraCfg");
        if(!shot || shot.type->GetName()!=L"InBattleCameraBasicConfig")
            return "battle skip camera "+describe(row)+" "+describe(shot);
        auto arm=number(shot,L"DefaultSpringLength");
        if(!arm.data)return "battle skip arm type "+describe(shot);
        if(!(arm.value()>=40 && arm.value()<=2000))++invalid;
        if(auto* p=shot.field(L"SpringArmLengthCurve");kind(p,L"ObjectProperty") &&
           p->GetElementSize()==sizeof(void*) && !p->Identical(shot.data+p->GetOffset_Internal(),nullptr,0))++curves;
        arms[i]=arm;
    }
    const auto detail=" keys="+std::to_string(list.list.count)+" curves="+std::to_string(curves);
    // Never start a write on a partially initialized profile. For an
    // existing edit, release our remaining keys if the game zeroed one.
    if(!edit && invalid)return "battle skip invalid arm"+detail;
    if(!edit && !zoom)return "battle ready"+detail;
    if(edit){
        for(int i=0;i<edit->count;++i){
            if(arms[i].value()!=edit->last && arms[i].value()!=edit->original[i]){
                // Preserve game edits on each keyframe. Release any remaining
                // values owned by this pass and defer until the next scan.
                for(int j=0;j<edit->count;++j)
                    if(arms[j].value()==edit->last)arms[j].assign(edit->original[j]);
                *edit={};
                return "battle skip modified keys";
            }
        }
    } else {
        if(!available)return "battle skip record limit";
        edit=available;
        edit->owner=id;edit->rows=entries;edit->count=list.list.count;
        for(int i=0;i<edit->count;++i)edit->original[i]=arms[i].value();
    }
    for(int i=0;i<edit->count;++i) {
        if(!arms[i].assign(zoom?double(zoom):edit->original[i])){
            for(int j=0;j<edit->count;++j)
                if(arms[j].value()==zoom || arms[j].value()==edit->last)arms[j].assign(edit->original[j]);
            *edit={};
            return "battle skip readback";
        }
    }
    if(!zoom){*edit={};return "battle restored"+detail;}
    edit->last=zoom;
    return "battle selected"+detail;
}

// Global 1.0.1.8: the three exclusive Fly groups contain an exploration
// profile, including a separate default camera for the 115-degree dash.
// Only follow the known fields. Observation, transition, collision and FOV
// settings belong to the game. A disabled zoom can have empty endpoints.
int flightProfile(Record state,const AirSettings& air,std::string& detail,bool sprint,bool* complete){
    auto farShot=state.member(L"DefaultCamera");
    auto zoom=state.member(L"ZoomCfg");
    if(!farShot || farShot.type->GetName()!=L"CameraBasicConfig" || !Camera(farShot).sane()){
        if(detail.size()<560)detail+=" skippedDefault="+Adjustments::typeLabel(state.field(L"DefaultCamera"));
        return 0;
    }
    const bool ladder=zoom && zoom.type->GetName()==L"SPZoomInputEntryPointExtConfig";
    Record shots[]={farShot,ladder?zoom.member(L"CloseCamera"):Record{},
                            ladder?zoom.member(L"MidCamera"):Record{}};
    const auto supported=[](Record r){
        return r && r.type->GetName()==L"CameraBasicConfig" && Camera(r).sane();
    };
    if(ladder && wheelEnabled(zoom) && (!supported(shots[1]) || !supported(shots[2]))){
        detail+=" incompleteZoom";return 0;
    }
    // Sample all three sprint inputs before reapplying the wheel selection.
    // A held arm with matching inputs points downstream of the preset.
    if(sprint && supported(shots[1]) && supported(shots[2])){
        detail+=" boostPreset=";
        for(int i=0;i<3;++i){
            if(i)detail+="/";
            detail+=std::to_string(static_cast<int>(std::round(Camera(shots[i]).length.value())));
        }
        detail+=" requested="+std::to_string(air.distance);
    }
    int changed=0,steady=0;
    Adjustments mods;
    for(auto shot:shots){
        if(!supported(shot) || !Camera(shot).set(air.distance,air.side))continue;
        if(steadyFlight(shot,air,changed==0?&detail:nullptr))++steady;
        mods.steady(shot);
        ++changed;
    }
    // V6.9 could leave the boost camera latched at its entry distance.
    // Ask only the named sprint profiles to evaluate their zoom ladder.
    // All endpoints must already carry our target before enabling it.
    if(sprint){
        auto* enabled=ladder?zoom.field(L"bZoomEnabled"):nullptr;
        const auto split=number(zoom,L"ZoomMidValue").value();
        if(changed!=3 || steady!=3 || !kind(enabled,L"BoolProperty") ||
           enabled->GetElementSize()!=1 || !(split>=0 && split<=1)){
            detail+=" boostZoom=incomplete";
        } else if(wheelEnabled(zoom)){
            detail+=" boostZoom=active";
        } else if((split>0 && split<1) || centerWheel(zoom)){
            static_cast<FBoolProperty*>(enabled)->SetPropertyValue(zoom.data+enabled->GetOffset_Internal(),true);
            detail+=wheelEnabled(zoom)?" boostZoom=enabled":" boostZoom=unavailable";
        } else detail+=" boostZoom=invalidSplit";
    }
    if(complete)*complete=changed==3 && steady==3 && !mods.missing &&
        (!sprint || (wheelEnabled(zoom) && number(zoom,L"ZoomMidValue").value()>0 &&
                      number(zoom,L"ZoomMidValue").value()<1));
    if(detail.size()<620){
        detail+=" explore="+std::to_string(changed)+" steady="+std::to_string(steady)+
            " curves="+std::to_string(mods.arm+mods.side)+" lag="+std::to_string(mods.lag);
        if(!ladder)detail+=" zoom="+Adjustments::typeLabel(state.field(L"ZoomCfg"));
    }
    return changed;
}

int applyFlightShot(Record r,const AirSettings& air,std::string& detail,int depth=0,bool* complete=nullptr) {
    if(!r || depth>2) return 0;
    int count=0;
    const auto kindName=r.type->GetName();
    if(kindName==L"SPCameraStateOverrideConfig"){
        auto bone=r.member(L"BoneOverrideConfig");
        if(detail.size()<600)detail+=" state="+describe(r)+" bone="+Adjustments::typeLabel(r.field(L"BoneOverrideConfig"));
        return flightOverride(bone,overrideMode(r),air,detail);
    }
    if(kindName==L"SPCameraBoneOverrideConfig")return flightOverride(r,overrideMode(r),air,detail);
    if(kindName==L"CameraBasicConfig" || kindName==L"SpecialMoveCameraStateConfig" ||
       kindName==L"SPCameraBoneInfo") {
        auto arm=number(r,L"SpringLength");
        if(!arm.data)arm=number(r,L"SpringArmLength");
        auto side=number(r.member(L"SocketOffset"),L"Y");
        if(arm.value()>0 && arm.value()<=2000 && std::abs(side.value())<500 &&
           arm.assign(air.distance) && side.assign(air.side)){
            if(kindName==L"CameraBasicConfig")steadyFlight(r,air);
            ++count;
        }
    }
    if(depth==2 || kindName==L"CameraBasicConfig") return count;
    int limit=48;
    for(auto* p=r.type->GetPropertyLink();p && --limit;p=p->GetPropertyLinkNext()){
        const auto key=p->GetName();
        if(key==L"StateConfig" && detail.size()<600)detail+=" config="+Adjustments::typeLabel(p);
        auto child=r.member(key);
        if(!child || child.type==r.type)continue;
        const auto name=child.type->GetName();
        if(key==L"StateConfig" && kindName==L"SpecialMoveCameraStateConfig" && name==L"SPExploreCameraStateConfig"){
            count+=flightProfile(child,air,detail,flightOnly(r,air,true),complete);
        } else if(name==L"SPCameraStateOverrideConfig" && key==L"StateConfig"){
            count+=applyFlightShot(child,air,detail,depth+1);
        } else if(name==L"CameraBasicConfig" || name==L"SPCameraBoneOverrideConfig" ||
                  name==L"SPCameraBoneInfo" || name==L"SpecialMoveCameraStateConfig"){
            count+=applyFlightShot(child,air,detail,depth+1);
        } else if(key==L"StateConfig" && detail.size()<600)detail+=" "+describe(child);
    }
    return count;
}
// listOf deliberately rejects empty arrays. An unused movement slot is
// different from an unreadable row: check the full reflected byte-array
// schema and count/capacity pair before classifying it. Never apply the
// three flight settings to a row with no keys, even when it has a camera.
bool emptyMovementSlot(Record row,std::string& summary){
    auto* p=row.field(L"TypeGroup");
    if(!kind(p,L"ArrayProperty") || p->GetElementSize()!=sizeof(ListHeader)){
        summary="[unknown-type]";return false;
    }
    auto* key=static_cast<FArrayProperty*>(p)->GetInner();
    if(!aligned(key) || !movementEnum(key)){summary="[unknown-key]";return false;}
    const auto ids=read<ListHeader>(row.data+p->GetOffset_Internal());
    const auto size=std::to_string(ids.count)+"/"+std::to_string(ids.capacity);
    if(ids.count!=0 || ids.capacity<0 || ids.capacity>4096 ||
       (ids.capacity==0?ids.data!=nullptr:!aligned(ids.data))){
        summary="[invalid:"+size+"]";return false;
    }
    summary="[empty:"+size+"]";
    return true;
}
bool flightMembers(Record root,const AirSettings& air,std::vector<Record>& shots,std::vector<unsigned>& keys){
    const auto list=listOf(root,L"StateConfigMap",4);
    if(!list || !list.type || list.type->GetName()!=L"SpecialMoveCameraStateConfig" || list.list.count!=4)return false;
    bool sprint=false;
    for(int i=0;i<4;++i){
        auto row=list.row(i);
        const auto ids=listOf(row,L"TypeGroup",32);
        std::string summary;
        if(!ids && emptyMovementSlot(row,summary)){keys.push_back(0);continue;}
        if(!ids || !flightOnly(row,air))return false;
        auto state=row.member(L"StateConfig");
        if(!state || state.type->GetName()!=L"SPExploreCameraStateConfig")return false;
        keys.push_back(static_cast<unsigned>(ids.list.count));
        for(int j=0;j<ids.list.count;++j)keys.push_back(read<uint8_t>(ids.list.data+j));
        shots.push_back(state);
        sprint=sprint || flightOnly(row,air,true);
    }
    return shots.size()==3 && sprint;
}
// The recalculation flag belongs to the whole list. Only a fresh player
// copy may borrow it during flight if the extra group is empty or separate.
// Store identity for comparison only. Never follow a saved row address.
struct FlightRefresh {
    uintptr_t owner{},type{},rows{},property{};
    bool airborne=false;
    std::string update(Record root,const ListView& states,bool exclusive,bool complete,bool separated){
        auto* flag=root.field(L"bCalculatedOverTime");
        if(!kind(flag,L"BoolProperty") || flag->GetElementSize()!=1)return "unavailable";
        auto* list=root.field(L"StateConfigMap");
        if(!list)return "layout";
        const int offset=flag->GetOffset_Internal(), start=list->GetOffset_Internal();
        if(offset>=start && offset<start+list->GetElementSize())return "layout";
        auto* toggle=static_cast<FBoolProperty*>(flag);
        const auto readFlag=[&]{return toggle->GetPropertyValueInContainer(root.data,0);};
        const auto set=[&](bool on){
            toggle->SetPropertyValue(root.data+offset,on);
            return readFlag()==on;
        };
        const auto id=reinterpret_cast<uintptr_t>(root.data);
        const auto schema=reinterpret_cast<uintptr_t>(root.type);
        const auto data=reinterpret_cast<uintptr_t>(states.list.data);
        const auto field=reinterpret_cast<uintptr_t>(flag);
        const bool player=curveWatch.collection==2;
        if(player && owner==id){
            if(schema!=type || data!=rows || field!=property || !separated)return "changed";
            if(airborne && complete){
                if(readFlag())return "scoped";
                return set(true)?"scoped-renewed":"failed";
            }
            if(readFlag() && !set(false))return "release-failed";
            owner=0;
            return "released";
        }
        if(readFlag())return "active";
        if(!exclusive && !(player && airborne && separated && !owner))return "shared";
        if(!complete)return "incomplete";
        if(!set(true))return "failed";
        if(exclusive)return "enabled";
        owner=id;type=schema;rows=data;property=field;
        return "scoped-on";
    }
} flightRefresh;
std::string flightMap(Record root,const AirSettings& air) {
    if(air.distance<200 || air.distance>800 || air.side<0 || air.side>std::min(70,air.distance/4)) return {};
    auto* p=root.field(L"StateConfigMap");
    // Log only reflected metadata on unknown configurations. No interpretation
    // of their contents until the layout and the flight key type are confirmed.
    if(!p) return "flight skip StateConfigMap missing or outside record size="+
        std::to_string(root.type->GetPropertiesSize());
    if(kind(p,L"ArrayProperty") && p->GetElementSize()==sizeof(ListHeader)) {
        const auto states=listOf(root,L"StateConfigMap",128);
        const auto first=states.row(0);
        const auto schema=Adjustments::typeLabel(states.inner)+" "+describe(first)+
            " group="+Adjustments::typeLabel(first.field(L"TypeGroup"))+
            " inner="+Adjustments::typeLabel(listOf(first,L"TypeGroup",32).inner);
        if(!states || !states.type || states.type->GetName()!=L"SpecialMoveCameraStateConfig")
            return "flight skip array "+schema;
        int found=0,shots=0;
        std::string detail;
        bool complete=true,sprint=false,separated=true;
        std::string groups,extra;
        for(int i=0;i<states.list.count;++i){
            auto row=states.row(i);
            const bool dedicated=flightOnly(row,air);
            auto ids=listOf(row,L"TypeGroup",32);
            if(!ids || !movementEnum(ids.inner)){
                std::string summary;
                if(!emptyMovementSlot(row,summary))separated=false;
                if(i<8)groups+=summary;
            } else {
                if(i<8)groups+="[";
                for(int j=0;j<ids.list.count;++j){
                    const auto id=read<uint8_t>(ids.list.data+j);
                    if(!dedicated && air.contains(id))separated=false;
                    if(i<8 && j<10)groups+=(j?",":"")+std::to_string(id);
                }
                if(i<8)groups+="]";
            }
            if(!dedicated){
                if(states.list.count==4){
                    const auto state=row.member(L"StateConfig");
                    extra+=" row"+std::to_string(i+1)+"="+Adjustments::typeLabel(row.field(L"StateConfig"));
                    if(state && state.type->GetName()==L"SPExploreCameraStateConfig"){
                        const auto shot=state.member(L"DefaultCamera");
                        const auto length=number(shot,L"SpringLength").value();
                        if(length>=0 && length<=5000)
                            extra+="@"+std::to_string(static_cast<int>(std::round(length)));
                    }
                }
                continue;
            }
            if(found==0)footUndo.before(root,air);
            ++found;
            bool ready=false;
            const int count=applyFlightShot(row,air,detail,0,&ready);
            shots+=count;
            complete=complete && count==3 && ready;
            sprint=sprint || flightOnly(row,air,true);
        }
        if(sprint){
            auto* flag=root.field(L"bCalculatedOverTime");
            detail+=" rows="+std::to_string(states.list.count)+
                " boostRefresh="+flightRefresh.update(root,states,found==states.list.count,complete,
                    separated && found==3 && states.list.count==4)+
                " offsets="+std::to_string(flag?flag->GetOffset_Internal():-1)+"/"+
                std::to_string(p->GetOffset_Internal())+" groups="+groups+extra+
                " complete="+std::to_string(complete);
        }
        if(found)footUndo.after(root);
        return "flight array groups="+std::to_string(found)+" shots="+std::to_string(shots)+" "+schema+detail;
    }
    if(!kind(p,L"MapProperty") || p->GetElementSize()!=80) {
        auto msg="flight skip StateConfigMap type="+Adjustments::typeLabel(p)+
            " size="+std::to_string(p->GetElementSize());
        if(auto* sub=structure(p)) msg+=" "+describe({sub,root.data+p->GetOffset_Internal()});
        return msg;
    }
    auto* map=static_cast<FMapProperty*>(p);
    auto* key=map->GetKeyProp();
    auto* val=map->GetValueProp();
    if(!key || !val) return "flight skip map properties";
    auto* schema=structure(val);
    const auto shape=Adjustments::typeLabel(key)+"->"+Adjustments::typeLabel(val);
    if(!schema || (schema->GetName()!=L"SpecialMoveCameraStateConfig" && schema->GetName()!=L"CameraBasicConfig" &&
       schema->GetName()!=L"SPCameraBoneOverrideConfig")) return "flight skip "+shape;
    UEnum* enumeration=nullptr;
    if(kind(key,L"EnumProperty")) enumeration=static_cast<FEnumProperty*>(key)->GetEnum().value;
    if(kind(key,L"ByteProperty")) enumeration=static_cast<FByteProperty*>(key)->GetEnum().value;
    if(!aligned(enumeration) || enumeration->GetName()!=L"ECameraSpecialMovementTypes" || key->GetElementSize()!=1)
        return "flight skip movement enum "+shape;
    const auto view=read<InlineMap>(root.data+p->GetOffset_Internal());
    if(!view.count)return "flight empty";
    const auto layout=map->GetMapLayout();
    if(!compactMap(view) || !mapSizeOK(layout,1,val->GetElementSize()) || layout.valueOffset%4!=0)
        return "flight skip layout count="+std::to_string(view.count)+" stride="+std::to_string(layout.size)+" "+shape;
    bool seen[256]{};
    for(int i=0;i<view.count;++i) {
        const unsigned k=read<unsigned char>(view.entries+i*layout.size);
        if(seen[k]) return "flight skip duplicate key";
        seen[k]=true;
    }
    int found=0,shots=0;
    std::string fields;
    for(int i=0;i<view.count;++i) {
        Byte* entry=view.entries+i*layout.size;
        if(!air.contains(read<unsigned char>(entry)))continue;
        ++found;
        Record r{schema,entry+layout.valueOffset};
        shots+=applyFlightShot(r,air,fields);
        if(fields.empty()) fields=describe(r);
    }
    if(shots && footUndo.tracking)footUndo.reject("unverified flight map");
    return "flight keys="+std::to_string(found)+" shots="+std::to_string(shots)+" "+fields;
}
#endif
bool pitchRange(Record camera) {
    Record limits=camera.member(L"PitchLimit");
    if(!limits) return false;
    for(auto pair:{std::pair{L"X",L"Y"},std::pair{L"Min",L"Max"},std::pair{L"MinPitch",L"MaxPitch"}}) {
        auto lo=number(limits,pair.first),hi=number(limits,pair.second);
        if(lo.value()>=-90.0 && lo.value()<=0.0 && hi.value()>=0 && hi.value()<=90.0 &&
           lo.value()<hi.value()){
#ifdef CAMERA_FLIGHT
            // Do not narrow the game's own post-load -89.9 / 89.9 limits.
            return lo.assign(std::min(lo.value(),-89.0)) && hi.assign(std::max(hi.value(),89.0));
#else
            return lo.assign(-89) && hi.assign(89);
#endif
        }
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
int moveCameras(Record r, int target, int lateral, bool named, int depth=0) {
    if(!r || depth>2) return 0;
    int count=0;
    if(named && Camera(r).set(target,lateral)) ++count;
    int limit=60;
    for(auto* p=r.type->GetPropertyLink(); p && --limit; p=p->GetPropertyLinkNext()){
        const auto key=p->GetName();
        if(!movementName(key) && !(named && (key==L"DefaultCamera" || key==L"Camera" || key==L"CameraConfig"))) continue;
        auto sub=r.member(key);
        if(sub) count+=moveCameras(sub,target,lateral,true,depth+1);
    }
    return count;
}
// Only the preview accepts a single extra stop. Zero is reserved for
// inactive profiles and would fail Camera::sane() on the next scroll.
constexpr bool allowedDistance(int64_t distance) {
#ifdef CAMERA_FIRST_PERSON
    if(distance==1)return true;
#endif
    return distance>=40 && distance<=800;
}
#ifdef CAMERA_MOUNT
// Track only scalar values, with numeric identities for matching a freshly
// supplied camera. Never follow a saved address after a pawn or level change.
constexpr int bodyLift=6;
constexpr int maxBodyAdvance=34;
struct RidingOffset {
    uintptr_t key{};
    double x{},z{},writtenX{},writtenZ{};
    int height{},down{},advance{};
};
bool adjustRider(Record shot,int height,int down=0,int advance=0) {
    static RidingOffset edits[96]{};
    static int used=0;
    if(!height && !used) return true;
    if(!shot || shot.type->GetName()!=L"CameraBasicConfig") return false;
    auto offset=shot.member(L"SocketOffset");
    auto x=number(offset,L"X"),z=number(offset,L"Z");
    if(!x.data || !z.data || x.data==z.data || x.width!=z.width) return false;
    const auto key=reinterpret_cast<uintptr_t>(x.data);
    int slot=0;
    while(slot<used && edits[slot].key!=key) ++slot;
    if(slot<used) {
        const auto old=edits[slot];
        const bool sameX=x.value()==old.writtenX,sameZ=z.value()==old.writtenZ;
        if(sameX && sameZ && height && old.height==height && old.down==down && old.advance==advance) return true;
        // A later game adjustment wins over our old value on each axis.
        if(sameX && !x.assign(old.x)) return false;
        if(sameZ && !z.assign(old.z)) return false;
        edits[slot]=edits[--used];
        if(height && (!sameX || !sameZ)) return false;
    }
    if(!height) return true;
    if(used>=96 || !(std::abs(x.value())<=100 && std::abs(z.value())<=150)) return false;
    const double baseX=x.value(),baseZ=z.value();
    // The local socket rotates with the camera. Counter-rotate its X/Z
    // about the end of the one-unit arm to keep the eye above the mount
    // during pitch changes. Behind the rider, also offset the forward
    // bias of the mount pivot. Start with the unmodified shot each time.
    const double radians=down*(3.14159265358979323846/180.);
    const double c=std::cos(radians),s=std::sin(radians);
    // On foot the stock -19..-35 socket rotates toward the player's
    // back as pitch increases. Set one common eye position across all
    // zoom and speed presets. Look past the torso, then ease toward
    // the feet at steep angles. A one-unit arm still needs compensation.
    const bool body=height==bodyLift;
    // The 14-unit steep view clipped into the collar on a large outfit.
    // Keep the original horizontal eye position, moving forward smoothly
    // as the character's chest comes into view.
    const double reach=20.+4.*std::clamp((down-35.)/25.,0.,1.)-
                           4.*std::clamp((down-60.)/28.,0.,1.);
    // Advance compensates for forward lean in the on-foot sprint animation.
    // The rider uses the same horizontal axis for the rear-facing correction.
    const double forward=(body?reach:baseX+60-1)+advance;
    const double up=body?bodyLift:baseZ+height;
    const double newX=1+forward*c-up*s,newZ=forward*s+up*c;
    if(!x.assign(newX) || !z.assign(newZ)) {
        x.assign(baseX);z.assign(baseZ);return false;
    }
    edits[used++]={key,baseX,baseZ,x.value(),z.value(),height,down,advance};
    return true;
}
#endif
std::string apply(FProperty* prop,Byte* data,UScriptStruct* explore,int target,int lateral=0
#ifdef CAMERA_MOUNT
                  ,int height=0
#ifdef CAMERA_FLIGHT
                  ,AirSettings air={}
#endif
                  ,int down=0,int advance=0
#ifdef CAMERA_FLIGHT
                  ,int battle=0
#endif
#endif
) {
#ifdef CAMERA_MOUNT
    if(down< -89 || down>89 || advance<0 || advance>44 || ((down || advance) && height<=0)) return "skip invalid riding pitch";
    if(height!=-1 && height && (target!=1 || (height!=bodyLift && height!=35 && height!=55 && height!=75))) return "skip invalid riding view";
    if(height==bodyLift && (advance>maxBodyAdvance || (advance && down<=35))) return "skip invalid body view";
#ifdef CAMERA_FLIGHT
    if(height==bodyLift && air.distance) return "skip conflicting profile";
#endif
#endif
    if(!allowedDistance(target) || lateral<0 || lateral>std::min(70,target/4) ||
       !aligned(prop) || !aligned(data) || !aligned(explore)) return "skip invalid request";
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
#ifdef CAMERA_MOUNT
    if(height==-1) {
        if((type==explore && name==L"SPExploreCameraStateEntryPointConfigStruct") ||
           name==L"SPCameraSpeedModifyEntryPointConfigStruct") {
            auto zoom=root.member(L"ZoomCfg");
            for(auto r:{root.member(L"DefaultCamera"),zoom.member(L"CloseCamera"),zoom.member(L"MidCamera")})
                adjustRider(r,0);
        }
        return "restore only";
    }
#endif
#ifdef CAMERA_FLIGHT
    if(footUndo.tracking && battle)footUndo.reject("combat overrides");
    if(name==L"SPInBattleCameraStateEntryPointConfigStruct")
        return battleCamera(root,battle);
    if(name.find(L"InBattle")!=std::wstring::npos && name.find(L"Camera")!=std::wstring::npos)
        return "battle observed "+describe(root);
#endif
    if(type==explore && name==L"SPExploreCameraStateEntryPointConfigStruct") {
        auto zoom=root.member(L"ZoomCfg"), distant=root.member(L"DefaultCamera");
        if(!zoom || !distant || !wheelEnabled(zoom)) {
#ifdef CAMERA_FLIGHT
            auto preset=airPreset(root,zoom,zoom.member(L"CloseCamera"),zoom.member(L"MidCamera"),distant,air);
            if(!preset.empty())return preset;
#endif
            return "skip zoom disabled";
        }
        auto closest=zoom.member(L"CloseCamera"), middle=zoom.member(L"MidCamera");
        Camera a(closest),b(middle),c(distant);
        if(!a.sane() || !b.sane() || !c.sane()) return "skip invalid camera lengths="+
            std::to_string(a.length.value())+"/"+std::to_string(b.length.value())+"/"+std::to_string(c.length.value());
#ifdef CAMERA_FLIGHT
        footUndo.before(root);
#endif
        // The game's normalized input can change independently of the wheel
        // target. Supply the same output on both sides of the split.
        if(!a.set(target,lateral) || !b.set(target,lateral) || !c.set(target,lateral)) return "skip readback";
        Adjustments mods;
        for(auto r:{closest,middle,distant}) {
#ifdef CAMERA_MOUNT
            if(!adjustRider(r,height,down,advance) && height) return "skip invalid rider offset";
#endif
            mods.steady(r);
        }
        int pitch=pitchRange(distant) ? 1 : 0;
        pitchRange(middle);
        pitchRange(closest);
        int movement=moveCameras(root,target,lateral,false)+moveCameras(root.member(L"StateModifyCfg"),target,lateral,false);
        bool split=centerWheel(zoom);
#ifdef CAMERA_FLIGHT
        if(movement && footUndo.tracking)footUndo.reject("movement overrides");
        footUndo.after(root);
#endif
        return "explore pitch="+std::to_string(pitch)+" movement="+std::to_string(movement)+mods.report()+
#ifdef CAMERA_FLIGHT
            curveWatch.report()+
#endif
            " profile="+label(distant.type->GetName())+
            (split ? " split=1" : " split=0 value="+std::to_string(number(zoom,L"ZoomMidValue").value()));
    }
    if(name==L"SPCameraSpeedModifyEntryPointConfigStruct") {
#ifdef CAMERA_FLIGHT
        footUndo.before(root);
#endif
        auto status=speedModifier(root);
        if(status.starts_with("skip")) return status;
        // V4 disabled the speed flag, but left all three speed presets at
        // stock lengths and shoulder offsets. Align valid fallback shots too.
        auto zoom=root.member(L"ZoomCfg");
        Adjustments mods;
        int shots=0;
        for(auto r:{root.member(L"DefaultCamera"),zoom.member(L"CloseCamera"),zoom.member(L"MidCamera")}) {
            if(r && r.type->GetName()==L"CameraBasicConfig" && Camera(r).set(target,lateral)) {
#ifdef CAMERA_MOUNT
                if(!adjustRider(r,height,down,advance) && height) return "skip invalid rider offset";
#endif
                mods.steady(r);
                ++shots;
            }
        }
#ifdef CAMERA_FLIGHT
        footUndo.after(root);
#endif
        return status+" presets="+std::to_string(shots)+mods.report();
    }
#ifdef CAMERA_FLIGHT
    if(name==L"SPSpecialMoveStateEntryPointConfigStruct" && air.distance>0)
        return flightMap(root,air);
#endif
    if(name==L"SPSpecialMoveStateEntryPointConfigStruct" || movementName(name)) {
        int n=moveCameras(root,target,lateral,movementName(name));
#ifdef CAMERA_FLIGHT
        if(n && footUndo.tracking)footUndo.reject("movement overrides");
#endif
        return "motion movement="+std::to_string(n)+" "+describe(root);
    }
    return "other";
}
#ifdef CAMERA_FLIGHT
// Only the installer creates this exact single-use marker. Consume it through
// the same Windows handle we verified. Never change the user's preferences.
#ifdef _WIN32
#ifndef CAMERA_TEST
extern "C" IMAGE_DOS_HEADER __ImageBase;
#endif
constexpr char requestText[]="CenteredCamera-v651-read-defaults-once";
std::string consumeRequest() {
    wchar_t file[MAX_PATH]{};
#ifdef CAMERA_TEST
    const auto n=GetModuleFileNameW(nullptr,file,MAX_PATH);
    const auto leaf=L"\\test-baseline.once";
#else
    const auto n=GetModuleFileNameW(reinterpret_cast<HMODULE>(&__ImageBase),file,MAX_PATH);
    const auto leaf=L"\\baseline-v651.once";
#endif
    if(!n || n>=MAX_PATH)return "error";
    std::wstring path(file,n);
    const auto split=path.find_last_of(L'\\');
    if(split==std::wstring::npos)return "error";
    path.resize(split);
    path+=leaf;
    HANDLE h=CreateFileW(path.c_str(),GENERIC_READ|DELETE,0,nullptr,OPEN_EXISTING,
                         FILE_FLAG_OPEN_REPARSE_POINT,nullptr);
    if(h==INVALID_HANDLE_VALUE)return GetLastError()==ERROR_FILE_NOT_FOUND ? "normal" : "error";
    BY_HANDLE_FILE_INFORMATION info{};
    DWORD len=0;
    char data[sizeof requestText]{};
    FILE_DISPOSITION_INFO remove{TRUE};
    const bool consumed=GetFileInformationByHandle(h,&info) && info.nNumberOfLinks==1 &&
        !(info.dwFileAttributes&(FILE_ATTRIBUTE_REPARSE_POINT|FILE_ATTRIBUTE_DIRECTORY)) &&
        ReadFile(h,data,sizeof data,&len,nullptr) && len==sizeof requestText-1 &&
        std::memcmp(data,requestText,len)==0 &&
        SetFileInformationByHandle(h,FileDispositionInfo,&remove,sizeof remove);
    CloseHandle(h);
    return consumed ? "baseline" : "error";
}
#endif
// A struct wrapper can return a generic class in Lua with no camera
// properties. Check the reflected CoreModule itself in this case. This
// path only reports metadata. No retained handles or native camera writes.
std::string boostSchema(FProperty* p,Byte* data){
    if(!aligned(p) || !aligned(data) || p->GetName()!=L"CoreModule")return "no core struct";
    auto* type=structure(p);
    if(!type)return "no core struct";
    Record core{type,data};
    auto* origin=core.field(L"OriginCameraBoneInfo");
    auto* target=core.field(L"TargetCameraBoneInfo");
    auto* desired=core.field(L"DesiredCameraBoneInfo");
    const auto report=describe(core)+" origin="+Adjustments::typeLabel(origin);
    auto* info=structure(origin);
    if(!info || info->GetName()!=L"SPCameraBoneInfo" || bool(target)==bool(desired))return report;
    auto* candidate=target?target:desired;
    if(structure(candidate)!=info || origin->GetElementSize()!=candidate->GetElementSize() ||
       std::abs(origin->GetOffset_Internal()-candidate->GetOffset_Internal())<origin->GetElementSize())return report;
    const Record shot{info,data+origin->GetOffset_Internal()};
    auto socket=shot.member(L"SocketOffset");
    if(!number(shot,L"SpringArmLength").data || !number(socket,L"X").data ||
       !number(socket,L"Y").data || !number(socket,L"Z").data)return report;
    return "input="+label(candidate->GetName())+" "+report;
}
// Read-only survey. Never pass a default camera record to the adjustment path.
Record unwrapProfile(FProperty* prop,Byte* data) {
    if(!aligned(prop)||!aligned(data)) return {};
    auto* type=structure(prop);
    if(!type) return {};
    if(type->GetName()==L"SPCameraEntryPointConfigData"){
        auto* p=Record{type,data}.field(L"EPConfig_V2");
        type=structure(p);
        if(!type || type->GetName()!=L"InstancedStruct" || p->GetElementSize()!=sizeof(Instance)) return {};
        data+=p->GetOffset_Internal();
    }
    if(type->GetName()==L"InstancedStruct"){
        if(type->GetPropertiesSize()!=sizeof(Instance)) return {};
        const auto instance=read<Instance>(data);
        type=instance.type;
        data=instance.data;
        if(!aligned(type)||!aligned(data))return {};
    }
    if(type->GetPropertiesSize()<=0 || type->GetPropertiesSize()>65536) return {};
    return {type,data};
}
std::string defaultsFor(FProperty* prop,Byte* data) {
    auto root=unwrapProfile(prop,data);
    if(!root)return {};
    const auto name=root.type->GetName();
    data=root.data;
    if(name==L"SPSpecialMoveStateEntryPointConfigStruct"){
        auto* p=root.field(L"StateConfigMap");
        if(!p) return "movement StateConfigMap unavailable "+describe(root);
        auto line="movement StateConfigMap type="+Adjustments::typeLabel(p)+" size="+std::to_string(p->GetElementSize());
        if(kind(p,L"MapProperty")){
            auto* map=static_cast<FMapProperty*>(p);
            line+=" key="+Adjustments::typeLabel(map->GetKeyProp())+" value="+Adjustments::typeLabel(map->GetValueProp());
        } else if(auto* sub=structure(p)) line+=" "+describe({sub,data+p->GetOffset_Internal()});
        return line;
    }
    const bool speed=name==L"SPCameraSpeedModifyEntryPointConfigStruct";
    if(!speed && name!=L"SPExploreCameraStateEntryPointConfigStruct")return {};
    auto scalar=[](Record r,Name field){
        const double n=number(r,field).value();
        if(!std::isfinite(n) || std::abs(n)>100000) return std::string("?");
        auto s=std::to_string(n);
        while(s.back()=='0')s.pop_back();
        if(s.back()=='.')s.pop_back();
        return s;
    };
    auto flag=[](Record r,Name field){
        auto* p=r.field(field);
        if(!kind(p,L"BoolProperty") || p->GetElementSize()!=1)return "?";
        return static_cast<FBoolProperty*>(p)->GetPropertyValueInContainer(r.data,0)?"1":"0";
    };
    auto bindings=[](Record r,Name field){
        auto* p=r.field(field);
        if(!kind(p,L"MapProperty"))return "?";
        return p->Identical(r.data+p->GetOffset_Internal(),nullptr,0)?"0":"1";
    };
    const auto zoom=root.member(L"ZoomCfg");
    auto result=std::string(speed?"speed enabled=":"explore enabled=")+
        (speed?flag(root,L"bEnableSpeedModify"):flag(zoom,L"bZoomEnabled"))+
        " split="+scalar(zoom,L"ZoomMidValue");
    auto shot=[&](Record r){
        if(!r || r.type->GetName()!=L"CameraBasicConfig")return std::string("?");
        auto v=r.member(L"SocketOffset"),limit=r.member(L"PitchLimit");
        auto lo=scalar(limit,L"X"),hi=scalar(limit,L"Y");
        if(lo=="?"){lo=scalar(limit,L"Min");hi=scalar(limit,L"Max");}
        if(lo=="?"){lo=scalar(limit,L"MinPitch");hi=scalar(limit,L"MaxPitch");}
        return scalar(r,L"SpringLength")+" xyz="+scalar(v,L"X")+","+scalar(v,L"Y")+","+scalar(v,L"Z")+
               " pitch="+lo+","+hi+" lag="+flag(r,L"bEnableHorizontalLag")+
               " curves="+bindings(r,L"ArmLengthModifyCurves")+","+bindings(r,L"SocketOffsetModifyCurves");
    };
    return result+" close="+shot(zoom.member(L"CloseCamera"))+" mid="+shot(zoom.member(L"MidCamera"))+
        " default="+shot(root.member(L"DefaultCamera"));
}
#endif
#ifndef CAMERA_TEST
#ifdef CAMERA_FLIGHT
int inspectDefaults(lua_State* state) noexcept {
    try {
        RC::LuaMadeSimple::Lua lua(state);
        std::string text;
        if(lua.get_stack_size()==0) {
            text=consumeRequest();
        } else if(lua.get_stack_size()==1 && lua.is_integer(1)){
            const auto operation=lua.get_integer(1);
            if(operation==8){flightRefresh.airborne=true;curveWatch.collection=2;text="scope";}
            else if(operation==2)text=curveWatch.audit()+footUndo.audit();
            else if(operation>=3 && operation<=5){
                curveWatch.collection=1u<<static_cast<unsigned>(operation-3);
                text="scope";
            }
            else return 0;
        } else if(lua.get_stack_size()==2 && lua.is_integer(1) && lua.is_integer(2)) {
            auto* p=reinterpret_cast<FProperty*>(lua.get_integer(1));
            auto* v=reinterpret_cast<Byte*>(lua.get_integer(1));
            text=defaultsFor(p,v);
            if(text.empty())text="other";
        } else if(lua.get_stack_size()==3 && lua.is_integer(1) && lua.is_integer(2) && lua.is_integer(3)){
            if(lua.get_integer(1)!=9)return 0;
            auto* p=reinterpret_cast<FProperty*>(lua.get_integer(1));
            auto* v=reinterpret_cast<Byte*>(lua.get_integer(1));
            text=boostSchema(p,v);
        } else if(lua.get_stack_size()==4){
            for(int i=1;i<=4;++i)if(!lua.is_integer(i))return 0;
            const auto operation=lua.get_integer(1);
            if(operation!=1 && operation!=11)return 0;
            auto* asset=reinterpret_cast<UObject*>(lua.get_integer(1));
            auto* proxy=reinterpret_cast<UObject*>(lua.get_integer(1));
            auto* system=reinterpret_cast<UObject*>(lua.get_integer(1));
            if(!footUndo.bind(asset,proxy,system,operation==1))return 0;
            if(operation==1){
                curveWatch.beginScan();flightRefresh.airborne=false;text="audit";
            } else text="owners";
        } else if(lua.get_stack_size()==1+3*67 || lua.get_stack_size()==1+3*85 || lua.get_stack_size()==1+3*87){
            // Fresh triples from all three containers, never a pointer saved
            // between frames. The Lua wrapper consumes the first argument.
            const int count=lua.get_stack_size();
            for(int i=1;i<=count;++i)if(!lua.is_integer(i))return 0;
            const auto operation=lua.get_integer(1);
            if(operation!=7 && operation!=10)return 0;
            std::vector<FootUndo::Present> current;
            for(int i=1;i<count;i+=3){
                const auto scope=lua.get_integer(1);
                if(scope!=1 && scope!=2 && scope!=4)return 0;
                auto* p=reinterpret_cast<FProperty*>(lua.get_integer(1));
                auto* v=reinterpret_cast<Byte*>(lua.get_integer(1));
                auto root=unwrapProfile(p,v);
                if(root)current.push_back({root,static_cast<unsigned>(scope)});
            }
            text=footUndo.restore(current,count==1+3*67?14:8,operation==10);
            if(text.starts_with("restored "))flightRefresh=FlightRefresh{};
        } else return 0;
        lua.set_string(text.c_str(),text.size());
        return 1;
    } catch(...) {return 0;}
}
#endif
int process(lua_State* state) {
    RC::LuaMadeSimple::Lua lua(state);
#ifdef CAMERA_FLIGHT
    constexpr int count=20;
#elif defined(CAMERA_MOUNT)
    constexpr int count=6;
#elif defined(CAMERA_FIRST_PERSON)
    constexpr int count=5;
#else
    constexpr int count=4;
#endif
    if(lua.get_stack_size()!=count) return 0;
    for(int i=1;i<=count;++i) if(!lua.is_integer(i)) return 0;
    auto* p=reinterpret_cast<FProperty*>(lua.get_integer(1));
    auto* v=reinterpret_cast<Byte*>(lua.get_integer(1));
    auto* t=reinterpret_cast<UScriptStruct*>(lua.get_integer(1));
    auto target=lua.get_integer(1);
    auto lateral=count>=5 ? lua.get_integer(1) : 0;
    if(!allowedDistance(target) || lateral<0 || lateral>70 || lateral>target/4) return 0;
#ifdef CAMERA_MOUNT
    auto height=lua.get_integer(1);
    if(height!=-1 && height!=0 && height!=bodyLift && height!=35 && height!=55 && height!=75) return 0;
#ifdef CAMERA_FLIGHT
    auto low=static_cast<uint64_t>(lua.get_integer(1));
    auto high=static_cast<uint64_t>(lua.get_integer(1));
    auto distance=lua.get_integer(1);
    auto side=lua.get_integer(1);
    if((distance!=0 && (distance<200 || distance>800)) || side<0 || side>70 || side>distance/4)return 0;
    auto down=lua.get_integer(1);
    auto advance=lua.get_integer(1);
    auto battle=lua.get_integer(1);
    if(height==bodyLift && (advance>maxBodyAdvance || (advance && down<=35) || distance))return 0;
    if(battle && (battle<180 || battle>800 || height || distance))return 0;
    if(down< -89 || down>89 || advance<0 || advance>44 || ((down || advance) && height<=0)) return 0;
    AirSettings air{{low,high},static_cast<int>(distance),static_cast<int>(side)};
    for(int* key:{&air.motion,&air.angles,&air.absolute,&air.additive}){
        auto code=lua.get_integer(1);
        if(code< -1 || code>255)return 0;
        *key=static_cast<int>(code);
    }
    air.socketModes=static_cast<uint64_t>(lua.get_integer(1));
    for(int* key:{&air.sprintStart,&air.sprintLoop}){
        auto code=lua.get_integer(1);
        if(code< -1 || code>=128)return 0;
        *key=static_cast<int>(code);
    }
    auto message=apply(p,v,t,static_cast<int>(target),static_cast<int>(lateral),static_cast<int>(height),air,static_cast<int>(down),static_cast<int>(advance),static_cast<int>(battle));
#else
    auto message=apply(p,v,t,static_cast<int>(target),static_cast<int>(lateral),static_cast<int>(height));
#endif
#else
    auto message=apply(p,v,t,static_cast<int>(target),static_cast<int>(lateral));
#endif
    lua.set_string(message.c_str(),message.size());
    return 1;
}
int checked(lua_State* state) noexcept {
    try {return process(state);} catch(...) {return 0;}
}
#endif
}
#ifndef CAMERA_TEST
#ifdef CAMERA_VIEWPORT
#include "viewport.h"
#endif
#ifdef CAMERA_FLIGHT
extern "C" __declspec(dllexport) int centered_baseline(lua_State* state) {
    __try {return inspectDefaults(state);}
    __except(GetExceptionCode()==EXCEPTION_ACCESS_VIOLATION ? EXCEPTION_EXECUTE_HANDLER : EXCEPTION_CONTINUE_SEARCH) {return 0;}
}
#endif
extern "C" __declspec(dllexport) int centered_camera(lua_State* state) {
    __try {return checked(state);}
    __except(GetExceptionCode()==EXCEPTION_ACCESS_VIOLATION ? EXCEPTION_EXECUTE_HANDLER : EXCEPTION_CONTINUE_SEARCH) {return 0;}
}
#endif
