#include "daisy_patch_sm.h"
#include "panel.h"

using namespace daisy;
using namespace daisy::patch_sm;
static DaisyPatchSM board;
static Switch button, toggle;
static panel::Program program;

static void process(AudioHandle::InputBuffer in, AudioHandle::OutputBuffer out, size_t frames) {
    board.ProcessAllControls();
    button.Debounce();
    toggle.Debounce();
    float knobs[4], cv[4];
    for(unsigned i = 0; i < 4; ++i) {
        knobs[i] = board.GetAdcValue(CV_1 + i);
        cv[i] = board.GetAdcValue(CV_5 + i);
    }
    program.process(knobs, cv, button.Pressed() || board.gate_in_1.State(),
                    toggle.Pressed(), in, out, frames);
    // DAC 1 is the physical CV jack, DAC 2 drives the panel LED.
    board.WriteCvOut(CV_OUT_BOTH, program.volts);
    board.gate_out_1.Write(program.threshold);
    board.gate_out_2.Write(program.gate);
}

int main() {
    board.Init();
    board.SetAudioBlockSize(panel::block);
    button.Init(DaisyPatchSM::B7);
    toggle.Init(DaisyPatchSM::B8);
    program.init();
    if(board.AudioSampleRate() != panel::sample_rate
       || board.AudioBlockSize() != panel::block
       || board.audio.Start(process) != AudioHandle::Result::OK)
        board.SetLed(true);
    for(;;)
        __WFI();
}
