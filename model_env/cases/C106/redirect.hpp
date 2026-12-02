#include <string>
#include <memory>
namespace net {constexpr int ERR_UNSAFE_REDIRECT=1; inline std::string ErrorToString(int){return "policy";}}
struct Route {std::string name; bool network;};
namespace content {
inline bool allowed=true;
inline std::string queried;
inline bool IsSafeRedirectTarget(const Route& old, const Route& next) {queried=old.name+"->"+next.name;return allowed;}
}
namespace network {inline bool IsURLHandledByNetworkService(const Route& r){return r.network;}}
struct Info {Route new_url;};
struct Response {std::shared_ptr<int> headers;};
struct Request {Route url;};
struct Weak {bool alive=true; struct Ref {Weak* w;explicit operator bool() const{return w->alive;}}; Ref GetWeakPtr(){return {this};}};
struct Handler {
    Weak weak_factory_;
    bool loader_=true, end_on_error=false, abort_on_notice=false;
    std::string events;
    Request storage{{"Desk",true}}; Request* request_=&storage;
    void Emit(std::string name, const Info&, int*) {events+=name+"|"; if(abort_on_notice)loader_=false;}
    void Emit(std::string name, std::string reason) {events+=name+":"+reason+"|"; if(end_on_error)weak_factory_.alive=false;}
    void Cancel(){events+="cancel|";}
    void route(const Route& url_before_redirect,const Info& redirect_info,const Response& response_head){
