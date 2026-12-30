//! The engine of the compressors that are named after stars. A model is one way to
//! build a compressor: what turns the sound down, what that listens to, how it gets
//! there and back, and which circuit and transformer the sound leaves through.
//! `Press` is one of them at work. The twelve devices of stars.zig each show one
//! model, and those of harness.zig can carry any of them.
//!
//! They are built after how such circuits behave, from published figures, and nothing
//! was measured from a machine. The mathematics are in Docs/compressors.md.
const std = @import("std");
const d = @import("dsp.zig");
const studio = @import("studio.zig");
const Core = @import("cell.zig");
const Pair = d.Pair;
const both = d.both;

pub const Model = enum {
    procyon,
    sirius,
    polaris,
    regulus,
    scorpius,
    altair,
    spica,
    algol,
    capella,
    canopus,
    deneb,
    arcturus,
    pub const count = 12;
    /// As they are called on the panel and in the browser.
    pub const names = [count][]const u8{ "X_01 Procyon", "X_02 Sirius", "X_03 Polaris", "X_04 Regulus", "X_05 Scorpius", "X_06 Altair", "X_07 Spica", "X_08 Algol", "X_09 Capella", "X_10 Canopus", "X_11 Deneb", "X_12 Arcturus" };
    pub const whats = [count][]const u8{ "Many-curve VCA", "Feedback FET", "Bus glue VCA", "Tilted-key VCA", "Optical tube", "RMS VCA", "Lookahead clean", "Variable tube", "Diode bridge", "Power tube sag", "Germanium", "Zener limiter" };
    pub fn spec(m: Model) *const Spec {
        return &specs[@backingInt(m)];
    }
};
pub const Hears = enum { peak, rms, average };
/// How it lets go.
const Law = enum {
    /// Along one curve.
    plain,
    /// Half of it soon. The rest takes longer the longer the cell has been lit.
    light,
    /// So many dB in each second, and quicker down the louder the sound is.
    even,
};
const Element = enum { clean, transistor, optical, vca, diode, tube };
pub const Spec = struct {
    /// The shortest and longest, in milliseconds.
    attack: [2]f32,
    release: [2]f32,
    /// Listens to what it has already turned down.
    loops: bool = false,
    hears: Hears = .peak,
    /// Over how many milliseconds, if it does not hear peaks.
    window: f32 = 10,
    law: Law = .plain,
    /// The further over, the higher the ratio.
    rises: bool = false,
    knee: f32 = 6,
    element: Element = .vca,
    circuit: ?studio.Circuit = null,
    /// 0 for none, or a kind of `studio.Iron`.
    iron: usize = 0,
    /// How hard the circuit is driven, in dB.
    push: f32 = 0,
    /// How far the supply gives way.
    sag: f32 = 0,
};
const specs = [Model.count]Spec{
    .{ .attack = .{ 0.05, 30 }, .release = .{ 50, 3500 }, .knee = 4, .circuit = .discrete, .push = -4 },
    .{ .attack = .{ 0.02, 0.8 }, .release = .{ 50, 1100 }, .loops = true, .knee = 4, .element = .transistor, .circuit = .class_a, .iron = 1 },
    .{ .attack = .{ 0.1, 30 }, .release = .{ 100, 1200 }, .knee = 5, .circuit = .opamp, .push = -6 },
    .{ .attack = .{ 0.03, 30 }, .release = .{ 50, 2000 }, .hears = .rms, .window = 1.5, .knee = 4, .circuit = .doa_2520, .iron = 2, .push = -2 },
    .{ .attack = .{ 5, 30 }, .release = .{ 40, 120 }, .loops = true, .law = .light, .knee = 10, .element = .optical, .circuit = .triode, .iron = 1 },
    .{ .attack = .{ 4, 60 }, .release = .{ 25, 400 }, .hears = .rms, .window = 3, .law = .even, .knee = 1, .circuit = .opamp, .push = -4 },
    .{ .attack = .{ 0.01, 250 }, .release = .{ 5, 2500 }, .knee = 6, .element = .clean },
    .{ .attack = .{ 0.2, 30 }, .release = .{ 100, 10000 }, .loops = true, .rises = true, .knee = 8, .element = .tube, .circuit = .push_pull, .iron = 1, .push = -2 },
    .{ .attack = .{ 0.5, 20 }, .release = .{ 100, 1500 }, .loops = true, .knee = 6, .element = .diode, .circuit = .class_a_1073, .iron = 2 },
    .{ .attack = .{ 1, 40 }, .release = .{ 60, 1500 }, .loops = true, .knee = 8, .element = .vca, .circuit = .push_pull, .iron = 2, .push = 6, .sag = 0.6 },
    .{ .attack = .{ 0.3, 15 }, .release = .{ 40, 900 }, .loops = true, .knee = 8, .element = .transistor, .circuit = .germanium, .iron = 2, .push = 5 },
    .{ .attack = .{ 0.1, 10 }, .release = .{ 50, 2000 }, .loops = true, .knee = 1.5, .element = .diode, .circuit = .class_a, .iron = 1, .push = 2 },
};

/// Tubes whose gain goes with their grid. The grid of such a tube is wound unevenly,
/// so it is like several tubes in one that are shut at different voltages. Each has
/// the current of a triode, and `shut` is where it ends and `share` how much it is.
pub const Tube = enum {
    /// Shuts late and little by little.
    remote,
    between,
    /// An even winding: soon shut, and bent the more for it.
    sharp,
    pentode,
    pub const names = [_][]const u8{ "Remote", "Between", "Sharp", "Pentode" };
    const Winding = struct { shut: @Vector(4, f32), share: @Vector(4, f32) };
    const windings = [_]Winding{
        .{ .shut = .{ 2.5, 6, 15, 38 }, .share = .{ 0.62, 0.24, 0.1, 0.04 } },
        .{ .shut = .{ 2.5, 4, 8, 16 }, .share = .{ 0.55, 0.3, 0.11, 0.04 } },
        .{ .shut = .{ 2.4, 2.6, 2.9, 3.4 }, .share = .{ 0.4, 0.3, 0.2, 0.1 } },
        .{ .shut = .{ 4, 9, 22, 48 }, .share = .{ 0.6, 0.26, 0.1, 0.04 } },
    };
    const rows = 97;
    const row_db = 0.5;
    /// The grid voltage for each half dB less.
    const grids = blk: {
        @setEvalBranchQuota(4_000_000);
        var all: [windings.len][rows]f32 = undefined;
        for (&all, windings) |*row, w| {
            const open_ = slope(w, 0);
            for (row, 0..) |*v, i| {
                const want = open_ * @exp(-@as(f32, i) * row_db * std.math.ln10 / 20.0);
                var low: f32 = -60;
                var high: f32 = 0;
                for (0..30) |_| {
                    const mid = (low + high) * 0.5;
                    if (slope(w, mid) < want) low = mid else high = mid;
                }
                v.* = (low + high) * 0.5;
            }
        }
        break :blk all;
    };
    const opens = blk: {
        var a: [windings.len]f32 = undefined;
        for (&a, windings) |*v, w| v.* = slope(w, 0);
        break :blk a;
    };
    /// How much more current for each volt.
    fn slope(w: Winding, volts: f32) f32 {
        const v = @max(@as(@Vector(4, f32), @splat(0)), w.shut + @as(@Vector(4, f32), @splat(volts)));
        return 1.5 * @reduce(.Add, w.share * @sqrt(v));
    }
    fn grid(t: Tube, down: f32) f32 {
        const at = std.math.clamp(down / row_db, 0, rows - 1.001);
        const i: usize = @intFromFloat(at);
        const row = &grids[@backingInt(t)];
        return row[i] + (row[i + 1] - row[i]) * (at - @floor(at));
    }
    /// How the current changes when the grid goes from `from` by `by`, without the
    /// error of a difference between two large numbers.
    fn moved(w: *const Winding, from: f32, by: f32) f32 {
        const V = @Vector(4, f32);
        const none: V = @splat(0);
        const a0 = w.shut + @as(V, @splat(from));
        const b0 = a0 + @as(V, @splat(by));
        const a = @max(none, a0);
        const b = @max(none, b0);
        const ra = @sqrt(a);
        const rb = @sqrt(b);
        const far = @select(f32, @min(a0, b0) > none, @as(V, @splat(by)), b - a);
        return @reduce(.Add, w.share * far * (a + ra * rb + b) / @max(@as(V, @splat(1e-9)), ra + rb));
    }
    /// A pair of them that push and pull, `down` dB from open. `volts` is what a sound
    /// at full level puts on a grid, and `uneven` how much weaker one of them is.
    pub fn pair(t: Tube, down: Pair, volts: f32, uneven: f32, x: Pair) Pair {
        const w = &windings[@backingInt(t)];
        var y: Pair = undefined;
        inline for (0..2) |i| {
            const rest = t.grid(down[i]);
            const up = moved(w, rest, x[i] * volts);
            const other = moved(w, rest, -x[i] * volts);
            y[i] = up - other * (1 - uneven);
        }
        return y / both((2 - uneven) * volts * opens[@backingInt(t)]);
    }
};
/// Six fixed pairs of an attack and a release, as a tube limiter has them on a switch.
/// The last two let go of a peak soon and of a long loud part late.
pub const time_names = [_][]const u8{ "Free", "1", "2", "3", "4", "5", "6" };
const Times = struct { attack: f32, release: f32, slow: ?f32 = null };
pub const times = [_]Times{
    .{ .attack = 0.2, .release = 300 },
    .{ .attack = 0.2, .release = 800 },
    .{ .attack = 0.4, .release = 2000 },
    .{ .attack = 0.8, .release = 5000 },
    .{ .attack = 0.4, .release = 2000, .slow = 10000 },
    .{ .attack = 0.2, .release = 300, .slow = 10000 },
};

pub const Harm = enum { clean, second, third, all };
pub const harm_names = [_][]const u8{ "Clean", "Second", "Third", "Both" };
pub const circuit_names = [_][]const u8{ "Own", "Clean" } ++ studio.Circuit.names;
pub const iron_names = [_][]const u8{"Own"} ++ studio.Iron.names;

/// All that can be set.
pub const Set = struct {
    model: Model = .polaris,
    threshold: f32 = -20,
    ratio: f32 = 4,
    /// In milliseconds. The model holds them to what it can do.
    attack: f32 = 5,
    release: f32 = 150,
    hold: f32 = 0,
    knee: ?f32 = null,
    /// No more than so many dB.
    range: f32 = 60,
    automatic: bool = false,
    /// The slow half of an automatic release, if it is not eight times the other.
    slow: ?f32 = null,
    /// All the buttons of a transistor compressor at once.
    all_in: bool = false,
    loops: ?bool = null,
    /// What of the sound it listens to.
    low: f32 = 20,
    high: f32 = 20000,
    bell: f32 = 1000,
    bell_db: f32 = 0,
    /// From 0 to 1: how much less it minds the bass, and how much more the treble.
    tilt: f32 = 0,
    top_db: f32 = 0,
    link: f32 = 1,
    color: f32 = 0.3,
    /// So much louder into all that bends, and softer after it.
    push: f32 = 0,
    /// As in `circuit_names` and `iron_names`.
    circuit: usize = 0,
    iron: usize = 0,
    harm: Harm = .clean,
    tube: Tube = .remote,
    uneven: f32 = 0,
    sag: ?f32 = null,
    /// How far the ceiling comes down, from 0 for none to 1, and how much louder the
    /// sound will be made after it.
    clip: f32 = 0,
    clip_gain: f32 = 1,
};

/// What the panel draws. The audio thread writes it once per block.
pub const Shown = struct {
    values: [std.enums.values(What).len]std.atomic.Value(u32) = @splat(.init(0)),
    pub const What = enum { model, threshold, ratio, knee, range, attack, release, cut };
    pub fn put(s: *Shown, what: What, v: f32) void {
        s.values[@backingInt(what)].store(@bitCast(v), .monotonic);
    }
    pub fn get(s: *const Shown, what: What) f32 {
        return @bitCast(s.values[@backingInt(what)].load(.monotonic));
    }
    /// How many dB go in the end at a level.
    pub fn rests(s: *const Shown, loud: f32) f32 {
        return held(s.spec(), loud - s.get(.threshold), s.get(.ratio), s.get(.knee), s.get(.range));
    }
    pub fn at(s: *const Shown) usize {
        return @min(Model.count - 1, @as(usize, @intFromFloat(@max(0, s.get(.model)))));
    }
    fn spec(s: *const Shown) *const Spec {
        return &specs[s.at()];
    }
};
fn held(spec: *const Spec, by: f32, ratio: f32, knee: f32, range: f32) f32 {
    const over = soft(by, knee);
    const r = @max(1.001, ratio);
    const gives = 12.0;
    const cut = if (spec.rises) over - (over / r + gives / r * @log(r - (r - 1) * @exp(-over / gives))) else over * (1 - 1 / r);
    return std.math.clamp(cut, 0, range);
}

pub const Press = struct {
    shown: Shown = .{},
    twice: d.Twice = .{},
    set: Set = .{},
    spec: *const Spec = &specs[0],
    loops: bool = false,
    knee: f32 = 6,
    slope: f32 = 0.75,
    attack: f32 = 1,
    release: f32 = 1,
    slow_attack: f32 = 1,
    slow_release: f32 = 1,
    lit: f32 = 0,
    hold: u32 = 0,
    window: f32 = 1,
    frame_ms: f32 = 0,
    /// Each side by itself, in dB, or what the light cell keeps.
    heard: Pair = both(0),
    fast: [2]f32 = @splat(0),
    slow: [2]f32 = @splat(0),
    memory: [2]f32 = @splat(0),
    wait: [2]u32 = @splat(0),
    cut: [2]f32 = @splat(0),
    key: [5]d.Svf = @splat(.{}),
    setups: [5]d.Svf.Setup = @splat(.{}),
    used: [5]bool = @splat(false),
    /// Decibels and gains a frame ago.
    last_db: Pair = both(0),
    last: Pair = both(1),
    stage: studio.Stage,
    iron: studio.Iron = .{},
    iron_setup: studio.Iron.Setup = .{},
    circuit: ?studio.Circuit = null,
    ironed: bool = false,
    drive: f32 = 1,
    blend: f32 = 0,
    sag: f32 = 0,
    drawn: f32 = 0,
    draws: [2]f32 = @splat(1),
    steady: Pair = both(0),
    creep: f32 = 0,

    pub fn init() Press {
        const all = studio.curves();
        return .{ .stage = .{ .curve = &all[0] } };
    }
    /// How many dB go in the end at a steady level.
    pub fn rests(s: *const Press, loud: f32) f32 {
        return held(s.spec, loud - s.set.threshold, s.set.ratio, s.knee, s.set.range);
    }
    pub fn begin(s: *Press, set: Set, rate: f32) void {
        const spec = set.model.spec();
        s.spec = spec;
        s.set = set;
        if (set.all_in) {
            // The transistor is held nearer to where it conducts.
            s.set.ratio = 20;
            s.set.threshold -= 4;
        }
        s.slope = 1 - 1 / @max(1, s.set.ratio);
        s.knee = if (set.all_in) 1.5 else set.knee orelse spec.knee;
        s.loops = set.loops orelse spec.loops;
        s.frame_ms = 1000 / rate;
        const attack = std.math.clamp(set.attack, spec.attack[0], spec.attack[1]);
        const release = std.math.clamp(set.release, spec.release[0], spec.release[1]) * @as(f32, if (set.all_in) 0.5 else 1);
        s.attack = d.reach(attack, rate);
        s.release = switch (spec.law) {
            // The time is that for 10 dB.
            .even => 10 / release * s.frame_ms,
            else => d.reach(release, rate),
        };
        for ([_]Shown.What{ .model, .threshold, .ratio, .knee, .range, .attack, .release, .cut }, [_]f32{ @floatFromInt(@backingInt(set.model)), s.set.threshold, s.set.ratio, s.knee, set.range, attack, release, @max(s.cut[0], s.cut[1]) }) |what, v| s.shown.put(what, v);
        s.slow_attack = d.reach(if (spec.law == .light) attack * 2 else @max(80, attack * 8), rate);
        s.slow_release = d.reach(if (spec.law == .light) release * 8 else set.slow orelse release * 8, rate);
        s.lit = d.reach(2500, rate);
        s.hold = @intFromFloat(set.hold * 0.001 * rate);
        s.window = d.reach(spec.window, rate);
        s.used = .{ set.low > 20, !d.open(set.high), set.bell_db != 0, set.tilt > 0, set.tilt > 0 or set.top_db != 0 };
        if (s.used[0]) s.setups[0] = .init(.high, set.low, std.math.sqrt1_2, 0, rate);
        if (s.used[1]) s.setups[1] = .init(.low, set.high, std.math.sqrt1_2, 0, rate);
        if (s.used[2]) s.setups[2] = .init(.bell, set.bell, 0.9, set.bell_db, rate);
        // Three dB for each octave, about, which is what music falls by.
        if (s.used[3]) s.setups[3] = .init(.low_shelf, 150, 0.5, -10 * set.tilt, rate);
        if (s.used[4]) s.setups[4] = if (set.tilt > 0) .init(.high_shelf, 2500, 0.5, 8 * set.tilt, rate) else .init(.high_shelf, 1000, 0.6, set.top_db, rate);

        const circuit: ?studio.Circuit = switch (set.circuit) {
            0 => spec.circuit,
            1 => null,
            else => |i| @fromBackingInt(@intCast(i - 2)),
        };
        s.blend = @min(1, set.color * 2);
        s.drive = d.linear(set.push + spec.push) * (0.3 + 1.7 * set.color);
        if (circuit) |c| {
            if (s.circuit != c) {
                s.stage = .{ .curve = &studio.curves()[@backingInt(c)] };
                s.stage.set(c, 0, rate * 2);
            }
        }
        s.circuit = circuit;
        const iron = if (set.iron == 0) spec.iron else set.iron - 1;
        s.ironed = iron > 0 and set.color > 0;
        if (iron > 0) s.iron_setup = .init(iron, rate * 2);
        s.sag = set.sag orelse spec.sag;
        s.draws = .{ d.reach(18, rate * 2), d.reach(140, rate * 2) };
        s.creep = d.corner(4, rate);
    }
    /// What it listens to of a sound.
    pub fn listen(s: *Press, x: Pair) Pair {
        var y = x;
        for (&s.key, &s.setups, s.used) |*f, *setup, use| if (use) {
            y = f.tick(setup, y);
        };
        return y;
    }
    /// How loud that is on each side, in dB. A sine is as loud as its peaks.
    pub fn level(s: *Press, key: Pair) Pair {
        const v = switch (s.spec.hears) {
            .peak => @abs(key),
            .rms => blk: {
                s.heard += (key * key - s.heard) * both(s.window);
                break :blk @sqrt(@max(both(0), s.heard) * both(2));
            },
            .average => blk: {
                s.heard += (@abs(key) - s.heard) * both(s.window);
                break :blk s.heard * both(std.math.pi / 2.0);
            },
        };
        return .{ d.decibels(v[0]), d.decibels(v[1]) };
    }
    /// The next frame, at these levels. `outer` says that they do not come from the
    /// sound itself, which it then cannot hear getting softer.
    pub fn follow(s: *Press, levels: Pair, outer: bool) void {
        const most = @max(levels[0], levels[1]);
        inline for (0..2) |i| s.side(i, levels[i] + (most - levels[i]) * s.set.link, outer);
    }
    fn side(s: *Press, i: usize, loud: f32, outer: bool) void {
        const rest = s.rests(loud);
        const fast = &s.fast[i];
        const slow = &s.slow[i];
        if (rest > fast.*) {
            const up = switch (s.spec.law) {
                // 15 ms for 10 dB, 5 for 20 and 3 for 30, which is the time of 10 dB by
                // how far the sound is over, to the power of one and a half.
                .even => blk: {
                    const far = @max(0.3, rest / @max(0.2, s.slope) * 0.1);
                    break :blk @min(1, s.attack * far * @sqrt(far));
                },
                // What it asks for shrinks with what it does. Solved for the end of the
                // step, this stands still at any ratio and speed.
                else => if (s.loops and !outer) blk: {
                    const pull = @min(30, s.set.ratio) - 1;
                    break :blk s.attack * (1 + pull) / (1 + s.attack * pull);
                } else s.attack,
            };
            fast.* += (rest - fast.*) * up;
            s.wait[i] = s.hold;
        } else if (s.wait[i] > 0) {
            s.wait[i] -= 1;
        } else if (s.spec.law == .even) {
            fast.* = @max(rest, fast.* - s.release);
        } else fast.* += (rest - fast.*) * s.release;
        switch (s.spec.law) {
            .light => {
                // The longer and brighter the cell has been lit, the longer it glows.
                const lets = s.slow_release / (1 + 9 * s.memory[i]);
                slow.* += (rest - slow.*) * if (rest > slow.*) s.slow_attack else lets;
                s.memory[i] += (@min(1, slow.* / 12) - s.memory[i]) * s.lit;
                s.cut[i] = 0.5 * (fast.* + slow.*);
            },
            else => {
                // What lets go late must also begin late, or it would always be the
                // deeper one, and a single hit would never be let go of soon.
                slow.* += (rest - slow.*) * if (rest > slow.*) s.slow_attack else s.slow_release;
                s.cut[i] = if (s.set.automatic) @max(fast.*, 0.85 * slow.*) else fast.*;
            },
        }
    }
    /// Turns the sound down by what `follow` found and `more` dB, through the part, the
    /// circuit and the transformer. It comes out `d.Twice.delay` frames later.
    pub fn turn(s: *Press, x: Pair, more: Pair) Pair {
        const now_db = Pair{ s.cut[0], s.cut[1] } - more;
        const now = Pair{ d.linear(-now_db[0]), d.linear(-now_db[1]) };
        const halves = s.twice.rise(x);
        const early = s.bend((s.last + now) * both(0.5), (s.last_db + now_db) * both(0.5), halves[0]);
        const late = s.bend(now, now_db, halves[1]);
        s.last = now;
        s.last_db = now_db;
        var y = s.twice.fall(.{ early, late });
        s.steady += (y - s.steady) * both(s.creep);
        y -= s.steady;
        return y;
    }
    fn bend(s: *Press, gain: Pair, down: Pair, x: Pair) Pair {
        const color = s.set.color;
        const push = d.linear(s.set.push);
        const all_in = s.set.all_in;
        const part: Core.Cell = switch (s.spec.element) {
            .clean => return s.after(x * gain),
            .tube => {
                // Lifting is left to a plain gain.
                const below = @max(both(0), down);
                const lift = @max(both(1), gain);
                return s.after(s.set.tube.pair(below, 0.3 + 5 * color * color * push, s.set.uneven, x) * lift);
            },
            .transistor => .transistor,
            .optical => .optical,
            .vca => .vca,
            .diode => .diode,
        };
        const under = @min(both(1), gain);
        const lift = @max(both(1), gain);
        const p = both(push);
        return s.after(Core.element(.{ .cell = part, .gain = under, .color = color, .all_in = all_in }, x * p) / p * lift);
    }
    fn after(s: *Press, x: Pair) Pair {
        const y = s.through(x);
        if (s.set.clip <= 0) return y;
        // Straight nearly up to the rail, and then bent at once.
        const top = both(d.linear(-12 * s.set.clip) / s.set.clip_gain);
        const u = y / top;
        const a = @abs(u);
        return y / @exp(@log(both(1) + a * a * a) / both(3));
    }
    fn through(s: *Press, x: Pair) Pair {
        const color = s.set.color;
        if (color <= 0) return x;
        var y = x;
        if (s.set.harm != .clean) y = colored(s.set.harm, 0.3 + 1.7 * color, y);
        if (s.circuit != null) {
            // The supply gives way for both sides together.
            const room = @max(0.3, 1 - s.sag * s.drawn);
            const drive = both(s.drive / room);
            const z = s.stage.tick(y * drive) / drive;
            y += (z - y) * both(s.blend);
            const draw = (@abs(y[0]) + @abs(y[1])) * 0.5 * s.drive;
            s.drawn += (@min(1.5, draw) - s.drawn) * if (draw > s.drawn) s.draws[0] else s.draws[1];
        }
        if (s.ironed) y += (s.iron.tick(&s.iron_setup, y) - y) * both(s.blend);
        return y;
    }
};
/// Overtones of one kind, or both. A soft sound comes out as loud as it went in.
pub fn colored(harm: Harm, drive: f32, x: Pair) Pair {
    var y = x;
    const g = both(drive);
    if (harm == .second or harm == .all) {
        const bias = 0.35;
        const rest = std.math.tanh(@as(f32, bias));
        y = (d.tanh(y * g + both(bias)) - both(rest)) / (g * both(1 - rest * rest));
    }
    if (harm == .third or harm == .all) y = d.tanh(y * g) / g;
    return y;
}
pub fn soft(over: f32, knee: f32) f32 {
    if (2 * over <= -knee) return 0;
    if (2 * over >= knee) return over;
    return (over + knee / 2) * (over + knee / 2) / (2 * knee);
}
