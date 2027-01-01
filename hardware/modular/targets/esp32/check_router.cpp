// Compare musical state at input boundaries. Scalar emits multiple messages
// for some transitions, while the embedded Zig router publishes one snapshot.
#include "scalar/ControlRouter.h"
#include <cmath>
#include <cstdio>
#include <cstdlib>

extern "C" unsigned sym_test_take(const uint8_t*, float, int, float*, float*);

int main()
{
    scalar::ControlTransport queue;
    scalar::ControlRouter scalar(queue);
    float hz = 130.81278f, velocity = 1;
    bool on = false;
    int step = 0;
    auto check = [&](const uint8_t *packet, float cv, int gate) {
        ++step;
        if (packet) scalar.midi(packet);
        else if (gate < 0) scalar.disconnect();
        else { scalar.setCvPitch(cv); scalar.setCvGate(gate); }

        bool trigger = false;
        scalar::VoiceEvent event;
        while (queue.receive(event)) {
            hz = event.frequency;
            velocity = event.velocity;
            if (event.type == scalar::VoiceEventType::NoteOn) trigger = on = true;
            if (event.type == scalar::VoiceEventType::NoteOff) on = false;
        }
        float actualHz, actualVelocity;
        unsigned bits = sym_test_take(packet, cv, gate, &actualHz, &actualVelocity);
        if (!(std::abs(hz - actualHz) <= hz * 1e-6f && std::abs(velocity - actualVelocity) <= 1e-6f &&
              bits == unsigned(on + 2 * trigger))) {
            std::fprintf(stderr, "Router mismatch on event %d: %g Hz %g %d %d vs %g Hz %g %u\n",
                         step, hz, velocity, on, trigger, actualHz, actualVelocity, bits);
            std::exit(1);
        }
    };
    auto midi = [&](uint8_t cin, uint8_t status, uint8_t key, uint8_t value) {
        const uint8_t packet[4] = {cin, status, key, value};
        check(packet, 0, 0);
    };
    check(nullptr, 110, 1);
    check(nullptr, 120, 1);
    midi(9, 0x90, 69, 103);
    check(nullptr, 330, 1);
    midi(9, 0x90, 65, 92);
    midi(9, 0x90, 69, 101);
    midi(14, 0xe0, 127, 127);
    midi(11, 0xb0, 121, 0);
    midi(9, 0x91, 69, 0);
    midi(25, 0x90, 69, 0);
    midi(9, 0x90, 200, 10);
    midi(9, 0x90, 69, 0);
    midi(8, 0x80, 65, 12);
    check(nullptr, 220, 0);
    for (int i = 0; i < 128; ++i) midi(9, 0x90, i, 1 + i % 127);
    for (int i = 0; i < 128; ++i) midi(9, 0x90, i, 64);
    for (int i = 0; i < 16384; ++i) midi(14, 0xe0, i & 127, i >> 7);
    for (int i = 127; i >= 0; --i) midi(8, 0x80, i, 0);
    midi(9, 0x90, 69, 42);
    midi(11, 0xb0, 120, 0);
    midi(9, 0x90, 69, 42);
    midi(11, 0xb0, 123, 0);
    midi(9, 0x90, 69, 42);
    check(nullptr, 0, -1);
    std::printf("Scalar and Zig matched across %d inputs.\n", step);
}
