#include "result.hpp"
#include "component.hpp"
#include <iostream>
int main(){
    ElectronPermissionManager recorder; content::BrowserContext context{&recorder};
    content::RenderFrameHost child{{"Document"}};
    for (auto request : {usb::request,hid::request}) {
        for(auto* frame : {&child, static_cast<content::RenderFrameHost*>(nullptr)}){
            request(&context,frame,{"Service"});
            probe_output << recorder.record << "\n";
        }
        probe_output << request(nullptr,&child,{"Service"}) << "\n";
    }
}
