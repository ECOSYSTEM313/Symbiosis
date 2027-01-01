// Exercise CTAG's factory, preset files, CV routing and actual stereo callback.
#include "ctagSoundProcessorFactory.hpp"
#include "ctagResources.hpp"
#include "sym_device.h"
#include <cmath>
#include <cstdio>
#include <cstring>

namespace CTAG::RESOURCES { std::string spiffsRoot; }

int main(int argc, char **argv) {
    using namespace CTAG::SP;
    if(argc != 3) return 1;
    CTAG::RESOURCES::spiffsRoot = argv[1];
    ctagSPAllocator::AllocateInternalBuffer(112 * 1024);
    auto *plugin = ctagSoundProcessorFactory::Create(argv[2], ctagSPAllocator::STEREO);
    if(!plugin || !plugin->GetIsStereo() || plugin->GetID() != argv[2] ||
       plugin->GetAudioBufferSize() != 32 || !plugin->GetCStrJSONParamSpecs()) return 2;

    SymDevice device{};
    sym_init(&device, 44100.f);
    float controls[4];
    for(int i = 0; i < 4; ++i)
        controls[i] = std::round(sym_control_defaults[i] * 4095.f) / 4095.f;
    float sound[64], cv[4] = {0.2f, -0.75f, 0, 0};
    uint8_t trig[2] = {1, 1};
    ProcessData data{sound, cv, trig};
    for(int block = 0; block < 96; ++block) {
        trig[0] = block < 4 || block >= 52;
        const bool gate = !SYM_KIND_VOICE || !trig[0];
        const float hz = SYM_KIND_VOICE ? 110.f : 220.f;
        if(block == 12 && std::strcmp(sym_control_names[0], "Unused") != 0) {
            plugin->SetParamValue("p1", "cv", 1);
            controls[0] = 0.75f;
        }
        if(block == 38) {
            plugin->LoadPreset(0);
            controls[0] = std::round(sym_control_defaults[0] * 4095.f) / 4095.f;
        }
        float reference[64];
        for(int i = 0; i < 64; i += 2) {
            sound[i] = (i - 32) / 64.f;
            sound[i + 1] = (i - 16) / 64.f;
            sym_process(&device, controls, hz, gate, sound[i], sound[i + 1],
                        &reference[i], &reference[i + 1]);
        }
        plugin->Process(data);
        for(int i = 0; i < 64; ++i) {
            if(!std::isfinite(sound[i]) || std::fabs(sound[i] - reference[i]) > 1e-5f) {
                std::fprintf(stderr, "CTAG mismatch in block %d, sample %d: %g vs %g\n",
                             block, i, sound[i], reference[i]);
                return 3;
            }
        }
    }
    delete plugin;
    ctagSPAllocator::ReleaseInternalBuffer();
    std::puts("CTAG factory and 3072 stereo frames passed.");
}
