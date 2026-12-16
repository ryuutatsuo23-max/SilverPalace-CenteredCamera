#pragma once
// Included in namespace viewport. This option is separate from zoom, body
// meshes, pitch and material effects. No curve or object pointers are edited.
struct CloseUp {
    struct Distance {
        int at{},width{};
        double saved{};
        Scalar scalar(UObject* m)const{return {reinterpret_cast<Byte*>(m)+at,width};}
    };
    UClass* schema{};
    std::optional<FWeakObjectPtr> owner;
    Distance fade,hide;
    std::string details;
    bool supported=false,conflict=false;

    // Accept exactly one pair of camera distances with a common subject.
    // Unknown names, duplicate pairs and non-scalar fields are diagnostic only.
    void discover(UClass* cls) {
        schema=cls;fade={};hide={};supported=false;
        details.clear();
        if(!cls || cls->GetName()!=L"SPPlayerCameraManager")return;
        std::wstring subject;
        bool multiple=false;
        int left=1024;
        for(auto* p=cls->GetPropertyLink();p && --left;p=p->GetPropertyLinkNext()){
            auto name=p->GetName();
            if(name.size()>96)continue;
            auto key=name;
            for(auto& c:key)if(c>=L'A' && c<=L'Z')c=static_cast<wchar_t>(c+32);
            if(key.find(L"fade")==Name::npos && key.find(L"hide")==Name::npos &&
               key.find(L"hidden")==Name::npos && key.find(L"dither")==Name::npos)continue;
            if(details.size()<360)details+=" "+label(name);
            const int n=p->GetElementSize(),off=p->GetOffset_Internal();
            if(p->GetArrayDim()!=1 || off<=0 || off>cls->GetPropertiesSize()-n ||
               !((n==4 && kind(p,L"FloatProperty")) || (n==8 && kind(p,L"DoubleProperty"))))continue;
            for(auto prefix:{L"character",L"player",L"self",L"pawn",L"playercharacter",L"camera",
                             L"owner",L"role",L"charactercamera",L"localplayer",L"model",L""}){
                Name part(key);
                if(!part.starts_with(prefix))continue;
                part.remove_prefix(Name(prefix).size());
                bool f=part==L"fadedistance" || part==L"fadeoutdistance" || part==L"fadestartdistance";
                bool h=part==L"hidedistance" || part==L"hiddendistance";
                if(!f && !h)continue;
                auto& slot=f?fade:hide;
                if(slot.at || ((fade.at || hide.at) && subject!=prefix))multiple=true;
                subject=prefix;
                slot={off,n};
                break;
            }
        }
        supported=left>0 && !multiple && fade.at && hide.at &&
            (fade.at+fade.width<=hide.at || hide.at+hide.width<=fade.at);
    }
    void restore() {
        if(!owner)return;
        auto* m=owner->Get();
        owner.reset();
        if(!m || m->GetClassPrivate()!=schema)return;
        for(auto d:{fade,hide}){
            auto s=d.scalar(m);
            if(s.value()==d.saved)continue;
            // Do not compete with another camera writer. Restore only our own zeros.
            if(s.value()!=0 || !s.assign(d.saved) || s.value()!=d.saved)conflict=true;
        }
    }
    const char* update(UObject* m,bool enable,bool external) {
        restore();
        if(external)return "external";
        if(conflict)return "conflict";
        if(!m || !m->GetClassPrivate())return "unknown";
        if(m->GetClassPrivate()!=schema)discover(m->GetClassPrivate());
        if(!supported)return "unavailable";
        fade.saved=fade.scalar(m).value();
        hide.saved=hide.scalar(m).value();
        if(!(fade.saved>=0 && fade.saved<=400 && hide.saved>=0 && hide.saved<=400))return "unavailable";
        if(!enable)return "ready";
        if(!fade.saved && !hide.saved)return "already clear";
        if((fade.saved>0 && fade.saved<0.01) || (hide.saved>0 && hide.saved<0.01))return "unavailable";
        owner.emplace(m);
        if(owner->Get()!=m){owner.reset();return "unknown";}
        if(!fade.scalar(m).assign(0) || !hide.scalar(m).assign(0)){
            restore();conflict=true;return "conflict";
        }
        return "applied";
    }
};
static thread_local CloseUp visibility;
