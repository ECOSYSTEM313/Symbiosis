// Writes tests/drums.txt, which the ports in src/drums are compared with. The
// engines are the originals, from github.com/deastrobooking, unchanged. Put a
// JuceHeader.h with jlimit, jmax, jmin, jmap, MathConstants and Random in front:
//
//   c++ -std=c++20 -O1 -ffp-contract=off -I SHIM \
//     -I VAMPYRE/Source \
//     -I Snare/Source \
//     -I DARK_WIZARD/Source \
//     -I Monster_Clap/Source \
//     -I MONSTER_HAT/Source \
//     -I BUTTERFLY-SNARE/Source \
//     -I BUTTERFLY_FM/Source \
//     -I BUTTERFLY-FX/Source \
//     -I TON_618/Source \
//     -I TREEOFLIFE/Source \
//     -I Water_Temple/Source \
//     -I STONE_TEMPLE/Source \
//     -I Neutron_Death/Source \
//     tests/drums.cpp */Source/*Engine.cpp -o drums && ./drums > tests/drums.txt
//
// Each line: name, rate, settings, a bar, and every 397th frame.
#include <cstdio>
#include <memory>
#include "VampyreEngine.h"
#include "MonsterSnareEngine.h"
#include "DarkWizardEngine.h"
#include "MonsterClapEngine.h"
#include "MonsterHatEngine.h"
#include "ChipDrumEngine.h"
#include "FMDrumEngine.h"
#include "ButterflyFxEngine.h"
#include "Ton618Engine.h"
#include "TreeOfLifeEngine.h"
#include "WaterTempleEngine.h"
#include "StoneTempleEngine.h"
#include "NeutronDeathEngine.h"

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
    int i (int count, int usual)
    {
        const auto k = static_cast<int> (next() % static_cast<unsigned> (count));
        const auto v = plain ? usual : k;
        std::printf (" %d", v);
        return v;
    }
};
static void show (float x) { std::printf (" %.7g", static_cast<double> (x)); }
static void show (const std::array<float, 2>& x) { show (x[0]); show (x[1]); }
static void show (const MonsterClapEngine::StereoSample& x) { show (x.left); show (x.right); }

template <typename Engine, typename Settings, typename Hit, typename Let>
static void run (const char* name, unsigned seed, Settings settings, Hit hit, Let let)
{
    static const int notes[] = { 36, 38, 42, 47, 49, 52, 55, 39, 46, 60 };
    for (unsigned turn = 0; turn < 7; ++turn)
    {
        auto e = std::make_unique<Engine>();
        const auto rate = turn % 2 == 0 ? 48000 : 44100;
        std::printf ("%s %d", name, rate);
        e->prepare (rate);
        Draw draw { seed * 7919 + turn * 104729 + 1, turn == 0 };
        typename Engine::Parameters p;
        settings (p, draw);
        e->setParameters (p);
        std::printf (" |");
        for (int frame = 0; frame < 20000; ++frame)
        {
            if (frame == 0) hit (*e, 1.0f, notes[turn]);
            if (frame == 3000) hit (*e, 0.5f, notes[turn + 1]);
            if (frame == 3100) hit (*e, 0.75f, notes[turn + 2]);
            if (frame == 9000) let (*e);
            if (frame == 14000) hit (*e, 0.25f, notes[turn + 3]);
            const auto x = e->processSample();
            if (frame % 397 == 5) show (x);
        }
        std::printf ("\n");
    }
}

int main()
{
    run<VampyreEngine> ("vampyre", 1, [] (auto& p, Draw& d)
    {
        p.oscillatorModel = d.i (4, 0);
        p.baseFrequencyHz = d.f (24.0f, 128.0f, 62.0f);
        p.pitchSweepHz = d.f (0.0f, 280.0f, 115.0f);
        p.headTension = d.f (0.0f, 1.0f, 0.72f);
        p.drumSize = d.f (0.0f, 1.0f, 0.58f);
        p.beaterHardness = d.f (0.0f, 1.0f, 0.7f);
        p.shellDepth = d.f (0.0f, 1.0f, 0.56f);
        p.clickLevel = d.f (0.0f, 1.0f, 0.32f);
        p.punchLevel = d.f (0.0f, 1.0f, 0.62f);
        p.subLevel = d.f (0.0f, 1.0f, 0.22f);
        p.subDecay = d.f (0.035f, 3.5f, 0.7f);
        p.snapLevel = d.f (0.0f, 1.0f, 0.16f);
        p.rattleLevel = d.f (0.0f, 1.0f, 0.1f);
        p.rattleDecay = d.f (0.015f, 2.0f, 0.24f);
        p.rattleTone = d.f (0.0f, 1.0f, 0.36f);
        p.drive = d.f (0.0f, 1.0f, 0.34f);
        p.saturation = d.f (0.0f, 1.0f, 0.28f);
        p.filterCutoff = d.f (0.0f, 1.0f, 0.46f);
        p.filterResonance = d.f (0.0f, 1.0f, 0.66f);
        p.compression = d.f (0.0f, 1.0f, 0.24f);
        p.feedback = d.f (0.0f, 1.0f, 0.16f);
        p.attack = d.f (0.0005f, 0.05f, 0.0012f);
        p.decay = d.f (0.05f, 2.5f, 0.72f);
        p.release = d.f (0.01f, 1.5f, 0.28f);
        p.outputGain = d.f (0.0f, 1.0f, 0.82f);
    }, [] (auto& e, float velocity, int) { e.trigger (velocity); }, [] (auto&) { });
    run<MonsterSnareEngine> ("mutant_snare", 2, [] (auto& p, Draw& d)
    {
        p.snareModel = d.i (4, 1);
        p.fundamentalHz = d.f (120.0f, 320.0f, 185.0f);
        p.headTension = d.f (0.0f, 1.0f, 0.68f);
        p.shellDepth = d.f (0.0f, 1.0f, 0.55f);
        p.shellMaterial = d.f (0.0f, 1.0f, 0.45f);
        p.headType = d.f (0.0f, 1.0f, 0.35f);
        p.snareStrainer = d.f (0.0f, 1.0f, 0.64f);
        p.snareSensitivity = d.f (0.0f, 1.0f, 0.72f);
        p.wireTone = d.f (0.0f, 1.0f, 0.58f);
        p.stickHardness = d.f (0.0f, 1.0f, 0.56f);
        p.impactLevel = d.f (0.0f, 1.0f, 0.36f);
        p.bodyLevel = d.f (0.0f, 1.0f, 0.66f);
        p.wireLevel = d.f (0.0f, 1.0f, 0.6f);
        p.overtones = d.f (0.0f, 1.0f, 0.28f);
        p.preampGain = d.f (0.0f, 1.0f, 0.36f);
        p.eqLowBoost = d.f (0.0f, 1.0f, 0.42f);
        p.eqMidBoost = d.f (0.0f, 1.0f, 0.52f);
        p.eqHighBoost = d.f (0.0f, 1.0f, 0.58f);
        p.saturation = d.f (0.0f, 1.0f, 0.34f);
        p.compression = d.f (0.0f, 1.0f, 0.24f);
        p.filterFreq = d.f (0.0f, 1.0f, 0.58f);
        p.filterResonance = d.f (0.0f, 1.0f, 0.3f);
        p.attack = d.f (0.0005f, 0.05f, 0.0015f);
        p.decay = d.f (0.05f, 2.5f, 0.34f);
        p.noiseDecay = d.f (0.012f, 1.8f, 0.24f);
        p.outputGain = d.f (0.0f, 1.0f, 0.82f);
    }, [] (auto& e, float velocity, int) { e.trigger (velocity); }, [] (auto&) { });
    run<DarkWizardEngine> ("dark_wizard", 3, [] (auto& p, Draw& d)
    {
        p.circuitModel = d.i (4, 1);
        p.tuneHz = d.f (110.0f, 320.0f, 188.0f);
        p.pitchDropHz = d.f (0.0f, 170.0f, 42.0f);
        p.bodyLevel = d.f (0.0f, 1.0f, 0.54f);
        p.shellLevel = d.f (0.0f, 1.0f, 0.36f);
        p.tension = d.f (0.0f, 1.0f, 0.66f);
        p.damping = d.f (0.0f, 1.0f, 0.42f);
        p.impactLevel = d.f (0.0f, 1.0f, 0.46f);
        p.clickLevel = d.f (0.0f, 1.0f, 0.38f);
        p.snapLevel = d.f (0.0f, 1.0f, 0.7f);
        p.decay = d.f (0.02f, 1.4f, 0.34f);
        p.wireLevel = d.f (0.0f, 1.0f, 0.78f);
        p.wireDecay = d.f (0.012f, 1.2f, 0.23f);
        p.wireTone = d.f (0.0f, 1.0f, 0.64f);
        p.rattle = d.f (0.0f, 1.0f, 0.42f);
        p.noiseLevel = d.f (0.0f, 1.0f, 0.62f);
        p.noiseDecay = d.f (0.006f, 1.0f, 0.19f);
        p.noiseColor = d.f (0.0f, 1.0f, 0.58f);
        p.choke = d.f (0.0f, 1.0f, 0.16f);
        p.tone = d.f (0.0f, 1.0f, 0.68f);
        p.resonance = d.f (0.0f, 1.0f, 0.22f);
        p.drive = d.f (0.0f, 1.0f, 0.48f);
        p.saturation = d.f (0.0f, 1.0f, 0.28f);
        p.compression = d.f (0.0f, 1.0f, 0.38f);
        p.outputGain = d.f (0.0f, 1.0f, 0.82f);
    }, [] (auto& e, float velocity, int) { e.trigger (velocity); }, [] (auto&) { });
    run<MonsterClapEngine> ("monster_clap", 4, [] (auto& p, Draw& d)
    {
        p.clapModel = d.i (4, 0);
        p.handSize = d.f (0.0f, 1.0f, 0.56f);
        p.handMoisture = d.f (0.0f, 1.0f, 0.38f);
        p.cupping = d.f (0.0f, 1.0f, 0.58f);
        p.impactForce = d.f (0.0f, 1.0f, 0.72f);
        p.layerCount = d.f (1.0f, 12.0f, 8.0f);
        p.layerSpread = d.f (0.0f, 0.14f, 0.026f);
        p.width = d.f (0.0f, 1.0f, 0.78f);
        p.bodyResonance = d.f (0.0f, 1.0f, 0.38f);
        p.brightness = d.f (0.0f, 1.0f, 0.68f);
        p.noiseAmount = d.f (0.0f, 1.0f, 0.76f);
        p.snapAmount = d.f (0.0f, 1.0f, 0.44f);
        p.airAmount = d.f (0.0f, 1.0f, 0.34f);
        p.attack = d.f (0.0005f, 0.05f, 0.0012f);
        p.decay = d.f (0.035f, 1.8f, 0.16f);
        p.release = d.f (0.01f, 1.0f, 0.08f);
        p.noiseDecay = d.f (0.012f, 1.2f, 0.14f);
        p.preampDrive = d.f (0.0f, 1.0f, 0.4f);
        p.compression = d.f (0.0f, 1.0f, 0.34f);
        p.saturation = d.f (0.0f, 1.0f, 0.52f);
        p.reverbAmount = d.f (0.0f, 1.0f, 0.16f);
        p.delayAmount = d.f (0.0f, 1.0f, 0.08f);
        p.outputGain = d.f (0.0f, 1.0f, 0.85f);
    }, [] (auto& e, float velocity, int) { e.trigger (velocity); }, [] (auto&) { });
    run<MonsterHatEngine> ("monster_hat", 5, [] (auto& p, Draw& d)
    {
        p.flavor = d.i (7, 0);
        p.openDecay = d.f (0.08f, 3.0f, 0.82f);
        p.closedDecay = d.f (0.015f, 1.2f, 0.13f);
        p.tone = d.f (0.0f, 1.0f, 0.68f);
        p.punch = d.f (0.0f, 1.0f, 0.52f);
        p.noiseLevel = d.f (0.0f, 1.0f, 0.7f);
        p.metallic = d.f (0.0f, 1.0f, 0.66f);
        p.choke = d.f (0.0f, 1.0f, 0.82f);
        p.drive = d.f (0.0f, 1.0f, 0.28f);
        p.outputGain = d.f (0.0f, 1.0f, 0.82f);
    }, [] (auto& e, float velocity, int note) { e.trigger (note % 2 == 0, velocity); }, [] (auto& e) { e.closeFoot(); });
    run<ChipDrumEngine> ("butterfly_snare", 6, [] (auto& p, Draw& d)
    {
        p.chipModel = d.i (4, 0);
        p.selectedVoice = d.i (6, 1);
        p.tuneSemitones = d.f (-24.0f, 24.0f, 0.0f);
        p.sweep = d.f (0.0f, 1.0f, 0.64f);
        p.decay = d.f (0.0f, 1.0f, 0.48f);
        p.tone = d.f (0.0f, 1.0f, 0.56f);
        p.pulse = d.f (0.0f, 1.0f, 0.58f);
        p.noise = d.f (0.0f, 1.0f, 0.46f);
        p.ring = d.f (0.0f, 1.0f, 0.28f);
        p.crunch = d.f (0.0f, 1.0f, 0.38f);
        p.bits = d.f (0.0f, 1.0f, 0.42f);
        p.rate = d.f (0.0f, 1.0f, 0.34f);
        p.drive = d.f (0.0f, 1.0f, 0.36f);
        p.width = d.f (0.0f, 1.0f, 0.22f);
        p.voiceLevels[0] = d.f (0.0f, 1.0f, 0.9f);
        p.voiceLevels[1] = d.f (0.0f, 1.0f, 0.82f);
        p.voiceLevels[2] = d.f (0.0f, 1.0f, 0.74f);
        p.voiceLevels[3] = d.f (0.0f, 1.0f, 0.72f);
        p.voiceLevels[4] = d.f (0.0f, 1.0f, 0.68f);
        p.voiceLevels[5] = d.f (0.0f, 1.0f, 0.7f);
        p.outputGain = d.f (0.0f, 1.0f, 0.82f);
    }, [] (auto& e, float velocity, int note) { e.triggerMidiNote (note, velocity); }, [] (auto&) { });
    run<FMDrumEngine> ("butterfly_fm", 7, [] (auto& p, Draw& d)
    {
        p.chipModel = d.i (4, 0);
        p.selectedVoice = d.i (6, 0);
        p.tuneSemitones = d.f (-24.0f, 24.0f, 0.0f);
        p.sweep = d.f (0.0f, 1.0f, 0.55f);
        p.decay = d.f (0.0f, 1.0f, 0.48f);
        p.tone = d.f (0.0f, 1.0f, 0.58f);
        p.fm = d.f (0.0f, 1.0f, 0.6f);
        p.noise = d.f (0.0f, 1.0f, 0.35f);
        p.click = d.f (0.0f, 1.0f, 0.38f);
        p.metal = d.f (0.0f, 1.0f, 0.44f);
        p.body = d.f (0.0f, 1.0f, 0.58f);
        p.feedback = d.f (0.0f, 1.0f, 0.24f);
        p.bits = d.f (0.0f, 1.0f, 0.3f);
        p.rate = d.f (0.0f, 1.0f, 0.22f);
        p.drive = d.f (0.0f, 1.0f, 0.38f);
        p.width = d.f (0.0f, 1.0f, 0.18f);
        p.outputGain = d.f (0.0f, 1.0f, 0.82f);
    }, [] (auto& e, float velocity, int note) { e.triggerMidiNote (note, velocity); }, [] (auto&) { });
    run<ButterflyFxEngine> ("butterfly_fx", 8, [] (auto& p, Draw& d)
    {
        p.model = d.i (4, 0);
        p.tune = d.f (24.0f, 180.0f, 86.0f);
        p.sweep = d.f (0.0f, 1.0f, 0.64f);
        p.slf = d.f (0.0f, 1.0f, 0.34f);
        p.size = d.f (0.0f, 1.0f, 0.48f);
        p.tension = d.f (0.0f, 1.0f, 0.62f);
        p.material = d.f (0.0f, 1.0f, 0.52f);
        p.hardness = d.f (0.0f, 1.0f, 0.66f);
        p.click = d.f (0.0f, 1.0f, 0.36f);
        p.snap = d.f (0.0f, 1.0f, 0.3f);
        p.noise = d.f (0.0f, 1.0f, 0.46f);
        p.noiseDecay = d.f (0.008f, 2.0f, 0.24f);
        p.noiseTone = d.f (0.0f, 1.0f, 0.58f);
        p.sub = d.f (0.0f, 1.0f, 0.32f);
        p.subDecay = d.f (0.025f, 3.0f, 0.58f);
        p.open = d.f (0.0f, 1.0f, 0.62f);
        p.resonance = d.f (0.0f, 1.0f, 0.42f);
        p.feedback = d.f (0.0f, 1.0f, 0.18f);
        p.drive = d.f (0.0f, 1.0f, 0.44f);
        p.saturation = d.f (0.0f, 1.0f, 0.28f);
        p.compression = d.f (0.0f, 1.0f, 0.34f);
        p.decay = d.f (0.0f, 1.0f, 0.42f);
        p.release = d.f (0.0f, 1.0f, 0.16f);
        p.output = d.f (0.0f, 1.0f, 0.82f);
    }, [] (auto& e, float velocity, int) { e.trigger (velocity); }, [] (auto&) { });
    run<Ton618Engine> ("ton618", 9, [] (auto& p, Draw& d)
    {
        p.energy = d.f (0.0f, 1.0f, 0.68f);
        p.beamWidth = d.f (0.0f, 1.0f, 0.44f);
        p.afterglow = d.f (0.0f, 1.0f, 0.42f);
        p.redshift = d.f (0.0f, 1.0f, 0.72f);
        p.magnetarSpin = d.f (0.0f, 1.0f, 0.22f);
        p.transientLevel = d.f (0.0f, 1.0f, 0.72f);
        p.transientDecay = d.f (0.001f, 0.03f, 0.008f);
        p.transientToneHz = d.f (500.0f, 12000.0f, 5200.0f);
        p.transientHardness = d.f (0.0f, 1.0f, 0.72f);
        p.noiseLevel = d.f (0.0f, 1.0f, 0.58f);
        p.noiseDecay = d.f (0.005f, 2.0f, 0.18f);
        p.noiseColor = d.f (0.0f, 1.0f, 0.62f);
        p.noiseResonance = d.f (0.0f, 1.0f, 0.55f);
        p.bodyLevel = d.f (0.0f, 1.0f, 0.86f);
        p.bodyStartHz = d.f (80.0f, 12000.0f, 2400.0f);
        p.bodyEndHz = d.f (20.0f, 400.0f, 42.0f);
        p.bodyDecay = d.f (0.05f, 10.0f, 1.2f);
        p.bodyCurve = d.f (0.0f, 1.0f, 0.72f);
        p.fmAmount = d.f (0.0f, 1.0f, 0.28f);
        p.fmRatio = d.f (0.25f, 16.0f, 2.01f);
        p.drive = d.f (0.0f, 1.0f, 0.55f);
        p.fold = d.f (0.0f, 1.0f, 0.35f);
        p.clip = d.f (0.0f, 1.0f, 0.22f);
        p.crush = d.f (0.0f, 1.0f, 0.12f);
        p.sampleRateReduction = d.f (0.0f, 1.0f, 0.08f);
        p.outputGain = d.f (0.0f, 1.0f, 0.82f);
    }, [] (auto& e, float velocity, int) { e.trigger (velocity); }, [] (auto&) { });
    run<TreeOfLifeEngine> ("tree_of_life", 10, [] (auto& p, Draw& d)
    {
        p.family = d.i (4, 0);
        p.model = d.i (8, 0);
        p.size = d.f (0.0f, 1.0f, 0.44f);
        p.pressure = d.f (0.0f, 1.0f, 0.68f);
        p.gesture = d.f (0.0f, 1.0f, 0.54f);
        p.body = d.f (0.0f, 1.0f, 0.62f);
        p.texture = d.f (0.0f, 1.0f, 0.42f);
        p.chaos = d.f (0.0f, 1.0f, 0.24f);
        p.decay = d.f (0.0f, 1.0f, 0.42f);
        p.drive = d.f (0.0f, 1.0f, 0.34f);
        p.space = d.f (0.0f, 1.0f, 0.18f);
        p.outputGain = d.f (0.0f, 1.0f, 0.82f);
    }, [] (auto& e, float velocity, int) { e.trigger (velocity); }, [] (auto&) { });
    run<WaterTempleEngine> ("water_temple", 11, [] (auto& p, Draw& d)
    {
        p.voiceMode = d.i (7, 0);
        p.size = d.f (0.1f, 45.0f, 22.0f);
        p.jaggedness = d.f (0.0f, 1.0f, 0.45f);
        p.cavitation = d.f (0.0f, 1.0f, 0.72f);
        p.wobble = d.f (0.0f, 1.0f, 0.48f);
        p.waterDepth = d.f (0.0f, 1.0f, 0.58f);
        p.turbulence = d.f (0.0f, 1.0f, 0.58f);
        p.decay = d.f (0.0f, 1.0f, 0.54f);
        p.waveRate = d.f (0.03f, 3.0f, 0.25f);
        p.waveDepth = d.f (0.0f, 1.0f, 0.34f);
        p.wake = d.f (0.0f, 1.0f, 0.62f);
        p.waterIr = d.f (0.0f, 1.0f, 0.42f);
        p.quadLfoRate = d.f (0.01f, 12.0f, 0.18f);
        p.quadLfoWet = d.f (0.0f, 1.0f, 0.34f);
        p.masterAttack = d.f (0.0005f, 2.0f, 0.01f);
        p.masterDecay = d.f (0.005f, 4.0f, 0.22f);
        p.masterSustain = d.f (0.0f, 1.0f, 0.72f);
        p.masterRelease = d.f (0.01f, 6.0f, 0.48f);
        p.drive = d.f (0.0f, 1.0f, 0.42f);
        p.outputGain = d.f (0.0f, 1.0f, 0.82f);
    }, [] (auto& e, float velocity, int note) { e.trigger (velocity, note); }, [] (auto& e) { e.release(); });
    run<StoneTempleEngine> ("stone_temple", 12, [] (auto& p, Draw& d)
    {
        p.stoneMode = d.i (6, 0);
        p.morph = d.f (0.0f, 1.0f, 0.0f);
        p.size = d.f (0.0f, 1.0f, 0.52f);
        p.strikePosition = d.f (0.0f, 1.0f, 0.36f);
        p.hardness = d.f (0.0f, 1.0f, 0.62f);
        p.decay = d.f (0.0f, 1.0f, 0.58f);
        p.brightness = d.f (0.0f, 1.0f, 0.56f);
        p.shimmer = d.f (0.0f, 1.0f, 0.32f);
        p.transientLevel = d.f (0.0f, 1.0f, 0.72f);
        p.bodyLevel = d.f (0.0f, 1.0f, 0.86f);
        p.coupling = d.f (0.0f, 1.0f, 0.22f);
        p.pitchGlide = d.f (0.0f, 1.0f, 0.32f);
        p.space = d.f (0.0f, 1.0f, 0.34f);
        p.drive = d.f (0.0f, 1.0f, 0.24f);
        p.outputGain = d.f (0.0f, 1.0f, 0.82f);
    }, [] (auto& e, float velocity, int note) { e.trigger (velocity, note); }, [] (auto&) { });
    run<NeutronDeathEngine> ("neutron_death", 13, [] (auto& p, Draw& d)
    {
        p.collapseModel = d.i (4, 1);
        p.xConstraint = d.f (0.0f, 1.0f, 0.48f);
        p.yThreshold = d.f (0.0f, 1.0f, 0.44f);
        p.zDamping = d.f (0.0f, 1.0f, 0.36f);
        p.pxMomentumHz = d.f (28.0f, 360.0f, 92.0f);
        p.pyVelocity = d.f (0.0f, 1.0f, 0.46f);
        p.pzFeedback = d.f (0.0f, 1.0f, 0.38f);
        p.stellarMass = d.f (0.4f, 5.2f, 2.8f);
        p.heisenberg = d.f (0.01f, 2.0f, 0.58f);
        p.eventHorizon = d.f (0.0f, 1.0f, 0.5f);
        p.collapse = d.f (0.0f, 1.0f, 0.42f);
        p.spin = d.f (0.0f, 1.0f, 0.26f);
        p.impact = d.f (0.0f, 1.0f, 0.72f);
        p.click = d.f (0.0f, 1.0f, 0.48f);
        p.decay = d.f (0.02f, 1.0f, 0.62f);
        p.noiseDecay = d.f (0.004f, 1.0f, 0.28f);
        p.singularity = d.f (0.0f, 1.0f, 0.38f);
        p.noiseLevel = d.f (0.0f, 1.0f, 0.32f);
        p.tone = d.f (0.0f, 1.0f, 0.66f);
        p.resonance = d.f (0.0f, 1.0f, 0.22f);
        p.drive = d.f (0.0f, 1.0f, 0.42f);
        p.fold = d.f (0.0f, 1.0f, 0.22f);
        p.compression = d.f (0.0f, 1.0f, 0.34f);
        p.outputGain = d.f (0.0f, 1.0f, 0.82f);
    }, [] (auto& e, float velocity, int note) { e.trigger (velocity, note); }, [] (auto&) { });
}
