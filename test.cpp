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
    bool Identical(const void* ptr,const void* other,unsigned int) {
        assert(!other && size==sizeof(int));
        return *static_cast<const int*>(ptr)==0;
    }
    void ClearValue(void* ptr) const {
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
struct Vec {double x,y,z;};
struct Shot {
    float length; Vec offset; float minPitch,maxPitch;
    int armCurves=1,sideCurves=1,fovCurves=2;
    unsigned char flags=0x93;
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
    using namespace RC::Unreal;
    FProperty y{L"Y",L"DoubleProperty Test.Y",8,8,nullptr};
    UScriptStruct vec{L"Vector",sizeof(Vec),&y};
    FProperty upper{L"Y",L"FloatProperty Max",4,4,nullptr};
    FProperty lower{L"X",L"FloatProperty Min",0,4,&upper};
    UScriptStruct limits{L"Vector2f",8,&lower};
    FBoolProperty lag{{L"bEnableHorizontalLag",L"BoolProperty Lag",offsetof(Shot,flags),1,nullptr},2};
    FProperty fov{L"FOVModifyCurves",L"MapProperty Fov",offsetof(Shot,fovCurves),4,&lag};
    FProperty sideMap{L"SocketOffsetModifyCurves",L"MapProperty Side",offsetof(Shot,sideCurves),4,&fov};
    FProperty armMap{L"ArmLengthModifyCurves",L"MapProperty Arm",offsetof(Shot,armCurves),4,&sideMap};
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
    item.data=nullptr;assert(call(800).starts_with("skip"));
    std::cout<<"Native camera checks passed\n";
}
