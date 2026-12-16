// Same code paths as the companion, using synthetic UE camera records.
#include <string>
#include <cassert>
#include <iostream>
#include <cstring>
#define CAMERA_TEST
namespace RC::Unreal {
struct FProperty {
    const wchar_t* name;
    const wchar_t* category;
    int offset,size;
    FProperty* next;
    std::wstring GetName() {return name;}
    std::wstring GetFullName() {return category;}
    int GetOffset_Internal(){return offset;}
    int GetElementSize(){return size;}
    int GetArrayDim(){return 1;}
    FProperty* GetPropertyLinkNext(){return next;}
#ifdef CAMERA_FLIGHT
    // Test map entries are immutable fixture data. Simulate an owned copy
    // of each map header and allow one deliberately failed restore.
    static inline int copies=0,failCopy=0,initialized=0;
    void InitializeValue(void* ptr)const{assert(size==80);std::memset(ptr,0,80);++initialized;}
    void CopyCompleteValue(void* ptr,const void* source)const{
        assert(size==80);
        if(++copies!=failCopy)std::memcpy(ptr,source,80);
    }
    void DestroyValue(void* ptr)const{assert(size==80);std::memset(ptr,0,80);--initialized;}
#endif
    bool Identical(const void* ptr,const void* other,unsigned int) {
        if(size==80)return other?std::memcmp(ptr,other,80)==0:!static_cast<const void* const*>(ptr)[0];
        assert(!other && size==sizeof(int));
        return *static_cast<const int*>(ptr)==0;
    }
    void ClearValue(void* ptr) const {
        if(size==80){std::memset(ptr,0,80);return;}
        assert(size==sizeof(int)); *static_cast<int*>(ptr)=0;
    }
};
struct UScriptStruct {
    const wchar_t* name;
    int size;
    FProperty* first;
    std::wstring GetName(){return name;}
    int GetPropertiesSize(){return size;}
    FProperty* GetPropertyLink(){return first;}
};
struct FStructProperty : FProperty {
    UScriptStruct* value;
    FStructProperty& GetStruct(){return *this;}
};
#ifdef CAMERA_FLIGHT
struct FScriptMapLayout { int valueOffset,hashNext,hashIndex,size,sparseSize,alignment; };
struct FArrayProperty : FProperty { FProperty* inner; FProperty*& GetInner(){return inner;} };
struct UEnum {
    const wchar_t* name;
    std::wstring GetName(){return name;}
};
struct FEnumProperty : FProperty {
    UEnum* value;
    FEnumProperty& GetEnum(){return *this;}
};
struct FByteProperty : FEnumProperty {};
using UClass=UScriptStruct;
struct UObject {
    bool live=true;
    const wchar_t* path=L"/Game/Camera/Z.Z";
    UClass* cls=nullptr;
    UClass* GetClassPrivate(){return cls;}
    FProperty* GetPropertyByNameInChain(const wchar_t* name){
        for(auto* p=cls->first;p;p=p->next)if(p->GetName()==name)return p;
        return nullptr;
    }
    std::wstring GetPathName(UObject*)const{assert(live);return path;}
};
struct FWeakObjectPtr {
    UObject* object;
    explicit FWeakObjectPtr(UObject* p):object(p){}
    UObject* Get()const{return object->live?object:nullptr;}
};
struct FObjectPropertyBase : FProperty {
    UObject* GetObjectPropertyValue(const void* ptr)const{return *static_cast<UObject* const*>(ptr);}
};
#endif
struct FMapProperty : FProperty {
    FProperty *keyType,*valueType;
#ifdef CAMERA_FLIGHT
    FScriptMapLayout layout{};
    FScriptMapLayout& GetMapLayout(){return layout;}
#endif
    FProperty*& GetKeyProp(){return keyType;}
    FProperty*& GetValueProp(){return valueType;}
};
struct FBoolProperty : FProperty {
    unsigned char mask=1;
    bool GetPropertyValueInContainer(const void* ptr,int) {
        return (*(static_cast<const unsigned char*>(ptr)+offset)&mask)!=0;
    }
    void SetPropertyValue(void* ptr,bool value) {
        auto& byte=*static_cast<unsigned char*>(ptr);
        byte=static_cast<unsigned char>(value ? byte|mask : byte&~mask);
    }
};
}
#include "camera.cpp"
#if defined(CAMERA_FLIGHT) && defined(_WIN32)
#include "test_viewport.h"
#endif
struct Vec {double x,y,z;};
struct Shot {
    float length; Vec offset; float minPitch,maxPitch;
    int armCurves=1,sideCurves=1,fovCurves=2;
    unsigned char flags=0x93,mode=0;
};
struct Zoom {bool enabled; Shot first,middle; float split=0.5f;};
struct Views {Zoom zoom; Shot distant,sprint,combat;};
struct Speed {Zoom zoom; Shot distant; float ratio; unsigned char flags;};
// Simulate a curve replacing the far endpoint, with movement blending to
// the alternate camera even if a cached speed flag is still on.
double render(const Views& v, double input, const Speed& s, double speed) {
    auto& z=v.zoom;
    const double base=input<=z.split
        ? std::lerp(z.first.length,z.middle.length,input/z.split)
        : std::lerp(z.middle.length,v.distant.armCurves ? 230. : v.distant.length,(input-z.split)/(1.-z.split));
    return (s.flags&4) ? std::lerp(base,s.distant.length,speed/701.) : base;
}
int main(){
#if defined(CAMERA_FLIGHT) && defined(_WIN32)
    testViewport();
#endif
    using namespace RC::Unreal;
    FProperty y{L"Y",L"DoubleProperty Test.Y",8,8,nullptr};
#ifdef CAMERA_MOUNT
    FProperty x{L"X",L"DoubleProperty Test.X",0,8,&y};
    FProperty z{L"Z",L"DoubleProperty Test.Z",16,8,nullptr};
    y.next=&z;
    UScriptStruct vec{L"Vector",sizeof(Vec),&x};
#else
    UScriptStruct vec{L"Vector",sizeof(Vec),&y};
#endif
    FProperty upper{L"Y",L"FloatProperty Max",4,4,nullptr};
    FProperty lower{L"X",L"FloatProperty Min",0,4,&upper};
    UScriptStruct limits{L"Vector2f",8,&lower};
    FBoolProperty lag{{L"bEnableHorizontalLag",L"BoolProperty Lag",offsetof(Shot,flags),1,nullptr},2};
    FProperty fov{L"FOVModifyCurves",L"MapProperty Fov",offsetof(Shot,fovCurves),4,&lag};
    FProperty keyType{L"Angle",L"NameProperty Angle",0,8,nullptr};
    FProperty valueType{L"Curve",L"ObjectProperty Curve",0,8,nullptr};
    FMapProperty sideMap{{L"SocketOffsetModifyCurves",L"MapProperty Side",offsetof(Shot,sideCurves),4,&fov},&keyType,&valueType};
    FMapProperty armMap{{L"ArmLengthModifyCurves",L"MapProperty Arm",offsetof(Shot,armCurves),4,&sideMap},&keyType,&valueType};
    FStructProperty pitch{{L"PitchLimit",L"StructProperty Limits",offsetof(Shot,minPitch),8,&armMap},&limits};
    FStructProperty offset{{L"SocketOffset",L"StructProperty Test.SocketOffset",offsetof(Shot,offset),sizeof(Vec),&pitch},&vec};
    FProperty length{L"SpringLength",L"FloatProperty Test.SpringLength",0,4,&offset};
    UScriptStruct shot{L"CameraBasicConfig",sizeof(Shot),&length};
    auto child=[&](const wchar_t* key,int off,FProperty* next){
        return FStructProperty{{key,L"StructProperty Test",off,sizeof(Shot),next},&shot};
    };
    auto combat=child(L"CombatDashCamera",offsetof(Views,combat),nullptr);
    auto sprint=child(L"SprintCamera",offsetof(Views,sprint),&combat);
    auto distant=child(L"DefaultCamera",offsetof(Views,distant),&sprint);
    FProperty split{L"ZoomMidValue",L"FloatProperty ZoomMidValue",offsetof(Zoom,split),4,nullptr};
    auto mid=child(L"MidCamera",offsetof(Zoom,middle),&split);
    auto first=child(L"CloseCamera",offsetof(Zoom,first),&mid);
    FBoolProperty enabled{{L"bZoomEnabled",L"BoolProperty Enabled",0,1,&first}};
    UScriptStruct wheel{L"SPZoomInputEntryPointExtConfig",sizeof(Zoom),&enabled};
    FStructProperty zoom{{L"ZoomCfg",L"StructProperty ZoomCfg",0,sizeof(Zoom),&distant},&wheel};
    UScriptStruct explore{L"SPExploreCameraStateEntryPointConfigStruct",sizeof(Views),&zoom};
    UScriptStruct instance{L"InstancedStruct",16,nullptr};
    FStructProperty entry{{L"EPConfig_V2",L"StructProperty EPConfigs",0,16,nullptr},&instance};
    Views v{{true,{50,{1,2,3},-60,35},{140,{2,2,4},-60,35}},{260,{6,48,7},-60,35},
            {300,{9,30,10},-60,35},{200,{1,23,4},-60,35}};
    Instance item{&explore,reinterpret_cast<Byte*>(&v)};
    auto call=[&](int target){return apply(&entry,reinterpret_cast<Byte*>(&item),&explore,target);};
#ifdef CAMERA_CURVE_TYPES
    // In this fixture curves are integer stand-ins, never a real UE map.
    // Reinstating only scalar presets cannot reproduce the original output.
    const auto original=v;
#ifdef CAMERA_FLIGHT
    const auto report=defaultsFor(&entry,reinterpret_cast<Byte*>(&item));
    assert(report.find("explore enabled=1 split=0.5 close=50 xyz=1,2,3")!=std::string::npos);
    assert(report.find("default=260 xyz=6,48,7")!=std::string::npos);
    assert(std::memcmp(&v,&original,sizeof v)==0);
#ifdef _WIN32
    HANDLE request=CreateFileW(L"test-baseline.once",GENERIC_WRITE,0,nullptr,CREATE_NEW,FILE_ATTRIBUTE_NORMAL,nullptr);
    assert(request!=INVALID_HANDLE_VALUE);
    DWORD written=0;
    assert(WriteFile(request,requestText,sizeof requestText-1,&written,nullptr) && written==sizeof requestText-1);
    CloseHandle(request);
    assert(consumeRequest()=="baseline" && consumeRequest()=="normal");
#endif
    std::cout<<"Baseline preset readback, no mutation and single-use marker passed\n";
#endif
    auto info=call(800);
    assert(info.find("ArmLengthModifyCurves=NameProperty->ObjectProperty")!=std::string::npos);
    assert(info.find("SocketOffsetModifyCurves=NameProperty->ObjectProperty")!=std::string::npos);
    Speed stationary{};
    const double stock=render(original,1,stationary,0);
    v.distant.length=original.distant.length;
    v.distant.offset=original.distant.offset;
    v.zoom.split=original.zoom.split;
    assert(render(v,1,stationary,0)!=stock);
    v=original;
    assert(render(v,1,stationary,0)==stock);
    std::cout<<"Off simulation: scalar restore differs, full synthetic profile matches\n";
#endif
    for(int t : {800,760,40,120,400,800}) {
        auto result=call(t);
        assert(result.starts_with("explore pitch=1 movement=1") && result.ends_with("split=1"));
        for(auto* c:{&v.zoom.first,&v.zoom.middle,&v.distant}) {
            assert(c->length==t && !c->armCurves && !c->sideCurves);
            assert(c->fovCurves==2 && c->flags==0x91);
        }
        assert(v.combat.armCurves==1 && v.combat.flags==0x93);
        assert(v.zoom.first.offset.y==0 && v.zoom.middle.offset.y==0 && v.distant.offset.y==0);
        assert(v.distant.offset.x==6 && v.distant.offset.z==7 && v.distant.minPitch==-89 && v.distant.maxPitch==89);
        assert(v.sprint.length==t && v.sprint.offset.y==0 && v.combat.length==200 && v.combat.offset.y==23);
        auto copy=v;call(t);assert(!std::memcmp(&v,&copy,sizeof v));
    }
    assert(v.distant.length==800);
    FBoolProperty speedFlag{{L"bEnableSpeedModify",L"BoolProperty Speed",offsetof(Speed,flags),1,nullptr},4};
    FProperty ratio{L"SpeedModifyBlendRatio",L"FloatProperty Ratio",offsetof(Speed,ratio),4,&speedFlag};
    auto speedCam=child(L"DefaultCamera",offsetof(Speed,distant),&ratio);
    auto speedZoom=zoom;speedZoom.next=&speedCam;
    UScriptStruct speedType{L"SPCameraSpeedModifyEntryPointConfigStruct",sizeof(Speed),&speedZoom};
    Speed speed{v.zoom,{290,{7,70,15},-50,25},1,0xF5};
    v.zoom.split=0.5f;v.distant.armCurves=1;
    assert(render(v,1,speed,0)==230 && render(v,1,speed,701)==290);
    auto exploreItem=item;
    item={&speedType,reinterpret_cast<Byte*>(&speed)};
    speedFlag.category=L"IntProperty Speed";
    assert(call(800).starts_with("skip") && speed.flags==0xF5);
    speedFlag.category=L"BoolProperty Speed";
    speedType.name=L"SPCombatCameraSpeedModifyEntryPointConfigStruct";
    assert(call(800)=="other" && speed.flags==0xF5);
    speedType.name=L"SPCameraSpeedModifyEntryPointConfigStruct";
    assert(call(800).starts_with("speed switched off presets=3") && speed.flags==0xF1);
    assert(call(800).starts_with("speed off presets=3") && speed.flags==0xF1 && speed.ratio==1);
    assert(speed.distant.length==800 && speed.distant.offset.y==0);
    assert(speed.distant.offset.x==7 && speed.distant.offset.z==15);
    auto speedItem=item;
    item=exploreItem;
#ifdef CAMERA_FIRST_PERSON
    auto shift=[&](int t,int yOffset){return apply(&entry,reinterpret_cast<Byte*>(&item),&explore,t,yOffset);};
    for(auto [t,lateral] : {std::pair{800,70},{40,10},{1,0},{40,10},{800,0}}){
        assert(shift(t,lateral).starts_with("explore"));
        for(auto* c:{&v.zoom.first,&v.zoom.middle,&v.distant,&v.sprint})
            assert(c->length==t && c->offset.y==lateral);
        item=speedItem;
        assert(shift(t,lateral).starts_with("speed off"));
        for(auto* c:{&speed.zoom.first,&speed.zoom.middle,&speed.distant})
            assert(c->length==t && c->offset.y==lateral);
        item=exploreItem;
    }
    assert(shift(800,71).starts_with("skip") && shift(1,1).starts_with("skip") && shift(40,11).starts_with("skip"));
    assert(v.distant.length==800 && v.distant.offset.y==0);
    for (int t : {40,1,1,40,800}) {
        assert(call(t).starts_with("explore"));
        assert(v.zoom.first.length==t && v.zoom.middle.length==t && v.distant.length==t);
        assert(v.sprint.length==t && v.combat.length==200 && v.distant.offset.z==7);
        item=speedItem;
        assert(call(t).starts_with("speed off presets=3") && speed.distant.length==t);
        item=exploreItem;
        assert(render(v,0.5,speed,701)==t);
    }
#ifdef CAMERA_MOUNT
    auto mounted=[&](int t,int h){return apply(&entry,reinterpret_cast<Byte*>(&item),&explore,t,0,h);};
    assert(mounted(400,55).starts_with("skip") && mounted(1,100).starts_with("skip"));
    for(int h:{35,55,55,75,35}){
        assert(mounted(1,h).starts_with("explore"));
        assert(v.distant.offset.x==66 && v.distant.offset.z==7+h);
        assert(v.zoom.first.offset.x==61 && v.zoom.middle.offset.z==4+h);
        assert(v.combat.offset.z==4 && v.sprint.offset.z==10);
        item=speedItem;
        assert(mounted(1,h).starts_with("speed off presets=3"));
        assert(speed.distant.offset.x==67 && speed.distant.offset.z==15+h);
        item=exploreItem;
    }
#ifdef CAMERA_FLIGHT
    auto tilt=[&](int h,int down,int rear){
        return apply(&entry,reinterpret_cast<Byte*>(&item),&explore,1,0,h,{},down,rear);
    };
    assert(tilt(75,90,0).starts_with("skip") && tilt(75,0,45).starts_with("skip"));
    assert(tilt(0,-25,0).starts_with("skip") && tilt(75,-90,0).starts_with("skip"));
    // Reconstruct the camera in world space with the observed moving and
    // idle offsets, then check every supported pitch and a complete orbit.
    for(int baseline : {-30,-25}){
        assert(mounted(480,-1)=="restore only");
        v.distant.offset={0,0,double(baseline)};
        for(int h:{35,55,75}) for(int angle=-89;angle<=89;++angle){
            const auto theta=angle*3.14159265358979323846/180.;
            for(int yaw=0;yaw<=360;yaw+=15){
                const auto a=yaw*3.14159265358979323846/180.;
                const int rear=std::max(0,int(std::round(-44*std::cos(a))));
                assert(tilt(h,angle,rear).starts_with("explore"));
                const auto localForward=v.distant.offset.x-1,zv=v.distant.offset.z;
                const auto above=107+zv*std::cos(theta)-localForward*std::sin(theta);
                const auto ahead=42*std::cos(a)+localForward*std::cos(theta)+zv*std::sin(theta);
                assert(std::abs(above-(107+h+baseline))<0.001 && above>=95 && above<=218);
                assert(ahead>=58.4 && ahead<=102 && v.distant.offset.y==0);
                assert(v.distant.length==1 && v.combat.offset.z==4);
            }
        }
        assert(mounted(480,-1)=="restore only");
        assert(v.distant.offset.x==0 && v.distant.offset.z==baseline);
    }
    for(int baseline : {-19,-20,-35}){
        v.distant.offset={0,0,double(baseline)};
        assert(tilt(bodyLift,75,44).starts_with("skip"));
        assert(tilt(bodyLift,75,35).starts_with("skip"));
        assert(tilt(bodyLift,35,1).starts_with("skip"));
        assert(mounted(40,bodyLift).starts_with("skip"));
        for(int angle=-89;angle<=89;++angle){
            assert(tilt(bodyLift,angle,0).starts_with("explore"));
            const auto theta=angle*3.14159265358979323846/180.;
            for(auto* shotAt:{&v.zoom.first,&v.zoom.middle,&v.distant}){
                const auto dx=shotAt->offset.x-1,dz=shotAt->offset.z;
                const auto ahead=dx*std::cos(theta)+dz*std::sin(theta);
                const auto above=dz*std::cos(theta)-dx*std::sin(theta);
                assert(ahead>=19.99 && ahead<=24.01 && std::abs(above-6.)<0.002);
                if(angle>=88 || angle<=35)assert(ahead<20.01);
                if(angle==60)assert(ahead>23.99);
                assert(shotAt->offset.y==0);
            }
        }
        for(int angle:{36,58,65,75,89}){
            const auto theta=angle*3.14159265358979323846/180.;
            for(int advance:{0,6,14,18,22,28,34,22,14,6,0}){
                assert(tilt(bodyLift,angle,advance).starts_with("explore"));
                for(auto* shotAt:{&v.zoom.first,&v.zoom.middle,&v.distant}){
                    const auto dx=shotAt->offset.x-1,dz=shotAt->offset.z;
                    const auto ahead=dx*std::cos(theta)+dz*std::sin(theta);
                    const auto above=dz*std::cos(theta)-dx*std::sin(theta);
                    assert(ahead>=19.99+advance && ahead<=24.01+advance);
                    assert(std::abs(above-6.)<0.002 && shotAt->offset.y==0 && shotAt->length==1);
                }
            }
        }
        assert(tilt(0,0,0).starts_with("explore"));
        assert(v.distant.offset.x==0 && v.distant.offset.z==baseline);
    }
    std::cout<<"Body eye position, sprint lean, steep downward pitch and switching back to Hidden passed\n";
    v.distant.offset={6,0,7};
    assert(mounted(1,35).starts_with("explore"));
    std::cout<<"Rider pitch and rear clearance, all three heights and full orbit passed\n";
#endif
    const auto flagsBeforeRestore=v.zoom.first.flags;
    v.zoom.first.offset.z=17;
    assert(mounted(480,-1)=="restore only");
    assert(v.distant.length==1 && v.distant.offset.x==6 && v.distant.offset.z==7);
    assert(v.zoom.first.flags==flagsBeforeRestore && v.zoom.first.offset.z==17);
    assert(v.zoom.first.offset.x==1 && v.zoom.first.length==1);
    assert(call(800).starts_with("explore"));
    assert(v.zoom.first.offset.z==17 && v.zoom.first.offset.x==1);
    assert(v.distant.offset.x==6 && v.distant.offset.z==7);
    item=speedItem;
    assert(call(800).starts_with("speed off") && speed.distant.offset.x==7 && speed.distant.offset.z==15);
    item=exploreItem;
    z.category=L"IntProperty Z";
    assert(mounted(1,55).starts_with("skip") && v.zoom.first.offset.x==1);
    z.category=L"DoubleProperty Test.Z";
    assert(call(800).starts_with("explore"));
    std::cout<<"Mount view bounds, repeated changes and restoration passed\n";
#endif
    for (int t : {-1,0,2,20,39,801}) assert(call(t).starts_with("skip") && v.distant.length==800);
    v.zoom.first.length=0;
    assert(call(1).starts_with("skip") && v.zoom.first.length==0);
    v.zoom.first.length=800;
#else
    assert(call(1).starts_with("skip") && v.distant.length==800);
#endif
    v.zoom.split=0;
    double previous=0;
    for(int t=40;t<=800;t+=(t<200 ? 20 : 40)) {
        assert(call(t).ends_with("split=1"));
        item=speedItem;
        assert(call(t).starts_with("speed off presets=3"));
        item=exploreItem;
        speed.flags=0xF5;
        for(double motion : {0.,185.,450.,701.,0.})
            for(int step=0;step<=100;++step) {
                double rendered=render(v,step/100.,speed,motion);
                assert(rendered==t && rendered<=800 && rendered>previous);
            }
        speed.flags=0xF1;
        previous=render(v,1,speed,0);
    }
    armMap.category=L"IntProperty Arm";v.distant.armCurves=9;
    assert(call(800).find("unavailable=3")!=std::string::npos && v.distant.armCurves==9);
    armMap.category=L"MapProperty Arm";
    assert(call(800).find("armCurves=1")!=std::string::npos);
    v.zoom.split=2.f;
    assert(call(800).find("split=0")!=std::string::npos && v.zoom.split==2.f);
    v.zoom.split=.9f;
    assert(call(800).ends_with("split=1"));
    v.zoom.enabled=false;assert(call(40).starts_with("skip") && v.distant.length==800);
    v.zoom.enabled=true;v.zoom.middle.length=0;
    assert(call(40).starts_with("skip") && v.distant.length==800);
    v.zoom.middle.length=100; y.offset=32;
    assert(call(40).starts_with("skip") && v.distant.length==800);
    y.offset=8;length.category=L"IntProperty SpringLength";
    assert(call(40).starts_with("skip") && v.distant.length==800);
    length.category=L"FloatProperty SpringLength";
    assert(call(801).starts_with("skip") && call(39).starts_with("skip"));
    UScriptStruct wrapper{L"SPCameraEntryPointConfigData",16,&entry};
    FStructProperty asset{{L"EPConfigs",L"StructProperty EPConfigs",0,16,nullptr},&wrapper};
    assert(apply(&asset,reinterpret_cast<Byte*>(&item),&explore,0).starts_with("skip"));
    assert(apply(&asset,reinterpret_cast<Byte*>(&item),&explore,320).starts_with("explore"));
    assert(v.distant.length==320);
    UScriptStruct run{L"SPSprintCameraStateEntryPointConfigStruct",sizeof(Shot),&length};
    item.type=&run;item.data=reinterpret_cast<Byte*>(&v.combat);
    call(280);assert(v.combat.length==280 && v.combat.offset.y==0);
    run.name=L"SPCombatDashCameraStateEntryPointConfigStruct";
    call(800);assert(v.combat.length==280);
#ifdef CAMERA_FLIGHT
    {
        struct FlightRow { uint8_t id; Shot settings; int next,index; };
        struct CameraMap { InlineMap data; std::byte tail[24]; };
        static_assert(sizeof(CameraMap)==80);
        struct Movement { CameraMap config; };
        UEnum modes{L"ECameraSpecialMovementTypes"};
        FEnumProperty enumKey{{L"State",L"EnumProperty State",0,1,nullptr},&modes};
        FStructProperty mapShot{{L"View",L"StructProperty View",8,sizeof(Shot),nullptr},&shot};
        FMapProperty states{{L"StateConfigMap",L"MapProperty States",0,80,nullptr},&enumKey,&mapShot,
            {8,offsetof(FlightRow,next),offsetof(FlightRow,index),sizeof(FlightRow),sizeof(FlightRow),8}};
        UScriptStruct moves{L"SPSpecialMoveStateEntryPointConfigStruct",sizeof(Movement),&states};
        FlightRow records[]={{5,{260,{0,99,45},-60,35},-1,0},{9,{180,{3,20,1},-20,20},-1,0},
                            {68,{330,{0,85,20},-50,40},-1,0}};
        Movement movement{{{reinterpret_cast<Byte*>(records),3,3,{7,0,0,0},nullptr,3,128,-1,0},{}}};
        auto saved=item;
        item={&moves,reinterpret_cast<Byte*>(&movement)};
        AirSettings options{{32,16},800,0};
        auto change=[&]{return apply(&entry,reinterpret_cast<Byte*>(&item),&explore,1,0,0,options);};
        auto other=records[1].settings;
        assert(defaultsFor(&entry,reinterpret_cast<Byte*>(&item)).find("type=MapProperty size=80 key=EnumProperty")!=std::string::npos);
        assert(records[0].settings.length==260 && records[2].settings.length==330);
        states.size=72;
        assert(change().find("StateConfigMap type=MapProperty size=72")!=std::string::npos);
        assert(records[0].settings.length==260);
        states.size=80;
        states.category=L"ArrayProperty States";
        assert(change().find("StateConfigMap type=ArrayProperty size=80")!=std::string::npos);
        assert(records[0].settings.length==260);
        states.category=L"MapProperty States";
        assert(change().starts_with("flight keys=2 shots=2"));
        assert(records[0].settings.length==800 && records[2].settings.length==800);
        assert(records[0].settings.offset.y==0 && records[2].settings.offset.z==20);
        assert(records[0].settings.armCurves==1 && records[2].settings.fovCurves==2);
        assert(std::memcmp(&other,&records[1].settings,sizeof(Shot))==0);
        options.distance=360;options.side=70;
        assert(change().starts_with("flight keys=2 shots=2"));
        assert(records[2].settings.length==360 && records[2].settings.offset.y==70);
        options.distance=240;options.side=0;
        modes.name=L"EUnrelated";assert(change().starts_with("flight skip"));
        modes.name=L"ECameraSpecialMovementTypes";movement.config.data.freeCount=1;
        assert(change().starts_with("flight skip"));movement.config.data.freeCount=0;
        states.layout.hashIndex=0;
        assert(change().starts_with("flight skip") && records[2].settings.length==360);
        states.layout.hashIndex=offsetof(FlightRow,index);
        records[1].id=5;assert(change().starts_with("flight skip"));records[1].id=9;
        options.bits[0]=options.bits[1]=0;
        assert(change().starts_with("flight keys=0 shots=0") && records[2].settings.length==360);
        item=saved;

        // Test the array form seen on Global. Entries shared with unrelated
        // movements, enum lookalikes and invalid counts must stay untouched.
        struct Group {ListHeader ids;Shot config;};
        alignas(8) uint8_t flightIds[]={5,68},mixedIds[]={5,9};
        Group groups[]={{{reinterpret_cast<Byte*>(flightIds),2,2},other},
                        {{reinterpret_cast<Byte*>(mixedIds),2,2},other}};
        auto config=child(L"Settings",offsetof(Group,config),nullptr);
        FArrayProperty groupProp{{L"TypeGroup",L"ArrayProperty Group",0,16,&config},&enumKey};
        UScriptStruct groupType{L"SpecialMoveCameraStateConfig",sizeof(Group),&groupProp};
        FStructProperty groupInner{{L"State",L"StructProperty State",0,sizeof(Group),nullptr},&groupType};
        FArrayProperty array{{L"StateConfigMap",L"ArrayProperty Map",0,16,nullptr},&groupInner};
        UScriptStruct arrayMoves{moves.name,16,&array};
        ListHeader list{reinterpret_cast<Byte*>(groups),2,2};
        item={&arrayMoves,reinterpret_cast<Byte*>(&list)};
        options={{32,16},780,15};
        assert(change().starts_with("flight array groups=1 shots=1"));
        assert(groups[0].config.length==780 && groups[0].config.offset.y==15);
        assert(std::memcmp(&other,&groups[1].config,sizeof(Shot))==0);
        list.capacity=1;
        assert(change().starts_with("flight skip array"));
        list.capacity=2;
        modes.name=L"Unrelated";
        assert(change().starts_with("flight array groups=0 shots=0"));
        modes.name=L"ECameraSpecialMovementTypes";

        // Alternate layouts can nest overrides under StateConfig. Use nonzero,
        // unrelated enum values and preserve all other flags, axes and FOV.
        struct Bone { float length;Vec offset;uint8_t flags;float fov; };
        struct State { uint8_t mode;Bone bone;};
        struct Motion { ListHeader types; State state; };
        FBoolProperty socketOn{{L"bSocketOffsetOverride",L"BoolProperty Socket",offsetof(Bone,flags),1,nullptr},8};
        FBoolProperty armOn{{L"bSpringArmLengthOverride",L"BoolProperty Arm",offsetof(Bone,flags),1,&socketOn},4};
        FStructProperty socketField{{L"SocketOffset",L"StructProperty Socket",offsetof(Bone,offset),sizeof(Vec),&armOn},&vec};
        FProperty boneLength{L"SpringArmLength",L"FloatProperty Length",0,4,&socketField};
        UScriptStruct boneType{L"SPCameraBoneOverrideConfig",sizeof(Bone),&boneLength};
        {
            struct Core {Bone origin,goal,desired;};
            Core frame{};
            auto* bytes=reinterpret_cast<Byte*>(&frame);
            UScriptStruct infoType{L"SPCameraBoneInfo",sizeof(Bone),&boneLength};
            FStructProperty desired{{L"DesiredCameraBoneInfo",L"StructProperty Desired",offsetof(Core,desired),sizeof(Bone),nullptr},&infoType};
            FStructProperty goal{{L"TargetCameraBoneInfo",L"StructProperty Goal",offsetof(Core,goal),sizeof(Bone),nullptr},&infoType};
            FStructProperty origin{{L"OriginCameraBoneInfo",L"StructProperty Origin",0,sizeof(Bone),&goal},&infoType};
            UScriptStruct coreType{L"SPCameraCoreModule",sizeof(Core),&origin};
            FStructProperty module{{L"CoreModule",L"StructProperty Core",0,sizeof(Core),nullptr},&coreType};
            assert(boostSchema(&module,bytes).starts_with("input=TargetCameraBoneInfo "));
            goal.next=&desired;
            assert(!boostSchema(&module,bytes).starts_with("input="));
            origin.next=&desired;
            assert(boostSchema(&module,bytes).starts_with("input=DesiredCameraBoneInfo "));
            desired.value=&boneType;
            assert(!boostSchema(&module,bytes).starts_with("input="));
            desired.value=&infoType;desired.offset=0;
            assert(!boostSchema(&module,bytes).starts_with("input="));
            assert(boostSchema(&module,nullptr)=="no core struct");
        }
        FStructProperty boneProp{{L"BoneOverrideConfig",L"StructProperty Bone",offsetof(State,bone),sizeof(Bone),nullptr},&boneType};
        UEnum modes2{L"ESPCameraStateOverrideConfigMode"};
        FEnumProperty modeProp{{L"Mode",L"EnumProperty Mode",0,1,&boneProp},&modes2};
        UScriptStruct stateType{L"SPCameraStateOverrideConfig",sizeof(State),&modeProp};
        FStructProperty stateProp{{L"StateConfig",L"StructProperty State",offsetof(Motion,state),sizeof(State),nullptr},&stateType};
        groupProp.next=&stateProp;
        groupType.size=sizeof(Motion);groupInner.size=sizeof(Motion);
        Motion nested[]={ {groups[0].ids,{9,{330,{2,100,20},0xAC,115}}},
                           {groups[0].ids,{4,{70,{3,20,17},0xAC,25}}},
                           {groups[1].ids,{9,{330,{1,80,40},0xAC,90}}} };
        list={reinterpret_cast<Byte*>(nested),3,3};
        options={{32,16},800,0,0,3,9,4};
        assert(change().starts_with("flight array groups=2 shots=2"));
        auto& sprintShot=nested[0].state.bone;
        auto& extra=nested[1].state.bone;
        assert(sprintShot.length==800 && sprintShot.offset.y==0 && sprintShot.offset.z==20 &&
               sprintShot.fov==115 && sprintShot.flags==0xAC && sprintShot.offset.x==2);
        assert(extra.length==0 && extra.offset.y==0 && extra.fov==25);
        assert(nested[2].state.bone.length==330 && nested[2].state.bone.offset.y==80);
        options.distance=440;options.side=70;
        assert(change().starts_with("flight array groups=2 shots=2"));
        assert(sprintShot.length==440 && sprintShot.offset.y==70 && extra.length==0 && extra.offset.y==0);
        sprintShot.flags=0xA0;options.distance=320;options.side=25;
        assert(change().starts_with("flight array groups=2 shots=1"));
        assert(sprintShot.length==440 && sprintShot.offset.y==70);
        sprintShot.flags=0xAC;
        modes2.name=L"UnrecognizedMode";
        assert(change().starts_with("flight array groups=2 shots=0") && sprintShot.length==440);
        UEnum socketEnum{L"ESocketOffsetControlMode"};
        FEnumProperty socketMode{{L"SocketControlMode",L"EnumProperty Mode",offsetof(Shot,mode),1,&length},&socketEnum};
        // Global session values (movement=1, yaw/pitch=0). Test each
        // reflected enum width with sentinels on both sides.
        for(int width:{1,2,4}){
            uint32_t data[3]{0x55555555u,1,0xaaaaaaaaU};
            FEnumProperty prop{{L"SocketControlMode",L"EnumProperty Mode",4,width,nullptr},&socketEnum};
            UScriptStruct def{L"CameraBasicConfig",sizeof(data),&prop};
            Record record{&def,reinterpret_cast<Byte*>(data)};
            auto settings=options;settings.motion=1;settings.angles=0;settings.socketModes=3;
            std::string socketReport;
            assert(steadyFlight(record,settings,&socketReport) && data[1]==0);
            assert(socketReport.find("ESocketOffsetControlMode/")!=std::string::npos);
            data[1]=7;
            assert(!steadyFlight(record,settings) && data[1]==7);
            if(width>1){
                data[1]=257;
                assert(!steadyFlight(record,settings) && data[1]==257);
            }
            data[1]=1;socketEnum.name=L"Unrecognized";
            assert(!steadyFlight(record,settings) && data[1]==1);
            socketEnum.name=L"ESocketOffsetControlMode";
            assert(data[0]==0x55555555u && data[2]==0xaaaaaaaaU);
        }
        shot.first=&socketMode;
        Views fly{};
        fly.zoom.split=.3f;
        fly.zoom.first=fly.zoom.middle={280,{0,100,30},-65,45};
        fly.distant={260,{0,100,45},-65,45};
        // Replay the nested profiles seen in V6.7.1. All three groups
        // were identified but no settings in them were reached.
        struct FlightProfile {ListHeader ids; Views profile;};
        UScriptStruct profileType{L"SPExploreCameraStateConfig",sizeof(Views),&zoom};
        FStructProperty stateCfg{{L"StateConfig",L"StructProperty FlightProfile",offsetof(FlightProfile,profile),sizeof(Views),nullptr},&profileType};
        groupProp.next=&stateCfg;
        groupType.size=sizeof(FlightProfile);groupInner.size=sizeof(FlightProfile);
        FlightProfile sky[]={{groups[0].ids,fly},{groups[0].ids,fly},{groups[0].ids,fly},{groups[1].ids,fly}};
        list={reinterpret_cast<Byte*>(sky),4,4};
        alignas(8) uint8_t sprintIds[]={68,69};
        sky[1].ids={reinterpret_cast<Byte*>(sprintIds),2,2};
        options.bits[1]=48;
        options.sprintStart=69;options.sprintLoop=68;
        sky[1].profile.distant={330,{0,100,20},-65,45};
        sky[1].profile.distant.mode=2;
        sky[2].profile.zoom.enabled=true;
        const auto mixed=sky[3].profile;
        options.socketModes=13;
        for(int chosen:{200,800,520,200,760,800}){
            options.distance=chosen; options.side=chosen==520?70:0;
            const auto update=change();
            assert(update.starts_with("flight array groups=3 shots=9"));
            assert(update.find("boostZoom=")!=std::string::npos);
            assert(!sky[0].profile.zoom.enabled && sky[1].profile.zoom.enabled);
            assert(sky[2].profile.zoom.enabled && !sky[3].profile.zoom.enabled);
            assert(sky[1].profile.zoom.split==.3f);
            for(double input:{0.,.21,.5,1.}){
                assert(render(sky[1].profile,input,Speed{},0)==chosen);
            }
            for(int i=0;i<3;i++){
                auto& view=sky[i].profile;
                for(auto* setting:{&view.distant,&view.zoom.first,&view.zoom.middle}){
                    assert(setting->length==chosen && setting->offset.y==options.side && setting->mode==3);
                    assert(setting->fovCurves==2 && !setting->sideCurves && !setting->armCurves);
                    assert((setting->flags&2)==0);
                }
                assert(view.distant.offset.z==(i==1?20:45));
            }
            assert(sky[3].profile.distant.length==mixed.distant.length && sky[3].profile.distant.offset.y==100);
            assert(sky[3].profile.distant.mode==mixed.distant.mode && sky[3].profile.distant.armCurves==1);
        }
        // A disabled, incomplete or unrecognized ladder must stay disabled.
        auto& boost=sky[1].profile.zoom;
        boost.enabled=false;boost.first.length=0;
        assert(change().find("boostZoom=incomplete")!=std::string::npos && !boost.enabled);
        boost.first.length=800;boost.split=-1;
        assert(change().find("boostZoom=incomplete")!=std::string::npos && !boost.enabled);
        boost.split=.3f;options.sprintStart=-1;
        assert(change().find("boostZoom=")==std::string::npos && !boost.enabled);
        options.sprintStart=69;
        assert(change().find("boostZoom=enabled")!=std::string::npos && boost.enabled);
        assert(change().find("boostZoom=active")!=std::string::npos);
        // Model a boost that holds its entry zoom until the movement
        // entry recalculates. A mixed array must never inherit this flag.
        {
            struct Continuous { ListHeader rows; uint8_t flags; };
            Continuous live{list,0xA1};
            FBoolProperty refresh{{L"bCalculatedOverTime",L"BoolProperty Continuous",
                offsetof(Continuous,flags),1,nullptr},4};
            UScriptStruct owned{moves.name,sizeof(Continuous),&array};
            array.next=&refresh;
            item={&owned,reinterpret_cast<Byte*>(&live)};
            assert(change().find("boostRefresh=shared")!=std::string::npos && live.flags==0xA1);
            live.rows.count=3;
            boost.first.length=0;boost.enabled=false;
            assert(change().find("boostRefresh=incomplete")!=std::string::npos && live.flags==0xA1);
            boost.first.length=800;
            refresh.offset=4;
            assert(change().find("boostRefresh=layout")!=std::string::npos && live.flags==0xA1);
            refresh.offset=offsetof(Continuous,flags);
            refresh.category=L"ByteProperty Wrong";
            assert(change().find("boostRefresh=unavailable")!=std::string::npos && live.flags==0xA1);
            refresh.category=L"BoolProperty Continuous";
            options.sprintStart=-1;
            assert(change().find("boostRefresh=")==std::string::npos && live.flags==0xA1);
            options.sprintStart=69;
            int heldArm=800;
            for(int desired:{200,800,440,200,640,800}){
                options.distance=desired;
                const bool firstUpdate=live.flags==0xA1;
                const auto refreshResult=change();
                assert(refreshResult.find(firstUpdate?"boostRefresh=enabled":"boostRefresh=active")!=std::string::npos);
                assert(live.flags==0xA5);
                const double armNow=(live.flags&4)?render(sky[1].profile,.41,Speed{},0):heldArm;
                assert(armNow==desired && sky[1].profile.distant.offset.z==20);
                heldArm=desired;
            }
            struct Leading { uint8_t flags; ListHeader rows; };
            Leading before{0xA1,list};
            owned.size=sizeof(Leading);
            array.offset=offsetof(Leading,rows);
            refresh.offset=offsetof(Leading,flags);
            item={&owned,reinterpret_cast<Byte*>(&before)};
            curveWatch.collection=2;flightRefresh.airborne=true;
            assert(change().find("boostRefresh=shared")!=std::string::npos && before.flags==0xA1);
            alignas(8) uint8_t otherIds[]={9};
            sky[3].ids={reinterpret_cast<Byte*>(otherIds),1,1};
            curveWatch.collection=1;
            assert(change().find("boostRefresh=shared")!=std::string::npos && before.flags==0xA1);
            curveWatch.collection=2;
            assert(change().find("boostRefresh=scoped-on")!=std::string::npos && before.flags==0xA5);
            options.distance=200;
            auto firstScroll=change();
            assert(firstScroll.find("boostRefresh=scoped ")!=std::string::npos);
            assert(firstScroll.find("boostPreset=800/800/800 requested=200")!=std::string::npos);
            assert(change().find("boostPreset=200/200/200 requested=200")!=std::string::npos);
            options.distance=800;
            assert(change().find("boostPreset=200/200/200 requested=800")!=std::string::npos);
            flightRefresh.airborne=false;
            assert(change().find("boostRefresh=released")!=std::string::npos && before.flags==0xA1);
            before.flags=0xA5;
            assert(change().find("boostRefresh=active")!=std::string::npos && before.flags==0xA5);
            before.flags=0xA1;
            // The V6.12 log listed 4 rows but only 3 groups. Check both
            // valid representations of [] and a corrupt or unavailable row.
            const auto prior=sky[3].profile;
            for(int emptyIndex:{0,1,2,3}){
                sky[3].ids={};
                std::swap(sky[emptyIndex],sky[3]);
                const auto rowName="row"+std::to_string(emptyIndex+1)+"=struct.SPExploreCameraStateConfig";
                curveWatch.collection=1;flightRefresh.airborne=true;
                assert(change().find("boostRefresh=shared")!=std::string::npos && before.flags==0xA1);
                curveWatch.collection=2;flightRefresh.airborne=false;
                assert(change().find("boostRefresh=shared")!=std::string::npos && before.flags==0xA1);
                flightRefresh.airborne=true;
                auto result=change();
                assert(result.find("boostRefresh=scoped-on")!=std::string::npos && before.flags==0xA5);
                assert(result.find("[empty:0/0]")!=std::string::npos && result.find(rowName)!=std::string::npos);
                for(int desired:{800,200,560,800,200}){
                    options.distance=desired;
                    assert(change().find("boostRefresh=scoped ")!=std::string::npos);
                    for(int i=0;i<4;++i)if(i!=emptyIndex){
                        assert(sky[i].profile.distant.length==desired && sky[i].profile.zoom.middle.length==desired);
                        assert(sky[i].profile.zoom.first.length==desired);
                    }
                    assert(std::memcmp(&sky[emptyIndex].profile,&prior,sizeof(Views))==0);
                }
                before.flags=0xA1;
                assert(change().find("boostRefresh=scoped-renewed")!=std::string::npos && before.flags==0xA5);
                flightRefresh.airborne=false;
                assert(change().find("boostRefresh=released")!=std::string::npos && before.flags==0xA1);
                std::swap(sky[emptyIndex],sky[3]);
            }
            flightRefresh.airborne=true;
            for(auto bad:{ListHeader{nullptr,1,1},ListHeader{nullptr,0,1},ListHeader{nullptr,-1,0},
                    ListHeader{reinterpret_cast<Byte*>(otherIds),0,0},ListHeader{reinterpret_cast<Byte*>(otherIds),0,4100}}){
                sky[3].ids=bad;
                auto result=change();
                assert(result.find("boostRefresh=shared")!=std::string::npos && before.flags==0xA1);
                assert(result.find("[invalid:")!=std::string::npos);
            }
            sky[3].ids={reinterpret_cast<Byte*>(otherIds),0,1};
            options.distance=800;
            assert(change().find("boostRefresh=scoped-on")!=std::string::npos && before.flags==0xA5);
            flightRefresh.airborne=false;
            assert(change().find("boostRefresh=released")!=std::string::npos && before.flags==0xA1);
            std::cout<<"Empty group in all four positions, scoped renewal and invalid lists passed\n";
            // The fourth entry has no keys. Restoring a mount should put
            // all nine shots and the flags back, leaving this entry alone.
            {
                curveWatch=CurveWatch{};curveWatch.collection=2;
                footUndo=FootUndo{};footUndo.tracking=true;
                sky[3].ids={};options.distance=200;
                sky[1].profile.zoom.enabled=false;
                sky[1].profile.distant.mode=2;
                sky[1].profile.distant.offset.y=57;
                sky[1].profile.distant.length=331;
                sky[1].profile.distant.flags|=2;
                const auto blank=sky[3].profile;
                flightRefresh.airborne=true;
                const auto starting=change();
                assert(starting.find("boostRefresh=scoped-on")!=std::string::npos);
                assert(!footUndo.reason && footUndo.saved.size()==1 && before.flags==0xA5);
                assert(sky[1].profile.distant.mode==3 && sky[1].profile.distant.length==200);
                std::vector<FootUndo::Present> profiles={{{&owned,reinterpret_cast<Byte*>(&before)},2}};
                std::swap(sprintIds[0],sprintIds[1]);
                assert(footUndo.restore(profiles,1)=="restart preset changed");
                assert(sky[1].profile.distant.length==200);
                std::swap(sprintIds[0],sprintIds[1]);
                assert(footUndo.restore(profiles,1).starts_with("restored fields="));
                assert(before.flags==0xA1 && sky[1].profile.distant.mode==2);
                assert(sky[1].profile.distant.length==331 && sky[1].profile.distant.offset.y==57);
                assert((sky[1].profile.distant.flags&2) && !sky[1].profile.zoom.enabled);
                assert(std::memcmp(&blank,&sky[3].profile,sizeof(Views))==0);
                flightRefresh=FlightRefresh{};curveWatch=CurveWatch{};
                std::cout<<"Mount flight: nine shots, speed flag, socket enum, changed keys and empty row passed\n";
            }
            sky[3].ids=groups[1].ids;
            curveWatch.collection=0;array.offset=0;
            array.next=nullptr;
            item={&arrayMoves,reinterpret_cast<Byte*>(&list)};
            std::cout<<"Flight-only recalculation, latched boost replay and shared flag protection passed\n";
        }
        sky[1].profile.distant.length=0;sky[2].profile.zoom.first.length=0;
        options.distance=320;
        assert(change().starts_with("flight array groups=3 shots=3"));
        assert(sky[1].profile.zoom.first.length==800 && sky[2].profile.distant.length==800);
        profileType.name=L"Unrelated";
        assert(change().starts_with("flight array groups=3 shots=0"));
        options.distance=780;options.side=15;options.socketModes=0;
        std::cout<<"Nested flight, mixed groups, fast zoom, side, lag and FOV checks passed\n";
        item={&explore,reinterpret_cast<Byte*>(&fly)};
        fly.distant.mode=0;fly.zoom.first.mode=0;fly.zoom.middle.mode=21;
        options.distance=780;options.side=15;
        assert(change().starts_with("flight mount preset shots=3 steady=2"));
        assert(fly.distant.mode==3 && fly.zoom.first.mode==3 && fly.zoom.middle.mode==21);
        assert(fly.distant.length==780 && fly.zoom.first.offset.y==15 && fly.distant.offset.z==45);
        options.distance=320;
        assert(change().starts_with("flight mount preset shots=3 steady=2") && fly.zoom.middle.length==320);
        fly.distant.length=200;
        assert(change()=="flight skip preset changed" && fly.distant.length==200);
        fly.zoom.middle.offset.z=37;
        assert(change()=="skip zoom disabled");

        shot.first=&length;
        struct Key {float pos,arm,untouched;};
        Key frames[]={{0,180,51},{1,420,82}};
        FProperty spring{L"DefaultSpringLength",L"FloatProperty DefaultSpringLength",0,4,nullptr};
        UScriptStruct battleCfg{L"InBattleCameraBasicConfig",8,&spring};
        FStructProperty cfg{{L"CameraCfg",L"StructProperty Config",4,8,nullptr},&battleCfg};
        UScriptStruct frameType{L"InBattleCameraKeyPoint",sizeof(Key),&cfg};
        FStructProperty frameInner{{L"Key",L"StructProperty Key",0,sizeof(Key),nullptr},&frameType};
        FArrayProperty keys{{L"KeyPoints",L"ArrayProperty Points",0,16,nullptr},&frameInner};
        UScriptStruct battleRoot{L"SPInBattleCameraStateEntryPointConfigStruct",16,&keys};
        list={reinterpret_cast<Byte*>(frames),2,2};
        item={&battleRoot,reinterpret_cast<Byte*>(&list)};
        auto fight=[&](int chosen){
            return apply(&entry,reinterpret_cast<Byte*>(&item),&explore,320,0,0,{},0,0,chosen);
        };
        assert(fight(0).starts_with("battle ready") && frames[1].arm==420);
        assert(fight(800).starts_with("battle selected") && frames[1].arm==800);
        assert(fight(260).starts_with("battle selected") && frames[0].arm==260);
        assert(fight(0).starts_with("battle restored") && frames[0].arm==180 && frames[1].arm==420);
        assert(fight(1).starts_with("battle skip") && frames[0].arm==180);
        frames[1].arm=0;
        assert(fight(520).starts_with("battle skip") && frames[0].arm==180);
        frames[1].arm=420;
        assert(fight(520).starts_with("battle selected"));
        frames[1].arm=399;
        assert(fight(0)=="battle skip modified keys" && frames[0].arm==180 && frames[1].arm==399);
        assert(frames[0].untouched==51 && frames[1].untouched==82);
        assert(fight(660).starts_with("battle selected"));
        frames[1].arm=0;
        assert(fight(0)=="battle skip modified keys" && frames[0].arm==180 && frames[1].arm==0);
        assert(fight(760).starts_with("battle skip invalid arm") && frames[0].arm==180);
        frames[1].arm=420;
        assert(fight(660).starts_with("battle selected"));
        Key replacement[]={{0,215,51},{1,490,82}};
        list.data=reinterpret_cast<Byte*>(replacement);
        assert(fight(0).starts_with("battle ready") && replacement[0].arm==215);
        assert(fight(280).starts_with("battle selected") && replacement[0].arm==280);
        assert(fight(0).starts_with("battle restored") && replacement[1].arm==490);
        assert(frames[0].arm==660 && frames[1].arm==660); // No writes via an obsolete pointer.
        list.count=65;
        assert(fight(240).starts_with("battle skip"));
        item=saved;
        std::cout<<"Battle keyframe edits, restore, selective flight arrays and mount preset passed\n";

        // A detached object may be collected. Observing one cannot keep it alive.
        UObject curve;
        struct Binding { float angle; UObject* ref; int next,index; };
        Binding pair{1,&curve,-1,0};
        CameraMap m{{reinterpret_cast<Byte*>(&pair),1,1,{1,0,0,0},nullptr,1,128,-1,0},{}};
        FProperty angle{L"Angle",L"FloatProperty Angle",0,4,nullptr};
        FObjectPropertyBase ref{{L"Curve",L"ObjectProperty Curve",8,8,nullptr}};
        FMapProperty bindings{{L"ArmLengthModifyCurves",L"MapProperty Curves",0,80,nullptr},&angle,&ref,
                               {8,16,20,24,24,8}};
        CurveWatch watch;
        watch.inspect(&bindings,&m);watch.inspect(&bindings,&m);
        assert(watch.report()==" curvesWatched=1 expired=0 unverified=0 bindingsSeen=2 namedLinks=1 renewedLinks=0");
        CameraMap another=m;
        CurveWatch audit;
        audit.beginScan();
        audit.collection=1;audit.inspect(&bindings,&m);
        audit.collection=2;audit.inspect(&bindings,&another);
        assert(audit.audit().starts_with("curve links=2 present=2 resolved=2 conflicts=0 unverified=0 asset=1/1 player=1/1 system=0/0 absent=0"));
        audit.beginScan();
        audit.collection=4;audit.visit(&bindings,&m);
        assert(audit.audit().find("present=1 resolved=0")!=std::string::npos);
        assert(audit.audit().find("scopeChanged=1")!=std::string::npos);
        audit.beginScan();
        audit.collection=2;
        audit.visit(&bindings,&another);
        assert(audit.audit().starts_with("curve links=2 present=1 resolved=1"));
        assert(audit.audit().find("asset=0/1 player=1/1 system=0/0 absent=1 expiredAbsent=0 expiredHere=0")!=std::string::npos);
        curve.live=false;
        assert(audit.audit().starts_with("curve links=2 present=1 resolved=0"));
        assert(audit.audit().find("expiredAbsent=1 expiredHere=1")!=std::string::npos);
        audit.collection=1;
        audit.visit(&bindings,&m);
        assert(audit.audit().starts_with("curve links=2 present=2 resolved=0"));
        assert(watch.report()==" curvesWatched=1 expired=1 unverified=0 bindingsSeen=2 namedLinks=1 renewedLinks=0");
        m.data.occupied[0]=0;watch.inspect(&bindings,&m);
        assert(watch.report()==" curvesWatched=1 expired=1 unverified=1 bindingsSeen=2 namedLinks=1 renewedLinks=0");
        m.data.occupied[0]=1;
        UObject otherCurve{true,L"/Game/Camera/Other.Other"};
        pair.ref=&otherCurve;watch.inspect(&bindings,&m);
        audit.inspect(&bindings,&m);
        assert(audit.audit().starts_with("curve links=2 present=2 resolved=0 conflicts=1 unverified=0"));
        assert(audit.audit().find("expiredAbsent=0 expiredHere=2 scopeChanged=0")!=std::string::npos);
        assert(m.data.count==1 && pair.ref==&otherCurve && pair.angle==1);
        std::cout<<"Off audit: shared curve, absent destination, expiry and conflicting replacement passed\n";
        UObject fresh;
        pair.ref=&fresh;pair.angle=2;watch.inspect(&bindings,&m);
        assert(watch.report().ends_with("namedLinks=3 renewedLinks=0"));
        pair.angle=1;watch.inspect(&bindings,&m);
        assert(watch.report().ends_with("namedLinks=4 renewedLinks=1"));
        assert(watch.report().find("/Game/")==std::string::npos);
        fresh.live=false;
        UObject transient{true,L"/Engine/Transient.Temp:Curve"};
        pair.ref=&transient;watch.inspect(&bindings,&m);
        assert(watch.report().ends_with("namedLinks=4 renewedLinks=1"));
        assert(pair.ref==&transient && pair.angle==1 && m.data.count==1);
        std::cout<<"Flight selection, invalid layouts and detached curve checks passed\n";
        // Six exploration records, two speed records, four separate maps
        // using the same curve as in the Global test. A changed parent,
        // expired curve or a failed copy must leave all eight modded.
        {
            struct Preset {float length; Vec socket; float low,high; unsigned char flags; CameraMap map;};
            struct Bundle { Preset camera; float split; unsigned char flags; };
            auto testRestore=[&](bool fail,bool loading){
                curve.live=true;pair.ref=&curve;
                curveWatch=CurveWatch{};
                FootUndo journal;
                journal.tracking=true;
                FBoolProperty slow{{L"bEnableSpeedModify",L"BoolProperty Slow",offsetof(Bundle,flags),1,nullptr},4};
                FBoolProperty damp{{L"bEnableHorizontalLag",L"BoolProperty Damp",offsetof(Preset,flags),1,nullptr},2};
                FMapProperty mapProp=bindings;
                mapProp.offset=offsetof(Preset,map);mapProp.next=&damp;
                FStructProperty limitsProp=pitch;
                limitsProp.offset=offsetof(Preset,low);limitsProp.next=&mapProp;
                FStructProperty offsetProp=offset;
                offsetProp.offset=offsetof(Preset,socket);offsetProp.next=&limitsProp;
                FProperty armProp=length;
                armProp.next=&offsetProp;
                UScriptStruct profileShot{L"CameraBasicConfig",sizeof(Preset),&armProp};
                FStructProperty defaultProp{{L"DefaultCamera",L"StructProperty Camera",0,sizeof(Preset),&slow},&profileShot};
                FProperty splitProp=split;
                splitProp.offset=offsetof(Bundle,split);
                UScriptStruct zoomType{L"Zoom",sizeof(Bundle),&splitProp};
                FStructProperty inputProp{{L"ZoomCfg",L"StructProperty Input",0,sizeof(Bundle),&defaultProp},&zoomType};
                UScriptStruct rootType{L"SPExploreCameraStateEntryPointConfigStruct",sizeof(Bundle),&inputProp};
                Bundle stock[8]{},modified[8]{};
                std::vector<FootUndo::Present> rows;
                for(int i=0;i<8;++i){
                    stock[i]={{240.f+i,{1.,42.,3.},-60,45,0x93,i<4?m:CameraMap{}},.3f,0x15};
                    modified[i]=stock[i];
                    auto& b=modified[i];
                    Record current{&rootType,reinterpret_cast<Byte*>(&b)};
                    curveWatch.collection=i<2?1u:i<4?2u:4u;
                    rows.push_back({current,curveWatch.collection});
                    journal.before(current);
                    if(i<4){
                        curveWatch.inspect(&mapProp,&b.camera.map);
                        journal.stash(&mapProp,&b.camera.map);
                        mapProp.ClearValue(&b.camera.map);
                    }
                    b.camera.length=800;b.camera.socket.y=0;b.camera.low=-89;b.split=.9f;
                    b.camera.flags=0x91;b.flags=0x11;
                    journal.after(current);
                    journal.before(current);
                    b.camera.length=440;
                    journal.after(current);
                }
                assert(journal.used==4 && !journal.reason && FProperty::initialized==4);
                if(loading){
                    // The unmodified camera opens its pitch limits shortly after
                    // login. Retain the game's newer values through Off.
                    auto& b=modified[0];
                    b.camera.high=89;
                    journal.after(rows[0].root);
                    b.camera.low=-89.9f;b.camera.high=89.9f;
                    b.camera.socket.z=12;
                    curveWatch.collection=1;
                    journal.before(rows[0].root);
                    assert(!journal.reason && journal.audit().find("asset.explore.DefaultCamera.PitchLimit.X")!=std::string::npos);
                    assert(journal.audit().find("DefaultCamera.PitchLimit.Y")!=std::string::npos);
                    assert(journal.audit().find("DefaultCamera.SocketOffset.Z")!=std::string::npos);
                    assert(pitchRange(rows[0].root.member(L"DefaultCamera")));
                    assert(b.camera.low==-89.9f && b.camera.high==89.9f);
                    journal.after(rows[0].root);
                    stock[0].camera.low=-89.9f;stock[0].camera.high=89.9f;stock[0].camera.socket.z=12;
                    // A second record finishes loading just before Off.
                    modified[1].camera.low=-89.9f;stock[1].camera.low=-89.9f;
                }
                auto incomplete=rows;incomplete.pop_back();
                assert(journal.restore(incomplete)=="restart missing profile");
                rows[0].scope=2;
                assert(journal.restore(rows)=="restart owner changed");
                rows[0].scope=1;
                curve.live=false;
                assert(journal.restore(rows)=="restart expired or changed curve");
                curve.live=true;
                modified[7].camera.length=123;
                assert(journal.restore(rows)=="restart preset changed");
                assert(journal.audit().find("system.explore.DefaultCamera.SpringLength")!=std::string::npos);
                modified[7].camera.length=440;
                modified[2].camera.map=m;
                assert(journal.restore(rows)=="restart curve replaced");
                modified[2].camera.map={};
                assert(modified[0].camera.length==440 && !modified[0].camera.map.data.entries);
                if(fail){
                    FProperty::failCopy=FProperty::copies+3;
                    assert(journal.restore(rows)=="restart restore rolled back");
                    for(auto& b:modified)assert(b.camera.length==440 && !b.camera.map.data.entries);
                    for(size_t i=0;i<journal.used;++i)mapProp.DestroyValue(journal.copies[i].storage);
                } else {
                    modified[0].flags|=0x80;stock[0].flags|=0x80;
                    assert(journal.restore(rows)==(loading?"restored fields=46 maps=4":"restored fields=48 maps=4"));
                    assert(!journal.tracking && journal.saved.empty() && curveWatch.links.empty());
                    for(int i=0;i<8;++i){
                        auto& b=modified[i];auto& start=stock[i];
                        assert(b.camera.length==start.camera.length && b.camera.socket.y==42 && b.camera.low==start.camera.low);
                        assert(b.camera.high==start.camera.high && b.camera.socket.z==start.camera.socket.z);
                        assert(b.camera.flags==0x93 && b.flags==start.flags && b.split==start.split);
                        assert(b.camera.map.data.entries==start.camera.map.data.entries);
                    }
                }
                assert(!FProperty::initialized);
            };
            testRestore(true,false);testRestore(false,true);testRestore(false,false);
            std::cout<<"Post-load pitch, vertical offset and protected zoom conflict checks passed\n";
            std::cout<<"Live Off: four curve maps, eight profiles, conflicts, rollback and repeat passed\n";
            // Two different parties share the system records. On Off only
            // the active owner's asset/player copies are reachable. A
            // returning one returns later, with another set of live curves.
            {
                UObject owners[6]{};
                curveWatch=CurveWatch{};curve.live=true;pair.ref=&curve;
                FootUndo journal;
                FMapProperty binding=bindings;
                binding.offset=offsetof(Preset,map);
                FProperty armProp=length;armProp.next=&binding;
                UScriptStruct profileShot{L"CameraBasicConfig",sizeof(Preset),&armProp};
                FStructProperty defaultProp{{L"DefaultCamera",L"StructProperty Camera",0,sizeof(Preset),nullptr},&profileShot};
                UScriptStruct rootType{L"SPExploreCameraStateEntryPointConfigStruct",sizeof(Bundle),&defaultProp};
                Bundle partyPresets[12]{};
                auto activate=[&](int slot,bool edit){
                    curveWatch.beginScan();
                    assert(journal.bind(&owners[slot],&owners[slot+2],&owners[4],edit));
                    std::vector<FootUndo::Present> rows;
                    for(int i=0;i<8;i++){
                        const int key=(i<4 && slot)?8+i:i;
                        auto& b=partyPresets[key];
                        Record root{&rootType,reinterpret_cast<Byte*>(&b)};
                        curveWatch.collection=i<2?1u:i<4?2u:4u;
                        rows.push_back({root,curveWatch.collection});
                        if(!edit)continue;
                        if(!b.camera.length){b.camera.length=240.f+key;if(i<4)b.camera.map=m;}
                        journal.before(root);
                        if(i<4 && b.camera.map.data.entries){
                            curveWatch.inspect(&binding,&b.camera.map);
                            journal.stash(&binding,&b.camera.map);
                            binding.ClearValue(&b.camera.map);
                        }else curveWatch.visit(&binding,&b.camera.map);
                        b.camera.length=800;
                        journal.after(root);
                    }
                    return rows;
                };
                activate(0,true);
                auto current=activate(1,true);
                assert(journal.saved.size()==12 && journal.used==8 && !journal.reason);
                assert(journal.restore(current)=="restored fields=8 maps=4 deferred=4");
                assert(partyPresets[0].camera.length==800 && !partyPresets[0].camera.map.data.entries);
                assert(partyPresets[9].camera.length==249 && partyPresets[9].camera.map.data.entries);
                assert(partyPresets[4].camera.length==244);
                assert(journal.restore(current,8,true)=="unchanged");
                auto returning=activate(0,false);
                assert(journal.bind(&owners[5],&owners[2],&owners[4],false));
                assert(journal.restore(returning,8,true)=="restart owner changed");
                returning=activate(0,false);
                curve.live=false;
                assert(journal.restore(returning,8,true)=="restart expired or changed curve");
                assert(partyPresets[0].camera.length==800 && partyPresets[4].camera.length==244);
                curve.live=true;
                assert(journal.restore(returning,8,true)=="restored fields=4 maps=4");
                for(int i=0;i<12;++i)assert(partyPresets[i].camera.length==240.f+i);
                assert(!journal.tracking && !journal.used && !FProperty::initialized);
                std::cout<<"Active and returning profiles with shared system, stale owner and expired curve passed\n";
            }
        }
    }
#endif
    item.data=nullptr;assert(call(800).starts_with("skip"));
    std::cout<<"Native camera checks passed\n";
}
