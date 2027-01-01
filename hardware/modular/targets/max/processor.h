// One plain state per Max instance. Every input down to the last control
// is a signal. Max supplies the connection mask with each new DSP graph.
#pragma once
#include "sym_device.h"
#include "ports.h"

struct Processor {
    SymDevice device;
    bool connected[kInputs];

    void setup(double rate, const short *mask) {
        sym_init(&device, static_cast<float>(rate));
        for (int i = 0; i < kInputs; ++i) connected[i] = mask[i] != 0;
    }

    float read(double **ins, int index, long frame, float fallback = 0) const {
        if (!connected[index]) return fallback;
        const double x = ins[index][frame];
        return x > -1e20 && x < 1e20 ? static_cast<float>(x) : fallback;
    }

    void render(double **ins, double **outs, long frames) {
        for (long i = 0; i < frames; ++i) {
            SymPair signals[kJacks];
            int inlet = 0;
            for (int j = 0; j < kJacks; ++j) {
                const Port port = kPorts[j];
                const float a = read(ins, inlet++, i, port == Port::note ? 60.f : 0.f);
                if (port == Port::stereo)
                    signals[j] = sym_pair(a, read(ins, inlet++, i, a));
                else if (port == Port::note)
                    signals[j] = sym_both((a - 60.f) / 12.f);
                else if (port == Port::gate)
                    signals[j] = sym_both(a > 0.5f ? 1.f : 0.f);
                else
                    signals[j] = sym_both(a);
            }
            float knobs[4] = {};
            for (int k = 0; k < kKnobs; ++k)
                knobs[k] = read(ins, inlet + k, i, sym_control_defaults[k]);
            float l, r;
            sym_process_signals(&device, knobs, signals, &l, &r);
            outs[0][i] = l;
            outs[1][i] = r;
        }
    }
};
