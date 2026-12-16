// Native menu artwork. A single paint pass also builds the clickable regions,
// so different layouts and keyboard focus use the same setting identifiers.
namespace ui {
using namespace Gdiplus;
using Tone=unsigned;
struct RectI {
    int x,y,w,h;
    int right() const {return x+w;}
    int mid() const {return y+h/2;}
    bool contains(int px,int py) const {return px>=x && px<right() && py>=y && py<y+h;}
};
struct Action {
    int row=0,direction=0;
};
struct Regions {
    struct Zone {RectI area; Action action;};
    Zone buttons[44]{};
    int count=0,header=0;
    void add(RectI r,int row,int direction=0){
// Keep the assertion's diagnostic filename identical to the tested V6.16.4
// menu DLL on every checkout. This string is never used to open a file.
#line 20 "C:\\Dev\\Silver Palace\\CenteredCamera\\menu_view.h"
        assert(count<44);
        if(count<44) buttons[count++]={r,{row,direction}};
    }
    int index(int x,int y) const {
        for(int i=count-1;i>=0;--i) if(buttons[i].area.contains(x,y)) return i;
        return -1;
    }
    Action at(int x,int y) const {
        int i=index(x,y);
        return i<0?Action{}:buttons[i].action;
    }
};
constexpr int master=11,styleButton=12;
constexpr int widths[]={496,614,438},heights[]={588,530,476};
constexpr const wchar_t* styles[]={L"Nocturne",L"Ivory",L"Compact"};
struct Palette {
    Tone base,top,body,muted,accent,rule,well,slot,on,focus,edge,good;
};
constexpr Palette colors[]={
    {0x15191F,0x29303A,0xF9EFDA,0xC6C1B8,0xEAC581,0x534C40,0x101419,0x32353B,0x28201B,0x39342C,0xA28A5D,0x96DDC7},
    {0xF3E9D3,0xFAF2DF,0x292925,0x635846,0x80561D,0xD6C5A3,0xE8DABB,0xF9F1DF,0xFFFAEE,0xEAD9B5,0xAB8955,0x236558},
    {0x101E23,0x19343C,0xF5F5E9,0xB6CFCC,0xA2E3D0,0x355158,0x0B181E,0x223D43,0x102B30,0x234047,0x63968B,0xA2E3D0}};
struct Canvas {
    Graphics g;
    explicit Canvas(HDC dc):g(dc) {
        g.SetSmoothingMode(SmoothingModeAntiAlias);
        g.SetTextRenderingHint(TextRenderingHintAntiAliasGridFit);
        g.SetPageUnit(UnitPixel);
    }
    static Color col(Tone c,int alpha=255){return Color((static_cast<UINT>(alpha)<<24)|c);}
    void line(int x,int y,int u,int v,Tone c,int a=255,float size=1.f){
        Pen pen(col(c,a),size);g.DrawLine(&pen,x,y,u,v);
    }
    void fill(RectI r,Tone c,int a=255){
        SolidBrush b(col(c,a));g.FillRectangle(&b,r.x,r.y,r.w,r.h);
    }
    void fade(RectI r,Tone a,Tone b,bool horizontal=false){
        LinearGradientBrush brush(Rect(r.x,r.y,r.w,r.h),col(a),col(b),
            horizontal?LinearGradientModeHorizontal:LinearGradientModeVertical);
        g.FillRectangle(&brush,r.x,r.y,r.w,r.h);
    }
    void frame(RectI r,Tone c,int a=255){
        Pen pen(col(c,a));g.DrawRectangle(&pen,r.x,r.y,r.w-1,r.h-1);
    }
    void ring(int x,int y,int r,Tone c,int a=255){
        Pen p(col(c,a));g.DrawEllipse(&p,x-r,y-r,2*r,2*r);
    }
    void disc(int x,int y,int r,Tone c){
        SolidBrush b(col(c));g.FillEllipse(&b,x-r,y-r,2*r,2*r);
    }
    void path(int x,int y,std::initializer_list<Point> points,Tone c,bool solid=false,int a=255,float size=1.5f){
        GraphicsState saved=g.Save();g.TranslateTransform(REAL(x),REAL(y));
        if(solid){SolidBrush b(col(c,a));g.FillPolygon(&b,points.begin(),int(points.size()));}
        else {Pen pen(col(c,a),size);pen.SetLineJoin(LineJoinRound);g.DrawLines(&pen,points.begin(),int(points.size()));}
        g.Restore(saved);
    }
    void star(int x,int y,int d,Tone c,int a=255){
        int q=std::max(1,d/4);
        path(x,y,{{0,-d},{q,-q},{d,0},{q,q},{0,d},{-q,q},{-d,0},{-q,-q}},c,true,a);
    }
    void jewel(int x,int y,int d,Tone c){
        path(x,y,{{0,-d},{d,0},{0,d},{-d,0}},c,true);
    }
    void label(RectI r,const std::wstring& s,int px,Tone c,int align=0,bool strong=false,bool serif=false){
        const wchar_t* face=serif?L"Constantia":strong?L"Segoe UI Semibold":L"Segoe UI";
        FontFamily fam(face);
        StringFormat fmt(StringFormat::GenericTypographic());
        fmt.SetFormatFlags(StringFormatFlagsNoWrap|StringFormatFlagsNoClip);
        fmt.SetAlignment(align==1?StringAlignmentCenter:align==2?StringAlignmentFar:StringAlignmentNear);
        fmt.SetLineAlignment(StringAlignmentCenter);
        SolidBrush brush(col(c));
        RectF box{REAL(r.x),REAL(r.y),REAL(r.w),REAL(r.h)};
        for(int size=px;size>=11;--size){
            Font f(fam.IsAvailable()?&fam:FontFamily::GenericSansSerif(),REAL(size),FontStyleRegular,UnitPixel);
            RectF bounds;
            g.MeasureString(s.c_str(),-1,&f,PointF(0,0),&fmt,&bounds);
            if(bounds.Width>r.w && size>11)continue;
#ifdef MENU_TEST
            if(bounds.Width>r.w+1 || size<px-2)std::fwprintf(stderr,L"Label: %ls (%d to %d)\n",s.c_str(),px,size);
            assert(bounds.Width<=r.w+1 && size>=px-2);
#endif
            g.DrawString(s.c_str(),-1,&f,box,&fmt,&brush);
            break;
        }
    }
    void compass(int x,int y,int radius,Tone gold,Tone paper){
        ring(x,y,radius,gold,148);ring(x,y,radius-4,gold,210);
        for(int i=0;i<16;++i){
            auto rot=g.Save();g.TranslateTransform(REAL(x),REAL(y));g.RotateTransform(i*22.5f);
            int k=i%4==0?4:0;
            line(0,-radius-1-k,0,-radius+3,gold,235);
            if(i%4==2)jewel(0,-radius+4,2,gold);
            g.Restore(rot);
        }
        star(x,y,radius-5,gold);star(x,y,radius/2,paper);jewel(x,y,3,0x212327);
    }
    void icon(int i,int x,int y,Tone c){
        if(i==0){
            disc(x+2,y-8,2,c);
            path(x,y,{{-7,1},{-5,-3},{1,-5},{4,0},{8,1}},c,false,255,1.8f);
            path(x,y,{{1,-5},{-1,1},{4,4},{5,10}},c,false,255,2.1f);
            path(x,y,{{-1,1},{-3,6},{-7,9}},c,false,255,2.f);
        }else if(i==1){
            path(x,y,{{-8,9},{-6,5},{-2,2},{-1,-1},{-7,2},{-10,-1},{-4,-8},{-4,-11},{1,-8},{5,-7},
                      {9,-2},{6,-3},{10,5},{7,4},{9,9},{-8,9}},c,false,255,1.4f);
            path(x,y,{{1,-6},{4,-3},{5,2},{3,6}},c);
            jewel(x-4,y-4,1,c);
        }else{
            path(x,y,{{0,-10},{8,-7},{7,2},{4,7},{0,10},{-4,7},{-7,2},{-8,-7},{0,-10}},c);
            star(x,y-1,5,c);
        }
    }
    void resetIcon(int x,int y,Tone c){
        Pen pen(col(c),1.6f);g.DrawArc(&pen,x-6,y-6,12,12,215.f,286.f);
        path(x,y,{{-6,-8},{-6,-3},{-1,-3}},c);
    }
};
struct Menu: Canvas {
    Regions& hits;
    const Values& v;
    int style,w,h,x,right,span,ctrl,cy,hover;
    bool ivory,compact,mount,battle;
    Palette p;
    Menu(HDC dc,Regions& regions,const Values& settings,int design,int hot):
        Canvas(dc),hits(regions),v(settings),style(design),w(widths[style]),h(heights[style]),
        x(style==1?161:style==2?20:28),right(w-(style==2?20:28)),span(right-x),
        ctrl(right-(style==2?212:228)),cy(style==1?84:style==2?105:140),hover(hot),
        ivory(style==1),compact(style==2),mount(v.tab==1),battle(v.tab==2),p(colors[style]) {hits={};}
    bool button(RectI r,int row,int delta=0){
        hits.add(r,row,delta);
        return hover>=0 && hits.count-1==hover;
    }
    void background(){
        fill({0,0,w,h},p.base);
        fade({0,0,w,cy+100},p.top,p.base);
        if(ivory){
            fade({0,0,133,h},0x263344,0x141C27);
            line(131,3,131,h-4,0xB89657);
            compass(66,63,29,0xD9B778,0xFFF9E6);
            label({7,104,118,22},L"C E N T E R E D",12,0xE6C387,1,true);
            label({7,123,118,22},L"C A M E R A",12,0xE6C387,1,true);
            line(29,382,102,382,0x766245);star(66,382,6,0xD8BD83);
            for(int i:{34,45,56})ring(66,h-12,i,0xE8C379,49);
            star(66,h-30,10,0xE4C798,155);
        }else{
            auto saved=g.Save();
            g.SetClip(Rect(1,1,w-2,compact?54:76));
            for(int r:{88,96,135,138})ring(w-60,-23,r,p.accent,35);
            for(int i=0;i<22;++i){
                auto rot=g.Save();g.TranslateTransform(REAL(w-60),-23.f);g.RotateTransform(i*4.5f);
                line(0,96,0,101+(i%5==0?7:0),p.accent,54);
                g.Restore(rot);
            }
            g.Restore(saved);
            if(!compact)compass(52,43,21,p.accent,p.body);
            else {star(32,32,12,p.accent);star(42,24,4,p.body);}
        }
        frame({1,1,w-2,h-2},p.edge,230);
        if(!compact)frame({6,6,w-12,h-12},p.edge,115);
        int d=compact?5:9;
        for(int a:{0,1})for(int b:{0,1}){
            int i=a?w-1-d:d,j=b?h-1-d:d,s=a?-1:1,t=b?-1:1;
            Tone metal=ivory?0xB39459:p.accent;
            line(i+2*s,j,i+26*s,j,metal,173);line(i,j+2*t,i,j+26*t,metal,173);
            jewel(i,j,compact?2:3,metal);
            if(!compact)line(i+9*s,j,i,j+9*t,metal,182);
        }
    }
    void toggleAt(int row,int left,int y,int width,const wchar_t* text,bool enabled,Tone tint){
        bool selected=v.row==row || (row==master && v.tab==0 && v.row==4);
        RectI box{left,y-17,width,34};
        bool hot=button(box,row,enabled?-1:1);
        fill(box,p.top);
        if(hot || selected)fill(box,p.accent,32);
        frame(box,selected||hot?p.accent:tint,hot||selected?255:125);
        label({left+5,y-16,width-49,32},text,14,tint,1,true);
        int k=box.right()-38;
        disc(k,y,6,tint);disc(k+25,y,6,tint);fill({k,y-6,25,12},tint);
        disc(k+(enabled?24:1),y,5,ivory?0xFFF7E6:0x172125);
        if(!enabled)line(k+15,y,k+23,y,p.base);
    }
    void heading(){
        int y=compact?32:ivory?40:43;
        hits.header=compact?56:ivory?67:76;
        int tx=ivory?x:compact?55:85;
        int key=right-106, visibility=key-142;
        label({tx,y-20,visibility-tx-16,40},L"Camera",compact?23:29,p.body,0,compact,!compact);
        for(int i=0;i<3;++i)for(int j=0;j<2;++j)disc(visibility-14+5*j,y-5+i*5,1,p.edge);
        // Preserve the saved KeepVisible flag. The Censor switch describes
        // the game's fade, so its label, thumb and click target are inverted.
        const bool censor=v.keepVisible==0;
        Tone fadeTint=v.visibilityState>=2?p.accent:censor && v.active?p.good:p.muted;
        toggleAt(13,visibility,y,135,censor?L"Censor on":L"Censor off",censor,fadeTint);
        toggleAt(master,key,y,106,v.enabled?L"Mod on":L"Mod off",v.enabled!=0,
            v.enabled!=v.active?p.accent:v.active?p.good:p.muted);
        if(ivory)line(x,67,right,67,p.edge,135);
        constexpr const wchar_t* labels[]={L"On foot",L"Mount",L"Combat"};
        for(int i=0;i<3;++i){
            int tw=(span+12)/3;
            RectI r=ivory?RectI{10,176+58*i,114,50}:RectI{x-6+tw*i,compact?58:80,tw-2,compact?32:39};
            bool over=button(r,8+i);
            bool active=i==v.tab;
            Tone gold=ivory?0xEDD09A:p.accent;
            Tone c=active?(ivory?0x292C30:p.on):over?gold:ivory?0xECDEC1:p.muted;
            if(active)fade(r,ivory?0xF9ECCE:compact?0xB9F0DC:0xF4DAA6,ivory?0xD3B578:compact?0x82C4BC:0xCAA568);
            else fill(r,ivory?0x111823:p.slot,over?255:134);
            if(active)frame(r,ivory?0xFFF5DC:p.body,130);
            if(!compact)icon(i,r.x+(ivory?19:31),r.mid(),c);
            label({r.x+(compact?0:ivory?15:24),r.y,r.w-(compact?0:ivory?16:21),r.h},labels[i],compact?15:16,c,1,true);
            if(i==v.riding && v.active)jewel(r.right()-(ivory?8:11),r.mid(),3,active?c:ivory?0xA7E6D0:p.good);
        }
    }
    void section(int y,const wchar_t* name,const std::wstring& range=L""){
        int edge=range.empty()?right:right-86;
        label({x,y-10,74,20},name,13,p.accent,0,true);
        line(x+66,y,edge,y,p.edge,135);
        jewel(edge,y,3,p.edge);
        if(!range.empty())label({edge+5,y-10,81,20},range,14,p.muted,2,true);
    }
    void valueRow(int y,int row,const wchar_t* name,int value,const wchar_t* choices=nullptr){
        int hh=compact?30:34;
        bool selected=row==v.row;
        RectI rowBox{x-9,y-hh/2-3,span+18,hh+6};
        bool hot=button(rowBox,row);
        if(selected || hot){
            fill(rowBox,p.focus,selected?255:125);
            if(selected){
                int left=rowBox.x+1;
                line(left,y-11,left,y+11,p.accent,180);
                jewel(left,y,4,p.accent);
            }
        }
        label({x+5,y-16,ctrl-x-9,32},name,compact?16:17,selected?p.body:hot?p.accent:p.body,0,selected);
        RectI control{ctrl,y-hh/2,right-ctrl,hh};
        fill(control,p.well);
        frame(control,selected?p.edge:p.rule);
        if(!choices){
            int low=battle?180:mount?200:40;
            int high=row==1?800:battle?v.battleMax:mount?v.mountMax:v.maximum;
            for(int dir:{-1,1}){
                RectI key{dir<0?ctrl:right-42,control.y,42,hh};
                bool over=button(key,row,dir);
                bool limit=dir<0?value==low:value==high;
                fill({key.x+1,key.y+1,40,hh-2},over&&!limit?p.focus:p.slot);
                int k=key.x+21;
                path(k,y,{{dir*-3,-6},{dir*3,0},{dir*-3,6}},p.accent,false,limit?96:255,2.f);
            }
            label({ctrl+42,control.y-1,right-ctrl-84,hh},std::to_wstring(value),compact?17:19,selected?p.accent:p.body,1,true);
            int sx=ctrl+55,len=right-ctrl-110;
            line(sx,y+hh/2-4,sx+len,y+hh/2-4,p.rule);
            int end=sx+len*(value-low)/std::max(1,high-low);
            line(sx,y+hh/2-4,end,y+hh/2-4,p.accent,195);
            jewel(end,y+hh/2-4,2,p.accent);
            return;
        }
        const int n=int(std::count(choices,choices+wcslen(choices),L'|'))+1;
        for(int i=0;i<n;++i){
            int a=ctrl+i*control.w/n,b=ctrl+(i+1)*control.w/n;
            bool chosen=i==value;
            bool over=button({a,control.y,b-a,hh},row,i-value);
            if(chosen || over){
                fill({a+2,control.y+2,b-a-4,hh-4},p.accent,chosen?(ivory?255:48):25);
                if(chosen && !ivory)frame({a+2,control.y+2,b-a-4,hh-4},p.accent,136);
            }else if(i && i!=value+1)line(a,y-7,a,y+7,p.rule);
            auto end=wcschr(choices,L'|');
            label({a+1,control.y,b-a-2,hh},std::wstring(choices,end?size_t(end-choices):wcslen(choices)),compact?14:15,
                chosen?(ivory?p.on:p.accent):over?p.body:p.muted,1,chosen);
            if(end)choices=end+1;
        }
    }
    void settings(){
        int distance=battle?v.battleMax:mount?v.mountMax:v.maximum;
        int initial=battle?v.battleStart:mount?v.mountZoom:v.start;
        int step=battle?v.battleStep:mount?v.mountStep:v.step;
        const int pitch=compact?(mount?36:42):mount?46:53;
        int y=cy+(compact?28:34);
        section(cy,L"Z O O M",battle?L"180 – 800":mount?L"200 – 800":L"40 – 800");
        valueRow(y,1,L"Max zoom distance",distance);
        valueRow(y+pitch,2,battle?L"Combat zoom":mount?L"Mount zoom":L"Zoom at launch",initial);
        valueRow(y+2*pitch,3,L"Wheel speed",step-1,L"Slow|Normal|Fast");
        int sub=y+2*pitch+(compact?32:40);
        section(sub,L"V I E W");
        y=sub+(compact?28:34);
        if(battle){
            valueRow(y,4,L"Combat camera",v.battleOn,L"Game|Custom");
            int yy=y+pitch;
            const wchar_t* states[]={L"Out of combat",L"In combat",L"Game in control",L"Checking zoom",L"Zoom applied"};
            fill({x,yy-15,span,compact?36:48},p.well);
            Tone c=v.battleState==4 && v.active && v.battleOn?p.good:p.muted;
            int mid=yy+(compact?3:9);
            jewel(x+14,mid,4,c);
            label({x+26,mid-13,span-180,26},v.active && v.battleOn?states[v.battleState]:L"Game in control",16,c,0,true);
            label({right-160,mid-13,148,26},L"Selected zoom   "+std::to_wstring(v.battleZoom),15,p.accent,2,true);
        }else if(mount){
            valueRow(y,4,L"Camera position",v.mountShoulder,L"Center|Shoulder");
            valueRow(y+pitch,5,L"First person",v.mountFirst,L"Off|On");
            valueRow(y+2*pitch,6,L"Rider height",v.lift-1,L"Low|Normal|High");
        }else{
            valueRow(y,5,L"First person",v.first,L"Off|Hidden|Body");
            valueRow(y+pitch,6,L"Camera position",v.shoulder,L"Center|Shoulder");
        }
    }
    const wchar_t* hint(){
        const wchar_t* foot[]={L"Choose how far you can zoom out.",L"Start here the next time you launch the game.",
            L"Choose how far one wheel tick moves the camera.",L"Switch in third person. Home still works when off.",
            v.first==2?L"Scroll past 40 to see your legs when you look down.":v.first?L"Scroll past 40 to hide your character.":L"Select Hidden or Body, then scroll in past 40.",
            L"Center the view or look over your right shoulder.",L"Reset this tab and menu position. Turns the mod on."};
        const wchar_t* ride[]={L"Set the zoom limit for riding and flying.",L"Change zoom now and for your next ride.",foot[2],
            L"Choose your view for riding and flying.",L"On the ground, scroll in past 200 to enter.",
            L"Try High if your mount blocks your view.",L"Reset only the Mount settings."};
        const wchar_t* fight[]={L"Set how far you can zoom out in a fight.",L"Set zoom for this fight and future fights.",foot[2],
            L"Use the game’s camera or your own zoom settings.",L"Reset only the Combat settings."};
        if(v.row==13){
            if(!v.active)return L"Turn the mod on to use this setting.";
            if(v.visibilityState==2)return L"Camera fade controls unavailable for this view.";
            if(v.visibilityState==3)return L"Another mod controls close-up visibility.";
            if(v.visibilityState==4)return L"Fade control paused. Check the log before retrying.";
            if(battle)return L"This setting applies outside combat.";
            return v.keepVisible?L"Off keeps characters visible. Scenery can fade."
                                :L"On uses the game's normal character fading.";
        }
        if(v.row==master)return foot[3];
        if(v.row==styleButton)return L"Switch between Compact, Nocturne and Ivory.";
        return (mount?ride:battle?fight:foot)[v.row-1];
    }
    void footer(bool error){
        int y=h-(compact?106:119);
        bool changing=v.active!=v.enabled;
        Tone status=error?(ivory?0x9E3218:0xFFAB98):changing?p.accent:p.good;
        line(x,y,right,y,p.rule);
        star(x+6,y+18,5,p.accent);
        label({x+19,y+3,span-19,29},error?L"Couldn’t save. Check the mod folder permissions.":
            changing?(v.enabled?L"Mod is off. Restart the game to turn it on.":L"Mod is on. Restart the game to turn it off."):hint(),
            compact?14:15,error||changing?status:p.muted);
        int mid=y+(compact?49:55);
        RectI reset{x,mid-15,compact?121:132,31};
        bool rs=button(reset,battle?5:7,1);
        bool sel=v.row==(battle?5:7);
        fill(reset,sel||rs?p.focus:p.well);
        frame(reset,sel||rs?p.accent:p.rule);
        resetIcon(x+17,mid,p.accent);
        label({x+29,mid-13,reset.w-32,26},mount?L"Reset mount":battle?L"Reset combat":L"Reset on foot",14,p.body,1,true);
        int sw=compact?126:142;
        RectI appearance{right-sw,mid-15,sw,31};
        bool hot=button(appearance,styleButton,1) || v.row==styleButton;
        if(hot)fill(appearance,p.focus);
        frame(appearance,hot?p.accent:p.rule);
        label({appearance.x+4,mid-13,sw-23,26},std::wstring(L"Style  ")+styles[style],14,p.body,1,true);
        path(right-14,mid,{{-2,-4},{2,0},{-2,4}},p.accent);
        label({reset.right()+1,mid-12,appearance.x-reset.right()-2,24},
            error?L"Not saved":changing?L"Restart needed":L"Auto-save on",14,status,1,true);
        int fy=h-(compact?25:28);
        int keys[]={0,span*26/100,span*49/100,span*78/100,span};
        for(int i=0;i<4;++i){
            const wchar_t* k[]={L"Alt",L"↕ ↔",L"PgUp/Dn",L"Home"};
            const wchar_t* title[]={L"Mouse",L"Edit",L"Tabs",L"Close"};
            int keyWidth[]={32,38,61,46};
            int a=x+keys[i];
            int len=keyWidth[i];
            frame({a,fy-10,len,21},p.edge,160);
            label({a,fy-12,len,24},k[i],13,p.accent,1,true);
            label({a+len+5,fy-12,keys[i+1]-keys[i]-len-4,24},title[i],13,p.muted);
        }
    }
    void render(bool error){background();heading();settings();footer(error);}
};
}
