// Local only. Use a bound socket before and after listen to test both outcomes.
#include "../App/TFProbe.h"
#include <assert.h>
#include <netinet/in.h>
#include <stdio.h>

int main(void) {
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    assert(fd >= 0);
    struct sockaddr_in local = {0};
    local.sin_family = AF_INET;
    local.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    socklen_t len = sizeof(local);
    assert(!bind(fd, (struct sockaddr *)&local, len));
    assert(!getsockname(fd, (struct sockaddr *)&local, &len));
    char port[8];
    snprintf(port, sizeof(port), "%d", ntohs(local.sin_port));
    TFProbeResult blocked = TFProbe("127.0.0.1", port);
    assert(!blocked.dns && blocked.tried && blocked.tcp == ECONNREFUSED);
    assert(!listen(fd, 1));
    TFProbeResult ok = TFProbe("127.0.0.1", port);
    assert(!ok.dns && ok.v4 && ok.tried && !ok.tcp);
    close(fd);
    TFProbeResult bad = TFProbe("invalid name", port);
    assert(bad.dns && !bad.tried);
    puts("DNS and TCP probe tests passed");
}
