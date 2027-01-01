#include "../Engine/IndexCache.hpp"
#include <cstdio>
#include <unistd.h>
int main() {
    auto report = ts::cacheChecks("/tmp/tf-index-" + std::to_string(getpid()));
    std::fputs(report.c_str(),stdout);
    auto startup = ts::startupChecks("/tmp/tf-start-" + std::to_string(getpid()));
    std::fputs(startup.c_str(),stdout);
    auto buffer = ts::bufferChecks();
    std::fputs(buffer.c_str(),stdout);
    return buffer.find("Intelligent buffering PASS") != 0 || report.find("Index cache PASS") != 0 || startup.find("Startup optimization PASS") != 0;
}
