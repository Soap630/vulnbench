#include "component.hpp"
#include <iostream>

int main() {
    Handler handler;
    handler.route({"Calendar", true}, {{"Planner", true}}, {});
    std::cout << handler.events << "\n";
}
