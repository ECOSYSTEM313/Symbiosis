// Prints samples of GLIESE_710's own engines for a fixed list of settings.
#include "JuceHeader.h"
#include "Engine/Oscillators/VAOscillator.h"
#include "Engine/Oscillators/FMAlgorithm.h"
#include "Engine/Oscillators/Osc3D.h"
#include "Engine/Oscillators/WavetableOsc.h"
#include "Engine/Oscillators/TerrainOsc.h"
#include "Engine/Oscillators/GranularOsc.h"
#include "Engine/Oscillators/KarplusStrong.h"
#include "Engine/Filter/DualFilter.h"
#include "Engine/Envelopes/ADSREnvelope.h"
#include <cstdio>
static const double sr = 48000;
template <class F> void run(const char* name, int k, F f) {
    printf("%s %d", name, k);
    int next = 37, n = 0;
    for (int i = 0; n < 20; ++i) {
        std::pair<float,float> v = f(i);
        if (i == next) { printf(" %.6g", n % 2 ? v.second : v.first); ++n; next += 239; }
    }
    printf("\n");
}
static std::pair<float,float> two(float x) { return {x, x}; }
int main() {
    for (int k = 0; k < 40; ++k) {
        auto o = std::make_unique<VAOscillator>(); VAOscillator::Params p; int s = k % 8;
        p.model = (VAOscillator::Model)(k / 8); p.shapeMorph = s * 0.7f; p.pulseWidth = 0.3f + 0.05f * s; p.detune = 0.1f * s;
        p.unisonCount = 1 + s; p.spread = 0.1f * s; p.ringMod = s % 3 == 1 ? 0.5f : 0.f; p.wavefold = s % 4 == 2 ? 0.4f : 0.f;
        o->prepare(sr); o->setParams(p); o->setFrequency(110.f * (1 + k % 5));
        run("analog", k, [&](int){ return o->processSample(); });
    }
    for (int k = 0; k < 40; ++k) {
        auto o = std::make_unique<FMAlgorithm>(); o->prepare(sr); o->setAlgorithm(k); o->setAlgorithmMorph((k % 3) * 0.3f);
        for (int i = 0; i < 10; ++i) {
            FMOperator::Params p; p.coarse = (i * k) % 5; p.fine = 0.01f * i; p.level = 0.8f; p.feedback = i == 9 ? 0.3f : 0.f;
            int w = k % 12; p.waveShape = (FMOperator::Wave)(w == 5 ? 0 : w);
            o->getOperator(i).setParams(p);
            ADSREnvelope::Params e; e.attackSec = 0; e.decaySec = 0; e.sustain = 1; e.releaseSec = 0; o->getOperator(i).getEnvelope().setParams(e);
        }
        o->setNoteFrequency(110.f * (1 + k % 5)); o->noteOn();
        run("fm", k, [&](int){ return two(o->processSample()); });
    }
    for (int k = 0; k < 90; ++k) {
        auto o = std::make_unique<Osc3D>(); Osc3D::Params p;
        p.field = (Osc3D::FieldType)(k / 5); p.path = (Osc3D::PathType)(k % 5); p.morphT = (k % 4) * 0.3f; p.warpAmt = 0.25f; p.rotation = 0.1f * (k % 3);
        p.chaos = (k % 6) * 0.2f; p.fieldFreq = 1.f + k % 7; p.zRatio = 1.f + 0.25f * (k % 3); p.foldAmt = (k % 3) * 0.3f; p.drive = 1.f + (k % 4) * 0.5f;
        o->prepare(sr); o->setParams(p); o->setFrequency(110.f * (1 + k % 5));
        run("space", k, [&](int){ return two(o->processSample()); });
    }
    {
        auto o = std::make_unique<WavetableOsc>(); o->prepare(sr);
        for (int k = 0; k < 45; ++k) {
            WavetableOsc::Params p; p.warpMode = (WavetableOsc::WarpMode)((k * 7) % 15); p.warpAmount = 0.2f + 0.1f * (k % 7); p.unison = 1 + k % 4;
            p.detune = 0.1f * (k % 3); p.spread = 0.5f; p.positionSpread = 0.2f * (k % 3); p.phaseOffset = 0.1f * (k % 4);
            o->setParams(p); o->setTablePosition(k % 15, (k % 4) * 0.25f); o->setFrequency(55.f * (1 << (k % 7))); o->reset();
            run("wavetable", k, [&](int){ return o->processSample(); });
        }
    }
    for (int k = 0; k < 24; ++k) {
        auto o = std::make_unique<TerrainOsc>(); TerrainOsc::Params p; o->prepare(sr);
        p.pathMode = (TerrainOsc::PathMode)(k % 6); p.quality = (TerrainOsc::Quality)(k / 8); p.radiusX = 0.35f; p.radiusY = 0.1f + 0.05f * (k % 5);
        p.zoom = 1.f + k % 3; p.rotation = 0.1f * (k % 4); p.ratioX = 1.f + (k % 2); p.ratioY = 1.5f; p.spiral = 0.25f * (k % 5); p.drive = 1.5f;
        p.offset = 0.1f * (k % 3); p.smoothing = 0.3f * (k % 4); p.morph = 0.4f * (k % 3); p.phaseOffset = 0;
        o->setParams(p); o->setFrequency(110.f * (1 + k % 5)); o->reset();
        run("terrain", k, [&](int){ return two(o->processSample()); });
    }
    for (int k = 0; k < 30; ++k) {
        auto o = std::make_unique<GranularOsc>(); GranularOsc::Params p; o->prepare(sr);
        p.triggerMode = (GranularOsc::TriggerMode)(k % 3); p.window = (GranularOsc::Window)(k % 7); p.position = 0.1f * (k % 10) * (k < 20 ? 0.3f : 1.f); p.sizeMs = 20.f + 15.f * (k % 5);
        p.density = 40.f + 30.f * (k % 6); p.pitchCloudSemis = k % 4 == 1 ? 7.f : 0.f; p.spray = 0.1f * (k % 8); p.jitter = 0.1f * (k % 3); p.panSpread = 0.7f;
        p.reverseProb = 0.25f * (k % 4); p.scanSpeed = 0.2f * (k % 3) - 0.2f; p.freeze = k % 5 == 4 ? 1.f : 0.f; p.bodyType = (GranularOsc::BodyType)(k % 9); p.bodyMix = 0.5f;
        o->setFrequency(110.f * (1 + k % 5)); o->setParams(p); o->reset(); o->noteOn(60, 1.f);
        run("granular", k, [&](int){ return o->processSample(); });
    }
    for (int k = 0; k < 8; ++k) {
        auto o = std::make_unique<KarplusStrong>(); KarplusStrong::Params p; o->prepare(sr);
        p.decay = 0.99f + 0.0012f * k; p.brightness = 0.3f + 0.1f * k; p.stiffness = 0.1f * (k % 4); p.morph = 0.3f * (k % 3); p.position = 0.1f + 0.1f * k;
        o->setFrequency(110.f * (1 + k % 5)); o->pluck(0.8f, p);
        run("string", k, [&](int){ return two(o->processSample(p)); });
    }
    for (int k = 0; k < 93; ++k) {
        auto o = std::make_unique<SingleFilter>(); SingleFilter::Params p; int s = k / 31;
        p.mode = (FilterMode)(k % 31); p.cutoff = 300.f * (1 + s * s * 3); p.resonance = 0.15f + 0.35f * s; p.drive = 0.25f * s; p.morph = 0.2f + 0.3f * s;
        p.saturation = 0.35f; p.bassComp = 0.3f * s; p.mix = 1.f; p.oversample = s; p.envAmount = 0.5f;
        o->setParams(p); o->prepare(sr);
        run("filter", k, [&](int i){ double x = i * 110.0 / sr; x -= std::floor(x); float in = (float)(0.5 * (2 * x - 1));
            return two(o->processSample(in, 0.f, 0.f, (float)std::sin(6.283185307179586 * i * 220.0 / sr))); });
    }
    for (int k = 0; k < 4; ++k) {
        ADSREnvelope e; e.prepare(sr); ADSREnvelope::Params p; p.attackSec = 0.05f * k; p.decaySec = 0.02f + 0.01f * k; p.sustain = 0.25f * (k + 1); p.releaseSec = 0.1f - 0.02f * k;
        e.setParams(p); e.noteOn();
        run("envelope", k, [&](int i){ if (i == 2400) e.noteOff(); return two(e.processSample()); });
    }
}
