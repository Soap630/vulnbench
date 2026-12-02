#include "component.hpp"
#include <iostream>
int main() {
    for (auto s : {"notes","A-1+b.c","1notes","notes app","", "笔记"}) {
        std::cout << Browser::route0(s) << Browser::route1(s) << Browser::route2(s) << "\n";
    }
}
