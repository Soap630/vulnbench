#include "component.hpp"
#include <iostream>

int main() {
    Profile profile;
    Recorder child;
    collect(profile, &child);
    std::cout << child.events << "\n";
}
