// Writes elder.txt with the drum bus of Box Elder: the lines of its engine from
// the age to the first reverb, just as they are. Around them stand the
// variables that they use. The filter in the middle is its 24 dB low-pass, on
// the filter of JUCE after Vadim Zavalishin, and the reverb is written after
// Freeverb, by Jezar at Dreampoint, which is in the public domain:
//   sed -n '/^        if (useAge)/,/^        if (!masterDelayBufferL/p' Box_Elder/Source/Engine/Drum/DrumEngine.cpp | sed '$d' > bus.inc
//   clang++ -std=c++17 -O2 -ffp-contract=off -I. tests/elder.cpp -o elder && ./elder > elder.txt
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <vector>
namespace juce {
template <class T> struct MathConstants { static constexpr T pi = T(3.141592653589793238), twoPi = T(6.283185307179586477); };
template <class T> T jlimit(T a, T b, T x) { return x < a ? a : (b < x ? b : x); }
struct Reverb {
    struct Line { std::vector<float> b; size_t i = 0; float last = 0; };
    Line combs[2][8], passes[2][4];
    float size, damping;
    Reverb(double rate, float s, float d) : size(s), damping(d) {
        static const int c[] = { 1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617 }, a[] = { 556, 441, 341, 225 };
        for (int s = 0; s < 2; s++) {
            for (int i = 0; i < 8; i++) combs[s][i].b.assign((int)rate * (c[i] + 23 * s) / 44100, 0.0f);
            for (int i = 0; i < 4; i++) passes[s][i].b.assign((int)rate * (a[i] + 23 * s) / 44100, 0.0f);
        }
    }
    void processStereo(float* l, float* r, int) {
        const float in = (*l + *r) * 0.015f, damp = damping * 0.4f, feedback = size * 0.28f + 0.7f;
        float out[2];
        for (int s = 0; s < 2; s++) {
            float y = 0;
            for (auto& c : combs[s]) { const float old = c.b[c.i]; c.last = old * (1.0f - damp) + c.last * damp; c.b[c.i] = in + c.last * feedback; c.i = (c.i + 1) % c.b.size(); y += old; }
            for (auto& c : passes[s]) { const float old = c.b[c.i]; c.b[c.i] = y + old * 0.5f; c.i = (c.i + 1) % c.b.size(); y = old - y; }
            out[s] = y * 3.0f;
        }
        *l = out[0], *r = out[1];
    }
};
}
struct SingleFilter {
    float g, r, h, s1[2] = {}, s2[2] = {};
    SingleFilter(double rate, float hz, float res) {
        g = std::tan(juce::MathConstants<float>::pi * hz / (float)rate), r = 1 / juce::jlimit(0.5f, 20.f, 0.5f + res * 19.5f), h = 1 / (1 + r * g + g * g);
    }
    float stage(int i, float x) {
        const float hp = h * (x - s1[i] * (g + r) - s2[i]), bp = hp * g + s1[i];
        s1[i] = hp * g + bp;
        const float lp = bp * g + s2[i];
        s2[i] = bp * g + lp;
        return lp;
    }
    float processSample(float x, float, float) { return juce::jlimit(-1.5f, 1.5f, stage(1, std::tanh(stage(0, x)))); }
};
// The settings of case k, from 0 to 1.
static float part(int k, int i) {
    const double x = (k * 17 + i * 7 + 1) * 0.6180339887498949;
    return (float)(x - std::floor(x));
}
int main() {
    for (int k = 0; k < 24; k++) {
        const double sampleRate = k % 3 == 2 ? 44100 : 48000;
        const float age = k % 2 ? part(k, 1) : 0;
        const bool useAge = age > 0.f;
        const int srDiv = 1 + (int)(age * 15.f);
        const float quant = (float)(1 << juce::jlimit(4, 16, (int)(16.f - age * 12.f))), invQuant = 1.f / quant;
        const float fb = k % 4 ? 0.95f * part(k, 2) : 0, crossmod = k % 3 ? part(k, 3) : 0, spectralShift = k % 5 ? part(k, 4) : 0;
        const bool useFeedback = fb > 0.f;
        const float spectralInc = juce::MathConstants<float>::twoPi * (18.f + spectralShift * spectralShift * 1600.f) / (float)sampleRate;
        const bool useMasterFilter = true;
        SingleFilter masterFilterL(sampleRate, 300 + 12000 * part(k, 5), part(k, 6)), masterFilterR = masterFilterL;
        std::vector<float> delayBufferL((size_t)std::ceil(sampleRate * 1.6)), delayBufferR = delayBufferL;
        const int delaySamples = (int)std::round((0.01f + 0.3f * part(k, 7)) * (float)sampleRate);
        const float delayFeedback = 0.95f * part(k, 8), delayMix = part(k, 9), delaySendL = 0, delaySendR = 0, reverbSendL = 0, reverbSendR = 0;
        juce::Reverb reverb(sampleRate, part(k, 10), part(k, 11));
        const float reverbMix = part(k, 12);
        int ageCounter = 0, delayWritePos = 0;
        float ageSampleL = 0, ageSampleR = 0, feedbackL = 0, feedbackR = 0, spectralPhase = 0;
        printf("%d", k);
        for (int i = 0, n = 0; n < 16; i++) {
            const double t = i, fade = std::exp(-(i % 6000) / 700.0);
            float fL = (float)((std::sin(t * 0.031) * 0.5 + std::sin(t * 0.47) * 0.2) * fade);
            float fR = (float)((std::sin(t * 0.043) * 0.5 + std::sin(t * 0.47) * 0.2) * fade);
#include "bus.inc"
            if (i == 1000 + n * 1639) { printf(" %.9g %.9g", fL, fR); n++; }
        }
        printf("\n");
    }
}
