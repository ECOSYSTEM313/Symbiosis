/* Additional Lab blocks for filters, percussive envelopes and clocked CV. */
static inline float sym_bend(float rate, float hz) {
    float x = sym_clip(hz/rate,0.00002f,0.49f)*0.5f;
    return sym_sin(x)/sym_sin(x+0.25f);
}
static inline float sym_ring(SymCell *c, float rate, float x, float hz, float ms) {
    float g = sym_bend(rate,hz);
    float k = sym_min(2,2198.8f/(sym_max(10,hz)*sym_max(1,ms)));
    float v1 = (c->a+g*(x-c->b))/(1+g*(g+k));
    float v2 = c->b+g*v1;
    c->a = 2*v1-c->a;
    c->b = 2*v2-c->b;
    return v1*sym_sqrt(k);
}
static inline float sym_pole(float *z, float x, float f) {
    float w = (x-*z)*f;
    float v = w+*z;
    *z = v+w;
    return v;
}
static inline float sym_ladder(SymCell *c, float rate, float x, float hz, float res) {
    float g = sym_bend(rate,hz), d=1/(1+g), f=g*d;
    float k = 4.1f*sym_clip(res,0,1.05f);
    float rest = (((c->a*f+c->b)*f+c->c)*f+c->d)*d;
    float v = sym_tanh((x*(1+k*0.5f)-k*rest)/(1+k*f*f*f*f));
    v = sym_pole(&c->a,v,f);
    v = sym_pole(&c->b,v,f);
    v = sym_pole(&c->c,v,f);
    return sym_pole(&c->d,v,f);
}
static inline float sym_lowgate(SymCell *c, float rate, float x, float level, float ms) {
    float goal = sym_clip(level,0,1);
    float near = goal>c->a ? sym_fall(12,rate) : sym_fall(ms*2,rate)*(0.3f+2*c->a);
    c->a = sym_mix(c->a,goal,sym_min(1,near));
    float g = sym_bend(rate,30*sym_exp2(c->a*9.3f)), f = g/(1+g);
    return sym_pole(&c->c,sym_pole(&c->b,x,f),f)*c->a;
}
static inline float sym_sync(SymCell *c, float rate, float pitch, float base) {
    float dt=sym_clip(sym_hz(pitch)/rate,1e-7f,0.49f);
    float clock=sym_clip(sym_hz(base)/rate,1e-7f,0.49f);
    float held=c->c, bend=0;
    c->a+=dt;
    c->b+=clock;
    if(c->b>=1) {
        c->b-=1;
        float ago=sym_min(1,c->b/clock), phase=c->a-dt*ago;
        if(phase>=1) {
            phase-=1;
            float since=sym_min(1,ago+phase/dt);
            held-=since*since;
            bend+=(1-since)*(1-since);
        }
        held-=phase*ago*ago;
        bend+=phase*(1-ago)*(1-ago);
        c->a=dt*ago;
    } else if(c->a>=1) {
        c->a-=1;
        float ago=sym_min(1,c->a/dt);
        held-=ago*ago;
        bend+=(1-ago)*(1-ago);
    }
    c->c=2*c->a-1+bend;
    return held;
}
static inline float sym_ms(float time, float rate) {
    return sym_round(sym_clip(time,0,10000)*(rate/1000));
}
static inline float sym_burst(SymCell *c, float rate, float gate, float count, float gap, float width) {
    if (sym_rise(c,gate)) {
        c->b=sym_round(sym_clip(count,1,32));
        c->c=0;
        c->d=sym_max(2,sym_ms(gap,rate));
        c->e=sym_clip(sym_ms(width,rate),1,c->d-1);
    }
    if (c->b<=0) return 0;
    float high=c->c<c->e;
    c->c+=1;
    if (c->c>=c->d) { c->b-=1; c->c=0; }
    return high;
}
static inline float sym_drop(SymCell *c, float rate, float gate, float ms, float hold, float curve) {
    if (sym_rise(c,gate)) {
        c->b=sym_ms(hold,rate);
        c->c=c->d=sym_max(1,sym_ms(ms,rate));
        c->e=sym_clip(curve,0.125f,8);
    }
    if (c->b>0) { c->b-=1; return 1; }
    if (c->c<=0) return 0;
    float left=c->c/c->d;
    c->c-=1;
    return c->e==2 ? left*left : c->e==1 ? left : sym_exp2(c->e*sym_log2(left));
}
static inline float sym_beat(SymCell *c, float rate, float beats) {
    /* Free-running 120 BPM for standalone devices. Carry fractional error. */
    float phase=c->a, inc=2/(rate*sym_max(0.01f,beats))-c->b;
    float next=phase+inc;
    c->b=(next-phase)-inc;
    c->a=sym_wrap(next);
    return phase;
}
static inline float sym_euclid(SymCell *c, float gate, float hits, float length, float offset) {
    if (sym_rise(c,gate)) {
        int n=(int)sym_floor(sym_clip(length,1,64));
        c->b=c->c==0 ? 0 : ((int)c->b+1)%n;
        c->c=1;
        int place=((int)c->b+(int)sym_floor(sym_clip(offset,-64,64))+64*n)%n;
        int many=(int)sym_floor(sym_clip(hits,0,(float)n));
        c->d=(place*many)%n<many;
    }
    return gate>0.5f ? c->d : 0;
}
static inline float sym_steps(SymCell *c, float gate, float a, float b, float d, float e) {
    if (sym_rise(c,gate)) {
        int i = c->c==0 ? 0 : ((int)c->b+1)%16;
        c->c=1; c->b=(float)i;
        float words[4]={a,b,d,e};
        int divisors[4]={1000,100,10,1};
        int v=(int)sym_round(sym_clip(words[i/4],0,9999))/divisors[i%4]%10;
        c->d=v==0 ? 0 : v==1 ? 0.7f : 1;
    }
    return gate>0.5f ? c->d : 0;
}
static inline float sym_swingphase(float phase,float pairs,float amount) {
    float n=sym_round(sym_clip(pairs,1,16)), p=sym_wrap(phase)*n, u=sym_wrap(p);
    float split=0.5f+0.45f*sym_clip(amount,-1,1);
    float bent=u<split ? 0.5f*u/split : 0.5f+0.5f*(u-split)/(1-split);
    return (sym_floor(p)+bent)/n;
}
static inline float sym_stutter(float phase,float steps,float repeats,float reverse) {
    float n=sym_round(sym_clip(steps,1,32)), count=sym_round(sym_clip(repeats,1,16));
    float p=sym_wrap(sym_wrap(phase)*n)*count;
    return reverse>=0.5f && ((int)sym_floor(p)&1) ? 1-sym_wrap(p) : sym_wrap(p);
}
static inline float sym_spreadcv(float input,float spread,float offset,float bias) {
    return input+bias+sym_clip(spread,-1,1)*offset;
}
static inline float sym_compand(float sample,float curve,float law) {
    float x=sym_abs(sample), strength=sym_min(1,sym_abs(curve)), y;
    if(x==0 || x>=1 || strength<0.0001f) return sample;
    if(law<0.5f) {
        float k=8*strength, mu=sym_exp2(k)-1;
        y=curve<0 ? (sym_exp2(x*k)-1)/mu : sym_log2(1+mu*x)/k;
    } else {
        float ln_a=4.472780998f*strength, a=sym_exp2(ln_a*1.44269504f), norm=1+ln_a;
        if(curve<0) {
            float v=x*norm;
            y=v<1 ? v/a : sym_exp2((v-norm)*1.44269504f);
        } else {
            float v=a*x;
            y=(v<1 ? v : 1+sym_log2(v)*0.69314718f)/norm;
        }
    }
    return sample<0 ? -y : y;
}
