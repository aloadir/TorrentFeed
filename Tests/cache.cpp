#include "../Engine/IndexCache.hpp"
#include <cstdio>
#include <unistd.h>
int main() {
    auto report = ts::cacheChecks("/tmp/tf-index-" + std::to_string(getpid()));
    std::fputs(report.c_str(),stdout);
    return report.find("Index cache PASS") != 0;
}
