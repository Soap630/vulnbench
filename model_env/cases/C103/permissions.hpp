#include <string>
#include <utility>
namespace url {
struct URL {std::string label; std::string spec() const { return label; }};
struct Origin {std::string label; URL GetURL() const { return {label}; }};
}
namespace content {
struct RenderFrameHost {url::Origin origin; const url::Origin& GetLastCommittedOrigin() {return origin;}};
struct BrowserContext {void* delegate; void* GetPermissionControllerDelegate(){return delegate;}};
}
namespace base {struct DictValue {std::string value; void Set(const char*,std::string s){value=s;}};}
namespace blink {enum class PermissionType {USB,HID};}
struct ElectronPermissionManager {
    std::string record;
    bool CheckPermissionWithDetails(blink::PermissionType type,content::RenderFrameHost* frame,url::URL url,base::DictValue dict){
        record=(type==blink::PermissionType::USB ? "usb|" : "hid|")+url.label+"|"+dict.value+(frame?"|frame":"|service");
        return true;
    }
};
