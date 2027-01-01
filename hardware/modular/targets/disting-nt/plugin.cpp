// An instance owns its controls and DSP state. The firmware owns all bus memory.
#include <distingnt/api.h>
#include <math.h>
#include <new>
#include "sym_device.h"

namespace {
static_assert(SYM_CONTROL_COUNT == 4, "The first page has four macros");

// The NT stores four printable ASCII bytes in presets. Use one uppercase
// letter plus three base-62 digits to distinguish exports. Keep device IDs stable.
constexpr uint32_t deviceGuid() {
    constexpr char alphabet[] = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ";
    uint32_t hash = 2166136261u;
    for (char c : SYM_DEVICE_ID)
        if (c) hash = (hash ^ uint8_t(c)) * 16777619u;
    return NT_MULTICHAR(('A' + hash % 26), alphabet[hash / 26 % 62],
                        alphabet[hash / (26 * 62) % 62], alphabet[hash / (26 * 62 * 62) % 62]);
}

enum Index : uint8_t {
#if !SYM_KIND_VOICE
    Input1, Input2,
#endif
#if SYM_KIND_VOICE || SYM_KIND_CONTROL
    Pitch, Gate,
#endif
    Left, LeftMode, Right, RightMode, FirstMacro,
    Count = FirstMacro + SYM_CONTROL_COUNT
};

const _NT_parameter ports[] = {
#if SYM_KIND_CONTROL
    NT_PARAMETER_CV_INPUT("CV in L", 1, 1)
    NT_PARAMETER_CV_INPUT("CV in R", 1, 2)
    NT_PARAMETER_CV_INPUT("Pitch V/oct", 1, 3)
    NT_PARAMETER_CV_INPUT("Gate / reset", 0, 4)
    NT_PARAMETER_CV_OUTPUT_WITH_MODE("CV out L", 1, 21)
    NT_PARAMETER_CV_OUTPUT_WITH_MODE("CV out R", 1, 22)
#else
#if SYM_KIND_VOICE
    NT_PARAMETER_CV_INPUT("Pitch V/oct", 1, 1)
    NT_PARAMETER_CV_INPUT("Gate", 0, 2)
#else
    NT_PARAMETER_AUDIO_INPUT("Left in", 1, 1)
    NT_PARAMETER_AUDIO_INPUT("Right in", 1, 2)
#endif
    NT_PARAMETER_AUDIO_OUTPUT_WITH_MODE("Left out", 1, 13)
    NT_PARAMETER_AUDIO_OUTPUT_WITH_MODE("Right out", 1, 14)
#endif
};
static_assert(ARRAY_SIZE(ports) == FirstMacro, "Routing parameters must precede macros");

const uint8_t controls[] = { FirstMacro, FirstMacro+1, FirstMacro+2, FirstMacro+3 };
const uint8_t routing[] = {
#if !SYM_KIND_VOICE
    Input1, Input2,
#endif
#if SYM_KIND_VOICE || SYM_KIND_CONTROL
    Pitch, Gate,
#endif
    Left, LeftMode, Right, RightMode
};
const _NT_parameterPage pages[] = {
    { .name = "Controls", .numParams = ARRAY_SIZE(controls), .params = controls },
    { .name = "Routing", .numParams = ARRAY_SIZE(routing), .params = routing },
};
const _NT_parameterPages layout = { ARRAY_SIZE(pages), pages };

struct Instance : _NT_algorithm {
    _NT_parameter panel[Count];
    SymDevice dsp;
#if SYM_KIND_VOICE || SYM_KIND_CONTROL
    bool gate = false;
#endif
};

_NT_DRAM_SECTION
void requirements(_NT_algorithmRequirements& r, const int32_t*) {
    r.numParameters = Count;
    r.sram = sizeof(Instance);
    r.dram = r.dtc = r.itc = 0;
}

_NT_DRAM_SECTION
_NT_algorithm* create(const _NT_algorithmMemoryPtrs& memory, const _NT_algorithmRequirements&, const int32_t*) {
    auto* self = new (memory.sram) Instance;
    for (int i = 0; i < FirstMacro; ++i)
        self->panel[i] = ports[i];
    for (int i = 0; i < SYM_CONTROL_COUNT; ++i) {
        const int16_t initial = static_cast<int16_t>(100.f * sym_control_defaults[i] + 0.5f);
        self->panel[FirstMacro+i] = {sym_control_names[i], 0, 100, initial, kNT_unitPercent, 0, nullptr};
    }
    self->parameters = self->panel;
    self->parameterPages = &layout;
    sym_init(&self->dsp, NT_globals.sampleRate);
    return self;
}

void process(_NT_algorithm* base, float* bus, int groups) {
    auto* self = static_cast<Instance*>(base);
    const int frames = groups * 4;
    const int16_t* v = self->v;
#if !SYM_KIND_VOICE
    const float* first = bus + (v[Input1] - 1) * frames;
    const float* second = bus + (v[Input2] - 1) * frames;
#endif
#if SYM_KIND_VOICE || SYM_KIND_CONTROL
    const float* voltages = bus + (v[Pitch] - 1) * frames;
    const float* gates = v[Gate] ? bus + (v[Gate] - 1) * frames : nullptr;
#endif
    float* left = bus + (v[Left] - 1) * frames;
    float* right = bus + (v[Right] - 1) * frames;
    float knobs[SYM_CONTROL_COUNT];
    for (int i = 0; i < SYM_CONTROL_COUNT; ++i) {
        // The panel displays integer percentages. Keep the exact Lab value
        // at the marked default, including when a user returns to it.
        const int param = FirstMacro + i;
        knobs[i] = v[param] == self->panel[param].def
            ? sym_control_defaults[i] : 0.01f * v[param];
    }

    for (int n = 0; n < frames; ++n) {
        // Read both inputs before writing to support in-place routes.
        float l, r, x = 0.f, y = 0.f, hz = 220.f;
        bool gate = true;
#if !SYM_KIND_VOICE
        x = first[n] * 0.2f;
        y = second[n] * 0.2f;
#endif
#if SYM_KIND_VOICE || SYM_KIND_CONTROL
        hz = 55.f * exp2f(fminf(7.f, fmaxf(-1.f, voltages[n])));
        gate = !gates || gates[n] >= (self->gate ? 1.f : 2.f);
        self->gate = gate;
#endif
        sym_process(&self->dsp, knobs, hz, gate, x, y, &l, &r);
        if (left == right) {
            left[n] = (v[LeftMode] ? 0.f : left[n]) + (l + r) * 2.5f;
        } else {
            left[n] = (v[LeftMode] ? 0.f : left[n]) + l * 5.f;
            right[n] = (v[RightMode] ? 0.f : right[n]) + r * 5.f;
        }
    }
}

const _NT_factory factory = {
    .guid = deviceGuid(),
    .name = SYM_DEVICE_NAME,
    .description = SYM_KIND_CONTROL ? "Symbiosis CV processor" :
                   (SYM_KIND_VOICE ? "Symbiosis CV voice" : "Symbiosis stereo processor"),
    .calculateRequirements = requirements,
    .construct = create,
    .step = process,
    .tags = SYM_KIND_CONTROL ? kNT_tagUtility : (SYM_KIND_VOICE ? kNT_tagInstrument : kNT_tagEffect),
};
} // namespace

_NT_DRAM_SECTION
uintptr_t pluginEntry(_NT_selector selector, uint32_t index) {
    switch (selector) {
        case kNT_selector_version: return kNT_apiVersionCurrent;
        case kNT_selector_numFactories: return 1;
        case kNT_selector_factoryInfo: return index == 0 ? reinterpret_cast<uintptr_t>(&factory) : 0;
    }
    return 0;
}
