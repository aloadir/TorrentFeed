#include "PieceStore.hpp"
#include "IndexCache.hpp"
#include <libtorrent/hasher.hpp>
#include <iostream>
#include <unistd.h>
#include <sys/stat.h>
#include <fstream>
using namespace ts;
#define REQUIRE(cond) if(!(cond)) {std::cerr<<__LINE__<<" FAIL\n";return 1;}
int main(){
    std::string dir="/tmp/tf-full-"+std::to_string(getpid()), hash(40,'a');
    mkdir(dir.c_str(),0700);
    auto& idx=indexCache();
    idx.configure(dir+"/Indexes",250000000,true,true);
    REQUIRE(idx.save("t01",idx.epoch(),"test",4))
    auto& pc=pieceStore();
    pc.configure(dir+"/Pieces",500000000,{hash});
    for (int size:{4<<20,32<<20}) {
        std::string data(size,'z');
        auto digest=libtorrent::hasher(data.data(),size).final();
        auto verify=[&](char const* d,int n){ return libtorrent::hasher(d,n).final()==digest; };
        auto f=pc.open(hash,4);
        REQUIRE(pc.save(f,0,data.data(),size))
        REQUIRE(pc.save(f,42,data.data(),size))
        PieceStore reopened;
        reopened.configure(dir+"/Pieces",500000000,{hash});
        auto again=reopened.open(hash,4);
        auto one=reopened.load(again,0,size,verify);
        REQUIRE(one && reopened.load(again,42,size,verify))
        REQUIRE(!reopened.load(reopened.open(hash,3),0,size,verify))
        idx.clear();
        REQUIRE(pc.usage()==size*2)
        REQUIRE(idx.save("t01",idx.epoch(),"test",4))
        std::fstream bad(dir+"/Pieces/"+f.prefix()+"42",std::ios::in|std::ios::out|std::ios::binary);
        bad.put('A');bad.close();
        REQUIRE(!pc.load(f,42,size,verify) && pc.usage()==size)
        pc.clear();
        REQUIRE(!pc.usage() && one.get()[size-1]=='z' && idx.usage()==8)
        std::cout<<size/(1<<20)<<" MiB verification, reopen, corruption, clear isolation PASS\n";
    }
    idx.clear();
    rmdir((dir+"/Pieces").c_str());rmdir((dir+"/Indexes").c_str());rmdir(dir.c_str());
}
