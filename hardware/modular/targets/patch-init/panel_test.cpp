#include "panel.h"
#include <cassert>

int main() {
    using namespace panel;
    assert(hz(0) == 55 && hz(0.2f) == 110);
    assert(voltage(-1, true) == 0 && voltage(0, true) == 2.5f);
    assert(voltage(1.1f, false) == 5 && voltage(-1, false) == 0);

    Program p;
    p.init();
    const float knobs[] = {0.25f, 0.4f, 0.25f, 0.75f};
    const float cv[] = {0.5f, -1, 0.25f, 1};
    float left[block], right[block], x[block], y[block];
    const float *in[] = {left, right};
    float *out[] = {x, y};
    for(unsigned i = 0; i < block; ++i) {
        left[i] = float(i) / block;
        right[i] = -left[i];
    }
    for(int n = 0; n < 20; ++n) {
        p.process(knobs, cv, n < 5, n >= 10, in, out, block);
        assert(p.controls[0] == (SYM_KIND_VOICE ? 0.25f : 0.75f));
        assert(p.controls[1] == 0 && p.controls[2] == 0.5f && p.controls[3] == 1);
        assert(p.gate == (n < 5 || (SYM_KIND_VOICE && n >= 10)));
        assert(p.volts >= 0 && p.volts <= 5);
        for(unsigned i = 0; i < block; ++i) {
            assert(std::isfinite(x[i]) && std::isfinite(y[i]));
            if(SYM_KIND_CONTROL || (!SYM_KIND_VOICE && n > 12)) {
                assert(std::fabs(x[i] - left[i]) < 1e-6f);
                assert(std::fabs(y[i] - right[i]) < 1e-6f);
            }
        }
    }
}
