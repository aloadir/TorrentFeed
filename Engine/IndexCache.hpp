#pragma once
#include <cstdint>
#include <mutex>
#include <string>

namespace ts {
// Keys are generated from the torrent hash, file index, size and exact byte range.
// A generation prevents an in-flight download from undoing Clear.
class IndexCache {
    std::mutex lock;
    std::string root;
    int64_t budget = 0;
    unsigned generation = 1;
    bool metadata = true, indexes = true, discovery = true;
    int64_t trim(int64_t limit);
    bool allowed(std::string const& key, unsigned epoch) const;
public:
    void configure(std::string const& dir, int64_t bytes, bool meta, bool video, bool network = true);
    unsigned epoch();
    bool discoveryEnabled(unsigned epoch);
    int64_t usage();
    void clear();
    bool save(std::string const& key, unsigned epoch, char const* data, size_t length, int* descriptor = nullptr);
    bool load(std::string const& key, unsigned epoch, std::string& data, size_t expected = 0, int* descriptor = nullptr);
    static bool range(int fd, int64_t offset, size_t count, std::string& out);
};
IndexCache& indexCache();
std::string bufferChecks();
std::string startupChecks(std::string const& dir);
std::string cacheChecks(std::string const& temporaryDirectory);
}
