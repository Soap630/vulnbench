#include "result.hpp"
#include "component.hpp"
#include <iostream>
void example(Frame* f,gfx::RectF r){std::optional<gfx::RectF> out;popup(f,r,out);
    if(out)probe_output<<out->x<<","<<out->y<<","<<out->w<<","<<out->h<<"\n";else probe_output<<"hidden\n";}
int main(){View v{{10,20,50,30}};Frame f{&v}, absent{nullptr};
    example(&f,{1,2,3,4});example(&f,{45,25,10,10});example(&f,{-2,-3,8,9});example(&f,{65,50,4,5});example(&absent,{1,2,3,4});}
