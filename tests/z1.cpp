// Writes z1.txt with the original code of Z1. JuceHeader.h, below, stands in
// for the few parts of JUCE that its engines use:
//   sed -n '/^\/\/ BEGIN/,/^\/\/ END/s/^\/\/ | \{0,1\}//p' tests/z1.cpp > JuceHeader.h
// The SEM and Formant filters of Z1 leave out a term and grow without end at
// high cutoffs. This puts it in, as the port does:
//   sed -e 's/(driven - damping \* semIc1/(driven - (damping + g) * semIc1/' \
//     -e 's/(input - q \* formantIc1/(input - (q + g) * formantIc1/' -i '' Z1/Source/Engine/SidFilter.h
//   clang++ -std=c++17 -O2 -ffp-contract=off -I. -IZ1/Source/Engine tests/z1.cpp -o z1 && ./z1 > z1.txt
// BEGIN
// | #pragma once
// | #include <algorithm>
// | #include <cmath>
// | #include <string>
// | #include <vector>
// | namespace juce {
// | using StringArray = std::vector<std::string>;
// | template <class T> struct MathConstants { static constexpr T pi = T(3.141592653589793238), twoPi = T(6.283185307179586477), halfPi = T(1.570796326794896619); };
// | template <class T> T jlimit(T a, T b, T x) { return x < a ? a : (b < x ? b : x); }
// | template <class T> T jmin(T a, T b) { return b < a ? b : a; }
// | template <class T> T jmax(T a, T b) { return a < b ? b : a; }
// | template <class T> T jmap(T x, T a, T b) { return a + x * (b - a); }
// | template <class T> T jmap(T x, T a, T b, T c, T d) { return c + (d - c) * (x - a) / (b - a); }
// | template <class T> int roundToInt(T x) { return (int)std::nearbyint((double)x); }
// | template <class... T> void ignoreUnused(T&&...) {}
// | struct ValueSmoothingTypes { struct Linear {}; struct Multiplicative {}; };
// | template <class T, class K = ValueSmoothingTypes::Linear> struct SmoothedValue {
// |     T v = 0;
// |     void reset(double, double) {}
// |     void setCurrentAndTargetValue(T x) { v = x; }
// |     void setTargetValue(T x) { v = x; }
// |     T getNextValue() { return v; }
// | };
// | }
// END
#include "ChipEngine.h"
#include "FmEngine.h"
#include "SidFilter.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>

// The settings of case k, from 0 to 1.
static float part(int k, int i) {
    const double x = (k * 17 + i * 7 + 1) * 0.6180339887498949;
    return (float)(x - std::floor(x));
}
static float input(int i) {
    const double t = i;
    return (float)((std::sin(t * 0.031) * 0.7 + std::sin(t * 0.47) * 0.2) * std::exp(-(i % 1500) / 400.0));
}
template <class F> static void row(const char* name, int k, int count, F tick) {
    printf("%s %d", name, k);
    int i = 0;
    for (int n = 0; n < count; n++) {
        float x = 0;
        for (; i <= 37 + n * 239; i++) x = tick(i);
        printf(" %.8g", x);
    }
    printf("\n");
}
int main(int argc, char** argv) {
    // More rounds of other settings, for a wider check.
    const int rounds = argc > 1 ? atoi(argv[1]) : 1;
    const int count = argc > 1 ? 20 : 12;
    for (int k = 0; k < 144 * rounds; k++) {
        ChipOscillator c;
        c.reset();
        const float clock = k % 3 == 0 ? 22000.0f : 6000.0f + part(k, 7) * 80000.0f;
        const bool plain = k % 2 == 1;
        row("chip", k, count, [&](int) {
            return c.process(110.0f * (1 + k % 7), k % 9, k / 9 % 8, k / 5 % 4, k % 4 == 3 ? part(k, 0) : 1.0f, part(k, 1),
                             plain ? 0 : part(k, 2), plain ? 0 : part(k, 3) * 2 - 1, plain ? 0 : part(k, 4), plain ? 0 : part(k, 5), clock);
        });
    }
    for (int k = 0; k < 72 * rounds; k++) {
        ArcadeFmBlock a;
        a.prepare(48000);
        std::array<ArcadeFmBlock::OperatorSettings, 6> ops;
        for (int i = 0; i < 6; i++) {
            ops[i].coarse = (float)(int)(part(k, 10 + i) * 6);
            ops[i].level = 0.4f + 0.6f * part(k, 20 + i);
            ops[i].egRates = { 99.0f, 90.0f + 9 * part(k, 30 + i), 99.0f, 97.0f };
            ops[i].egLevels = { 99.0f, 99.0f * part(k, 40 + i), 99.0f * part(k, 40 + i), 0.0f };
        }
        const int note = 36 + k * 5 % 60;
        a.noteOn();
        row("arcade", k, count, [&](int i) {
            if (i == 2000) a.noteOff();
            return a.process((float)(440 * std::pow(2.0, (note - 69) / 12.0)), k % 9, k / 9 % 8, 1, part(k, 1) * 8, part(k, 2), part(k, 3), 0, part(k, 4) * 2 - 1, ops, note, 1, 0, 0);
        });
    }
    for (int k = 0; k < 140 * rounds; k++) {
        SidFilter f;
        SidFilter::Params p;
        p.cutoff = 80 * std::exp2(part(k, 1) * 6);
        p.resonance = part(k, 2);
        p.drive = part(k, 3);
        p.mix = k % 5 == 4 ? part(k, 4) : 1.0f;
        p.envAmount = 0.2f;
        p.model = k % 20;
        p.mode = k / 20 % 7;
        f.prepare(48000);
        f.setParams(p);
        // The cutoff moves in the second half.
        row("filter", k, count, [&](int i) { return f.process(input(i), i < 1500 ? 0.0f : (float)(i % 700) / 700.0f); });
    }
}
