#pragma once
#include <algorithm>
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
inline double seconds(int64_t size, double duration, int rate, int peers) {
    if (!(duration > 1) || size <= 0 || rate <= 0 || peers <= 0) return 15;
    double ratio = rate * duration / double(size);
    if (peers >= 3 && ratio >= 2.5) return 8;
    if (ratio >= 1.5 && peers >= 2) return 12;
    if (ratio < 1 || peers == 1) return 20;
    return 15;
}
}
}
