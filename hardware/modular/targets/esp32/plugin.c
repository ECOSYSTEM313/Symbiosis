// Symbiosis voice adapter for deastrobooking/host SDK v1.
// The SDK validates input ranges and finite values in PluginInstance.
#include "host_plugin.h"
#include "sym_device.h"

#if !SYM_KIND_VOICE
#error "ESP32 host v1 is output only. Export a voice for this target."
#endif

typedef struct {
    SymDevice voice;
    float rate, hz, velocity, level, controls[4];
    int gate;
} Panel;

_Static_assert(HOST_PLUGIN_ABI_VERSION == 1 && SYM_CONTROL_COUNT == 4, "Unsupported panel ABI");
_Static_assert(sizeof(Panel) <= HOST_PLUGIN_MAX_STATE_BYTES, "Voice exceeds host state budget");
_Static_assert(_Alignof(Panel) <= HOST_PLUGIN_STATE_ALIGNMENT, "Voice needs stronger alignment");
_Static_assert(sizeof(SYM_DEVICE_NAME) <= sizeof(((host_plugin_descriptor *)0)->name), "Name too long");
_Static_assert(sizeof(SYM_DEVICE_ID) <= sizeof(((host_plugin_descriptor *)0)->id), "ID too long");

static void panel_reset(void *state)
{
    Panel *p = state;
    p->gate = 0;
    sym_init(&p->voice, p->rate);
}

static int panel_init(void *state, float rate, uint32_t block)
{
    if (!state || !(rate >= 8000 && rate <= 192000) || !block || block > HOST_PLUGIN_MAX_FRAMES)
        return -1;
    Panel *p = state;
    p->rate = rate;
    p->hz = 440;
    p->level = 0.8f;
    p->velocity = 1;
    for (int i = 0; i < 4; ++i) p->controls[i] = sym_control_defaults[i];
    panel_reset(p);
    return 0;
}

// Undo the firmware's 20 * 2^(10 * knob) response. Range reduction keeps
// |z| <= 1/3 in the log expansion and avoids a libm dependency in the ELF.
static float cutoff_knob(float hz)
{
    if (hz <= 20) return 0;
    if (hz >= 20480) return 1;
    float octaves = 0;
    while (hz >= 40) {
        hz *= 0.5f;
        octaves += 1;
    }
    const float z = (hz - 20) / (hz + 20);
    const float z2 = z * z;
    return 0.1f * (octaves + 2.88539008f * z * (1 + z2 * (1.f/3 + z2 * (1.f/5 + z2/7))));
}

static void panel_set(void *state, uint32_t id, float value)
{
    Panel *p = state;
    switch (id) {
    case HOST_PARAM_FREQUENCY_HZ: p->hz = value; break;
    case HOST_PARAM_TIMBRE:       p->controls[0] = value; break;
    case HOST_PARAM_MORPH:        p->controls[1] = value; break;
    case HOST_PARAM_CUTOFF_HZ:    p->controls[2] = cutoff_knob(value); break;
    case HOST_PARAM_RESONANCE:    p->controls[3] = value; break;
    case HOST_PARAM_LEVEL:        p->level = value; break;
    }
}

static void panel_note(void *state, uint32_t note, float velocity, float hz)
{
    (void)note; // The host supplies exact frequency for CV and pitch bends.
    Panel *p = state;
    p->gate = 1;
    p->hz = hz;
    p->velocity = velocity;
}

static void panel_release(void *state) { ((Panel *)state)->gate = 0; }

static int panel_active(const void *state)
{
    const Panel *p = state;
    return p->gate || sym_active(&p->voice);
}

static void panel_process(void *state, float *left, float *right, uint32_t frames)
{
    Panel *p = state;
    const float gain = p->level * p->velocity;
    for (uint32_t i = 0; i < frames; ++i) {
        float l, r;
        sym_process(&p->voice, p->controls, p->hz, p->gate, 0, 0, &l, &r);
        left[i] = l * gain;
        right[i] = r * gain;
    }
}

int host_plugin_query(uint32_t abi, host_plugin_descriptor *out, uint32_t size)
{
    if (abi != HOST_PLUGIN_ABI_VERSION || !out || size != sizeof(*out)) return -1;
    *out = (host_plugin_descriptor){
        .struct_size = sizeof(*out), .abi_version = HOST_PLUGIN_ABI_VERSION,
        .id = SYM_DEVICE_ID, .name = SYM_DEVICE_NAME,
        .state_size = sizeof(Panel), .state_alignment = _Alignof(Panel),
        .initialize = panel_init, .reset = panel_reset, .shutdown = panel_reset,
        .set_parameter = panel_set, .note_on = panel_note, .note_off = panel_release,
        .is_active = panel_active, .process = panel_process
    };
    return 0;
}
