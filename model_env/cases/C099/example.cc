#include "component.hpp"
#include <iostream>
int main(){View v{{10,20,50,30}};Frame f{&v};std::optional<gfx::RectF> out;popup(&f,{1,2,3,4},out);std::cout<<out->x;}
