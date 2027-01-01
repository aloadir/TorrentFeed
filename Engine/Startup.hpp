#pragma once
#include <algorithm>
#include <utility>
#include <cstdint>
#include <string>
#include <vector>
#include <zlib.h>

namespace ts {
namespace startup {
// Compact IPv4 records use network byte order. Never persist LAN, special-use
// or multicast addresses, incoming ephemeral ports, or duplicate endpoints.
inline bool usable(std::string const& endpoint) {
    if (endpoint.size()!=6) return false;
    auto b = reinterpret_cast<unsigned char const*>(endpoint.data());
    if (!b[0] || b[0]==10 || b[0]==127 || b[0]>=224 || (!b[4] && !b[5])) return false;
    if (b[0]==100 && b[1]>=64 && b[1]<=127) return false;
    if (b[0]==169 && b[1]==254) return false;
    if (b[0]==172 && b[1]>=16 && b[1]<=31) return false;
    if (b[0]==192 && (b[1]==168 || b[1]==0 || (b[1]==88 && b[2]==99))) return false;
    if (b[0]==198 && (b[1]==18 || b[1]==19 || (b[1]==51 && b[2]==100))) return false;
    if (b[0]==203 && b[1]==0 && b[2]==113) return false;
    return true;
}
inline void append(std::string& out, std::string const& ep, size_t limit) {
    if (out.size() >= limit*6 || !usable(ep)) return;
    for (size_t i=0;i<out.size();i+=6) if (!out.compare(i,6,ep)) return;
    out += ep;
}
inline std::vector<std::string> endpoints(std::string const& data, size_t limit) {
    std::vector<std::string> result;
    if (data.size()%6 || data.size()>6*limit) return result;
    for (size_t i=0;i<data.size();i+=6) {
        std::string ep = data.substr(i,6);
        if (usable(ep)) result.push_back(ep);
    }
    return result;
}
// A tracker token only changes the order of URLs supplied by the current magnet.
inline std::string token(std::string const& url) {
    uint32_t id = uint32_t(crc32(0,reinterpret_cast<Bytef const*>(url.data()),uInt(url.size())));
    return std::string(reinterpret_cast<char const*>(&id),sizeof(id));
}
inline bool known(std::string const& tokens, std::string const& url) {
    std::string id = token(url);
    for (size_t i=0;i+4<=tokens.size();i+=4) if (!tokens.compare(i,4,id)) return true;
    return false;
}
// Presets use one measured adjustment during startup. Custom stays fixed.
struct RateSample {
    double since = -1;
    int64_t baseline = 0;
    // Discard the first partial burst. Measure new payload for at least two
    // seconds, allowing slow peers up to six seconds to deliver 256 KiB.
    int observe(double now, int64_t received) {
        if (received<=0) return 0;
        if (since<0 || received<baseline) { since=now; baseline=received; return 0; }
        double span=now-since;
        int64_t bytes=received-baseline;
        if (span<2 || (span<6 && bytes<262144) || bytes<=0) return 0;
        return int(std::min(2147483647.,bytes/span));
    }
};
struct Policy {
    int mode = 0, custom = 10;
    char const* name() const {
        return mode==1 ? "Fast" : mode==2 ? "Stable" : mode==3 ? "Custom" : "Balanced";
    }
    int target(int64_t size=0, double duration=0, int rate=0, int peers=0) const {
        if (mode==3) return std::max(3,std::min(60,custom));
        int base = mode==1 ? 5 : mode==2 ? 20 : 10;
        if (!(duration>1) || size<=0 || rate<=0 || peers<=0) return base;
        double ratio = rate * duration / double(size);
        if (ratio<1 || peers==1) return base + base/2;
        if (ratio>=2.5 && peers>=3) return base/2 + 1;
        if (ratio>=1.5 && peers>=2) return base*4/5;
        return base;
    }
};
using Area = std::pair<int64_t,int64_t>; // inclusive, relative to the selected file
inline Area bounded(int64_t size, int64_t from, int64_t length, int64_t cap=24*1024*1024) {
    // Never demand a whole extra piece when the end falls on a boundary.
    return {from,from+std::min(size-from,std::min(cap,std::max<int64_t>(1,length)))-1};
}
// The player probes the opening segment even on resume.
template<class Segments>
Area mkvArea(int64_t size, int64_t first, Segments const& segments, double origin, double start, int seconds, int64_t cap=24*1024*1024) {
    int64_t from=first, end=size;
    for (auto const& s:segments) {
        double t=double(s.time)/1e9-origin;
        if (s.cluster<0 || s.cluster>=size) continue;
        if (start>0 && t<=start) from=s.cluster;
        if (t>=start+seconds && s.cluster>from && t>start) { end=s.cluster; break; }
    }
    if (from<0 || from>=size) return {0,-1};
    return bounded(size,from,end-from,cap);
}
inline int64_t bytesFor(int64_t size, double duration, int seconds) {
    return duration>1 ? int64_t(std::min(24.*1024*1024,double(size)*seconds/duration)) : 2*1024*1024;
}
}
}
