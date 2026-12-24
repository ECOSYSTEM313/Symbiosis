// Writes caves.txt with the original engine of Crystal Caves. The files below
// stand in for the parts of JUCE that it uses, and for its Custom IR model,
// which is not part of the port. The reverb is written after Freeverb, by
// Jezar at Dreampoint, which is in the public domain and which the one in JUCE
// is based on. In a new directory:
//   cp Crystal-Caves/Source/Engine/*.{h,cpp} .
//   part() { sed -n "/^\/\/ BEGIN $1/,/^\/\/ END/s/^\/\/ | \{0,1\}//p" tests/caves.cpp > $1; }
//   part JuceHeader.h; part ConvolutionModel.h; rm ConvolutionModel.cpp
//   clang++ -std=c++17 -O2 -ffp-contract=off -I. tests/caves.cpp *.cpp -o caves && ./caves > caves.txt
// BEGIN JuceHeader.h
// | #pragma once
// | #include <algorithm>
// | #include <array>
// | #include <cmath>
// | #include <memory>
// | #include <vector>
// | namespace juce {
// | template <class T> struct MathConstants { static constexpr T pi = T(3.141592653589793238), twoPi = T(6.283185307179586477), halfPi = T(1.570796326794896619); };
// | template <class T> T jlimit(T a, T b, T x) { return x < a ? a : (b < x ? b : x); }
// | template <class T> T jmin(T a, T b) { return b < a ? b : a; }
// | template <class T> T jmax(T a, T b) { return a < b ? b : a; }
// | template <class T> T jmap(T x, T c, T d) { return c + x * (d - c); }
// | template <class T> T jmap(T x, T a, T b, T c, T d) { return c + (d - c) * (x - a) / (b - a); }
// | struct Decibels { static float decibelsToGain(float db) { return db > -100 ? std::pow(10.0f, db * 0.05f) : 0; } };
// | struct FloatVectorOperations { static void copy(float* to, const float* from, int n) { std::copy(from, from + n, to); } };
// | template <class T> struct AudioBuffer {
// |     std::vector<std::vector<T>> own; std::vector<T*> at; int n = 0;
// |     AudioBuffer() {}
// |     AudioBuffer(T* const* x, int c, int from, int count) : n(count) { for (int i = 0; i < c; i++) at.push_back(x[i] + from); }
// |     void setSize(int c, int count, bool, bool, bool) { n = count; own.assign(c, std::vector<T>(count)); at.clear(); for (auto& x : own) at.push_back(x.data()); }
// |     void clear() { for (auto x : at) std::fill(x, x + n, T()); }
// |     int getNumSamples() const { return n; }
// |     int getNumChannels() const { return (int)at.size(); }
// |     T* getWritePointer(int i) { return at[i]; }
// |     const T* getReadPointer(int i) const { return at[i]; }
// |     T* const* getArrayOfWritePointers() { return at.data(); }
// | };
// | struct ValueSmoothingTypes { struct Linear {}; };
// | template <class T, class K> struct SmoothedValue {
// |     T now = 0, to = 0, step = 0; int left = 0, steps = 0;
// |     void reset(double rate, double seconds) { steps = (int)std::floor(rate * seconds); setCurrentAndTargetValue(to); }
// |     void setCurrentAndTargetValue(T x) { now = to = x; left = 0; }
// |     void setTargetValue(T x) { if (x == to) return; if (steps <= 0) return setCurrentAndTargetValue(x); to = x; left = steps; step = (to - now) / (T)left; }
// |     T getNextValue() { if (left <= 0) return to; left--; now = left > 0 ? now + step : to; return now; }
// | };
// | namespace dsp { namespace IIR {
// | // Second-order filters, as in the Audio EQ Cookbook.
// | template <class T> struct ArrayCoefficients {
// |     using A = std::array<T, 5>;
// |     static A make(T b0, T b1, T b2, T a0, T a1, T a2) { return { b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0 }; }
// |     static A makeHighPass(double rate, T hz) { T n = std::tan(MathConstants<T>::pi * hz / (T)rate), q = std::sqrt((T)2), c = 1 / (1 + q * n + n * n); return make(c, c * -2, c, 1, c * 2 * (n * n - 1), c * (1 - q * n + n * n)); }
// |     static A makeLowPass(double rate, T hz) { T n = 1 / std::tan(MathConstants<T>::pi * hz / (T)rate), q = std::sqrt((T)2), c = 1 / (1 + q * n + n * n); return make(c, c * 2, c, 1, c * 2 * (1 - n * n), c * (1 - q * n + n * n)); }
// |     static A makePeakFilter(double rate, T hz, T q, T gain) { T a = std::sqrt(gain), w = 2 * MathConstants<T>::pi * hz / (T)rate, s = std::sin(w) / (q * 2), c = -2 * std::cos(w); return make(1 + s * a, c, 1 - s * a, 1 + s / a, c, 1 - s / a); }
// | };
// | template <class T> struct Filter {
// |     std::shared_ptr<std::array<T, 5>> coefficients = std::make_shared<std::array<T, 5>>(); double a = 0, b = 0;
// |     void reset() { a = b = 0; }
// |     T processSample(T x) { const auto& c = *coefficients; const double y = c[0] * (double)x + a; a = c[1] * (double)x - c[3] * y + b; b = c[2] * (double)x - c[4] * y; return (T)y; }
// | };
// | } }
// | struct Reverb {
// |     struct Parameters { float roomSize = 0.5f, damping = 0.5f, wetLevel = 0.33f, dryLevel = 0.4f, width = 1, freezeMode = 0; };
// |     struct Line { std::vector<float> b; size_t i = 0; float last = 0; };
// |     Parameters p;
// |     Line combs[2][8], passes[2][4];
// |     void setParameters(const Parameters& x) { p = x; }
// |     void setSampleRate(double rate) {
// |         static const int c[] = { 1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617 }, a[] = { 556, 441, 341, 225 };
// |         for (int s = 0; s < 2; s++) {
// |             for (int i = 0; i < 8; i++) combs[s][i].b.assign((int)rate * (c[i] + 23 * s) / 44100, 0.0f);
// |             for (int i = 0; i < 4; i++) passes[s][i].b.assign((int)rate * (a[i] + 23 * s) / 44100, 0.0f);
// |         }
// |     }
// |     void reset() { for (int s = 0; s < 2; s++) { for (auto& c : combs[s]) { std::fill(c.b.begin(), c.b.end(), 0.0f); c.last = 0; } for (auto& c : passes[s]) std::fill(c.b.begin(), c.b.end(), 0.0f); } }
// |     void processStereo(float* l, float* r, int n) {
// |         const bool frozen = p.freezeMode >= 0.5f;
// |         const float damp = frozen ? 0 : p.damping * 0.4f, feedback = frozen ? 1 : p.roomSize * 0.28f + 0.7f;
// |         const float wet = p.wetLevel * 3.0f, a = 0.5f * wet * (1.0f + p.width), b = 0.5f * wet * (1.0f - p.width);
// |         for (; n > 0; n--, l++, r++) {
// |             const float in = frozen ? 0 : (*l + *r) * 0.015f;
// |             float out[2];
// |             for (int s = 0; s < 2; s++) {
// |                 float y = 0;
// |                 for (auto& c : combs[s]) { const float old = c.b[c.i]; c.last = old * (1.0f - damp) + c.last * damp; c.b[c.i] = in + c.last * feedback; c.i = (c.i + 1) % c.b.size(); y += old; }
// |                 for (auto& c : passes[s]) { const float old = c.b[c.i]; c.b[c.i] = y + old * 0.5f; c.i = (c.i + 1) % c.b.size(); y = old - y; }
// |                 out[s] = y;
// |             }
// |             *l = out[0] * a + out[1] * b;
// |             *r = out[1] * a + out[0] * b;
// |         }
// |     }
// | };
// | }
// END
// BEGIN ConvolutionModel.h
// | #pragma once
// | #include "ReverbModel.h"
// | struct ConvolutionModel final : ReverbModel {
// |     const char* kind() const noexcept override { return "convolution"; }
// |     void prepare(double, int) override {}
// |     void reset() override {}
// |     void setParameters(const LateParameters&) override {}
// |     void process(float*, float*, int) override {}
// |     void useProceduralImpulseResponse() {}
// |     void loadStaticImpulseResponse(juce::AudioBuffer<float>&&, double) {}
// | };
// END
#include "CrystalReverb.h"
#include <cstdio>
#include <cstring>

// The settings of case k, from 0 to 1.
static float part(int k, int i) {
    const double x = (k * 17 + i * 7 + 1) * 0.6180339887498949;
    return (float)(x - std::floor(x));
}
static float input(int i, int side) {
    const double t = i;
    return (float)((std::sin(t * (side ? 0.043 : 0.031)) * 0.5 + std::sin(t * 0.47) * 0.2) * std::exp(-(i % 6000) / 700.0));
}
int main(int count, char** args) {
    // With an argument: how long the first echo takes without a pre-delay.
    if (count > 1) {
        for (float ms : { 12.0f, 11.9f, 1.0f, 0.0f }) {
            CrystalReverbEngine e;
            e.prepare(48000, 64);
            CrystalReverbEngine::Parameters p;
            p.model = 1, p.preDelayMs = ms, p.mix = 1;
            int first = -1;
            // The levels settle before the click comes.
            for (int b = -100; b < 1500 && first < 0; b++) {
                juce::AudioBuffer<float> x;
                x.setSize(2, 64, false, false, false);
                if (b == 0) x.getWritePointer(0)[0] = x.getWritePointer(1)[0] = 1;
                e.process(x, p);
                for (int i = 0; b >= 0 && i < 64 && first < 0; i++)
                    if (std::abs(x.getReadPointer(0)[i]) > 0.003f) first = b * 64 + i;
            }
            printf("pre-delay %.1f ms, plate: heard after %.1f ms\n", ms, first / 48.0);
        }
        return 0;
    }
    for (int k = 0; k < 56; k++) {
        CrystalReverbEngine e;
        e.prepare(k % 3 == 2 ? 44100 : 48000, 64);
        CrystalReverbEngine::Parameters p;
        const auto model = [](int m) { return m % 14 < 8 ? m % 14 : m % 14 + 1; };
        p.model = model(k);
        p.mix = 0.3f + 0.7f * part(k, 1);
        p.preDelayMs = 40 + 100 * part(k, 2);
        p.size = part(k, 3), p.decay = part(k, 4), p.distance = part(k, 5), p.diffusion = part(k, 6);
        p.earlyLate = part(k, 7), p.damping = part(k, 8);
        p.lowCutHz = 20 + 300 * part(k, 9), p.highCutHz = 3000 + 15000 * part(k, 10);
        p.eqFreqHz = 200 + 5000 * part(k, 11), p.eqGainDb = k % 2 ? 30 * part(k, 12) - 15 : 0, p.eqQ = 0.3f + 4 * part(k, 13);
        p.width = 1.5f * part(k, 14), p.modRateHz = 0.05f + 1.9f * part(k, 15), p.modDepth = part(k, 16), p.ducking = part(k, 17);
        p.outputDb = 6 * part(k, 18) - 6;
        p.gateMode = k / 14 % 2 ? k % 3 : 0, p.gateTimeMs = 30 + 200 * part(k, 19);
        p.shimmer = k / 14 == 2 ? part(k, 20) : 0;
        p.colorMode = k / 14 >= 1 ? k % 5 : 0, p.drive = part(k, 21);
        p.converterMode = k / 14 == 3 ? 1 + k % 3 : 0, p.noise = k / 14 == 3 ? part(k, 22) : 0;
        printf("%d", k);
        int i = 0, n = 0;
        // Half way, another model takes over, or the tail is held.
        for (int b = 0; b < 480; b++) {
            if (b == 300) { if (k % 4 == 1) p.freeze = true; else if (k % 4 == 3) p.model = model(k + 5); }
            juce::AudioBuffer<float> x;
            x.setSize(2, 64, false, false, false);
            for (int f = 0; f < 64; f++) for (int s = 0; s < 2; s++) x.getWritePointer(s)[f] = input(i + f, s);
            e.process(x, p);
            for (int f = 0; f < 64; f++, i++)
                if (i == 5000 + n * 1639) { printf(" %.8g %.8g", x.getReadPointer(0)[f], x.getReadPointer(1)[f]); n++; }
        }
        printf("\n");
    }
}
