//! Dawn Chorus: four more singers for one voice. Each sings so many notes above or below
//! it, counted in a scale, in the key of the song or in the chord that is there, and has
//! its own throat, its own place and its own small mistakes. At a step of 0 it sings the
//! same once more.
const std = @import("std");
const d = @import("dsp.zig");
const syrinx = @import("syrinx.zig");
const Pair = d.Pair;
const Info = d.Info;
const Clock = d.Clock;
const Reader = d.Reader;
const both = d.both;
const Dawn = @This();
const most = syrinx.most;

fn singer(comptime n: []const u8, step: i32, level: i32, pan: i32) [3]d.Param {
    return .{ d.range("STEP " ++ n, -14, 14, step), d.knob("LEVEL " ++ n, level), d.range("PAN " ++ n, -100, 100, pan) };
}
pub const info = Info{
    .name = "Dawn Chorus",
    .what = "Harmony singers",
    .words = "harmonizer harmoniser harmony vocal voice choir doubler double tracking formant intelligent pitch singers thirds fifths octaver backing",
    .cv = "Transpose",
    .whole = true,
    .params = &([_]d.Param{
        d.choice("FOLLOW", &syrinx.Follow.names, 0),
        d.choice("KEY", &syrinx.key_names, 0),
        d.choice("SCALE", &syrinx.scale_names, 1),
        d.knob("LEAD", 100),
        d.knob("SINGERS", 80),
    } ++ singer("1", 2, 80, -45) ++ singer("2", 4, 70, 45) ++ singer("3", -3, 60, -80) ++ singer("4", 7, 0, 80) ++ [_]d.Param{
        d.knob("TIGHT", 60),
        d.knob("HUMAN", 35),
        d.range("GLIDE MS", 0, 400, 30),
        d.tenths("THROAT", -120, 120, 0),
        d.knob("VARIETY", 40),
        d.knob("BREATH", 40),
        d.curved("LOW CUT", 20, 1000, 100),
        .{ .name = "RANGE", .max = syrinx.range_names.len - 1, .initial = 1, .labels = &syrinx.range_names, .fixed = true },
        d.tenths("OUT DB", -240, 240, 0),
    }),
};
/// A number that wanders from -1 to 1, at its own speed.
const Whim = struct {
    from: f32 = 0,
    to: f32 = 0,
    at: f32 = 1,
    noise: d.Noise,
    fn next(w: *Whim, step: f32) f32 {
        w.at += step;
        if (w.at >= 1) {
            w.at = 0;
            w.from = w.to;
            w.to = w.noise.next();
        }
        return w.from + (w.to - w.from) * w.at * w.at * (3 - 2 * w.at);
    }
};
const Bird = struct {
    singer: syrinx.Singer = .{},
    past: d.Line,
    pitch: Whim,
    time: Whim,
    step: i32 = 0,
    goal: f32 = 0,
    level: f32 = 0,
    sides: Pair = both(1),
    /// Half steps from what is sung, or not known yet.
    apart: ?f32 = null,
    delay: f32 = 0,
    want: f32 = 0,
};
throat: syrinx.Throat,
birds: [most]Bird,
notes: syrinx.Notes = .{},
cut: [2]d.Svf = @splat(.{}),
cut_setup: d.Svf.Setup = .{},
key: ?i32 = null,
rested: f32 = 1,
cv: f32 = 0,
lead: f32 = 1,
heard: f32 = 1,
tight: f32 = 1,
human: f32 = 0,
glide: f32 = 0,
gain: f32 = 1,
fade: f32 = 0.01,
slow: f32 = 0.001,
clock: usize = 0,

pub fn init(alloc: std.mem.Allocator, rate: f32) !Dawn {
    var throat = try syrinx.Throat.init(alloc, rate);
    errdefer throat.deinit(alloc);
    var s = Dawn{ .throat = throat, .birds = undefined };
    var done: usize = 0;
    errdefer for (s.birds[0..done]) |*b| b.past.deinit(alloc);
    for (&s.birds, 1..) |*b, n| {
        const seed: u32 = @truncate(n *% 0x9e3779b1);
        b.* = .{ .past = try .init(alloc, 0.045 * rate), .pitch = .{ .noise = .{ .state = seed } }, .time = .{ .noise = .{ .state = seed ^ 0x5bd1e995 } } };
        done = n;
    }
    s.fade = d.reach(8, rate);
    s.slow = d.reach(60, rate);
    return s;
}
pub fn deinit(s: *Dawn, alloc: std.mem.Allocator) void {
    for (&s.birds) |*b| b.past.deinit(alloc);
    s.throat.deinit(alloc);
}
pub fn behind(p: Reader(info.params), rate: f32) u32 {
    return syrinx.Throat.lateBy(p.pick("RANGE"), rate);
}
pub fn begin(s: *Dawn, p: Reader(info.params), c: *const Clock) void {
    if (s.throat.listen(p.pick("RANGE"))) {
        for (&s.birds) |*b| b.singer = .{};
        s.key = null;
    }
    s.notes = .of(@fromBackingInt(@intCast(p.pick("FOLLOW"))), p.pick("KEY"), p.pick("SCALE"), c);
    s.lead = p.part("LEAD");
    s.tight = p.part("TIGHT");
    s.human = p.part("HUMAN");
    s.glide = p.get("GLIDE MS") * 0.001;
    s.gain = p.gain("OUT DB");
    s.heard = p.part("SINGERS");
    s.cut_setup = .init(.high, p.get("LOW CUT"), std.math.sqrt1_2, 0, c.rate);
    const variety = p.part("VARIETY");
    // No two of them have the same throat, or come in at the same time.
    const throats = [most]f32{ 0.9, -0.7, -1.6, 1.7 };
    const times = [most]f32{ 0.55, 0.85, 1, 0.7 };
    inline for (&s.birds, throats, times, 0..) |*b, own, late, i| {
        const n = comptime std.fmt.comptimePrint("{d}", .{i + 1});
        b.step = @intFromFloat(@round(p.get("STEP " ++ n)));
        b.goal = p.part("LEVEL " ++ n);
        const angle = (p.part("PAN " ++ n) + 1) * std.math.pi / 4.0;
        b.sides = .{ @cos(angle), @sin(angle) };
        b.singer.size = @exp2((p.get("THROAT") + own * variety * 1.4) / 12);
        b.singer.breath = p.part("BREATH");
        b.want = late * s.human * 0.032 * c.rate;
        if (b.delay == 0) b.delay = b.want;
    }
}
fn decide(s: *Dawn, m: *syrinx.Mark) void {
    const time = m.gap / s.throat.rate;
    if (m.hz == 0) {
        s.rested += time;
        if (s.rested > 0.06) s.key = null;
        return;
    }
    const sung = m.pitch();
    const fresh = s.key == null;
    s.key = s.notes.nearest(sung, s.key);
    s.rested = 0;
    const off = sung - s.notes.pitch(s.key.?);
    for (&s.birds, &m.bend) |*b, *bend| {
        const goal = s.notes.pitch(s.notes.step(s.key.?, b.step)) + off * (1 - s.tight) + 12 * s.cv;
        const wish = goal - sung;
        const old = if (fresh) null else b.apart;
        b.apart = if (old == null or s.glide < 0.001) wish else old.? + (wish - old.?) * (1 - @exp(-time / s.glide));
        bend.* = b.apart.? + b.pitch.next(time * 3.1) * s.human * 0.35;
    }
}
pub fn tick(s: *Dawn, x: Pair, _: Pair, cv: f32) Pair {
    s.cv = cv;
    s.throat.push(x);
    while (s.throat.next()) |m| s.decide(m);
    var sum = both(0);
    for (&s.birds, 0..) |*b, i| {
        b.level += (b.goal - b.level) * s.fade;
        if (b.goal == 0 and b.level < 1e-5) {
            b.level = 0;
            b.singer.rest();
            b.past.push(both(0));
            continue;
        }
        b.past.push(b.singer.tick(&s.throat, i));
        const wander = b.want * (0.8 + 0.2 * b.time.next(0.7 / s.throat.rate));
        b.delay += (wander - b.delay) * s.slow;
        const y = b.past.smooth(b.delay + 1);
        // A voice in the middle of its own stage.
        sum += both((y[0] + y[1]) * std.math.sqrt1_2 * b.level) * b.sides;
    }
    for (&s.cut) |*f| sum = f.tick(&s.cut_setup, sum);
    return (s.throat.plain() * both(s.lead) + sum * both(s.heard)) * both(s.gain);
}
