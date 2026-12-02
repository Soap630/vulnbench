#include "component.hpp"
#include <iostream>
int main(){content::RenderFrameHost f{"main"};content::WebContentsImpl wc(&f,&f);std::string out;dispatch(&wc,true,false,{out});std::cout<<out;}
