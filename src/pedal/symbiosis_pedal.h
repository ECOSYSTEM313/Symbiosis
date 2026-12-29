#ifndef SYMBIOSIS_PEDAL_H
#define SYMBIOSIS_PEDAL_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Native ABI. Controls must remain stable for the duration of the call. */
typedef struct {
    uint8_t mode;       /* 0 overdrive, 1 distortion, 2 fuzz */
    uint8_t gain;       /* percent */
    int16_t bass;       /* tenths of a dB */
    int16_t mid;        /* tenths of a dB */
    uint16_t mid_hz;
    int16_t treble;     /* tenths of a dB */
    uint8_t sub;        /* 0 or 1 */
    uint8_t wet;        /* percent */
    int16_t output;     /* tenths of a dB */
} SymbiosisPedalControls;

#define SYMBIOSIS_PEDAL_DEFAULTS {0, 40, 0, 0, 800, 0, 0, 100, -60}
#define SYMBIOSIS_PEDAL_RATE 48000
#define SYMBIOSIS_PEDAL_MAX_FRAMES 64
#define SYMBIOSIS_PEDAL_LATENCY 15

/* One instance. Call reset only between blocks, from the audio owner. */
void symbiosis_pedal_reset(void);
/* Process 2 * frames writable floats in place. Returns -1 on invalid input,
   0 on success. A zero-frame call permits null pointers. */
int symbiosis_pedal_process(float *interleaved, uint32_t frames,
                            const SymbiosisPedalControls *controls);

#ifdef __cplusplus
}
#endif
#endif
