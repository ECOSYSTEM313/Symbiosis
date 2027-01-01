// Compare the real host lifecycle and control transport against the device
// directly. One-frame calls match the S3 audio task. Longer calls exercise
// desktop rendering and the host's block splitter.
#include "PluginInstance.h"
#include "sym_device.h"
#include <cmath>
#include <cstdio>
#include <cstring>

#define CHECK(condition) do { if (!(condition)) { std::fprintf(stderr, "Failed: %s\n", #condition); return 1; } } while (0)

int main()
{
    host_plugin_descriptor d{};
    CHECK(host_plugin_query(0, &d, sizeof(d)) != 0);
    CHECK(host_plugin_query(1, nullptr, sizeof(d)) != 0);
    CHECK(host_plugin_query(1, &d, sizeof(d)-1) != 0);
    CHECK(host_plugin_query(1, &d, sizeof(d)) == 0);
    CHECK(std::strcmp(d.id, SYM_DEVICE_ID) == 0 && std::strcmp(d.name, SYM_DEVICE_NAME) == 0);

    host::PluginInstance p;
    CHECK(p.attach(d, 48000));
    CHECK(!p.isSounding());
    p.noteOn(47, 0.75f, 122.4f);
    CHECK(p.isSounding());

    SymDevice ref{};
    sym_init(&ref, 48000);
    float left[129], right[129];
    const float knobs[4] = {0.1f, 0.25f, 0.5f, 0.75f};
    auto compare = [&](int count, float hz, int gate, const float *controls, float level) {
        p.process(left, right, count);
        for (int i = 0; i < count; ++i) {
            float l, r;
            sym_process(&ref, controls, hz, gate, 0, 0, &l, &r);
            if (!(std::fabs(l * (level * 0.75f) - left[i]) < 0.0001f &&
                  std::fabs(r * (level * 0.75f) - right[i]) < 0.0001f)) return false;
        }
        return p.isSounding() == bool(gate || sym_active(&ref));
    };
    CHECK(compare(1, 122.4f, 1, sym_control_defaults, 0.8f));
    p.setParameter(HOST_PARAM_TIMBRE, knobs[0]);
    p.setParameter(HOST_PARAM_MORPH, knobs[1]);
    p.setParameter(HOST_PARAM_CUTOFF_HZ, 640.f);
    p.setParameter(HOST_PARAM_RESONANCE, knobs[3]);
    p.setParameter(HOST_PARAM_FREQUENCY_HZ, 131.5f);
    p.setParameter(HOST_PARAM_LEVEL, 0.95f);
    p.setParameter(1234, 0.f);
    CHECK(compare(129, 131.5f, 1, knobs, 0.95f));
    p.noteOff();
    for (int i = 0; i < 96; ++i)
        CHECK(compare(64, 131.5f, 0, knobs, 0.95f));
    p.noteOn(69, 1, 440);
    p.processSample();
    p.reset();
    CHECK(!p.isSounding());
    auto [l, r] = p.processSample();
    CHECK(l == 0 && r == 0);
}
