#include "IndexCache.hpp"
#include <algorithm>
#include <cstdio>
#include <dirent.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>
#include <utime.h>
#include <vector>
#include <zlib.h>

namespace ts {
namespace {
using Guard = std::lock_guard<std::mutex>;
constexpr size_t maxEntry = 49 * 1024 * 1024;
uint32_t checksum(std::string const& key, char const* bytes, size_t count) {
    uLong seed = crc32(0, reinterpret_cast<Bytef const*>(key.data()), uInt(key.size()));
    return uint32_t(crc32(seed, reinterpret_cast<Bytef const*>(bytes), uInt(count)));
}
}
IndexCache& indexCache() { static IndexCache cache; return cache; }

bool IndexCache::allowed(std::string const& key, unsigned epoch) const {
    return !root.empty() && budget > 0 && epoch == generation && !key.empty() &&
        (key[0] == 't' ? metadata : indexes) &&
        key.find_first_not_of("abcdefghijklmnopqrstuvwxyz0123456789-") == std::string::npos;
}

int64_t IndexCache::trim(int64_t limit) {
    if (root.empty()) return 0;
    DIR* dir = opendir(root.c_str());
    if (!dir) return 0;
    struct Entry { time_t time; int64_t size; std::string path; };
    std::vector<Entry> files;
    int64_t bytes = 0;
    while (auto e = readdir(dir)) {
        std::string name(e->d_name);
        if (name.compare(0, 4, "tf1-") != 0) continue;
        std::string path = root + "/" + name;
        struct stat st;
        if (lstat(path.c_str(), &st) || !S_ISREG(st.st_mode)) continue;
        files.push_back({st.st_mtime, st.st_size, path});
        bytes += st.st_size;
    }
    closedir(dir);
    if (bytes > limit) {
        std::sort(files.begin(), files.end(), [](Entry const& a, Entry const& b) { return a.time < b.time; });
        for (auto const& f : files) {
            if (bytes <= limit) break;
            if (!unlink(f.path.c_str())) bytes -= f.size;
        }
    }
    return bytes;
}

void IndexCache::configure(std::string const& dir, int64_t bytes, bool meta, bool video) {
    Guard guard(lock);
    root = dir; budget = std::max<int64_t>(0,bytes); metadata = meta; indexes = video;
    if (!root.empty()) {
        mkdir(root.c_str(),0700);
        unlink((root + "/pending").c_str());
        trim(budget);
    }
}
unsigned IndexCache::epoch() { Guard guard(lock); return generation; }
int64_t IndexCache::usage() { Guard guard(lock); return trim(budget); }
void IndexCache::clear() { Guard guard(lock); ++generation; trim(0); }

bool IndexCache::save(std::string const& key, unsigned epoch, char const* data, size_t length, int* descriptor) {
    Guard guard(lock);
    if (!allowed(key,epoch) || !length || length > maxEntry || int64_t(length+4) > budget) return false;
    std::string dest = root + "/tf1-" + key, temp = root + "/pending";
    mkdir(root.c_str(),0700);
    FILE* fp = fopen(temp.c_str(),"wb");
    if (!fp) return false;
    uint32_t crc = checksum(key,data,length);
    bool ok = fwrite(&crc,1,4,fp) == 4 && fwrite(data,1,length,fp) == length;
    if (fclose(fp) || !ok) { unlink(temp.c_str()); return false; }
    unlink(dest.c_str());
    int64_t room = budget - int64_t(length+4);
    if (trim(room) > room || rename(temp.c_str(),dest.c_str())) { unlink(temp.c_str()); return false; }
    if (descriptor) *descriptor = open(dest.c_str(),O_RDONLY | O_NOFOLLOW);
    return true;
}

bool IndexCache::range(int fd, int64_t offset, size_t count, std::string& out) {
    if (fd < 0 || offset < 0 || offset > int64_t(maxEntry) || !count || count > maxEntry - size_t(offset)) return false;
    out.resize(count);
    size_t got = 0;
    while (got < count) {
        ssize_t n = pread(fd,&out[got],count-got,4+offset+int64_t(got));
        if (n <= 0) { out.clear(); return false; }
        got += size_t(n);
    }
    return true;
}

bool IndexCache::load(std::string const& key, unsigned epoch, std::string& data, size_t expected, int* descriptor) {
    Guard guard(lock);
    if (!allowed(key,epoch)) return false;
    std::string path = root + "/tf1-" + key;
    int fd = open(path.c_str(),O_RDONLY | O_NOFOLLOW);
    if (fd < 0) return false;
    struct stat st;
    uint32_t crc;
    bool ok = !fstat(fd,&st) && S_ISREG(st.st_mode) && st.st_size > 4 &&
        st.st_size <= int64_t((key[0]=='t' ? 8*1024*1024 : maxEntry)+4) &&
        (!expected || expected == size_t(st.st_size-4)) &&
        pread(fd,&crc,4,0) == 4 && range(fd,0,size_t(st.st_size-4),data) &&
        crc == checksum(key,data.data(),data.size());
    if (ok) utime(path.c_str(),nullptr);
    else { unlink(path.c_str()); data.clear(); }
    if (ok && descriptor) *descriptor = fd;
    else close(fd);
    return ok;
}
}

namespace ts {
std::string cacheChecks(std::string const& dir) {
    if (mkdir(dir.c_str(),0700)) return "Index cache FAIL | temporary directory unavailable\n";
    int passed = 0, total = 0;
    auto check = [&](bool success) { ++total; if (success) ++passed; };
    std::string value("ab\0cdefg",8), got;
    {
        IndexCache first;
        first.configure(dir,36,true,true);
        check(first.save("t01",first.epoch(),value.data(),value.size()));
        check(first.save("p01-3",first.epoch(),value.data(),value.size()));
    }
    IndexCache second;
    second.configure(dir,36,true,true);
    auto generation = second.epoch();
    check(second.load("t01",generation,got) && got == value);
    check(!second.load("p01-4",generation,got));
    int fd = -1;
    check(second.load("p01-3",generation,got,8,&fd) && got == value);
    check(IndexCache::range(fd,2,3,got) && got == value.substr(2,3));
    check(second.save("m01-4",generation,value.data(),value.size()));
    check(second.load("m01-4",generation,got,8) && got == value);
    second.configure(dir,36,false,true);
    check(!second.load("t01",generation,got) && !second.save("t02",generation,value.data(),8));
    second.configure(dir,36,true,false);
    check(!second.load("p01-3",generation,got,8));
    second.configure(dir,36,true,true);
    struct utimbuf past = {1,1};
    utime((dir+"/tf1-t01").c_str(),&past);
    check(second.save("m01-5",generation,value.data(),8) && second.usage()==36 && !second.load("t01",generation,got));
    FILE* fp = fopen((dir+"/tf1-m01-4").c_str(),"r+b");
    if (fp) { int byte = fgetc(fp); rewind(fp); fputc(byte ^ 1,fp); fclose(fp); }
    check(fp && !second.load("m01-4",generation,got));
    second.configure(dir,12,true,true);
    check(second.usage() <= 12 && !second.save("p09",generation,"123456789",9));
    second.clear();
    check(!second.usage() && !second.save("t01",generation,value.data(),8));
    check(IndexCache::range(fd,1,4,got) && got == value.substr(1,4));
    if (fd >= 0) close(fd);
    rmdir(dir.c_str());
    char result[128];
    snprintf(result,sizeof(result),"Index cache %s | %d/%d local checks\n",passed == total ? "PASS" : "FAIL",passed,total);
    return result;
}
}
