//! Equalizers, the auto filter, and what distorts.
const std = @import("std");
const d = @import("dsp.zig");
const heirloom = @import("heirloom.zig");
const Pair = d.Pair;
const Info = d.Info;
const Clock = d.Clock;
const Reader = d.Reader;
const both = d.both;

/// What a device has at its end to work as one of the old equalizers.
const vintage = [_]d.Param{ d.choice("MODEL", heirloom.Model.labels("Clean", heirloom.Model.free), 0), d.toggle("AMP", true), d.tenths("DRIVE DB", 0, 240, 0) };
const old_words = "vintage console inductor passive analog british american oak flint fern basalt clay";
const Old = struct {
    model: ?heirloom.Model = null,
    amp: heirloom.Amp = .{},
    bands: [heirloom.most]heirloom.Band = @splat(.{}),
    fn read(p: anytype) Old {
        return .{ .model = .at(p.pick("MODEL")), .amp = .{ .on = p.on("AMP"), .db = p.get("DRIVE DB") } };
    }
    fn plan(o: *const Old, rate: f32) ?heirloom.Plan {
        return .init(o.model orelse return null, &o.bands, o.amp, rate);
    }
};

pub const Eq8 = struct {
    bands: [count][4]d.Svf = @splat(@splat(.{})),
    setups: [count][4]d.Svf.Setup = undefined,
    /// How many filters stand in each band. Without any it is not heard.
    stages: [count]usize = @splat(0),
    out: f32 = 1,
    /// Its bells and shelves as an old circuit, and how much of that is heard.
    rack: heirloom.Rack = .{},
    old: Old = .{},
    joined: [count]bool = @splat(false),
    wet: f32 = 0,
    step: f32 = 0,
    fresh: bool = true,
    const count = 8;
    const types = [_][]const u8{ "Off", "Low cut", "Low cut 48", "Low shelf", "Bell", "Notch", "High shelf", "High cut", "High cut 48" };
    const own = blk: {
        var a: [4 * count + 1 + vintage.len]d.Param = undefined;
        for ([_]i32{ 3, 4, 4, 6, 0, 0, 0, 0 }, [_]i32{ 100, 400, 1500, 6000, 40, 250, 3000, 12000 }, 0..) |kind, hz, i| {
            const n = std.fmt.comptimePrint(" {d}", .{i + 1});
            a[4 * i] = d.choice("TYPE" ++ n, &types, kind);
            a[4 * i + 1] = d.curved("FREQ" ++ n, 20, 20000, hz);
            a[4 * i + 2] = d.tenths("GAIN" ++ n, -150, 150, 0);
            a[4 * i + 3] = .{ .name = "Q" ++ n, .min = 10, .max = 1800, .initial = 71, .log = true, .digits = 2 };
        }
        a[4 * count] = d.tenths("OUT DB", -240, 240, 0);
        a[4 * count + 1 ..].* = vintage;
        break :blk a;
    };
    pub const info = Info{ .name = "Eight Peaks", .what = "8-band EQ", .words = "eight band equalizer " ++ old_words, .params = &own };
    pub fn init(_: std.mem.Allocator, _: f32) !Eq8 {
        heirloom.Rack.prepare();
        return .{};
    }
    pub fn begin(s: *Eq8, p: Reader(info.params), c: *const Clock) void {
        s.out = p.gain("OUT DB");
        var old = Old.read(p);
        inline for (0..count) |i| {
            const n = comptime std.fmt.comptimePrint(" {d}", .{i + 1});
            const hz = p.get("FREQ" ++ n);
            const db = p.get("GAIN" ++ n);
            const q = p.get("Q" ++ n);
            const kind = p.pick("TYPE" ++ n);
            const stages: usize = switch (kind) {
                0 => 0,
                2, 8 => 4,
                else => 1,
            };
            // A band that comes back does not begin with old sound.
            const joins = kind == 3 or kind == 4 or kind == 6;
            if (stages > s.stages[i] or (joins and s.wet == 1 and old.model == null)) s.bands[i] = @splat(.{});
            s.joined[i] = joins;
            if (joins) old.bands[i] = .{ .kind = if (kind == 3) .low else if (kind == 4) .bell else .high, .hz = hz, .db = db, .q = q };
            s.stages[i] = stages;
            // The steep ones are four in a row, and only the sharpest follows Q.
            const steep = [_]f32{ 0.5098, 0.6013, 0.9, 2.5629 * q / std.math.sqrt1_2 };
            for (s.setups[i][0..stages], 0..) |*x, k| x.* = switch (kind) {
                1 => .init(.high, hz, q, 0, c.rate),
                2 => .init(.high, hz, steep[k], 0, c.rate),
                3 => .init(.low_shelf, hz, q, db, c.rate),
                4 => .init(.bell, hz, q, db, c.rate),
                5 => .init(.notch, hz, q, 0, c.rate),
                6 => .init(.high_shelf, hz, q, db, c.rate),
                7 => .init(.low, hz, q, 0, c.rate),
                else => .init(.low, hz, steep[k], 0, c.rate),
            };
        }
        if (old.model != null and (s.wet == 0 or !std.meta.eql(old, s.old))) {
            if (s.wet == 0) s.rack = .{};
            s.rack.set(old.plan(c.rate), s.wet == 0);
        }
        s.old = old;
        s.step = (if (old.model == null) @as(f32, -1) else 1) / (0.02 * c.rate);
        if (s.fresh and old.model != null) s.wet = 1;
        s.fresh = false;
    }
    pub fn tick(s: *Eq8, in: Pair, _: Pair, _: f32) Pair {
        var x = in;
        if (s.wet > 0 or s.old.model != null) {
            for (&s.bands, &s.setups, s.stages, s.joined) |*band, *setup, n, joined| if (!joined) for (band[0..n], setup[0..n]) |*f, *k| {
                x = f.tick(k, x);
            };
            const y = s.rack.tick(x);
            s.wet = std.math.clamp(s.wet + s.step, 0, 1);
            if (s.wet == 1) return y * both(s.out);
            for (&s.bands, &s.setups, s.joined) |*band, *setup, joined| if (joined) {
                x = band[0].tick(&setup[0], x);
            };
            return (x + (y - x) * both(s.wet)) * both(s.out);
        }
        for (&s.bands, &s.setups, s.stages) |*band, *setup, n| for (band[0..n], setup[0..n]) |*f, *k| {
            x = f.tick(k, x);
        };
        return x * both(s.out);
    }
};

pub const Eq3 = struct {
    split: d.Split = .{},
    setup: d.Split.Setup = .{},
    gains: [3]f32 = @splat(1),
    want: [3]f32 = @splat(1),
    near: f32 = 1,
    rack: heirloom.Rack = .{},
    old: Old = .{},
    fresh: bool = true,
    /// As far as every old circuit goes down. From there on the split takes over, so
    /// that a kill is still a kill.
    const floor: f32 = -18;
    pub const info = Info{ .name = "Three Rivers", .what = "3-band EQ", .words = "three band equalizer kill " ++ old_words, .params = &(.{
        d.range("LOW", 0, 200, 100),       d.range("MID", 0, 200, 100),            d.range("HIGH", 0, 200, 100),
        d.toggle("CUT LOW", false),        d.toggle("CUT MID", false),             d.toggle("CUT HIGH", false),
        d.curved("LOW HZ", 50, 1000, 250), d.curved("HIGH HZ", 1000, 18000, 2500),
    } ++ vintage) };
    pub fn init(_: std.mem.Allocator, _: f32) !Eq3 {
        heirloom.Rack.prepare();
        return .{};
    }
    pub fn begin(s: *Eq3, p: Reader(info.params), c: *const Clock) void {
        const low = p.get("LOW HZ");
        const high = p.get("HIGH HZ");
        s.setup = .init(low, high, c.rate);
        var want = [3]f32{ if (p.on("CUT LOW")) 0 else p.part("LOW"), if (p.on("CUT MID")) 0 else p.part("MID"), if (p.on("CUT HIGH")) 0 else p.part("HIGH") };
        var old = Old.read(p);
        if (old.model != null) {
            const middle = @sqrt(low * high);
            old.bands[0..3].* = .{
                .{ .kind = .low, .hz = low, .q = heirloom.half },
                .{ .kind = .bell, .hz = middle, .q = std.math.clamp(middle / @max(1, high - low), 0.35, 4) },
                .{ .kind = .high, .hz = high, .q = heirloom.half },
            };
            const least = comptime std.math.pow(f32, 10, floor / 20.0);
            for (&want, old.bands[0..3]) |*w, *b| {
                b.db = d.decibels(@max(least, w.*));
                w.* = @min(1, w.* / least);
            }
        }
        if (s.fresh or !std.meta.eql(old, s.old)) s.rack.set(old.plan(c.rate), s.fresh);
        s.old = old;
        s.fresh = false;
        s.want = want;
        // The switches fade too.
        s.near = d.reach(4, c.rate);
    }
    pub fn tick(s: *Eq3, x: Pair, _: Pair, _: f32) Pair {
        const bands = s.split.tick(&s.setup, x);
        for (&s.gains, s.want) |*g, w| g.* = if (@abs(w - g.*) < 1e-5) w else g.* + (w - g.*) * s.near;
        const y = bands[0] * both(s.gains[0]) + bands[1] * both(s.gains[1]) + bands[2] * both(s.gains[2]);
        return if (s.rack.active()) s.rack.tick(y) else y;
    }
};

/// A filter moved by the level of its input and by a slow wave.
pub const AutoFilter = struct {
    filters: [2][2]d.Svf = @splat(@splat(.{})),
    setups: [2][2]d.Svf.Setup = undefined,
    lfo: d.Lfo = .{},
    count: u32 = 0,
    rate: f32 = 48000,
    kind: d.Svf.Kind = .low,
    steep: bool = false,
    octaves: f32 = 10,
    q: f32 = 1,
    drive: f32 = 0,
    reach: f32 = 0,
    sway: f32 = 0,
    shape: usize = 0,
    apart: f32 = 0,
    attack: f32 = 1,
    release: f32 = 1,
    sided: bool = false,
    env: f32 = 0,
    pub const info = Info{ .name = "Moon Tide", .what = "Moving filter", .words = "auto filter wah envelope lfo", .side = "Side", .cv = "Cutoff", .env = "Env", .mix = 100, .params = &.{
        d.choice("MODE", &.{ "Low", "Band", "High", "Notch" }, 0),                                   d.choice("SLOPE", &.{ "12 dB", "24 dB" }, 1), d.curved("CUTOFF", 20, 20000, 800),
        d.knob("RESO", 30),                                                                          d.knob("DRIVE", 0),                           d.range("ENV AMT", -100, 100, 30),
        d.fine("ATTACK", 1, 5000, 60),                                                               d.curved("RELEASE", 1, 3000, 200),            d.range("LFO AMT", -100, 100, 0),
        d.Param{ .name = "LFO HZ", .min = 1, .max = 3000, .initial = 50, .log = true, .digits = 2 }, d.choice("LFO SYNC", &d.sync_names, 0),       d.choice("SHAPE", &d.shapes, 0),
        d.range("PHASE", 0, 360, 0),
    } };
    pub fn begin(s: *AutoFilter, p: Reader(info.params), c: *const Clock) void {
        s.rate = c.rate;
        s.kind = @fromBackingInt(@intCast(p.pick("MODE")));
        s.steep = p.on("SLOPE");
        s.octaves = @log2(p.get("CUTOFF"));
        s.q = 0.6 * std.math.pow(f32, 40, p.part("RESO"));
        s.drive = p.part("DRIVE");
        s.reach = p.part("ENV AMT") * 7;
        s.sway = p.part("LFO AMT") * 4;
        s.shape = p.pick("SHAPE");
        s.apart = p.get("PHASE") / 360;
        s.attack = d.reach(p.get("ATTACK"), c.rate);
        s.release = d.reach(p.get("RELEASE"), c.rate);
        s.sided = c.sided;
        s.lfo.begin(c, p.get("LFO HZ"), p.pick("LFO SYNC"));
        s.count = 0;
    }
    pub fn tick(s: *AutoFilter, in: Pair, side: Pair, cv: f32) Pair {
        const level = d.loudest(if (s.sided) side else in);
        s.env += (@min(1, level) - s.env) * if (level > s.env) s.attack else s.release;
        // Four frames are too short to hear a step.
        if (s.count % 4 == 0) for (&s.setups, 0..) |*setup, ch| {
            const wave = if (s.sway == 0) 0 else s.sway * s.lfo.at(s.shape, if (ch == 0) 0 else s.apart);
            const hz = @exp2(std.math.clamp(s.octaves + s.env * s.reach + wave + cv * 4, 4, 14.4));
            setup.* = .{ .init(s.kind, hz, s.q, 0, s.rate), if (s.steep) .init(s.kind, hz, std.math.sqrt1_2, 0, s.rate) else .{} };
        };
        s.count +%= 1;
        s.lfo.next();
        var x = in;
        if (s.drive > 0) x = d.tanh(x * both(1 + 11 * s.drive)) * both(1 / @sqrt(1 + 11 * s.drive));
        var out: Pair = undefined;
        inline for (0..2) |ch| {
            const f = &s.filters[ch];
            var y = f[0].tick(&s.setups[ch][0], x);
            // The states run on, so that the slope can change at any time.
            const z = f[1].tick(&s.setups[ch][1], y);
            if (s.steep) y = z;
            out[ch] = y[ch];
        }
        return out;
    }
};

/// Eight curves at twice the rate.
pub const Saturator = struct {
    twice: d.Twice = .{},
    past: d.Line,
    kind: usize = 0,
    drive: f32 = 1,
    bias: f32 = 0,
    rest: f32 = 0,
    out: f32 = 1,
    soft: bool = false,
    steady: Pair = both(0),
    creep: f32 = 0,
    before: d.Svf = .{},
    after: d.Svf = .{},
    before_setup: d.Svf.Setup = .{},
    after_setup: d.Svf.Setup = .{},
    pub const info = Info{ .name = "Hearth", .what = "Saturation", .words = "saturator warm waveshaper drive", .cv = "Drive", .mix = 100, .params = &.{
        d.choice("CURVE", &.{ "Warm", "Tube", "Medium", "Hard", "Sine fold", "Fold", "Rectify", "Clip" }, 0), d.tenths("DRIVE DB", 0, 360, 60),      d.range("BIAS", -100, 100, 0),
        d.tenths("COLOR DB", -120, 120, 0),                                                                   d.curved("COLOR HZ", 100, 8000, 1500), d.toggle("SOFT CLIP", true),
        d.tenths("OUT DB", -360, 120, -30),
    } };
    pub fn init(alloc: std.mem.Allocator, _: f32) !Saturator {
        return .{ .past = try .init(alloc, d.Twice.delay + 1) };
    }
    pub fn deinit(s: *Saturator, alloc: std.mem.Allocator) void {
        s.past.deinit(alloc);
    }
    pub fn begin(s: *Saturator, p: Reader(info.params), c: *const Clock) void {
        s.kind = p.pick("CURVE");
        s.drive = p.gain("DRIVE DB");
        s.bias = p.part("BIAS") * 0.7;
        s.out = p.gain("OUT DB");
        s.soft = p.on("SOFT CLIP");
        s.creep = d.corner(8, c.rate);
        // Lifted before and lowered after, so that only the distortion changes.
        s.before_setup = .init(.bell, p.get("COLOR HZ"), 0.7, p.get("COLOR DB"), c.rate);
        s.after_setup = .init(.bell, p.get("COLOR HZ"), 0.7, -p.get("COLOR DB"), c.rate);
    }
    fn shape(s: *Saturator, x: Pair) Pair {
        const one = both(1);
        return switch (s.kind) {
            0 => x / @sqrt(one + x * x),
            // The lower half bends earlier.
            1 => blk: {
                const low = d.tanh(x * both(1.6)) * both(0.625);
                const high = both(1.2) * d.tanh(x * both(1.0 / 1.2));
                break :blk @select(f32, x < both(0), low, high);
            },
            2 => d.tanh(x),
            3 => blk: {
                const y = d.limit(x, 1.5);
                break :blk y - y * y * y * both(4.0 / 27.0);
            },
            4 => @sin(x * both(std.math.pi / 2.0)),
            5 => blk: {
                const t = x * both(0.25) + both(0.25);
                break :blk both(4) * @abs(t - @floor(t) - both(0.5)) * both(-1) + one;
            },
            6 => d.tanh(@abs(x)) * both(2) - one,
            else => d.limit(x, 1),
        };
    }
    pub fn tick(s: *Saturator, x: Pair, _: Pair, cv: f32) Pair {
        s.past.push(x);
        const drive = if (cv == 0) s.drive else s.drive * d.linear(cv * 24);
        const y = s.twice.run(s.before.tick(&s.before_setup, x) * both(drive) + both(s.bias), s, shape);
        s.steady += (y - s.steady) * both(s.creep);
        const z = s.after.tick(&s.after_setup, y - s.steady) * both(s.out);
        return if (s.soft) d.tanh(z) else z;
    }
    pub fn dry(s: *const Saturator, _: Pair) Pair {
        return s.past.tap(d.Twice.delay);
    }
    pub fn behind(_: Reader(info.params), _: f32) u32 {
        return d.Twice.delay;
    }
};

pub const Pedal = struct {
    twice: d.Twice = .{},
    past: d.Line,
    kind: usize = 0,
    gain: f32 = 1,
    tight: d.Svf = .{},
    tight_setup: d.Svf.Setup = .{},
    tones: [4]d.Svf = @splat(.{}),
    tone_setups: [4]d.Svf.Setup = @splat(.{}),
    sub: d.Svf = .{},
    sub_setup: d.Svf.Setup = .{},
    deep: bool = false,
    steady: Pair = both(0),
    creep: f32 = 0,
    out: f32 = 1,
    pub const info = Info{ .name = "Rust Dragon", .what = "Drive and fuzz", .words = "pedal overdrive distortion", .cv = "Gain", .mix = 100, .params = &.{
        d.choice("TYPE", &.{ "Overdrive", "Distortion", "Fuzz" }, 0), d.knob("GAIN", 40),                 d.tenths("BASS", -150, 150, 0),
        d.tenths("MID", -150, 150, 0),                                d.curved("MID HZ", 200, 4000, 800), d.tenths("TREBLE", -150, 150, 0),
        d.toggle("SUB", false),                                       d.tenths("OUT DB", -360, 120, -60),
    } };
    pub fn init(alloc: std.mem.Allocator, _: f32) !Pedal {
        return .{ .past = try .init(alloc, d.Twice.delay + 1) };
    }
    pub fn deinit(s: *Pedal, alloc: std.mem.Allocator) void {
        s.past.deinit(alloc);
    }
    pub fn begin(s: *Pedal, p: Reader(info.params), c: *const Clock) void {
        s.kind = p.pick("TYPE");
        s.gain = p.part("GAIN") * ([_]f32{ 40, 54, 66 })[s.kind];
        s.tight_setup = .init(.high, ([_]f32{ 240, 120, 40 })[s.kind], 0.6, 0, c.rate);
        s.tone_setups = .{ .init(.low_shelf, 150, 0.7, p.get("BASS"), c.rate), .init(.bell, p.get("MID HZ"), 0.8, p.get("MID"), c.rate), .init(.high_shelf, 3200, 0.7, p.get("TREBLE"), c.rate), .init(.low, ([_]f32{ 6500, 8500, 5000 })[s.kind], 0.7, 0, c.rate) };
        s.sub_setup = .init(.low, 110, 0.7, 0, c.rate);
        s.deep = p.on("SUB");
        s.creep = d.corner(10, c.rate);
        s.out = p.gain("OUT DB");
    }
    fn shape(s: *Pedal, x: Pair) Pair {
        return switch (s.kind) {
            // Diodes that are not quite the same.
            0 => @select(f32, x < both(0), d.tanh(x) * both(0.85), x / @sqrt(both(1) + x * x)),
            1 => d.limit(d.tanh(x * both(0.8)) * both(1.25), 1),
            else => d.tanh(x * both(2) + both(0.6)) * both(0.9) + d.tanh(x * both(0.2)) * both(0.3),
        };
    }
    pub fn tick(s: *Pedal, x: Pair, _: Pair, cv: f32) Pair {
        s.past.push(x);
        const gain = d.linear(s.gain + cv * 24);
        var y = s.twice.run(s.tight.tick(&s.tight_setup, x) * both(gain), s, shape);
        s.steady += (y - s.steady) * both(s.creep);
        y -= s.steady;
        const low = s.sub.tick(&s.sub_setup, x);
        if (s.deep) y += d.tanh(low * both(2.5)) * both(0.8);
        for (&s.tones, &s.tone_setups) |*f, *k| y = f.tick(k, y);
        return y * both(s.out);
    }
    pub fn dry(s: *const Pedal, _: Pair) Pair {
        return s.past.tap(d.Twice.delay);
    }
    pub fn behind(_: Reader(info.params), _: f32) u32 {
        return d.Twice.delay;
    }
};

/// Fewer bits and fewer samples.
pub const Crusher = struct {
    phase: f32 = 1,
    step: f32 = 1,
    jitter: f32 = 0,
    wait: f32 = 1,
    held: Pair = both(0),
    noise: d.Noise = .{},
    steps: f32 = 128,
    curve: bool = false,
    before: [2]d.Svf = @splat(.{}),
    after: [2]d.Svf = @splat(.{}),
    clean: bool = false,
    round: bool = false,
    setup: d.Svf.Setup = .{},
    rate: f32 = 48000,
    pub const info = Info{ .name = "Crusher", .what = "Fewer bits", .words = "bitcrusher samples lo-fi reduction", .cv = "Rate", .mix = 100, .params = &.{
        d.curved("RATE HZ", 100, 48000, 11000), d.tenths("BITS", 10, 160, 80), d.knob("JITTER", 0),
        d.toggle("U-LAW", false),               d.toggle("PRE CUT", false),    d.toggle("POST CUT", false),
    } };
    pub fn begin(s: *Crusher, p: Reader(info.params), c: *const Clock) void {
        s.rate = c.rate;
        const hz = p.get("RATE HZ");
        // The end of the knob keeps every sample.
        s.step = if (hz > 47900) 1 else @min(1, hz / c.rate);
        s.jitter = p.part("JITTER");
        s.steps = @exp2(p.get("BITS") - 1);
        s.curve = p.on("U-LAW");
        s.clean = p.on("PRE CUT");
        s.round = p.on("POST CUT");
        s.setup = .init(.low, @min(hz, c.rate) * 0.45, std.math.sqrt1_2, 0, c.rate);
    }
    pub fn tick(s: *Crusher, in: Pair, _: Pair, cv: f32) Pair {
        var x = in;
        if (s.clean) for (&s.before) |*f| {
            x = f.tick(&s.setup, x);
        };
        s.phase += if (cv == 0) s.step else @min(1, s.step * @exp2(cv * 4));
        if (s.phase >= s.wait) {
            s.phase = @min(1, s.phase - s.wait);
            s.wait = 1 + s.jitter * 0.9 * s.noise.next();
            const steps = both(s.steps);
            if (s.curve) {
                const u = 255.0;
                const size = @log(both(1) + both(u) * @min(both(1), @abs(x))) / both(@log(1.0 + u));
                const y = (@exp(@round(size * steps) / steps * both(@log(1.0 + u))) - both(1)) / both(u);
                s.held = @select(f32, x < both(0), -y, y);
            } else s.held = @round(x * steps) / steps;
        }
        var y = s.held;
        if (s.round) for (&s.after) |*f| {
            y = f.tick(&s.setup, y);
        };
        return y;
    }
};

/// Noise or a tone moves the sound back and forth by a few frames.
pub const Erosion = struct {
    line: d.Line,
    noise: d.Noise = .{},
    band: d.Svf = .{},
    setup: d.Svf.Setup = .{},
    kind: usize = 0,
    phase: f32 = 0,
    step: f32 = 0,
    amount: f32 = 0,
    lift: f32 = 1,
    /// Frames back that it moves around.
    const middle = 10;
    pub const info = Info{ .name = "Dust Devil", .what = "Noise and grit", .words = "noise grit rough", .cv = "Amount", .mix = 100, .params = &.{
        d.choice("TYPE", &.{ "Noise", "Wide noise", "Sine" }, 0), d.curved("FREQ", 200, 18000, 5000), d.knob("WIDTH", 40), d.knob("AMOUNT", 35),
    } };
    pub fn init(alloc: std.mem.Allocator, _: f32) !Erosion {
        return .{ .line = try .init(alloc, 128) };
    }
    pub fn deinit(s: *Erosion, alloc: std.mem.Allocator) void {
        s.line.deinit(alloc);
    }
    pub fn begin(s: *Erosion, p: Reader(info.params), c: *const Clock) void {
        s.kind = p.pick("TYPE");
        const q = 0.5 * std.math.pow(f32, 30, 1 - p.part("WIDTH"));
        s.setup = .init(.band, p.get("FREQ"), q, 0, c.rate);
        // A narrow band of noise is quiet.
        s.lift = @sqrt(@max(1, q * c.rate / p.get("FREQ") / 3));
        s.step = p.get("FREQ") / c.rate;
        s.amount = p.part("AMOUNT");
    }
    pub fn tick(s: *Erosion, x: Pair, _: Pair, cv: f32) Pair {
        s.line.push(x);
        const move: Pair = if (s.kind == 2) blk: {
            s.phase += s.step;
            s.phase -= @floor(s.phase);
            break :blk both(@sin(std.math.tau * s.phase));
        } else blk: {
            const n = if (s.kind == 0) both(s.noise.next()) else s.noise.pair();
            break :blk d.limit(s.band.tick(&s.setup, n) * both(s.lift), 1);
        };
        const amount = std.math.clamp(s.amount + cv, 0, 1);
        return s.line.apart(both(middle) + move * both(amount * amount * 8.9));
    }
    pub fn dry(s: *const Erosion, _: Pair) Pair {
        return s.line.tap(middle);
    }
    pub fn behind(_: Reader(info.params), _: f32) u32 {
        return middle;
    }
};
