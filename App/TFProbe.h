// A separate reachability sample, never a claim about the timed-out connection.
// Run off main. No HTTP data, addresses or credentials are sent or logged.
#include <netdb.h>
#include <sys/socket.h>
#include <poll.h>
#include <unistd.h>
#include <errno.h>
#include <fcntl.h>

typedef struct { int dns, v4, v6, tcp, tried; } TFProbeResult;
static TFProbeResult TFProbe(const char *host, const char *port) {
    struct addrinfo hints = {0}, *list = NULL;
    hints.ai_socktype = SOCK_STREAM;
    TFProbeResult result = {0};
    result.dns = getaddrinfo(host, port, &hints, &list);
    if (result.dns) return result;
    struct addrinfo *first4 = NULL, *first6 = NULL;
    for (struct addrinfo *a = list; a; a = a->ai_next) {
        if (a->ai_family == AF_INET) { result.v4++; if (!first4) first4 = a; }
        if (a->ai_family == AF_INET6) { result.v6++; if (!first6) first6 = a; }
    }
    for (int i = 0; i < 2; ++i) {
        struct addrinfo *a = i ? first6 : first4;
        if (!a) continue;
        result.tried++;
        int fd = socket(a->ai_family, SOCK_STREAM, 0);
        if (fd < 0) { result.tcp = errno; continue; }
        result.tcp = 0;
        if (fcntl(fd, F_SETFL, O_NONBLOCK) < 0) result.tcp = errno;
        else if (connect(fd, a->ai_addr, a->ai_addrlen) < 0) {
            result.tcp = errno;
            if (result.tcp == EINPROGRESS) {
                struct pollfd event = {fd, POLLOUT, 0};
                int n = poll(&event, 1, 1200);
                socklen_t len = sizeof(result.tcp);
                if (n <= 0) result.tcp = n ? errno : ETIMEDOUT;
                else if (getsockopt(fd, SOL_SOCKET, SO_ERROR, &result.tcp, &len) < 0) result.tcp = errno;
            }
        }
        close(fd);
        if (!result.tcp) break;
    }
    freeaddrinfo(list);
    return result;
}
