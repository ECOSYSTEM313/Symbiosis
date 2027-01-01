// Link the native Zig ABI into a small ESP-IDF app. No external codec,
// ADC, DIN, USB, LED or board pin assignments are assumed.
#include "sym_zig.h"
#include "esp_timer.h"
#include <inttypes.h>
#include <math.h>
#include <stdio.h>

void app_main(void)
{
    const float knobs[4] = {0.25f, 0.5f, 0.75f, 0.375f};
    const uint8_t note_on[4] = {9, 0x90, 69, 96};
    const uint8_t note_off[4] = {8, 0x80, 69, 0};
    sym_zig_init(48000);
    float peak = 0;
    const int64_t start = esp_timer_get_time();
    for (int i = 0; i < 1024; ++i) {
        if (i == 256) sym_zig_midi(note_on);
        if (i == 512) sym_zig_midi(note_off);
        if (i == 640) {
            sym_zig_midi_byte(0x90);
            sym_zig_midi_byte(57);
            sym_zig_midi_byte(90);
        }
        if (i == 768) sym_zig_panic();
        float l, r;
        sym_zig_sample(knobs, 220, i >= 128 && i < 384,
                       i == 0 ? 0.5f : 0, i == 64 ? 0.25f : 0, &l, &r);
        if (!isfinite(l) || !isfinite(r)) {
            printf("Symbiosis non-finite output at frame %d\n", i);
            return;
        }
        if (fabsf(l) > peak) peak = fabsf(l);
        if (fabsf(r) > peak) peak = fabsf(r);
    }
    const int64_t elapsed = esp_timer_get_time() - start;
    printf("Symbiosis 1024 finite stereo frames, peak %.5f, total %" PRId64 " us\n",
           (double)peak, elapsed);
}
