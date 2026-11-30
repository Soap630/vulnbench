#include <iostream>
#include "component.hpp"
int main(){
    Component component; component.backing.roots["/notes"]=1; component.show("/notes/log.txt");
    for (const auto& action:actions) std::cout << action << "\n";
}
