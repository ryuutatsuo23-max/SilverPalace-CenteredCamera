// V6.14.1. Only the panel receives mouse messages, and only while Alt is held.
// The game retains keyboard focus. No input hooks or polling thread.
#define NOMINMAX
#include <windows.h>
#include <algorithm>
#include <cstddef>
#include <cstdint>
#include <string>
#include <cstdio>
#include <cassert>
#include <initializer_list>
#pragma warning(push, 0)
namespace Gdiplus { using std::min; using std::max; }
#include <gdiplus.h>
#pragma warning(pop)
#pragma comment(lib,"gdiplus.lib")

namespace {
struct Values {
    int row, maximum, start, step, enabled, active, first, shoulder;
    int tab=0, riding=0, mountMax=800, mountZoom=480, mountStep=2, mountShoulder=0, mountFirst=0, lift=3;
    int battleMax=800,battleStart=420,battleStep=2,battleOn=1,battleState=0,battleZoom=420;
    int keepVisible=0,visibilityState=0;
    bool valid() const {
        return tab>=0 && tab<=2 && riding>=0 && riding<=2 && battleMax>=180 && battleMax<=800 &&
            battleStart>=180 && battleStart<=battleMax && battleStep>=1 && battleStep<=3 &&
            (battleOn==0 || battleOn==1) && battleState>=0 && battleState<=4 &&
            battleZoom>=180 && battleZoom<=battleMax && mountMax>=200 && mountMax<=800 &&
            mountZoom>=200 && mountZoom<=mountMax && mountStep>=1 && mountStep<=3 &&
            (mountShoulder==0 || mountShoulder==1) && (mountFirst==0 || mountFirst==1) && lift>=1 && lift<=3 &&
            ((row>=1 && row<=(tab==2?5:7)) || row==11 || row==12 || row==13) &&
            (keepVisible==0 || keepVisible==1) && visibilityState>=0 && visibilityState<=4 &&
            maximum>=40 && maximum<=800 && start>=40 && start<=maximum &&
            (first>=0 && first<=2) && (shoulder==0 || shoulder==1) &&
            step>=1 && step<=3 && (enabled==0 || enabled==1) && (active==0 || active==1);
    }
};
#include "menu_view.h"
constexpr int defaultStyle=2; // Compact
int preference=defaultStyle,style=defaultStyle,width=ui::widths[defaultStyle],height=ui::heights[defaultStyle];
ui::Regions regions;
ULONG_PTR graphicsToken=0;
bool startGraphics(){
    if(graphicsToken)return true;
    Gdiplus::GdiplusStartupInput input;
    return Gdiplus::GdiplusStartup(&graphicsToken,&input,nullptr)==Gdiplus::Ok;
}
void stopGraphics(){
    if(graphicsToken)Gdiplus::GdiplusShutdown(graphicsToken);
    graphicsToken=0;
}
int fit(int preferred,int cx,int cy){
    if(cx>=ui::widths[preferred] && cy>=ui::heights[preferred])return preferred;
    return cx>=ui::widths[2] && cy>=ui::heights[2]?2:-1;
}
extern "C" IMAGE_DOS_HEADER __ImageBase;
std::wstring ini() {
    wchar_t file[MAX_PATH]={};
    DWORD len=GetModuleFileNameW(reinterpret_cast<HMODULE>(&__ImageBase),file,MAX_PATH);
    if(!len || len>=MAX_PATH) return {};
    std::wstring full(file);
    auto sep=full.rfind(L'\\');
    if(sep==std::wstring::npos || sep+40>=MAX_PATH) return {};
#ifdef MENU_TEST
    return full.substr(0,sep)+L"\\test-preferences.ini";
#else
    return full.substr(0,sep)+L"\\CenteredCamera-v6.ini";
#endif
}
bool regular(const std::wstring& path) {
    if(path.empty()) return false;
    auto a=GetFileAttributesW(path.c_str());
    if(a==INVALID_FILE_ATTRIBUTES) return GetLastError()==ERROR_FILE_NOT_FOUND;
    return !(a&(FILE_ATTRIBUTE_DIRECTORY|FILE_ATTRIBUTE_REPARSE_POINT));
}
// Position is a fraction of available travel. -1 uses the original right-side placement.
int posX=-1,posY=-1;
bool positionDirty=false;
std::string readPrefs() {
    auto path=ini();
    if(!regular(path)) return "error";
    auto read=[&](const wchar_t* key,int fallback,int lo,int hi){
        auto n=static_cast<int>(GetPrivateProfileIntW(L"Camera",key,fallback,path.c_str()));
        return n>=lo && n<=hi?n:fallback;
    };
    preference=read(L"Style",defaultStyle,0,2);
    posX=read(L"MenuX",-1,0,10000);
    posY=read(L"MenuY",-1,0,10000);
    if(posX<0 || posY<0) posX=posY=-1;
    const int maximum=read(L"Maximum",800,40,800);
    const int first=read(L"FirstPerson",0,0,1)?1+read(L"ShowBody",0,0,1):0;
    return std::to_string(std::min(maximum,read(L"Startup",800,40,800)))+" "+
        std::to_string(read(L"Sensitivity",2,1,3))+" "+std::to_string(read(L"Enabled",1,0,1))+
        " "+std::to_string(maximum)+" "+std::to_string(first)+" "+std::to_string(read(L"Shoulder",0,0,1));
}
std::string readMount() {
    auto path=ini();
    if(!regular(path)) return "error";
    auto read=[&](const wchar_t* key,int fallback,int lo,int hi){
        auto n=static_cast<int>(GetPrivateProfileIntW(L"Mount",key,fallback,path.c_str()));
        return n>=lo && n<=hi?n:fallback;
    };
    const int maximum=read(L"Maximum",800,200,800);
    return std::to_string(maximum)+" "+std::to_string(std::min(maximum,read(L"Zoom",480,200,800)))+" "+
        std::to_string(read(L"Sensitivity",2,1,3))+" "+std::to_string(read(L"Shoulder",0,0,1))+" "+
        std::to_string(read(L"FirstPerson",0,0,1))+" "+std::to_string(read(L"Height",3,1,3));
}
std::string readBattle() {
    auto path=ini();
    if(!regular(path)) return "error";
    auto read=[&](const wchar_t* key,int fallback,int lo,int hi){
        auto n=static_cast<int>(GetPrivateProfileIntW(L"Combat",key,fallback,path.c_str()));
        return n>=lo && n<=hi?n:fallback;
    };
    const int maximum=read(L"Maximum",800,180,800);
    return std::to_string(maximum)+" "+std::to_string(std::min(maximum,read(L"Startup",420,180,800)))+" "+
        std::to_string(read(L"Sensitivity",2,1,3))+" "+std::to_string(read(L"Enabled",1,0,1));
}
bool save(const Values& v) {
    auto path=ini();
    if(!v.valid() || !regular(path)) return false;
    auto next=path+L".tmp";
    auto content="[Camera]\r\nMaximum="+std::to_string(v.maximum)+"\r\nStartup="+std::to_string(v.start)+"\r\nSensitivity="+
        std::to_string(v.step)+"\r\nEnabled="+std::to_string(v.enabled)+
        "\r\nFirstPerson="+std::to_string(v.first>0)+"\r\nShowBody="+std::to_string(v.first==2)+"\r\nShoulder="+std::to_string(v.shoulder)+
        "\r\nKeepVisible="+std::to_string(v.keepVisible)+
        "\r\nStyle="+std::to_string(preference)+"\r\nMenuX="+std::to_string(posX)+"\r\nMenuY="+std::to_string(posY)+"\r\n[Mount]\r\nMaximum="+std::to_string(v.mountMax)+
        "\r\nZoom="+std::to_string(v.mountZoom)+"\r\nSensitivity="+std::to_string(v.mountStep)+
        "\r\nShoulder="+std::to_string(v.mountShoulder)+"\r\nFirstPerson="+std::to_string(v.mountFirst)+
        "\r\nHeight="+std::to_string(v.lift)+"\r\n[Combat]\r\nMaximum="+std::to_string(v.battleMax)+
        "\r\nStartup="+std::to_string(v.battleStart)+"\r\nSensitivity="+std::to_string(v.battleStep)+
        "\r\nEnabled="+std::to_string(v.battleOn)+"\r\n";
    HANDLE h=CreateFileW(next.c_str(),GENERIC_WRITE,0,nullptr,CREATE_NEW,FILE_ATTRIBUTE_NORMAL,nullptr);
    if(h==INVALID_HANDLE_VALUE) return false;
    DWORD bytes=0;
    bool ok=WriteFile(h,content.data(),static_cast<DWORD>(content.size()),&bytes,nullptr) && bytes==content.size();
    CloseHandle(h);
    if(ok && MoveFileExW(next.c_str(),path.c_str(),MOVEFILE_REPLACE_EXISTING|MOVEFILE_WRITE_THROUGH)) return true;
    DeleteFileW(next.c_str());
    return false;
}
HWND panel=nullptr,owner=nullptr;
constexpr wchar_t panelClass[]=L"CenteredCamera.Preview67";
HINSTANCE instance(){return reinterpret_cast<HINSTANCE>(&__ImageBase);}
bool clickable=false,registered=false;
using Click=ui::Action;
Click pending{};
int hover=-1,lastHover=-1;
bool tracking=false;
Click hit(int x,int y){return regions.at(x,y);}
bool dragging=false;
POINT grab{};
ULONGLONG nextLayout=0;
POINT placement(POINT origin,RECT client) {
    const int dx=std::max(0,int(client.right)-width),dy=std::max(0,int(client.bottom)-height);
    origin.x+=posX<0?std::max(0,dx-32):MulDiv(dx,posX,10000);
    origin.y+=posY<0?dy/2:MulDiv(dy,posY,10000);
    return origin;
}
void reposition(const POINT* mouse=nullptr) {
    POINT origin{};
    RECT client{},current{};
    if(!GetClientRect(owner,&client) || !ClientToScreen(owner,&origin) ||
       !GetWindowRect(panel,&current) || client.right<width || client.bottom<height) return;
    if(mouse){
        const int dx=client.right-width,dy=client.bottom-height;
        const int x=std::clamp(int(mouse->x-grab.x-origin.x),0,dx);
        const int y=std::clamp(int(mouse->y-grab.y-origin.y),0,dy);
        posX=dx ? MulDiv(x,10000,dx):0;
        posY=dy ? MulDiv(y,10000,dy):0;
        positionDirty=true;
    }
    const POINT dest=placement(origin,client);
    if(dest.x!=current.left || dest.y!=current.top)
        SetWindowPos(panel,nullptr,dest.x,dest.y,0,0,SWP_NOACTIVATE|SWP_NOSIZE|SWP_NOZORDER);
}
void endDrag(){
    dragging=false;
    if(panel && GetCapture()==panel) ReleaseCapture();
}
LRESULT CALLBACK panelMessage(HWND window,UINT msg,WPARAM key,LPARAM coords){
    if(msg==WM_MOUSEACTIVATE)return MA_NOACTIVATE;
    if(window==panel && clickable){
        POINT at{static_cast<short>(LOWORD(coords)),static_cast<short>(HIWORD(coords))};
        if(msg==WM_LBUTTONDOWN || msg==WM_LBUTTONDBLCLK){
            if(at.y>=0 && at.y<regions.header && !hit(at.x,at.y).row){
                if(msg==WM_LBUTTONDBLCLK){
                    endDrag();posX=posY=-1;positionDirty=true;reposition();
                }else{
                    grab=at;SetCapture(window);dragging=GetCapture()==window;
                }
            }else pending=hit(at.x,at.y);
            return 0;
        }
        if(msg==WM_MOUSELEAVE){tracking=false;hover=-1;}
        if(msg==WM_MOUSEMOVE && !dragging){
            if(!tracking){
                TRACKMOUSEEVENT track{sizeof(TRACKMOUSEEVENT),TME_LEAVE,window,0};
                tracking=TrackMouseEvent(&track)!=FALSE;
            }
            hover=regions.index(at.x,at.y);
            bool dragZone=at.y>=0 && at.y<regions.header && hover<0;
            SetCursor(LoadCursorW(nullptr,MAKEINTRESOURCEW(dragZone?32646:hover>=0?32649:32512)));
        }
        if(msg==WM_MOUSEMOVE && dragging){
            if(!(key&MK_LBUTTON))endDrag();
            else if(ClientToScreen(window,&at)) reposition(&at);
            return 0;
        }
        if(msg==WM_LBUTTONUP || msg==WM_CANCELMODE || msg==WM_CAPTURECHANGED)endDrag();
    }
    return DefWindowProcW(window,msg,key,coords);
}
#ifdef MENU_TEST
HWND testOwner=nullptr;
bool testAlt=false;
#endif
bool failed=false;
void hide(){
    endDrag();
    if(panel && IsWindow(panel) && GetWindow(panel,GW_OWNER)==owner) DestroyWindow(panel);
    panel=owner=nullptr;
    clickable=tracking=false;pending={};regions={};hover=lastHover=-1;
    stopGraphics();
    if(registered && UnregisterClassW(panelClass,instance()))registered=false;
}
bool draw(const Values& v);
std::string pollPanel(const Values& v){
#ifdef MENU_TEST
    HWND foreground=testOwner;
    bool alt=testAlt;
#else
    HWND foreground=GetForegroundWindow();
    bool alt=(GetKeyState(VK_MENU)&0x8000)!=0;
#endif
    if(!panel || !IsWindow(panel) || foreground!=owner || GetWindow(panel,GW_OWNER)!=owner){
        hide();return "hidden";
    }
    if(alt!=clickable){
        if(!alt){endDrag();tracking=false;hover=-1;}
        const auto flags=GetWindowLongPtrW(panel,GWL_EXSTYLE);
        if(!flags || !SetWindowLongPtrW(panel,GWL_EXSTYLE,
            alt?flags&~static_cast<LONG_PTR>(WS_EX_TRANSPARENT):flags|WS_EX_TRANSPARENT)){
            hide();return "hidden";
        }
        clickable=alt;
    }
    if(!dragging && GetTickCount64()>=nextLayout){
        nextLayout=GetTickCount64()+300;
        RECT client{};
        if(!GetClientRect(owner,&client)){hide();return "hidden";}
        if(fit(preference,client.right,client.bottom)!=style){
            if(!draw(v))return "hidden";
        }else reposition();
    }
    if(pending.row){
        const Click c=pending;pending={};
        return "click "+std::to_string(c.row)+" "+std::to_string(c.direction);
    }
    return clickable?"mouse":"visible";
}
bool draw(const Values& v) {
#ifdef MENU_TEST
    HWND game=testOwner;
#else
    HWND game=GetForegroundWindow();
#endif
    DWORD pid=0;
    if(!game || !GetWindowThreadProcessId(game,&pid) || pid!=GetCurrentProcessId() ||
       (owner && owner!=game)) {hide();return false;}
    RECT r{};
    POINT p{};
    if(!GetClientRect(game,&r) || !ClientToScreen(game,&p)) {hide();return false;}
    int next=fit(preference,r.right,r.bottom);
    if(next<0 || !startGraphics()) {hide();return false;}
    if(style!=next){hover=lastHover=-1;pending={};endDrag();}
    style=next;width=ui::widths[style];height=ui::heights[style];
    if(!panel || !IsWindow(panel)){
        if(!registered){
            WNDCLASSW cls{};
            cls.style=CS_DBLCLKS;
            cls.hInstance=instance();cls.lpszClassName=panelClass;cls.lpfnWndProc=panelMessage;
            cls.hCursor=LoadCursorW(nullptr,MAKEINTRESOURCEW(32512));
            if(!RegisterClassW(&cls)){hide();return false;}
            registered=true;
        }
        owner=game;
        panel=CreateWindowExW(WS_EX_LAYERED|WS_EX_TRANSPARENT|WS_EX_NOACTIVATE|WS_EX_TOOLWINDOW,
            panelClass,L"",WS_POPUP,0,0,width,height,owner,nullptr,instance(),nullptr);
        if(!panel){hide();return false;}
    }
    auto screen=GetDC(nullptr);
    auto dc=CreateCompatibleDC(screen);
    auto bmp=CreateCompatibleBitmap(screen,width,height);
    bool ok=false;
    if(screen && dc && bmp) {
        auto old=SelectObject(dc,bmp);
        ui::Menu(dc,regions,v,style,hover).render(failed);
        lastHover=hover;
        POINT dest=placement(p,r),origin{};
        SIZE size{width,height};
        BLENDFUNCTION blend{AC_SRC_OVER,0,249,0};
        ok=UpdateLayeredWindow(panel,screen,&dest,&size,dc,&origin,0,&blend,ULW_ALPHA)!=FALSE;
        SelectObject(dc,old);
    }
    if(bmp) DeleteObject(bmp);
    if(dc) DeleteDC(dc);
    if(screen) ReleaseDC(nullptr,screen);
    if(!ok) hide();
#ifndef MENU_TEST
    else ShowWindow(panel,SW_SHOWNOACTIVATE);
#endif
    return ok;
}
std::string request(int op,const Values& v) {
    if(!v.valid())return "invalid";
    if(op==0)return readPrefs();
    if(op==6)return readMount();
    if(op==7)return readBattle();
    if(op==10){
        auto path=ini();
        return regular(path) && GetPrivateProfileIntW(L"Camera",L"KeepVisible",0,path.c_str())==1?"1":"0";
    }
    if(op==1){
        hide();
        if(positionDirty){failed=!save(v);positionDirty=false;}
        return "closed";
    }
    if(op==2 || op==3 || op==5) {
        if(op==5){endDrag();posX=posY=-1;}
        if(op!=2){failed=!save(v);positionDirty=false;}
        if(!draw(v))return "hidden";
        return failed?"unsaved":"visible";
    }
    if(op==8 || op==9){
        RECT client{};
        if(!panel || !GetClientRect(owner,&client)){hide();return "hidden";}
        // Skip any layout too large for this window. A resize alone never
        // changes the preferred layout stored on disk.
        int direction=op==8?-1:1;
        for(int i=1;i<=3;++i){
            int option=(style+3+i*direction)%3;
            if(fit(option,client.right,client.bottom)==option){
                preference=option;break;
            }
        }
        failed=!save(v);
        if(!draw(v))return "hidden";
        return failed?"unsaved":"visible";
    }
    if(op==4){
        auto result=pollPanel(v);
        if(positionDirty && !dragging){
            failed=!save(v);positionDirty=false;
            if(panel && !draw(v))return "hidden";
            if(result=="mouse" || result=="visible")return failed?"move failed":"moved";
        }
        if(panel && !dragging && hover!=lastHover && !draw(v))return "hidden";
        return result;
    }
    return "invalid";
}
}
#ifdef MENU_TEST
int main(){
    Values v{1,720,700,1,0,1,1,1};
    assert(regular(ini()));
    assert(WritePrivateProfileStringW(L"Camera",L"Style",nullptr,ini().c_str()));
    assert(WritePrivateProfileStringW(L"Camera",L"Startup",L"680",ini().c_str()));
    assert(WritePrivateProfileStringW(L"Camera",L"Maximum",nullptr,ini().c_str()));
    assert(WritePrivateProfileStringW(L"Camera",L"FirstPerson",nullptr,ini().c_str()));
    assert(WritePrivateProfileStringW(L"Camera",L"Sensitivity",L"3",ini().c_str()));
    assert(WritePrivateProfileStringW(L"Camera",L"Enabled",L"1",ini().c_str()));
    for(auto key:{L"Shoulder",L"MenuX",L"MenuY"})
        assert(WritePrivateProfileStringW(L"Camera",key,nullptr,ini().c_str()));
    assert(readPrefs()=="680 3 1 800 0 0" && posX==-1 && posY==-1);
    assert(save(v) && readPrefs()=="700 1 0 720 1 1");
    v.start=760;assert(!save(v) && readPrefs()=="700 1 0 720 1 1");
    v.start=700;v.first=2;
    assert(save(v) && readPrefs()=="700 1 0 720 2 1");
    assert(GetPrivateProfileIntW(L"Camera",L"FirstPerson",0,ini().c_str())==1);
    v.first=3;assert(!save(v));
    v.maximum=800;v.start=800;v.enabled=1;v.step=2;v.first=0;v.shoulder=0;
    assert(save(v) && readPrefs()=="800 2 1 800 0 0");
    assert(request(10,v)=="0");
    v.keepVisible=1;assert(save(v) && request(10,v)=="1");
    v.keepVisible=0;assert(save(v) && request(10,v)=="0");
    assert(request(4,v)=="hidden");
    // Exercise the real layered window on a hidden test owner, without
    // bringing a window in front of the player or touching the game.
    testOwner=CreateWindowExW(0,L"STATIC",L"",WS_POPUP,0,0,1280,720,
                              nullptr,nullptr,GetModuleHandleW(nullptr),nullptr);
    assert(testOwner && request(2,v)=="visible" && IsWindow(panel));
    assert(preference==defaultStyle && style==2);
    assert(GetWindow(panel,GW_OWNER)==testOwner && !IsWindowVisible(panel));
    assert(request(4,v)=="visible" && (GetWindowLongPtrW(panel,GWL_EXSTYLE)&WS_EX_TRANSPARENT));
    SendMessageW(panel,WM_LBUTTONDOWN,0,MAKELPARAM(260,112));
    assert(request(4,v)=="visible");
    testAlt=true;
    assert(request(4,v)=="mouse" && !(GetWindowLongPtrW(panel,GWL_EXSTYLE)&WS_EX_TRANSPARENT));
    assert(SendMessageW(panel,WM_MOUSEACTIVATE,0,0)==MA_NOACTIVATE);
    assert(request(6,v)=="800 480 2 0 0 3");
    v.tab=1;v.mountMax=720;v.mountZoom=600;v.mountStep=1;v.mountFirst=1;v.mountShoulder=1;v.lift=3;
    assert(request(3,v)=="visible" && readMount()=="720 600 1 1 1 3" && readPrefs()=="800 2 1 800 0 0");
    v.mountZoom=760;assert(!save(v));v.mountZoom=600;
    v.lift=4;assert(!save(v));v.lift=3;
    auto click=[&](int row,int dir){
        for(int i=0;i<regions.count;++i){
            auto z=regions.buttons[i];
            if(z.action.row!=row || z.action.direction!=dir)continue;
            int x=z.area.x+z.area.w/2;
            if(row<=6 && !dir && z.area.w>300)x=z.area.x+14;
            SendMessageW(panel,WM_LBUTTONDOWN,0,MAKELPARAM(x,z.area.mid()));
            return request(4,v);
        }
        return std::string("missing");
    };
    for(int pass=0;pass<3;++pass){
        int k=(defaultStyle+pass)%3;
        assert(style==k && fit(k,width,height)==k);
        for(int tab=0;tab<3;++tab){
            v.tab=tab;v.row=1;assert(request(2,v)=="visible");
            assert(click(8+tab,0)=="click "+std::to_string(tab+8)+" 0");
            assert(click(11,-1)=="click 11 -1" && !dragging);
            assert(click(1,-1)=="click 1 -1" && click(2,1)=="click 2 1");
            assert(click(3,0)=="click 3 0");
            assert(click(3,tab==1?2:1)==(tab==1?"click 3 2":"click 3 1"));
            assert(click(tab==2?5:7,1)==(tab==2?"click 5 1":"click 7 1"));
            assert(!v.keepVisible && click(13,-1)=="click 13 -1" && !dragging);
            v.row=13;v.keepVisible=1;assert(request(2,v)=="visible" && click(13,1)=="click 13 1");
            v.keepVisible=0;v.row=1;
            if(tab==0){
                assert(click(5,2)=="click 5 2" && click(6,1)=="click 6 1");
            }
            if(tab==1)assert(click(6,-2)=="click 6 -2" && click(5,-1)=="click 5 -1");
            if(tab==2)assert(click(4,-1)=="click 4 -1");
            assert(!hit(-1,15).row && !hit(width,0).row && !hit(width/2,height-10).row);
        }
        assert(click(12,1)=="click 12 1");
        v.row=12;
        assert(request(9,v)=="visible" && style==(k+1)%3);
        assert(request(8,v)=="visible" && style==k);
        assert(request(9,v)=="visible" && style==(k+1)%3);
        v.row=1;
        assert(readPrefs()=="800 2 1 800 0 0" && preference==style);
    }
    assert(request(9,v)=="visible" && style==0);
    for(int cx:{500,1280}){
        assert(SetWindowPos(testOwner,nullptr,0,0,cx,cx==500?500:720,SWP_NOZORDER|SWP_NOACTIVATE));
        nextLayout=0;
        assert(request(4,v)=="mouse" && style==(cx==500?2:0) && preference==0);
    }
    assert(fit(1,500,500)==2 && fit(0,420,470)<0);
    assert(request(7,v)=="800 420 2 1");
    v.tab=2;v.battleMax=640;v.battleStart=580;v.battleStep=3;v.battleOn=0;
    assert(request(3,v)=="visible" && request(7,v)=="640 580 3 0" && readMount()=="720 600 1 1 1 3");
    v.battleZoom=660;assert(!save(v));v.battleZoom=580;
    v.battleOn=1;v.battleState=1;
    v.row=6;assert(!save(v));v.row=1;
    v.tab=0;assert(request(2,v)=="visible");
    // Click through the title, drag without activating the window and save
    // only after release. A new menu should reopen at the same relative point.
    SendMessageW(panel,WM_LBUTTONDOWN,0,MAKELPARAM(40,40));
    assert(dragging);
    SendMessageW(panel,WM_MOUSEMOVE,MK_LBUTTON,MAKELPARAM(20,65));
    assert(positionDirty && request(4,v)=="mouse");
    SendMessageW(panel,WM_LBUTTONUP,0,MAKELPARAM(40,40));
    assert(!dragging && request(4,v)=="moved" && !positionDirty);
    const int savedX=posX,savedY=posY;
    assert(savedX>0 && savedX<10000 && savedY>0 && savedY<10000);
    assert(request(1,v)=="closed");
    posX=posY=-1;
    assert(request(0,v)=="800 2 1 800 0 0" && savedX==posX && savedY==posY);
    assert(request(2,v)=="visible" && request(4,v)=="mouse");
    RECT testRect{};assert(GetWindowRect(panel,&testRect));
    assert(testRect.left==1280-width-52 && testRect.top==(720-height)/2+25);
    const auto compactPosition=placement({-800,100},{0,0,640,600});
    assert(compactPosition.x>=-800 && compactPosition.x+width<=-160 && compactPosition.y>=100 && compactPosition.y+height<=700);
    SendMessageW(panel,WM_LBUTTONDOWN,0,MAKELPARAM(40,40));
    SendMessageW(panel,WM_MOUSEMOVE,MK_LBUTTON,MAKELPARAM(-3000,3000));
    assert(posX==0 && posY==10000);
    testAlt=false;
    assert(request(4,v)=="moved" && !dragging && GetCapture()!=panel);
    testAlt=true;assert(request(4,v)=="mouse");
    SendMessageW(panel,WM_LBUTTONDBLCLK,0,MAKELPARAM(30,40));
    assert(request(4,v)=="moved" && posX==-1 && posY==-1);
    posX=posY=100;assert(request(5,v)=="visible" && posX==-1 && posY==-1);
    testAlt=false;
    assert(request(4,v)=="visible" && (GetWindowLongPtrW(panel,GWL_EXSTYLE)&WS_EX_TRANSPARENT));
    assert(request(1,v)=="closed" && !panel && !registered);
    assert(request(2,v)=="visible" && request(1,v)=="closed");
    DestroyWindow(testOwner);
    assert(startGraphics());
    v={1,800,800,2,1,1,2,0};
    v.mountZoom=800;v.mountFirst=1;v.battleStart=800;v.battleZoom=800;
    for(int k=0;k<3;++k){
        width=ui::widths[k];height=ui::heights[k];
        auto dc=CreateCompatibleDC(nullptr);
        BITMAPINFO info{};
        info.bmiHeader={sizeof(BITMAPINFOHEADER),width,height,1,32,BI_RGB,0,0,0,0,0};
        void* bits=nullptr;
        auto bmp=CreateDIBSection(dc,&info,DIB_RGB_COLORS,&bits,nullptr,0);
        assert(dc && bmp && bits);
        auto old=SelectObject(dc,bmp);
        for(int tab=0;tab<3;++tab){
            v.tab=tab;v.riding=tab;
            for(int row=tab==2?5:7;row>=1;--row){
                v.row=row;
                ui::Menu(dc,regions,v,k,-1).render(false);
                for(int i=0;i<regions.count;++i){
                    auto a=regions.buttons[i].area;
                    assert(a.x>=0 && a.y>=0 && a.right()<=width && a.y+a.h<=height);
                }
            }
            for(int extra:{11,12,13}){
                v.row=extra;
                ui::Menu(dc,regions,v,k,-1).render(false);
            }
            v.row=tab==2?4:tab==1?6:13;
            v.visibilityState=1;v.keepVisible=tab==1?0:1;
            ui::Menu(dc,regions,v,k,-1).render(false);
            GdiFlush();
            constexpr DWORD offset=sizeof(BITMAPFILEHEADER)+sizeof(BITMAPINFOHEADER);
            BITMAPFILEHEADER head{0x4D42,offset+DWORD(width*height*4),0,0,offset};
            FILE* out=nullptr;
            std::string name=std::string(tab==2?"combat":tab?"mount":"menu")+"-preview"+(k==0?"":k==1?"-ivory":"-compact")+".bmp";
            assert(fopen_s(&out,name.c_str(),"wb")==0);
            fwrite(&head,sizeof(head),1,out);fwrite(&info.bmiHeader,sizeof(info.bmiHeader),1,out);
            fwrite(bits,4,width*height,out);fclose(out);
            v.enabled=0;ui::Menu(dc,regions,v,k,-1).render(false);
            v.enabled=1;ui::Menu(dc,regions,v,k,-1).render(true);
        }
        SelectObject(dc,old);DeleteObject(bmp);DeleteDC(dc);
    }
    stopGraphics();
    puts("Menu rendering, clicks, drag, persistence, position reset and bounds checks passed");
}
#else
struct lua_State;
namespace RC::LuaMadeSimple {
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
extern "C" __declspec(dllexport) int centered_menu(lua_State* state) noexcept {
    try {
        RC::LuaMadeSimple::Lua lua(state);
        if(lua.get_stack_size()!=25)return 0;
        int args[25]{};
        for(int i=1;i<=25;++i)if(!lua.is_integer(i))return 0;
        for(auto& n:args)n=static_cast<int>(lua.get_integer(1));
        auto msg=request(args[0],{args[1],args[2],args[3],args[4],args[5],args[6],args[7],args[8],
            args[9],args[10],args[11],args[12],args[13],args[14],args[15],args[16],args[17],args[18],args[19],args[20],args[21],args[22],args[23],args[24]});
        lua.set_string(msg.data(),msg.size());
        return 1;
    }catch(...){return 0;}
}
#endif
