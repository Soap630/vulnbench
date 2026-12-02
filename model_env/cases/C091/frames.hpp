#include <string>
#include <utility>
namespace content {
struct RenderFrameHost {std::string label;};
struct WebContents {virtual ~WebContents()=default;};
struct WebContentsImpl:WebContents {
    RenderFrameHost *root, *requester;
    WebContentsImpl(RenderFrameHost* a, RenderFrameHost* b):root(a),requester(b){}
    RenderFrameHost* GetPointerLockRequestingFrame(){return requester;}
    RenderFrameHost* mouse_lock_widget_for_testing(){return root;}
};
}
namespace blink { enum class PermissionType {POINTER_LOCK}; }
struct Callback {std::string& out;void Run(content::WebContents*,bool gesture,bool previous,bool allowed){
    out=std::string(allowed?"yes":"no")+(gesture?"+":"-")+(previous?"+":"-");}};
namespace base {
struct Bound {Callback cb;content::WebContents* wc;bool gesture,previous;};
inline Bound BindOnce(Callback cb,content::WebContents* wc,bool g,bool p){return {cb,wc,g,p};}
}
inline content::RenderFrameHost* FrameForLockWidget(content::WebContents*,content::RenderFrameHost* widget){return widget;}
inline void RequestPermission(content::RenderFrameHost* frame,blink::PermissionType,base::Bound bound,bool){
    bound.cb.Run(bound.wc,bound.gesture,bound.previous,true);bound.cb.out+=(frame?frame->label:"none");
}
inline void dispatch(content::WebContents* web_contents_, bool user_gesture,bool last_unlocked_by_target,Callback callback){
