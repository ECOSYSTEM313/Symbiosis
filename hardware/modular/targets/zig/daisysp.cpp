// Optional C++ insert after the native Zig voice. Link svf.cpp directly from
// the artist's DaisySP checkout. No DaisySP sources are embedded in this kit.
#include "sym_zig.h"
#include "sym_device.h"
#include "svf.h"
#include <cmath>
#include <cstdio>
#include <initializer_list>

struct Insert {
    daisysp::Svf filters[2];
    void prepare(float rate) {
        sym_zig_init(rate);
        for (auto &filter : filters) {
            filter.Init(rate);
            filter.SetFreq(1800.f);
            filter.SetRes(0.28f);
        }
    }
    void process(const float controls[4], float hz, bool gate, float &l, float &r) {
        sym_zig_sample(controls, hz, gate, l, r, &l, &r);
        filters[0].Process(l);
        filters[1].Process(r);
        l = filters[0].Low();
        r = filters[1].Low();
    }
};

int main() {
    Insert graph;
    graph.prepare(48000);
    float peak = 0;
    for (int i=0; i<4800; i++) {
        float l = 0.15f*std::sin(i*0.03f), r = -l;
        graph.process(sym_control_defaults,220,i<3000,l,r);
        for (auto x : {l,r}) {
            if (!std::isfinite(x)) return 1;
            peak = std::fmax(peak,std::fabs(x));
        }
    }
    std::printf("%s + DaisySP SVF  |  4800 stereo frames  |  peak %.6f\n", SYM_DEVICE_NAME,peak);
}
