// A single opt-in serialosc device and two virtual CoreMIDI endpoints.
// Wire reference: https://monome.org/docs/serialosc/osc/
// All OSC IO is on the main thread. The MIDI callback only updates a mailbox.
#include <CoreFoundation/CoreFoundation.h>
#include <CoreMIDI/CoreMIDI.h>
#include <arpa/inet.h>
#include <errno.h>
#include <poll.h>
#include <signal.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/socket.h>
#include <time.h>
#include <unistd.h>

enum { SERVICE = 12002, MAX_DEVICES = 32, MAX_ARGS = 66 };
static const char localhost[] = "127.0.0.1";
static volatile sig_atomic_t stop;
static void finish(int sig) { (void)sig; stop = 1; }
static int64_t now(void) { return (int64_t)(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1000000); }

typedef struct { uint8_t bytes[768]; size_t len; } Packet;
typedef struct {
    const char *path, *types, *str[2];
    int32_t val[MAX_ARGS];
} Message;

static bool put_string(Packet *p, const char *str) {
    size_t n = strlen(str) + 1, padded = (n + 3) & ~(size_t)3;
    if (padded > sizeof(p->bytes) - p->len) return false;
    memcpy(p->bytes + p->len, str, n);
    memset(p->bytes + p->len + n, 0, padded - n);
    p->len += padded;
    return true;
}

// serialosc uses scalar integers or strings followed by integers.
static bool format(Packet *p, const char *path, const char *s1, const char *s2,
                   const int *v, unsigned count) {
    char tags[MAX_ARGS + 4] = ",";
    if (count > MAX_ARGS) return false;
    if (s1) strcat(tags, "s");
    if (s2) strcat(tags, "s");
    memset(tags + strlen(tags), 'i', count);
    p->len = 0;
    if (!put_string(p, path) || !put_string(p, tags) ||
        (s1 && !put_string(p, s1)) || (s2 && !put_string(p, s2)) ||
        count * 4 > sizeof(p->bytes) - p->len) return false;
    for (unsigned i = 0; i < count; i++) {
        uint32_t big = htonl((uint32_t)v[i]);
        memcpy(p->bytes + p->len, &big, 4);
        p->len += 4;
    }
    return true;
}

static const char *read_string(const Packet *p, size_t *at) {
    const uint8_t *start = p->bytes + *at;
    const uint8_t *end = memchr(start, 0, p->len - *at);
    if (!end) return NULL;
    size_t next = ((size_t)(end - p->bytes) + 4) & ~(size_t)3;
    if (next > p->len) return NULL;
    while (end < p->bytes + next) if (*end++ != 0) return NULL;
    *at = next;
    return (const char *)start;
}

static bool parse(const Packet *p, Message *m) {
    if (p->len > sizeof(p->bytes) || p->len % 4) return false;
    size_t at = 0;
    m->path = read_string(p, &at);
    const char *tags = read_string(p, &at);
    if (!m->path || m->path[0] != '/' || !tags || *tags != ',') return false;
    m->types = ++tags;
    unsigned ns = 0, ni = 0;
    for (; *tags; tags++) {
        if (*tags == 's' && ns < 2 && ni == 0) {
            if (!(m->str[ns++] = read_string(p, &at))) return false;
        } else if (*tags == 'i' && ni < MAX_ARGS && at + 4 <= p->len) {
            uint32_t big;
            memcpy(&big, p->bytes + at, 4);
            m->val[ni++] = (int32_t)ntohl(big);
            at += 4;
        } else return false;
    }
    return at == p->len;
}

typedef struct { char id[80], type[80]; int port; } Device;
typedef struct {
    char id[80], prefix[96], host[80];
    int port, width, height;
    bool got_prefix;
} Info;
typedef struct {
    Device dev;
    Info saved;
    int socket, local, cols, rings, first_row;
    bool portrait, binary;
    MIDIClientRef client;
    MIDIEndpointRef source, destination;
    bool held[128];
    atomic_uchar feedback[128];
    atomic_bool dirty;
} Bridge;

static bool copy_string(char *dst, size_t room, const char *value) {
    if (strlen(value) >= room) return false;
    for (const char *s = value; *s; s++) if (*s < ' ' || *s > '~') return false;
    strcpy(dst, value);
    return true;
}

static bool device(const Message *m, Device *d) {
    if (strcmp(m->path, "/serialosc/device") || strcmp(m->types, "ssi") ||
        !*m->str[0] || m->val[0] <= 0 || m->val[0] > 65535 || m->val[0] == SERVICE)
        return false;
    d->port = m->val[0];
    return copy_string(d->id, sizeof(d->id), m->str[0]) &&
        copy_string(d->type, sizeof(d->type), m->str[1]);
}

static void info_field(Info *i, const Message *m) {
    if (!strcmp(m->types, "s")) {
        if (!strcmp(m->path, "/sys/id")) copy_string(i->id, sizeof(i->id), m->str[0]);
        if (!strcmp(m->path, "/sys/host")) copy_string(i->host, sizeof(i->host), m->str[0]);
        if (!strcmp(m->path, "/sys/prefix"))
            i->got_prefix = copy_string(i->prefix, sizeof(i->prefix), m->str[0]);
    } else if (!strcmp(m->types, "i") && !strcmp(m->path, "/sys/port")) {
        i->port = m->val[0];
    } else if (!strcmp(m->types, "ii") && !strcmp(m->path, "/sys/size")) {
        i->width = m->val[0];
        i->height = m->val[1];
    }
}

static bool local_host(const Info *i) {
    return !strcmp(i->host, localhost) || !strcmp(i->host, "localhost");
}

static bool setup(Bridge *b) {
    const Info *i = &b->saved;
    if (!local_host(i) || !i->got_prefix || i->port < 0 || i->port > 65535 ||
        strcmp(i->id, b->dev.id) || (*i->prefix && *i->prefix != '/')) return false;
    if (b->first_row && (i->width != 16 || i->height != 16)) return false;
    if (strcasestr(b->dev.type, "arc")) {
        b->rings = strchr(b->dev.type, '2') ? 2 : 4;
        return true;
    }
    b->portrait = i->width == 8 && i->height == 16;
    b->cols = b->portrait ? 16 : i->width;
    return b->portrait || (i->height == 8 && (i->width == 8 || i->width == 16)) ||
        (i->width == 16 && i->height == 16);
}

static const char *name(const Bridge *b) {
    if (b->rings) return "Symbiosis monome arc";
    return b->cols == 16 ? "Symbiosis monome grid 128" : "Symbiosis monome grid";
}

static bool address(const Bridge *b, const char *suffix, char path[128]) {
    const char *s = b->saved.prefix;
    size_t n = strlen(s);
    if (n && s[n-1] == '/') n--;
    return snprintf(path, 128, "%.*s%s", (int)n, s, suffix) < 128;
}

typedef bool (*Emit)(Bridge *, int status, int key, int value);
static bool midi(Bridge *b, int status, int key, int value) {
    MIDIPacketList list;
    MIDIPacket *p = MIDIPacketListInit(&list);
    const uint8_t msg[] = {(uint8_t)status, (uint8_t)key, (uint8_t)value};
    return MIDIPacketListAdd(&list, sizeof(list), p, 0, 3, msg) &&
        MIDIReceived(b->source, &list) == noErr;
}

static bool key(Bridge *b, Emit emit, int k, int value) {
    if ((value != 0 && value != 1) || b->held[k] == value) return true;
    if (!emit(b, value ? 0x90 : 0x80, k, value ? 127 : 0)) return false;
    b->held[k] = value;
    return true;
}

static void release(Bridge *b, Emit emit) {
    for (int k = 0; k < 128; k++) if (b->held[k]) key(b, emit, k, 0);
}

static bool input(Bridge *b, const Message *m, Emit emit) {
    char path[128];
    const int *v = m->val;
    if (b->rings) {
        if (strcmp(m->types, "ii") || v[0] < 0 || v[0] >= b->rings) return true;
        if (address(b, "/enc/key", path) && !strcmp(path, m->path))
            return key(b, emit, 20 + v[0], v[1]);
        if (address(b, "/enc/delta", path) && !strcmp(path, m->path)) {
            int d = v[1];
            if (d < -4096 || d > 4096) return true;
            while (d) {
                int part = d < -63 ? -63 : d > 63 ? 63 : d;
                if (!emit(b, 0xb0, 16 + v[0], part & 127)) return false;
                d -= part;
            }
        }
    } else if (!strcmp(m->types, "iii") && address(b, "/grid/key", path) &&
               !strcmp(path, m->path)) {
        int x = v[0], y = v[1];
        if (x < 0 || x >= b->saved.width || y < 0 || y >= b->saved.height) return true;
        if (!b->portrait && (y < b->first_row || y >= b->first_row + 8)) return true;
        int k = b->portrait ? x * 16 + (15 - y) : (y - b->first_row) * b->cols + x;
        return key(b, emit, k, v[2]);
    }
    return true;
}

// The CoreMIDI thread never waits for a UDP send or allocates storage.
static void feedback(Bridge *b, const uint8_t *data, size_t n) {
    unsigned status = 0, first = 0;
    bool pending = false;
    for (size_t i = 0; i < n; ++i) {
        unsigned x = data[i];
        if (x >= 0xf8) continue;
        if (x & 128) {
            status = x;
            pending = false;
            continue;
        }
        if (status != 0x80 && status != 0x90 && status != 0xb0) continue;
        if (!pending) { first = x; pending = true; continue; }
        pending = false;
        unsigned pos;
        if (b->rings) {
            if (status != 0xb0 || first < 16 || first >= (unsigned)(16 + b->rings)) continue;
            pos = first - 16;
        } else {
            if (status == 0xb0 || first >= (unsigned)b->cols * 8) continue;
            pos = first;
            if (status == 0x80) x = 0;
        }
        atomic_store(&b->feedback[pos], x);
        atomic_store(&b->dirty, true);
    }
}

static void receive(const MIDIPacketList *list, void *context, void *unused) {
    (void)unused;
    const MIDIPacket *p = list->packet;
    for (UInt32 i = 0; i < list->numPackets; ++i, p = MIDIPacketNext(p))
        feedback(context, p->data, p->length);
}

static bool lights(const Bridge *b, int bank, bool clear, Packet *out) {
    int values[MAX_ARGS] = {0};
    char path[128];
    if (b->rings) {
        values[0] = bank;
        unsigned value = clear ? 0 : atomic_load(&b->feedback[bank]);
        int count = (value * 64 + 126) / 127;
        for (int i = 0; i < count; i++) values[i+1] = i + 1 == count ? 15 : 5;
        return address(b, "/ring/map", path) && format(out, path, NULL, NULL, values, 65);
    }
    values[b->portrait ? 1 : 0] = bank * 8;
    values[1] += b->first_row;
    for (int y = 0; y < 8; y++) for (int x = 0; x < 8; x++) {
        int pos = b->portrait ? x * 16 + 15 - (bank * 8 + y) : y * b->cols + bank * 8 + x;
        unsigned value = clear ? 0 : atomic_load(&b->feedback[pos]);
        if (b->binary) values[2 + y] |= (value != 0) << x;
        else values[2 + y * 8 + x] = (value * 15 + 126) / 127;
    }
    return address(b, b->binary ? "/grid/led/map" : "/grid/led/level/map", path) &&
        format(out, path, NULL, NULL, values, b->binary ? 10 : 66);
}

static bool send_packet(const Bridge *b, int port, const Packet *p) {
    struct sockaddr_in dest = { .sin_len = sizeof(dest), .sin_family = AF_INET,
        .sin_port = htons((uint16_t)port), .sin_addr.s_addr = htonl(INADDR_LOOPBACK) };
    return sendto(b->socket, p->bytes, p->len, 0, (struct sockaddr *)&dest, sizeof(dest)) == (ssize_t)p->len;
}

static bool request(const Bridge *b, int port, const char *path) {
    Packet p;
    return format(&p, path, localhost, NULL, &b->local, 1) && send_packet(b, port, &p);
}

static bool route(const Bridge *b, int port) {
    Packet p;
    return format(&p, "/sys/port", NULL, NULL, &port, 1) && send_packet(b, b->dev.port, &p);
}

// Returns 1 for a parsed packet from the requested port, 0 for timeout or
// unrelated data, and -1 for IO failure.
static int read_packet(const Bridge *b, int port, int ms, Packet *p, Message *m) {
    struct pollfd fd = { .fd = b->socket, .events = POLLIN };
    int ready = poll(&fd, 1, ms);
    if (ready <= 0) return ready < 0 && errno != EINTR ? -1 : 0;
    struct sockaddr_in src;
    socklen_t len = sizeof(src);
    ssize_t n = recvfrom(b->socket, p->bytes, sizeof(p->bytes), 0, (struct sockaddr *)&src, &len);
    if (n < 0) return errno == EINTR ? 0 : -1;
    if ((size_t)n == sizeof(p->bytes) || src.sin_addr.s_addr != htonl(INADDR_LOOPBACK) || ntohs(src.sin_port) != port) return 0;
    p->len = (size_t)n;
    return parse(p, m);
}

static int discover(Bridge *b, Device *devices) {
    if (!request(b, SERVICE, "/serialosc/list")) return -1;
    int count = 0;
    int64_t until = now() + 500;
    while (!stop && now() < until && count < MAX_DEVICES) {
        Packet p;
        Message m;
        int got = read_packet(b, SERVICE, 20, &p, &m);
        if (got < 0) return -1;
        if (!got || !device(&m, &devices[count])) continue;
        bool duplicate = false;
        for (int i = 0; i < count; i++)
            if (devices[i].port == devices[count].port || !strcmp(devices[i].id, devices[count].id))
                duplicate = true;
        if (!duplicate) count++;
    }
    return count;
}

static bool inspect(const Bridge *b, Info *result) {
    *result = (Info){ .port = -1 };
    if (!request(b, b->dev.port, "/sys/info")) return false;
    int64_t until = now() + 350;
    while (now() < until) {
        Packet p;
        Message m;
        int got = read_packet(b, b->dev.port, 20, &p, &m);
        if (got < 0) return false;
        if (got) info_field(result, &m);
        if (result->id[0] && result->got_prefix && result->host[0] && result->port >= 0 &&
            (result->width > 0 || strcasestr(b->dev.type, "arc")))
            return !strcmp(b->dev.id, result->id) && local_host(result);
    }
    return false;
}

static bool draw(const Bridge *b, bool clear) {
    int count = b->rings ? b->rings : b->cols / 8;
    for (int i = 0; i < count; i++) {
        Packet p;
        if (!lights(b, i, clear, &p) || !send_packet(b, b->dev.port, &p)) return false;
    }
    return true;
}

static bool run(Bridge *b) {
    int64_t last = now(), ping = last, refresh = last;
    while (!stop) {
        Packet p;
        Message m;
        int got = read_packet(b, b->dev.port, 8, &p, &m);
        if (got < 0) return false;
        if (got) {
            if (!strcmp(m.path, "/sys/id") && !strcmp(m.types, "s")) {
                if (strcmp(m.str[0], b->dev.id)) return false;
                last = now();
            } else if (!strcmp(m.path, "/sys/port") && !strcmp(m.types, "i")) {
                if (m.val[0] != b->local) return false;
            } else if (!strcmp(m.path, "/sys/host") && !strcmp(m.types, "s")) {
                if (strcmp(m.str[0], b->saved.host)) return false;
            } else if (!strcmp(m.path, "/sys/prefix") && !strcmp(m.types, "s")) {
                if (strcmp(m.str[0], b->saved.prefix)) return false;
            } else if (!strcmp(m.path, "/sys/size") && !strcmp(m.types, "ii")) {
                if (m.val[0] != b->saved.width || m.val[1] != b->saved.height) return false;
            } else if (!input(b, &m, midi)) return false;
        }
        int64_t t = now();
        if (t - last > 3500) return false;
        if (t - ping >= 1000) {
            if (!request(b, b->dev.port, "/sys/info")) return false;
            ping = t;
        }
        if (t - refresh >= 8 && atomic_exchange(&b->dirty, false)) {
            if (!draw(b, false)) return false;
            refresh = t;
        }
    }
    return true;
}

static bool connect_device(Bridge *b) {
    if (!inspect(b, &b->saved) || !setup(b)) {
        fputs("Expected a local Grid 64, 128 or 256, or an Arc. Only Grid 256 supports --lower.\n", stderr);
        return false;
    }
    CFStringRef endpoint = CFStringCreateWithCString(NULL, name(b), kCFStringEncodingUTF8);
    if (!endpoint) return false;
    bool ok = MIDIClientCreate(CFSTR("Symbiosis serialosc"), NULL, NULL, &b->client) == noErr &&
        MIDISourceCreate(b->client, endpoint, &b->source) == noErr &&
        MIDIDestinationCreate(b->client, endpoint, receive, b, &b->destination) == noErr;
    CFRelease(endpoint);
    if (ok && !stop && route(b, b->local)) {
        Info after;
        ok = inspect(b, &after) && after.port == b->local;
        if (ok) {
            printf("Connected %s as %s. Enable MAP and LIGHTS. Ctrl-C disconnects.\n", b->dev.id, name(b));
            ok = run(b);
        }
        release(b, midi);
        // Query before restoring so another program can take the controller.
        Info current;
        if (inspect(b, &current) && current.port == b->local && !strcmp(current.host, b->saved.host)) {
            if (!strcmp(current.prefix, b->saved.prefix)) draw(b, true);
            if (!route(b, b->saved.port)) ok = false;
        }
    } else ok = false;
    if (b->client) MIDIClientDispose(b->client);
    if (!ok) fputs("Bridge stopped. Check the device, the serialosc route and the MIDI ports.\n", stderr);
    return ok;
}

// Offline wire checks. No socket, CoreMIDI client or device is opened.
static int events, status_seen, key_seen, value_seen;
static bool record(Bridge *b, int status, int k, int v) {
    (void)b;
    events++;
    status_seen = status;
    key_seen = k;
    value_seen = v;
    return true;
}

#define CHECK(x) do { if (!(x)) { fprintf(stderr, "Check failed at line %d, %s\n", __LINE__, #x); return 1; } } while (0)
static int self_test(void) {
    Packet p;
    Message m;
    Bridge b = {0};
    CHECK(format(&p, "/serialosc/device", "m123", "monome grid 128", (int[]){12345}, 1));
    CHECK(parse(&p, &m) && device(&m, &b.dev) && b.dev.port == 12345);
    CHECK(!strcmp(b.dev.id, "m123"));
    for (size_t i = p.len; i != 0;) { p.len = --i; CHECK(!parse(&p, &m)); }
    Info *info = &b.saved;
    CHECK(format(&p, "/sys/id", "m123", NULL, NULL, 0) && parse(&p, &m));
    info_field(info, &m);
    CHECK(format(&p, "/sys/port", NULL, NULL, (int[]){8000}, 1) && parse(&p, &m));
    info_field(info, &m);
    CHECK(format(&p, "/sys/host", "127.0.0.1", NULL, NULL, 0) && parse(&p, &m));
    info_field(info, &m);
    CHECK(format(&p, "/sys/prefix", "/stage", NULL, NULL, 0) && parse(&p, &m));
    info_field(info, &m);
    CHECK(format(&p, "/sys/size", NULL, NULL, (int[]){16,8}, 2) && parse(&p, &m));
    info_field(info, &m);
    CHECK(setup(&b) && !strcmp(name(&b), "Symbiosis monome grid 128"));
    CHECK(format(&p, "/stage/grid/key", NULL, NULL, (int[]){15,7,1}, 3) && parse(&p, &m));
    CHECK(input(&b, &m, record) && events == 1 && key_seen == 127 && value_seen == 127 && status_seen == 0x90);
    CHECK(input(&b, &m, record) && events == 1);
    CHECK(format(&p, "/stage/grid/key", NULL, NULL, (int[]){-1,0,1}, 3) && parse(&p, &m));
    CHECK(input(&b, &m, record) && events == 1);
    CHECK(format(&p, "/wrong/grid/key", NULL, NULL, (int[]){0,0,1}, 3) && parse(&p, &m));
    CHECK(input(&b, &m, record) && events == 1);
    release(&b, record);
    CHECK(events == 2 && key_seen == 127 && value_seen == 0 && status_seen == 0x80);
    const uint8_t grid[] = {0x90, 0, 127, 127, 0xf8, 127, 0x91, 127, 0};
    feedback(&b, grid, sizeof(grid));
    CHECK(lights(&b, 1, false, &p) && parse(&p, &m));
    CHECK(!strcmp(m.path, "/stage/grid/led/level/map") && m.val[0] == 8 && m.val[65] == 15);
    b.binary = true;
    CHECK(lights(&b, 1, false, &p) && parse(&p, &m) && m.val[9] == 128);
    b.binary = false;
    info->width = 8;
    CHECK(setup(&b) && !strcmp(name(&b), "Symbiosis monome grid"));
    CHECK(format(&p, "/stage/grid/key", NULL, NULL, (int[]){0,7,1}, 3) && parse(&p, &m));
    CHECK(input(&b, &m, record) && key_seen == 56);
    release(&b, record);
    info->height = 16;
    CHECK(setup(&b) && b.portrait);
    CHECK(format(&p, "/stage/grid/key", NULL, NULL, (int[]){7,0,1}, 3) && parse(&p, &m));
    CHECK(input(&b, &m, record) && key_seen == 127);
    CHECK(lights(&b, 0, false, &p) && parse(&p, &m) && m.val[9] == 15);
    release(&b, record);
    info->width = 16;
    b.first_row = 8;
    CHECK(setup(&b) && b.cols == 16);
    int count = events;
    CHECK(format(&p, "/stage/grid/key", NULL, NULL, (int[]){15,7,1}, 3) && parse(&p, &m));
    CHECK(input(&b, &m, record) && events == count);
    CHECK(format(&p, "/stage/grid/key", NULL, NULL, (int[]){15,15,1}, 3) && parse(&p, &m));
    CHECK(input(&b, &m, record) && events == count + 1 && key_seen == 127);
    CHECK(lights(&b, 1, false, &p) && parse(&p, &m));
    CHECK(m.val[0] == 8 && m.val[1] == 8 && m.val[65] == 15);
    release(&b, record);
    b.first_row = 0;
    strcpy(info->host, "192.0.2.1");
    CHECK(!setup(&b));
    strcpy(info->host, "localhost");
    strcpy(b.dev.type, "monome arc 4");
    CHECK(setup(&b) && !strcmp(name(&b), "Symbiosis monome arc"));
    CHECK(format(&p, "/stage/enc/delta", NULL, NULL, (int[]){3,-1}, 2) && parse(&p, &m));
    CHECK(input(&b, &m, record) && status_seen == 0xb0 && key_seen == 19 && value_seen == 127);
    int before = events;
    CHECK(format(&p, "/stage/enc/delta", NULL, NULL, (int[]){0,64}, 2) && parse(&p, &m));
    CHECK(input(&b, &m, record) && events == before + 2 && key_seen == 16 && value_seen == 1);
    CHECK(format(&p, "/stage/enc/key", NULL, NULL, (int[]){1,1}, 2) && parse(&p, &m));
    CHECK(input(&b, &m, record) && key_seen == 21 && value_seen == 127);
    release(&b, record);
    const uint8_t arc[] = {0xb0, 16, 127, 17, 64, 18, 0};
    feedback(&b, arc, sizeof(arc));
    CHECK(lights(&b, 0, false, &p) && parse(&p, &m) && m.val[64] == 15);
    CHECK(!strcmp(m.path, "/stage/ring/map"));
    CHECK(lights(&b, 2, false, &p) && parse(&p, &m) && m.val[1] == 0);
    CHECK(lights(&b, 0, true, &p) && parse(&p, &m) && m.val[64] == 0);
    puts("monome offline checks passed for OSC discovery, routes, Grid, Arc, LEDs and releases.");
    return 0;
}

static int choose(Bridge *b, bool list, const char *id) {
    Device devices[MAX_DEVICES];
    int n = discover(b, devices);
    if (stop) return 0;
    if (n <= 0) {
        fputs("No devices from local serialosc. Check USB and start serialosc.\n", stderr);
        return 1;
    }
    int chosen = -1;
    for (int k = 0; k < n; k++) {
        printf("%2d  %-20s %s\n", k + 1, devices[k].id, devices[k].type);
        if (id && !strcmp(id, devices[k].id)) chosen = k;
    }
    if (list) return 0;
    if (!id) {
        char line[32], *end;
        printf("This redirects one device while connected. Close other apps using it first.\n"
               "Enter a number to connect or press Return to cancel. ");
        if (!fgets(line, sizeof(line), stdin) || line[0] == '\n') return 0;
        long number = strtol(line, &end, 10);
        if (*end == '\n' && number >= 1 && number <= n) chosen = (int)number - 1;
    }
    if (chosen < 0) { fputs("No matching device.\n", stderr); return 1; }
    b->dev = devices[chosen];
    return connect_device(b) ? 0 : 1;
}

int main(int argc, char **argv) {
    if (argc == 2 && !strcmp(argv[1], "--self-test")) return self_test();
    static Bridge b;
    const char *id = NULL;
    bool list = false;
    for (int i = 1; i < argc; ++i) {
        if (!strcmp(argv[i], "--list")) list = true;
        else if (!strcmp(argv[i], "--binary")) b.binary = true;
        else if (!strcmp(argv[i], "--lower")) b.first_row = 8;
        else if (!strcmp(argv[i], "--connect") && i + 1 < argc) id = argv[++i];
        else {
            fputs("Usage: monome_bridge [--list | --connect SERIAL | --self-test] [--binary] [--lower]\n", stderr);
            return 2;
        }
    }
    setbuf(stdout, NULL);
    struct sigaction sig = { .sa_handler = finish };
    sigemptyset(&sig.sa_mask);
    sigaction(SIGINT, &sig, NULL);
    sigaction(SIGTERM, &sig, NULL);
    sigaction(SIGHUP, &sig, NULL);
    b.socket = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
    if (b.socket < 0) { perror("socket"); return 1; }
    struct sockaddr_in local = { .sin_len = sizeof(local), .sin_family = AF_INET,
        .sin_addr.s_addr = htonl(INADDR_LOOPBACK) };
    socklen_t len = sizeof(local);
    if (bind(b.socket, (struct sockaddr *)&local, len) ||
        getsockname(b.socket, (struct sockaddr *)&local, &len)) {
        perror("loopback");
        close(b.socket);
        return 1;
    }
    b.local = ntohs(local.sin_port);
    int result = choose(&b, list, id);
    close(b.socket);
    return result;
}
