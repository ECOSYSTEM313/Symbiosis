/* SPDX-License-Identifier: AGPL-3.0-or-later
 * fm1-base includes this file after its platform, display and touch helpers.
 * Only app_render touches the core after startup. */
#include "sym_fm1.h"

enum { SYM_CC = 20, SYM_RATE = 44100, SYM_PANEL = NPORTS };
static SymFm1 synth;
static short samples[2 * APP_BLOCK];
static volatile uint8_t controls[APP_PARAM_MAX];
static uint8_t applied[APP_PARAM_MAX];
static volatile uint32_t reset_pending;
static int32_t gain_q12;

/* A key, a USB channel and a TRS channel may all hold the same pitch.
 * Each input can release only its own notes. */
static uint32_t owners[128][NPORTS + 1];
static volatile uint32_t held;

static void sym_key(unsigned port, unsigned channel, unsigned note, unsigned velocity)
{
    uint32_t *sources = owners[note];
    uint32_t bit = 1u << channel;
    if (velocity) {
        unsigned first = 1;
        for (unsigned i = 0; i <= SYM_PANEL; ++i)
            if (sources[i]) first = 0;
        held += first;
        sources[port] |= bit;
        sym_fm1_note(&synth, note, velocity);
    } else if (sources[port] & bit) {
        sources[port] &= ~bit;
        for (unsigned i = 0; i <= SYM_PANEL; ++i)
            if (sources[i]) return;
        --held;
        sym_fm1_note(&synth, note, 0);
    }
}

/* One aligned word per physical key. The pitch is latched at key down, so
 * changing octave mid-note does not change the note-off. */
static volatile uint32_t sym_panel[NKEYS];
static uint32_t previous[NKEYS];

static void sym_events(void)
{
    uint32_t packet;
    int source;
    for (unsigned k = 0; k < NKEYS; ++k) {
        uint32_t now = sym_panel[k], old = previous[k];
        if (now == old) continue;
        if (old) sym_key(SYM_PANEL, k, old >> 8, 0);
        if (now) sym_key(SYM_PANEL, k, now >> 8, now & 127);
        previous[k] = now;
    }
    /* Bound each block's input work, even under a continuous controller dump. */
    for (unsigned n = 0; n < 64 && plat_midi_in(&packet, &source); ++n) {
        unsigned op = packet >> 12 & 15, channel = packet >> 8 & 15;
        unsigned a = packet >> 16 & 127, b = packet >> 24 & 127;
        if ((unsigned)source >= NPORTS) continue;
        if (op == 8 || op == 9) {
            sym_key(source, channel, a, op == 9 ? b : 0);
        } else if (op == 11 && a >= SYM_CC && a < SYM_CC + APP_PARAM_MAX) {
            controls[a - SYM_CC] = b;
        } else if (op == 11 && (a == 120 || a == 123)) {
            for (unsigned i = 0; i < 128; ++i)
                sym_key(source, channel, i, 0);
        }
    }
}

static void sym_reset(void)
{
    sym_fm1_init(&synth, SYM_RATE);
    for (unsigned i = 0; i < APP_PARAM_MAX; ++i)
        applied[i] = sym_fm1_defaults[i];
    for (unsigned i = 0; i < 128; ++i)
        for (unsigned j = 0; j <= SYM_PANEL; ++j)
            owners[i][j] = 0;
    for (unsigned k = 0; k < NKEYS; ++k) previous[k] = sym_panel[k];
    held = reset_pending = 0;
    gain_q12 = 0;
}

void app_render(int32_t *lr, uint32_t frames, uint32_t master_q12)
{
    if (reset_pending) sym_reset();
    sym_events();
    for (unsigned i = 0; i < APP_PARAM_MAX; ++i) {
        unsigned v = controls[i];
        if (v != applied[i]) {
            sym_fm1_set(&synth, i, v);
            applied[i] = v;
        }
    }
    int32_t target = master_q12 > 4096 ? 4096 : (int32_t)master_q12;
    while (frames) {
        unsigned n = frames > APP_BLOCK ? APP_BLOCK : frames;
        sym_fm1_render(&synth, samples, n);
        for (unsigned i = 0; i < 2 * n; i += 2) {
            /* Slew MASTER over at most 128 frames. Convert s16 to signed 24-bit. */
            gain_q12 += clamp(target - gain_q12, -32, 32);
            *lr++ = (samples[i] * gain_q12) / 16;
            *lr++ = (samples[i + 1] * gain_q12) / 16;
        }
        frames -= n;
    }
}

void app_panic(void) { reset_pending = 1; }

/* Companion uses the same stable parameter IDs as the hardware MIDI CCs. */
int app_param(uint32_t i, plat_param_t *p)
{
    if (i >= APP_PARAM_MAX) return -1;
    *p = (plat_param_t){ SYM_CC + i, PLAT_PT_NUMBER, i / 4, 0, 0, 127,
                        sym_fm1_defaults[i], sym_fm1_labels[i], 0, 0 };
    return 0;
}

const char *app_param_group(uint32_t group)
{
    return group == 0 ? "A" : group == 1 ? "B" : 0;
}

int32_t app_param_get(uint32_t i) { return i < APP_PARAM_MAX ? controls[i] : 0; }

int32_t app_param_set(uint32_t i, int32_t value)
{
    if (i >= APP_PARAM_MAX) return 0;
    controls[i] = clamp(value, 0, 127);
    return controls[i];
}

static struct {
    uint32_t keys, buttons, dirty, shown_held;
    unsigned page;
    int octave;
    uint8_t shown[APP_PARAM_MAX];
    char message[37];
    uint32_t until;
} screen;

void app_init(void)
{
    screen.page = screen.keys = screen.buttons = screen.until = 0;
    screen.octave = 0;
    for (unsigned k = 0; k < NKEYS; ++k) sym_panel[k] = 0;
    for (unsigned i = 0; i < APP_PARAM_MAX; ++i) controls[i] = sym_fm1_defaults[i];
    sym_reset();
}

void app_ui_init(void)
{
    touch_on(1);
    screen.dirty = 1;
}

void app_say(const char *a, const char *b)
{
    unsigned n = 0;
    while (a && *a && n < 36) screen.message[n++] = *a++;
    if (b && *b && n < 36) screen.message[n++] = ' ';
    while (b && *b && n < 36) screen.message[n++] = *b++;
    screen.message[n] = 0;
    screen.until = plat_ms() + 1400;
    screen.dirty = 1;
    if (ann_on()) ann_say(screen.message, 0, ANN_NOW);
}

static void sym_send(unsigned op, unsigned n, unsigned v)
{
    plat_midi_out(op | (op << 12) | (n << 16) | (v << 24));
}

void app_input_only(void)
{
    uint32_t buttons = plat_buttons(), pressed = buttons & ~screen.buttons;
    screen.buttons = buttons;
    if (pressed) screen.dirty = 1;
    if (pressed & (1u << B_SEL)) screen.page ^= 1;
    if (pressed & (1u << B_HOME)) {
        uint32_t lock = plat_lock();
        for (unsigned i = 0; i < APP_PARAM_MAX; ++i) controls[i] = sym_fm1_defaults[i];
        plat_unlock(lock);
        screen.page = 0;
        app_say("PATCH RESTORED", 0);
    }
    if (pressed & (1u << B_OCTDN)) screen.octave = clamp(screen.octave - 1, -2, 2);
    if (pressed & (1u << B_OCTUP)) screen.octave = clamp(screen.octave + 1, -2, 2);
    if (pressed & (1u << B_PLAY)) {
        app_panic();
        sym_send(11, 123, 0);
        app_say("NOTES OFF", 0);
    }
    for (unsigned k = 0; k < 4; ++k) {
        int32_t delta = plat_enc(EN_K1 + k);
        if (!delta) continue;
        unsigned i = screen.page * 4 + k;
        uint32_t lock = plat_lock();
        int32_t value = app_param_set(i, controls[i] + clamp(delta, -127, 127));
        plat_unlock(lock);
        sym_send(11, SYM_CC + i, value);
    }
    touch_poll();
    uint32_t keys = touch_keys();
    for (unsigned k = 0; k < NKEYS; ++k) {
        uint32_t bit = 1u << k;
        if (!((screen.keys ^ keys) & bit)) continue;
        if (keys & bit) {
            unsigned note = 53 + (int)k + 12 * screen.octave;
            unsigned velocity = clamp(touch_vel(k), 1, 127);
            sym_panel[k] = (note << 8) | velocity;
            sym_send(9, note, velocity);
        } else {
            sym_send(8, sym_panel[k] >> 8, 0);
            sym_panel[k] = 0;
        }
    }
    screen.keys = keys;
    plat_lights(screen.page << B_SEL, keys, 1u << B_SEL, 0, 1);
}

#define INK RGB(13, 18, 29)
#define SEA RGB(65, 223, 195)
#define SUN RGB(255, 184, 92)
#define INSET RGB(31, 42, 57)
#define LABEL RGB(171, 186, 201)

static void sym_draw(void)
{
    uint16_t accent = screen.page ? SUN : SEA;
    cv_begin(240, 34, INK);
    cv_text(10, 9, &FONT_B, SYM_FM1_NAME, C_WHITE);
    cv_text(164, 11, &FONT_XS, "SYMBIOSIS", LABEL);
    cv_rect(10, 32, 220, 1, INSET);
    cv_blit(0, 0);
    for (unsigned k = 0; k < 4; ++k) {
        unsigned i = screen.page * 4 + k;
        unsigned v = screen.shown[i];
        char knob[] = {'K', '1' + k, 0};
        char value[] = {'0' + v / 100, '0' + v / 10 % 10, '0' + v % 10, 0};
        cv_begin(240, 42, INK);
        cv_text(10, 9, &FONT_XS, knob, accent);
        cv_text(38, 7, &FONT_B, sym_fm1_labels[i], C_WHITE);
        const char *number = value + (v >= 100 ? 0 : v >= 10 ? 1 : 2);
        cv_text(230 - text_w(&FONT_M, number), 3, &FONT_M, number, accent);
        cv_rect(10, 29, 220, 4, INSET);
        if (v) cv_rect(10, 29, (220 * v + 63) / 127, 4, accent);
        cv_blit(0, 34 + k * 42);
    }
    cv_begin(240, 38, INSET);
    if (screen.until) {
        cv_text(10, 13, &FONT_XS, screen.message, C_WHITE);
    } else {
        char oct[] = {'O', 'C', 'T', ' ', screen.octave < 0 ? '-' : '+',
                      '0' + (screen.octave < 0 ? -screen.octave : screen.octave), 0};
        cv_text(10, 13, &FONT_XS, "SEL", LABEL);
        cv_rect(36 + 23 * screen.page, 9, 18, 20, accent);
        cv_text(42, 13, &FONT_XS, "A", screen.page ? LABEL : INK);
        cv_text(65, 13, &FONT_XS, "B", screen.page ? INK : LABEL);
        cv_text(103, 13, &FONT_XS, oct, LABEL);
        cv_text(188, 13, &FONT_XS, screen.shown_held ? "GATE ON" : "IDLE", screen.shown_held ? SEA : LABEL);
    }
    cv_blit(0, 202);
}

void app_frame(void)
{
    app_input_only();
    if (screen.until && (int32_t)(plat_ms() - screen.until) >= 0) {
        screen.until = 0;
        screen.dirty = 1;
    }
    uint32_t count = held;
    if (count != screen.shown_held) {
        screen.shown_held = count;
        screen.dirty = 1;
    }
    for (unsigned i = 0; i < APP_PARAM_MAX; ++i) {
        unsigned v = controls[i];
        if (screen.shown[i] == v) continue;
        screen.shown[i] = v;
        if (i / 4 == screen.page) screen.dirty = 1;
    }
    if (screen.dirty) sym_draw();
    screen.dirty = 0;
    ann_tick(plat_ms());
}

#ifdef PLAT_HOST
int app_expect(const char *name, int *value)
{
    if (!strcmp(name, "held")) *value = held;
    else if (!strcmp(name, "octave")) *value = screen.octave;
    else if (!strcmp(name, "page")) *value = screen.page;
    else if (!strcmp(name, "key7")) *value = previous[7] >> 8;
    else if (name[0] == 'p' && name[1] >= '1' && name[1] <= '8' && !name[2])
        *value = applied[name[1] - '1'];
    else return 0;
    return 1;
}
#endif

#if defined(PLAT_RFM1) && defined(__wasm__)
/* RemoteFM1 fixes initial memory equal to maximum. Zig's WASI malloc asks
 * for memory.grow, which always fails there. Let this target's host buffers
 * share a bounded, 16-byte-aligned arena in the original 8 MiB. Blocks are
 * sorted by address so free gaps coalesce without a compaction pass. */
static unsigned char rf_pool[2u << 20] __attribute__((aligned(16)));
typedef struct SymArea { struct SymArea *next; uint32_t bytes; } SymArea;
static SymArea *rf_used;

void *malloc(size_t n)
{
    if (n > sizeof(rf_pool) - 16) return 0;
    uint32_t span = 16 + (((n ? n : 1u) + 15u) & ~15u);
    unsigned char *start = rf_pool;
    SymArea **entry = &rf_used;
    for (;;) {
        SymArea *next = *entry;
        unsigned char *limit = next ? (unsigned char *)next : rf_pool + sizeof(rf_pool);
        if ((uint32_t)(limit - start) >= span) {
            SymArea *a = (SymArea *)start;
            a->bytes = span;
            a->next = next;
            *entry = a;
            return start + 16;
        }
        if (!next) return 0;
        start = (unsigned char *)next + next->bytes;
        entry = &next->next;
    }
}

void free(void *ptr)
{
    for (SymArea **slot = &rf_used; *slot; slot = &(*slot)->next) {
        if ((unsigned char *)*slot + 16 == ptr) {
            *slot = (*slot)->next;
            break;
        }
    }
}
#endif
