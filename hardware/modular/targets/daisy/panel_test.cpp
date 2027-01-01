#include "panel.h"
#include <cassert>
#include <limits>
#ifdef SYM_ZIG
#include "midi_fifo.h"
#include "sym_zig.h"

static void check_midi() {
    MidiFifo fifo;
    uint8_t bytes[256];
    for(unsigned i = 0; i < sizeof(bytes); ++i) bytes[i] = uint8_t(i);
    unsigned got = 0, faults = 0;
    auto feed = [&](uint8_t b) { assert(b == uint8_t(got++)); };
    auto panic = [&]() { ++faults; };
    fifo.receive(bytes, sizeof(bytes));
    fifo.drain(feed, panic);
    assert(got == 16);
    fifo.receive(bytes, 11);
    for(int i = 0; i < 16; ++i) fifo.drain(feed, panic);
    assert(got == 267 && faults == 0);
    fifo.receive(bytes, sizeof(bytes));
    fifo.receive(bytes, 1);
    fifo.drain(feed, panic);
    fifo.drain(feed, panic);
    assert(got == 267 && faults == 1);

    // Interleave clock and active sensing with two running-status notes.
    // Render a reference with equivalent packets through the same Zig voice.
    const uint8_t first[] = {9, 0x90, 60, 80}, second[] = {9, 0x90, 69, 100};
    const uint8_t notes[] = {0x90, 60, 0xf8, 80, 0xfe, 69, 100};
    const float controls[] = {0.25f, 0.4f, 0.25f, 0.75f};
    float reference[96][2];
    sym_zig_init(panel::sample_rate);
    sym_zig_midi(first);
    sym_zig_midi(second);
    for(auto &frame : reference)
        sym_zig_sample(controls, 55, 0, 0.1f, -0.2f, &frame[0], &frame[1]);
    fifo.receive(notes, 2);
    fifo.drain(sym_zig_midi_byte, sym_zig_panic);
    fifo.fault(); // Abort the partial message and reset the voice.
    fifo.drain(sym_zig_midi_byte, sym_zig_panic);
    fifo.receive(notes, 3);
    fifo.drain(sym_zig_midi_byte, sym_zig_panic);
    fifo.receive(notes + 3, sizeof(notes) - 3);
    fifo.drain(sym_zig_midi_byte, sym_zig_panic);
    for(auto &frame : reference) {
        float l, r;
        sym_zig_sample(controls, 55, 0, 0.1f, -0.2f, &l, &r);
        assert(frame[0] == l && frame[1] == r);
    }
}
#endif

int main() {
#ifdef SYM_ZIG
    check_midi();
#endif
    using namespace panel;
    // A one-volt step doubles the frequency, even with an inverted buffer.
    assert(pitch(12000, 2000, 52000) == 110.0f);
    assert(pitch(42000, 52000, 2000) == 110.0f);
    assert(pitch(0, 2000, 52000) == 55.0f);
    assert(pitch(65535, 2000, 52000) == 1760.0f);

    Panel p;
    uint16_t raw[] = {0, 65535, 0, 65535, 0};
    p.update(raw, false);
    assert(p.controls[0] == 0 && p.controls[1] == 1);
    assert(p.controls[2] == 0 && p.controls[3] == 1);
    raw[2] = 65535;
    raw[4] = 65535;
    assert(p.controls[2] == 0 && !p.gate);
    p.update(raw, true);
    assert(p.gate && p.hz == pitch(65535, adc_at_zero_volts, adc_at_five_volts));
    assert(p.controls[0] == 0 && p.controls[2] > 0 && p.controls[2] < 1);
    raw[4] = 0;
    p.update(raw, true);
    assert(p.hz > 55.0f && p.hz < 1760.0f);
    for(int i = 0; i < 100; ++i)
        p.update(raw, false);
    assert(!p.gate && p.controls[2] > 0.999f);
    assert(output(0.125f) == 0.125f);
    assert(output(-2.0f) == -1.0f && output(2.0f) == 1.0f);
    assert(output(std::numeric_limits<float>::quiet_NaN()) == 0.0f);
    assert(output(std::numeric_limits<float>::infinity()) == 0.0f);
}
