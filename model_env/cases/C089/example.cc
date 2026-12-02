#include "component.hpp"
#include <iostream>
int main() { Frame frame{true,kNone}; auto inherited=kNone; std::cout << check(&frame,inherited); }
