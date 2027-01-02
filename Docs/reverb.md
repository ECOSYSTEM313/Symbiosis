# **MEGA Space — Reverb Research & Native Zig DSP Architecture**

[View the native reverb panels in Symbiosis](EffectPanels.md#reverbs)

This engineering notebook explores how room geometry, delay networks, convolution and vibrating surfaces shape a reverb. The MEGA names, factory patch ideas, folder layout and inline Zig examples are design proposals. The linked Symbiosis panels identify devices you can use today.

Start with [Temple R01](EffectPanels.md#reverb). Raise `PRE MS` to separate the attack from the room. Change `EARLY` to hear the reflections that follow. For a longer tail, switch to [Basin R03](EffectPanels.md#great_basin) and shorten `HIGH S` while keeping `LOW S` fixed. Listen for the high frequencies to fade first.

## **1. Master reverb engine collection**

| Native engine       | Architecture                        | Application            |
| ------------------- | ----------------------------------- | ---------------------- |
| MEGA Room           | Early reflections and diffuse tail  | Mixing                 |
| MEGA Hall           | Modulated feedback delay network    | Synths, orchestral     |
| MEGA Chamber        | Dense acoustic reflections          | Vocals, percussion     |
| MEGA Plate          | Modal and dispersive modeling       | Drums, vocals          |
| MEGA Spring         | Dispersive waveguides               | Dub, guitar, acid      |
| MEGA Vintage        | Quantized, modulated delay networks | Classic digital reverb |
| MEGA Nonlinear      | Gated and reverse envelopes         | Electro, drums         |
| MEGA Convolution    | Partitioned FFT convolution         | Real acoustic spaces   |
| MEGA Shimmer        | Pitch-shifting feedback             | Ambient, cinematic     |
| MEGA Infinite       | Near-lossless feedback networks     | Drones, textures       |
| MEGA Grain Space    | Granular reverberation              | Experimental synthesis |
| MEGA Spectral Space | Frequency-domain reverberation      | Sound design           |
| MEGA Resonant Space | Tuned resonator networks            | Harmonic textures      |
| MEGA Geometry       | Procedural acoustic environments    | Spatial audio          |
| MEGA Immersive      | Multichannel and binaural rendering | Surround, headphones   |
| MEGA Reverb Lab     | User-programmable reverb networks   | Modular sound design   |

These sixteen design studies share a small set of primitives. Fractional delays determine when reflections arrive. Allpasses change echo density. Filters inside a feedback loop determine how quickly each frequency dies away.

# **Part I — Reverb signal paths**

## **2. Modern reverb architectures**

Use a short, isolated hit at a consistent level. Record the wet output with a long enough window for the tail to decay. Compare arrival time, energy by frequency and the distribution of energy between channels.

| Study | Design variation | What to measure |
|---|---|---|
| Echo and reverb | Place the echo before the tank, after it, or on a parallel return. | Check whether each repeat excites a new tail. Two linear time-invariant mono stages in series commute, so introduce modulation, saturation or different dry paths to test order-dependent behavior. |
| Decay shaping | Compare a high shelf on the output with a high-frequency cut inside the loop. | Fit separate early and late decay slopes in each octave. |
| Digital coloration | Change bandwidth, delay resolution and modulation independently. | Compare spectral loss on the first reflection and the late field. |
| Convolution | Keep the onset fixed while crossfading between late responses. | Check continuity, gain and phase cancellation through the transition. |
| Coupled delay networks | Spread the delay lengths and change the mixing matrix. | Track the transition from isolated repeats to a dense field. |
| Nonlinear envelope | Move energy toward the end of a finite reflection pattern. | Measure the buildup, plateau and release with separate hits, then repeat with overlapping hits. |

Further reading on design approaches — [Echo routing guide](https://val-media-offload.s3.amazonaws.com/wp-content/uploads/2025/11/19234817/ValhallaFutureVerb-User-Guide-v1.2.pdf#page=19) · [Decay shaping](https://www.fabfilter.com/products/pro-r-2-reverb-plug-in) · [Digital coloration](https://valhalladsp.com/shop/reverb/valhalla-vintage-verb/) · [Time-varying convolution](https://www.liquidsonics.com/software/seventh-heaven/) · [Feedback networks](https://valhalladsp.com/shop/reverb/valhalla-supermassive/) · [Spatial envelopes](https://www.eventideaudio.com/plug-ins/blackhole/).

## **3. Additional research targets**

| Experiment | Native starting point | Extension to investigate |
|---|---|---|
| Surface absorption | [Rev](EffectPanels.md#rev) | Change one material at a time while preserving dimensions. Compare first arrivals and band decay. |
| Frequency-dependent tail | [Basin R03](EffectPanels.md#great_basin) | Compare crossover locations and listen for abrupt changes in decay near the boundaries. |
| Source and receiver | [Chamber R11](EffectPanels.md#chamber) | Hold the speaker choice fixed while changing distance. Compare early-to-late energy ratios. |
| Measured response | [Fossil R07](EffectPanels.md#fossil) | Compare a short chamber impulse with a longer hall response. Log sample rate, gain, channels and capture position. |
| Pitch and sustain | [Glass Nave 80](EffectPanels.md#glass_nave80) | Feed a chord, wait for the attack to settle, then engage `HOLD`. Check how the spectrum changes over time. |
| Time-shaped field | [Cut Bloom 80](EffectPanels.md#cut_bloom80) | Compare Reverse and Reverse 2 at the same duration. Inspect the left and right buildup separately. |
| Spectral storage | [Freeze R09](EffectPanels.md#spectral_freeze) | Compare `BLUR` and `DRIFT` on the same held sound. Track peak motion and spectral width. |
| Spatial projection | [Sapphire R10](EffectPanels.md#sapphire) | Move the source in azimuth and elevation. Check the headphone image and mono fold. |

Other studies can combine a dynamic plate, resonators tuned to the input, granular motion, tempo-synchronized envelopes, ducking or a second independently controlled tank. Match the output level before comparing variants.

# **Part II — Physical and digital reverb designs**

## **4. Historical reverberation mechanisms**

**Suspended plate.** A driver excites bending waves in a sheet. The plate dimensions, thickness and material set the mode frequencies. The driver and pickup positions weight those modes. On [Glacier R05](EffectPanels.md#frozen_lake), move a pickup first, then change thickness and compare the resonances.

**Spring tank.** An input transducer launches dispersive waves. Different transit times at different frequencies give the first reflection its chirp. Compare two short lines with a longer coupled pair. On [Spring R06](EffectPanels.md#hot_spring), change `TENSION` and use the Kick input to test the attack.

**Echo chamber.** A loudspeaker and microphones couple through a room. Treat the speaker response, geometry, surface loss and receiver position as separate parameters. A direct path and first-order images give an initial model. Higher orders need further reflection paths or a diffuse tail.

**Digital tank.** Bandwidth limits, memory size, arithmetic precision and modulation all affect the tail. In [Cistern R04](EffectPanels.md#cistern), compare `ERA` choices with decay time fixed. When testing a prototype, vary the input filter, recirculating filter and output quantizer separately.

### **Master hardware development inventory**

| Design | Component or algorithm to vary | Verification |
|---|---|---|
| Steel plate | Driver, pickup spacing, damping and preamp | Modal frequencies, decay rate and stereo spread |
| Compact and long spring tanks | Dispersion, coupling and transducer drive | First chirp, successive return times and nonlinear level response |
| Tape echo feeding a spring | Head spacing, speed drift and send position | Timing of successive attacks and overlap of tails |
| Early digital room | Restricted bandwidth, short delay memory and arithmetic rounding | Impulse density, spectral loss and residual noise |
| Modulated hall | Cross-coupled tanks with independent delay modulation | Pitch motion and late interchannel correlation |
| Digital plate | Short dense taps, input diffusion and high-frequency loss | First reflection cluster and octave-band slopes |
| Gated and reverse field | Signed tap weights, asymmetry and release | Envelope peak, channel balance and end time |
| Pitch and delay network | Transposed feedback and branch gain | Interval progression and growth per pass |
| Studio space | Separate early and late processing, multiple decay bands | Early clarity, direction and band decay |
| Multi-effect network | Serial, parallel and feedback junctions | Check each direct contribution before closing the loop. See [ECOFX 4](../src/fx/80s/ECOFX4/ECOFX4_Research.md). |

These are proposed experiments. Calibrating a physical system requires its circuit or geometry, test levels and measured responses.

# **Part III — The physics of reverberation**

## **5. Direct sound, early reflections and late reverberation**

A direct arrival is followed by distinct reflections. Later paths usually overlap into a denser tail.

A convincing reverb needs to represent three distinct acoustic phenomena.

| Component          | Perceptual role                        |
| ------------------ | -------------------------------------- |
| Direct sound       | Source location and clarity            |
| Early reflections  | Room dimensions and perceived distance |
| Late reverberation | Envelopment, diffusion and decay       |

Inspect the first arrivals separately from the late decay. A single decay time cannot describe both.

## **6. RT60 decay mathematics**

RT60 is the time required for the reverberant level to decrease by 60 dB.

For exponential amplitude decay:

\\[ A(t)=A_0e^{-kt} \\]

Therefore:

\\[ k=\frac{\ln(1000)}{T\_{60}} \\]

For a feedback delay line of length \\(D\\) samples:

\\[ g=10^{-\frac{3D}{f_sT\_{60}}} \\]

This equation is one of the most important building blocks in the entire reverb library.

### **Reverb decay laboratory**

A 50 ms line with an RT60 target of 2.50 s needs 50 circulations to lose 60 dB. The gain per circulation is **0.870964**, or **−1.200 dB**.

### `decay.zig`

```zig
pub fn feedbackGain(
    delay_samples: f64,
    sample_rate: f64,
    rt60_seconds: f64,
) f64 {
    const duration =
        delay_samples / sample_rate;

    return @exp(
        -6.907755278982137 *
        duration /
        @max(rt60_seconds, 1e-6),
    );
}
```

For a multichannel feedback network, each delay line should have its own decay coefficient based on its length.

## **7. Sabine and Eyring room models**

Sabine's equation estimates reverberation time from room volume and equivalent absorption area:

\\[ T\_{60}=\frac{0.161V}{A} \\]

\\[ A=\sum_i S_i\alpha_i \\]

For more absorptive rooms, the Eyring approximation is:

\\[ T\_{60}= \frac{0.161V} {-S\ln(1-\bar{\alpha})} \\]

### **Procedural acoustic room calculator**

An 8 × 12 × 4 m room has a volume of **384 m³** and a surface area of 352 m². With a mean absorption coefficient of 0.20, the estimated RT60 is **0.88 s** by Sabine and **0.79 s** by Eyring.

Diffuse-field estimates. Actual small-room acoustics also depend on individual modes, geometry and material frequency responses.

This gives us the foundation for a procedural room generator that can translate room dimensions and surface materials into initial reverb settings.

# **Part IV — Foundational digital reverb algorithms**

## **8. Algorithm research hierarchy**

The research literature gives us several established starting points for artificial reverberation, particularly the work of Schroeder, Moorer, Gerzon, Jot and Dattorro.

Julius O. Smith’s [feedback delay network research](https://dsprelated.com/freebooks/pasp/FDN_Reverberation.html) links delay lengths, mixing matrices, damping filters and tonal correction.

| Architecture                 | Computational cost | Primary strength                         |
| ---------------------------- | ------------------ | ---------------------------------------- |
| Schroeder                    | Very low           | Foundational digital reverb              |
| Moorer                       | Low                | Damped, more natural tails               |
| Dattorro                     | Low–medium         | Dense modulated plate-like reverberation |
| FDN-4                        | Low                | Compact room effects                     |
| FDN-8                        | Low–medium         | General-purpose stereo reverb            |
| FDN-16                       | Medium             | Dense halls and plates                   |
| FDN-32                       | Medium–high        | Large spatial environments               |
| FDN-64                       | High               | Experimental immersive processing        |
| Scattering delay network     | Medium–high        | Geometry-aware acoustic modeling         |
| Modal synthesis              | Variable           | Physical plates and resonant objects     |
| Convolution                  | IR-dependent       | Measured acoustic reproduction           |
| Finite difference simulation | Very high          | Detailed physical acoustics              |

I recommend implementing FDN-8 and FDN-16 as our main production engines, with Schroeder and Dattorro-style networks as distinct vintage and low-cost alternatives.

## **9. Allocation-free delay line**

Every reverb architecture needs a reliable delay implementation.

### `delay_line.zig`

```zig
pub fn DelayLine(comptime Capacity: usize) type {
    if (Capacity < 2)
        @compileError("Invalid delay capacity");

    return struct {
        const Self = @This();

        buffer: [Capacity]f32 =
            [_]f32{0.0} ** Capacity,

        index: usize = 0,
        length: usize = 1,

        pub fn configure(
            self: *Self,
            length: usize,
        ) void {
            self.length = @max(
                1,
                @min(length, Capacity),
            );

            self.index = 0;
            @memset(&self.buffer, 0.0);
        }

        pub inline fn read(
            self: *const Self,
        ) f32 {
            return self.buffer[self.index];
        }

        pub inline fn write(
            self: *Self,
            input: f32,
        ) void {
            self.buffer[self.index] = input;

            self.index += 1;

            if (self.index == self.length)
                self.index = 0;
        }

        pub inline fn process(
            self: *Self,
            input: f32,
        ) f32 {
            const output = self.read();
            self.write(input);
            return output;
        }
    };
}
```

The separated read and write operations are important for FDNs because every delay output must be collected before calculating the next feedback state.

Configuration should occur outside the real-time callback.

## **10. Feedback comb filter**

A feedback comb filter produces a decaying series of echoes.

\\[ y[n]=x[n]+gy[n-D] \\]

Its transfer function is:

\\[ H(z)=\frac{1}{1-gz^{-D}} \\]

Feedback comb filter topology.

### `comb.zig`

```zig
const DelayLine =
    @import("delay_line.zig").DelayLine;

pub fn Comb(comptime Capacity: usize) type {
    return struct {
        const Self = @This();

        delay: DelayLine(Capacity) = .{},

        feedback: f32 = 0.8,

        damping: f32 = 0.2,
        filter_state: f32 = 0.0,

        pub fn process(
            self: *Self,
            input: f32,
        ) f32 {
            const delayed = self.delay.read();

            self.filter_state =
                delayed * (1.0 - self.damping) +
                self.filter_state * self.damping;

            const y =
                input +
                self.feedback *
                self.filter_state;

            self.delay.write(y);

            return delayed;
        }
    };
}
```

This implementation returns the delayed signal rather than the direct-plus-feedback sum. It is useful for wet-only reverb processing.

The damping filter progressively removes high-frequency energy from each circulation.

## **11. Allpass diffusion filter**

An allpass filter changes phase without changing the steady-state magnitude response.

\\[ H(z)=\frac{z^{-D}-g}{1-gz^{-D}} \\]

Allpass filters are essential for increasing reflection density.

### `allpass.zig`

```zig
const DelayLine =
    @import("delay_line.zig").DelayLine;

pub fn Allpass(comptime Capacity: usize) type {
    return struct {
        const Self = @This();

        delay: DelayLine(Capacity) = .{},

        coefficient: f32 = 0.6,

        pub inline fn process(
            self: *Self,
            input: f32,
        ) f32 {
            const g = @max(
                -0.999,
                @min(0.999, self.coefficient),
            );

            const d = self.delay.read();

            const output = d - g * input;

            self.delay.write(
                input + g * output,
            );

            return output;
        }
    };
}
```

Cascading allpass filters can transform isolated transients into increasingly dense reflection patterns.

However, allpass filters do not automatically produce perceptually neutral transient responses. Poor delay selection can still introduce audible metallic coloration.

# **Part V — Schroeder and Moorer reverbs**

## **12. Classic digital reverb**

A classic Schroeder architecture combines parallel feedback comb filters with serial allpass diffusion.

### `schroeder.zig`

```zig
const Comb = @import("comb.zig").Comb;
const Allpass = @import("allpass.zig").Allpass;

pub const Schroeder = struct {
    combs: [4]Comb(8192) =
        [_]Comb(8192){.{}} ** 4,

    diffusion: [2]Allpass(2048) =
        [_]Allpass(2048){.{}} ** 2,

    pub fn configure(
        self: *Schroeder,
        sample_rate: f64,
        rt60: f64,
    ) void {
        const times = [_]f64{
            0.0297,
            0.0371,
            0.0411,
            0.0437,
        };

        for (&self.combs, times) |*c, seconds| {
            const requested: usize =
                @intFromFloat(
                    @round(seconds * sample_rate),
                );

            c.delay.configure(requested);

            const actual: f64 =
                @floatFromInt(c.delay.length);

            c.feedback = @floatCast(
                @exp(
                    -6.907755278982137 *
                    actual /
                    (sample_rate *
                        @max(rt60, 0.01)),
                ),
            );
        }

        self.diffusion[0].delay.configure(
            @intFromFloat(sample_rate * 0.005),
        );

        self.diffusion[1].delay.configure(
            @intFromFloat(sample_rate * 0.0017),
        );
    }

    pub fn process(
        self: *Schroeder,
        input: f32,
    ) f32 {
        var wet: f32 = 0.0;

        for (&self.combs) |*c|
            wet += c.process(input);

        wet *= 0.25;

        for (&self.diffusion) |*a|
            wet = a.process(wet);

        return wet;
    }
};
```

This provides our first complete mono reverb kernel. A stereo version can use distinct delay lengths, shared parameters and decorrelated output paths.

# **Part VI — Dattorro-style reverberation**

## **13. Modulated reverb tanks**

Jon Dattorro’s [*Effect Design, Part 1: Reverberator and Other Filters*](https://aes.org/publications/elibrary-page/?id=10160) (1997) describes a compact reverberator. The proposed dual-tank study below uses that published architecture as a starting point.

### **Proposed tank controls**

| Parameter         | Function                        |
| ----------------- | ------------------------------- |
| Input diffusion 1 | Initial reflection density      |
| Input diffusion 2 | Additional transient dispersion |
| Decay diffusion 1 | Feedback density                |
| Decay diffusion 2 | Tail texture                    |
| Tank size         | Delay-line duration             |
| Damping           | Frequency-dependent energy loss |
| Modulation rate   | Delay movement                  |
| Modulation depth  | Pitch and phase variation       |
| Cross-feedback    | Coupling between tanks          |
| Output taps       | Stereo decorrelation            |
| Excursion         | Vintage modulation character    |

This architecture should become the foundation for our classic digital plate and vintage hall engines.

# **Part VII — Modern feedback delay networks**

## **14. FDN mathematics**

An FDN contains multiple delay lines connected through a feedback matrix.

\\[ \mathbf u[n]= \mathbf b x[n]+ \mathbf A\mathbf G\mathbf d[n] \\]

\\[ d_i[n]=u_i[n-D_i] \\]

\\[ y[n]=\mathbf c^T\mathbf d[n] \\]

Where:

| Symbol          | Meaning                         |
| --------------- | ------------------------------- |
| \\(\mathbf A\\) | Feedback mixing matrix          |
| \\(\mathbf G\\) | Attenuation and damping filters |
| \\(\mathbf b\\) | Input distribution vector       |
| \\(\mathbf c\\) | Output projection vector        |
| \\(D_i\\)       | Individual delay lengths        |

Conceptual four-line FDN. Output projections normally tap the delay outputs; the feedback matrix redistributes energy into the network.

## **15. Feedback matrix collection**

| Matrix            | Advantages                       |
| ----------------- | -------------------------------- |
| Householder       | Efficient, O(N) operations       |
| Hadamard          | Fast, O(N log N)                 |
| Orthogonal random | Flexible network characteristics |
| Permutation       | Low computational cost           |
| Givens rotation   | Smooth time-varying mixing       |
| Circulant         | Structured feedback              |
| Block orthogonal  | Independent spatial subspaces    |
| Sparse orthogonal | Efficient large networks         |

For a lossless static feedback matrix:

\\[ \mathbf A^T\mathbf A=\mathbf I \\]

This ensures that the matrix itself does not increase or decrease vector energy.

### **Householder matrix**

\\[ \mathbf A= \mathbf I-\frac{2}{N}\mathbf 1\mathbf 1^T \\]

```zig
pub fn householder(
    comptime N: usize,
    x: [N]f32,
) [N]f32 {
    if (N == 0)
        @compileError("Invalid matrix size");

    var sum: f32 = 0.0;

    for (x) |v|
        sum += v;

    const correction =
        2.0 * sum /
        @as(f32, @floatFromInt(N));

    var y: [N]f32 = undefined;

    for (0..N) |i|
        y[i] = x[i] - correction;

    return y;
}
```

## **16. Fast normalized Hadamard transform**

A Hadamard matrix can be implemented without storing an actual matrix.

```zig
pub fn hadamard(
    comptime N: usize,
    input: [N]f32,
) [N]f32 {
    if (N == 0 or (N & (N - 1)) != 0)
        @compileError("N must be a power of two");

    var output = input;
    var stride: usize = 1;

    while (stride < N) : (stride *= 2) {
        var base: usize = 0;

        while (base < N) : (base += stride * 2) {
            for (0..stride) |j| {
                const a = output[base + j];
                const b = output[base + j + stride];

                output[base + j] = a + b;
                output[base + j + stride] = a - b;
            }
        }
    }

    const normalization =
        1.0 / @sqrt(
            @as(f32, @floatFromInt(N)),
        );

    for (&output) |*x|
        x.* *= normalization;

    return output;
}
```

This should be a primary mixing kernel for our 8-, 16-, 32- and 64-channel reverberation networks.

## **17. Complete native stereo FDN prototype**

### `fdn.zig`

```zig
const std = @import("std");

const DelayLine =
    @import("delay_line.zig").DelayLine;

pub fn FDN(
    comptime N: usize,
    comptime Capacity: usize,
) type {
    if (N < 4 or N % 4 != 0)
        @compileError("N must be a multiple of four");

    return struct {
        const Self = @This();

        delays: [N]DelayLine(Capacity) =
            [_]DelayLine(Capacity){.{}} ** N,

        gains: [N]f32 =
            [_]f32{0.8} ** N,

        damping_state: [N]f32 =
            [_]f32{0.0} ** N,

        damping: f32 = 0.15,

        normalization: f32 =
            1.0 / @sqrt(
                @as(f32, @floatFromInt(N)),
            ),

        pub fn configure(
            self: *Self,
            lengths: [N]usize,
            sample_rate: f64,
            rt60: f64,
        ) void {
            for (0..N) |i| {
                self.delays[i].configure(
                    lengths[i],
                );

                const samples: f64 =
                    @floatFromInt(
                        self.delays[i].length,
                    );

                self.gains[i] = @floatCast(
                    @exp(
                        -6.907755278982137 *
                        samples /
                        (sample_rate *
                            @max(rt60, 0.01)),
                    ),
                );
            }

            @memset(&self.damping_state, 0.0);
        }

        pub fn process(
            self: *Self,
            input: [2]f32,
        ) [2]f32 {
            var taps: [N]f32 = undefined;
            var feedback: [N]f32 = undefined;

            var sum: f32 = 0.0;

            const damp = std.math.clamp(
                self.damping, 0.0, 0.999,
            );

            // Read all delay outputs first.
            for (0..N) |i| {
                taps[i] = self.delays[i].read();

                self.damping_state[i] =
                    taps[i] * (1.0 - damp) +
                    self.damping_state[i] * damp;

                feedback[i] =
                    self.damping_state[i] *
                    self.gains[i];

                sum += feedback[i];
            }

            const reflection =
                2.0 * sum /
                @as(f32, @floatFromInt(N));

            var left: f32 = 0.0;
            var right: f32 = 0.0;

            for (0..N) |i| {
                const sign_l: f32 =
                    if (i % 2 == 0) 1.0 else -1.0;

                const sign_r: f32 =
                    if (i % 4 < 2) 1.0 else -1.0;

                const excitation =
                    self.normalization *
                    (input[0] * sign_l +
                        input[1] * sign_r);

                self.delays[i].write(
                    excitation +
                    feedback[i] -
                    reflection,
                );

                left += taps[i] * sign_l;
                right += taps[i] * sign_r;
            }

            return .{
                left * self.normalization,
                right * self.normalization,
            };
        }
    };
}
```

### **Initial FDN-8 configuration**

```zig
const Reverb = FDN(8, 16384);

var reverb = Reverb{};

reverb.configure(
    .{
        1429, 1789, 2137, 2557,
        2897, 3253, 3613, 4001,
    },
    48000.0,
    3.5,
);
```

The delay lengths are illustrative and should be optimized for echo density, modal distribution and stereo correlation.

This is a static stereo FDN prototype. It does not yet include input diffusion, early reflections, modulated delay lengths or perceptual output normalization.

# **Part VIII — Frequency-dependent decay EQ**

## **18. The next-generation decay editor**

An output equalizer changes the level of each frequency band. A decay equalizer changes how much energy survives each trip around the feedback loop. To hear the difference, match the initial brightness of two tails and compare their high frequencies one second later.

\\[ g_i(f)= 10^{-\frac{3D_i}{f_sT\_{60}(f)}} \\]

### **MEGA Space — frequency-dependent decay**

Try target RT60 values of **3.50 s** in the low band, **2.20 s** in the middle and **0.80 s** in the high band. Design the feedback filters for each line length. Check stability and measure the resulting slopes across each crossover.

## **19. Three-band decay filter**

We can begin with complementary one-pole bands.

\\[ L=LP_1(x) \\]

\\[ M=LP_2(x)-LP_1(x) \\]

\\[ H=x-LP_2(x) \\]

Apply separate feedback attenuation to each band.

### `decay_filter.zig`

```zig
pub const DecayFilter = struct {
    low_state: f64 = 0.0,
    upper_state: f64 = 0.0,

    low_coefficient: f64 = 0.0,
    upper_coefficient: f64 = 0.0,

    gains: [3]f64 = .{ 0.8, 0.8, 0.8 },

    pub fn configure(
        self: *DecayFilter,
        sample_rate: f64,
        delay_samples: usize,
        rt60: [3]f64,
        low_hz: f64,
        high_hz: f64,
    ) void {
        self.low_coefficient = @exp(
            -6.283185307179586 *
            low_hz / sample_rate,
        );

        self.upper_coefficient = @exp(
            -6.283185307179586 *
            high_hz / sample_rate,
        );

        const duration =
            @as(f64, @floatFromInt(delay_samples)) /
            sample_rate;

        for (0..3) |i| {
            self.gains[i] = @exp(
                -6.907755278982137 *
                duration /
                @max(rt60[i], 0.01),
            );
        }
    }

    pub fn process(
        self: *DecayFilter,
        input: f64,
    ) f64 {
        self.low_state =
            input +
            self.low_coefficient *
            (self.low_state - input);

        self.upper_state =
            input +
            self.upper_coefficient *
            (self.upper_state - input);

        const low = self.low_state;

        const mid =
            self.upper_state - low;

        const high =
            input - self.upper_state;

        return low * self.gains[0] +
            mid * self.gains[1] +
            high * self.gains[2];
    }
};
```

This is an initial decay-filter approximation. The bands overlap, so it will not reproduce an arbitrary RT60 curve exactly.

Production feedback filters must be checked for maximum frequency response gain below unity. The next step is a Jot-style damping-filter design with separate tonal correction.

# **Part IX — Procedural room geometry**

## **20. Image-source acoustic modeling**

The image-source method generates reflections by mirroring the sound source across room boundaries.

For a wall at \\(x=0\\):

\\[ x'=-x \\]

For a wall at \\(x=L\\):

\\[ x'=2L-x \\]

The reflection delay is:

\\[ \tau_i=\frac{\\|\mathbf p_i-\mathbf l\\|}{c} \\]

Where \\(c\\) is approximately 343 m/s at 20°C.

The reflection amplitude can be approximated by:

\\[ a_i= \frac{1}{d_i} \prod_j\sqrt{1-\alpha_j} \\]

This assumes specular reflections and simple energy absorption coefficients.

## **21. Interactive room designer**

### **10 × 6 meter virtual room**

Place the source at (2, 2) m and the listener at (7, 4) m, measured from the front left corner. Each wall absorbs 25% of incident energy. Use 343 m/s and the inverse-distance model above.

| Path       | Arrival  | Amplitude factor |
| ---------- | -------- | ---------------- |
| Direct     | 15.70 ms | 0.186            |
| Left wall  | 26.88 ms | 0.094            |
| Right wall | 32.60 ms | 0.077            |
| Front wall | 22.77 ms | 0.111            |
| Rear wall  | 22.77 ms | 0.111            |

First-order two-dimensional reflections. Floor, ceiling, diffraction and scattering are not included.

## **22. Native 3D image-source generator**

### `room_geometry.zig`

```zig
pub const Vec3 = struct {
    x: f64,
    y: f64,
    z: f64,

    pub fn distance(
        a: Vec3,
        b: Vec3,
    ) f64 {
        const dx = a.x - b.x;
        const dy = a.y - b.y;
        const dz = a.z - b.z;

        return @sqrt(
            dx * dx + dy * dy + dz * dz,
        );
    }
};

pub const Reflection = struct {
    position: Vec3,
    delay_seconds: f64,
    amplitude: f64,
};

pub fn firstOrderReflections(
    source: Vec3,
    listener: Vec3,
    dimensions: Vec3,
    absorption: [6]f64,
) [6]Reflection {
    const images = [6]Vec3{
        .{
            .x = -source.x,
            .y = source.y,
            .z = source.z,
        },
        .{
            .x = 2.0 * dimensions.x - source.x,
            .y = source.y,
            .z = source.z,
        },
        .{
            .x = source.x,
            .y = -source.y,
            .z = source.z,
        },
        .{
            .x = source.x,
            .y = 2.0 * dimensions.y - source.y,
            .z = source.z,
        },
        .{
            .x = source.x,
            .y = source.y,
            .z = -source.z,
        },
        .{
            .x = source.x,
            .y = source.y,
            .z = 2.0 * dimensions.z - source.z,
        },
    };

    var result: [6]Reflection = undefined;

    for (images, 0..) |image, i| {
        const distance = Vec3.distance(
            image, listener,
        );

        const reflection_gain = @sqrt(
            1.0 -
            @max(0.0, @min(1.0, absorption[i])),
        );

        result[i] = .{
            .position = image,
            .delay_seconds = distance / 343.0,
            .amplitude =
                reflection_gain /
                @max(distance, 0.1),
        };
    }

    return result;
}
```

Higher-order image sources can be generated on a worker thread, sorted by arrival time and converted into a sparse reflection tap bank.

## **23. Procedural acoustic material library**

| Material       | General acoustic character                  |
| -------------- | ------------------------------------------- |
| Concrete       | Strong reflections                          |
| Marble         | Bright, persistent reflections              |
| Glass          | Reflective, frequency-dependent behavior    |
| Brick          | Reflective with surface scattering          |
| Wood           | Frequency-dependent absorption              |
| Carpet         | Increased high-frequency absorption         |
| Curtains       | Mid/high-frequency absorption               |
| Acoustic foam  | Porous absorption                           |
| Fiberglass     | Broadband absorption depending on thickness |
| Water surface  | Strong directional reflections              |
| Open doorway   | Energy escapes into another space           |
| Human audience | Significant frequency-dependent absorption  |

Each material should contain measured octave-band absorption and scattering coefficients rather than a single broadband value.

```zig
pub const AcousticMaterial = struct {
    absorption: [8]f32,
    scattering: [8]f32,
    transmission: [8]f32,
};

pub const octave_centers = [8]f32{
    63, 125, 250, 500,
    1000, 2000, 4000, 8000,
};
```

This acoustic engine could also be reused in our Zig/Mach 3D game projects for environmental sound propagation.

# **Part X — Physical plate reverberation**

## **24. Steel plate physics**


A plate reverb excites a suspended metal sheet with a transducer and captures its complex vibration at one or more pickup positions.

The governing equation for an ideal thin plate is:

\\[ \rho h\frac{\partial^2u}{\partial t^2} +D\nabla^4u=F \\]

Where the flexural rigidity is:

\\[ D=\frac{Eh^3}{12(1-\nu^2)} \\]

| Variable   | Meaning                        |
| ---------- | ------------------------------ |
| \\(E\\)    | Young's modulus                |
| \\(\rho\\) | Material density               |
| \\(h\\)    | Plate thickness                |
| \\(\nu\\)  | Poisson ratio                  |
| \\(u\\)    | Plate displacement             |
| \\(F\\)    | Excitation force per unit area |

For a simply supported rectangular plate, modal frequencies can be approximated by:

\\[ f\_{mn}= \frac{\pi}{2} \sqrt{\frac{D}{\rho h}} \left[ \frac{m^2}{L_x^2}+ \frac{n^2}{L_y^2} \right] \\]

Actual studio plates have different mounting conditions, tension, damping and transducer loading. Those details need separate calibration.

## **25. Native modal plate generator**

### `plate_modes.zig`

```zig
const std = @import("std");

pub const Plate = struct {
    width: f64 = 1.0,
    length: f64 = 2.0,

    thickness: f64 = 0.0005,

    density: f64 = 7850.0,
    young_modulus: f64 = 200e9,
    poisson: f64 = 0.3,

    pub fn rigidity(self: Plate) f64 {
        const h = self.thickness;

        return self.young_modulus *
            h * h * h /
            (12.0 *
                (1.0 - self.poisson * self.poisson));
    }

    pub fn frequency(
        self: Plate,
        m: usize,
        n: usize,
    ) f64 {
        const x =
            @as(f64, @floatFromInt(m)) /
            self.width;

        const y =
            @as(f64, @floatFromInt(n)) /
            self.length;

        return std.math.pi * 0.5 *
            @sqrt(
                self.rigidity() /
                (self.density * self.thickness),
            ) *
            (x * x + y * y);
    }

    pub fn modeShape(
        self: Plate,
        m: usize,
        n: usize,
        x: f64,
        y: f64,
    ) f64 {
        const mf: f64 = @floatFromInt(m);
        const nf: f64 = @floatFromInt(n);

        return @sin(
            mf * std.math.pi * x / self.width,
        ) * @sin(
            nf * std.math.pi * y / self.length,
        );
    }
};
```

The modal gain is influenced by both the exciter and pickup positions:

\\[ g\_{mn}= \phi\_{mn}(x_e,y_e) \phi\_{mn}(x_p,y_p) \\]

This is particularly interesting because moving the virtual transducer changes the sound naturally.

## **26. Modal plate designer**

### **Physical plate reverb laboratory**

This example uses a 1.00 × 2.00 m plate, 0.50 mm thick, with the exciter at 35% and pickup at 75% along the chosen axis. Compare steel, aluminum and brass by changing density, Young’s modulus and Poisson ratio together. Moving the pickup alone changes modal weights.

| Mode     | Frequency |
| -------- | --------- |
| (1, 1)   | 1.50 Hz   |
| (2, 1)   | 5.10 Hz   |
| (1, 2)   | 2.40 Hz   |
| (2, 2)   | 6.00 Hz   |
| (3, 2)   | 12.00 Hz  |
| (4, 4)   | 23.99 Hz  |
| (10, 10) | 149.96 Hz |
| (20, 20) | 599.83 Hz |

Ideal simply supported thin plate using approximate material constants. Not a measured vintage plate model.

## **27. Efficient plate simulation strategies**

| Quality   | Proposed implementation                          |
| --------- | ------------------------------------------------ |
| Eco       | Dattorro-style algorithmic plate                 |
| Studio    | Dense FDN with dispersive allpass filters        |
| Physical  | Hundreds or thousands of damped plate modes      |
| Reference | Offline finite-difference plate simulation       |
| Hybrid    | Low-frequency modal bank plus high-frequency FDN |

The hybrid approach is especially promising. It retains physically meaningful resonances while avoiding the computational expense of evaluating every high-frequency plate mode.

# **Part XI — Spring reverb modeling**

## **28. Dispersive spring propagation**


Spring reverb differs from an ordinary delay because different frequencies propagate at different velocities.

This dispersion creates the characteristic chirping and metallic attack of a spring tank.

A practical digital model uses:

- Multiple dispersive waveguides.
- Cascaded allpass filters.
- Frequency-dependent damping.
- Boundary reflections.
- Input and output transducer responses.
- Coupling between springs.
- Optional mechanical impact excitation.

## **29. First-order dispersive allpass**

\\[ H(z)=\frac{a+z^{-1}}{1+az^{-1}} \\]

Its group delay is:

\\[ \tau_g(\omega)= \frac{1-a^2} {1+a^2+2a\cos\omega} \\]

### `dispersion.zig`

```zig
pub const DispersiveAllpass = struct {
    coefficient: f64 = 0.5,
    state: f64 = 0.0,

    pub inline fn process(
        self: *DispersiveAllpass,
        input: f64,
    ) f64 {
        const a = @max(
            -0.999,
            @min(0.999, self.coefficient),
        );

        const output =
            a * input + self.state;

        self.state =
            input - a * output;

        return output;
    }
};

pub fn DispersionBank(
    comptime Count: usize,
) type {
    return struct {
        const Self = @This();

        stages: [Count]DispersiveAllpass =
            [_]DispersiveAllpass{.{}} ** Count,

        pub fn process(
            self: *Self,
            input: f64,
        ) f64 {
            var y = input;

            for (&self.stages) |*stage|
                y = stage.process(y);

            return y;
        }
    };
}
```

## **30. Spring dispersion laboratory**

### **Dispersive spring waveguide**

Allpass coefficient

0.65

Dispersion stages

64

Group delay in milliseconds versus frequency at 48 kHz. A real helical spring requires a more complex dispersion model.

### **Spring tank development targets**

| Model           | Architecture                                |
| --------------- | ------------------------------------------- |
| Guitar Spring   | Two or three short waveguides               |
| Studio Spring   | Long, dense coupled waveguides              |
| Dub Spring      | Saturated transducers and strong dispersion |
| Magnetic Spring | Tape echo feeding a spring                  |
| Broken Spring   | Mechanical impact and irregular damping     |
| Infinite Spring | High-feedback dispersive network            |

This will be particularly valuable when combined with MEGA Tape and our analog filter collection.

# **Part XII — Convolution reverberation**

## **31. Impulse-response processing**

Convolution reproduces a linear system from its measured impulse response.

\\[ y[n]=\sum\_{k=0}^{M-1}h[k]x[n-k] \\]

For a ten-second impulse response at 48 kHz:

\\[ M=480,000 \\]

Direct convolution would require approximately 23 billion multiply-accumulate operations per second for one mono channel.

FFT convolution dramatically reduces that cost.

\\[ Y[k]=X[k]H[k] \\]

## **32. Partitioned FFT architecture**

```plaintext
Audio input
     │
     ├── Direct FIR head
     │
     ├── Small FFT partitions
     │
     ├── Medium FFT partitions
     │
     └── Large FFT tail partitions
                │
                ▼
       Time-aligned summation
                │
                ▼
          Reverb output
```

| Partition type | Illustrative size | Purpose                 |
| -------------- | ----------------- | ----------------------- |
| Direct FIR     | 64 samples        | Immediate response      |
| Early FFT      | 128 samples       | Low-latency reflections |
| Middle FFT     | 512 samples       | Intermediate response   |
| Late FFT       | 2,048 samples     | Dense tail              |
| Long FFT       | 8,192 samples     | Long ambient responses  |

These are proposed starting sizes. The scheduling and offsets must ensure every partition completes before its output is required.

## **33. Complex spectral multiplication**

### `complex.zig`

```zig
pub const Complex = struct {
    re: f32 = 0.0,
    im: f32 = 0.0,

    pub inline fn multiply(
        a: Complex,
        b: Complex,
    ) Complex {
        return .{
            .re = a.re * b.re - a.im * b.im,
            .im = a.re * b.im + a.im * b.re,
        };
    }

    pub inline fn add(
        a: Complex,
        b: Complex,
    ) Complex {
        return .{
            .re = a.re + b.re,
            .im = a.im + b.im,
        };
    }
};
```

### **Frequency-domain accumulation**

```zig
pub fn accumulatePartition(
    output: []Complex,
    input_spectrum: []const Complex,
    impulse_spectrum: []const Complex,
) void {
    for (
        output,
        input_spectrum,
        impulse_spectrum,
    ) |*y, x, h| {
        y.* = Complex.add(
            y.*,
            Complex.multiply(x, h),
        );
    }
}
```

This is the central multiply-accumulate kernel, not the complete convolution engine. The remaining implementation needs FFT plans, spectral history buffers, overlap-add or overlap-save, partition scheduling and latency management.

## **34. True-stereo convolution**

A stereo convolution engine requires four independent impulse responses:

\\[ y_L=x_L\*h\_{LL}+x_R\*h\_{RL} \\]

\\[ y_R=x_L\*h\_{LR}+x_R\*h\_{RR} \\]

This is different from processing the left and right channels independently.

### **Native convolution configurations**

| Input/output layout          | Number of IR paths |
| ---------------------------- | ------------------ |
| Mono → mono                  | 1                  |
| Mono → stereo                | 2                  |
| Stereo → stereo, independent | 2                  |
| True stereo                  | 4                  |
| Stereo → 5.1                 | 12                 |
| Stereo → 7.1.4               | 24                 |
| Stereo → 9.1.6               | 32                 |

For multichannel convolution, reuse input FFTs across all output paths.

## **35. Impulse-response library**

We should develop our own legally reusable collection.

| Category        | Spaces                                          |
| --------------- | ----------------------------------------------- |
| Studios         | Live rooms, vocal booths, control rooms         |
| Concert halls   | Small, medium and large                         |
| Churches        | Chapels, cathedrals                             |
| Industrial      | Warehouses, factories, tunnels                  |
| Urban           | Stairwells, parking garages, underground spaces |
| Natural         | Caves, canyons, forests                         |
| Mechanical      | Plates, springs, tanks                          |
| Vintage digital | Authorized hardware captures                    |
| Experimental    | Pipes, containers, resonant objects             |
| Procedural      | Generated virtual spaces                        |

Detroit's industrial and architectural environments could provide particularly interesting original recording locations, subject to access and recording permission.

# **Part XIII — Advanced convolution techniques**

## **36. Impulse-response morphing**

A simple morph between two aligned impulse responses is:

\\[ h_m[n]=(1-m)h_A[n]+mh_B[n] \\]

More advanced techniques include:

| Technique                      | Benefit                                   |
| ------------------------------ | ----------------------------------------- |
| Time-domain interpolation      | Simple and efficient                      |
| Complex spectral interpolation | Frequency-domain blending                 |
| Magnitude/phase interpolation  | More controlled tonal morphing            |
| Decay-envelope morphing        | Independent tail duration                 |
| Early/late decomposition       | Independent room geometry and decay       |
| Multisampled IR interpolation  | Moving source and listener                |
| Time-varying convolution       | Modulated hardware response               |
| Algorithmic fitting            | Editable synthetic reverb derived from IR |

For our engine, I would support four independent convolution layers, each with its own EQ, predelay, decay shaping, modulation and nonlinear processing.

This allows users to create combinations such as a concrete warehouse with a steel plate tail and a short spring reflection layer.

## **37. Impulse-response decay modification**

For an approximately exponential IR with original decay \\(T_o\\) and desired decay \\(T_n\\):

\\[ h'[n]=h[n] e^{-6.9078t(1/T_n-1/T_o)} \\]

```zig
pub fn shortenDecay(
    impulse: []f32,
    sample_rate: f64,
    original_rt60: f64,
    target_rt60: f64,
) void {
    const old = @max(original_rt60, 0.01);

    // Only shorten; avoid amplifying
    // the noise floor in the recorded tail.
    const target = @min(
        old,
        @max(target_rt60, 0.01),
    );

    const rate =
        6.907755278982137 *
        (1.0 / target - 1.0 / old);

    for (impulse, 0..) |*sample, i| {
        const time =
            @as(f64, @floatFromInt(i)) /
            sample_rate;

        sample.* *= @as(
            f32,
            @floatCast(@exp(-rate * time)),
        );
    }
}
```

Extending a recorded IR requires more sophisticated tail synthesis or extrapolation. Simply amplifying its late samples can expose recording noise.

# **Part XIV — Vintage digital coloration**

## **38. Historical digital reverb modeling**

Early digital reverbs had limitations that became part of their musical character.

| Component              | Modeling opportunity                |
| ---------------------- | ----------------------------------- |
| Internal sample rate   | Reduced bandwidth                   |
| Fixed-point arithmetic | Quantization and rounding           |
| Delay memory           | Limited delay capacity              |
| Converter filters      | Frequency and phase response        |
| Companding             | Nonlinear signal scaling            |
| Interpolation          | Characteristic modulation artifacts |
| Analog input stage     | Saturation and noise                |
| Analog output stage    | Filtering and coloration            |
| Algorithm structure    | Distinct diffusion and decay        |
| Modulation resolution  | Stepped or interpolated movement    |

A vintage mode should affect the internal feedback network, not merely place a bit crusher after a modern reverb.

## **39. Fixed-point quantization primitive**

```zig
pub fn quantize(
    input: f64,
    bits: u8,
) f64 {
    const depth = @max(
        @as(u8, 2),
        @min(@as(u8, 24), bits),
    );

    const scale = @exp2(
        @as(f64, @floatFromInt(depth - 1)),
    );

    const x = @max(
        -1.0,
        @min(1.0 - 1.0 / scale, input),
    );

    return @round(x * scale) / scale;
}
```

For hardware-specific emulation, we would also need the original word lengths, accumulator precision, saturation behavior and arithmetic rounding conventions.

### **Proposed digital era profiles**

| Profile      | Character                              |
| ------------ | -------------------------------------- |
| Digital 1976 | Restricted bandwidth and sparse memory |
| Digital 1978 | Dark, modulated tails                  |
| Digital 1983 | Dense but colored reflections          |
| Digital 1986 | Gated and nonlinear effects            |
| Digital 1990 | Rich studio reverberation              |
| Digital 2000 | Higher-resolution processing           |
| Modern       | Full-bandwidth, clean processing       |
| Experimental | User-defined numerical degradation     |

These profiles are creative design targets, not verified specifications of particular hardware units.

# **Part XV — Shimmer and pitch-shifting reverberation**

## **40. Pitch-shifting feedback**

Shimmer reverb introduces pitch shifting into a reverberation network.

\\[ y[n]= R\left( x[n]+\beta P(y[n]) \right) \\]

Where \\(P\\) is a pitch-shifting operator and \\(R\\) is the reverb.

The pitch ratio for a semitone interval \\(s\\) is:

\\[ r=2^{s/12} \\]

| Interval       | Ratio  |
| -------------- | ------ |
| Octave down    | 0.5    |
| Perfect fourth | 1.3348 |
| Perfect fifth  | 1.4983 |
| Octave up      | 2      |
| Two octaves up | 4      |

### **Shimmer routing modes**

| Mode             | Processing                          |
| ---------------- | ----------------------------------- |
| Classic shimmer  | Octave-up feedback                  |
| Dark shimmer     | Octave-down feedback                |
| Fifth shimmer    | Perfect-fifth feedback              |
| Dual shimmer     | Upward and downward intervals       |
| Chord shimmer    | Multiple harmonized feedback paths  |
| Scale shimmer    | Pitch-aware harmonic processing     |
| Spectral shimmer | Shift selected frequency components |
| Granular shimmer | Pitch-shifted grain feedback        |
| Formant shimmer  | Vocal-envelope preservation         |

We can reuse the grain engine and phase vocoder from our proposed MEGA Pitch architecture.

### **Stability requirement**

Pitch shifters may introduce gain changes, transients and overlapping grains. The total feedback path must be energy-controlled.

A feedback coefficient below one does not guarantee stability if other processing stages amplify the signal.

# **Part XVI — Nonlinear, gated and reverse reverb**

## **41. Temporal envelope design**

Nonlinear reverbs deliberately break the conventional exponential decay shape.

### **Nonlinear reverb envelope designer**

Compare gated, reverse, bloom and falling envelopes over 0.80 s. For a simple rising example use a power curve with exponent 2 on normalized time. Implement the envelope as tap weights in a finite impulse response or as a triggered gain curve. Play two closely spaced hits to reveal whether the second one restarts the first envelope.

### **Native nonlinear effects**

| Effect           | Implementation                               |
| ---------------- | -------------------------------------------- |
| Gated snare      | Dense short response with abrupt termination |
| Reverse plate    | Increasing reflection envelope               |
| Bloom            | Slowly rising and falling diffuse response   |
| Punch room       | Strong early energy and short tail           |
| Frozen chamber   | Near-lossless feedback                       |
| Rhythmic gate    | Tempo-synchronized wet gain                  |
| Envelope reverb  | MIDI-triggered reverb events                 |
| Sidechain reverb | Source-dependent wet attenuation             |

The vintage nonlinear suite should be particularly useful for 1980s electro, industrial, synthpop and drum-machine production.

# **Part XVII — Granular and spectral reverberation**

## **42. Granular reverb**

A granular reverb generates many independently scheduled sound fragments.

\\[ y[n]= \sum\_{i=1}^{G} a_iw_i[n]x[p_i[n]] \\]

Every grain can have its own position, duration, pitch, direction and spatial location.

### **Proposed granular reverb controls**

| Parameter           | Range or behavior                 |
| ------------------- | --------------------------------- |
| Active grains       | 8–512                             |
| Grain duration      | 5–500 ms                          |
| Density             | Grains per second                 |
| Position scatter    | Buffer read variation             |
| Pitch scatter       | Continuous or scale-locked        |
| Reverse probability | 0–100%                            |
| Spatial scatter     | Stereo or 3D                      |
| Feedback            | Recirculating grain clouds        |
| Freeze              | Hold source buffer                |
| Window              | Hann, Gaussian, Tukey             |
| Motion              | Time-dependent spatial trajectory |

We can combine the granular engine with a conventional FDN:

```plaintext
Input
  │
  ▼
Granular diffusion
  │
  ▼
Pitch and spatial distribution
  │
  ▼
Feedback delay network
  │
  ▼
Frequency-dependent decay
  │
  ▼
Output
```

This creates textures that are difficult to achieve with conventional reverberation alone.

## **43. Spectral reverb**

An STFT-based reverb can maintain independent energy memory for each frequency bin.

A simple complex-state model is:

\\[ S[m,k]= X[m,k]+ g_k e^{j\theta_k}S[m-1,k] \\]

For an STFT hop size \\(H\\):

\\[ g_k= 10^{-\frac{3H}{f_sT\_{60}(k)}} \\]

### `spectral_memory.zig`

```zig
const Complex =
    @import("complex.zig").Complex;

pub const SpectralBin = struct {
    state: Complex = .{},

    gain: f32 = 0.95,
    phase_rotation: f32 = 0.0,

    pub fn process(
        self: *SpectralBin,
        input: Complex,
    ) Complex {
        const rotation = Complex{
            .re = @cos(self.phase_rotation),
            .im = @sin(self.phase_rotation),
        };

        const rotated = Complex.multiply(
            self.state,
            rotation,
        );

        self.state = .{
            .re = input.re +
                self.gain * rotated.re,

            .im = input.im +
                self.gain * rotated.im,
        };

        return self.state;
    }
};
```

A complete spectral reverb must account for the phase convention of its STFT, real-signal conjugate symmetry, phase propagation, gain normalization and overlap-add reconstruction.

### **Experimental spectral modes**

| Mode             | Character                        |
| ---------------- | -------------------------------- |
| Spectral freeze  | Sustained frequency components   |
| Spectral cloud   | Randomized phase and decay       |
| Harmonic space   | Emphasize pitched partials       |
| Spectral delay   | Independent bin delays           |
| Spectral shimmer | Frequency remapping              |
| Spectral blur    | Frequency and temporal diffusion |
| Spectral reverse | Reversed spectral envelopes      |
| Spectral morph   | Combine two source spectra       |

This could become one of the most original effects in the entire DAW.

# **Part XVIII — Immersive and spatial reverberation**

## **44. Three-dimensional sound fields**

Instead of treating a reverb as a stereo effect, we should allow it to generate a spatial sound field.

Supported output targets should include:

| Format                  | Channels |
| ----------------------- | -------- |
| Mono                    | 1        |
| Stereo                  | 2        |
| Quadraphonic            | 4        |
| 5.1                     | 6        |
| 7.1                     | 8        |
| 5.1.4                   | 10       |
| 7.1.4                   | 12       |
| 9.1.6                   | 16       |
| First-order Ambisonics  | 4        |
| Second-order Ambisonics | 9        |
| Third-order Ambisonics  | 16       |
| Binaural                | 2        |

An FDN with sufficient internal channels can project its outputs into multiple speaker layouts without duplicating the entire reverberation engine.

## **45. First-order Ambisonic encoding**

Using ACN channel ordering and SN3D normalization:

\\[ W=s \\]

\\[ Y=s\sin\theta\cos\phi \\]

\\[ Z=s\sin\phi \\]

\\[ X=s\cos\theta\cos\phi \\]

### `ambisonics.zig`

```zig
pub fn encodeFOA(
    signal: f32,
    azimuth: f32,
    elevation: f32,
) [4]f32 {
    const horizontal = @cos(elevation);

    return .{
        signal,

        signal *
            @sin(azimuth) *
            horizontal,

        signal *
            @sin(elevation),

        signal *
            @cos(azimuth) *
            horizontal,
    };
}
```

The output order is W, Y, Z, X.

We can encode early reflections using their physical arrival directions, then generate a diffuse late field from the FDN.

Binaural output would use an HRTF decoder and convolution engine.

# **Part XIX — Professional mixing features**

## **46. MEGA Space master controls**

| Section     | Parameters                                |
| ----------- | ----------------------------------------- |
| Input       | Gain, low cut, high cut, stereo balance   |
| Space       | Algorithm, room dimensions, size          |
| Reflections | Density, level, pattern, direction        |
| Decay       | RT60, decay EQ, envelope                  |
| Diffusion   | Input and feedback diffusion              |
| Modulation  | Rate, depth, waveform, randomness         |
| Character   | Vintage, clean, metallic, dark            |
| Saturation  | Tube, tape, diode, digital                |
| Echo        | Predelay, multitap, tempo synchronization |
| Pitch       | Shimmer, detune, harmonization            |
| Dynamics    | Ducking, gating, compression              |
| Spatial     | Width, depth, azimuth, elevation          |
| Output      | EQ, gain, wet/dry, polarity               |
| Advanced    | Matrix, delay lengths, feedback routing   |
| Quality     | Eco, studio, physical, offline            |

## **47. Reverb ducking**

The wet signal should decrease while the source is active, then recover as the source becomes quieter.

\\[ y[n]=x[n]+g[n]r[n] \\]

A simple detector-controlled gain:

\\[ g[n]= \frac{1}{1+kE[n]} \\]

```zig
pub const ReverbDucker = struct {
    envelope: f64 = 0.0,

    attack: f64 = 0.005,
    release: f64 = 0.25,

    amount: f64 = 4.0,

    pub fn process(
        self: *ReverbDucker,
        sidechain: f64,
        wet: f64,
        dt: f64,
    ) f64 {
        const target = @abs(sidechain);

        const tau =
            if (target > self.envelope)
                self.attack
            else
                self.release;

        self.envelope =
            target +
            (self.envelope - target) *
            @exp(-dt / @max(tau, 1e-6));

        const gain =
            1.0 /
            (1.0 +
                @max(self.amount, 0.0) *
                self.envelope);

        return wet * gain;
    }
};
```

The advanced version should use MEGA Dynamics for threshold, ratio, knee, range and spectral sidechaining.

# **Part XX — Original flagship plugin concept**

## **48. MEGA Space workstation**

Original interface concept: unified algorithm selection, spatial visualization, decay EQ and modular processing.

### **Four operating workspaces**

| Workspace  | Purpose                                               |
| ---------- | ----------------------------------------------------- |
| Studio     | Musical controls for ordinary mixing                  |
| Creative   | Shimmer, freeze, modulation and feedback              |
| Physical   | Room geometry, plate materials and spring mechanics   |
| Laboratory | Individual delay lines, matrices, filters and routing |

The Laboratory workspace is the feature that could really differentiate our product.

Users would be able to design their own reverberation algorithms without writing code.

# **Part XXI — Reverb algorithm designer**

## **49. User-programmable feedback networks**

### **MEGA Reverb Lab — FDN designer**

The example uses eight delay lines at nominal size and a 3.00 s target decay. Compare Householder and normalized Hadamard mixing at identical delays. Repeat at four and sixteen lines to study echo density separately from decay time.

| Line | Delay    | Feedback gain |
| ---- | -------- | ------------- |
| 1    | 29.70 ms | 0.93390       |
| 2    | 37.30 ms | 0.91770       |
| 3    | 43.90 ms | 0.90386       |
| 4    | 53.10 ms | 0.88491       |
| 5    | 61.70 ms | 0.86756       |
| 6    | 71.90 ms | 0.84742       |
| 7    | 83.30 ms | 0.82547       |
| 8    | 97.10 ms | 0.79965       |

These are per-line gain targets. Measure the complete network after adding modulation, diffusion or damping filters.

We could eventually expose the entire feedback graph through our native rack system, including analog filters, pitch shifters, distortion, tape saturation and granular processors.

# **Part XXII — Factory preset collection**

## **50. Techno, electro, house and experimental music**

| Preset             | Engine           | Starting decay | Character                       |
| ------------------ | ---------------- | -------------- | ------------------------------- |
| Detroit Warehouse  | FDN hall         | 3.5 s          | Large industrial reflections    |
| Underground Club   | Geometry         | 1.8 s          | Concrete room                   |
| Electro Snare 1984 | Nonlinear        | 0.45 s         | Gated vintage digital           |
| Drum Steel Plate   | Plate            | 1.2 s          | Metallic percussion             |
| Acid Spring        | Spring           | 1.5 s          | Dispersive analog character     |
| Dub Chamber        | Tape + FDN       | 4.5 s          | Saturated spatial feedback      |
| Motor City Room    | Vintage room     | 0.8 s          | Compact digital ambience        |
| Deep House Vocal   | Plate            | 2.2 s          | Smooth vocal tail               |
| Techno Rumble      | FDN + distortion | 2.8 s          | Low-frequency reverberation     |
| Industrial Tunnel  | Geometry         | 5 s            | Long directional reflections    |
| Metallic Factory   | Modal            | 3 s            | Inharmonic resonance            |
| Cosmic Pad         | Shimmer          | 12 s           | Octave-up ambience              |
| Electro Robot      | Spectral         | 1.5 s          | Frequency-selective texture     |
| Frozen Detroit     | Infinite         | Freeze         | Sustained harmonic field        |
| Grain Galaxy       | Granular         | 8 s            | Evolving grain cloud            |
| Reverse Machine    | Nonlinear        | 1 s            | Rising reflection envelope      |
| Subterranean       | FDN              | 6 s            | Dark, low-frequency decay       |
| Vintage Broadcast  | Digital          | 0.9 s          | Restricted bandwidth            |
| Neon Cathedral     | Hybrid           | 9 s            | Bright cinematic space          |
| Endless Dub        | Tape + spring    | Variable       | Saturated feedback              |
| Black Chamber      | FDN              | 15 s           | Dark ambient space              |
| Harmonic Universe  | Resonant         | 10 s           | Chord-tuned reverberation       |
| Liquid Metal       | Physical plate   | 4 s            | Dispersive modal texture        |
| Spectral Ocean     | STFT             | 20 s           | Slowly evolving spectral energy |

For techno rumble, we should provide a dedicated chain that combines reverb, low-pass filtering, saturation, compression and kick-triggered ducking.

```plaintext
Drum machine kick
   │
   ▼
Long reverb
   │
   ▼
Low-pass filter
   │
   ▼
MEGA Drive saturation
   │
   ▼
MEGA Dynamics compressor
   │
   ▼
Kick-triggered ducking
   │
   ▼
Rumble bass bus
```

# **Part XXIII — Native Zig repository architecture**

```plaintext
packages/
└── mega-space/
    ├── src/
    │   ├── core/
    │   │   ├── reverb.zig
    │   │   ├── parameters.zig
    │   │   ├── engine_registry.zig
    │   │   └── render_context.zig
    │   │
    │   ├── primitives/
    │   │   ├── delay_line.zig
    │   │   ├── fractional_delay.zig
    │   │   ├── comb.zig
    │   │   ├── allpass.zig
    │   │   ├── dispersion.zig
    │   │   └── damping.zig
    │   │
    │   ├── algorithms/
    │   │   ├── schroeder.zig
    │   │   ├── moorer.zig
    │   │   ├── dattorro.zig
    │   │   ├── fdn.zig
    │   │   ├── scattering_network.zig
    │   │   └── nonlinear.zig
    │   │
    │   ├── matrices/
    │   │   ├── householder.zig
    │   │   ├── hadamard.zig
    │   │   ├── givens.zig
    │   │   ├── orthogonal.zig
    │   │   └── sparse.zig
    │   │
    │   ├── decay/
    │   │   ├── rt60.zig
    │   │   ├── decay_filter.zig
    │   │   ├── decay_eq.zig
    │   │   └── tonal_correction.zig
    │   │
    │   ├── acoustics/
    │   │   ├── room_geometry.zig
    │   │   ├── image_source.zig
    │   │   ├── ray_tracing.zig
    │   │   ├── materials.zig
    │   │   ├── reflections.zig
    │   │   └── air_absorption.zig
    │   │
    │   ├── physical/
    │   │   ├── plate_modes.zig
    │   │   ├── plate_solver.zig
    │   │   ├── spring_waveguide.zig
    │   │   ├── spring_dispersion.zig
    │   │   └── transducer.zig
    │   │
    │   ├── convolution/
    │   │   ├── impulse_response.zig
    │   │   ├── direct_fir.zig
    │   │   ├── partitioned_fft.zig
    │   │   ├── true_stereo.zig
    │   │   ├── ir_morph.zig
    │   │   └── ir_analysis.zig
    │   │
    │   ├── creative/
    │   │   ├── shimmer.zig
    │   │   ├── freeze.zig
    │   │   ├── reverse.zig
    │   │   ├── gated.zig
    │   │   ├── granular.zig
    │   │   ├── spectral.zig
    │   │   └── resonant.zig
    │   │
    │   ├── vintage/
    │   │   ├── fixed_point.zig
    │   │   ├── converter.zig
    │   │   ├── vintage_profiles.zig
    │   │   └── bandwidth.zig
    │   │
    │   ├── spatial/
    │   │   ├── ambisonics.zig
    │   │   ├── binaural.zig
    │   │   ├── hrtf.zig
    │   │   ├── speaker_layout.zig
    │   │   └── spatial_projection.zig
    │   │
    │   ├── dynamics/
    │   │   ├── ducking.zig
    │   │   ├── gating.zig
    │   │   └── feedback_control.zig
    │   │
    │   └── integration/
    │       ├── rack_device.zig
    │       ├── reverb_lab.zig
    │       └── clap.zig
    │
    ├── impulse-responses/
    ├── acoustic-materials/
    ├── algorithms/
    ├── presets/
    ├── reference/
    ├── tests/
    └── benchmarks/
```

FFT, convolution, resampling, modulation and nonlinear circuit primitives should ultimately live in shared packages rather than being duplicated inside MEGA Space.

# **Part XXIV — Professional validation**

## **51. Reverb measurement techniques**

A professional reverb cannot be evaluated only by listening to a few synthesizer patches.

| Measurement          | Purpose                                      |
| -------------------- | -------------------------------------------- |
| RT60                 | Overall reverberation duration               |
| T20/T30              | Estimated decay from shorter measured ranges |
| EDT                  | Early decay time                             |
| C50                  | Speech clarity                               |
| C80                  | Musical clarity                              |
| Echo density         | Diffusion development                        |
| Modal density        | Detect metallic resonances                   |
| Frequency response   | Tonal balance                                |
| Decay by octave band | Frequency-dependent damping                  |
| Stereo correlation   | Spatial decorrelation                        |
| Energy decay relief  | Time-frequency decay structure               |
| Impulse response     | Overall network behavior                     |
| Feedback stability   | Detect unbounded energy                      |
| Modulation spectrum  | Detect excessive pitch artifacts             |
| Automation stress    | Detect clicks and discontinuities            |
| CPU performance      | Real-time suitability                        |

## **52. Schroeder energy decay curve**

The backward-integrated energy of an impulse response provides a useful decay measurement.

\\[ E[n]=\sum\_{k=n}^{N-1}h[k]^2 \\]

\\[ EDC[n]=10\log\_{10} \left( \frac{E[n]}{E[0]} \right) \\]

### `energy_decay.zig`

```zig
pub fn energyDecayCurve(
    impulse: []const f32,
    output_db: []f64,
) void {
    if (impulse.len == 0 or
        impulse.len != output_db.len)
        return;

    var energy: f64 = 0.0;
    var i = impulse.len;

    while (i > 0) {
        i -= 1;

        const x: f64 = impulse[i];

        energy += x * x;
        output_db[i] = energy;
    }

    const reference = @max(
        output_db[0],
        1e-30,
    );

    for (output_db) |*value| {
        value.* = 10.0 * @log10(
            @max(value.* / reference, 1e-30),
        );
    }
}
```

For measured hardware and room IRs, noise-floor compensation and appropriate regression ranges are required.

## **53. Feedback matrix unit test**

```zig
const std = @import("std");

test "Householder preserves vector energy" {
    const x = [4]f32{
        0.5, -0.3, 0.7, 0.2,
    };

    const y = householder(4, x);

    var before: f32 = 0.0;
    var after: f32 = 0.0;

    for (x, y) |a, b| {
        before += a * a;
        after += b * b;
    }

    try std.testing.expectApproxEqAbs(
        before,
        after,
        1e-6,
    );
}
```

Additional tests should verify exact delay timing, allpass magnitude response, measured RT60, impulse-response reconstruction and long-duration stability.

# **Part XXV — Performance engineering**

## **54. FDN memory and computation**

### **Native reverb performance estimator**

At 48 kHz, eight instances with sixteen lines each and an average delay of 80 ms need 491,520 active samples. With `f32` storage that is **1.88 MiB** and **6.144 million line updates per second**. Fixed-capacity buffers, filters, modulation and convolution add further cost.

### **Recommended optimization strategy**

| Technique                         | Application                          |
| --------------------------------- | ------------------------------------ |
| f32 delay storage                 | Reduce memory bandwidth              |
| f64 coefficient design            | Accurate filter configuration        |
| SIMD feedback matrices            | FDN processing                       |
| Fast Hadamard transform           | Large feedback networks              |
| Contiguous state arrays           | Cache efficiency                     |
| Precomputed damping filters       | Avoid per-sample coefficient design  |
| Fixed-capacity buffers            | No callback allocations              |
| Fractional delay interpolation    | Smooth modulation                    |
| Nonuniform convolution partitions | Efficient long IRs                   |
| Background IR analysis            | Keep expensive work off audio thread |
| GPU compute                       | Large offline acoustic simulations   |
| CPU DSP                           | Low-latency real-time reverb         |

For our groovebox, a well-optimized FDN-8 or FDN-16 should be the primary target. GPU processing is more attractive for offline acoustic simulation and very large convolution workloads than ordinary low-latency insert effects.

# **Part XXVI — Research and development library**

## **55. Essential academic references**

| Research                                                             | Engineering value                      |
| -------------------------------------------------------------------- | -------------------------------------- |
| Manfred Schroeder — Natural Sounding Artificial Reverberation, 1962  | Comb and allpass networks              |
| James Moorer — About This Reverberation Business, 1979               | Damped artificial reverberation        |
| Allen and Berkley — Image Method, 1979                               | Geometric room reflections             |
| Jean-Marc Jot and Antoine Chaigne — Digital Delay Networks, 1991     | Frequency-dependent FDN design         |
| Jon Dattorro — Effect Design Part 1, 1997                            | Modulated reverberator architecture    |
| Vesa Välimäki et al. — Fifty Years of Artificial Reverberation, 2012 | Comprehensive algorithm review         |
| Stefan Bilbao — Numerical Sound Synthesis                            | Physical plate and acoustic simulation |
| Julian Parker and Stefan Bilbao — Spring Reverb Modeling             | Dispersive physical systems            |
| Frank Wefers — Partitioned Convolution Algorithms                    | Real-time convolution architecture     |
| Julius O. Smith — Physical Audio Signal Processing                   | Delay networks, waveguides and filters |

### **Online engineering resources**

| Resource                                                                                                                                      | Research application                  |
| --------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------- |
| [Artificial Reverberation](https://www.dsprelated.com/freebooks/pasp/Artificial_Reverberation.html)                    | Comprehensive DSP foundations         |
| [FDN Reverberation](https://dsprelated.com/freebooks/pasp/FDN_Reverberation.html)                                      | Feedback matrices and delay selection |
| [Dattorro Effect Design](https://aes.org/publications/elibrary-page/?id=10160)                                        | Classic reverb algorithms             |
| [Acoustic Modeling with Digital Delay](https://www.dsprelated.com/freebooks/pasp/Acoustic_Modeling_Digital_Delay.html) | Delay and waveguide fundamentals      |
| [DAFx](https://www.dafx.de/)                                                                                           | Audio effects research papers         |
| [FDN Toolbox](https://github.com/SebastianJiroSchlecht/fdnToolbox)                                                     | FDN design and analysis               |
| [Interpolation library](https://github.com/Signalsmith-Audio/dsp)                                                            | Modern DSP implementation references  |
| [Embedded DSP library](https://github.com/electro-smith/DaisySP)                                                                    | Embedded reverb and DSP               |
| [Audio effects source](https://github.com/airwindows/airwindows)                                                                 | Experimental reverberation algorithms |
| [FAUST](https://faust.grame.fr/)                                                                                       | Mathematical DSP prototyping          |
| [SOFA Conventions](https://www.sofaconventions.org/)                                                                   | Spatial acoustic data and HRTFs       |
| [OpenAIR](https://www.openair.hosted.york.ac.uk/)                                                                      | Acoustic impulse-response research    |

Review individual repository licenses and impulse-response usage rights before incorporating their content into our native commercial software.

# **Part XXVII — Master implementation backlog**

### **MEGA Space master development tracker**

The following is a research checklist. Use the [panel gallery](EffectPanels.md#reverbs) for current device availability.

| Area | Work to validate |
|---|---|
| Core DSP | Integer and fractional delays, combs, allpasses, modulated diffusion, Householder and Hadamard mixing, Givens rotations and RT60 gain calculations |
| Algorithmic reverb | Schroeder and Moorer designs, Dattorro-style tanks, 4–32 line feedback networks, frequency-dependent decay, tone correction and early reflection banks |
| Physical acoustics | Source and receiver geometry, material absorption, plate modes and spring dispersion |
| Convolution | Partition sizes, streaming transitions, stereo routing and impulse provenance |
| Creative processing | Pitch feedback, granular and spectral memory, shaped envelopes and freeze |
| Digital coloration | Filter locations, word lengths, rounding, modulation and calibration |
| Spatial processing | Projection matrices, channel ordering, binaural rendering and fold-down |
| Production | Callback cost, reset behavior, parameter smoothing and repeatable measurements |

## **56. Recommended development phases**

| Phase | Deliverable                                | Estimated developer effort |
| ----- | ------------------------------------------ | -------------------------- |
| 1     | Delay, comb, allpass and matrix primitives | 1–2 weeks                  |
| 2     | Stereo FDN and Schroeder reverbs           | 1–3 weeks                  |
| 3     | Modulation and Dattorro-style tanks        | 2–4 weeks                  |
| 4     | Frequency-dependent decay EQ               | 2–4 weeks                  |
| 5     | Vintage digital profiles                   | 2–4 weeks                  |
| 6     | Procedural early reflections               | 2–4 weeks                  |
| 7     | Partitioned convolution                    | 3–6 weeks                  |
| 8     | Shimmer, freeze and nonlinear effects      | 2–5 weeks                  |
| 9     | Physical plate and spring modeling         | 6–16 weeks                 |
| 10    | Granular and spectral reverberation        | 4–8 weeks                  |
| 11    | Immersive spatial processing               | 4–12 weeks                 |
| 12    | Hardware calibration and refinement        | Ongoing                    |

These are initial engineering estimates, assuming the shared DSP infrastructure is available.

# **Final product direction**

**MEGA Space Studio**

Professional rooms, halls and chambers.

**MEGA Space Vintage**

Classic digital reverb architectures.

**MEGA Space Plate**

Algorithmic and physical metal plates.

**MEGA Space Spring**

Dispersive analog spring tanks.

**MEGA Space IR**

Multichannel convolution workstation.

**MEGA Space Infinite**

Freeze, shimmer and ambient feedback.

**MEGA Space Particle**

Granular and spectral reverberation.

**MEGA Space Geometry**

Procedurally generated acoustic spaces.

**MEGA Space Immersive**

Ambisonics and binaural processing.

**MEGA Space Lab**

Programmable reverberation networks.

## **What I would build first**

The flagship initial release should combine five engines:

1. **FDN-16:** Our primary modern high-quality reverb.
2. **Vintage Tank:** A modulated dual-tank reverb with historical coloration.
3. **Plate:** Dense algorithmic reverberation with physical modal extensions.
4. **Spring:** Dispersive waveguide processing.
5. **Convolution:** Real acoustic spaces and imported impulse responses.

Then add our original **Decay EQ, modular feedback routing, tape and tube coloration, spectral ducking, harmonic shimmer and procedural room geometry**.

A programmable spatial processor could use the decay curve, reflection pattern and feedback graph as performance controls.

**Implementation status** — The inline Zig examples are uncompiled research prototypes. Their cost, stability and agreement with physical measurements require separate validation. The [panel gallery](EffectPanels.md#reverbs) documents the native devices independently of this design study.
