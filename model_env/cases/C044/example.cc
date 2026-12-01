#include "component.hpp"
#include <iostream>

int main() {
    content::WebContents web{};
    WebContentsPermissionHelper helper{&web};
    content::RenderFrameHost page{&web, {{"https://docs.invalid/"}}};
    web.primary = &page;
    web.helper = &helper;
    web.document = {"https://docs.invalid/manual"};
    ElectronSerialDelegate{}.CanRequestPortPermission(&page);
    std::cout << web.context.manager.requests.size() << " callback\n";
}
