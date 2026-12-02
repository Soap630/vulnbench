#include "result.hpp"
#include "component.hpp"
#include <iostream>
int main(){
    for(int scenario=0;scenario<5;scenario++){
        Handler h;
        h.abort_on_notice = scenario==4;
        h.end_on_error = scenario==3;
        content::allowed=scenario<2;
        content::queried.clear();
        h.route({"Desk",true},{{"Notes",scenario==0}},{});
        probe_output << h.events << "/" << content::queried << "\n";
    }
}
