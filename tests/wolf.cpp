// Writes wolf.txt (without an argument) and wolf-space.txt (with one) with the
// original engine of the Wolf 16 sampler: its voice, and its echo and reverb.
// JuceHeader.h, below, stands in for the parts of JUCE that it uses:
//   sed -n '/^\/\/ BEGIN/,/^\/\/ END/s/^\/\/ | \{0,1\}//p' tests/wolf.cpp > JuceHeader.h
//   clang++ -std=c++17 -O2 -ffp-contract=off -I. -IWolf-16-Sampler/Source tests/wolf.cpp Wolf-16-Sampler/Source/Wolf16Engine.cpp -o wolf
// Two arguments write wolf-brr.txt, with the decoder of its sample format.
//   ./wolf > wolf.txt; ./wolf space > wolf-space.txt; ./wolf brr 1 > wolf-brr.txt
// BEGIN
// | #pragma once
// | #include <algorithm>
// | #include <array>
// | #include <cmath>
// | #include <cstdint>
// | #include <string>
// | #include <vector>
// | namespace juce {
// | template <class T> struct MathConstants { static constexpr T pi = T(3.141592653589793238), twoPi = T(6.283185307179586477); };
// | template <class T> T jlimit(T a, T b, T x) { return x < a ? a : (b < x ? b : x); }
// | template <class T> T jmin(T a, T b) { return b < a ? b : a; }
// | template <class T> T jmin(T a, T b, T c) { return jmin(a, jmin(b, c)); }
// | template <class T> T jmax(T a, T b) { return a < b ? b : a; }
// | template <class T> T jmax(T a, T b, T c) { return jmax(a, jmax(b, c)); }
// | struct String : std::string { String() {} String(const char* s) : std::string(s) {} bool isNotEmpty() const { return !empty(); } };
// | // The generator of JUCE, by its published rule.
// | struct Random {
// |     int64_t seed; Random(int64_t s) : seed(s) {}
// |     int nextInt() { seed = (int64_t)((((uint64_t)seed) * 0x5deece66dULL + 11) & 0xffffffffffffULL); return (int)(seed >> 16); }
// |     float nextFloat() { float x = (float)(uint32_t)nextInt() / 4294967296.0f; return x < 1 ? x : 1 - 1.1920929e-7f; }
// | };
// | template <class T> struct AudioBuffer {
// |     std::vector<std::vector<T>> x; AudioBuffer(int c, int n) : x(c, std::vector<T>(n)) {}
// |     int getNumSamples() const { return (int)x[0].size(); }
// |     int getNumChannels() const { return (int)x.size(); }
// |     T* getWritePointer(int i) { return x[i].data(); }
// |     const T* getReadPointer(int i) const { return x[i].data(); }
// | };
// | }
// END
#include "Wolf16Engine.h"
#include <cstdio>

// The settings of case k, from 0 to 1.
static float part(int k, int i) {
    const double x = (k * 17 + i * 7 + 1) * 0.6180339887498949;
    return (float)(x - std::floor(x));
}
static void space() {
    for (int k = 0; k < 16; k++) {
        static ApuRam ram;
        ram.reset();
        SnesEchoUnit echo;
        SixteenBitReverbUnit reverb;
        echo.prepare(&ram);
        reverb.prepare(k % 3 == 2 ? 44100 : 48000);
        printf("%d", k);
        for (int i = 0, n = 0; n < 16; i++) {
            const double t = i, fade = std::exp(-(i % 6000) / 700.0);
            Wolf16StereoSample x;
            x.left = (float)((std::sin(t * 0.031) * 0.5 + std::sin(t * 0.47) * 0.2) * fade);
            x.right = (float)((std::sin(t * 0.043) * 0.5 + std::sin(t * 0.47) * 0.2) * fade);
            x = echo.process(x, part(k, 1), 1.5f * part(k, 2) - 0.75f, part(k, 3));
            x = reverb.process(x, part(k, 4), part(k, 3), part(k, 5));
            if (i == 3000 + n * 1639) { printf(" %.9g %.9g", x.left, x.right); n++; }
        }
        printf("\n");
    }
}
// Blocks of every step size and filter: the bytes, then what they sound like.
static void blocks() {
    static ApuRam ram;
    ram.reset();
    const int bytes = 9 * 128;
    unsigned seed = 16;
    for (int i = 0; i < bytes; i++) {
        seed = seed * 1103515245 + 12345;
        const int block = i / 9;
        ram.write8((uint16_t)(0x1000 + i), (uint8_t)(i % 9 ? seed >> 16 : (block / 4 % 16) << 4 | (block % 4) << 2));
        printf("%d ", ram.read8((uint16_t)(0x1000 + i)));
    }
    printf("\n");
    for (float x : BrrCodec::decodeSample(ram, 0x1000, bytes, bytes / 9 * 16)) printf("%d ", (int)(x * 32768));
    printf("\n");
}
int main(int count, char**) {
    if (count > 2) return blocks(), 0;
    if (count > 1) return space(), 0;
    for (int k = 0; k < 24; k++) {
        const double rate = k % 3 == 2 ? 44100 : 48000;
        static Wolf16Engine e;
        e.prepare(rate);
        Wolf16EngineParameters p;
        p.echoMix = p.reverbMix = 0;
        p.tuneSemitones = std::round(240 * part(k, 1) - 120) / 10;
        p.sampleStart = 0.5f * part(k, 2), p.sampleEnd = 0.5f + 0.5f * part(k, 3), p.reverse = k % 2;
        p.attackMs = k % 4 ? 0 : 60 * part(k, 4), p.decayMs = 50 + 900 * part(k, 5), p.sustain = k % 5 ? 0 : part(k, 6), p.releaseMs = 5 + 200 * part(k, 7);
        p.pitchDrop = part(k, 8), p.filterCutoff = 0.4f + 0.6f * part(k, 9), p.filterResonance = part(k, 10), p.drive = part(k, 11);
        p.fold = k % 3 ? 0 : part(k, 12), p.bitDepth = k % 4 == 1 ? 6 : 16, p.sampleRateCrush = k % 4 == 3 ? part(k, 13) : 0;
        p.pan = 2 * part(k, 14) - 1, p.outputGain = part(k, 15);
        e.setParameters(p);
        printf("%.9g %.9g %.9g %.9g %.9g %.9g %.9g %.9g %.9g %.9g %.9g %.9g %.9g %.9g %.9g %.9g %.9g %.9g |", rate, p.tuneSemitones, p.sampleStart, p.sampleEnd, p.reverse, p.attackMs, p.decayMs, p.sustain, p.releaseMs, p.pitchDrop, p.filterCutoff, p.filterResonance, p.drive, p.fold, p.bitDepth, p.sampleRateCrush, p.pan, p.outputGain);
        for (int i = 0; i < 20000; i++) {
            if (i == 0) e.trigger(1);
            if (i == 3000) e.trigger(0.5f);
            if (i == 9000) e.release();
            if (i == 14000) e.trigger(0.25f);
            const auto x = e.processSample();
            if (i % 397 == 5) printf(" %.9g %.9g", x.left, x.right);
        }
        printf("\n");
    }
}
