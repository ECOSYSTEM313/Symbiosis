/* SPDX-License-Identifier: AGPL-3.0-or-later
 * One state per instrument. All calls owned by a single audio thread.
 * No OS, allocator or floating-point library needed on the board. */
#ifndef SYM_FM1_H
#define SYM_FM1_H
#ifdef __cplusplus
extern "C" {
#endif

#define SYM_FM1_NAME "Pulsar 8"
typedef struct {
        unsigned rate, phase, step, target, glide, decay, attack, release, scale;
        int low, band, peak, envelope, level, base;
        unsigned char param[8], keys[128], pressure[128], held;
} SymAcidVoice;
typedef union SymFm1 {
    struct {
        SymAcidVoice voice[8];
        unsigned count, serial, age[8];
    } bank;
    unsigned long long alignment;
    unsigned char bytes[8192];
} SymFm1;

extern const char *const sym_fm1_labels[8];
extern const unsigned char sym_fm1_defaults[8];

void sym_fm1_init(SymFm1 *s, unsigned rate);
void sym_fm1_voices(SymFm1 *s, unsigned voices);
void sym_fm1_set(SymFm1 *s, unsigned parameter, unsigned value);
void sym_fm1_note(SymFm1 *s, unsigned key, unsigned velocity);
void sym_fm1_render(SymFm1 *s, short *stereo, unsigned frames);

#ifdef __cplusplus
}
#endif
#endif
