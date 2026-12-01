#pragma once
#include <map>
#include <string>
#include <utility>
#include <vector>

namespace url {
struct URL {
    std::string value;
    std::string spec() const { return value; }
};
struct Origin {
    URL url;
    URL GetURL() const { return url; }
};
}
namespace blink {
enum class PermissionType { SERIAL };
}
namespace base {
struct Value {
    struct Dict {
        std::map<std::string, std::string> values;
        void Set(std::string key, std::string value) { values[key] = value; }
    };
};
}
namespace content {
struct WebContents;
struct RenderFrameHost {
    WebContents* contents;
    url::Origin origin;
    url::Origin GetLastCommittedOrigin() const { return origin; }
};
}
struct Request {
    blink::PermissionType permission;
    content::RenderFrameHost* frame;
    url::URL origin;
    base::Value::Dict details;
};
struct ElectronPermissionManager {
    std::vector<Request> requests;
    bool response = false;
    bool CheckPermissionWithDetails(blink::PermissionType permission,
                                    content::RenderFrameHost* frame,
                                    url::URL origin, base::Value::Dict details) {
        requests.push_back({permission, frame, origin, std::move(details)});
        return response;
    }
};
struct WebContentsPermissionHelper;
namespace content {
struct BrowserContext {
    ElectronPermissionManager manager;
    ElectronPermissionManager* GetPermissionControllerDelegate() { return &manager; }
};
struct WebContents {
    BrowserContext context;
    WebContentsPermissionHelper* helper;
    RenderFrameHost* primary;
    url::URL document;
    static WebContents* FromRenderFrameHost(RenderFrameHost* frame) { return frame->contents; }
    RenderFrameHost* GetPrimaryMainFrame() { return primary; }
    BrowserContext* GetBrowserContext() { return &context; }
    url::URL GetLastCommittedURL() { return document; }
};
}
struct WebContentsPermissionHelper {
    content::WebContents* web_contents_;
    static WebContentsPermissionHelper* FromWebContents(content::WebContents* web) { return web->helper; }
    // INSERT_PRODUCTION_DECLARATIONS
};
struct ElectronSerialDelegate {
    bool CanRequestPortPermission(content::RenderFrameHost* frame);
};
