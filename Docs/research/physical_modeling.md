# **MEGA Physical — Native Zig Acoustic Instrument & Material Synthesis Engine**

We are now moving into one of the most powerful areas of synthesis: generating sound from the physical behavior of vibrating objects, rather than starting with conventional electronic oscillators.

The goal is to build a universal acoustic modeling engine that can reproduce the principles behind pianos, electric pianos, strings, brass, woodwinds, mallets, drums, cymbals and resonant bodies, while allowing musicians to invent instruments that could never physically exist.

Combined with our previous MEGA Poly, MEGA Circuit, MEGA Modular and Studio Lab architectures, this becomes a programmable environment for electrical, mechanical and acoustic synthesis.

Everything below will be based on reusable mathematical models and native Zig functions.

# **Part I — Physical modeling research targets**

## **1. Commercial and historical instrument research**

| Instrument or software       | Technology to investigate                      |
| ---------------------------- | ---------------------------------------------- |
| Modartt Pianoteq             | Piano strings, hammer contact, soundboards     |
| Modartt Organteq             | Acoustic pipes and organ synthesis             |
| AAS Chromaphone              | Coupled acoustic resonators                    |
| AAS String Studio            | Nonlinear string excitation                    |
| AAS Lounge Lizard            | Electric piano tines and pickups               |
| Yamaha VL1                   | Nonlinear wind and string synthesis            |
| Yamaha VP1                   | Physical modeling of vibrating structures      |
| Korg Prophecy                | Nonlinear acoustic synthesis                   |
| Korg Z1                      | Multiple physical modeling architectures       |
| Technics WSA1                | Digital excitation and acoustic resonators     |
| Sculpture                    | Material-based string synthesis                |
| Ableton Collision            | Mallets and resonant objects                   |
| Ableton Tension              | Plucked and bowed strings                      |
| Ableton Electric             | Electromechanical piano synthesis              |
| Mutable Instruments Rings    | Modal and sympathetic resonance                |
| Mutable Instruments Elements | Exciter-resonator synthesis                    |
| Madrona Labs Kaivo           | Granular excitation and physical resonators    |
| Plasmonic                    | Waveguide and resonant synthesis               |
| SWAM                         | Expressive acoustic instrument modeling        |
| Physical Audio Derailer      | Nonlinear mechanical interactions              |
| Physical Audio Preparation   | Coupled strings and collision modeling         |
| Physical Audio Preparation 2 | Prepared physical instruments                  |
| Physical Audio Modus         | Coupled physical resonators                    |
| Expressive E Noisy           | Acoustic resonance and expressive excitation   |
| UVI Falcon                   | Hybrid physical synthesis                      |
| Native Instruments Prism     | Modal synthesis                                |
| Native Instruments Kontour   | Nonlinear modulation and resonance             |
| Roland V-Piano               | Modeled piano architecture                     |
| Roland V-Drums               | Electronic percussion modeling                 |
| Roland COSM                  | Physical and electrical signal processing      |
| Korg Wavedrum                | Nonlinear percussion modeling                  |
| WMD Crucible                 | Metallic percussion synthesis                  |
| Synful Orchestra             | Expressive instrument reconstruction           |
| IRCAM Modalys                | Programmable physical objects and interactions |
| Stanford STK                 | Reusable physical modeling algorithms          |
| Perry Cook's PhISEM          | Physically informed stochastic percussion      |

These are research references, not claims that their proprietary algorithms are publicly available or identical to our proposed models.

## **2. Native product family**

| Native instrument | Synthesis technology                          |
| ----------------- | --------------------------------------------- |
| MEGA String       | Digital waveguide strings                     |
| MEGA Bow          | Nonlinear bowed-string excitation             |
| MEGA Hammer       | Hammer and mallet contact                     |
| MEGA Piano        | Coupled piano strings and soundboard          |
| MEGA Tine         | Electromechanical electric piano              |
| MEGA Reed         | Nonlinear reed excitation                     |
| MEGA Brass        | Lip-reed acoustic synthesis                   |
| MEGA Flute        | Air-jet excitation                            |
| MEGA Pipe         | Acoustic tube networks                        |
| MEGA Membrane     | Drumhead synthesis                            |
| MEGA Cymbal       | Nonlinear metallic vibration                  |
| MEGA Bell         | Inharmonic modal synthesis                    |
| MEGA Mallet       | Marimba and vibraphone modeling               |
| MEGA Plate        | Vibrating metal sheets                        |
| MEGA Spring       | Dispersive spring waveguides                  |
| MEGA Body         | Acoustic body and cavity resonance            |
| MEGA Contact      | Nonlinear object interactions                 |
| MEGA Sympathetic  | Coupled resonator networks                    |
| MEGA Material     | Geometry and material designer                |
| MEGA Physical Lab | Programmable acoustic instrument construction |

# **Part II — Fundamental physical architecture**

## **3. Every physical instrument has five subsystems**

Physical instruments include bidirectional interactions. The vibrating structure can affect the exciter, rather than simply receiving a one-way audio signal.

Unlike a conventional synthesizer, the exciter and resonator frequently interact with each other.

A bow changes the string's velocity, but the string's velocity also changes the friction exerted by the bow.

A piano hammer compresses against the string, while the string's reaction force changes the hammer's motion.

These interactions are essential to convincing physical modeling.

## **4. Mathematical modeling methods**

| Method                        | Best application                   | Computational cost |
| ----------------------------- | ---------------------------------- | ------------------ |
| Modal synthesis               | Bells, bars, plates, percussion    | Low–moderate       |
| Digital waveguides            | Strings, tubes, springs            | Low                |
| Mass-spring networks          | Coupled vibrating objects          | Moderate           |
| Finite-difference time-domain | Membranes, nonlinear plates        | High               |
| Finite element analysis       | Complex geometry                   | High               |
| Wave digital filters          | Electrical and mechanical networks | Moderate           |
| State-space models            | Linear mechanical systems          | Low–moderate       |
| Nonlinear implicit solvers    | Contact, friction, reeds           | Moderate–high      |
| Boundary element methods      | Acoustic radiation                 | High               |
| Hybrid convolution            | Measured acoustic bodies           | Moderate           |

**Our primary real-time architecture should combine digital waveguides, modal synthesis and localized nonlinear interaction solvers.**

Finite element and detailed acoustic simulations can generate reduced models offline.

# **Part III — Mechanical and acoustic impedance**

## **5. A unified energy-based modeling system**

Electrical, mechanical and acoustic systems share important mathematical relationships.

| Domain     | Effort variable   | Flow variable                 | Power            |
| ---------- | ----------------- | ----------------------------- | ---------------- |
| Electrical | Voltage \\(V\\)   | Current \\(I\\)               | \\(VI\\)         |
| Mechanical | Force \\(F\\)     | Velocity \\(v\\)              | \\(Fv\\)         |
| Rotational | Torque \\(\tau\\) | Angular velocity \\(\omega\\) | \\(\tau\omega\\) |
| Acoustic   | Pressure \\(p\\)  | Volume velocity \\(U\\)       | \\(pU\\)         |

This is the basis for connecting our existing virtual electronics engine to physical instruments.

For example, a loudspeaker converts electrical current into mechanical force:

\\[ F=BlI \\]

The movement of the voice coil produces a back electromotive force:

\\[ V\_{\mathrm{back}}=Blv \\]

These relationships preserve power in the ideal transducer.

### `physical_port.zig`

```zig
pub const Domain = enum {
    electrical,
    mechanical,
    rotational,
    acoustic,
};

pub const PhysicalPort = struct {
    domain: Domain,

    effort: f64 = 0.0,
    flow: f64 = 0.0,

    pub fn power(self: PhysicalPort) f64 {
        return self.effort * self.flow;
    }
};
```

Studio Lab should distinguish these physical ports from ordinary audio and CV connections.

A physical connection must solve the interaction between connected objects, not simply copy a sample from one object to another.

# **Part IV — Digital waveguide string synthesis**

## **6. The vibrating string equation**

For an ideal stretched string:

\\[ \rho_L \frac{\partial^2 y}{\partial t^2} = T \frac{\partial^2 y}{\partial x^2} \\]

Where:

- \\(T\\) is string tension in newtons.
- \\(\rho_L\\) is linear mass density in kg/m.
- \\(y\\) is transverse displacement.

Wave propagation speed:

\\[ c=\sqrt{\frac{T}{\rho_L}} \\]

Fundamental frequency:

\\[ f_0=\frac{c}{2L} \\]

For a cylindrical string:

\\[ \rho_L=\rho\pi r^2 \\]

## **7. Native physical string geometry**

### `string_geometry.zig`

```zig
const std = @import("std");

pub const StringGeometry = struct {
    length: f64 = 0.65,
    radius: f64 = 0.00025,

    density: f64 = 7850.0,

    tension: f64 = 70.0,

    young_modulus: f64 = 200e9,

    pub fn area(self: StringGeometry) f64 {
        return std.math.pi *
            self.radius * self.radius;
    }

    pub fn linearDensity(
        self: StringGeometry,
    ) f64 {
        return self.density * self.area();
    }

    pub fn waveSpeed(
        self: StringGeometry,
    ) f64 {
        return @sqrt(
            self.tension /
            self.linearDensity(),
        );
    }

    pub fn fundamental(
        self: StringGeometry,
    ) f64 {
        return self.waveSpeed() /
            (2.0 * self.length);
    }

    pub fn characteristicImpedance(
        self: StringGeometry,
    ) f64 {
        return @sqrt(
            self.tension *
            self.linearDensity(),
        );
    }

    pub fn tensionForFrequency(
        self: StringGeometry,
        frequency: f64,
    ) f64 {
        const speed =
            2.0 * self.length * frequency;

        return self.linearDensity() *
            speed * speed;
    }
};
```

Instead of selecting a string's pitch directly, users can design its physical dimensions, material and tension.

The engine can also work backward and calculate the required tension for a desired musical note.

## **8. Digital waveguide representation**

The solution to the ideal wave equation can be expressed as two traveling waves:

\\[ y(x,t)= y^+(t-x/c)+y^-(t+x/c) \\]

A digital waveguide implements these traveling waves using delay lines.

Waves propagate between string boundaries and reflect according to the boundary impedance.

The total round-trip delay for a simple string loop is approximately:

\\[ D=\frac{f_s}{f_0} \\]

At 48 kHz:

| Note frequency | Round-trip delay |
| -------------- | ---------------- |
| 27.5 Hz        | 1,745.45 samples |
| 55 Hz          | 872.73 samples   |
| 110 Hz         | 436.36 samples   |
| 220 Hz         | 218.18 samples   |
| 440 Hz         | 109.09 samples   |
| 880 Hz         | 54.55 samples    |

Fractional delay accuracy is critical to correct musical tuning.

# **Part V — Fractional delay and string losses**

## **9. Third-order Lagrange interpolation**

A fractional delay requires estimating a signal between stored samples.

Using four neighboring samples:

\\[ y(\mu)=\sum\_{k=-1}^{2}x_kL_k(\mu) \\]

### `interpolation.zig`

```zig
pub inline fn lagrange4(
    xm1: f64,
    x0: f64,
    x1: f64,
    x2: f64,
    mu: f64,
) f64 {
    const c0 =
        -mu * (mu - 1.0) *
        (mu - 2.0) / 6.0;

    const c1 =
        (mu + 1.0) *
        (mu - 1.0) *
        (mu - 2.0) / 2.0;

    const c2 =
        -(mu + 1.0) *
        mu * (mu - 2.0) / 2.0;

    const c3 =
        (mu + 1.0) *
        mu * (mu - 1.0) / 6.0;

    return xm1 * c0 +
        x0 * c1 +
        x1 * c2 +
        x2 * c3;
}
```

Lagrange interpolation is useful for variable delay, but it introduces frequency-dependent amplitude and phase errors.

For sustained feedback strings, an allpass fractional delay may be preferable because its magnitude response is unity.

## **10. First-order allpass fractional delay**

\\[ H(z)=\frac{a+z^{-1}}{1+az^{-1}} \\]

For desired low-frequency fractional delay \\(d\\):

\\[ a=\frac{1-d}{1+d} \\]

```zig
pub const FractionalAllpass = struct {
    coefficient: f64 = 0.0,
    state: f64 = 0.0,

    pub fn configure(
        self: *FractionalAllpass,
        delay: f64,
    ) void {
        const d = @max(
            0.01, @min(1.0, delay),
        );

        self.coefficient =
            (1.0 - d) / (1.0 + d);
    }

    pub fn process(
        self: *FractionalAllpass,
        input: f64,
    ) f64 {
        const y =
            self.coefficient * input +
            self.state;

        self.state =
            input - self.coefficient * y;

        return y;
    }
};
```

This approximation has frequency-dependent group delay. Higher-order Thiran filters or optimized fractional-delay designs should be available for more accurate tuning.

## **11. String decay calibration**

If a wave travels around a string loop once every \\(D\\) samples, the feedback gain required for a specified amplitude decay time is:

\\[ g= 10^{-\frac{3D}{f_sT\_{60}}} \\]

Since \\(D/f_s=1/f_0\\):

\\[ g= e^{-\frac{\ln(1000)}{f_0T\_{60}}} \\]

```zig
pub fn stringFeedbackGain(
    frequency: f64,
    decay60: f64,
) f64 {
    return @exp(
        -6.907755278982137 /
        (
            @max(frequency, 1e-6) *
            @max(decay60, 1e-6)
        ),
    );
}
```

For a 110 Hz string with a five-second decay:

\\[ g\approx0.98752 \\]

This gives us a physically meaningful decay parameter instead of an arbitrary feedback knob.

## **12. Frequency-dependent string damping**

Real strings lose high-frequency energy more rapidly than low-frequency energy.

A simple loss filter:

\\[ H(z)=g\frac{1-a}{1-az^{-1}} \\]

```zig
pub const StringLoss = struct {
    state: f64 = 0.0,

    feedback: f64 = 0.99,
    damping: f64 = 0.15,

    pub fn process(
        self: *StringLoss,
        input: f64,
    ) f64 {
        const a = @max(
            0.0, @min(0.999, self.damping),
        );

        self.state =
            (1.0 - a) * input +
            a * self.state;

        return self.feedback * self.state;
    }
};
```

This filter introduces additional phase delay, which must be included when tuning the complete string loop.

# **Part VI — Native plucked-string engine**

## **13. Karplus–Strong and extended waveguides**

The original Karplus–Strong algorithm recirculates a short excitation through a delay and a loss filter.

\\[ y[n]= \frac g2 \left( y[n-N]+y[n-N-1] \right) \\]

Our extended model should provide physical decay, fractional tuning, dispersion, pluck position, pickup position and external excitation.

### `waveguide_string.zig`

```zig
pub fn WaveguideString(
    comptime Capacity: usize,
) type {
    if (Capacity < 8)
        @compileError("Insufficient delay capacity");

    return struct {
        const Self = @This();

        buffer: [Capacity]f64 =
            [_]f64{0.0} ** Capacity,

        index: usize = 0,
        length: usize = 100,

        fractional: FractionalAllpass = .{},
        loss: StringLoss = .{},

        pub fn configure(
            self: *Self,
            frequency: f64,
            sample_rate: f64,
            decay60: f64,
        ) bool {
            if (frequency <= 0.0 or
                sample_rate <= 0.0)
                return false;

            const delay =
                sample_rate / frequency;

            // Reserve a fractional-delay stage.
            if (delay < 3.0 or
                delay >= @as(f64,
                    @floatFromInt(Capacity)))
                return false;

            self.length =
                @intFromFloat(@floor(delay));

            const fraction =
                delay - @floor(delay);

            self.fractional.configure(
                @max(fraction, 0.01),
            );

            self.loss.feedback =
                stringFeedbackGain(
                    frequency, decay60,
                );

            self.index = 0;

            @memset(&self.buffer, 0.0);

            self.fractional.state = 0.0;
            self.loss.state = 0.0;

            return true;
        }

        pub fn process(
            self: *Self,
            excitation: f64,
        ) f64 {
            const delayed =
                self.buffer[self.index];

            const tuned =
                self.fractional.process(
                    delayed,
                );

            const feedback =
                self.loss.process(tuned);

            self.buffer[self.index] =
                excitation + feedback;

            self.index =
                (self.index + 1) % self.length;

            return tuned;
        }
    };
}
```

This is a foundational feedback-string kernel. It does not yet compensate for the phase delay of the loss filter, so final pitch requires calibration.

The production version should also avoid clearing large buffers during note-on processing.

## **14. Physical pluck position**

The position at which a string is plucked determines which harmonics are excited.

For an ideal triangular initial displacement with normalized pluck position \\(p\\):

\\[ A_n= \frac{ 2A\sin(n\pi p) }{ n^2\pi^2p(1-p) } \\]

Plucking at the center suppresses even harmonics. Plucking near the bridge produces a brighter spectrum.

**50%**

Pluck position

**25%**

Pluck position

**10%**

Pluck position

```zig
const std = @import("std");

pub fn pluckHarmonic(
    harmonic: usize,
    position: f64,
    displacement: f64,
) f64 {
    const p = std.math.clamp(
        position, 0.001, 0.999,
    );

    const n: f64 =
        @floatFromInt(@max(harmonic, 1));

    const pi = std.math.pi;

    return
        2.0 * displacement *
        @sin(n * pi * p) /
        (
            n * n * pi * pi *
            p * (1.0 - p)
        );
}
```

This can initialize a modal string or help construct the initial displacement of a waveguide string.

# **Part VII — String stiffness and inharmonicity**

## **15. Why piano strings are not perfectly harmonic**

Real strings resist bending.

The stiff-string equation adds a fourth-order spatial derivative:

\\[ \rho_L y\_{tt} = Ty\_{xx}-EIy\_{xxxx} \\]

Where \\(EI\\) is bending stiffness.

The approximate modal frequencies for a pinned stiff string are:

\\[ f_n=nf\_{\mathrm{ideal}} \sqrt{1+Bn^2} \\]

With:

\\[ B=\frac{\pi^2EI}{TL^2} \\]

For a cylindrical string:

\\[ I=\frac{\pi r^4}{4} \\]

## **16. Native stiff-string mathematics**

```zig
const std = @import("std");

pub fn stringInharmonicity(
    geometry: StringGeometry,
) f64 {
    const r = geometry.radius;

    const inertia =
        std.math.pi *
        r * r * r * r / 4.0;

    return
        std.math.pi * std.math.pi *
        geometry.young_modulus *
        inertia /
        (
            geometry.tension *
            geometry.length *
            geometry.length
        );
}

pub fn stiffStringFrequency(
    fundamental: f64,
    harmonic: usize,
    inharmonicity: f64,
) f64 {
    const n: f64 =
        @floatFromInt(@max(harmonic, 1));

    const b = @max(inharmonicity, 0.0);

    // Normalize so the first partial remains
    // at the requested fundamental.
    return fundamental * n *
        @sqrt(
            (1.0 + b * n * n) /
            (1.0 + b),
        );
}
```

## **17. Inharmonicity comparison**

### **Stiff-string harmonic displacement**

Inharmonicity coefficient B

0.00100

| Partial | Ideal ratio | Stiff ratio | Deviation |
| ------- | ----------- | ----------- | --------- |
| 1       | 1.000       | 1.000       | 0.0 ct    |
| 2       | 2.000       | 2.003       | 2.6 ct    |
| 4       | 4.000       | 4.030       | 12.9 ct   |
| 8       | 8.000       | 8.248       | 52.8 ct   |
| 12      | 12.000      | 12.829      | 115.6 ct  |
| 16      | 16.000      | 17.922      | 196.4 ct  |

Analytical stiff-string model. Higher partials progressively depart from the ideal harmonic series.

This is one of the reasons piano tuning uses stretched octaves.

For waveguide implementation, approximate this dispersion using cascaded allpass filters fitted to the target modal frequencies.

# **Part VIII — Piano hammer contact physics**

## **18. Nonlinear hammer compression**

A piano hammer does not apply a simple impulse. Its felt compresses against the string and produces a nonlinear contact force.

A simplified power-law contact model:

\\[ F=K\delta^\alpha \\]

Where:

- \\(K\\) is effective contact stiffness.
- \\(\delta\\) is compression.
- \\(\alpha\\) controls contact nonlinearity.

Including dissipative behavior:

\\[ F= K\delta^\alpha+ C\delta^\beta\dot{\delta} \\]

The contact force is unilateral: the hammer pushes against the string but does not pull it.

## **19. Native nonlinear contact primitive**

### `contact.zig`

```zig
const std = @import("std");

pub const Contact = struct {
    stiffness: f64 = 1e9,

    exponent: f64 = 2.5,

    damping: f64 = 1000.0,
    damping_exponent: f64 = 1.0,

    pub fn force(
        self: Contact,
        compression: f64,
        compression_velocity: f64,
    ) f64 {
        if (compression <= 0.0)
            return 0.0;

        const elastic =
            self.stiffness *
            std.math.pow(
                f64,
                compression,
                self.exponent,
            );

        const dissipative =
            self.damping *
            std.math.pow(
                f64,
                compression,
                self.damping_exponent,
            ) *
            compression_velocity;

        return @max(
            0.0,
            elastic + dissipative,
        );
    }
};
```

The defaults are illustrative and not fitted to a measured piano hammer.

## **20. Hammer mass and velocity**

\\[ m_h\ddot{x}\_h=-F_c \\]

A harder strike increases compression and can shorten the contact duration, producing a brighter excitation spectrum.

### **Native hammer state**

```zig
pub const Hammer = struct {
    position: f64 = -0.001,
    velocity: f64 = 0.0,

    mass: f64 = 0.008,

    contact: Contact = .{},

    pub fn strike(
        self: *Hammer,
        velocity: f64,
    ) void {
        self.position = -0.001;
        self.velocity = velocity;
    }

    pub fn contactForce(
        self: *const Hammer,
        string_position: f64,
        string_velocity: f64,
    ) f64 {
        return self.contact.force(
            self.position - string_position,

            self.velocity - string_velocity,
        );
    }
};
```

The hammer and string should be advanced together by a coupled solver. Advancing each independently using a delayed reaction force can inject artificial energy.

## **21. Hammer material profiles**

| Material  | Modeling direction                       |
| --------- | ---------------------------------------- |
| Soft felt | Longer contact, progressive stiffness    |
| Hard felt | Shorter contact, stronger upper partials |
| Rubber    | Dissipative nonlinear contact            |
| Yarn      | Soft distributed excitation              |
| Wood      | Stiff short-duration contact             |
| Plastic   | Bright contact transient                 |
| Metal     | Very stiff collision                     |
| Leather   | Intermediate stiffness and damping       |

This same contact library can drive piano strings, marimba bars, vibraphone bars, bells, drums and plates.

# **Part IX — Exact modal synthesis**

## **22. Mechanical modes**

For a linear vibrating structure, its displacement can be represented as a sum of modes:

\\[ u(x,t)=\sum_m q_m(t)\phi_m(x) \\]

Each mode follows:

\\[ \ddot q_m+ 2\gamma_m\dot q_m+ \omega_m^2q_m = \frac{F_m}{M_m} \\]

Where \\(M_m\\) is modal mass.

Rather than integrating every point on an object, we integrate its most important resonant modes.

## **23. Exact discrete-time resonator**

For an underdamped mode:

\\[ \gamma=\frac{\ln(1000)}{T\_{60}} \\]

\\[ \omega_d=\sqrt{\omega_0^2-\gamma^2} \\]

The unforced state transition over timestep \\(h\\) is:

\\[ \begin{bmatrix} q\_{n+1}\\\v\_{n+1} \end{bmatrix} = e^{-\gamma h} \begin{bmatrix} \cos\theta+\frac{\gamma}{\omega_d}\sin\theta& \frac{\sin\theta}{\omega_d}\\\ -\frac{\omega_0^2}{\omega_d}\sin\theta& \cos\theta-\frac{\gamma}{\omega_d}\sin\theta \end{bmatrix} \begin{bmatrix} q_n\\\v_n \end{bmatrix} \\]

Where:

\\[ \theta=\omega_dh \\]

Unlike backward Euler, this preserves the intended free-decay frequency and damping of the continuous model.

### `exact_mode.zig`

```zig
const std = @import("std");

pub const ExactMode = struct {
    displacement: f64 = 0.0,
    velocity: f64 = 0.0,

    mass: f64 = 1.0,
    stiffness: f64 = 1.0,

    a00: f64 = 1.0,
    a01: f64 = 0.0,
    a10: f64 = 0.0,
    a11: f64 = 1.0,

    input_gain: f64 = 1.0,
    output_gain: f64 = 1.0,

    pub fn configure(
        self: *ExactMode,
        frequency: f64,
        decay60: f64,
        mass: f64,
        sample_rate: f64,
    ) bool {
        if (frequency <= 0.0 or
            frequency >= sample_rate * 0.45 or
            decay60 <= 0.0 or
            mass <= 0.0)
            return false;

        const omega =
            2.0 * std.math.pi * frequency;

        const gamma =
            6.907755278982137 / decay60;

        if (gamma >= omega)
            return false;

        const wd = @sqrt(
            omega * omega -
            gamma * gamma,
        );

        const dt = 1.0 / sample_rate;

        const r = @exp(-gamma * dt);

        const s = @sin(wd * dt);
        const c = @cos(wd * dt);

        self.mass = mass;
        self.stiffness = mass * omega * omega;

        self.a00 =
            r * (c + gamma * s / wd);

        self.a01 = r * s / wd;

        self.a10 =
            -r * omega * omega * s / wd;

        self.a11 =
            r * (c - gamma * s / wd);

        return true;
    }

    pub fn impulse(
        self: *ExactMode,
        impulse_ns: f64,
    ) void {
        self.velocity +=
            impulse_ns *
            self.input_gain /
            self.mass;
    }

    pub fn process(
        self: *ExactMode,
        force: f64,
    ) f64 {
        // Equilibrium under constant force.
        const equilibrium =
            force * self.input_gain /
            self.stiffness;

        const x =
            self.displacement - equilibrium;

        const v = self.velocity;

        self.displacement =
            equilibrium +
            self.a00 * x +
            self.a01 * v;

        self.velocity =
            self.a10 * x +
            self.a11 * v;

        return self.velocity *
            self.output_gain;
    }
};
```

This implements exact integration for a linear underdamped mode with a force held constant during each timestep.

It is a much stronger starting point for physical instruments than repeatedly applying a generic second-order resonator with arbitrary gain.

## **24. Physical energy measurement**

\\[ E= \frac12mv^2+ \frac12kx^2 \\]

```zig
pub fn modeEnergy(mode: ExactMode) f64 {
    return
        0.5 * mode.mass *
        mode.velocity * mode.velocity +

        0.5 * mode.stiffness *
        mode.displacement *
        mode.displacement;
}
```

Energy measurement should be available throughout Studio Lab.

If an unforced passive resonator gains energy, that indicates a numerical error or an incorrectly modeled interaction.

# **Part X — Excitation and pickup positions**

## **25. Spatial mode shapes**

For an ideal string with fixed endpoints:

\\[ \phi_n(x)= \sin\left(\frac{n\pi x}{L}\right) \\]

A force applied at position \\(x_e\\) excites mode \\(n\\) according to:

\\[ F_n=F\phi_n(x_e) \\]

A pickup at position \\(x_p\\) measures:

\\[ y=\sum_n\phi_n(x_p)q_n \\]

Therefore, the excitation and pickup positions can independently change the instrument's timbre.

```zig
const std = @import("std");

pub fn stringModeShape(
    harmonic: usize,
    position: f64,
) f64 {
    const n: f64 =
        @floatFromInt(harmonic);

    return @sin(
        n * std.math.pi *
        std.math.clamp(position, 0.0, 1.0),
    );
}

pub fn modeCoupling(
    harmonic: usize,
    excitation_position: f64,
    pickup_position: f64,
) f64 {
    return
        stringModeShape(
            harmonic,
            excitation_position,
        ) *
        stringModeShape(
            harmonic,
            pickup_position,
        );
}
```

This gives us a physical method for controlling brightness, hollow sounds and harmonic cancellation.

# **Part XI — Universal modal instrument engine**

## **26. Native modal bank**

```zig
pub fn ModalInstrument(
    comptime Modes: usize,
) type {
    return struct {
        const Self = @This();

        modes: [Modes]ExactMode =
            [_]ExactMode{.{}} ** Modes,

        active_modes: usize = 0,

        pub fn strike(
            self: *Self,
            impulse_ns: f64,
        ) void {
            for (
                self.modes[0..self.active_modes]
            ) |*mode| {
                mode.impulse(impulse_ns);
            }
        }

        pub fn process(
            self: *Self,
            force: f64,
        ) f64 {
            var output: f64 = 0.0;

            for (
                self.modes[0..self.active_modes]
            ) |*mode| {
                output += mode.process(force);
            }

            return output;
        }

        pub fn energy(
            self: *const Self,
        ) f64 {
            var total: f64 = 0.0;

            for (
                self.modes[0..self.active_modes]
            ) |mode| {
                total += modeEnergy(mode);
            }

            return total;
        }
    };
}
```

This one container can implement dozens of instruments simply by changing modal frequencies, modal masses, damping and spatial coupling.

### **Illustrative modal frequency profiles**

| Object                | Relative modal frequencies                   |
| --------------------- | -------------------------------------------- |
| Ideal string          | 1, 2, 3, 4, 5                                |
| Stiff string          | Increasingly stretched harmonics             |
| Uniform free-free bar | 1, 2.756, 5.404, 8.933                       |
| Tuned marimba         | Approximately 1, 4, 10                       |
| Tuned vibraphone      | Approximately 1, 4                           |
| Circular membrane     | 1, 1.593, 2.136, 2.296                       |
| Bell                  | Multiple deliberately tuned inharmonic modes |
| Gong                  | Dense metallic resonances                    |
| Cymbal                | Dense, amplitude-dependent resonances        |

Actual musical instruments require geometry-specific or measured modal profiles.

# **Part XII — Electric piano modeling**

## **27. Rhodes-style electromechanical synthesis**

The Rhodes is a particularly valuable physical modeling target.

Its architecture includes a hammer, vibrating tine, tone bar, electromagnetic pickup and amplifier.

Simplified Rhodes-style tine and pickup arrangement. Actual mechanical geometry and coupling are more complex.

The characteristic sound emerges from both mechanical vibration and the nonlinear magnetic pickup.

## **28. Magnetic pickup physics**

Faraday's law:

\\[ V=-N\frac{d\Phi}{dt} \\]

If magnetic flux depends on displacement:

\\[ V= -N\frac{d\Phi}{dx}\frac{dx}{dt} \\]

A simplified distance-dependent flux model:

\\[ \Phi(x)=\frac{K}{(g-x)^p} \\]

Then:

\\[ V= -\frac{NKp}{(g-x)^{p+1}}v \\]

Where \\(g\\) is pickup gap.

### `magnetic_pickup.zig`

```zig
const std = @import("std");

pub const MagneticPickup = struct {
    turns: f64 = 1000.0,

    flux_scale: f64 = 1e-12,

    gap: f64 = 0.003,

    exponent: f64 = 2.0,

    minimum_gap: f64 = 0.0005,

    pub fn process(
        self: MagneticPickup,
        displacement: f64,
        velocity: f64,
    ) f64 {
        const distance = @max(
            self.minimum_gap,
            self.gap - displacement,
        );

        const gradient =
            self.flux_scale *
            self.exponent /
            std.math.pow(
                f64,
                distance,
                self.exponent + 1.0,
            );

        return
            -self.turns *
            gradient *
            velocity;
    }
};
```

This is a simplified magnetic field surrogate, not a measured Rhodes pickup model.

Moving the virtual pickup closer to the tine changes both output amplitude and nonlinear distortion.

## **29. Wurlitzer-style electrostatic pickup**

The Wurlitzer electric piano uses a vibrating reed and electrostatic pickup architecture.

For an ideal parallel-plate capacitor:

\\[ C(x)=\frac{\epsilon A}{g-x} \\]

With a constant bias voltage:

\\[ I=V_b\frac{dC}{dt} \\]

Therefore:

\\[ I= V_b \frac{\epsilon A}{(g-x)^2}v \\]

### `electrostatic_pickup.zig`

```zig
pub const ElectrostaticPickup = struct {
    bias_voltage: f64 = 100.0,

    area: f64 = 1e-4,

    permittivity: f64 = 8.8541878128e-12,

    gap: f64 = 0.001,

    minimum_gap: f64 = 0.0001,

    pub fn current(
        self: ElectrostaticPickup,
        displacement: f64,
        velocity: f64,
    ) f64 {
        const d = @max(
            self.minimum_gap,
            self.gap - displacement,
        );

        return
            self.bias_voltage *
            self.permittivity *
            self.area *
            velocity /
            (d * d);
    }
};
```

This provides a distinct transduction mechanism rather than applying the same generic distortion to every electric piano.

### **Electric piano instrument family**

| Instrument           | Physical modeling focus                    |
| -------------------- | ------------------------------------------ |
| Rhodes Mark I        | Tine, tone bar and magnetic pickup         |
| Rhodes Mark II       | Mechanical and electronic revisions        |
| Wurlitzer 200A       | Reed and electrostatic pickup              |
| Hohner Pianet        | Adhesive-pad excitation and reed vibration |
| Hohner Clavinet      | String excitation and magnetic pickups     |
| Yamaha CP-70/80      | Acoustic strings and piezoelectric pickup  |
| Hohner Electra-Piano | Electromechanical reed synthesis           |

The historical models should use documented mechanical dimensions and pickup measurements wherever available.

# **Part XIII — Bowed-string physics**

## **30. Stick-slip friction**

A violin bow alternates between sticking to the string and slipping across it.

This nonlinear friction mechanism generates self-sustaining oscillation.

A reduced Stribeck friction relationship:

\\[ \mu(v)= \mu_k+ (\mu_s-\mu_k) e^{-(v/v_s)^2} \\]

The friction force:

\\[ F_b= N\mu(v) \operatorname{sgn}(v) \\]

Where:

- \\(N\\) is bow normal force.
- \\(v\\) is relative bow/string velocity.
- \\(\mu_s\\) is static friction.
- \\(\mu_k\\) is kinetic friction.

For numerical simulation, smooth the sign function.

## **31. Native bow friction model**

```zig
const std = @import("std");

pub const BowFriction = struct {
    static_friction: f64 = 0.8,
    kinetic_friction: f64 = 0.25,

    stribeck_velocity: f64 = 0.05,

    smoothing_velocity: f64 = 0.001,

    pub fn force(
        self: BowFriction,
        bow_velocity: f64,
        string_velocity: f64,
        normal_force: f64,
    ) f64 {
        const relative =
            bow_velocity - string_velocity;

        const x =
            relative /
            @max(
                self.stribeck_velocity,
                1e-6,
            );

        const mu =
            self.kinetic_friction +
            (
                self.static_friction -
                self.kinetic_friction
            ) *
            @exp(-x * x);

        return
            @max(normal_force, 0.0) *
            mu *
            std.math.tanh(
                relative /
                @max(
                    self.smoothing_velocity,
                    1e-6,
                ),
            );
    }
};
```

This is a regularized friction model. It approximates stick-slip behavior but does not implement exact static sticking.

A more accurate model should include friction memory, rosin behavior and a coupled contact solver.

## **32. Bow interaction parameters**

| Parameter        | Musical result                    |
| ---------------- | --------------------------------- |
| Bow velocity     | Excitation speed and articulation |
| Bow pressure     | Friction strength                 |
| Bow position     | Harmonic content                  |
| Bow direction    | Attack and phrasing               |
| Rosin behavior   | Stick-slip transition             |
| String tension   | Pitch and impedance               |
| String stiffness | Inharmonicity                     |
| Body coupling    | Resonant coloration               |
| Finger pressure  | Damping and articulation          |

## **33. Implicit bow-string coupling**

At the bow contact point, string velocity depends on both incoming waves and applied force.

For an ideal string extending in two directions:

\\[ v_s=v\_{\mathrm{free}}+\frac{F_b}{2Z_s} \\]

Where:

\\[ Z_s=\sqrt{T\rho_L} \\]

The nonlinear equation becomes:

\\[ F_b= F\_{\mathrm{friction}} \left( v_b-v\_{\mathrm{free}}- \frac{F_b}{2Z_s} \right) \\]

This should be solved implicitly.

```zig
pub fn bowResidual(
    friction: BowFriction,
    force: f64,
    free_velocity: f64,
    bow_velocity: f64,
    normal_force: f64,
    impedance: f64,
) f64 {
    const string_velocity =
        free_velocity +
        force /
        (2.0 * @max(impedance, 1e-9));

    return force -
        friction.force(
            bow_velocity,
            string_velocity,
            normal_force,
        );
}
```

Because nonlinear friction can produce multiple mathematical solutions, the complete solver needs branch selection and continuity with the previous physical state.

This is an important distinction between a convincing bowed-string instrument and simply feeding noise into a resonator.

# **Part XIV — Acoustic tube modeling**

## **34. Wave propagation through air**

For a cylindrical acoustic tube:

\\[ Z_c=\frac{\rho c}{A} \\]

Where:

- \\(\rho\\) is air density.
- \\(c\\) is speed of sound.
- \\(A\\) is tube cross-sectional area.

The propagation delay:

\\[ D=\frac{Lf_s}{c} \\]

For an ideal open-open tube:

\\[ f_n=\frac{nc}{2L} \\]

For an ideal closed-open tube:

\\[ f_n=\frac{(2n-1)c}{4L} \\]

## **35. Native acoustic tube geometry**

```zig
const std = @import("std");

pub const Tube = struct {
    length: f64 = 0.5,
    radius: f64 = 0.01,

    air_density: f64 = 1.204,

    temperature_celsius: f64 = 20.0,

    pub fn soundSpeed(self: Tube) f64 {
        return 331.3 *
            @sqrt(
                1.0 +
                self.temperature_celsius /
                273.15,
            );
    }

    pub fn area(self: Tube) f64 {
        return std.math.pi *
            self.radius * self.radius;
    }

    pub fn impedance(self: Tube) f64 {
        return
            self.air_density *
            self.soundSpeed() /
            self.area();
    }

    pub fn openFrequency(self: Tube) f64 {
        return self.soundSpeed() /
            (2.0 * self.length);
    }

    pub fn closedFrequency(self: Tube) f64 {
        return self.soundSpeed() /
            (4.0 * self.length);
    }

    pub fn delaySamples(
        self: Tube,
        sample_rate: f64,
    ) f64 {
        return self.length *
            sample_rate /
            self.soundSpeed();
    }
};
```

End corrections, radiation losses, humidity and thermoviscous losses should be included in more accurate models.

# **Part XV — Acoustic scattering junctions**

## **36. Connecting tubes of different diameters**

When a traveling pressure wave encounters a change in acoustic impedance, part of the wave reflects and part transmits.

For two tubes:

\\[ R=\frac{Z_2-Z_1}{Z_2+Z_1} \\]

This is the pressure reflection coefficient for a wave incident from tube 1.

Pressure-wave scattering at an acoustic impedance discontinuity.

## **37. General multiport scattering junction**

For multiple connected tubes with incoming pressure waves \\(p_i^+\\):

\\[ p_J= \frac{ 2\sum_iY_ip_i^+ }{ \sum_iY_i } \\]

Where:

\\[ Y_i=\frac1{Z_i} \\]

The outgoing pressure wave:

\\[ p_i^-=p_J-p_i^+ \\]

### `acoustic_junction.zig`

```zig
pub fn scatter(
    comptime Ports: usize,
    incoming: [Ports]f64,
    impedance: [Ports]f64,
) [Ports]f64 {
    var weighted_pressure: f64 = 0.0;
    var admittance_sum: f64 = 0.0;

    for (
        incoming,
        impedance,
    ) |pressure, z| {
        const y = 1.0 / @max(z, 1e-9);

        weighted_pressure += pressure * y;
        admittance_sum += y;
    }

    const junction_pressure =
        2.0 * weighted_pressure /
        @max(admittance_sum, 1e-15);

    var outgoing: [Ports]f64 = undefined;

    for (&outgoing, incoming) |*out, inc| {
        out.* = junction_pressure - inc;
    }

    return outgoing;
}
```

This is a foundational lossless acoustic junction.

It can construct:

- Clarinet tone holes.
- Saxophone bore transitions.
- Trumpet valve networks.
- Trombone slide sections.
- Organ pipe networks.
- Vocal tract geometry.
- Branched acoustic cavities.

# **Part XVI — Woodwind reed synthesis**

## **38. Nonlinear reed airflow**

A single-reed instrument behaves as a pressure-controlled valve.

A reduced Bernoulli airflow model:

\\[ U= wh\sqrt{\frac{2|\Delta p|}{\rho}} \operatorname{sgn}(\Delta p) \\]

The reed opening decreases with pressure:

\\[ h= \max\left( 0,h_0-\frac{\Delta p}{K_p} \right) \\]

Where \\(K_p\\) is effective pressure stiffness.

## **39. Native reed valve**

```zig
pub const ReedValve = struct {
    width: f64 = 0.012,

    rest_opening: f64 = 0.0005,

    pressure_stiffness: f64 = 1e7,

    air_density: f64 = 1.204,

    pub fn flow(
        self: ReedValve,
        mouth_pressure: f64,
        bore_pressure: f64,
    ) f64 {
        const dp =
            mouth_pressure - bore_pressure;

        const opening = @max(
            0.0,
            self.rest_opening -
            dp / self.pressure_stiffness,
        );

        const velocity = @sqrt(
            2.0 * @abs(dp) /
            self.air_density,
        );

        const direction: f64 =
            if (dp >= 0.0) 1.0 else -1.0;

        return
            direction *
            self.width *
            opening *
            velocity;
    }
};
```

This is a quasistatic reed model. A more advanced reed should have its own mass, damping, stiffness and collision state.

## **40. Dynamic reed mechanics**

\\[ m_r\ddot x+ c_r\dot x+ k_rx= A_r\Delta p \\]

The effective opening becomes:

\\[ h=\max(0,h_0-x) \\]

This connects directly to our mechanical resonator and contact libraries.

### **Reed instrument research profiles**

| Instrument | Acoustic architecture                          |
| ---------- | ---------------------------------------------- |
| Clarinet   | Single reed and approximately cylindrical bore |
| Saxophone  | Single reed and approximately conical bore     |
| Oboe       | Double reed and conical bore                   |
| Bassoon    | Double reed and folded conical bore            |
| Harmonica  | Free reed                                      |
| Accordion  | Multiple free reeds                            |
| Sheng      | Free reeds coupled to acoustic pipes           |
| Duduk      | Double reed and cylindrical bore               |

Each instrument requires different excitation and bore geometry.

# **Part XVII — Brass instrument synthesis**

## **41. Lip-reed mechanics**

Brass instruments use the player's lips as a nonlinear vibrating valve.

A simplified lip oscillator:

\\[ m_l\ddot x+ c_l\dot x+ k_l(x-x_0) = A_l(p_m-p_b) \\]

The opening controls airflow into the bore.

Unlike a static reed valve, the lip has its own resonant frequency, which changes with embouchure.

```zig
const std = @import("std");

pub const LipParameters = struct {
    mass: f64 = 0.0001,

    resonance_hz: f64 = 220.0,

    damping_ratio: f64 = 0.1,

    rest_opening: f64 = 0.0002,

    width: f64 = 0.012,

    effective_area: f64 = 1e-4,

    pub fn stiffness(
        self: LipParameters,
    ) f64 {
        const omega =
            2.0 * std.math.pi *
            self.resonance_hz;

        return self.mass * omega * omega;
    }

    pub fn damping(
        self: LipParameters,
    ) f64 {
        return
            2.0 *
            self.damping_ratio *
            @sqrt(
                self.mass *
                self.stiffness(),
            );
    }
};
```

## **42. Brass bell radiation**

The expanding bell changes the acoustic impedance and radiation characteristics.

A realistic brass model should represent the bore as a sequence of cylindrical or conical segments.

```plaintext
Lip oscillator
      │
      ▼
Mouthpiece cavity
      │
      ▼
Leadpipe
      │
      ▼
Valve / slide network
      │
      ▼
Main bore
      │
      ▼
Expanding bell
      │
      ▼
Radiation filter
```

A detailed model can generate the bell's reflection filter offline from measured geometry or a one-dimensional acoustic transfer-matrix model.

### **Brass modeling targets**

| Instrument   | Physical emphasis                       |
| ------------ | --------------------------------------- |
| Trumpet      | Lip oscillation, valves and bell        |
| Trombone     | Continuously variable bore length       |
| French horn  | Long bore and bell radiation            |
| Tuba         | Large bore and low resonances           |
| Flugelhorn   | More conical bore                       |
| Didgeridoo   | Lip excitation and vocal-tract coupling |
| Natural horn | Harmonic resonance selection            |

# **Part XVIII — Flute and air-jet synthesis**

## **43. Air-jet instability**

Flutes generate sound through an unstable air jet interacting with an edge.

A classic reduced model uses a delayed acoustic feedback signal and a nonlinear jet transfer.

\\[ J(x)=x-x^3 \\]

```zig
pub fn jetNonlinearity(input: f64) f64 {
    const x = @max(
        -1.0, @min(1.0, input),
    );

    return x - x * x * x;
}
```

The jet propagation delay depends on the distance to the edge and the convection velocity:

\\[ T_j=\frac{d}{v_j} \\]

The resulting architecture:

```plaintext
Breath pressure
       │
       ▼
Jet velocity and turbulence
       │
       ▼
Jet propagation delay
       │
       ▼
Nonlinear edge interaction
       │
       ▼
Acoustic tube
       │
       └──── Feedback to jet
```

This is a starting point for a jet-drive model. Convective instability, mouth geometry, acoustic losses and the exact feedback topology still require implementation.

### **Air-jet instrument family**

| Instrument      | Modeling target               |
| --------------- | ----------------------------- |
| Concert flute   | Transverse jet and tone holes |
| Recorder        | Ducted jet                    |
| Shakuhachi      | Expressive edge excitation    |
| Pan flute       | Multiple stopped pipes        |
| Ocarina         | Helmholtz cavity              |
| Organ flue pipe | Sustained jet excitation      |
| Whistle         | Small resonant cavity         |

# **Part XIX — Acoustic cavities and Helmholtz resonance**

## **44. Helmholtz resonator**

A cavity connected to an opening behaves approximately like a mass-spring system.

\\[ f_H= \frac{c}{2\pi} \sqrt{\frac{A}{VL\_{\mathrm{eff}}}} \\]

Where:

- \\(A\\) is opening area.
- \\(V\\) is cavity volume.
- \\(L\_{\mathrm{eff}}\\) is effective neck length.

```zig
const std = @import("std");

pub fn helmholtzFrequency(
    sound_speed: f64,
    opening_area: f64,
    cavity_volume: f64,
    effective_neck_length: f64,
) f64 {
    return
        sound_speed /
        (2.0 * std.math.pi) *
        @sqrt(
            opening_area /
            (
                cavity_volume *
                effective_neck_length
            ),
        );
}
```

Applications include guitar bodies, ocarinas, bottle resonances, speaker enclosures and acoustic percussion cavities.

This primitive could also be integrated with MEGA Space for physically informed room and enclosure modeling.

# **Part XX — Drum membrane physics**

## **45. Circular membrane equation**

An ideal stretched membrane follows:

\\[ \rho_A u\_{tt}=T_A\nabla^2u \\]

Where:

- \\(\rho_A\\) is surface mass density in kg/m².
- \\(T_A\\) is membrane tension per unit length in N/m.

For a circular membrane:

\\[ f\_{mn}= \frac{\alpha\_{mn}}{2\pi R} \sqrt{\frac{T_A}{\rho_A}} \\]

The constants \\(\alpha\_{mn}\\) are zeros of Bessel functions.

## **46. Circular membrane modal constants**

| Mode  | Bessel root | Relative frequency |
| ----- | ----------- | ------------------ |
| (0,1) | 2.40483     | 1.000              |
| (1,1) | 3.83171     | 1.593              |
| (2,1) | 5.13562     | 2.136              |
| (0,2) | 5.52008     | 2.296              |
| (3,1) | 6.38016     | 2.653              |
| (1,2) | 7.01559     | 2.917              |
| (4,1) | 7.58834     | 3.155              |
| (2,2) | 8.41724     | 3.500              |

## **47. Native membrane geometry**

```zig
const std = @import("std");

pub const Membrane = struct {
    radius: f64 = 0.15,

    surface_density: f64 = 0.25,

    tension: f64 = 1000.0,

    pub fn modeFrequency(
        self: Membrane,
        bessel_root: f64,
    ) f64 {
        return
            bessel_root /
            (
                2.0 *
                std.math.pi *
                self.radius
            ) *
            @sqrt(
                self.tension /
                self.surface_density,
            );
    }

    pub fn fundamental(
        self: Membrane,
    ) f64 {
        return self.modeFrequency(
            2.4048255577,
        );
    }
};
```

## **48. Membrane designer**

### **Physical drumhead laboratory**

Membrane radius

15 cm

Membrane tension

1000 N/m

Surface mass density

0.25 kg/m²

Fundamental membrane mode

# **161.38 Hz**

| Mode 1 | 161.38 Hz |
| ------ | --------- |
| Mode 2 | 257.13 Hz |
| Mode 3 | 344.63 Hz |
| Mode 4 | 370.43 Hz |
| Mode 5 | 428.14 Hz |
| Mode 6 | 470.79 Hz |
| Mode 7 | 509.22 Hz |
| Mode 8 | 564.84 Hz |

Export membrane parametersIdeal circular membrane with a fixed boundary. Shell coupling, air loading, damping and nonlinear tension are not included.

## **49. Drumhead mode shapes**

Circular membranes have radial and angular mode shapes.

\\[ \phi\_{mn}(r,\theta)= J_m\left( \alpha\_{mn}\frac rR \right) \cos(m\theta) \\]

Mode (0,1)

Mode (1,1)

Mode (2,1)

Mode (0,2)

Mode (3,1)

Mode (1,2)

The strike location determines which modes receive energy.

A center strike strongly excites axisymmetric modes, while an off-center strike excites more angular modes.

# **Part XXI — Finite-difference physical synthesis**

## **50. Two-dimensional membrane simulation**

Modal synthesis is efficient, but it cannot easily reproduce every nonlinear interaction or changing geometry.

A finite-difference model discretizes the membrane into a grid.

The two-dimensional Laplacian:

\\[ \nabla^2u\_{i,j} \approx \frac{ u\_{i+1,j}+u\_{i-1,j}+ u\_{i,j+1}+u\_{i,j-1}-4u\_{i,j} }{h^2} \\]

A damped wave update:

\\[ u^{n+1}\_{i,j}= \frac{ 2u^n\_{i,j} -(1-\sigma k)u^{n-1}\_{i,j} +\lambda^2\Delta_du^n\_{i,j} }{ 1+\sigma k } \\]

Where:

\\[ \lambda=\frac{ck}{h} \\]

For a square grid with this explicit scheme, the stability condition is:

\\[ \lambda\leq\frac1{\sqrt2} \\]

## **51. Native membrane grid**

```zig
pub fn MembraneGrid(
    comptime Width: usize,
    comptime Height: usize,
) type {
    if (Width < 3 or Height < 3)
        @compileError("Grid too small");

    return struct {
        const Self = @This();

        const Count = Width * Height;

        buffers: [3][Count]f64 =
            [_][Count]f64{
                [_]f64{0.0} ** Count,
            } ** 3,

        previous: usize = 0,
        current: usize = 1,
        next: usize = 2,

        lambda_squared: f64 = 0.4,

        damping_dt: f64 = 0.0001,

        pub fn excite(
            self: *Self,
            x: usize,
            y: usize,
            displacement: f64,
        ) void {
            if (x == 0 or y == 0 or
                x >= Width - 1 or
                y >= Height - 1)
                return;

            self.buffers[self.current][
                y * Width + x
            ] += displacement;
        }

        pub fn step(self: *Self) void {
            const p =
                &self.buffers[self.previous];

            const c =
                &self.buffers[self.current];

            const n =
                &self.buffers[self.next];

            const l2 = @max(
                0.0,
                @min(0.5,
                    self.lambda_squared),
            );

            const d = @max(
                0.0, self.damping_dt,
            );

            for (1..Height - 1) |y| {
                for (1..Width - 1) |x| {
                    const i = y * Width + x;

                    const laplacian =
                        c[i - 1] +
                        c[i + 1] +
                        c[i - Width] +
                        c[i + Width] -
                        4.0 * c[i];

                    n[i] =
                        (
                            2.0 * c[i] -
                            (1.0 - d) * p[i] +
                            l2 * laplacian
                        ) /
                        (1.0 + d);
                }
            }

            const old = self.previous;

            self.previous = self.current;
            self.current = self.next;
            self.next = old;
        }

        pub fn pickup(
            self: *const Self,
            x: usize,
            y: usize,
        ) f64 {
            return self.buffers[self.current][
                y * Width + x
            ];
        }
    };
}
```

This implements a rectangular membrane with fixed zero-valued boundaries.

Circular boundaries, distributed force injection, physical scaling and shell interactions are additional requirements.

## **52. Computational requirements**

At 48 kHz:

| Grid resolution | Grid-point updates/sec |
| --------------- | ---------------------- |
| 16 × 16         | 12.29 million          |
| 32 × 32         | 49.15 million          |
| 64 × 64         | 196.61 million         |
| 128 × 128       | 786.43 million         |
| 256 × 256       | 3.15 billion           |

These are upper-bound grid-point counts before excluding boundary cells.

For a polyphonic instrument, high-resolution FDTD becomes expensive very quickly.

Use modal synthesis for most voices and reserve detailed grid simulation for flagship experimental instruments, offline model generation and selected high-quality modes.

# **Part XXII — Cymbal and gong physics**

## **53. Why cymbals are difficult to synthesize**

Cymbals are not simply collections of fixed metallic resonances.

Their characteristic sound includes:

- Dense inharmonic modes.
- Nonlinear energy transfer.
- Amplitude-dependent frequencies.
- Geometric curvature.
- Coupling between bending modes.
- Changing spectral density during decay.
- Complex acoustic radiation.

A linear modal bank can produce convincing bells and metallic bars, but a realistic cymbal benefits from nonlinear mode interaction.

## **54. Nonlinear modal coupling**

A reduced model:

\\[ \ddot q_i+ 2\gamma_i\dot q_i+ \omega_i^2q_i+ \alpha_iq_i^3+ \sum_j\beta\_{ij}q_iq_j^2 = F_i \\]

The nonlinear terms allow resonances to shift and exchange energy.

A conservative coupling potential for two modes:

\\[ V_c= \frac12\beta q_1^2q_2^2 \\]

The corresponding forces:

\\[ F_1=-\beta q_1q_2^2 \\]

\\[ F_2=-\beta q_2q_1^2 \\]

### **Native nonlinear coupling**

```zig
pub fn nonlinearCoupling(
    displacement_a: f64,
    displacement_b: f64,
    coupling: f64,
) [2]f64 {
    return .{
        -coupling *
            displacement_a *
            displacement_b *
            displacement_b,

        -coupling *
            displacement_b *
            displacement_a *
            displacement_a,
    };
}
```

Deriving both forces from the same potential helps maintain physical consistency.

However, an explicit update of these forces is not automatically energy preserving. A coupled integrator is still necessary.

## **55. Cymbal synthesis quality levels**

| Mode       | Architecture                               |
| ---------- | ------------------------------------------ |
| Vintage    | Multiple metallic oscillators and filters  |
| Modal      | 32–128 inharmonic resonances               |
| Hybrid     | Modal resonances and stochastic excitation |
| Nonlinear  | Interacting modal resonances               |
| Physical   | Nonlinear plate or shell simulation        |
| Laboratory | User-defined geometry and material         |

For our drum synthesizer, the hybrid modal approach will likely offer the best initial balance between sound quality and CPU usage.

# **Part XXIII — Physically informed stochastic percussion**

## **56. Shakers, rattles and granular collisions**

Instruments such as maracas, tambourines, cabasas and rattles contain many small objects that collide.

Simulating every particle may be unnecessary.

A physically informed stochastic model estimates collision density and energy.

For a Poisson collision process:

\\[ P(\text{collision in }dt)=1-e^{-\lambda dt} \\]

Where \\(\lambda\\) is collision rate.

```zig
pub const CollisionCloud = struct {
    energy: f64 = 0.0,

    decay_seconds: f64 = 0.15,

    collision_rate: f64 = 2000.0,

    rng: Random = .{},

    pub fn shake(
        self: *CollisionCloud,
        energy: f64,
    ) void {
        self.energy += @max(energy, 0.0);
    }

    pub fn process(
        self: *CollisionCloud,
        dt: f64,
    ) f64 {
        self.energy *= @exp(
            -dt /
            @max(self.decay_seconds, 1e-6),
        );

        const probability =
            1.0 -
            @exp(-self.collision_rate * dt);

        if (self.rng.uniform() < probability) {
            return
                @sqrt(self.energy) *
                self.rng.bipolar();
        }

        return 0.0;
    }
};
```

This uses the deterministic random generator from MEGA Modular.

It produces at most one collision event per timestep. High collision rates require a compound Poisson or other suitable approximation.

Feed the resulting impulses into shell and object resonators.

### **Stochastic percussion targets**

| Instrument   | Resonant architecture          |
| ------------ | ------------------------------ |
| Maracas      | Shell and seed collisions      |
| Cabasa       | Metallic bead collisions       |
| Tambourine   | Membrane and metallic jingles  |
| Sleigh bells | Multiple coupled bells         |
| Rainstick    | Sequential particle collisions |
| Guiro        | Scraping excitation            |
| Ratchet      | Repeated mechanical impacts    |
| Ocean drum   | Distributed rolling collisions |

# **Part XXIV — Sympathetic resonance**

## **57. Coupled strings and acoustic bodies**

A piano's strings interact through its bridge and soundboard.

A guitar's unplayed strings can vibrate in response to other strings.

A sitar uses sympathetic strings as an essential part of its sound.

The physical architecture should allow energy exchange rather than simply adding a tuned reverb.

For a network of mechanical modes:

\\[ \mathbf M\ddot{\mathbf q}+ \mathbf C\dot{\mathbf q}+ \mathbf K\mathbf q = \mathbf F \\]

The coupling matrix must be physically consistent.

For passive linear spring coupling, stiffness matrices should be symmetric and positive semidefinite, with appropriate boundary conditions.

## **58. Native spring coupling matrix**

```zig
pub fn springForces(
    comptime Count: usize,
    displacement: [Count]f64,
    coupling: [Count][Count]f64,
) [Count]f64 {
    var forces: [Count]f64 =
        [_]f64{0.0} ** Count;

    for (0..Count) |i| {
        for (i + 1..Count) |j| {
            const force =
                coupling[i][j] *
                (
                    displacement[j] -
                    displacement[i]
                );

            forces[i] += force;
            forces[j] -= force;
        }
    }

    return forces;
}
```

This evaluates equal-and-opposite spring forces between every pair.

For large systems, use sparse coupling lists rather than dense matrices.

The forces must be integrated using an appropriate coupled solver.

## **59. Sympathetic instrument applications**

| Instrument         | Coupling mechanism                |
| ------------------ | --------------------------------- |
| Grand piano        | Bridge and soundboard             |
| Upright piano      | Strings and cabinet               |
| Sitar              | Sympathetic string bank           |
| Sarangi            | Bowed and sympathetic strings     |
| Hardanger fiddle   | Resonant auxiliary strings        |
| Harp               | Shared soundboard                 |
| Guitar             | Bridge and body                   |
| Dulcimer           | Shared resonant structure         |
| Vibraphone         | Bars and resonant tubes           |
| Metallic sculpture | Interconnected mechanical objects |

# **Part XXV — Acoustic radiation and pickups**

## **60. Displacement is not necessarily the audio output**

A physically modeled object has displacement, velocity and acceleration.

Different transducers measure different aspects of its motion.

| Transducer           | Approximate sensitivity               |
| -------------------- | ------------------------------------- |
| Magnetic pickup      | Flux change, often velocity-dependent |
| Electrostatic pickup | Capacitance change                    |
| Piezoelectric pickup | Stress or strain                      |
| Contact microphone   | Mechanical vibration                  |
| Air microphone       | Acoustic pressure                     |
| Optical pickup       | Displacement or velocity              |
| Accelerometer        | Acceleration                          |

This is an important opportunity for original instrument design.

A steel bar can sound very different depending on whether it is captured through a microphone, magnetic pickup or contact sensor.

## **61. Piezoelectric pickup approximation**

A simplified piezoelectric model:

\\[ Q=dF \\]

Where \\(d\\) is an effective piezoelectric charge coefficient.

For an ideal open-circuit sensor:

\\[ V=\frac QC \\]

```zig
pub const PiezoPickup = struct {
    charge_coefficient: f64 = 200e-12,

    capacitance: f64 = 10e-9,

    pub fn voltage(
        self: PiezoPickup,
        force: f64,
    ) f64 {
        return
            self.charge_coefficient *
            force /
            @max(self.capacitance, 1e-15);
    }
};
```

A practical pickup also requires leakage, cable capacitance and amplifier input impedance.

Our existing virtual electronics library can model those components.

# **Part XXVI — MEGA Material instrument designer**

## **62. A programmable physical instrument**

The user should be able to construct an instrument from material, geometry, excitation and transduction.

```zig
pub const Material = struct {
    density: f64,

    young_modulus: f64,

    poisson_ratio: f64,

    loss_factor: f64,
};

pub const Geometry = union(enum) {
    string: struct {
        length: f64,
        radius: f64,
        tension: f64,
    },

    beam: struct {
        length: f64,
        width: f64,
        thickness: f64,
    },

    plate: struct {
        width: f64,
        length: f64,
        thickness: f64,
    },

    membrane: struct {
        radius: f64,
        tension: f64,
        surface_density: f64,
    },

    tube: struct {
        length: f64,
        radius: f64,
    },
};

pub const ExciterKind = enum {
    impulse,
    pluck,
    hammer,
    mallet,
    bow,
    reed,
    lip,
    air_jet,
    granular,
    external_audio,
    electromagnetic,
};

pub const PickupKind = enum {
    displacement,
    velocity,
    acceleration,
    magnetic,
    electrostatic,
    piezoelectric,
    acoustic,
};
```

## **63. Original instrument construction examples**

[Vintage Vibe Piano #600](https://images.openai.com/static-rsc-4/2z5Q7hfO5RE69YpSzA2bxFTnWXnjszB6VwsW20JYF37FN2axRr46SbKEbPa3-NCflxj9p5jVr1msm6kliLSSya4jM6xaRZXP-HJWT7LFbsbqPbliPkZiq9BYPa5VyVhyP9HM5Bq3ip9BPBJuoe_S5qGqQBK8ctzbxZyUCOHVt7Y?purpose=inline)

**Electromagnetic Tine**

Hammer → steel tine → magnetic pickup → tube amplifier.

[Vibraphone: Khám Phá Nhạc Cụ Bộ Gõ Độc Đáo](https://images.openai.com/static-rsc-4/ro3hcgFVV7n4P8u2CzmAYTCwZaa3PZkQmG-7J5y1PZ3XgQSxueyBnDZkYAk5LwFzIbl9Bvt6kGEpnAXBzzJdR9cJF2oLiRkRP0d3Iiuw_8p3QGsiRhSNzCWTau2rGt1huPxj161Wh9cMWJ0nR4SnzOu8Gjde1lKDn4imEdQI6l4?purpose=inline)

**Resonant Metal**

Mallet → aluminum beam → acoustic tube → microphone.

[Resonanzboden und Steg - KLAVIERLOFT](https://images.openai.com/static-rsc-4/s1MMkrSl4Hg82AvnEZa4uHz9PU0m-oH05Yt2h4GMt2XwWiIePwfLSxF9h6DzV8MZHJgeCi9hHy40lEGriT6GxiBA93gEY91qFlLk00FMAP33dyjQjQzaEepWEVtMjUnZ5haFWE9uXz5QKiQW9Y-g34c60ckZ9nKldTDSGXVYLYs?purpose=inline)

**Sympathetic Orchestra**

Multiple strings → shared bridge → coupled soundboard.

[Drewniany mikrofon kontaktowy Noisebox / generator szumów / eksperymentalny instrument dźwiękowy / pozytywka - Etsy Polska](https://images.openai.com/static-rsc-4/1OBTrr2JOIQZhpPk9V3wPddzsNtLgsgL9FK1bVtiQ_g2O4ski_yTmYBql9SArjk1wauP7qC_RVSmWU-bLbXDeZOdgF5sJiJJE_xbJkwq9g3goHAVc86G99AOy31CzEx5gW3kQtpP_U5Z57sWkIM1di28WxkQLc0_VXqh37tOTlI?purpose=inline)

**Mechanical Laboratory**

Coupled springs → metallic resonators → contact pickup.

These are physical reference objects for the proposed instrument designer.

The software should allow users to combine these structures in ways that would be difficult or impossible to manufacture.

# **Part XXVII — Original hybrid physical synthesizers**

## **64. Combine physical modeling with our existing electronic engines**

| Original instrument     | Architecture                                       |
| ----------------------- | -------------------------------------------------- |
| Physical 303            | Nonlinear string resonator → acid diode filter     |
| Buchla Metal            | Complex oscillator → metallic plate → optical gate |
| Electric Jupiter        | Analog polyphony → sympathetic strings             |
| FM Piano                | FM excitation → coupled tines                      |
| Spectral Gong           | Spectral excitation → nonlinear modal bank         |
| Optical Orchestra       | Optical spectral synthesis → acoustic bodies       |
| Magnetic Wave           | Wavetable → magnetic pickup model                  |
| Granular Harp           | Grain excitation → sympathetic strings             |
| Resonant Drum Machine   | Analog percussion → physical membranes             |
| Mechanical Prophet      | Dual VCO → coupled mechanical resonators           |
| Bowed Terrain           | Mathematical terrain → bow interaction             |
| Cosmic Brass            | Digital waveguide brass → vintage tape             |
| Physical Dub            | Acoustic cavities → spring reverb                  |
| Electric Marimba        | Tuned bars → magnetic pickup                       |
| Mechanical Organism     | Coupled nonlinear objects and chaos                |
| Infinite Strings        | Waveguides → spectral freeze                       |
| Analog Sculpture        | Voltage-controlled physical geometry               |
| Detroit Tines           | Electric piano modeling → BBD ensemble             |
| Physical Choir          | Reed and vocal-tract tube networks                 |
| Resonant Acid Orchestra | Polyphonic waveguides → analog filter cards        |

These would be original instruments, not emulations.

# **Part XXVIII — Studio Lab physical primitives**

## **65. Primitive registry**

| Primitive                       | Inputs                          | Outputs                |
| ------------------------------- | ------------------------------- | ---------------------- |
| `physical.mass`                 | Force                           | Velocity, displacement |
| `physical.spring`               | Displacement                    | Force                  |
| `physical.damper`               | Velocity                        | Force                  |
| `physical.contact`              | Relative position and velocity  | Force                  |
| `physical.friction`             | Relative velocity, normal force | Force                  |
| `physical.mode`                 | Force                           | Mechanical state       |
| `physical.modal_bank`           | Excitation                      | Resonant motion        |
| `physical.waveguide`            | Traveling wave                  | Traveling wave         |
| `physical.string`               | Excitation, geometry            | Vibration              |
| `physical.beam`                 | Material, geometry              | Modal profile          |
| `physical.plate`                | Material, geometry              | Modal profile          |
| `physical.membrane`             | Tension, geometry               | Modal profile          |
| `physical.tube`                 | Acoustic pressure               | Traveling wave         |
| `physical.scatter`              | Incoming waves, impedance       | Outgoing waves         |
| `physical.hammer`               | Strike velocity                 | Mechanical contact     |
| `physical.bow`                  | Bow motion                      | Friction interaction   |
| `physical.reed`                 | Pressure difference             | Airflow                |
| `physical.lip`                  | Pressure difference             | Lip movement           |
| `physical.jet`                  | Breath, acoustic feedback       | Excitation             |
| `physical.pickup.magnetic`      | Mechanical motion               | Voltage                |
| `physical.pickup.piezo`         | Force                           | Voltage                |
| `physical.pickup.electrostatic` | Mechanical motion               | Current                |
| `physical.cavity`               | Airflow                         | Pressure               |
| `physical.energy`               | Mechanical state                | Joules                 |
| `physical.couple`               | Physical objects                | Coupled system         |

## **66. Proposed Studio Lab physical language**

```plaintext
material steel {
    density = 7850 kg/m3;
    young_modulus = 200 GPa;
    poisson_ratio = 0.30;
}

object tine = beam {
    material = steel;
    length = 80 mm;
    width = 4 mm;
    thickness = 2 mm;
    boundary = cantilever;
}

object hammer = contact {
    mass = 8 g;
    material = felt;
    stiffness = 1e9;
    exponent = 2.5;
}

object pickup = magnetic {
    gap = 3 mm;
    turns = 1000;
}

connect hammer.contact <-> tine.excitation;
connect tine.motion -> pickup.motion;

output pickup.voltage;
```

This is proposed Studio Lab language syntax, not standard Zig.

The bidirectional connection represents a physical interaction that the graph compiler must solve simultaneously.

# **Part XXIX — Real-time numerical architecture**

## **67. Multirate simulation**

Different physical processes operate at dramatically different timescales.

| Process                            | Proposed simulation rate |
| ---------------------------------- | ------------------------ |
| Thermal behavior                   | 10–100 Hz                |
| Slow mechanical control            | 100–1,000 Hz             |
| Envelope and articulation          | 1–48 kHz                 |
| Linear modal resonators            | 48–96 kHz                |
| Digital waveguides                 | 48–192 kHz               |
| Nonlinear friction                 | 192–384 kHz where needed |
| Hammer contact                     | Adaptive or oversampled  |
| Nonlinear reed and lip interaction | 96–384 kHz where needed  |
| Detailed membrane simulation       | Stability-dependent      |
| Geometry and modal analysis        | Background or offline    |

These rates are starting design targets. Actual requirements depend on stiffness, bandwidth, numerical integration and acceptable error.

## **68. Choosing numerical solvers**

| Physical system                 | Preferred method                            |
| ------------------------------- | ------------------------------------------- |
| Linear modal resonator          | Exact state transition                      |
| Linear waveguide                | Delay and scattering                        |
| Linear RC/RL network            | Exact or trapezoidal                        |
| Nonlinear contact               | Implicit Newton or energy-based solver      |
| Nonlinear friction              | Implicit solve with branch continuity       |
| Conservative mechanical network | Symplectic or energy-preserving integration |
| Stiff dissipative system        | Implicit integration                        |
| Membrane grid                   | Stable FDTD                                 |
| Nonlinear plate                 | Energy-aware FDTD or modal reduction        |
| Large linear coupled network    | Sparse matrix or modal decomposition        |

The important principle is that we should not use RK4 for absolutely everything.

A physical modeling engine benefits from selecting the numerical method appropriate to each subsystem.

## **69. Energy-based validation**

For a passive mechanical system:

\\[ E\_{n+1}\leq E_n \\]

In the absence of excitation, assuming dissipative losses and no external parameter changes.

For an ideal lossless system:

\\[ E\_{n+1}=E_n \\]

For an externally excited system:

\\[ E\_{n+1}-E_n= W\_{\mathrm{input}}-W\_{\mathrm{loss}} \\]

We should expose energy diagnostics during instrument development.

This is particularly important for feedback, collision, bow friction, nonlinear cymbals and coupled resonators.

# **Part XXX — High-performance Zig modal processing**

## **70. Structure-of-arrays modal bank**

For large resonator populations, store coefficients and states in contiguous arrays.

```zig
pub fn ModalSoA(comptime N: usize) type {
    return struct {
        const Self = @This();

        x: [N]f64 = [_]f64{0.0} ** N,
        v: [N]f64 = [_]f64{0.0} ** N,

        a00: [N]f64 = undefined,
        a01: [N]f64 = undefined,
        a10: [N]f64 = undefined,
        a11: [N]f64 = undefined,

        inverse_stiffness: [N]f64 = undefined,

        excitation_gain: [N]f64 = undefined,
        pickup_gain: [N]f64 = undefined,

        pub fn process(
            self: *Self,
            force: f64,
        ) f64 {
            var output: f64 = 0.0;

            for (0..N) |i| {
                const equilibrium =
                    force *
                    self.excitation_gain[i] *
                    self.inverse_stiffness[i];

                const displacement =
                    self.x[i] - equilibrium;

                const velocity = self.v[i];

                self.x[i] =
                    equilibrium +
                    self.a00[i] * displacement +
                    self.a01[i] * velocity;

                self.v[i] =
                    self.a10[i] * displacement +
                    self.a11[i] * velocity;

                output +=
                    self.v[i] *
                    self.pickup_gain[i];
            }

            return output;
        }
    };
}
```

All coefficient arrays must be initialized before processing.

This organization is well suited to SIMD vectorization.

## **71. SIMD mode update**

```zig
pub fn updateModes(
    comptime Lanes: usize,

    x: @Vector(Lanes, f64),
    v: @Vector(Lanes, f64),

    equilibrium: @Vector(Lanes, f64),

    a00: @Vector(Lanes, f64),
    a01: @Vector(Lanes, f64),
    a10: @Vector(Lanes, f64),
    a11: @Vector(Lanes, f64),
) struct {
    x: @Vector(Lanes, f64),
    v: @Vector(Lanes, f64),
} {
    const displacement = x - equilibrium;

    return .{
        .x = equilibrium +
            a00 * displacement +
            a01 * v,

        .v =
            a10 * displacement +
            a11 * v,
    };
}
```

This can process multiple modes simultaneously using ARM NEON, AVX2 or other supported vector instruction sets.

## **72. Modal processing budget**

### **Physical synthesis workload estimator**

Active polyphonic voices

16

Modes per voice

64

Sample rate

48 kHz96 kHz

Oversampling

1×2×4×8×

Active mechanical modes

# **1,024**

Mode updates per second

# **49.15M**

Operation-count estimate, not a measured CPU benchmark. Linear modes generally do not need oversampling unless interacting with nonlinear subsystems.

### **Optimization priorities**

| Technique                | Benefit                                     |
| ------------------------ | ------------------------------------------- |
| SIMD across modes        | Parallel resonator updates                  |
| SIMD across voices       | Polyphonic efficiency                       |
| Mode pruning             | Remove inaudible resonances                 |
| Energy-based sleeping    | Skip decayed instruments                    |
| Shared body models       | Avoid redundant soundboard simulation       |
| Precomputed coefficients | No per-sample trigonometry                  |
| Sparse coupling          | Efficient physical networks                 |
| Local oversampling       | Limit cost to nonlinear interactions        |
| Modal reduction          | Replace detailed meshes with compact models |
| GPU offline analysis     | Geometry and large matrix processing        |
| ARM64 optimization       | Groovebox and mobile support                |
| Fixed-capacity pools     | Zero real-time allocations                  |

# **Part XXXI — Geometry-to-sound pipeline**

## **73. Integrate with our Zig 3D modeling technology**

There is an interesting connection between this project and your native Zig/Mach 3D modeling tools.

We could use procedural geometry to construct virtual instruments, then derive their acoustic behavior.

```plaintext
Procedural geometry / 3D mesh
             │
             ▼
Material assignment
             │
             ▼
Mechanical boundary conditions
             │
             ▼
Mass and stiffness matrices
             │
             ▼
Generalized eigenvalue solver
             │
             ▼
Modal frequencies and mode shapes
             │
             ▼
Excitation and pickup coupling
             │
             ▼
Compact real-time modal instrument
```

The generalized eigenvalue problem:

\\[ \mathbf K\boldsymbol\phi_i= \lambda_i\mathbf M\boldsymbol\phi_i \\]

The modal frequency:

\\[ f_i=\frac{\sqrt{\lambda_i}}{2\pi} \\]

This is the bridge between a geometric model and a playable acoustic instrument.

## **74. Modal asset representation**

```zig
pub const ModalAsset = struct {
    frequency_hz: []const f32,

    modal_mass: []const f32,

    decay_seconds: []const f32,

    excitation_weights: []const f32,

    pickup_weights: []const f32,

    geometry_id: u64,

    material_id: u64,
};
```

The expensive eigenvalue calculations can occur offline.

The resulting modal assets are loaded into a lightweight real-time synthesizer.

We should eventually be able to model a bell, alien metallic object, wooden structure or mechanical sculpture in our 3D editor and turn it into a playable instrument.

# **Part XXXII — Factory physical instrument collection**

## **75. First 48 instruments**

| Collection      | Instruments                                                                                                 |
| --------------- | ----------------------------------------------------------------------------------------------------------- |
| Plucked strings | Classical guitar, steel guitar, harp, sitar, koto, dulcimer                                                 |
| Bowed strings   | Violin, viola, cello, contrabass, bowed metal, bowed glass                                                  |
| Keyboard        | Grand piano, upright piano, tine piano, reed piano, clavinet, prepared piano                                |
| Mallets         | Marimba, vibraphone, xylophone, glockenspiel, tubular bells, wooden blocks                                  |
| Wind            | Clarinet, saxophone, oboe, bassoon, flute, recorder                                                         |
| Brass           | Trumpet, trombone, French horn, tuba, flugelhorn, didgeridoo                                                |
| Percussion      | Kick drum, snare drum, tom, tabla-inspired drum, gong, cymbal                                               |
| Experimental    | Coupled springs, metallic sculpture, glass plate, sympathetic machine, resonant cavity, impossible material |

These are proposed instrument families. The simpler modal instruments should be completed first, while expressive wind and bowed-string instruments will require substantially more development.

## **76. Detroit techno and electro physical presets**

| Preset                | Physical architecture                            |
| --------------------- | ------------------------------------------------ |
| Motor City Tines      | Electric piano and BBD ensemble                  |
| Detroit Metal         | Nonlinear metallic resonators                    |
| Warehouse Membrane    | Large damped drumhead                            |
| Electro String        | Stiff plucked string and analog filter           |
| Cosmic Vibraphone     | Aluminum bars and resonant tubes                 |
| Magnetic Bass         | Low string and nonlinear pickup                  |
| Industrial Gong       | Dense modal bank and tape saturation             |
| Acid Harp             | Plucked waveguide and diode ladder               |
| Electronic Tabla      | Membrane and nonlinear tension                   |
| Underground Bow       | Bowed string and spectral processing             |
| Detroit Bells         | Inharmonic modes and spring reverb               |
| Mechanical 909        | Membrane, noise and metallic resonances          |
| Cosmic Tine Orchestra | Layered electric piano and sympathetic strings   |
| Warehouse Springs     | Dispersive waveguide network                     |
| Motor City Physical   | Analog oscillator exciting mechanical structures |
| Liquid Brass          | Lip excitation and moving acoustic bore          |
| Electro Mallet        | Short nonlinear contact and metallic bar         |
| Infinite Harp         | Sympathetic waveguides and spectral freeze       |
| Industrial Glass      | Glass plate modes and nonlinear contact          |
| Resonant Future       | Procedurally generated acoustic geometry         |

# **Part XXXIII — Native repository architecture**

```plaintext
packages/
├── dsp-physical/
│   ├── core/
│   │   ├── units.zig
│   │   ├── physical_port.zig
│   │   ├── material.zig
│   │   ├── impedance.zig
│   │   └── energy.zig
│   │
│   ├── numerical/
│   │   ├── exact_state.zig
│   │   ├── implicit.zig
│   │   ├── symplectic.zig
│   │   ├── newton.zig
│   │   ├── sparse_matrix.zig
│   │   └── eigenvalue.zig
│   │
│   ├── mechanical/
│   │   ├── mass.zig
│   │   ├── spring.zig
│   │   ├── damper.zig
│   │   ├── contact.zig
│   │   ├── friction.zig
│   │   └── coupling.zig
│   │
│   ├── waveguide/
│   │   ├── delay.zig
│   │   ├── fractional_delay.zig
│   │   ├── dispersion.zig
│   │   ├── loss_filter.zig
│   │   ├── scattering.zig
│   │   └── termination.zig
│   │
│   ├── strings/
│   │   ├── geometry.zig
│   │   ├── pluck.zig
│   │   ├── stiffness.zig
│   │   ├── bowed.zig
│   │   └── sympathetic.zig
│   │
│   ├── modal/
│   │   ├── exact_mode.zig
│   │   ├── modal_bank.zig
│   │   ├── mode_shape.zig
│   │   ├── nonlinear_coupling.zig
│   │   └── modal_asset.zig
│   │
│   ├── geometry/
│   │   ├── beam.zig
│   │   ├── plate.zig
│   │   ├── shell.zig
│   │   ├── membrane.zig
│   │   └── mesh_to_modes.zig
│   │
│   ├── acoustics/
│   │   ├── tube.zig
│   │   ├── bore.zig
│   │   ├── junction.zig
│   │   ├── radiation.zig
│   │   ├── cavity.zig
│   │   └── tone_hole.zig
│   │
│   ├── excitation/
│   │   ├── hammer.zig
│   │   ├── mallet.zig
│   │   ├── bow.zig
│   │   ├── reed.zig
│   │   ├── lip.zig
│   │   ├── jet.zig
│   │   └── collision_cloud.zig
│   │
│   ├── transducers/
│   │   ├── magnetic.zig
│   │   ├── electrostatic.zig
│   │   ├── piezo.zig
│   │   ├── microphone.zig
│   │   └── loudspeaker.zig
│   │
│   └── fdtd/
│       ├── membrane_grid.zig
│       ├── plate_grid.zig
│       ├── boundaries.zig
│       └── excitation.zig
│
├── mega-physical/
│   ├── instruments/
│   │   ├── piano/
│   │   ├── electric_piano/
│   │   ├── strings/
│   │   ├── woodwind/
│   │   ├── brass/
│   │   ├── mallets/
│   │   ├── percussion/
│   │   └── experimental/
│   ├── materials/
│   ├── modal_assets/
│   ├── factory_presets/
│   ├── measurements/
│   ├── tests/
│   └── benchmarks/
│
└── studio-lab/
    ├── physical_editor/
    ├── geometry_editor/
    ├── energy_analyzer/
    ├── modal_visualizer/
    └── physical_graph_compiler/
```

# **Part XXXIV — Essential research literature**

## **77. Academic foundations**

| Reference                                                                       | Engineering application                     |
| ------------------------------------------------------------------------------- | ------------------------------------------- |
| Julius O. Smith — *Physical Audio Signal Processing*                            | Waveguides, scattering and string synthesis |
| Stefan Bilbao — *Numerical Sound Synthesis*                                     | FDTD and nonlinear physical models          |
| Fletcher and Rossing — *The Physics of Musical Instruments*                     | Acoustic instrument physics                 |
| Antoine Chaigne and Jean Kergomard — *Acoustics of Musical Instruments*         | Strings, tubes and instrument interactions  |
| Perry Cook — *Real Sound Synthesis for Interactive Applications*                | Physically informed synthesis               |
| Karplus and Strong — Digital synthesis of plucked-string and drum timbres       | Foundational feedback string algorithm      |
| McIntyre, Schumacher and Woodhouse — On the oscillations of musical instruments | Nonlinear acoustic excitation               |
| Smith — Physical modeling using digital waveguides                              | Waveguide architecture                      |
| Chaigne and Askenfelt — Numerical simulations of piano strings                  | Piano hammer-string modeling                |
| Woodhouse — Bowed-string dynamics                                               | Stick-slip friction                         |
| Bilbao and colleagues — Nonlinear plate and percussion research                 | Cymbal and gong modeling                    |
| Alfred Fettweis — Wave digital filters                                          | Passive physical network simulation         |

## **78. Open-source research resources**

| Resource                                                                                              | Application                                   |
| ----------------------------------------------------------------------------------------------------- | --------------------------------------------- |
| [Stanford Synthesis ToolKit](https://github.com/thestk/stk?utm_source=chatgpt.com)                    | Strings, brass, reeds and physical percussion |
| [Physical Audio Signal Processing](https://www.dsprelated.com/freebooks/pasp/?utm_source=chatgpt.com) | Waveguide and acoustic mathematics            |
| [FAUST](https://github.com/grame-cncm/faust?utm_source=chatgpt.com)                                   | Physical modeling DSP implementations         |
| [Mutable Instruments](https://github.com/pichenettes/eurorack?utm_source=chatgpt.com)                 | Modal and waveguide synthesis                 |
| [DaisySP](https://github.com/electro-smith/DaisySP?utm_source=chatgpt.com)                            | Embedded physical modeling primitives         |
| [Csound](https://github.com/csound/csound?utm_source=chatgpt.com)                                     | Physical synthesis opcode research            |
| [SuperCollider](https://github.com/supercollider/supercollider?utm_source=chatgpt.com)                | Resonator and synthesis graph architecture    |
| [SOFA Acoustics](https://www.sofacoustics.org/?utm_source=chatgpt.com)                                | Acoustic spatial data                         |
| [DAFx](https://www.dafx.de/?utm_source=chatgpt.com)                                                   | Physical and nonlinear DSP research           |
| [ngspice](https://ngspice.sourceforge.io/?utm_source=chatgpt.com)                                     | Electromechanical circuit comparison          |

These are established research starting points. Their current contents and individual licensing terms have not been freshly audited for this guide.

# **Part XXXV — Professional validation**

## **79. Native Zig unit tests**

```zig
const std = @import("std");

test "ideal string octave relationship" {
    var geometry = StringGeometry{};

    const f1 = geometry.fundamental();

    geometry.length *= 0.5;

    const f2 = geometry.fundamental();

    try std.testing.expectApproxEqAbs(
        2.0,
        f2 / f1,
        1e-10,
    );
}

test "membrane radius scaling" {
    var drum = Membrane{};

    const f1 = drum.fundamental();

    drum.radius *= 2.0;

    const f2 = drum.fundamental();

    try std.testing.expectApproxEqAbs(
        0.5,
        f2 / f1,
        1e-10,
    );
}

test "equal impedance junction" {
    const outgoing = scatter(
        2,
        .{ 1.0, 0.0 },
        .{ 100.0, 100.0 },
    );

    try std.testing.expectApproxEqAbs(
        @as(f64, 0.0),
        outgoing[0],
        1e-10,
    );

    try std.testing.expectApproxEqAbs(
        @as(f64, 1.0),
        outgoing[1],
        1e-10,
    );
}

test "contact cannot pull objects together" {
    const contact = Contact{};

    try std.testing.expectEqual(
        @as(f64, 0.0),
        contact.force(-0.001, 1.0),
    );
}

test "passive exact mode loses energy" {
    var mode = ExactMode{};

    try std.testing.expect(
        mode.configure(
            440.0, 1.0, 0.01, 48000.0,
        ),
    );

    mode.impulse(0.001);

    const initial = modeEnergy(mode);

    for (0..4800) |_| {
        _ = mode.process(0.0);
    }

    try std.testing.expect(
        modeEnergy(mode) < initial,
    );
}
```

## **80. Physical validation matrix**

| Test                | Acceptance criterion                      |
| ------------------- | ----------------------------------------- |
| String pitch        | Correct fundamental frequency             |
| Fractional delay    | Quantified tuning error                   |
| String decay        | Correct measured T60                      |
| Stiffness           | Correct inharmonic partial frequencies    |
| Hammer              | Physically plausible contact duration     |
| Contact             | No attractive collision force             |
| Bow                 | Stable stick-slip behavior                |
| Reed                | Correct pressure-flow relationship        |
| Brass               | Stable resonance and register transitions |
| Tube                | Correct acoustic impedance                |
| Scattering          | Conservation of acoustic power            |
| Membrane            | Correct modal frequency ratios            |
| FDTD                | Stable under supported parameters         |
| Modal synthesis     | Correct frequency and decay               |
| Mechanical coupling | Equal-and-opposite forces                 |
| Passive systems     | No artificial energy growth               |
| Pickup              | Correct displacement/velocity response    |
| Polyphony           | Independent physical states               |
| Oversampling        | Controlled nonlinear aliasing             |
| Real-time execution | Zero callback allocations                 |
| Performance         | Meet audio processing deadlines           |

# **Part XXXVI — Master development roadmap**

## **81. Recommended implementation order**

| Phase | Deliverable                        | Priority |
| ----- | ---------------------------------- | -------- |
| 1     | Exact modal resonator              | P0       |
| 2     | Fractional-delay waveguide         | P0       |
| 3     | Physical string geometry           | P0       |
| 4     | Plucked-string excitation          | P0       |
| 5     | Stiff-string dispersion            | P0       |
| 6     | Nonlinear contact solver           | P0       |
| 7     | Hammer and mallet excitation       | P0       |
| 8     | Beam and plate modal generation    | P0       |
| 9     | Magnetic and electrostatic pickups | P0       |
| 10    | Electric piano instruments         | P0       |
| 11    | Membrane and modal percussion      | P1       |
| 12    | Sympathetic resonator networks     | P1       |
| 13    | Acoustic tube scattering           | P1       |
| 14    | Reed and lip excitation            | P1       |
| 15    | Bowed-string nonlinear solver      | P1       |
| 16    | Acoustic body modeling             | P1       |
| 17    | Nonlinear cymbal synthesis         | P2       |
| 18    | FDTD membranes and plates          | P2       |
| 19    | Geometry-to-modal asset generation | P2       |
| 20    | Studio Lab physical editor         | P2       |

## **82. First flagship release**

### **MEGA Physical v0.1 development backlog**

0/20

Exact modal synthesis engine

Fractional-delay string waveguide

Frequency-dependent string damping

Physical pluck-position modeling

Stiff-string inharmonicity

Nonlinear hammer contact

Vibrating beam modal generator

Magnetic pickup

Electrostatic pickup

Piezoelectric pickup

Circular membrane modes

Sympathetic resonator bank

Electric piano voice

Mallet instrument voice

Physical percussion voice

Studio Lab primitive registration

Polyphonic voice integration

Energy conservation diagnostics

CLAP instrument wrapper

CPU and spectral benchmarks

Copy development backlog

# **Part XXXVII — The complete synthesis platform**

At this point, our proposed native Zig DAW encompasses nearly every major synthesis discipline.

| Engine          | Core technology                        |
| --------------- | -------------------------------------- |
| MEGA Analog     | Virtual electronic circuits            |
| MEGA Poly       | Polyphonic voice architectures         |
| MEGA West Coast | Nonlinear analog synthesis             |
| MEGA Antiquity  | Forgotten electronic instruments       |
| MEGA FM         | Operator-based synthesis               |
| MEGA Wave       | Wavetable and procedural oscillators   |
| MEGA Grain      | Granular and particle synthesis        |
| MEGA Spectral   | Frequency-domain synthesis             |
| MEGA Modular    | Programmable modular synthesis         |
| MEGA Ensemble   | Vintage electronic orchestras          |
| MEGA Physical   | Mechanical and acoustic synthesis      |
| MEGA Material   | Geometry-based instrument construction |
| MEGA Circuit    | Electrical component simulation        |
| MEGA Space      | Acoustic environments                  |
| MEGA Drive      | Nonlinear amplification                |
| MEGA Tape       | Magnetic recording physics             |
| MEGA Dynamics   | Dynamic signal processing              |
| Studio Lab      | Native programmable DSP development    |

The most powerful direction is to make these systems interoperable.

A user could build a physical string instrument with steel strings, a wooden soundboard, a magnetic pickup, a vintage tube amplifier, a Buchla wavefolder, a Roland filter, a tape echo and a spatial acoustic environment.

Every component would remain editable.

**Implementation status:** The mathematics and Zig functions above are original reference prototypes. They have not been compiled, benchmarked or calibrated against commercial instruments. Several kernels, particularly the exact linear modal resonator and lossless acoustic scattering junction, are relatively complete mathematical starting points. Nonlinear hammer, bow, reed and lip interactions still require coupled numerical solvers. The waveguide also requires pitch compensation and production-quality anti-aliasing. Material constants, pickup parameters and instrument profiles are illustrative.

# **Next major research direction — MEGA Electric**

I would now develop a dedicated collection of electromechanical instruments in considerably greater detail.

| Instrument          | Components to model                               |
| ------------------- | ------------------------------------------------- |
| Rhodes              | Hammer tips, tines, tone bars, magnetic pickup    |
| Wurlitzer           | Reed mechanics, electrostatic pickup, amplifier   |
| Clavinet            | Strings, hammer contact, pickup positions         |
| Pianet              | Adhesive pads, reed excitation                    |
| Hammond B3          | Tonewheels, leakage, key clicks, drawbars         |
| Leslie              | Rotating horn, drum, Doppler and cabinet          |
| Mellotron           | Individual tape transports and playback heads     |
| Chamberlin          | Electromechanical tape playback                   |
| Optigan             | Optical disc playback                             |
| Orchestron          | Optical sound generation                          |
| Yamaha CP-70        | Acoustic strings and piezoelectric pickups        |
| Hohner Guitaret     | Vibrating metal tines and pickup                  |
| Electric sitar      | String buzz, sympathetic strings and pickups      |
| Electric vibraphone | Tuned bars, resonator tubes and rotating shutters |

These instruments sit directly at the intersection of everything we have developed: physical mechanics, analog electronics, magnetic transduction, optical synthesis, vintage amplifiers, tape transport and acoustic resonance.

They would be an excellent foundation for a genuinely distinctive native instrument suite.