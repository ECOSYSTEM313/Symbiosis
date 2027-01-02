#include <clap/entry.h>
#include <clap/factory/plugin-factory.h>
#include <clap/ext/audio-ports.h>
#include <clap/ext/params.h>
#include <clap/ext/state.h>
#include <math.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "ecofx.h"

enum { PARAMS = 8, PROGRAMS = 4 };
typedef const clap_plugin_t *Plugin;
typedef struct {
    clap_plugin_t api;
    const clap_host_t *host;
    void *dsp;
    unsigned program;
    uint32_t max_frames;
    bool running;
    _Atomic double values[PARAMS];
} Instance;

static const char *features[] = {
    CLAP_PLUGIN_FEATURE_AUDIO_EFFECT, CLAP_PLUGIN_FEATURE_MULTI_EFFECTS,
    CLAP_PLUGIN_FEATURE_STEREO, NULL
};
#define DESC(id, name) {CLAP_VERSION_INIT, "org.ecosystem.ecofx4." id, "ECOFX 4 • " name, \
                        "ECOSYSTEM", "", "", "", "0.2", "Stereo rack study", features}
static const clap_plugin_descriptor_t descs[PROGRAMS] = {
    DESC("glass", "Glass Works"), DESC("return", "Return Path"),
    DESC("fold", "Folded Room"), DESC("walls", "Moving Walls")
};

static Instance *instance(Plugin p) { return p->plugin_data; }
static bool init(Plugin p) { return atomic_is_lock_free(&instance(p)->values[0]); }
static void noop(Plugin p) { (void)p; }

static bool activate(Plugin p, double fs, uint32_t min, uint32_t max) {
    Instance *s = instance(p);
    if (s->dsp || !min || min > max || !isfinite(fs)) return false;
    void *dsp = calloc(1, fx_size());
    if (!dsp || !fx_init(dsp, fs, s->program)) {
        free(dsp);
        return false;
    }
    s->max_frames = max;
    s->dsp = dsp;
    return true;
}

static bool start(Plugin p) {
    Instance *s = instance(p);
    if (!s->dsp || s->running) return false;
    s->running = true;
    return true;
}

static void stop(Plugin p) { instance(p)->running = false; }
static void reset(Plugin p) {
    if (instance(p)->dsp) fx_reset(instance(p)->dsp);
}
static void deactivate(Plugin p) {
    stop(p);
    free(instance(p)->dsp);
    instance(p)->dsp = NULL;
}
static void destroy(Plugin p) {
    deactivate(p);
    free(instance(p));
}

static uint32_t count(Plugin p) { (void)p; return PARAMS; }
static const char *param_name(unsigned id, unsigned i) {
    static const char *names[PARAMS] = {
        "Rack mix", "Time CV", "Return trim", "Balance trim",
        "A wet trim", "B wet trim", "C wet trim", "D wet trim"
    };
    if (id == 1 && i == 4) return "A depth trim";
    if (id == 1 && i == 5) return "B depth trim";
    if (id == 2 && i == 1) return "Rotor speed";
    if (id == 2 && i == 3) return "Depth trim";
    if (id >= 2 && i == 6) return "Tone trim";
    if (id >= 2 && i == 7) return "Decay trim";
    return names[i];
}
static bool info(Plugin p, uint32_t i, clap_param_info_t *t) {
    if (i >= PARAMS || !t) return false;
    *t = (clap_param_info_t){.id = i, .flags = CLAP_PARAM_IS_AUTOMATABLE,
        .min_value = 0, .max_value = 1, .default_value = i ? 0.5 : 1};
    strcpy(t->name, param_name(instance(p)->program, i));
    return true;
}
static bool get(Plugin p, clap_id id, double *v) {
    if (id >= PARAMS || !v) return false;
    *v = atomic_load_explicit(&instance(p)->values[id], memory_order_relaxed);
    return true;
}
static bool text(Plugin p, clap_id id, double v, char *s, uint32_t len) {
    if (id >= count(p) || !len || !s || !(v >= 0 && v <= 1)) return false;
    int n = snprintf(s, len, "%.4f", v);
    return n > 0 && (uint32_t)n < len;
}
static bool number(Plugin p, clap_id id, const char *s, double *v) {
    if (id >= count(p) || !s || !v) return false;
    char *end;
    double value = strtod(s, &end);
    if (end == s || *end || !(value >= 0 && value <= 1)) return false;
    *v = value;
    return true;
}

// One shared path for inactive host edits and sample-offset automation.
static void event(Instance *s, const clap_event_header_t *e, double *targets) {
    if (!e || e->space_id != CLAP_CORE_EVENT_SPACE_ID ||
        e->type != CLAP_EVENT_PARAM_VALUE || e->size < sizeof(clap_event_param_value_t)) return;
    const clap_event_param_value_t *x = (const void *)e;
    if (x->param_id >= PARAMS || !isfinite(x->value)) return;
    double v = fmin(1, fmax(0, x->value));
    atomic_store_explicit(&s->values[x->param_id], v, memory_order_relaxed);
    if (targets) targets[x->param_id] = v;
}

static void flush(Plugin p, const clap_input_events_t *in, const clap_output_events_t *out) {
    (void)out;
    uint32_t n = in ? in->size(in) : 0;
    for (uint32_t i = 0; i < n; ++i) event(instance(p), in->get(in, i), NULL);
}

static clap_process_status process(Plugin p, const clap_process_t *b) {
    Instance *s = instance(p);
    if (!s->running || !b || b->frames_count > s->max_frames ||
        b->audio_inputs_count != 1 || b->audio_outputs_count != 1 ||
        !b->audio_inputs || !b->audio_outputs ||
        b->audio_inputs->channel_count != 2 || b->audio_outputs->channel_count != 2)
        return CLAP_PROCESS_ERROR;
    float **in = b->audio_inputs->data32, **out = b->audio_outputs->data32;
    if (!in || !out || !in[0] || !in[1] || !out[0] || !out[1]) return CLAP_PROCESS_ERROR;
    b->audio_outputs->constant_mask = 0;
    double targets[PARAMS];
    for (unsigned j = 0; j < PARAMS; ++j) get(p, j, &targets[j]);
    const clap_input_events_t *es = b->in_events;
    uint32_t n = es ? es->size(es) : 0;
    // CLAP orders events by sample offset. Read each event once and never
    // consume out-of-block automation or reload eight atomics per sample.
    uint32_t frame = 0, k = 0;
    while (frame < b->frames_count) {
        const clap_event_header_t *e = k < n ? es->get(es, k++) : NULL;
        uint32_t end = e && e->time < b->frames_count ? e->time : b->frames_count;
        while (frame < end) {
            float y[2];
            fx_sample(s->dsp, in[0][frame], in[1][frame], targets, y);
            out[0][frame] = y[0];
            out[1][frame] = y[1];
            ++frame;
        }
        if (frame < b->frames_count) event(s, e, targets);
    }
    return CLAP_PROCESS_CONTINUE;
}

static uint32_t ports(Plugin p, bool in) { (void)p; (void)in; return 1; }
static bool port(Plugin p, uint32_t i, bool in, clap_audio_port_info_t *t) {
    (void)p;
    if (i || !t) return false;
    *t = (clap_audio_port_info_t){.id = 0, .flags = CLAP_AUDIO_PORT_IS_MAIN,
        .channel_count = 2, .port_type = CLAP_PORT_STEREO, .in_place_pair = 0};
    strcpy(t->name, in ? "Stereo In" : "Stereo Out");
    return true;
}

// Versioned little-endian binary64 values. No pointers, host padding,
// smoothing state or delay history. Validate every field before applying any.
enum { STATE_SIZE = 8 + PARAMS * 8 };
_Static_assert(sizeof(double) == 8, "requires 64-bit double");
static bool save(Plugin p, const clap_ostream_t *stream) {
    uint8_t bytes[STATE_SIZE] = {'E', 'C', 'O', '4', 1, instance(p)->program, PARAMS, 0};
    for (unsigned i = 0; i < PARAMS; ++i) {
        double v;
        uint64_t bits;
        get(p, i, &v);
        memcpy(&bits, &v, 8);
        for (unsigned j = 0; j < 8; ++j) bytes[8 + 8*i + j] = (uint8_t)(bits >> (8*j));
    }
    for (size_t i = 0; i < sizeof bytes;) {
        int64_t n = stream->write(stream, bytes + i, sizeof bytes - i);
        if (n <= 0 || (uint64_t)n > sizeof bytes - i) return false;
        i += (size_t)n;
    }
    return true;
}

static bool load(Plugin p, const clap_istream_t *stream) {
    uint8_t bytes[STATE_SIZE];
    for (size_t i = 0; i < sizeof bytes;) {
        int64_t n = stream->read(stream, bytes + i, sizeof bytes - i);
        if (n <= 0 || (uint64_t)n > sizeof bytes - i) return false;
        i += (size_t)n;
    }
    Instance *s = instance(p);
    const uint8_t header[] = {'E', 'C', 'O', '4', 1, s->program, PARAMS, 0};
    if (memcmp(bytes, header, sizeof header)) return false;
    double v[PARAMS];
    for (unsigned i = 0; i < PARAMS; ++i) {
        uint64_t bits = 0;
        for (unsigned j = 0; j < 8; ++j) bits |= (uint64_t)bytes[8 + 8*i + j] << (8*j);
        memcpy(&v[i], &bits, 8);
        if (!(v[i] >= 0 && v[i] <= 1)) return false;
    }
    for (unsigned i = 0; i < PARAMS; ++i)
        atomic_store_explicit(&s->values[i], v[i], memory_order_relaxed);
    const clap_host_t *h = s->host;
    const clap_host_params_t *hp = h->get_extension ? h->get_extension(h, CLAP_EXT_PARAMS) : NULL;
    if (hp && hp->rescan) hp->rescan(h, CLAP_PARAM_RESCAN_VALUES);
    return true;
}

static const void *ext(Plugin p, const char *id) {
    (void)p;
    static const clap_plugin_params_t params = {count, info, get, text, number, flush};
    static const clap_plugin_audio_ports_t io = {ports, port};
    static const clap_plugin_state_t state = {save, load};
    if (!strcmp(id, CLAP_EXT_PARAMS)) return &params;
    if (!strcmp(id, CLAP_EXT_AUDIO_PORTS)) return &io;
    if (!strcmp(id, CLAP_EXT_STATE)) return &state;
    return NULL;
}
static uint32_t total(const clap_plugin_factory_t *f) { (void)f; return PROGRAMS; }
static const clap_plugin_descriptor_t *descriptor(const clap_plugin_factory_t *f, uint32_t i) {
    return i < total(f) ? descs + i : NULL;
}
static Plugin create(const clap_plugin_factory_t *f, const clap_host_t *h, const char *id) {
    if (!h || !id || !clap_version_is_compatible(h->clap_version)) return NULL;
    for (unsigned i = 0; i < total(f); ++i) {
        if (strcmp(id, descs[i].id)) continue;
        Instance *s = calloc(1, sizeof *s);
        if (!s) return NULL;
        s->host = h;
        s->program = i;
        s->api = (clap_plugin_t){descs + i, s, init, destroy, activate, deactivate,
            start, stop, reset, process, ext, noop};
        for (int j = 0; j < PARAMS; ++j) atomic_init(&s->values[j], j ? 0.5 : 1);
        return &s->api;
    }
    return NULL;
}
static const void *factory(const char *id) {
    static const clap_plugin_factory_t f = {total, descriptor, create};
    return strcmp(id, CLAP_PLUGIN_FACTORY_ID) ? NULL : &f;
}
static bool entry_init(const char *path) { (void)path; return true; }
static void fini(void) {}
CLAP_EXPORT const clap_plugin_entry_t clap_entry = {CLAP_VERSION_INIT, entry_init, fini, factory};
