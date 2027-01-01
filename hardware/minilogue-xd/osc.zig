//! Scalar version of the Tide Pool Protein from src/protein/library.zig.
//! Each voice in the xd has its own oscillator instance. All frequencies
//! and envelopes are evaluated at the MULTI ENGINE's fixed 48 kHz rate.
const rate = 48000.0;
const semitones = blk: {
    var table: [152]f32 = undefined;
    for (&table, 0..) |*step, i| {
        step.* = 440.0 / rate * @exp2((@as(f32, @floatFromInt(i)) - 69.0) / 12.0);
    }
    break :blk table;
};

fn mix(a: f32, b: f32, f: f32) f32 {
    return a + (b - a) * f;
}

/// The xd sends the note in the high byte. The low byte interpolates to
/// the next semitone, including both endpoints per Korg's oscillator API.
pub fn pitchStep(pitch: u16) f32 {
    const note: usize = @min(150, pitch >> 8);
    const fine: f32 = @floatFromInt(pitch & 255);
    return @min(0.49, mix(semitones[note], semitones[note + 1], fine * (1.0 / 255.0)));
}

fn wrap(x: f32) f32 {
    return if (x >= 1) x - 1 else x;
}

// Same two-sample edge correction as sawAt in src/protein/run.zig.
// Skip the division away from the jump.
fn saw(p: f32, step: f32) f32 {
    var y = 2 * p - 1;
    if (p < step) {
        const d = 1 - p / step;
        y += d * d;
    } else if (p > 1 - step) {
        const d = 1 + (p - 1) / step;
        y -= d * d;
    }
    return y;
}

fn wave(p: f32, step: f32, shape: f32, width: f32) f32 {
    const base = saw(p, step);
    const pulse = base - saw(wrap(p + 1 - width), step) + 1 - 2 * width;
    return mix(base, pulse, shape);
}

const Controls = struct {
    detune: f32 = 1.00405,
    solo: f32 = 0,
    sub: f32 = 0,
    ring: f32 = 0,
    dark: f32 = 0,
    swell: f32 = 1,
    shape: f32 = 0.4,
    width: f32 = 0.5,
};

pub const Voice = struct {
    ctl: Controls = .{},
    phase: f32 = 0,
    second: f32 = 0,
    bass: f32 = 0,
    amount: f32 = 0.4,
    width: f32 = 0.5,
    lp: f32 = 0,
    ring_dc: f32 = 0,
    attack: f32 = 0,
    fresh: bool = true,

    pub fn set(v: *Voice, index: u16, value: u16) void {
        const x: f32 = @floatFromInt(value);
        const percent = @min(100, x) * 0.01;
        const knob = @min(1023, x) * (1.0 / 1023.0);
        switch (index) {
            0 => {
                // exp(cents * ln(2)/1200), within 0.002 cents for 0..30.
                const t = percent * 0.01732868;
                v.ctl.detune = 1 + t * (1 + 0.5 * t);
            },
            1 => v.ctl.solo = percent,
            2 => v.ctl.sub = percent * 0.75,
            3 => v.ctl.ring = percent,
            4 => v.ctl.dark = 0.96 * percent,
            5 => v.ctl.swell = 1 / @max(1.0, rate * percent * percent),
            6 => v.ctl.shape = knob,
            7 => v.ctl.width = 0.05 + 0.90 * knob,
            else => {},
        }
    }

    pub fn trigger(v: *Voice) void {
        v.* = .{ .ctl = v.ctl };
    }

    pub fn render(v: *Voice, pitch: u16, lfo: i32, out: []i32) void {
        if (out.len == 0) return;
        const c = v.ctl;
        const a = pitchStep(pitch);
        const b = @min(0.49, a * c.detune);
        const shape = @max(0, @min(1, c.shape + @as(f32, @floatFromInt(lfo)) * 0x1p-31));
        if (v.fresh) {
            v.amount = shape;
            v.width = c.width;
            v.fresh = false;
        }
        const inv = 1 / @as(f32, @floatFromInt(out.len));
        const ds = (shape - v.amount) * inv;
        const dw = (c.width - v.width) * inv;
        for (out) |*sample| {
            v.amount += ds;
            v.width += dw;
            const left = wave(v.phase, a, v.amount, v.width);
            const right = wave(v.second, b, v.amount, v.width);
            const base = mix((left + right) * 0.4, left * 0.8, c.solo);
            // Two nearly equal frequencies produce a slow beat. Remove the
            // product's DC component before adding it to the dry signal.
            const product = left * right;
            v.ring_dc += 0.0015 * (product - v.ring_dc);
            const mod = mix(base, (product - v.ring_dc) * 0.75, c.ring);
            const sub = 1 - @abs(v.bass * 4 - 2);
            const sound = mix(mod, sub * 0.8, c.sub);
            v.lp = mix(sound, v.lp, c.dark);
            v.attack = @min(1, v.attack + c.swell);
            const y = @max(-0.99, @min(0.99, v.lp * v.attack));
            sample.* = @intFromFloat(y * 0x1p31);
            v.phase = wrap(v.phase + a);
            v.second = wrap(v.second + b);
            v.bass = wrap(v.bass + a * 0.5);
        }
        v.amount = shape;
        v.width = c.width;
    }
};
