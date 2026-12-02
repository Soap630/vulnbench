#include <algorithm>
#include <optional>
namespace gfx {
struct PointF { float x=0,y=0; PointF()=default; PointF(float x,float y):x(x),y(y){} };
struct Size { int w,h; int width()const{return w;} int height()const{return h;} };
struct RectF {
    float x,y,w,h;
    PointF origin()const{return {x,y};}
    Size size()const{return {int(w),int(h)};}
    void set_origin(PointF p){x=p.x;y=p.y;}
    bool IsEmpty()const{return w<=0||h<=0;}
    void Intersect(RectF r){
        float right=std::min(x+w,r.x+r.w),bottom=std::min(y+h,r.y+r.h);
        x=std::max(x,r.x);y=std::max(y,r.y);w=right-x;h=bottom-y;
    }
};
inline RectF BoundingRect(PointF a,PointF b){return {a.x,a.y,b.x-a.x,b.y-a.y};}
}
struct View {
    gfx::RectF viewport;
    gfx::PointF TransformPointToRootCoordSpaceF(gfx::PointF p)const{return {p.x+viewport.x,p.y+viewport.y};}
    gfx::RectF GetViewBounds()const{return viewport;}
};
struct Frame {View* view; View* GetView(){return view;}};
inline void popup(Frame* render_frame_host_,gfx::RectF bounds,std::optional<gfx::RectF>& result){
