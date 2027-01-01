#include "Startup.hpp"
#include <ctime>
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
// Reads do not renew discovery records. Only fresh observations extend them.
bool expired(std::string const& key, time_t stamp) {
    if (key.empty() || key[0]!='n') return false;
    double age = difftime(time(nullptr),stamp);
    return age < 0 || age >= (key.compare(0,5,"npeer")==0 ? 6*3600 : 24*3600);
}
constexpr size_t maxEntry = 49 * 1024 * 1024;
uint32_t checksum(std::string const& key, char const* bytes, size_t count) {
    uLong seed = crc32(0, reinterpret_cast<Bytef const*>(key.data()), uInt(key.size()));
    return uint32_t(crc32(seed, reinterpret_cast<Bytef const*>(bytes), uInt(count)));
}
}
IndexCache& indexCache() { static IndexCache cache; return cache; }

bool IndexCache::allowed(std::string const& key, unsigned epoch) const {
    return !root.empty() && budget > 0 && epoch == generation && !key.empty() &&
        (key[0] == 'n' ? discovery : key[0] == 't' ? metadata : indexes) &&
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
        if (name[4]=='n' && (!discovery || expired(name.substr(4),st.st_mtime))) {
            if (!unlink(path.c_str())) continue;
        }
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

void IndexCache::configure(std::string const& dir, int64_t bytes, bool meta, bool video, bool network) {
    Guard guard(lock);
    root = dir; budget = std::max<int64_t>(0,bytes); metadata = meta; indexes = video; discovery = network;
    if (!root.empty()) {
        mkdir(root.c_str(),0700);
        unlink((root + "/pending").c_str());
        trim(budget);
    }
}
bool IndexCache::discoveryEnabled(unsigned epoch) { Guard guard(lock); return discovery && generation == epoch && !root.empty(); }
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
    bool ok = !fstat(fd,&st) && S_ISREG(st.st_mode) && st.st_size > 4 && !expired(key,st.st_mtime) &&
        (key[0]!='n' || st.st_size<=4096) &&
        st.st_size <= int64_t((key[0]=='t' ? 8*1024*1024 : maxEntry)+4) &&
        (!expected || expected == size_t(st.st_size-4)) &&
        pread(fd,&crc,4,0) == 4 && range(fd,0,size_t(st.st_size-4),data) &&
        crc == checksum(key,data.data(),data.size());
    if (ok) { if (key[0]!='n') utime(path.c_str(),nullptr); }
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

namespace ts {
std::string startupChecks(std::string const& dir) {
    if (mkdir(dir.c_str(),0700)) return "Startup optimization FAIL | temporary directory unavailable\n";
    int passed = 0, total = 0;
    auto check = [&](bool success) { ++total; if (success) ++passed; };
    std::string ep = "ABCDEF", data, got;
    check(startup::usable(ep));
    for (auto ip : {10,127,224}) {
        auto bad = ep; bad[0] = char(ip);
        check(!startup::usable(bad));
    }
    check(!startup::usable(std::string("\254\020ABCD",6)));
    check(!startup::usable(std::string("ABCD\0\0",6)));
    startup::append(data,ep,2);
    startup::append(data,ep,2);
    check(data==ep);
    startup::append(data,"GHIJKL",2);
    startup::append(data,"MNOPQR",2);
    check(startup::endpoints(data,2).size()==2);
    check(startup::endpoints(data,1).empty() && startup::endpoints(ep+"?",2).empty());
    auto token = startup::token("tracker1");
    check(startup::known(token,"tracker1") && !startup::known(token,"tracker2"));
    check(startup::Policy{}.target(10000,10,0,0)==10);
    check(startup::Policy{}.target(10000,10,3000,3)==6);
    check(startup::Policy{}.target(10000,10,1500,2)==8);
    check(startup::Policy{}.target(10000,10,800,3)==15);
    check(startup::Policy{}.target(10000,10,3000,1)==15);
    IndexCache test;
    test.configure(dir,1024,true,true,true);
    auto e = test.epoch();
    check(test.save("npeer-01",e,data.data(),data.size()) && test.load("npeer-01",e,got) && data==got);
    check(!test.load("npeer-02",e,got));
    check(test.save("ndht",e,data.data(),data.size()));
    time_t stamp = time(nullptr)-7*3600;
    struct utimbuf old = {stamp,stamp};
    utime((dir+"/tf1-npeer-01").c_str(),&old);
    utime((dir+"/tf1-ndht").c_str(),&old);
    check(!test.load("npeer-01",e,got) && test.load("ndht",e,got));
    old.modtime = 1;
    utime((dir+"/tf1-ndht").c_str(),&old);
    check(!test.load("ndht",e,got));
    check(test.save("ntrack-01",e,token.data(),token.size()) && test.save("t01",e,"abc",3));
    test.configure(dir,1024,true,true,false);
    check(!test.discoveryEnabled(e) && !test.save("ndht",e,data.data(),data.size()));
    test.configure(dir,1024,true,true,true);
    check(!test.load("ntrack-01",e,got) && test.load("t01",e,got));
    test.clear();
    check(!test.discoveryEnabled(e) && test.usage()==0);
    rmdir(dir.c_str());
    char result[128];
    snprintf(result,sizeof(result),"Startup optimization %s | %d/%d local checks\n",passed==total?"PASS":"FAIL",passed,total);
    return result;
}
}

namespace ts {
std::string bufferChecks() {
    int passed=0, total=0;
    auto check=[&](bool ok){ ++total; if (ok) ++passed; };
    using namespace startup;
    RateSample sample;
    check(!sample.observe(0,0) && !sample.observe(1,65536));
    check(!sample.observe(2,65536+524288));
    check(sample.observe(3,65536+524288)==262144);
    RateSample slow;
    check(!slow.observe(1,1024) && !slow.observe(3,2048));
    check(slow.observe(7,7168)==1024);
    Policy fast{1,10}, stable{2,10}, custom{3,17};
    check(Policy{}.target()==10);
    check(fast.target()==5);
    check(stable.target()==20);
    check(custom.target()==17 && custom.target(1000,10,500,5)==17);
    check(Policy{3,-1}.target()==3 && Policy{3,100}.target()==60);
    check(fast.target(1000,10,500,4)==3);
    check(stable.target(1000,10,50,2)==30);
    check(Policy{}.target(1000,10,110,3)==10);
    check(bytesFor(10000,100,5)==500);
    check(bytesFor(10000,0,5)==2*1024*1024);
    check(bounded(4096,0,2048)==Area(0,2047));
    check(bounded(4096,4000,500)==Area(4000,4095));
    check(bounded(50000000,0,50000000).second==24*1024*1024-1);
    struct Segment { int64_t time,cluster; };
    std::vector<Segment> segments{{0,10},{5000000000LL,100},{10000000000LL,200},{15000000000LL,300}};
    auto range=[&](double start,int seconds){ return mkvArea(400,10,segments,0,start,seconds); };
    check(range(0,0)==Area(10,99));
    check(range(0,10)==Area(10,199));
    check(range(6,3)==Area(100,199));
    check(range(10,5)==Area(200,299));
    check(range(16,10)==Area(300,399));
    check(mkvArea(400,10,segments,5,5,5)==Area(200,299));
    char result[128];
    snprintf(result,sizeof(result),"Intelligent buffering %s | %d/%d local checks\n",passed==total?"PASS":"FAIL",passed,total);
    return result;
}
}
