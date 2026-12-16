#pragma once
#include "viewport.h"

// Test the same property links, guarded callback and conditional restore as
// the DLL. All positions are synthetic, so no client or UE runtime is needed.
static void testViewport() {
    using namespace RC::Unreal;
    using namespace viewport;
    using namespace framing;
    FProperty x{L"X",L"DoubleProperty",0,8,nullptr},y{L"Y",L"DoubleProperty",8,8,&x},
        z{L"Z",L"DoubleProperty",16,8,&y};
    UScriptStruct v{L"Vector",24,&z};
    FProperty a{L"Pitch",L"DoubleProperty",0,8,nullptr},b{L"Yaw",L"DoubleProperty",8,8,&a},
        c{L"Roll",L"DoubleProperty",16,8,&b};
    UScriptStruct rot{L"Rotator",24,&c};
    FStructProperty loc{{L"Location",L"StructProperty",0,24,nullptr},&v},
        angle{{L"Rotation",L"StructProperty",24,24,&loc},&rot};
    FProperty fov{L"FOV",L"FloatProperty",48,4,&angle};
    UScriptStruct pov{L"MinimalViewInfo",56,&fov};
    FStructProperty info{{L"POV",L"StructProperty",8,56,nullptr},&pov};
    FProperty stamp{L"TimeStamp",L"FloatProperty",0,4,&info};
    UScriptStruct cache{L"CameraCacheEntry",64,&stamp};
    FObjectPropertyBase target{{L"Target",L"ObjectProperty",0,8,nullptr}};
    UScriptStruct vt{L"TViewTarget",8,&target};
    struct Controller : UObject {UObject* pawn{};UObject* manager{};};
    struct Manager : UObject {
        UObject* view{};
        float time{10};float padding{};
        double position[3]{-775,0,0},rotation[3]{};
        float lens{115};float end{};
    };
    UObject pawn{},proxy{},other{};Controller pc{};Manager manager{};
    manager.view=&proxy;pc.pawn=&pawn;pc.manager=&manager;
    auto off=[](const void* member,const void* o){
        return static_cast<int>(static_cast<const Byte*>(member)-static_cast<const Byte*>(o));
    };
    FStructProperty entry{{L"CameraCachePrivate",L"StructProperty",off(&manager.time,&manager),64,nullptr},&cache};
    FStructProperty view{{L"ViewTarget",L"StructProperty",off(&manager.view,&manager),8,&entry},&vt};
    FObjectPropertyBase actor{{L"Pawn",L"ObjectProperty",off(&pc.pawn,&pc),8,nullptr}},
        pcm{{L"PlayerCameraManager",L"ObjectProperty",off(&pc.manager,&pc),8,&actor}};
    UClass ctype{L"Controller",sizeof pc,&pcm},mtype{L"Manager",sizeof manager,&view},atype{L"Pawn",sizeof pawn,nullptr};
    pc.cls=&ctype;manager.cls=&mtype;pawn.cls=&atype;
    auto& l=session.layout;
    fov.size=8;
    auto* msg=l.resolve(&pc,&manager,&pawn);
    assert(msg && std::string(msg).find("MinimalViewInfo.FOV type=FloatProperty width=8")!=std::string::npos);
    fov.size=4;
    stamp.name=L"Timestamp";fov.name=L"Fov";angle.name=L"rotation";x.name=L"x";
    stamp.category=L"IntProperty";
    msg=l.resolve(&pc,&manager,&pawn);
    assert(msg && std::string(msg).find("CameraCacheEntry.TimeStamp")!=std::string::npos);
    stamp.category=L"FloatProperty";
    assert(!l.resolve(&pc,&manager,&pawn));
    auto queue=[&](Mode mode){
        session.work.emplace(Work{FWeakObjectPtr(&pc),FWeakObjectPtr(&manager),FWeakObjectPtr(&pawn),
            FWeakObjectPtr(&proxy),Request{mode,{},800,mode==Boost?200.:800.,false},l.sample(&manager)});
        manager.time+=.02f;
    };
    queue(Boost);viewportPost(nullptr,.02f);assert(manager.position[0]==-175);
    viewportPost(nullptr,.02f);assert(manager.position[0]==-175);
    enginePost(nullptr,.02f);assert(manager.position[0]==-775 && !session.work);
    for(int i=0;i<5;++i){
        queue(Boost);
        if(i==0)pc.pawn=&other;
        if(i==1)manager.view=&other;
        if(i==2)manager.live=false;
        if(i==3)pc.manager=&other;
        if(i==4)proxy.live=false;
        viewportPost(nullptr,.02f);enginePost(nullptr,.02f);
        assert(manager.position[0]==-775 && !session.work);
        pc.pawn=&pawn;manager.view=&proxy;manager.live=true;pc.manager=&manager;proxy.live=true;
    }
    manager.position[0]=-312;
    queue(Boost);session.work->request={Boost,{},200,800,true,1,true};
    session.work->request.extension=600;
    viewportPost(nullptr,.02f);
    assert(manager.position[0]==-840 && std::string(session.report).starts_with("boost tracking "));
    enginePost(nullptr,.02f);assert(manager.position[0]==-312 && !session.work);
    manager.lens=111.7f;manager.position[0]=-700;
    queue(Boost);session.work->request.arm=701.6;
    viewportPost(nullptr,.02f);assert(std::abs(manager.position[0]+198.4)<.001);
    enginePost(nullptr,.02f);assert(manager.position[0]==-700);
    manager.lens=80;manager.position[0]=-446;manager.position[1]=70;
    queue(Recenter);session.work->request.arm=446;
    viewportPost(nullptr,.02f);
    assert(std::abs(side(l.sample(&manager),{}))<.001 && manager.position[0]==-446 && manager.position[1]==70);
    enginePost(nullptr,.02f);assert(manager.rotation[1]==0);
    queue(Recenter);session.work->request.arm=446;manager.view=&other;
    viewportPost(nullptr,.02f);enginePost(nullptr,.02f);
    assert(manager.rotation[1]==0 && !session.work);
    manager.view=&proxy;manager.position[0]=-775;manager.position[1]=180;
    queue(Combat);session.work->request.weight=.5;viewportPost(nullptr,.02f);
    auto halfway=side(l.sample(&manager),{});
    assert(halfway < -89 && halfway > -92 && manager.position[1]==180 && manager.lens==80);
    enginePost(nullptr,.02f);assert(manager.rotation[1]==0);
    queue(Combat);viewportPost(nullptr,.02f);
    assert(std::abs(side(l.sample(&manager),{}))<.001);
    enginePost(nullptr,.02f);assert(manager.rotation[1]==0);
    manager.lens=88.75f;manager.position[2]=-20;
    queue(Explore);session.work->request={Explore,{},800,800,true,.37,false,800,60,80,775,-40,true};
    auto stock=l.sample(&manager);
    viewportPost(nullptr,.02f);
    assert(manager.lens<88.75f && manager.lens>80 && manager.rotation[1]!=0 && manager.position[2]>-20);
    enginePost(nullptr,.02f);
    assert(same(stock,l.sample(&manager)) && !session.disabled && !session.work);
    manager.lens=80;manager.position[2]=0;
    queue(Combat);viewportPost(nullptr,.02f);manager.rotation[1]=25;
    enginePost(nullptr,.02f);assert(manager.rotation[1]==25);
    manager.rotation[1]=0;
    queue(Combat);viewportPost(nullptr,.02f);manager.time+=.02f;
    enginePost(nullptr,.02f);assert(manager.rotation[1]!=0 && !session.work && !session.disabled);
    struct LocalView: UObject {float fade{90};double hide{42};float pitch{89};};
    LocalView m{};
    FProperty fade{L"CharacterFadeDistance",L"FloatProperty",off(&m.fade,&m),4,nullptr},
              hide{L"CharacterHideDistance",L"DoubleProperty",off(&m.hide,&m),8,&fade};
    UClass mc{L"SPPlayerCameraManager",sizeof m,&hide};
    m.cls=&mc;
    auto update=[&](bool enabled,bool external=false){return std::string(visibility.update(&m,enabled,external));};
    assert(update(false)=="ready" && m.fade==90 && m.hide==42);
    assert(update(true,true)=="external" && m.fade==90 && m.hide==42);
    assert(update(true)=="applied" && m.fade==0 && m.hide==0 && m.pitch==89);
    enginePost(nullptr,.02f);
    assert(m.fade==90 && m.hide==42);
    assert(update(true)=="applied");m.hide=50;
    enginePost(nullptr,.02f);
    assert(m.fade==90 && m.hide==50 && update(true)=="conflict");
    visibility={};hide.name=L"PartyHideDistance";
    assert(update(true).starts_with("unavailable") && m.fade==90 && m.hide==50);
    visibility={};hide.name=L"CharacterHideDistance";fade.category=L"IntProperty";
    assert(update(true).starts_with("unavailable") && m.fade==90 && m.hide==50);
    visibility={};fade.category=L"FloatProperty";m.fade=NAN;
    assert(update(true)=="unavailable" && m.hide==50);
    std::puts("Close-up distances, external mod, invalid pairs and ownership-safe restore passed");
    std::puts("Reflected camera fields, expired owners, one-frame adjustments and guarded restore passed");
}
