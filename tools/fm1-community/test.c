/* SPDX-License-Identifier: AGPL-3.0-or-later
 * Run as a separate executable against the exact C artifact used in the DAW.
 */
#undef NDEBUG
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <string.h>
#include "felucca/sym_guest.c"

static int peak(const short *stereo, unsigned n)
{
    int result = 0;
    for (unsigned i = 0; i < n; ++i) {
        int x = stereo[2 * i];
        assert(x == stereo[2 * i + 1]);
        if (x < 0)
            x = -x;
        if (x > result)
            result = x;
    }
    return result;
}

static void check_product(void)
{
    /* Include a high NOISE crossfade value that overflowed a signed product. */
    const int x[] = {-150000, -65537, -32769, -32768, -1, 0, 32767, 65536, 104099, 150000};
    const int y[] = {-32768, -1, 0, 1, 31720, 32767, 32768};
    for (unsigned i = 0; i < NELEM(x); ++i)
        for (unsigned j = 0; j < NELEM(y); ++j)
            assert(mulq15(x[i], y[j]) == ((int64_t)x[i] * y[j] >> 15));
}

static void ranges(unsigned engine)
{
    SymFm1 state;
    sym_guest_init(&state, FS, engine);
    for (unsigned i = 0; i < 8; ++i) {
        const param_desc_t *desc = &engines[engine]->edit[i];
        const int16_t *p = &guest(&state)->part.p[P_E0 + i];
        assert(*p == desc->def);
        sym_guest_set(&state, i, 0);
        assert(*p == desc->min);
        for (unsigned value = 1; value <= 127; ++value) {
            int prior = *p;
            sym_guest_set(&state, i, value);
            assert(*p >= prior && *p <= desc->max);
        }
        assert(*p == desc->max);
        sym_guest_set(&state, i, ~0u);
        assert(*p == desc->max);
    }
}

static void check_blocks(unsigned engine, unsigned rate)
{
    enum { frames = 4099 };
    short a[2 * frames], b[2 * frames], noise[122];
    SymFm1 full, split, other;
    sym_guest_init(&full, rate, engine);
    sym_guest_init(&split, rate, engine);
    sym_guest_init(&other, rate, engine);
    sym_guest_note(&full, 69, 105);
    sym_guest_note(&split, 69, 105);
    sym_guest_note(&other, 37, 121);
    sym_guest_render(&full, a, frames);
    for (unsigned i = 0; i < frames;) {
        unsigned n = i % 51 + 1;
        if (n > frames - i)
            n = frames - i;
        sym_guest_set(&other, 7, i & 127u);
        sym_guest_render(&other, noise, 61);
        sym_guest_render(&split, b + 2 * i, n);
        i += n;
    }
    assert(memcmp(a, b, sizeof a) == 0);
    assert(peak(a, frames) > 32);
    sym_guest_note(&split, 69, 0);
    for (unsigned i = 0; i < rate / 3 + frames; i += frames)
        sym_guest_render(&split, b, frames);
    assert(peak(b, frames) == 0);
}

static void check_pitch(unsigned rate)
{
    SymFm1 s;
    short block[2 * 127];
    int last = 0, rises = 0;
    sym_guest_init(&s, rate, 0);
    sym_guest_set(&s, 1, 0);
    sym_guest_set(&s, 2, 0);
    sym_guest_note(&s, 69, 108);
    for (unsigned i = 0; i < rate; i += 127) {
        unsigned n = rate - i < 127 ? rate - i : 127;
        sym_guest_render(&s, block, n);
        for (unsigned k = 0; k < n; ++k) {
            int sample = block[2 * k];
            if (sample > 20 && last <= 0)
                ++rises;
            if (sample > 20 || sample < -20)
                last = sample;
        }
    }
    assert(rises >= 437 && rises <= 443);
}

static void events(unsigned engine)
{
    SymFm1 s;
    short block[2 * 67];
    sym_guest_init(&s, 48000, engine);
    sym_guest_note(&s, 128, 120);
    sym_guest_set(&s, 8, 127);
    sym_guest_render(&s, block, 67);
    assert(peak(block, 67) == 0);
    for (unsigned key = 0; key <= NVOICE; ++key)
        sym_guest_note(&s, key, 120);
    assert(guest(&s)->part.v[0].note == NVOICE);
    sym_guest_note(&s, 0, 0);
    assert(guest(&s)->part.v[0].gate);
    unsigned seed = 1;
    for (unsigned i = 0; i < 8192; ++i) {
        seed = seed * 1664525u + 1013904223u;
        sym_guest_set(&s, i & 7, seed >> 25);
        sym_guest_note(&s, (seed >> 8) & 127, i % 4 == 0 ? 0 : 127);
        sym_guest_render(&s, block, 67);
        assert(peak(block, 67) < 32768);
    }
}

static void guest_limits(unsigned engine, unsigned rate)
{
    SymFm1 s;
    short block[2 * 127];
    sym_guest_init(&s, rate, engine);
    Guest *g = guest(&s);
    assert(g->voices == NVOICE);
    for (unsigned count = 1; count < NVOICE; ++count) {
        for (unsigned i = 0; i < NVOICE; ++i)
            sym_guest_note(&s, 48 + i, 100);
        for (unsigned i = 0; i < count; ++i)
            sym_guest_note(&s, 48 + i, 0);
        for (unsigned i = 0; i < rate / 4; i += 127)
            sym_guest_render(&s, block, 127);
        assert(peak(block, 127) > 0);
        /* Retire every sounding voice midway through a control block.
         * Unconsumed samples must disappear along with the voices. */
        sym_guest_voices(&s, count);
        assert(g->voices == count);
        sym_guest_render(&s, block, 127);
        assert(peak(block, 127) == 0);
        sym_guest_voices(&s, 99);
        assert(g->voices == NVOICE);
        sym_guest_render(&s, block, 127);
        assert(peak(block, 127) == 0);
        for (unsigned i = count; i < NVOICE; ++i)
            sym_guest_note(&s, 48 + i, 0);
    }
    sym_guest_voices(&s, 0);
    assert(g->voices == 1);
    sym_guest_note(&s, 60, 127);
    sym_guest_note(&s, 63, 127);
    sym_guest_note(&s, 60, 0);
    assert(g->part.v[0].note == 63 && g->part.v[0].gate);
    for (unsigned i = 1; i < NVOICE; ++i)
        assert(!g->part.v[i].active);
    sym_guest_voices(&s, 8);
    sym_guest_note(&s, 63, 0);
    for (unsigned i = 0; i < rate / 4; i += 127)
        sym_guest_render(&s, block, 127);
    assert(peak(block, 127) == 0);
}

static void pulsar(unsigned rate)
{
    SymFm1 s, split;
    short a[2 * 1021 + 2], b[2 * 1021];
    sym_fm1_init(&s, rate);
    sym_fm1_voices(&s, 1);
    sym_fm1_note(&s, 128, 127);
    sym_fm1_set(&s, ~0u, 127);
    sym_fm1_render(&s, a, 1021);
    assert(s.bank.voice[0].held == 0 && peak(a, 1021) == 0);

    /* Both the MIDI frequency and the last-note priority stack. */
    for (unsigned key = 0; key < 128; ++key) {
        sym_fm1_note(&s, key, key + 1);
        const double want = 440.0 * exp2(((int)key - 69) / 12.0);
        const double actual = (double)s.bank.voice[0].target * rate / 4294967296.0;
        if (want < rate * (30000.0 / 65536.0))
            assert(fabs(1200 * log2(actual / want)) < 0.5);
        else
            assert(actual < rate / 2);
        assert(s.bank.voice[0].held == key + 1);
    }
    sym_fm1_note(&s, 0, 78);
    assert(s.bank.voice[0].held == 128 && s.bank.voice[0].peak == 78);
    sym_fm1_note(&s, 0, 0);
    assert(s.bank.voice[0].held == 127 && s.bank.voice[0].peak == 127);
    for (int key = 127; key > 0; --key) {
        assert(s.bank.voice[0].keys[key - 1] == key);
        sym_fm1_note(&s, (unsigned)key, 0);
    }
    assert(s.bank.voice[0].held == 0);

    /* Compare audible pitch against the expected step at steady state. */
    sym_fm1_init(&s, rate);
    sym_fm1_voices(&s, 1);
    sym_fm1_set(&s, 0, 127);
    sym_fm1_set(&s, 1, 0);
    sym_fm1_set(&s, 2, 0);
    sym_fm1_note(&s, 69, 110);
    int prior = 0, rises = 0;
    for (unsigned i = 0; i < rate; i += 1021) {
        unsigned n = rate - i < 1021 ? rate - i : 1021;
        sym_fm1_render(&s, a, n);
        for (unsigned j = 0; j < n; ++j) {
            if (a[2 * j] > 0 && prior <= 0)
                ++rises;
            prior = a[2 * j];
        }
    }
    assert(rises >= 437 && rises <= 443);
    assert(peak(a, 1021) > 32);

    /* Every corner of the eight knobs, fragmented buffers and a movable
     * instrument. The two guards are immediately outside the writable span. */
    split = s;
    a[0] = a[2043] = 12345;
    for (unsigned mask = 0; mask < 256; ++mask) {
        for (unsigned i = 0; i < 8; ++i) {
            unsigned value = (mask & (1u << i)) ? 127 : 0;
            sym_fm1_set(&s, i, value ? ~0u : 0);
            sym_fm1_set(&split, i, value);
            assert(s.bank.voice[0].param[i] == value);
        }
        unsigned velocity = mask < 128 ? 127 : 0;
        sym_fm1_note(&s, mask % 128, velocity);
        sym_fm1_note(&split, mask % 128, velocity);
        sym_fm1_render(&s, a + 1, 1021);
        sym_fm1_render(&split, b, mask);
        sym_fm1_render(&split, b + 2 * mask, 1021 - mask);
        assert(a[0] == 12345 && a[2043] == 12345);
        assert(peak(a + 1, 1021) <= 16384);
        assert(memcmp(a + 1, b, sizeof b) == 0);
    }
    assert(s.bank.voice[0].held == 0);
    for (unsigned i = 0; i < rate / 2 + 1021; i += 1021)
        sym_fm1_render(&s, a, 1021);
    assert(peak(a, 1021) == 0 && s.bank.voice[0].level == 0);
}

static void pulsar_poly(unsigned count)
{
    SymFm1 s, split;
    short a[2 * 1021], b[2 * 1021];
    sym_fm1_init(&s, 48000);
    sym_fm1_voices(&s, 1);
    sym_fm1_note(&s, 48, 80);
    sym_fm1_note(&s, 56, 101);
    sym_fm1_voices(&s, count);
    assert(s.bank.count == count);
    assert(s.bank.voice[0].held == 1 && s.bank.voice[0].keys[0] == 56);
    for (unsigned i = 1; i < count; ++i)
        sym_fm1_note(&s, 56 + i, 127);
    sym_fm1_note(&s, 73, 120);
    sym_fm1_note(&s, 56, 0);
    assert(s.bank.voice[0].held && s.bank.voice[0].keys[0] == 73);
    for (unsigned i = 0; i < 8; ++i) {
        assert(s.bank.voice[i].held == (i < count));
        sym_fm1_set(&s, i, 127);
    }
    split = s;
    for (unsigned k = 0; k < 24; ++k) {
        if (k == 3 || k == 20) {
            for (unsigned i = 0; i < 128; ++i) {
                sym_fm1_note(&s, i, 0);
                sym_fm1_note(&split, i, 0);
            }
        }
        if (k == 17) {
            sym_fm1_note(&s, 64, 110);
            sym_fm1_note(&split, 64, 110);
        }
        sym_fm1_render(&s, a, 1021);
        for (unsigned i = 0; i < 1021; ++i)
            sym_fm1_render(&split, b + 2 * i, 1);
        assert(memcmp(a, b, sizeof a) == 0);
        assert(peak(a, 1021) <= 32767);
    }
    for (unsigned i = 0; i < count; ++i)
        sym_fm1_note(&s, 56 + i, 127);
    sym_fm1_render(&s, a, 1021);
    sym_fm1_voices(&s, 1);
    sym_fm1_voices(&s, count);
    for (unsigned i = 1; i < count; ++i)
        assert(!s.bank.voice[i].held && !s.bank.voice[i].level);
    for (unsigned key = 0; key < 128; ++key)
        sym_fm1_note(&s, key, 0);
    for (unsigned k = 0; k < 24; ++k)
        sym_fm1_render(&s, a, 1021);
    assert(peak(a, 1021) == 0);
}

int main(void)
{
#ifdef SYM_FM1_BOARD
    unsigned rates[] = {44100};
#else
    unsigned rates[] = {32000, 44100, 48000, 96000, 192000};
#endif
    assert(NELEM(engines) == 6);
    check_product();
    for (unsigned r = 0; r < NELEM(rates); ++r)
        check_pitch(rates[r]);
    for (unsigned e = 0; e < NELEM(engines); ++e) {
        ranges(e);
        for (unsigned r = 0; r < NELEM(rates); ++r) {
            check_blocks(e, rates[r]);
            guest_limits(e, rates[r]);
        }
        events(e);
        printf("ok %s\n", engines[e]->name);
    }
    printf("%zu bytes of per-instance state\n", sizeof(Guest));
    pulsar(8000);
    for (unsigned r = 0; r < NELEM(rates); ++r)
        pulsar(rates[r]);
    pulsar(384000);
    for (unsigned count = 2; count <= 8; ++count)
        pulsar_poly(count);
    printf("ok %s\n", SYM_FM1_NAME);
}
