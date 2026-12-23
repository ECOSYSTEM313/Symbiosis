// Writes tests/nest.txt, which src/drums/butterfly_nest.zig is compared with. The
// engine is the original, from github.com/deastrobooking/BUTTERFLY_NEST,
// unchanged, with its output filter off. JuceHeader.h has to offer jlimit, jmax,
// MathConstants, Random and the filters of juce::dsp:
//
//   c++ -std=c++20 -O1 -ffp-contract=off -I SHIM -I BUTTERFLY_NEST/Source \
//     tests/nest.cpp $(find BUTTERFLY_NEST/Source/{DSP,Engine} -name '*.cpp') \
//     BUTTERFLY_NEST/Source/SingleVoiceEngine.cpp -o nest && ./nest > tests/nest.txt
//
// Each line: rate, settings, a bar, and every 397th frame, on both sides if they
// differ. An argument asks for that many lines per drum instead of three.
#include "SingleVoiceEngine.h"
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <memory>

// The engine calls these. C libraries differ in the last bit, which adds up over
// a long sound, so here they round what the 64-bit functions return.
#define ROUNDED(name) extern "C" float name##f (float x) { return static_cast<float> (name (static_cast<double> (x))); }
ROUNDED (exp) ROUNDED (exp2) ROUNDED (sin) ROUNDED (cos) ROUNDED (tan) ROUNDED (tanh) ROUNDED (asin) ROUNDED (log10)
extern "C" float powf (float x, float y) { return static_cast<float> (pow (static_cast<double> (x), static_cast<double> (y))); }
#ifdef __APPLE__
extern "C" float __exp10f (float x) { return static_cast<float> (__exp10 (static_cast<double> (x))); }
// what the compiler makes of a sine and a cosine of the same number
extern "C" __float2 __sincosf_stret (float x) { const auto both = __sincos_stret (static_cast<double> (x)); return { static_cast<float> (both.__sinval), static_cast<float> (both.__cosval) }; }
#endif

struct Draw
{
    unsigned state;
    bool plain;
    unsigned next() { state ^= state << 13; state ^= state >> 17; state ^= state << 5; return state; }
    float f (float low, float high, float usual)
    {
        const auto k = static_cast<float> (next() % 1025) / 1024.0f;
        const float v = plain ? usual : low + (high - low) * k;
        std::printf (" %.9g", static_cast<double> (v));
        return v;
    }
    template <typename T>
    T i (int count, T usual)
    {
        const auto k = static_cast<int> (next() % static_cast<unsigned> (count));
        const auto v = plain ? static_cast<int> (usual) : k;
        std::printf (" %d", v);
        return static_cast<T> (v);
    }
};

int main (int argc, char** argv)
{
    const int lines = argc > 1 ? std::atoi (argv[1]) : 3;
    for (int model = 0; model < static_cast<int> (Drum::DrumVoiceModel::Count); ++model)
        for (int turn = 0; turn < lines; ++turn)
        {
            auto e = std::make_unique<SingleVoiceEngine>();
            const auto rate = turn % 2 == 0 ? 48000 : 44100;
            std::printf ("%d %d", rate, model);
            e->prepare (rate, 512);
            Draw d { static_cast<unsigned> (model * 7919 + turn * 104729 + 1), turn == 0 };
            SingleVoiceEngine::Parameters p;
            p.model = static_cast<Drum::DrumVoiceModel> (model);
            p.resonator = d.i (4, p.resonator);
            p.material = d.i (7, p.material);
            p.exciter = d.i (5, p.exciter);
            // high notes are rare on a drum
            p.baseFreq = d.f (20.0f, turn % 3 == 1 ? 300.0f : 2600.0f, p.baseFreq);
            p.pitchEnv = d.f (0.0f, 48.0f, p.pitchEnv);
            p.pitchDecay = d.f (0.005f, 1.2f, p.pitchDecay);
            p.decay = d.f (0.05f, 8.0f, p.decay);
            p.body = d.f (0.0f, 1.0f, p.body);
            p.noise = d.f (0.0f, 1.0f, p.noise);
            p.hardness = d.f (0.0f, 1.0f, p.hardness);
            p.tone = d.f (0.0f, 1.0f, p.tone);
            p.drive = d.f (0.0f, 1.0f, p.drive);
            p.chaos = d.f (0.0f, 1.0f, p.chaos);
            p.filterResonance = d.f (0.0f, 1.0f, p.filterResonance);
            p.filterEnv = d.f (-1.0f, 1.0f, p.filterEnv);
            e->setParameters (p);
            std::printf (" |");
            for (int frame = 0; frame < 20000; ++frame)
            {
                if (frame == 0) e->trigger (1.0f);
                if (frame == 3000) e->trigger (0.5f);
                if (frame == 3100) e->trigger (0.75f);
                if (frame == 14000) e->trigger (0.25f);
                const auto x = e->processSample();
                if (frame % 397 != 5) continue;
                std::printf (" %.7g", static_cast<double> (x.left));
                if (model == 0) std::printf (" %.7g", static_cast<double> (x.right));
            }
            std::printf ("\n");
        }
}
