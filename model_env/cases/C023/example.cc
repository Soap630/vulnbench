#include <iostream>
#include "component.hpp"
int main() {
    char label[8]{};
    font_glyph_to_string(0, 2, label, sizeof(label));
    std::cout << registration << " " << checked_size << " " << recorded_size << "\n";
}
