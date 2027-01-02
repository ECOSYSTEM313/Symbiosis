// Independent C11 reference for ECOFX's four-block Plus profile with all
// effects bypassed. Channel-local filter states survive arbitrary block cuts.
#include "edge.h"
#include <math.h>

void edge_init(EdgePair *s, double rate, double source, double load) {
    const double pi = 3.14159265358979323846;
    const double g = tan(pi * fmin(18000.0, rate * 0.44) / rate);
    const double k = 1.0 / 0.70710678;
    *s = (EdgePair) {
        .attenuation = 18600.0 / (18600.0 + source),
        .load = load > 0 ? load / (load + 300.0) : 1,
        .dc = 1 - exp(-2 * pi * 2.0 / rate),
        .g = g, .k = k, .inv = 1 / (1 + g * (k + g)),
    };
}

static double stage(const EdgePair *s, Stage *p, double x) {
    p->dc += s->dc * (x - p->dc);
    const double high = ((x - p->dc) - (s->k + s->g) * p->band - p->low) * s->inv;
    const double band = p->band + s->g * high;
    const double low = p->low + s->g * band;
    p->band = 2 * band - p->band;
    p->low = 2 * low - p->low;
    const double limited = fabs(low) <= 0.9 ? low :
        copysign(0.9 + 0.1 * tanh(10.0 * (fabs(low) - 0.9)), low);
    return round(fmin(32767.0, fmax(-32768.0, limited * 32768.0))) / 32768.0;
}

void edge_run(EdgePair *s, const double *input, double *output, size_t frames) {
    for (size_t i = 0; i < frames; ++i) {
        for (size_t ch = 0; ch < 2; ++ch) {
            const double sample = input[2*i+ch];
            const double x = isfinite(sample) ? fmin(16, fmax(-16, sample)) : 0;
            const double y = stage(s, &s->in[ch], x * s->attenuation);
            output[2*i+ch] = s->load * stage(s, &s->out[ch], y);
        }
    }
}
