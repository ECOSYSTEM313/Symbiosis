#pragma once
#include "sym_device.h"
#ifdef SYM_ZIG
#include "sym_zig.h"
#endif
#include <algorithm>
#include <cmath>
#include <cstddef>

namespace panel {
static_assert(SYM_CONTROL_COUNT == 4);
constexpr unsigned sample_rate = 48000;
constexpr unsigned block = 48;

// The Patch Submodule driver already accounts for the inverting CV buffers.
inline float hz(float pitch) {
    return 55.0f * std::exp2(5.0f * std::clamp(pitch, -1.0f, 1.0f));
}
inline float voltage(float value, bool bipolar) {
    return 5.0f * std::clamp(bipolar ? 0.5f + 0.5f * value : value, 0.0f, 1.0f);
}

struct Program {
#ifndef SYM_ZIG
    SymDevice device{};
#endif
    float controls[4]{};
    float volts = 0;
    bool threshold = false;
    bool gate = false;
    float dry = 0;

    void init() {
#ifdef SYM_ZIG
        sym_zig_init(sample_rate);
#else
        sym_init(&device, sample_rate);
#endif
    }

    // The first jack carries pitch for voices. All other CVs offset a knob.
    void process(const float knobs[4], const float cv[4], bool trigger, bool toggle,
                 const float *const *in, float **out, size_t frames) {
        gate = trigger || (SYM_KIND_VOICE && toggle);
        for(unsigned i = 0; i < 4; ++i) {
            const float offset = (i == 0 && SYM_KIND_VOICE) ? 0 : cv[i];
            controls[i] = std::clamp(knobs[i] + offset, 0.0f, 1.0f);
        }
        const float pitch = SYM_KIND_VOICE ? hz(cv[0]) : 220.0f;
        float level = 0;
        for(size_t i = 0; i < frames; ++i) {
            float left, right;
#ifdef SYM_ZIG
            sym_zig_sample(controls, pitch, gate, in[0][i], in[1][i], &left, &right);
#else
            sym_process(&device, controls, pitch, gate, in[0][i], in[1][i], &left, &right);
#endif
#if SYM_KIND_CONTROL
            // Keep DC off the line outputs. The DAC holds the latest sample.
            out[0][i] = in[0][i];
            out[1][i] = in[1][i];
            level = left;
#else
#if !SYM_KIND_VOICE
            // Ramp bypass over two blocks and keep the effect running.
            dry = std::clamp(dry + (toggle ? 1.f : -1.f) / (2 * block), 0.0f, 1.0f);
            left += (in[0][i] - left) * dry;
            right += (in[1][i] - right) * dry;
#endif
            out[0][i] = left;
            out[1][i] = right;
            level = std::fmax(level, std::fmax(std::fabs(left), std::fabs(right)));
#endif
        }
#if SYM_KIND_CONTROL
        volts = voltage(level, toggle);
#else
        // Allow a fast transient to remain visible on the LED.
        volts = std::fmax(volts * 0.98f, voltage(level, false));
#endif
        threshold = volts >= (threshold ? 2.4f : 2.6f);
    }
};
} // namespace panel
