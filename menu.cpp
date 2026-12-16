// V6.7. Only the panel receives mouse messages, and only while Alt is held.
// The game retains keyboard focus. No input hooks or polling thread.
#define NOMINMAX
#include <windows.h>
#include <algorithm>
#include <cstddef>
#include <cstdint>
#include <string>
#include <cstdio>
#include <cassert>

namespace {
struct Values {
    int row, maximum, start, step, enabled, active, first, shoulder;
    int tab=0, riding=0, mountMax=800, mountZoom=480, mountStep=2, mountShoulder=0, mountFirst=0, lift=3;
    int battleMax=800,battleStart=420,battleStep=2,battleOn=1,battleState=0,battleZoom=420;
    bool valid() const {
        return tab>=0 && tab<=2 && riding>=0 && riding<=2 && battleMax>=180 && battleMax<=800 &&
            battleStart>=180 && battleStart<=battleMax && battleStep>=1 && battleStep<=3 &&
            (battleOn==0 || battleOn==1) && battleState>=0 && battleState<=4 &&
            battleZoom>=180 && battleZoom<=battleMax && mountMax>=200 && mountMax<=800 &&
            mountZoom>=200 && mountZoom<=mountMax && mountStep>=1 && mountStep<=3 &&
            (mountShoulder==0 || mountShoulder==1) && (mountFirst==0 || mountFirst==1) && lift>=1 && lift<=3 &&
            row>=1 && row<=(tab==2?5:7) && maximum>=40 && maximum<=800 && start>=40 && start<=maximum &&
            (first>=0 && first<=2) && (shoulder==0 || shoulder==1) &&
            step>=1 && step<=3 && (enabled==0 || enabled==1) && (active==0 || active==1);
    }
};
constexpr int width=444,height=590,rowsTop=126,rowPitch=48;
constexpr COLORREF ink=RGB(19,28,44), border=RGB(86,94,105), gold=RGB(246,205,136),
    white=RGB(248,246,236), grey=RGB(184,197,213), teal=RGB(128,229,199);

void box(HDC dc,int x,int y,int w,int h,COLORREF color,int radius=0) {
    auto b=CreateSolidBrush(color);
    auto old=SelectObject(dc,b);
    auto pen=SelectObject(dc,GetStockObject(NULL_PEN));
    if(radius) RoundRect(dc,x,y,x+w,y+h,radius,radius);
    else Rectangle(dc,x,y,x+w+1,y+h+1);
    SelectObject(dc,pen);SelectObject(dc,old);DeleteObject(b);
}
void text(HDC dc,int x,int y,int w,const std::wstring& s,int size,COLORREF color,
          bool bold=false,UINT align=DT_LEFT) {
    auto f=CreateFontW(-size,0,0,0,bold ? FW_SEMIBOLD : FW_NORMAL,FALSE,FALSE,FALSE,
        DEFAULT_CHARSET,OUT_DEFAULT_PRECIS,CLIP_DEFAULT_PRECIS,ANTIALIASED_QUALITY,
        DEFAULT_PITCH,L"Segoe UI");
    auto old=SelectObject(dc,f);
    SetTextColor(dc,color);
    RECT r{x,y,x+w,y+size+12};
    DrawTextW(dc,s.c_str(),-1,&r,DT_SINGLELINE|DT_VCENTER|DT_NOPREFIX|align);
    SelectObject(dc,old); DeleteObject(f);
}
void paint(HDC dc,const Values& v,bool error) {
    SetBkMode(dc,TRANSPARENT);
    box(dc,0,0,width,height,border);
    box(dc,1,1,width-2,height-2,ink);
    box(dc,25,24,3,44,gold);
    text(dc,41,12,270,L"C E N T E R E D   C A M E R A",13,gold,true);
    text(dc,40,33,280,L"Camera settings",26,white,true);
    for(int col=0;col<2;++col)for(int row=0;row<3;++row)
        box(dc,296+7*col,36+7*row,3,3,grey);
    box(dc,328,29,92,32,RGB(34,54,66),16);
    text(dc,328,31,92,v.active ? L"ACTIVE" : L"OFF",14,v.active?teal:grey,true,DT_CENTER);
    const bool mount=v.tab==1,battle=v.tab==2;
    constexpr const wchar_t* labels[]={L"On foot",L"Mount",L"Combat"};
    for(int i=0;i<3;++i){
        int x=16+140*i;
        const bool current=i==v.tab;
        box(dc,x,80,132,36,current?RGB(46,66,79):RGB(29,40,58),10);
        text(dc,x,83,132,labels[i],16,current?gold:grey,true,DT_CENTER);
        if(current)box(dc,x+17,113,98,2,gold);
        if(i==v.riding && v.active)box(dc,x+10,95,7,7,teal,7);
    }
    const int limit=battle?v.battleMax:mount?v.mountMax:v.maximum;
    const int start=battle?v.battleStart:mount?v.mountZoom:v.start;
    const int step=battle?v.battleStep:mount?v.mountStep:v.step,low=battle?180:mount?200:40;
    const wchar_t* names[]={L"Max zoom distance",battle?L"Starting zoom":mount?L"Mount zoom":L"Startup zoom",L"Wheel sensitivity",
        battle?L"Custom combat zoom":mount?L"Shoulder camera":L"Camera mod",battle?L"Reset combat":mount?L"First-person zoom":L"First-person view",
        mount?L"Rider view height":L"Shoulder camera",mount?L"Reset mount":L"Reset defaults"};
    std::wstring options[]={std::to_wstring(limit),std::to_wstring(start),
        step==1?L"Fine":step==2?L"Normal":L"Fast",(battle?v.battleOn:mount?v.mountShoulder:v.enabled)?L"On":L"Off",
        battle?L"Reset":mount?(v.mountFirst?L"On":L"Off"):v.first==2?L"Body":v.first?L"Hidden":L"Off",
        mount?(v.lift==1?L"Low":v.lift==2?L"Normal":L"High"):(v.shoulder?L"On":L"Off"),L"Reset"};
    const int rows=battle?5:7;
    for(int i=0;i<rows;++i){
        int y=rowsTop+rowPitch*i;
        bool selected=i+1==v.row;
        if(selected){
            box(dc,15,y,414,45,RGB(51,64,80),12);
            box(dc,16,y+9,3,27,gold);
        }
        text(dc,30,y+7,215,names[i],18,selected?white:grey,true);
        auto control=selected?RGB(76,88,103):RGB(38,52,71);
        if(i==rows-1)box(dc,286,y+5,102,35,control,12);
        text(dc,274,y+7,125,options[i],18,selected?gold:white,true,DT_CENTER);
        if(i!=rows-1){
            for(int x : {248,388}){
                box(dc,x,y+5,36,35,control,10);
                text(dc,x,y+2,36,x==248?L"\u2039":L"\u203a",26,selected?gold:white,true,DT_CENTER);
            }
        }
        if(i<2){
            box(dc,291,y+38,90,2,border);
            box(dc,291,y+38,2+88*((i?start:limit)-low)/(800-low),2,selected?gold:teal);
        }
    }
    if(battle){
        const wchar_t* status[]={L"Waiting for combat",L"Combat detected",L"Game camera active",
                                 L"Checking camera",L"Zoom confirmed"};
        box(dc,16,374,412,76,RGB(29,40,58),12);
        text(dc,30,380,237,L"CAMERA",13,grey,true);
        text(dc,30,400,240,!v.active || !v.battleOn?L"Game camera active":status[v.battleState],17,
             v.battleState==4 && v.active && v.battleOn?teal:white,true);
        text(dc,278,380,124,L"SELECTED ZOOM",13,grey,true,DT_RIGHT);
        text(dc,278,399,124,std::to_wstring(v.battleZoom),19,gold,true,DT_RIGHT);
    }
    const wchar_t* battleHints[]={L"Set the combat zoom limit (180–800).",L"Set your current and starting combat zoom.",
        L"Choose Fine, Normal or Fast wheel steps.",L"Let the game handle zoom when switched off.",L"Reset only the Combat tab."};
    const wchar_t* hints[]={L"Set how far the wheel can zoom out (40–800).",
        L"Set the zoom for your next launch.",L"Choose Fine, Normal or Fast wheel steps.",
        L"Use third person. Restart if prompted.",v.first==2?L"Look down to see your body. Scroll out to exit.":v.first?L"Body hidden. Choose Body to see your legs.":L"Choose Hidden or Body, then scroll past 40.",
        L"Move the camera over your right shoulder.",L"Reset on-foot settings and menu position."};
    const wchar_t* rideHints[]={L"Set the riding and flight limit (200–800).",
        L"Set the starting zoom for riding and flying.",L"Choose Fine, Normal or Fast wheel steps.",
        L"Use a shoulder view on land and in flight.",L"On land, scroll in once more at 200.",
        L"Try High if the mount blocks your view.",L"Reset only the Mount tab."};
    text(dc,24,465,398,error ? L"Save failed. Check folder permissions." : (battle?battleHints:mount?rideHints:hints)[v.row-1],
        16,error?RGB(255,159,148):grey);
    text(dc,24,491,398,error?L"Changes are temporary":v.enabled!=v.active?L"Restart pending":L"Preferences save automatically",14,
         v.enabled!=v.active || error?gold:teal,true);
    box(dc,24,526,396,1,border);
    text(dc,24,533,396,L"Alt + click or drag      \u2191 \u2193 \u2190 \u2192   Adjust",14,white,true,DT_CENTER);
    text(dc,24,556,396,L"PgUp / PgDn   Switch tabs       Home   Close",14,grey,true,DT_CENTER);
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
        "\r\nMenuX="+std::to_string(posX)+"\r\nMenuY="+std::to_string(posY)+"\r\n[Mount]\r\nMaximum="+std::to_string(v.mountMax)+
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
struct Click {int row=0, direction=0;};
Click pending{};
int drawnTab=0;
Click hit(int x,int y){
    const int rows=drawnTab==2?5:7;
    if(y>=80 && y<116) {
        for(int i=0;i<3;++i)if(x>=16+140*i && x<148+140*i)return {8+i,0};
        return {};
    }
    if(x<15 || x>=429 || y<rowsTop || y>=rowsTop+rowPitch*rows || (y-rowsTop)%rowPitch>=45)return {};
    const int row=1+(y-rowsTop)/rowPitch;
    if(row==rows)return {rows,x>=286 && x<388 ? 1:0};
    return {row,x>=248 && x<284 ? -1 : x>=388 && x<424 ? 1:0};
}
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
            if(at.y>=0 && at.y<76){
                if(msg==WM_LBUTTONDBLCLK){
                    endDrag();posX=posY=-1;positionDirty=true;reposition();
                }else{
                    grab=at;SetCapture(window);dragging=GetCapture()==window;
                }
            }else pending=hit(at.x,at.y);
            return 0;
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
    clickable=false;pending={};
    if(registered && UnregisterClassW(panelClass,instance()))registered=false;
}
std::string pollPanel(){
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
        if(!alt)endDrag();
        const auto style=GetWindowLongPtrW(panel,GWL_EXSTYLE);
        if(!style || !SetWindowLongPtrW(panel,GWL_EXSTYLE,
            alt?style&~static_cast<LONG_PTR>(WS_EX_TRANSPARENT):style|WS_EX_TRANSPARENT)){
            hide();return "hidden";
        }
        clickable=alt;
    }
    if(!dragging && GetTickCount64()>=nextLayout){
        nextLayout=GetTickCount64()+300;
        reposition();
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
    if(!GetClientRect(game,&r) || !ClientToScreen(game,&p) || r.right<500 || r.bottom<height) {hide();return false;}
    if(!panel || !IsWindow(panel)){
        if(!registered){
            WNDCLASSW cls{};
            cls.style=CS_DBLCLKS;
            cls.hInstance=instance();cls.lpszClassName=panelClass;cls.lpfnWndProc=panelMessage;
            cls.hCursor=LoadCursorW(nullptr,MAKEINTRESOURCEW(32512));
            if(!RegisterClassW(&cls))return false;
            registered=true;
        }
        owner=game;
        panel=CreateWindowExW(WS_EX_LAYERED|WS_EX_TRANSPARENT|WS_EX_NOACTIVATE|WS_EX_TOOLWINDOW,
            panelClass,L"",WS_POPUP,0,0,width,height,owner,nullptr,instance(),nullptr);
        if(!panel){hide();return false;}
        HRGN region=CreateRoundRectRgn(0,0,width+1,height+1,19,19);
        if(region && !SetWindowRgn(panel,region,FALSE)) DeleteObject(region);
    }
    auto screen=GetDC(nullptr);
    auto dc=CreateCompatibleDC(screen);
    auto bmp=CreateCompatibleBitmap(screen,width,height);
    bool ok=false;
    if(screen && dc && bmp) {
        auto old=SelectObject(dc,bmp);
        paint(dc,v,failed);
        POINT dest=placement(p,r),origin{};
        SIZE size{width,height};
        BLENDFUNCTION blend{AC_SRC_OVER,0,249,0};
        ok=UpdateLayeredWindow(panel,screen,&dest,&size,dc,&origin,0,&blend,ULW_ALPHA)!=FALSE;
        SelectObject(dc,old);
    }
    if(bmp) DeleteObject(bmp);
    if(dc) DeleteDC(dc);
    if(screen) ReleaseDC(nullptr,screen);
    if(ok)drawnTab=v.tab;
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
    if(op==4){
        auto result=pollPanel();
        if(positionDirty && !dragging){
            failed=!save(v);positionDirty=false;
            if(panel && !draw(v))return "hidden";
            if(result=="mouse" || result=="visible")return failed?"move failed":"moved";
        }
        return result;
    }
    return "invalid";
}
}
#ifdef MENU_TEST
int main(){
    Values v{1,720,700,1,0,1,1,1};
    assert(regular(ini()));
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
    assert(request(4,v)=="hidden");
    // Exercise the real layered window on a hidden test owner, without
    // bringing a window in front of the player or touching the game.
    testOwner=CreateWindowExW(0,L"STATIC",L"",WS_POPUP,0,0,1280,720,
                              nullptr,nullptr,GetModuleHandleW(nullptr),nullptr);
    assert(testOwner && request(2,v)=="visible" && IsWindow(panel));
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
    for(int tab=0;tab<=2;++tab){
        SendMessageW(panel,WM_LBUTTONDOWN,0,MAKELPARAM(76+140*tab,95));
        assert(request(4,v)=="click "+std::to_string(tab+8)+" 0" && !dragging);
    }
    assert(hit(151,96).row==0 && hit(290,96).row==0 && hit(114,120).row==0);
    assert(request(7,v)=="800 420 2 1");
    v.tab=2;v.battleMax=640;v.battleStart=580;v.battleStep=3;v.battleOn=0;
    assert(request(3,v)=="visible" && request(7,v)=="640 580 3 0" && readMount()=="720 600 1 1 1 3");
    assert(hit(310,rowsTop+4*rowPitch+10).direction==1 && !hit(310,rowsTop+5*rowPitch+10).row);
    v.battleZoom=660;assert(!save(v));v.battleZoom=580;
    v.battleOn=1;v.battleState=1;
    v.row=6;assert(!save(v));v.row=1;
    v.tab=0;assert(request(2,v)=="visible");
    for(int row=1;row<=7;++row){
        const int y=rowsTop+22+rowPitch*(row-1);
        for(int dir=-1;dir<=1;++dir){
            SendMessageW(panel,WM_LBUTTONDOWN,0,MAKELPARAM(dir==0?100:dir<0?260:row==7?330:410,y));
            assert(request(4,v)=="click "+std::to_string(row)+" "+std::to_string(row==7 && dir<0?0:dir));
            assert(request(4,v)=="mouse");
        }
    }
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
    auto dc=CreateCompatibleDC(nullptr);
    BITMAPINFO info{};
    info.bmiHeader={sizeof(BITMAPINFOHEADER),width,height,1,32,BI_RGB,0,0,0,0,0};
    void* bits=nullptr;
    auto bmp=CreateDIBSection(dc,&info,DIB_RGB_COLORS,&bits,nullptr,0);
    assert(dc && bmp && bits);
    auto old=SelectObject(dc,bmp);
    for(int i=7;i>=1;--i){v.row=i;paint(dc,v,false);}
    v.row=5;v.first=2;
    for(int tab=0;tab<=2;++tab){
    v.tab=tab;v.riding=tab;v.row=tab==2?2:5;paint(dc,v,false);
    GdiFlush();
    constexpr DWORD offset=sizeof(BITMAPFILEHEADER)+sizeof(BITMAPINFOHEADER);
    BITMAPFILEHEADER head{0x4D42,offset+width*height*4,0,0,offset};
    FILE* out=nullptr;
    assert(fopen_s(&out,tab==2?"combat-preview.bmp":tab?"mount-preview.bmp":"menu-preview.bmp","wb")==0);
    fwrite(&head,sizeof(head),1,out);fwrite(&info.bmiHeader,sizeof(info.bmiHeader),1,out);
    fwrite(bits,4,width*height,out);fclose(out);
    }
    SelectObject(dc,old);DeleteObject(bmp);DeleteDC(dc);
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
        if(lua.get_stack_size()!=23)return 0;
        int args[23]{};
        for(int i=1;i<=23;++i)if(!lua.is_integer(i))return 0;
        for(auto& n:args)n=static_cast<int>(lua.get_integer(1));
        auto msg=request(args[0],{args[1],args[2],args[3],args[4],args[5],args[6],args[7],args[8],
            args[9],args[10],args[11],args[12],args[13],args[14],args[15],args[16],args[17],args[18],args[19],args[20],args[21],args[22]});
        lua.set_string(msg.data(),msg.size());
        return 1;
    }catch(...){return 0;}
}
#endif
