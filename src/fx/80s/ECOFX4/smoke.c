// Minimal host for the plugin produced by build.sh. Fail even with NDEBUG.
#include <clap/entry.h>
#include <clap/factory/plugin-factory.h>
#include <clap/ext/audio-ports.h>
#include <clap/ext/params.h>
#include <clap/ext/state.h>
#include <dlfcn.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(c) do { if (!(c)) { fprintf(stderr, "smoke.c:%d: %s\n", __LINE__, #c); exit(1); } } while (0)
static unsigned rescans;
static void rescan(const clap_host_t *host, clap_param_rescan_flags flags) {
    (void)host;
    CHECK(flags == CLAP_PARAM_RESCAN_VALUES);
    ++rescans;
}
static const void *extension(const clap_host_t *host, const char *id) {
    (void)host;
    static const clap_host_params_t params = {.rescan = rescan};
    return !strcmp(id, CLAP_EXT_PARAMS) ? &params : NULL;
}

typedef struct {
    uint8_t bytes[128];
    size_t pos, size;
} Stream;
static int64_t send_bytes(const clap_ostream_t *s, const void *b, uint64_t n) {
    Stream *t = s->ctx;
    if (n > 7) n = 7;
    if (n > sizeof t->bytes - t->size) return -1;
    memcpy(t->bytes + t->size, b, n);
    t->size += n;
    return n;
}
static int64_t recv_bytes(const clap_istream_t *s, void *b, uint64_t n) {
    Stream *t = s->ctx;
    if (n > 5) n = 5;
    if (n > t->size - t->pos) n = t->size - t->pos;
    memcpy(b, t->bytes + t->pos, n);
    t->pos += n;
    return n;
}

static uint32_t nevents(const clap_input_events_t *es) { (void)es; return 1; }
static const clap_event_header_t *event(const clap_input_events_t *es, uint32_t idx) {
    CHECK(idx == 0);
    return es->ctx;
}

static void check_state(const clap_plugin_t *p, const clap_plugin_params_t *params,
                        const clap_input_events_t *events) {
    const clap_plugin_state_t *state = p->get_extension(p, CLAP_EXT_STATE);
    Stream t = {0};
    const clap_ostream_t out = {&t, send_bytes};
    const clap_istream_t in = {&t, recv_bytes};
    CHECK(state && state->save(p, &out) && t.size == 72);
    unsigned before = rescans;
    double v;
    clap_event_param_value_t *ev = events->ctx;
    ev->value = 0;
    params->flush(p, events, NULL);
    CHECK(params->get_value(p, 0, &v) && v == 0);
    --t.size;
    CHECK(!state->load(p, &in));
    ++t.size;
    t.pos = 0;
    t.bytes[5] ^= 1; // another architecture
    CHECK(!state->load(p, &in));
    t.bytes[5] ^= 1;
    t.pos = 0;
    t.bytes[t.size - 1] ^= 0x80; // negative last control
    CHECK(!state->load(p, &in));
    CHECK(rescans == before && params->get_value(p, 0, &v) && v == 0);
    t.bytes[t.size - 1] ^= 0x80;
    t.pos = 0;
    CHECK(state->load(p, &in));
    CHECK(rescans == before + 1 && params->get_value(p, 0, &v) && v == 0.78);
}

static void check_program(const clap_plugin_t *p) {
    CHECK(p && p->init(p));
    const clap_plugin_params_t *params = p->get_extension(p, CLAP_EXT_PARAMS);
    const clap_plugin_audio_ports_t *io = p->get_extension(p, CLAP_EXT_AUDIO_PORTS);
    CHECK(params && params->count(p) == 8 && io && !p->get_extension(p, "unknown"));
    for (int in = 0; in < 2; ++in) {
        clap_audio_port_info_t port;
        CHECK(io->count(p, in) == 1 && io->get(p, 0, in, &port));
        CHECK(port.channel_count == 2 && port.in_place_pair == 0 && !io->get(p, 1, in, &port));
    }
    clap_param_info_t info;
    double value;
    char text[32];
    for (unsigned i = 0; i < 8; ++i) {
        CHECK(params->get_info(p, i, &info) && info.id == i && *info.name);
        CHECK(params->get_value(p, i, &value) && value == info.default_value);
        CHECK(params->value_to_text(p, i, value, text, sizeof text));
        CHECK(params->text_to_value(p, i, text, &value) && value == info.default_value);
    }
    CHECK(!params->get_info(p, 8, &info) && !params->get_value(p, 8, &value));
    CHECK(!params->text_to_value(p, 0, "nan", &value));
    CHECK(!params->text_to_value(p, 0, "0.5?", &value));
    CHECK(!params->value_to_text(p, 0, 0.5, text, 3));

    clap_event_param_value_t ev = {
        .header = {.size = sizeof(ev), .type = CLAP_EVENT_PARAM_VALUE},
        .param_id = 0, .value = 0, .note_id = -1, .port_index = -1, .channel = -1, .key = -1
    };
    clap_input_events_t events = {&ev, nevents, event};
    params->flush(p, &events, NULL);
    ev.value = NAN;
    params->flush(p, &events, NULL);
    CHECK(params->get_value(p, 0, &value) && value == 0);
    CHECK(!p->start_processing(p) && !p->activate(p, NAN, 1, 128));
    CHECK(!p->activate(p, 48000, 129, 128) && !p->activate(p, 4000, 1, 128));
    CHECK(p->activate(p, 48000, 1, 128) && p->start_processing(p));
    CHECK(!p->activate(p, 48000, 1, 128));

    float l[128], r[128], left[128], right[128];
    float *lr[] = {l, r}, *result[] = {left, right};
    clap_audio_buffer_t input = {.data32 = lr, .channel_count = 2};
    clap_audio_buffer_t output = {.data32 = result, .channel_count = 2, .constant_mask = 3};
    clap_process_t block = {.audio_inputs = &input, .audio_outputs = &output,
        .audio_inputs_count = 1, .audio_outputs_count = 1, .frames_count = 129, .in_events = &events};
    CHECK(p->process(p, &block) == CLAP_PROCESS_ERROR);
    block.frames_count = 127;
    lr[1] = NULL;
    CHECK(p->process(p, &block) == CLAP_PROCESS_ERROR);
    lr[1] = r;
    for (unsigned i = 0; i < 128; ++i) { l[i] = 0.2f; r[i] = -0.15f; }
    ev.header.time = 30;
    ev.value = 0.78;
    CHECK(p->process(p, &block) == CLAP_PROCESS_CONTINUE && output.constant_mask == 0);
    for (unsigned i = 0; i < 30; ++i) CHECK(left[i] == l[i] && right[i] == r[i]);
    CHECK(left[30] != l[30] || right[30] != r[30]);
    CHECK(params->get_value(p, 0, &value) && value == 0.78);
    ev.header.time = block.frames_count;
    ev.value = 0;
    CHECK(p->process(p, &block) == CLAP_PROCESS_CONTINUE);
    CHECK(params->get_value(p, 0, &value) && value == 0.78);

    block.frames_count = 128;
    block.in_events = NULL;
    block.audio_outputs = &input; // in-place impulse after reset
    memset(l, 0, sizeof l);
    memset(r, 0, sizeof r);
    p->reset(p);
    CHECK(p->process(p, &block) == CLAP_PROCESS_CONTINUE);
    for (unsigned i = 0; i < 128; ++i) CHECK(l[i] == 0 && r[i] == 0);
    l[0] = 0.3f;
    r[0] = -0.1f;
    double energy = 0;
    for (int k = 0; k < 120; ++k) {
        CHECK(p->process(p, &block) == CLAP_PROCESS_CONTINUE);
        for (int j = 0; j < 128; ++j) {
            CHECK(isfinite(l[j]) && isfinite(r[j]));
            if (k) energy += l[j] * l[j] + r[j] * r[j];
            l[j] = r[j] = 0;
        }
    }
    CHECK(energy > 0 && isfinite(energy));
    p->stop_processing(p);
    p->deactivate(p);
    check_state(p, params, &events);
    CHECK(p->activate(p, 192000, 1, 128) && p->start_processing(p));
    CHECK(p->process(p, &block) == CLAP_PROCESS_CONTINUE);
    p->stop_processing(p);
    p->deactivate(p);
    printf("%s passed • tail energy %.8f\n", p->desc->name, energy);
    p->destroy(p);
}

int main(int argc, char **argv) {
    CHECK(argc == 2);
    void *h = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
    if (!h) { fprintf(stderr, "%s\n", dlerror()); return 1; }
    const clap_plugin_entry_t *e = dlsym(h, "clap_entry");
    CHECK(e && clap_version_is_compatible(e->clap_version) && e->init(argv[1]));
    const clap_plugin_factory_t *f = e->get_factory(CLAP_PLUGIN_FACTORY_ID);
    CHECK(f && f->get_plugin_count(f) == 4 && !f->get_plugin_descriptor(f, 4));
    clap_host_t host = {.name = "Test host", .version = "1", .get_extension = extension};
    CHECK(!f->create_plugin(f, &host, f->get_plugin_descriptor(f, 0)->id));
    host.clap_version = CLAP_VERSION;
    CHECK(!f->create_plugin(f, &host, "unknown"));
    for (unsigned i = 0; i < 4; ++i) {
        const clap_plugin_descriptor_t *d = f->get_plugin_descriptor(f, i);
        CHECK(d && *d->id);
        check_program(f->create_plugin(f, &host, d->id));
    }
    e->deinit();
    CHECK(!dlclose(h));
    return 0;
}
