// Standalone fixture for the MP4 resume hint. No network or video data.
#include "../Engine/Subtitles.hpp"
#include <cassert>
#include <cstdio>
#include <initializer_list>
using std::string;
static string words(std::initializer_list<unsigned> values) {
    string bytes;
    for (unsigned n:values)
        for (int bits=24;bits>=0;bits-=8) bytes+=char(n>>bits);
    return bytes;
}
static string box(string type, string body) {
    return words({unsigned(body.size()+8)})+type+body;
}
static string movie(bool wide, bool fixed) {
    string table=box("stts",words({0,1,12,1000}))
        +box("stss",words({0,4,1,4,7,10}))
        +box("stsc",words({0,2,1,8,1,2,4,1}))
        +box("stsz",fixed?words({0,10,12}):words({0,0,12,10,20,10,10,10,10,10,10,20,10,10,10}))
        +(wide?box("co64",words({0,2,1,100,1,300})):box("stco",words({0,2,100,300})));
    string media=box("hdlr",words({0,0})+"vide")+box("mdhd",words({0,0,0,1000}))
        +box("minf",box("stbl",table));
    return box("moov",box("trak",box("mdia",media)));
}
int main() {
    for (bool wide:{false,true}) for (bool fixed:{false,true}) {
        string index=movie(wide,fixed);
        int64_t base=wide?4294967296LL:0;
        assert(ts::videoSyncOffset(index,4.5)==base+(fixed?130:140));
        assert(ts::videoSyncOffset(index,6.0)==base+(fixed?160:170));
        assert(ts::videoSyncOffset(index,10.5)==base+(fixed?310:320));
        assert(ts::videoSyncOffset(index,12)<0);
        assert(ts::videoSyncOffset(index,0)<0);
        for (size_t i=0;i<index.size();++i)
            assert(ts::videoSyncOffset(index.substr(0,i),8)<0);
    }
    puts("MP4 resume PASS | 32/64-bit offsets, fixed/variable sample sizes and truncated indexes");
}
