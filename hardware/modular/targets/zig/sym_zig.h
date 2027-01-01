#ifndef SYM_ZIG_H
#define SYM_ZIG_H
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
/* One audio-owned instance. Serialize MIDI, reset and render on that owner.
   Copy bytes out of interrupt/DMA queues before calling these functions. */
void sym_zig_init(float rate);
void sym_zig_midi(const uint8_t usb_packet[4]);
void sym_zig_midi_byte(uint8_t byte);
void sym_zig_panic(void);
void sym_zig_sample(const float knobs[4], float hz, int gate, float in_l,
                    float in_r, float *left, float *right);
#ifdef __cplusplus
}
#endif
#endif
