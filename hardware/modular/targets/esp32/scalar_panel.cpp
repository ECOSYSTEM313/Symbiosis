// Audition the Scalar firmware's six macro mappings with the same note,
// knob sweep, and block timing as the external host_render utility.
#include "scalar/AudioUtils.h"
#include "scalar/ControlUtils.h"
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdlib>

int main(int argc, char **argv)
{
    if (argc != 7) return 2;
    float args[6];
    for (int i = 0; i < 6; ++i) {
        char *end;
        args[i] = std::strtof(argv[1+i], &end);
        if (*end || end == argv[1+i] || !std::isfinite(args[i])) return 2;
        if (i >= 2 && (args[i] < 0 || args[i] > 1)) return 2;
    }
    const auto [hz, seconds, timbre, morph, toTimbre, toMorph] = args;
    if (hz < 1 || hz > 20000 || seconds < 0.01f || seconds > 60) return 2;
    const int held = int(seconds * 48000), end = held + 12000;
    for (int e = 0; e < int(scalar::Engine::NumEngines); ++e) {
        scalar::ScalarVoice voice;
        scalar::VoiceParams panel;
        panel.engine = scalar::Engine(e);
        panel.filterA.mode = FilterMode::LP24;
        panel.filterA.cutoff = 9000.f;
        panel.filterA.resonance = 0.25f;
        scalar::applyMacros(panel, timbre, morph);
        voice.prepare(48000);
        voice.setParams(panel);
        voice.noteOn(69, 0.8f, hz);

        // Stereo PCM goes to the parent process, which writes a WAV per voice.
        for (int i = 0; i < end;) {
            if (i == held) voice.noteOff();
            const float t = std::min(1.f, float(i) / held);
            scalar::applyMacros(panel, timbre + t * (toTimbre - timbre), morph + t * (toMorph - morph));
            voice.setParams(panel);
            const int count = std::min(64, (i < held ? held : end) - i);
            int16_t pcm[128];
            for (int j = 0; j < count; ++j) {
                const auto [l, r] = voice.processSample();
                if (!scalar::finiteAudio(l) || !scalar::finiteAudio(r)) return 1;
                pcm[2*j] = scalar::toPcm(l);
                pcm[2*j+1] = scalar::toPcm(r);
            }
            if (std::fwrite(pcm, sizeof(int16_t)*2, count, stdout) != size_t(count)) return 1;
            i += count;
        }
    }
    return std::fflush(stdout) == 0 ? 0 : 1;
}
