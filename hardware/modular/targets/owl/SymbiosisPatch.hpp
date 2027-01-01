#pragma once

#include "Patch.h"
#include "sym_device.h"

class SymbiosisPatch final : public Patch {
    SymDevice device;
#if SYM_KIND_VOICE && defined(USE_MIDI_CALLBACK)
    // Note and channel stay together. A release for an older note is harmless.
    int active = -1;
public:
    void processMidi(MidiMessage message) override {
        const int channel = message.getChannel();
        const int key = (channel << 8) | message.getNote();
        if (message.isNoteOn()) {
            active = key;
        } else if (message.isNoteOff() && active == key) {
            active = -1;
        } else if (message.isControlChange() && active >= 0 && channel == active >> 8) {
            const int cc = message.getControllerNumber();
            if (cc == 120 || cc == 123)
                active = -1;
        }
    }
#endif

public:
    SymbiosisPatch() {
        static_assert(SYM_CONTROL_COUNT == 4, "OWL uses the four panel controls A-D");
        for (int i = 0; i < SYM_CONTROL_COUNT; ++i)
            registerParameter(static_cast<PatchParameterId>(PARAMETER_A + i), sym_control_names[i]);
        sym_init(&device, getSampleRate());
    }

    void processAudio(AudioBuffer& audio) override {
        const int channels = audio.getChannels();
        if (channels < 1) return;
        float controls[SYM_CONTROL_COUNT];
        for (int i = 0; i < SYM_CONTROL_COUNT; ++i) {
            const float raw = getParameterValue(static_cast<PatchParameterId>(PARAMETER_A + i));
            controls[i] = raw < 0.f ? 0.f : (raw > 1.f ? 1.f : raw);
        }
        float hz = 220.f;
        bool gate = true;
#if SYM_KIND_VOICE
        gate = isButtonPressed(PUSHBUTTON);
#ifdef USE_MIDI_CALLBACK
        const int key = active;
        if (key >= 0) {
            gate = true;
            hz = 440.f * exp2f(((key & 127) - 69) / 12.f);
        }
#endif
#endif
        FloatArray left = audio.getSamples(LEFT_CHANNEL);
        FloatArray right = channels > 1 ? audio.getSamples(RIGHT_CHANNEL) : left;
        const int frames = audio.getSize();
        for (int i = 0; i < frames; ++i) {
            float l, r;
            sym_process(&device, controls, hz, gate, left[i], right[i], &l, &r);
            if (channels > 1) {
                left[i] = l;
                right[i] = r;
            } else {
                left[i] = (l + r) * 0.5f;
            }
        }
    }
};
