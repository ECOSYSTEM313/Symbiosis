/* SPDX-License-Identifier: AGPL-3.0-or-later
 * Symbiosis host for Felucca's six MIT-licensed synthesizer engines.
 * Edit tools/fm1-community/guest.c, then regenerate via import.py.
 * All mutable state belongs to one instrument. The DSP runs at the FM-1
 * rate and control period regardless of the host's rate and buffer sizes.
 */
#include "sym_fm1.h"

#define NVOICE 8
#define NPART 1
enum { P_ATK, P_REL, P_FTYPE, P_E0, P_E1, P_E2, P_E3, P_E4, P_E5, P_E6, P_E7, P_COUNT };
#include "felucca.inc"

/* An index instead of an internal pointer keeps this state movable. */
typedef struct __attribute__((may_alias)) {
    track_t part;
    uint32_t engine, age, rate, phase, cursor, voices;
    int32_t block[CTL];
    int32_t left, right;
} Guest;

typedef char guest_fits_in_SymFm1[(sizeof(Guest) <= sizeof(SymFm1)) ? 1 : -1];

static Guest *guest(SymFm1 *s)
{
    return (Guest *)(void *)s->bytes;
}

void sym_guest_init(SymFm1 *s, unsigned rate, unsigned engine)
{
    Guest *g = guest(s);
    unsigned i;
    *g = (Guest){0};
    if (engine >= NELEM(engines))
        return;
    g->engine = engine;
    g->voices = NVOICE;
#ifdef SYM_FM1_BOARD
    (void)rate;
    g->rate = FS;
#else
    g->rate = rate >= 8000 && rate <= 384000 ? rate : FS;
    g->phase = 2 * g->rate;
#endif
    g->cursor = CTL;
    for (i = 0; i < 8; ++i)
        g->part.p[P_E0 + i] = engines[engine]->edit[i].def;
}

void sym_guest_voices(SymFm1 *s, unsigned voices)
{
    Guest *g = guest(s);
    if (voices < 1)
        voices = 1;
    if (voices > NVOICE)
        voices = NVOICE;
    if (voices < g->voices) {
        for (unsigned i = voices; i < g->voices; ++i) {
            g->part.v[i] = (voice_t){0};
            g->part.wheels[i] = (drw_vc_t){0};
        }
        /* Discard the old mix, including any retired voices in the
         * resampler. Increasing the limit never revives a held key. */
        g->cursor = CTL;
        g->phase = 2 * g->rate;
        g->left = g->right = 0;
    }
    g->voices = voices;
}

void sym_guest_set(SymFm1 *s, unsigned parameter, unsigned value)
{
    Guest *g = guest(s);
    const param_desc_t *p;
    if (!g->rate || parameter >= 8)
        return;
    p = &engines[g->engine]->edit[parameter];
    if (value > 127)
        value = 127;
    g->part.p[P_E0 + parameter] =
        (int16_t)(p->min + ((int32_t)value * (p->max - p->min) + 63) / 127);
}

/* Retrigger the same pitch first, then use an idle voice, a release tail,
 * or the oldest held note. Ages use modular arithmetic across wraparound. */
static voice_t *choose_voice(Guest *g, unsigned key)
{
    unsigned i;
    voice_t *pick = g->part.v;
    for (i = 0; i < g->voices; ++i) {
        voice_t *v = &g->part.v[i];
        if (v->active && v->note == key)
            return v;
        if (!pick->active)
            continue;
        if (!v->active || v->gate < pick->gate ||
            (v->gate == pick->gate && g->age - v->age > g->age - pick->age))
            pick = v;
    }
    return pick;
}

void sym_guest_note(SymFm1 *s, unsigned key, unsigned velocity)
{
    Guest *g = guest(s);
    voice_t *v;
    const engine_t *e;
    unsigned i;
    if (!g->rate || key > 127)
        return;
    v = choose_voice(g, key);
    if (!velocity) {
        if (v->active && v->note == key) {
            v->gate = 0;
            v->stage = 3;
        }
        return;
    }
    e = engines[g->engine];
    voice_t previous = *v;
    if (!v->active)
        *v = (voice_t){0};
    v->vel = v->mvel = (uint8_t)(velocity > 127 ? 127 : velocity);
    v->note = (uint8_t)key;
    v->pitch16 = v->pitch_cur = (int32_t)key * 16;
    v->age = ++g->age;
    v->gate = v->active = v->stage = 1;
    e->note_on(&g->part, v);
    if (previous.active) {
        for (i = 0; i < 3; ++i)
            v->ph[i] = previous.ph[i];
        for (i = 0; i < 8; ++i)
            if (i != 2 && i != 3 && (e->keep & (1u << i)))
                v->s[i] = previous.s[i];
    }
}

/* Velocity-sensitive amplitude host. Six control ticks to peak, decay
 * towards 75% sustain, then about 160 ms from full to -60 dB on release. */
static int32_t envelope(voice_t *v)
{
    const int32_t full = 1 << 24;
    if (!v->gate) {
        v->env -= (v->env + 31) >> 5;
        if (v->env < full / 1000) {
            v->env = 0;
            v->stage = v->active = 0;
        }
    } else if (v->stage == 1) {
        v->env += (full + 5) / 6;
        if (v->env >= full) {
            v->env = full;
            v->stage = 2;
        }
    } else {
        v->env -= (v->env - 3 * full / 4) >> 5;
    }
    return v->env >> 9;
}

static void render_block(Guest *g)
{
    const engine_t *e = engines[g->engine];
    unsigned i;
    if (e->block)
        e->block(&g->part);
    for (i = 0; i < CTL; ++i)
        g->block[i] = 0;
    for (i = 0; i < g->voices; ++i) {
        voice_t *v = &g->part.v[i];
        vmod_t m = {0};
        if (!v->active)
            continue;
        m.envq15 = envelope(v);
        if (e->amp)
            m.envq15 = e->amp(&g->part, v, m.envq15);
        if (!v->active)
            continue;
        m.amp0 = v->env_out;
        m.amp1 = (m.envq15 * v->vel + 63) / 127;
        v->env_out = m.amp1;
        m.shape = 64 << 8;
        m.pitch16 = v->pitch16;
        m.inc = pitch_inc((uint32_t)m.pitch16);
        e->render(&g->part, v, g->block, CTL, &m);
    }
    g->cursor = 0;
}

static int32_t next_sample(Guest *g)
{
    if (g->cursor == CTL)
        render_block(g);
    return soft_knee(g->block[g->cursor++] / 3, 16000);
}

void sym_guest_render(SymFm1 *s, short *stereo, unsigned frames)
{
    Guest *g = guest(s);
    while (frames--) {
        int32_t sample = 0;
        if (g->rate == FS) {
            sample = next_sample(g);
        }
#ifndef SYM_FM1_BOARD
        else if (g->rate) {
            while (g->phase >= g->rate) {
                g->left = g->right;
                g->right = next_sample(g);
                g->phase -= g->rate;
            }
            sample = g->left + (int32_t)(((int64_t)(g->right - g->left) * g->phase) / g->rate);
            g->phase += FS;
        }
#endif
        *stereo++ = (short)sample;
        *stereo++ = (short)sample;
    }
}
