#include "panel.h"
#include <cassert>
#include <limits>

int main() {
    using namespace panel;
    // A one-volt step doubles the frequency, even with an inverted buffer.
    assert(pitch(12000, 2000, 52000) == 110.0f);
    assert(pitch(42000, 52000, 2000) == 110.0f);
    assert(pitch(0, 2000, 52000) == 55.0f);
    assert(pitch(65535, 2000, 52000) == 1760.0f);

    Panel p;
    uint16_t raw[] = {0, 65535, 0, 65535, 0};
    p.update(raw, false);
    assert(p.controls[0] == 0 && p.controls[1] == 1);
    assert(p.controls[2] == 0 && p.controls[3] == 1);
    raw[2] = 65535;
    raw[4] = 65535;
    assert(p.controls[2] == 0 && !p.gate);
    p.update(raw, true);
    assert(p.gate && p.hz == pitch(65535, adc_at_zero_volts, adc_at_five_volts));
    assert(p.controls[0] == 0 && p.controls[2] > 0 && p.controls[2] < 1);
    raw[4] = 0;
    p.update(raw, true);
    assert(p.hz > 55.0f && p.hz < 1760.0f);
    for(int i = 0; i < 100; ++i)
        p.update(raw, false);
    assert(!p.gate && p.controls[2] > 0.999f);
    assert(output(0.125f) == 0.125f);
    assert(output(-2.0f) == -1.0f && output(2.0f) == 1.0f);
    assert(output(std::numeric_limits<float>::quiet_NaN()) == 0.0f);
    assert(output(std::numeric_limits<float>::infinity()) == 0.0f);
}
