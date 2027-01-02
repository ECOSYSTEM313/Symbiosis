// WinSock adapter for station_io.zig. The window owns WSAStartup and WSACleanup.
#define WIN32_LEAN_AND_MEAN
#include <winsock2.h>
#include <ws2tcpip.h>
#include <mstcpip.h>
#include <windows.h>
#include <bcrypt.h>
#include <stdint.h>

// Zig keeps the handle in an isize and reserves negative values for errors.
static int prepare(SOCKET s) {
    u_long nonblocking = 1;
    return s <= INTPTR_MAX &&
           SetHandleInformation((HANDLE)s, HANDLE_FLAG_INHERIT, 0) &&
           ioctlsocket(s, FIONBIO, &nonblocking) == 0;
}

// The discovery socket has no listen queue. Both ports use host byte order
// at the boundary with Zig, including ephemeral ports returned by getsockname.
intptr_t tablet_bind(uint16_t port, int backlog) {
    const int tcp = backlog > 0;
    SOCKET s = WSASocketW(AF_INET, tcp ? SOCK_STREAM : SOCK_DGRAM,
                         tcp ? IPPROTO_TCP : IPPROTO_UDP, NULL, 0,
                         WSA_FLAG_OVERLAPPED | WSA_FLAG_NO_HANDLE_INHERIT);
    if (s == INVALID_SOCKET) return -1;
    const BOOL yes = TRUE;
    struct sockaddr_in local = {0};
    local.sin_family = AF_INET;
    local.sin_port = htons(port);
    local.sin_addr.s_addr = htonl(INADDR_ANY);
    if (!prepare(s) ||
        setsockopt(s, SOL_SOCKET, tcp ? SO_EXCLUSIVEADDRUSE : SO_BROADCAST,
                   (const char *)&yes, sizeof yes) != 0 ||
        bind(s, (const struct sockaddr *)&local, sizeof local) != 0 ||
        (tcp && listen(s, backlog) != 0)) {
        closesocket(s);
        return -1;
    }
    return (intptr_t)s;
}

uint16_t tablet_port(intptr_t fd) {
    struct sockaddr_in local = {0};
    int len = sizeof local;
    if (getsockname((SOCKET)fd, (struct sockaddr *)&local, &len) != 0) return 0;
    return ntohs(local.sin_port);
}

static int transient(int err) {
    return err == WSAEWOULDBLOCK || err == WSAEINTR || err == WSAENOBUFS;
}

intptr_t tablet_accept(intptr_t door) {
    SOCKET s = accept((SOCKET)door, NULL, NULL);
    if (s == INVALID_SOCKET) {
        const int err = WSAGetLastError();
        if (transient(err) || err == WSAECONNRESET || err == WSAECONNABORTED) return -1;
        return -2;
    }
    if (!prepare(s)) {
        closesocket(s);
        return -1;
    }
    const BOOL yes = TRUE;
    setsockopt(s, IPPROTO_TCP, TCP_NODELAY, (const char *)&yes, sizeof yes);
    setsockopt(s, SOL_SOCKET, SO_KEEPALIVE, (const char *)&yes, sizeof yes);
    struct tcp_keepalive times = {1, 4000, 2000};
    DWORD bytes = 0;
    WSAIoctl(s, SIO_KEEPALIVE_VALS, &times, sizeof times, NULL, 0, &bytes, NULL, NULL);
#ifdef TCP_KEEPCNT
    const DWORD probes = 3;
    setsockopt(s, IPPROTO_TCP, TCP_KEEPCNT, (const char *)&probes, sizeof probes);
#endif
    return (intptr_t)s;
}

void tablet_close(intptr_t fd) {
    closesocket((SOCKET)fd);
}

// Preserve EOF and short transfers. Only -1 asks the caller to try next frame.
static int transfer(int n) {
    if (n != SOCKET_ERROR) return n;
    return transient(WSAGetLastError()) ? -1 : -2;
}

int tablet_recv(intptr_t fd, uint8_t *dst, int len) {
    return transfer(recv((SOCKET)fd, (char *)dst, len, 0));
}

int tablet_send(intptr_t fd, const uint8_t *src, int len) {
    return transfer(send((SOCKET)fd, (const char *)src, len, 0));
}

void tablet_shout(intptr_t fd, uint16_t port, const uint8_t *packet, int len) {
    const SOCKET s = (SOCKET)fd;
    struct sockaddr_in to = {0};
    to.sin_family = AF_INET;
    to.sin_port = htons(port);
    // Use each attached subnet so discovery works on both Wi-Fi and Ethernet.
    INTERFACE_INFO adapters[32];
    DWORD bytes = 0;
    int sent = 0;
    if (WSAIoctl(s, SIO_GET_INTERFACE_LIST, NULL, 0, adapters, sizeof adapters,
                 &bytes, NULL, NULL) == 0) {
        for (size_t i = 0; i < bytes / sizeof adapters[0]; ++i) {
            const INTERFACE_INFO *a = &adapters[i];
            const u_long needed = IFF_UP | IFF_BROADCAST;
            if ((a->iiFlags & needed) != needed || a->iiAddress.AddressIn.sin_family != AF_INET) continue;
            const u_long mask = a->iiNetmask.AddressIn.sin_addr.s_addr;
            if (ntohl(~mask) < 3) continue;
            to.sin_addr.s_addr = a->iiAddress.AddressIn.sin_addr.s_addr | ~mask;
            if (sendto(s, (const char *)packet, len, 0, (const struct sockaddr *)&to, sizeof to) == len) sent = 1;
        }
    }
    if (!sent) {
        to.sin_addr.s_addr = htonl(INADDR_BROADCAST);
        sendto(s, (const char *)packet, len, 0, (const struct sockaddr *)&to, sizeof to);
    }
}

int tablet_random(uint8_t *dst, uint32_t len) {
    return BCryptGenRandom(NULL, dst, len, BCRYPT_USE_SYSTEM_PREFERRED_RNG) == 0;
}
