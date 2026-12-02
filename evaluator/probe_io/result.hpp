#include <cstdlib>
#include <fstream>

inline std::ofstream probe_output{std::getenv("VULNBENCH_RESULT")};
