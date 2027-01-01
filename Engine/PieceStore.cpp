#include "PieceStore.hpp"
#include <algorithm>
#include <cstdio>
#include <dirent.h>
#include <fcntl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <unistd.h>
#include <utime.h>
#include <vector>

namespace ts {
namespace {
using Guard = std::lock_guard<std::mutex>;
constexpr int maxPiece = 32*1024*1024;
bool safe(std::string const& hash) {
    return hash.size()==40 && hash.find_first_not_of("0123456789abcdef")==std::string::npos;
}
}
PieceStore& pieceStore() { static PieceStore store; return store; }
std::string PieceStore::File::prefix() const {
    return "v1-"+hash+"-"+std::to_string(index)+"-";
}
bool PieceStore::valid(File const& file) const {
    return file.generation==generation && file.index>=0 && !root.empty() && budget>0 &&
        safe(file.hash) && following.count(file.hash);
}
bool PieceStore::allowed(File const& file) { Guard guard(lock); return valid(file); }
PieceStore::File PieceStore::open(std::string const& hash, int index) {
    Guard guard(lock);
    return {hash,index,generation};
}
void PieceStore::configure(std::string dir, int64_t limit, Hashes hashes) {
    Guard guard(lock);
    if (root!=dir) {
        ++generation;
        root=dir;
        if (!root.empty()) {
            mkdir(root.c_str(),0700);
            unlink((root+"/pending").c_str());
        }
    }
    budget=std::max<int64_t>(0,limit);
    following=std::move(hashes);
    trim(budget);
}
int64_t PieceStore::trim(int64_t limit, File const* file, std::set<int> const* keep) {
    if (root.empty()) return 0;
    DIR* d=opendir(root.c_str());
    if (!d) return 0;
    std::string prefix=file?file->prefix():"";
    std::set<std::string> names;
    if (keep) for (int p:*keep) names.insert(prefix+std::to_string(p));
    struct Entry { time_t stamp; int64_t size; std::string path; };
    std::vector<Entry> entries;
    int64_t total=0;
    while (auto item=readdir(d)) {
        std::string name=item->d_name;
        if (name.compare(0,3,"v1-")) continue;
        std::string path=root+"/"+name;
        struct stat st;
        if (lstat(path.c_str(),&st) || !S_ISREG(st.st_mode)) continue;
        bool obsolete=file && !name.compare(0,prefix.size(),prefix) && !names.count(name);
        if ((!limit || obsolete || !following.count(name.substr(3,40))) && !unlink(path.c_str())) continue;
        total+=st.st_size;
        entries.push_back({st.st_mtime,st.st_size,path});
    }
    closedir(d);
    if (total>limit) {
        std::sort(entries.begin(),entries.end(),[](Entry const& a, Entry const& b){ return a.stamp<b.stamp; });
        for (auto const& entry:entries) {
            if (total<=limit) break;
            if (!unlink(entry.path.c_str())) total-=entry.size;
        }
    }
    return total;
}
void PieceStore::retain(File const& file, std::set<int> const& keep) {
    Guard guard(lock);
    if (valid(file)) trim(budget,&file,&keep);
}
void PieceStore::clear() { Guard guard(lock); ++generation; trim(0); }
int64_t PieceStore::usage() { Guard guard(lock); return trim(budget); }

PieceStore::Mapping PieceStore::load(File const& file, int piece, int length, Verify const& verify) {
    if (piece<0 || length<=0 || length>maxPiece) return {};
    std::string path;
    int fd;
    {
        Guard guard(lock);
        if (!valid(file)) return {};
        path=root+"/"+file.prefix()+std::to_string(piece);
        fd=::open(path.c_str(),O_RDONLY|O_NOFOLLOW);
    }
    if (fd<0) return {};
    struct stat st;
    if (fstat(fd,&st) || !S_ISREG(st.st_mode)) { close(fd); return {}; }
    bool sized=st.st_size==length;
    void* addr=sized?mmap(nullptr,length,PROT_READ,MAP_PRIVATE,fd,0):MAP_FAILED;
    close(fd);
    if (sized && addr==MAP_FAILED) return {};
    Mapping data;
    if (sized) {
        data=Mapping(static_cast<char const*>(addr),[length](char const* p){ munmap(const_cast<char*>(p),length); });
        if (!verify(data.get(),length)) data.reset();
    }
    Guard guard(lock);
    struct stat now;
    if (!valid(file) || lstat(path.c_str(),&now) || now.st_ino!=st.st_ino) return {};
    if (!data) unlink(path.c_str()); else utime(path.c_str(),nullptr);
    return data;
}

bool PieceStore::save(File const& file, int piece, char const* data, int length) {
    if (!data || piece<0 || length<=0 || length>maxPiece) return false;
    Guard one(writer);
    std::string path,temp;
    {
        Guard guard(lock);
        if (!valid(file) || length>budget) return false;
        path=root+"/"+file.prefix()+std::to_string(piece);
        temp=root+"/pending";
        mkdir(root.c_str(),0700);
        struct statvfs space;
        if (!statvfs(root.c_str(),&space) &&
            int64_t(space.f_bavail)*int64_t(space.f_frsize) < length+64LL*1024*1024) return false;
    }
    // Source is a shared libtorrent read_piece_alert for a completed piece.
    // Do not hold the settings lock during the write or duplicate its buffer.
    int fd=::open(temp.c_str(),O_CREAT|O_EXCL|O_WRONLY|O_NOFOLLOW,0600);
    if (fd<0) return false;
    int offset=0;
    while (offset<length) {
        ssize_t n=write(fd,data+offset,length-offset);
        if (n<=0) break;
        offset+=int(n);
    }
    bool ok=!close(fd) && offset==length;
    Guard guard(lock);
    if (ok && valid(file) && length<=budget) {
        unlink(path.c_str());
        if (trim(budget-length)<=budget-length && !rename(temp.c_str(),path.c_str())) return true;
    }
    unlink(temp.c_str());
    return false;
}
}

namespace ts {
std::string pieceChecks(std::string const& dir) {
    if (mkdir(dir.c_str(),0700)) return "Video piece cache FAIL | temporary directory unavailable\n";
    int passed=0,total=0;
    auto check=[&](bool ok){ ++total; if (ok) ++passed; };
    std::string hash(40,'a'), other(40,'b');
    auto verify=[](char const* data,int n){ return std::string(data,n)=="test"; };
    {
        PieceStore writer;
        writer.configure(dir,16,{hash});
        auto file=writer.open(hash,3);
        check(writer.allowed(file));
        check(!writer.allowed(writer.open(other,3)));
        check(!writer.allowed(writer.open(hash,-1)));
        check(!writer.save(writer.open(other,3),0,"test",4));
        check(writer.save(file,1,"test",4));
        check(writer.save(file,2,"test",4) && writer.usage()==8);
    }
    PieceStore cache;
    cache.configure(dir,16,{hash});
    auto file=cache.open(hash,3), sibling=cache.open(hash,4);
    auto held=cache.load(file,1,4,verify);
    check(bool(held));
    check(!cache.load(sibling,1,4,verify));
    check(!cache.load(file,0,4,verify));
    check(cache.save(sibling,1,"test",4));
    cache.retain(file,{2});
    check(!cache.load(file,1,4,verify) && cache.usage()==8);
    check(bool(cache.load(sibling,1,4,verify)));
    check(!cache.load(file,2,3,verify) && cache.usage()==4);
    check(cache.save(file,2,"bad!",4) && !cache.load(file,2,4,verify) && cache.usage()==4);
    check(!cache.save(file,3,"test",0) && !cache.save(file,-1,"test",4));
    check(cache.save(file,2,"test",4));
    struct utimbuf old={1,1};
    utime((dir+"/"+sibling.prefix()+"1").c_str(),&old);
    cache.configure(dir,4,{hash});
    check(cache.usage()==4 && !cache.load(sibling,1,4,verify) && cache.load(file,2,4,verify));
    check(!cache.save(file,0,"large",5));
    cache.configure(dir,16,{other});
    check(!cache.usage() && !cache.save(file,0,"test",4));
    cache.configure(dir,16,{hash});
    check(cache.save(file,1,"test",4));
    cache.clear();
    check(!cache.usage() && !cache.save(file,2,"test",4));
    check(held && verify(held.get(),4));
    check(cache.save(cache.open(hash,3),1,"test",4));
    cache.clear();
    rmdir(dir.c_str());
    char result[128];
    snprintf(result,sizeof(result),"Video piece cache %s | %d/%d local checks\n",passed==total?"PASS":"FAIL",passed,total);
    return result;
}
}
