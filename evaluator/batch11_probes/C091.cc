#include "component.hpp"
#include <iostream>
int main(){
    content::RenderFrameHost top{"main"}, child{"child"};
    for (content::RenderFrameHost* requester : {&top,&child,static_cast<content::RenderFrameHost*>(nullptr)}){
        content::WebContentsImpl wc(&top,requester);std::string out;dispatch(&wc,true,false,{out});std::cout<<out<<"\n";
    }
    content::WebContentsImpl wc(&top,&child);std::string out;dispatch(&wc,false,true,{out});std::cout<<out<<"\n";
}
