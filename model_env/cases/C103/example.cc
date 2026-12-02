#include "component.hpp"
#include <iostream>

int main() {
    ElectronPermissionManager recorder;
    content::BrowserContext browser{&recorder};
    content::RenderFrameHost page{{"Notebook"}};
    usb::request(&browser, &page, {"Workspace"});
    std::cout << recorder.record << "\n";
}
