// Max owns the object lifetime. Keep all mutable DSP state in this instance.
#include "processor.h"
#include <cstdio>
#include "ext.h"
#include "ext_obex.h"
#include "z_dsp.h"

struct External {
    t_pxobject msp;
    Processor processor;
};

static t_class *deviceClass;

static void perform(t_object *object, t_object *, double **ins, long, double **outs,
                    long, long frames, long, void *) {
    auto *x = reinterpret_cast<External *>(object);
    if (x->msp.z_disabled) {
        for (long i = 0; i < frames; ++i) outs[0][i] = outs[1][i] = 0;
        return;
    }
    x->processor.render(ins, outs, frames);
}

static void configure(External *x, t_object *chain, short *count, double rate, long, long) {
    x->processor.setup(rate, count);
    dsp_add64(chain, reinterpret_cast<t_object *>(x), perform, 0, nullptr);
}

static void assist(External *, void *, long direction, long index, char *text) {
    const char *label = direction == ASSIST_INLET && index >= 0 && index < kInputs
        ? kLabels[index] : index == 0 ? "Left" : "Right";
    std::snprintf(text, 512, "(signal) %s", label);
}

static void *create() {
    auto *x = static_cast<External *>(object_alloc(deviceClass));
    if (!x) return nullptr;
    dsp_setup(&x->msp, kInputs);
    x->msp.z_misc |= Z_NO_INPLACE;
    outlet_new(x, "signal"); // right first
    outlet_new(x, "signal");
    return x;
}

extern "C" void C74_EXPORT ext_main(void *) {
    deviceClass = class_new(kName, (method)create, (method)dsp_free, sizeof(External), nullptr, 0);
    class_addmethod(deviceClass, (method)configure, "dsp64", A_CANT, 0);
    class_addmethod(deviceClass, (method)assist, "assist", A_CANT, 0);
    class_dspinit(deviceClass);
    class_register(CLASS_BOX, deviceClass);
}
