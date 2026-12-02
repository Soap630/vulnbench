#include "component.hpp"
#include <iostream>
int main(){
    ElectronPermissionManager recorder; content::BrowserContext context{&recorder};
    content::RenderFrameHost child{{"Document"}};
    for (auto request : {usb::request,hid::request}) {
        for(auto* frame : {&child, static_cast<content::RenderFrameHost*>(nullptr)}){
            request(&context,frame,{"Service"});
            std::cout << recorder.record << "\n";
        }
        std::cout << request(nullptr,&child,{"Service"}) << "\n";
    }
}
