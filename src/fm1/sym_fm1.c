/* SPDX-License-Identifier: AGPL-3.0-or-later
 * Pulsar 8. Same mono/poly engine in the Zig rack and on the FM-1.
 * 32-bit integer arithmetic. Negative right shifts must be arithmetic.
 * No global voice state, libc, division in the render loop or floating point. */
#include "sym_fm1.h"
#include "sym_patch.h"

typedef char require_int32[(sizeof(int) == 4 && sizeof(short) == 2) ? 1 : -1];
const char *const sym_fm1_labels[8] = {
    "Cutoff", "Reso", "Env Mod", "Decay", "Accent", "Wave", "Drive", "Slide"
};
const unsigned char sym_fm1_defaults[8] = SYM_FM1_PATCH;

static int limit(int x, int n) { return x > n ? n : x < -n ? -n : x; }

/* Geometric cutoff and time scales sampled at 1/16 intervals. */
static unsigned interpolate(const unsigned short *a, unsigned knob) {
    unsigned i = knob >> 3;
    return a[i] + ((a[i+1] - a[i]) * (knob & 7u) + 4u) / 8u;
}

static void voice_set(SymAcidVoice *s, unsigned i, unsigned v) {
    static const unsigned short hz[17] = {314, 357, 406, 461, 524, 595, 677, 769, 874, 993, 1129, 1283, 1458, 1657, 1883, 2140, 2433};
    static const unsigned short ms[17] = {200, 231, 267, 309, 357, 413, 478, 552, 638, 738, 853, 986, 1140, 1318, 1524, 1762, 2037};
    if (i >= 8u) return;
    if (v > 127u) v = 127u;
    s->param[i] = (unsigned char)v;
    if (i == 0) s->base = (int)interpolate(hz, v);
    if (i == 3) {
        /* Filter envelope reaches -40 dB after the selected decay. */
        unsigned samples = s->rate * interpolate(ms, v) / 1000u;
        s->decay = (4605u * 2048u) / samples + 1u;
    }
    if (i == 7) {
        unsigned samples = (s->rate / 100u) * (40u + 56u * v) / 1000u + 1u;
        s->glide = 0;
        while (samples > 1u) { s->glide++; samples >>= 1; }
    }
}

static void voice_init(SymAcidVoice *s, unsigned rate) {
    unsigned i;
    if (rate < 8000 || rate > 384000) rate = 44100;
    s->rate = rate;
    s->phase = s->step = s->target = 0;
    s->level = s->peak = s->low = s->band = 0;
    s->held = 0;
    s->envelope = 0;
    s->scale = 1686629713u / rate; /* pi * 16384 * 32768 */
    s->attack = 32768000u / rate;
    s->release = 2048000u / rate;
    for (i = 0; i < 8; ++i) voice_set(s, i, sym_fm1_defaults[i]);
}

/* 12-TET at A4 = 440 Hz. Split the division to retain fractional Hz on
 * processors without a 64-bit divide. Return phase in cycles / 2^32. */
static unsigned increment(unsigned n, unsigned rate) {
    static const unsigned base[12] = {548668578, 581294109, 615859655, 652480576, 691279090, 732384684, 775934544, 822074013, 870957077, 922746880, 977616265, 1035748353};
    unsigned q16 = base[n % 12] >> (10u - n / 12u);
    unsigned whole = q16 / rate;
    unsigned remain = q16 - whole * rate;
    /* quotient is the upper 16 bits of the phase step */
    if (whole > 30000u) return 30000u << 16;
    return (whole << 16) + (((remain << 12) / rate) << 4);
}

static void voice_note(SymAcidVoice *s, unsigned key, unsigned velocity) {
    unsigned i, count = s->held;
    unsigned char *keys = s->keys;
    if (key > 127) return;
    if (velocity > 127) velocity = 127;
    /* Last key priority, including return to a still-held lower key. */
    for (i = 0; i < count && keys[i] != key; ++i) {}
    if (i < count) {
        --count;
        for (; i < count; ++i) keys[i] = keys[i+1];
    } else if (!velocity) return;
    if (velocity) {
        keys[count++] = (unsigned char)key;
        s->pressure[key] = (unsigned char)velocity;
    }
    if (count) {
        unsigned current = keys[count-1];
        s->target = increment(current, s->rate);
        if (!s->held) {
            s->step = s->target;
            s->envelope = 1 << 23;
        }
        s->peak = s->pressure[current];
    }
    s->held = (unsigned char)count;
}

static void voice_render(SymAcidVoice *s, short *stereo, unsigned frames) {
    const unsigned char *p = s->param;
    int low = s->low, band = s->band;
    int damp = 20600 - 148 * p[1];
    int accent = (s->peak > 95) ? p[4] * (s->peak - 95) : 0;
    int gain = s->held ? s->peak * 160 + 2 * accent : 0;
    int coefficient = (int)(s->held ? s->attack : s->release);
    while (frames--) {
        /* The sleep boundary is a sample, independent of render chunking. */
        if (!s->held && !s->level) {
            *stereo++ = 0;
            *stereo++ = 0;
            continue;
        }
        unsigned env = (unsigned)s->envelope;
        /* 23-bit envelope and a small rounding term to reach exactly zero. */
        unsigned loss = ((env >> 9) * s->decay >> 12) + 1u;
        s->envelope = env > loss ? (int)(env - loss) : 0;
        unsigned hz = (unsigned)s->base + ((env >> 12) * (p[2]*32u + (unsigned)accent) >> 11);
        unsigned f = (hz * s->scale) >> 15;
        int freq = f > 11468u ? 11468 : (int)f;
        int gap = (int)s->target - (int)s->step;
        s->step += (unsigned)((gap + (gap > 0 ? (int)((1u << s->glide)-1u) : 0)) >> s->glide);
        int level = s->level;
        int change = ((gain - level) * coefficient) >> 15;
        level += (change == 0 && gain > level) ? 1 : change;
        s->level = level;
        /* Two half-samples per output frame. Damp and integrator limits
         * bound the state even at full resonance and the lowest host rate. */
        int mix = 0;
        for (unsigned half = 0; half < 2; ++half) {
            s->phase += (s->step + half) >> 1;
            int saw = (int)(s->phase >> 18) - 8192;
            int square = saw < 0 ? -6144 : 6144;
            int sample = saw + (((square - saw) * p[5]) >> 7);
            low = limit(low + ((band * freq) >> 14), 24576);
            int high = sample - low - ((band * damp) >> 14);
            band = limit(band + ((high * freq) >> 14), 24576);
            mix += low;
        }
        int x = limit((mix * (32 + p[6])) >> 6, 24575);
        /* Cubic soft saturation. */
        x -= (((x * x) >> 15) * x) >> 16;
        short y = (short)((x * level) >> 15);
        *stereo++ = y;
        *stereo++ = y;
    }
    s->low = low;
    s->band = band;
}

void sym_fm1_voices(SymFm1 *s, unsigned count) {
    if (count < 1 || count > 8 || count == s->bank.count) return;
    /* A mono card contains a last-key stack. Don't let old keys come
     * back after switching modes or raising the limit. */
    for (unsigned i = 0; i < 8; ++i) {
        SymAcidVoice *v = s->bank.voice + i;
        if (i >= count) {
            v->held = 0;
            v->low = v->band = v->level = 0;
        } else if (v->held > 1) {
            v->keys[0] = v->keys[v->held - 1];
            v->held = 1;
        }
    }
    s->bank.count = count;
}

void sym_fm1_init(SymFm1 *s, unsigned rate) {
    for (unsigned i = 0; i < 8; ++i) {
        voice_init(s->bank.voice+i, rate);
        s->bank.age[i] = 0;
    }
    s->bank.serial = 0;
    s->bank.count = 1;
    sym_fm1_voices(s, SYM_FM1_VOICES);
}

void sym_fm1_set(SymFm1 *s, unsigned i, unsigned value) {
    for (unsigned k = 0; k < 8; ++k) voice_set(s->bank.voice+k, i, value);
}

void sym_fm1_note(SymFm1 *s, unsigned key, unsigned velocity) {
    SymAcidVoice *cards = s->bank.voice;
    if (key > 127) return;
    if (s->bank.count == 1) {
        voice_note(cards, key, velocity);
        return;
    }
    /* Reuse this key, then the quietest tail, then the oldest held key. */
    unsigned slot = 0;
    for (unsigned i = 0; i < s->bank.count; ++i) {
        if (cards[i].held && cards[i].keys[0] == key) {
            slot = i;
            break;
        }
        if (!cards[i].held) {
            if (cards[slot].held || cards[i].level < cards[slot].level) slot = i;
        } else if (cards[slot].held &&
            s->bank.serial - s->bank.age[i] > s->bank.serial - s->bank.age[slot]) slot = i;
    }
    if (velocity) {
        cards[slot].held = 0;
        s->bank.age[slot] = ++s->bank.serial;
    }
    voice_note(cards+slot, key, velocity);
}

void sym_fm1_render(SymFm1 *s, short *stereo, unsigned frames) {
    if (s->bank.count == 1) {
        voice_render(s->bank.voice, stereo, frames);
        return;
    }
    static const int norm[9] = {0, 32768, 23170, 18919, 16384, 14654, 13377, 12385, 11585};
    while (frames) {
        unsigned n = frames > 32 ? 32 : frames;
        int sum[32] = {0};
        short pair[64];
        for (unsigned k = 0; k < s->bank.count; ++k) {
            SymAcidVoice *v = s->bank.voice+k;
            if (!v->held && !v->level) continue;
            voice_render(v, pair, n);
            for (unsigned i = 0; i < n; ++i) sum[i] += pair[2*i];
        }
        for (unsigned i = 0; i < n; ++i) {
            short y = (short)limit((sum[i] * norm[s->bank.count]) >> 15, 32767);
            *stereo++ = y;
            *stereo++ = y;
        }
        frames -= n;
    }
}
