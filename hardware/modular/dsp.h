/* Portable scalar lowering for the Lab register program. No heap, libm or globals.
   The phase, tuning and filter equations follow src/protein/run.zig. */
#include <stdint.h>

typedef struct { float l, r; } SymPair;
typedef struct {
    float a, b, c;
#ifdef SYM_EXTENDED
    float d, e;
#endif
    uint32_t seed;
} SymCell;
typedef struct {
    float rate, envelope;
    SymCell cells[SYM_CELLS][2];
} SymDevice;

static inline SymPair sym_pair(float l, float r) { SymPair v = {l, r}; return v; }
static inline SymPair sym_both(float x) { return sym_pair(x, x); }
static inline float sym_min(float a, float b) { return a < b ? a : b; }
static inline float sym_max(float a, float b) { return a > b ? a : b; }
static inline float sym_abs(float x) { return x < 0 ? -x : x; }
static inline float sym_clip(float x, float lo, float hi) { return sym_max(lo, sym_min(hi, x)); }
static inline float sym_div(float x, float y) { return sym_abs(y) < 1e-9f ? 0 : x / y; }
static inline float sym_clean(float x) { return x < 1e20f && x > -1e20f ? x : 0; }
static inline float sym_floor(float x) {
    if (!(sym_abs(x) < 8388608.f)) return sym_clean(x);
    int n = (int)x;
    return (float)(n - (n > x));
}
static inline float sym_wrap(float x) { return x - sym_floor(x); }
static inline float sym_round(float x) { return x < 0 ? -sym_floor(0.5f-x) : sym_floor(x+0.5f); }
static inline float sym_mix(float x, float y, float amount) { return x + (y-x)*amount; }
static inline float sym_exp2(float x) {
    x = sym_clip(x, -60, 60);
    float n = sym_floor(x), f = x - n;
    uint32_t bits = (uint32_t)((int)n + 127) << 23;
    float scale;
    __builtin_memcpy(&scale, &bits, 4);
    return scale*(1+f*(0.69314718f+f*(0.24022651f+f*(0.05550411f+f*(0.00961813f+f*(0.00133336f+f*0.00016907f))))));
}
static inline float sym_log2(float x) {
    x = sym_max(1e-6f, sym_clean(x));
    uint32_t bits;
    __builtin_memcpy(&bits, &x, 4);
    int n = (int)(bits >> 23) - 127;
    bits = (bits & 0x7fffffu) | 0x3f800000u;
    __builtin_memcpy(&x, &bits, 4);
    float t = (x-1)/(x+1), q = t*t;
    return n + 2.885390082f*t*(1+q*(1.f/3+q*(1.f/5+q*(1.f/7+q*(1.f/9+q/11)))));
}
static inline float sym_sqrt(float x) {
    if (!(x > 0)) return 0;
    uint32_t bits;
    __builtin_memcpy(&bits, &x, 4);
    bits = (bits >> 1) + 0x1fc00000u;
    float y;
    __builtin_memcpy(&y, &bits, 4);
    for (int i=0; i<3; i++) y = 0.5f*(y+x/y);
    return y;
}
static inline float sym_sin(float phase) {
    float t = phase - sym_round(phase);
    float u = (sym_abs(t)>0.25f ? (t<0 ? -0.5f : 0.5f)-t : t)*6.283185307f;
    float q = u*u;
    return u*(1+q*(-0.16666667f+q*(0.0083333310f+q*(-0.00019840874f+q*0.0000027525562f))));
}
static inline float sym_tanh(float x) {
    float e = sym_exp2(sym_clip(x,-9,9)*2.885390082f);
    return sym_abs(x)<0.01f ? x : (e-1)/(e+1);
}
static inline float sym_fold(float x) { return 1-sym_abs(4*sym_wrap((x+1)*0.25f)-2); }
static inline float sym_hz(float x) { return 261.625565f*sym_exp2(sym_clip(x,-12,7)); }
static inline float sym_crush(float x, float bits) {
    float n = sym_exp2(sym_clip(bits,1,16)-1);
    return sym_round(x*n)/n;
}
static inline float sym_saw_at(float t, float dt) {
    float v = 2*t-1;
    if (t < dt) { float u = t/dt-1; return v+u*u; }
    if (t > 1-dt) { float u = (t-1)/dt+1; return v-u*u; }
    return v;
}
enum { SYM_SINE, SYM_SAW, SYM_PULSE, SYM_TRI, SYM_LFO };
static inline float sym_osc(SymCell *c, float rate, int kind, float pitch, float b) {
    float dt = kind == SYM_LFO ? pitch/rate : sym_hz(pitch)/rate;
    if (kind != SYM_LFO && kind != SYM_SINE) dt = sym_clip(dt,1e-7f,0.49f);
    float phase = c->a;
    c->a = sym_wrap(phase+dt);
    if (kind == SYM_SINE || kind == SYM_LFO) return sym_sin(phase+b);
    if (kind == SYM_TRI) return 1-sym_abs(4*phase-2);
    float saw = sym_saw_at(phase,dt);
    if (kind == SYM_SAW) return saw;
    float w = sym_clip(b,0.02f,0.98f);
    return saw - sym_saw_at(sym_wrap(phase+1-w),dt) + 1-2*w;
}
enum { SYM_LOW1, SYM_HIGH1, SYM_LOW, SYM_HIGH, SYM_BAND, SYM_NOTCH };
static inline float sym_filter(SymCell *c, float rate, int kind, float x, float hz, float resonance) {
    float f = sym_clip(hz/rate,0.00002f,0.49f)*0.5f;
    float g = sym_sin(f)/sym_sin(f+0.25f);
    if (kind <= SYM_HIGH1) {
        float w = (x-c->a)*g/(1+g), low = w+c->a;
        c->a = low+w;
        return kind == SYM_LOW1 ? low : x-low;
    }
    float k = 2-1.96f*sym_clip(resonance,0,1);
    float v1 = (c->a+g*(x-c->b))/(1+g*(g+k));
    float v2 = c->b+g*v1;
    c->a = 2*v1-c->a;
    c->b = 2*v2-c->b;
    if (kind == SYM_LOW) return v2;
    if (kind == SYM_BAND) return k*v1;
    return kind == SYM_HIGH ? x-k*v1-v2 : x-k*v1;
}
static inline int sym_rise(SymCell *c, float gate) {
    int rise = gate>0.5f && c->a==0;
    c->a = gate>0.5f;
    return rise;
}
static inline float sym_last(SymCell *c, float x) { float v=c->a; c->a=x; return v; }
static inline float sym_ramp(SymCell *c, float rate, float hz, float gate) {
    if (sym_rise(c,gate)) c->b=0;
    float value=c->b;
    c->b=sym_wrap(value+hz/rate);
    return value;
}
static inline float sym_fall(float ms, float rate) { return 1-sym_exp2(-9965.8f/(sym_max(0.05f,ms)*rate)); }
static inline float sym_decay(SymCell *c, float rate, float gate, float ms) {
    if (sym_rise(c,gate)) c->b=1;
    float value=c->b;
    c->b = value < 1e-6f ? 0 : value*(1-sym_fall(ms,rate));
    return value;
}
static inline float sym_env(SymCell *c, float rate, float gate, float a, float d, float s, float r) {
    if (sym_rise(c,gate)) c->c=1;
    if (gate<=0.5f) c->c=0;
    if (c->c==1) {
        c->b+=1000/(sym_max(0.1f,a)*rate);
        if (c->b>=1) { c->b=1; c->c=2; }
    } else if (c->c==2) c->b=sym_mix(c->b,sym_clip(s,0,1),sym_fall(d,rate));
    else c->b-=c->b*sym_fall(r,rate);
    if (c->b<1e-6f) c->b=0;
    return c->b;
}
static inline float sym_slope(SymCell *c, float rate, float gate, float rise, float down, float loop) {
    if (sym_rise(c,gate)) c->c=1;
    c->b += (c->c ? 1.f : -1.f)*1000/(rate*sym_max(0.05f,c->c ? rise : down));
    if (c->b>=1) c->c=0;
    if (c->b<=0) c->c=loop>0.5f;
    return c->b=sym_clip(c->b,0,1);
}
static inline float sym_noise(SymCell *c) {
    uint32_t x=c->seed;
    x ^= x<<13; x ^= x>>17; x ^= x<<5;
    c->seed=x;
    return (float)(int32_t)x/2147483648.f;
}
static inline float sym_hold(SymCell *c, float x, float gate) {
    if (sym_rise(c,gate)) c->b=x;
    return c->b;
}
static inline float sym_random(SymCell *c, float gate) {
    if (sym_rise(c,gate)) c->b=sym_noise(c);
    return c->b;
}
static inline float sym_slew(SymCell *c, float rate, float x, float ms) {
    return c->a=sym_mix(c->a,x,sym_fall(ms,rate));
}
static inline float sym_follow(SymCell *c, float rate, float x, float ms) {
    return c->a=sym_mix(c->a,x,x>c->a ? 0.05f : sym_fall(ms*3,rate));
}
static inline float sym_thin(SymCell *c, float rate, float x, float hz) {
    c->a += sym_max(0,hz/rate);
    if (c->a>=1) c->b=x;
    c->a=sym_wrap(c->a);
    return c->b;
}
static inline float sym_pick(float which, float a, float b, float c, float d) {
    float n=sym_floor(which+0.0001f);
    return n<1 ? a : n<2 ? b : n<3 ? c : d;
}
static inline void sym_init(SymDevice *d, float sample_rate) {
    d->rate = sample_rate>=8000 && sample_rate<=384000 ? sample_rate : 48000;
    d->envelope=0;
    for (unsigned i=0;i<SYM_CELLS;i++) for (unsigned j=0;j<2;j++) {
        SymCell *c=&d->cells[i][j];
        c->a=c->b=c->c=0;
#ifdef SYM_EXTENDED
        c->d=c->e=0;
#endif
        c->seed=(0x9e3779b9u ^ (i*2+j)*0x85ebca6bu) | 1u;
    }
}
static inline int sym_active(const SymDevice *d) { return d->envelope>0; }
