//! Zero-latency input color and tone controls in the channel, before its
//! level and send taps. The rack's Glowworm and this desk share the circuit
//! curves, stage memory and transformer. The desk omits its delayed dry path.
//! The old equalizers come from `heirloom` in the effects.
const std = @import("std");
const fx = @import("fx");
const d = fx.dsp;
const studio = fx.studio;
const heirloom = fx.heirloom;
const Pair = d.Pair;
const both = d.both;
const Module = @import("module.zig");
const Strip = @import("strip.zig");
const Desk = @This();
const Setup = d.Svf.Setup;
const sections = 7;

const Settings = struct {
    hp: f32 = 20,
    lp: f32 = 20000,
    hz: [4]f32 = @splat(0),
    gain: [4]f32 = @splat(0),
    shape: [4]f32 = @splat(0),
    style: i32 = 0,
    dip: f32 = 0,
    /// One of the old equalizers instead of all of the above.
    old: ?Old = null,

    const Old = struct { model: heirloom.Model, amp: heirloom.Amp, knobs: heirloom.Knobs };

    fn read(m: *const Module) Settings {
        var s = Settings{};
        if (m.nearest(Strip.eq_on) == 0) return s;
        if (heirloom.Model.at(@intCast(m.nearest(Strip.eq_model)))) |model| {
            s.old = .{ .model = model, .amp = .{ .on = m.nearest(Strip.eq_amp) != 0, .db = m.heard(Strip.eq_drive) * 0.1 }, .knobs = knobs(m) };
            return s;
        }
        s.hp = m.heard(Strip.hp);
        s.lp = m.heard(Strip.lp);
        s.dip = m.heard(Strip.dip) * 0.1;
        inline for (Strip.eq_gain, 0..) |index, i| s.gain[i] = m.heard(index) * 0.1;
        // No changes to a flat EQ need coefficient or meter work.
        if (s.gain[0] == 0 and s.gain[1] == 0 and s.gain[2] == 0 and s.gain[3] == 0 and s.dip == 0) return s;
        s.style = m.nearest(Strip.eq_style);
        inline for (0..4) |i| {
            s.hz[i] = m.heard(Strip.eq_hz[i]);
            s.shape[i] = m.heard(Strip.eq_shape[i]);
        }
        return s;
    }

    fn response(s: *const Settings, rate: f32) Response {
        var r = Response{ .rate = rate };
        if (s.old) |*o| {
            r.old = heirloom.Panel.of(o.model, o.knobs).plan(o.model, o.amp, rate);
            return r;
        }
        const flat = std.math.sqrt1_2;
        if (s.hp > 20) r.bands[0] = .init(.high, s.hp, flat, 0, rate);
        if (s.lp < 20000) r.bands[1] = .init(.low, s.lp, flat, 0, rate);
        for (s.gain, 0..) |db, i| {
            if (db == 0) continue;
            const edge = i == 0 or i == 3;
            const shelf = edge and s.shape[i] < 0.5;
            const kind: d.Svf.Kind = if (!shelf) .bell else if (i == 0) .low_shelf else .high_shelf;
            const base: f32 = if (edge) 1 else s.shape[i] * 0.1;
            const depth = @min(1, @abs(db) / 12);
            const q: f32 = if (shelf)
                switch (s.style) {
                    1 => 0.65 + 0.25 * depth,
                    2 => 0.54,
                    else => flat,
                }
            else switch (s.style) {
                1 => std.math.clamp(base * (0.45 + 2.15 * depth * depth), 0.2, 9),
                2 => @max(0.2, base * 0.55),
                else => base,
            };
            r.bands[2 + i] = .init(kind, s.hz[i], q, db, rate);
        }
        // A separate, higher, broad dip permits a low shelf boost with
        // attenuation just above the bass, without the two gains cancelling.
        if (s.dip > 0) r.bands[6] = .init(.bell, s.hz[0] * 2.25, 0.78, -s.dip, rate);
        return r;
    }
};

fn knobs(m: *const Module) heirloom.Knobs {
    var k = heirloom.Knobs{};
    inline for (0..4) |i| {
        k.hz[i] = m.heard(Strip.eq_hz[i]);
        k.db[i] = m.heard(Strip.eq_gain[i]) * 0.1;
    }
    k.bell = .{ m.nearest(Strip.eq_shape[0]) != 0, m.nearest(Strip.eq_shape[3]) != 0 };
    k.q = .{ m.heard(Strip.eq_shape[1]) * 0.1, m.heard(Strip.eq_shape[2]) * 0.1 };
    // At their ends they are off.
    const high = m.heard(Strip.hp);
    const low = m.heard(Strip.lp);
    if (high > 20) k.high = high;
    if (low < 20000) k.low = low;
    k.dip = m.heard(Strip.dip) * 0.1;
    const place = m.heard(Strip.dip_hz);
    if (place > 20) k.dip_hz = place;
    return k;
}
/// The model of a channel, and how its switches stand.
pub const Vintage = struct {
    model: heirloom.Model,
    panel: heirloom.Panel,
    pub fn of(m: *const Module) ?Vintage {
        const model = heirloom.Model.at(@intCast(m.nearest(Strip.eq_model))) orelse return null;
        return .{ .model = model, .panel = .of(model, knobs(m)) };
    }
};

/// The steady-state EQ curve, independent of nonlinear preamp drive, trim
/// and pan. The graph uses exactly the coefficients the processor targets.
pub const Response = struct {
    rate: f32,
    bands: [sections]?Setup = @splat(null),
    old: ?heirloom.Plan = null,

    pub fn of(m: *const Module) Response {
        return Settings.read(m).response(m.rate);
    }
    pub fn db(r: *const Response, hz: f32) f32 {
        if (r.old) |*p| return p.db(hz);
        const w = @tan(std.math.pi * std.math.clamp(hz / r.rate, 0, 0.49999));
        const w2 = w * w;
        var power: f32 = 1;
        for (r.bands) |band| {
            const s = band orelse continue;
            // Substitute j*tan(pi*f/fs) in the two-integrator response.
            // The denominator is already scaled by the setup's a1.
            const re = s.a3 - s.a1 * w2;
            const im = (1 - s.a1 - s.a3) * w;
            const x = s.m0 * re + s.m2 * s.a3;
            const y = s.m0 * im + s.m1 * s.a2 * w;
            power *= (x * x + y * y) / (re * re + im * im);
        }
        return 10 * @log10(@max(1e-12, power));
    }
};

/// Moving between two filter setups keeps the integrators running. On a
/// bypass change, morph the output mix only, retaining the same cutoff.
const Band = struct {
    state: d.Svf = .{},
    now: Setup = .{},
    target: Setup = .{},
    remaining: u32 = 0,
    on: bool = false,

    fn dry(s: Setup) Setup {
        return .{ .a1 = s.a1, .a2 = s.a2, .a3 = s.a3 };
    }
    fn set(b: *Band, setup: ?Setup, frames: u32) void {
        if (setup) |s| {
            if (b.on and std.meta.eql(s, b.target)) return;
            if (!b.on and b.remaining == 0) b.now = dry(s);
            b.target = s;
        } else {
            if (!b.on) return;
            b.target = dry(b.now);
        }
        b.on = setup != null;
        b.remaining = frames;
        if (frames == 0) b.now = b.target;
    }
    inline fn active(b: *const Band) bool {
        return b.on or b.remaining != 0;
    }
    inline fn tick(b: *Band, input: Pair) Pair {
        if (b.remaining != 0) {
            const step = 1 / @as(f32, @floatFromInt(b.remaining));
            b.remaining -= 1;
            if (b.remaining == 0) {
                if (!b.on) {
                    b.state = .{};
                    return input;
                }
                b.now = b.target;
            } else inline for (comptime std.meta.fieldNames(Setup)) |key| {
                const coefficient = &@field(b.now, key);
                coefficient.* += (@field(b.target, key) - coefficient.*) * step;
            }
        }
        return b.state.tick(&b.now, input);
    }
};

const Color = struct {
    const Choice = struct {
        model: usize = 0,
        iron: usize = 0,

        fn active(c: Choice) bool {
            return c.model != 0 or c.iron != 0;
        }
    };

    curves: *const [studio.Circuit.count]studio.Curve,
    stage: studio.Stage,
    core: studio.Iron = .{},
    winding: studio.Iron.Setup = .{},
    dc: Pair = both(0),
    choice: Choice = .{},
    requested: Choice = .{},
    db: f32 = 0,
    gain: f32 = 1,
    trim: f32 = 1,
    gain_to: f32 = 1,
    trim_to: f32 = 1,
    wet: f32 = 0,
    rate: f32 = 0,
    fade: f32 = 0,
    creep: f32 = 0,
    approach: f32 = 0,

    fn gains(c: *Color) void {
        c.gain_to = d.linear(c.db);
        // Match the span at a nominal -12 dB peak on the actual selected
        // curve. Loud hits can still compress and acquire harmonics.
        if (c.choice.model != 0) {
            const ends = c.stage.curve.at(Pair{ -0.25, 0.25 } * both(c.gain_to));
            c.trim_to = 0.5 / @max(0.01, (ends[1] - ends[0]) * c.stage.even);
        } else c.trim_to = 1 / c.gain_to;
    }

    fn select(c: *Color) void {
        c.choice = c.requested;
        c.dc = both(0);
        if (!c.choice.active()) return;
        if (c.choice.model != 0) {
            const kind = c.choice.model - 1;
            c.stage = .{ .curve = &c.curves[kind] };
            c.stage.set(@fromBackingInt(@intCast(kind)), 0, c.rate);
        }
        if (c.choice.iron != 0) {
            c.core = .{};
            c.winding = .init(c.choice.iron, c.rate);
        }
        c.gains();
        c.gain = c.gain_to;
        c.trim = c.trim_to;
    }

    fn begin(c: *Color, m: *const Module) void {
        c.requested = .{ .model = @intCast(m.nearest(Strip.preamp)), .iron = @intCast(m.nearest(Strip.iron)) };
        if (!c.requested.active() and !c.choice.active()) return;
        const db = m.heard(Strip.drive) * 0.1;
        if (c.rate != m.rate) {
            c.db = db;
            c.rate = m.rate;
            c.fade = 1 / (0.003 * m.rate);
            c.creep = d.corner(3, m.rate);
            c.approach = d.reach(6, m.rate);
            c.select();
        } else if (c.wet == 0 and !std.meta.eql(c.choice, c.requested)) {
            c.db = db;
            c.select();
        } else if (db != c.db) {
            c.db = db;
            c.gains();
        }
    }

    fn tick(c: *Color, x: Pair) Pair {
        // Fade fully dry before swapping a stage or a transformer. Rapid
        // changes replace the pending choice rather than restarting a ramp.
        if (!std.meta.eql(c.choice, c.requested)) {
            c.wet = @max(0, c.wet - c.fade);
            if (c.wet == 0) {
                c.select();
                return x;
            }
        } else c.wet = @min(1, c.wet + c.fade);
        c.gain += (c.gain_to - c.gain) * c.approach;
        c.trim += (c.trim_to - c.trim) * c.approach;
        var y = x * both(c.gain);
        if (c.choice.iron != 0) y = c.core.tick(&c.winding, y);
        if (c.choice.model != 0) y = c.stage.tick(y);
        c.dc += (y - c.dc) * both(c.creep);
        return x + ((y - c.dc) * both(c.trim) - x) * both(c.wet);
    }
};

color: Color,
last: Settings = .{},
bands: [sections]Band = @splat(.{}),
rack: heirloom.Rack = .{},
fresh: bool = true,

pub fn init() Desk {
    heirloom.Rack.prepare();
    const curves = studio.curves();
    return .{ .color = .{ .curves = curves, .stage = .{ .curve = &curves[0] } } };
}

pub fn begin(s: *Desk, m: *const Module) bool {
    s.color.begin(m);
    if (s.fresh and s.color.choice.active()) s.color.wet = 1;
    const controls = Settings.read(m);
    if (!std.meta.eql(s.last, controls)) {
        const response = controls.response(m.rate);
        const frames: u32 = if (s.fresh) 0 else @intFromFloat(0.005 * m.rate);
        for (&s.bands, response.bands) |*band, setup| band.set(setup, frames);
        s.rack.set(response.old, s.fresh);
        s.last = controls;
    }
    s.fresh = false;
    if (s.color.choice.active() or s.rack.active()) return true;
    for (&s.bands) |*band| if (band.active()) return true;
    return false;
}

pub fn tick(s: *Desk, input: Pair) Pair {
    // Reject invalid stereo frames before they can enter the transformer's
    // flux, stage memory or EQ integrators. Finite peaks retain full headroom.
    const x = Module.finite(input);
    var y = if (s.color.choice.active()) s.color.tick(x) else x;
    for (&s.bands) |*band| if (band.active()) {
        y = band.tick(y);
    };
    return if (s.rack.active()) s.rack.tick(y) else y;
}
