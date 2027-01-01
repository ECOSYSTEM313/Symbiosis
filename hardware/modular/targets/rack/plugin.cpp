// One module definition shared by the Rack SDK and the 4ms Rack adaptor.
#include <rack.hpp>
#include "sym_device.h"
#include <cmath>
using namespace rack;

Plugin *pluginInstance;
struct LabModule : Module {
    enum { PITCH, GATE, LEFT, RIGHT, INPUTS };
    SymDevice state;
    float lastRate = 0;
    bool high = false;
    LabModule() {
        config(4, INPUTS, 2, 0);
        for (int i=0; i<4; ++i)
            configParam(i, 0, 1, sym_control_defaults[i], sym_control_names[i]);
        configInput(PITCH, "Pitch (V/oct)");
        configInput(GATE, "Gate");
        configInput(LEFT, "Left");
        configInput(RIGHT, "Right");
        configOutput(0, "Left");
        configOutput(1, "Right");
        if (!SYM_KIND_VOICE && !SYM_KIND_CONTROL) {
            configBypass(LEFT, 0);
            configBypass(RIGHT, 1);
        }
    }
    void process(const ProcessArgs &args) override {
        if (lastRate != args.sampleRate) {
            lastRate = args.sampleRate;
            sym_init(&state, lastRate);
        }
        float k[4];
        for (int i=0; i<4; ++i) k[i] = params[i].getValue();
        const float hz = sym_hz(inputs[PITCH].getVoltage());
        const float gate = inputs[GATE].getNormalVoltage(SYM_KIND_VOICE ? 10.f : 0.f);
        if (gate >= 1.f) high = true;
        else if (gate <= 0.1f) high = false;
        float x = inputs[LEFT].getVoltage();
        float y = inputs[RIGHT].getNormalVoltage(x);
        float l, r;
        sym_process(&state, k, hz, high, x*0.2f, y*0.2f, &l, &r);
        outputs[0].setVoltage(5.f*l);
        outputs[1].setVoltage(5.f*r);
    }
};

struct LabWidget : ModuleWidget {
    explicit LabWidget(LabModule *m) {
        setModule(m);
        setPanel(createPanel(asset::plugin(pluginInstance, "res/Panel.svg")));
        for (int i=0; i<4; ++i) {
            const float x = (i%2) ? 132.f : 48.f;
            addParam(createParamCentered<RoundBlackKnob>(Vec(x, i<2 ? 77.f : 160.f), m, i));
            if (i<2 || !SYM_KIND_VOICE)
                addInput(createInputCentered<PJ301MPort>(Vec(x, i<2 ? 238.f : 288.f), m, i));
        }
        for (int i=0; i<2; ++i)
            addOutput(createOutputCentered<PJ301MPort>(Vec(i ? 132.f : 48.f, 343.f), m, i));
    }
};

void init(Plugin *p) {
    pluginInstance = p;
    p->addModel(createModel<LabModule, LabWidget>("LabDevice"));
}
