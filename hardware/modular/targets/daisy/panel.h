#pragma once
#include <cmath>
#include <cstdint>

namespace panel {
constexpr unsigned block = 48;
constexpr unsigned sample_rate = 48000;

// Calibrate with two measurements of the conditioned pitch input. Reversed
// endpoints work for an inverting buffer. The input spans five octaves.
constexpr int adc_at_zero_volts = 0;
constexpr int adc_at_five_volts = 65535;
static_assert(adc_at_zero_volts != adc_at_five_volts);

inline float pitch(uint16_t code, int low, int high) {
    const float x = (float(code) - low) / (high - low);
    return 55.0f * std::exp2(5.0f * (x < 0 ? 0 : x > 1 ? 1 : x));
}

// One owner, the audio callback. The ADC runs continuously. Each channel
// is read once at the block boundary and stays fixed for the whole block.
struct Panel {
    float controls[4]{};
    float hz = 55;
    bool gate = false;
    bool first = true;

    void update(const uint16_t raw[5], bool high) {
        const float amount = first ? 1.0f : 0.18f; // about 5 ms at a 1 ms block
        for(unsigned i = 0; i < 4; ++i)
            controls[i] += amount * (raw[i] / 65535.0f - controls[i]);
        const float target = pitch(raw[4], adc_at_zero_volts, adc_at_five_volts);
        // Track the new pitch immediately at a gate onset.
        hz = first || (high && !gate) ? target : hz + 0.55f * (target - hz);
        first = false;
        gate = high;
    }
};

inline float output(float x) {
    return !std::isfinite(x) ? 0.0f : x > 1 ? 1 : x < -1 ? -1 : x;
}
} // namespace panel
