#pragma once
#include <cstdint>
#include <functional>
#include <memory>
#include <mutex>
#include <set>
#include <string>

namespace ts {
// Raw, complete torrent pieces. Mappings stay valid across unlink/eviction.
class PieceStore {
public:
    using Hashes = std::set<std::string>;
    using Mapping = std::shared_ptr<char const>;
    using Verify = std::function<bool(char const*,int)>;
    struct File {
        std::string hash;
        int index;
        unsigned generation;
        std::string prefix() const;
    };
    void configure(std::string dir, int64_t limit, Hashes hashes);
    File open(std::string const& hash, int index);
    bool allowed(File const& file);
    Mapping load(File const& file, int piece, int length, Verify const& verify);
    bool save(File const& file, int piece, char const* data, int length);
    void retain(File const& file, std::set<int> const& keep);
    void clear();
    int64_t usage();
private:
    std::mutex lock, writer;
    std::string root;
    int64_t budget = 0;
    unsigned generation = 1;
    Hashes following;
    bool valid(File const& file) const;
    int64_t trim(int64_t limit, File const* file=nullptr, std::set<int> const* keep=nullptr);
};
PieceStore& pieceStore();
std::string pieceChecks(std::string const& dir);
}
