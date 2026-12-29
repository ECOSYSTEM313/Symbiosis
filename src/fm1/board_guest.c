/* Adapter appended to the selected Felucca build by the Symbiosis exporter.
 * SYM_FM1_ENGINE, SYM_FM1_LABELS and SYM_FM1_PATCH are generated constants. */
#include "sym_patch.h"
const char *const sym_fm1_labels[8] = SYM_FM1_LABELS;
const unsigned char sym_fm1_defaults[8] = SYM_FM1_PATCH;

void sym_fm1_init(SymFm1 *s, unsigned rate) {
    sym_guest_init(s, rate, SYM_FM1_ENGINE);
    sym_guest_voices(s, SYM_FM1_VOICES);
    for (unsigned i = 0; i < 8; ++i) sym_guest_set(s, i, sym_fm1_defaults[i]);
}
void sym_fm1_voices(SymFm1 *s, unsigned count) { sym_guest_voices(s, count); }
void sym_fm1_set(SymFm1 *s, unsigned i, unsigned value) {
    sym_guest_set(s, i, value);
}
void sym_fm1_note(SymFm1 *s, unsigned key, unsigned velocity) {
    sym_guest_note(s, key, velocity);
}
void sym_fm1_render(SymFm1 *s, short *stereo, unsigned frames) {
    sym_guest_render(s, stereo, frames);
}
