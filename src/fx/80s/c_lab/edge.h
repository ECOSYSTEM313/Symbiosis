#ifndef SYMBIOSIS_EDGE_H
#define SYMBIOSIS_EDGE_H
#include <stddef.h>
typedef struct { double dc, band, low; } Stage;
typedef struct {
    double attenuation, load, dc, g, k, inv;
    Stage in[2], out[2];
} EdgePair;

// rate 8000..384000 Hz, source and load in ohms. A zero load means open.
// Interleaved L/R. The block may alias exactly for in-place processing.
void edge_init(EdgePair *, double rate, double source, double load);
void edge_run(EdgePair *, const double *input, double *output, size_t frames);
#endif
