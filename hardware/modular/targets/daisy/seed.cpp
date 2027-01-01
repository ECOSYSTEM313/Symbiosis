#include "daisy_seed.h"
#include "panel.h"

#ifdef SYM_DRAGON
#include "symbiosis_pedal.h"
static_assert(SYMBIOSIS_PEDAL_RATE == panel::sample_rate);
static_assert(SYMBIOSIS_PEDAL_MAX_FRAMES >= panel::block);
#else
#include "sym_device.h"
#if SYM_KIND_CONTROL
#error "Use the patch-init target for a DC control output."
#endif
static_assert(SYM_CONTROL_COUNT == 4);
#ifdef SYM_ZIG
#include "midi_fifo.h"
#include "stm32h7xx_ll_gpio.h"
#include "sym_zig.h"
static MidiFifo din;
static daisy::UartHandler uart;
// Reserve one cache line. A half transfer reports four bytes on a busy wire.
alignas(32) static uint8_t DMA_BUFFER_MEM_SECTION midi_dma[32];

static void receive(uint8_t *bytes, size_t count, void *, daisy::UartHandler::Result result) {
    if(result != daisy::UartHandler::Result::OK) return din.fault();
    din.receive(bytes, count);
}

static bool listen() {
    if(uart.DmaListenStart(midi_dma, 8, receive, nullptr) == daisy::UartHandler::Result::OK)
        return true;
    uart.DmaListenStop();
    return false;
}
#else
static SymDevice device;
#endif
#endif

static daisy::DaisySeed board;
static daisy::GPIO gate;
static panel::Panel knobs;

// Read these in an SWD watch window. No printing or USB traffic in the IRQ.
static volatile struct {
    uint32_t block_ticks, slowest_ticks, late_blocks;
    uint16_t pitch_code;
} seed_meter;

static void audio(daisy::AudioHandle::InputBuffer in,
                  daisy::AudioHandle::OutputBuffer out, size_t frames) {
    const uint32_t started = daisy::System::GetTick();
#ifdef SYM_ZIG
    din.drain(sym_zig_midi_byte, sym_zig_panic);
#endif
    uint16_t raw[5];
    for(unsigned i = 0; i < 5; ++i)
        raw[i] = board.adc.Get(i);
    seed_meter.pitch_code = raw[4];
    knobs.update(raw, gate.Read());

#ifdef SYM_DRAGON
    SymbiosisPedalControls c = SYMBIOSIS_PEDAL_DEFAULTS;
    c.gain = uint8_t(knobs.controls[0] * 100.0f + 0.5f);
    c.bass = int16_t(knobs.controls[1] * 300.0f - 150.0f);
    c.treble = int16_t(knobs.controls[2] * 300.0f - 150.0f);
    c.wet = uint8_t(knobs.controls[3] * 100.0f + 0.5f);
    float stereo[2 * panel::block];
    bool ok = frames <= panel::block;
    if(ok) {
        for(size_t i = 0; i < frames; ++i) {
            stereo[2 * i] = in[0][i];
            stereo[2 * i + 1] = in[1][i];
        }
        ok = symbiosis_pedal_process(stereo, frames, &c) == 0;
    }
    for(size_t i = 0; i < frames; ++i) {
        out[0][i] = ok ? stereo[2 * i] : 0.0f;
        out[1][i] = ok ? stereo[2 * i + 1] : 0.0f;
    }
#else
    for(size_t i = 0; i < frames; ++i) {
        float left, right;
#ifdef SYM_ZIG
        sym_zig_sample(knobs.controls, knobs.hz, knobs.gate,
                       in[0][i], in[1][i], &left, &right);
#else
        sym_process(&device, knobs.controls, knobs.hz, knobs.gate,
                    in[0][i], in[1][i], &left, &right);
#endif
        out[0][i] = panel::output(left);
        out[1][i] = panel::output(right);
    }
#endif
    const uint32_t elapsed = daisy::System::GetTick() - started;
    if(elapsed > seed_meter.slowest_ticks)
        seed_meter.slowest_ticks = elapsed;
    if(elapsed >= seed_meter.block_ticks) {
        if(seed_meter.late_blocks == 0)
            board.SetLed(true);
        ++seed_meter.late_blocks;
    }
}

int main() {
    using namespace daisy;
    board.Init(true); // Boost clocks, automatic codec detection, 24-bit SAI.
    board.SetAudioBlockSize(panel::block);
    gate.Init(seed::D0, GPIO::Mode::INPUT, GPIO::Pull::PULLDOWN);
    const Pin pins[] = {seed::A1, seed::A2, seed::A3, seed::A4, seed::A0};
    AdcChannelConfig channels[5];
    for(unsigned i = 0; i < 5; ++i)
        channels[i].InitSingle(pins[i]);
    board.adc.Init(channels, 5, AdcHandle::OVS_16);
    board.adc.Start();
    board.DelayMs(10);

#ifdef SYM_DRAGON
    symbiosis_pedal_reset();
#elif defined(SYM_ZIG)
    sym_zig_init(panel::sample_rate);
    UartHandler::Config config;
    config.periph = UartHandler::Config::Peripheral::USART_1;
    config.pin_config.rx = seed::D14; // PB7, AF7. Leave TX unassigned.
    config.mode = UartHandler::Config::Mode::RX;
    config.baudrate = 31250; // 8-N-1 is libDaisy's default.
    const bool ready = uart.Init(config) == UartHandler::Result::OK;
    // Keep RX at the idle level even with no MIDI interface installed.
    if(ready) LL_GPIO_SetPinPull(GPIOB, LL_GPIO_PIN_7, LL_GPIO_PULL_UP);
    if(!ready || !listen()) board.SetLed(true);
#else
    sym_init(&device, panel::sample_rate);
#endif
    seed_meter.block_ticks = System::GetTickFreq() / (panel::sample_rate / panel::block);
    if(board.AudioSampleRate() != panel::sample_rate
       || board.AudioBlockSize() != panel::block
       || board.audio_handle.Start(audio) != AudioHandle::Result::OK)
        board.SetLed(true);
    for(;;) {
        __WFI();
#ifdef SYM_ZIG
        // libDaisy clears IsListening on an error. Restart outside the audio IRQ.
        if(ready && !uart.IsListening()) {
            din.fault();
            uart.DmaListenStop();
            if(!listen()) {
                board.SetLed(true);
                board.DelayMs(20);
            }
        }
#endif
    }
}
