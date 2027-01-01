// macOS bench check for the original Push. Only touches the User Port.
// The LCD and LEDs are temporary. No audio, transport or mode changes.
#include <CoreFoundation/CoreFoundation.h>
#include <CoreMIDI/CoreMIDI.h>
#include <signal.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

enum { PAD = 128, COUNT = 256, DOWN = 1, COMPLETE = 2 };
static const unsigned char extra[] = {
    3, 9, 28, 29, 44, 45, 46, 47, 48, 49, 50, 51, 52, 53, 54, 55,
    56, 57, 58, 60, 61, 62, 63, 85, 86, 87, 88, 89, 90,
    110, 111, 112, 113, 114, 115, 116, 117, 118, 119
};
static atomic_uint state[COUNT];
static volatile sig_atomic_t stopping;
static MIDIEndpointRef dest;
static MIDIPortRef output;
static bool failed;

static void finish(int sig) {
    (void)sig;
    stopping = 1;
}

static bool wanted(int k, bool all) {
    if ((k >= PAD + 36 && k <= PAD + 99) || (k >= 36 && k <= 43) ||
        (k >= 20 && k <= 27) || (k >= 102 && k <= 109)) return true;
    if (all) for (size_t i = 0; i < sizeof(extra); i++) if (extra[i] == k) return true;
    return false;
}

// Track one complete down/up pair. Ignore note releases from before the check.
static void event(unsigned status, unsigned a, unsigned b) {
    if (a >= 128 || b >= 128 || (status != 0x80 && status != 0x90 && status != 0xb0)) return;
    unsigned k = status == 0xb0 ? a : PAD + a;
    if (!wanted(k, true)) return;
    if (status != 0x80 && b) atomic_fetch_or(&state[k], DOWN);
    else if (atomic_fetch_and(&state[k], ~DOWN) & DOWN) atomic_fetch_or(&state[k], COMPLETE);
}

// CoreMIDI supplies complete short messages. Several can arrive together.
static void parse(const UInt8 *p, size_t n) {
    unsigned status = 0, first = 0;
    bool pending = false;
    for (size_t i = 0; i < n; ++i) {
        unsigned v = p[i];
        if (v >= 0xf8) continue;
        if (v & 0x80) {
            status = v < 0xf0 ? v : 0;
            pending = false;
        } else if (status && (status & 0xe0) != 0xc0) {
            if (pending) event(status, first, v);
            else first = v;
            pending = !pending;
        }
    }
}

static void receive(const MIDIPacketList *list, void *context, void *source) {
    (void)context;
    (void)source;
    const MIDIPacket *packet = &list->packet[0];
    for (UInt32 i = 0; i < list->numPackets; ++i, packet = MIDIPacketNext(packet))
        parse(packet->data, packet->length);
}

static MIDIEndpointRef endpoint(bool out) {
    ItemCount n = out ? MIDIGetNumberOfDestinations() : MIDIGetNumberOfSources();
    MIDIEndpointRef found = 0;
    for (ItemCount i = 0; i < n; ++i) {
        MIDIEndpointRef ep = out ? MIDIGetDestination(i) : MIDIGetSource(i);
        CFStringRef name = NULL;
        if (MIDIObjectGetStringProperty(ep, kMIDIPropertyDisplayName, &name)) continue;
        bool match = CFEqual(name, CFSTR("Ableton Push User Port")) ||
                     CFEqual(name, CFSTR("Ableton Push (User Port)")) ||
                     CFEqual(name, CFSTR("Ableton Push 1 User Port")) ||
                     CFEqual(name, CFSTR("Ableton Push 1 (User Port)"));
        CFRelease(name);
        SInt32 offline = 0;
        if (!match || (MIDIObjectGetIntegerProperty(ep, kMIDIPropertyOffline, &offline) == 0 && offline)) continue;
        if (found) return 0;
        found = ep;
    }
    return found;
}

static void sendBytes(const UInt8 *bytes, size_t n) {
    MIDIPacketList list;
    MIDIPacket *p = MIDIPacketListInit(&list);
    if (!MIDIPacketListAdd(&list, sizeof(list), p, 0, n, bytes) || MIDISend(output, dest, &list)) {
        failed = true;
        stopping = 1;
    }
}

static void led(int k, bool on) {
    unsigned value = 4;
    if (k >= PAD) value = 21; // RGB pads
    else if (k >= 36 && k <= 43) value = 22; // scene buttons
    else if (k >= 20 && k <= 27) value = 16; // upper track row
    else if (k >= 102 && k <= 109) value = 45; // lower track row
    UInt8 b[] = {k >= PAD ? 0x90 : 0xb0, k % PAD, on ? value : 0};
    sendBytes(b, sizeof(b));
}

static void row(unsigned i, const char *s) {
    UInt8 b[77] = {0xf0, 0x47, 0x7f, 0x15, 0x18 + i, 0, 0x45, 0};
    memset(b + 8, ' ', 68);
    memcpy(b + 8, s, strnlen(s, 68));
    b[76] = 0xf7;
    sendBytes(b, sizeof(b));
    usleep(3500);
}

static void check(bool all) {
    unsigned total = 0, done = 0;
    bool lit[COUNT] = {0};
    row(0, "SYMBIOSIS    PUSH 1    |    INPUT TEST    |    NO AUDIO");
    row(1, "Tap and release the lit controls in any order.");
    row(3, "Hold SELECT and SHIFT to finish early.");
    for (int k = 0; k < COUNT && !stopping; ++k) if (wanted(k, all)) {
        led(k, true);
        lit[k] = true;
        ++total;
        usleep(2000);
    }
    unsigned last = COUNT;
    double deadline = CFAbsoluteTimeGetCurrent() + 300;
    double hold = 0;
    while (!stopping && CFAbsoluteTimeGetCurrent() < deadline) {
        for (int k = 0; k < COUNT; ++k) if (lit[k] && (atomic_load(&state[k]) & COMPLETE)) {
            led(k, false);
            lit[k] = false;
            ++done;
        }
        if (last != done) {
            char line[69];
            snprintf(line, sizeof(line), "%u / %u checked       %u left", done, total, total - done);
            row(2, line);
            puts(line);
            last = done;
        }
        if (done == total) break;
        if (atomic_load(&state[48]) & atomic_load(&state[49]) & DOWN) {
            if (!hold) hold = CFAbsoluteTimeGetCurrent();
            if (CFAbsoluteTimeGetCurrent() - hold > 1) break;
        } else hold = 0;
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.04, false);
    }
    for (int k = 0; k < COUNT; ++k) if (lit[k]) {
        led(k, false);
        if (k >= PAD) printf("Unchecked pad, row %d column %d (note %d)\n",
            8 - (k - PAD - 36) / 8, 1 + (k - PAD - 36) % 8, k - PAD);
        else printf("Unchecked button CC %d\n", k);
        usleep(1500);
    }
    if (!stopping) {
        row(1, done == total ? "All checked. Thank you!" : "Finished. See Terminal for the remaining controls.");
        row(3, "");
        sleep(3);
    }
    for (unsigned i = 0; i < 4; ++i) row(i, "");
    usleep(50000);
}

static int selfTest(void) {
    unsigned launcher = 0, all = 0;
    for (int k = 0; k < COUNT; ++k) {
        launcher += wanted(k, false);
        all += wanted(k, true);
    }
    const UInt8 bytes[] = {0x80, 36, 0, 0x90, 92, 100, 92, 0, 0xb0, 38, 0xf8, 127,
        38, 0, 0x91, 37, 99, 37, 0, 0x90, 99, 64, 0xa0, 99, 0, 0xb0, 78, 1, 78, 0};
    parse(bytes, sizeof(bytes));
    if (launcher != 88 || all != 127 || wanted(59, true) ||
        state[PAD + 36] || state[PAD + 37] || state[78] ||
        state[PAD + 92] != COMPLETE || state[38] != COMPLETE || state[PAD + 99] != DOWN) return 1;
    puts("Push 1 check passed for 88 launcher controls, 127 total, and MIDI packet handling.");
    return 0;
}

int main(int argc, char **argv) {
    setbuf(stdout, NULL);
    if (argc == 2 && !strcmp(argv[1], "--self-test")) return selfTest();
    bool all = argc == 2 && !strcmp(argv[1], "--all");
    if (argc != 1 && !all) {
        fprintf(stderr, "Usage: %s [--all | --self-test]\n", argv[0]);
        return 2;
    }
    signal(SIGINT, finish);
    signal(SIGTERM, finish);
    signal(SIGHUP, finish);
    MIDIClientRef client;
    if (MIDIClientCreate(CFSTR("Symbiosis Push 1 check"), NULL, NULL, &client)) return 1;
    MIDIEndpointRef src = endpoint(false);
    dest = endpoint(true);
    MIDIPortRef input;
    if (!src || !dest || MIDIOutputPortCreate(client, CFSTR("Push lights"), &output) ||
        MIDIInputPortCreate(client, CFSTR("Push check"), receive, NULL, &input) ||
        MIDIPortConnectSource(input, src, NULL)) {
        fprintf(stderr, "Connect one original Ableton Push with an online User Port in both directions.\n");
        MIDIClientDispose(client);
        return 1;
    }
    puts("Use Push 1 User mode. Tap and release each light. Hold Select and Shift to finish.");
    check(all);
    MIDIClientDispose(client);
    if (failed) fprintf(stderr, "The Push User Port stopped accepting output.\n");
    return failed ? 1 : 0;
}
