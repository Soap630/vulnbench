#include "result.hpp"
#include "component.hpp"
#include <iostream>
int main() {
    for (auto s : {"notes","A-1+b.c","1notes","notes app","", "笔记"}) {
        probe_output << Browser::route0(s) << Browser::route1(s) << Browser::route2(s) << "\n";
    }
}
