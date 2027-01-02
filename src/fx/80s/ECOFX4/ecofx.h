#ifndef SYMBIOSIS_ECOFX_H
#define SYMBIOSIS_ECOFX_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// The caller supplies malloc-aligned storage of fx_size() bytes per instance.
// Initialize outside the callback with program 0..3, then use one audio thread.
// Programs expose mix, motion, feedback, balance and four level trims in [0,1].
size_t fx_size(void);
bool fx_init(void *state, double sample_rate, uint32_t program);
void fx_reset(void *state);
void fx_sample(void *state, float left, float right, const double controls[8], float out[2]);

#ifdef __cplusplus
}
#endif
#endif
