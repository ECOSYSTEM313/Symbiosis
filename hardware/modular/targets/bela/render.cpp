// Bela / Pepper. Controls use the physical order of analog inputs 0..3.
#include <Bela.h>
#include <math.h>
#include "sym_device.h"

namespace {
static_assert(SYM_CONTROL_COUNT == 4, "Pepper maps four panel controls");
SymDevice device;
bool gate;

float control(BelaContext* c, unsigned frame, unsigned channel) {
    const float v = (c->flags & BELA_FLAG_INTERLEAVED)
        ? analogRead(c, frame, channel) : analogReadNI(c, frame, channel);
    return v < 0.f ? 0.f : (v > 1.f ? 1.f : v);
}
} // namespace

bool setup(BelaContext* c, void*) {
    if (!c->audioFrames || !c->audioOut || !c->audioOutChannels || !(c->audioSampleRate > 0.f))
        return false;
    sym_init(&device, c->audioSampleRate);
    gate = false;
    return true;
}

void render(BelaContext* c, void*) {
    const bool interleaved = c->flags & BELA_FLAG_INTERLEAVED;
    const auto read = interleaved ? audioRead : audioReadNI;
    const auto write = interleaved ? audioWrite : audioWriteNI;
    const unsigned analogCount = c->analogFrames && c->analogIn ? c->analogInChannels : 0;
    float controls[SYM_CONTROL_COUNT];
    for (unsigned i = 0; i < SYM_CONTROL_COUNT; ++i)
        controls[i] = sym_control_defaults[i];

    float hz = 220.f;
    if (!SYM_KIND_VOICE || analogCount < 6) gate = true;
    unsigned previous = c->analogFrames;
    for (unsigned n = 0; n < c->audioFrames; ++n) {
        // Pepper normally has two audio samples per analog frame.
        const unsigned frame = n * c->analogFrames / c->audioFrames;
        if (analogCount && frame != previous) {
            previous = frame;
            for (unsigned i = 0; i < SYM_CONTROL_COUNT && i < analogCount; ++i)
                controls[i] = control(c, frame, i);
#if SYM_KIND_VOICE
            if (analogCount >= 5) {
                const float octaves = control(c, frame, 4) * 10.f;
                hz = 55.f * exp2f(octaves > 7.f ? 7.f : octaves);
            }
            if (analogCount >= 6)
                gate = control(c, frame, 5) >= (gate ? 0.1f : 0.2f);
#endif
        }

        const float left = c->audioInChannels ? read(c, n, 0) : 0.f;
        const float right = c->audioInChannels > 1 ? read(c, n, 1) : left;
        float l, r;
        sym_process(&device, controls, hz, gate, left, right, &l, &r);
        if (c->audioOutChannels == 1) {
            write(c, n, 0, (l + r) * 0.5f);
        } else {
            write(c, n, 0, l);
            write(c, n, 1, r);
            for (unsigned ch = 2; ch < c->audioOutChannels; ++ch)
                write(c, n, ch, 0.f);
        }
    }
}

void cleanup(BelaContext*, void*) {}
