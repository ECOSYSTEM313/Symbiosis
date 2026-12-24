// Writes z1-chain.txt with the original effects chain of Z1. JuceHeader.h,
// below, stands in for the parts of JUCE that it uses. The reverb in it is
// written after Freeverb, by Jezar at Dreampoint, which is in the public domain
// and which the one in JUCE is based on:
//   sed -n '/^\/\/ BEGIN/,/^\/\/ END/s/^\/\/ | \{0,1\}//p' tests/z1-chain.cpp > JuceHeader.h
//   clang++ -std=c++17 -O2 -ffp-contract=off -I. -IZ1/Source/Engine tests/z1-chain.cpp -o chain && ./chain > z1-chain.txt
// BEGIN
// | #pragma once
// | #include <algorithm>
// | #include <cmath>
// | #include <vector>
// | namespace juce {
// | template <class T> struct MathConstants { static constexpr T twoPi = T(6.283185307179586477); };
// | template <class T> T jlimit(T a, T b, T x) { return x < a ? a : (b < x ? b : x); }
// | template <class T> T jmin(T a, T b) { return b < a ? b : a; }
// | template <class T> T jmax(T a, T b) { return a < b ? b : a; }
// | template <class T> T jmap(T x, T a, T b, T c, T d) { return c + (d - c) * (x - a) / (b - a); }
// | struct Reverb {
// |     struct Parameters { float roomSize, damping, wetLevel, dryLevel, width, freezeMode; };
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
// |     void reset() {}
// |     void processStereo(float* l, float* r, int) {
// |         const float in = (*l + *r) * 0.015f, damp = p.damping * 0.4f, feedback = p.roomSize * 0.28f + 0.7f;
// |         float out[2];
// |         for (int s = 0; s < 2; s++) {
// |             float y = 0;
// |             for (auto& c : combs[s]) {
// |                 const float old = c.b[c.i];
// |                 c.last = old * (1.0f - damp) + c.last * damp;
// |                 c.b[c.i] = in + c.last * feedback;
// |                 c.i = (c.i + 1) % c.b.size();
// |                 y += old;
// |             }
// |             for (auto& c : passes[s]) {
// |                 const float old = c.b[c.i];
// |                 c.b[c.i] = y + old * 0.5f;
// |                 c.i = (c.i + 1) % c.b.size();
// |                 y = old - y;
// |             }
// |             out[s] = y;
// |         }
// |         const float wet = p.wetLevel * 3.0f, a = 0.5f * wet * (1.0f + p.width), b = 0.5f * wet * (1.0f - p.width);
// |         *l = out[0] * a + out[1] * b;
// |         *r = out[1] * a + out[0] * b;
// |     }
// | };
// | }
// END
#include "FxChain.h"
#include <cstdio>

// The settings of case k, from 0 to 1.
static float part(int k, int i) {
    const double x = (k * 17 + i * 7 + 1) * 0.6180339887498949;
    return (float)(x - std::floor(x));
}
static float input(int i) {
    const double t = i;
    return (float)((std::sin(t * 0.031) * 0.7 + std::sin(t * 0.47) * 0.2) * std::exp(-(i % 1500) / 400.0));
}
int main() {
    for (int k = 0; k < 48; k++) {
        FxChain chain;
        chain.prepare(k % 3 == 2 ? 44100 : 48000);
        chain.setReverbParams(part(k, 1), part(k, 2));
        // One effect alone in most cases, then all of them.
        const auto mix = [&](int i) { return k % 5 == i || k % 5 == 4 ? 0.3f + 0.7f * part(k, 3 + i) : 0.0f; };
        std::array<FxSettings, 4> fx;
        fx[0] = { mix(0), 0.05f + 3.9f * part(k, 7), part(k, 8) };
        fx[1] = { mix(1), 0.88f * part(k, 9), part(k, 10), part(k, 11), k / 5 % 2 == 0 };
        fx[2].mix = mix(2);
        fx[3] = { mix(3), 1 + 11 * part(k, 12), part(k, 13) };
        printf("%d", k);
        int i = 0;
        for (int n = 0; n < 16; n++) {
            StereoFrame y;
            // The time of the echo moves half way.
            for (; i <= 37 + n * 1639; i++) {
                if (i == 14000) fx[1].rate = part(k, 14);
                y = chain.process(input(i), fx, 90 + 60 * part(k, 15), k / 2 % 2);
            }
            printf(" %.8g %.8g", y.left, y.right);
        }
        printf("\n");
    }
}
