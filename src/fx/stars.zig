//! Twelve compressors, each built around one part or one idea, and each with the knobs
//! that such a one has. What they do is in star.zig.
const std = @import("std");
const d = @import("dsp.zig");
const star = @import("star.zig");
const Core = @import("cell.zig");
const Pair = d.Pair;
const both = d.both;
const Clock = d.Clock;
const Reader = d.Reader;
const Param = d.Param;
const Model = star.Model;

const steps_attack = [_]f32{ 0.1, 0.3, 1, 3, 10, 30 };
const steps_release = [_]f32{ 100, 300, 600, 1200 };
const steps_ratio = [_]f32{ 2, 4, 10 };
const curves = [_]f32{ 1, 2, 3, 4, 6, 10, 20, 100 };
const buttons = [_]f32{ 4, 8, 12, 20 };

/// The knobs of its own, before those that all have.
fn own(comptime m: Model) []const Param {
    const thresh = d.tenths("THRESH", -600, 0, -200);
    const ratio = d.fine("RATIO", 15, 200, 40);
    const times = [_]Param{ d.knob("ATTACK", 40), d.knob("RELEASE", 30) };
    return switch (m) {
        .procyon => &([_]Param{ thresh, d.choice("CURVE", &.{ "1:1", "2:1", "3:1", "4:1", "6:1", "10 light", "20:1", "Flat" }, 4) } ++ times ++ [_]Param{ d.choice("HARM", &star.harm_names, 1), d.toggle("KEY BAND", false) }),
        .sirius => &([_]Param{ d.tenths("INPUT DB", -200, 400, 60), d.choice("BUTTONS", &.{ "4", "8", "12", "20", "All in" }, 0) } ++ times),
        .polaris => &.{ thresh, d.choice("RATIO", &.{ "2:1", "4:1", "10:1" }, 1), d.choice("ATTACK", &.{ "0.1 ms", "0.3 ms", "1 ms", "3 ms", "10 ms", "30 ms" }, 4), d.choice("RELEASE", &.{ "0.1 s", "0.3 s", "0.6 s", "1.2 s", "Auto" }, 4) },
        .regulus => &([_]Param{ thresh, ratio } ++ times ++ [_]Param{ d.choice("LISTENS", &.{ "Before", "After" }, 0), d.choice("KEY TILT", &.{ "Flat", "Half", "Full" }, 1), d.choice("KNEE", &.{ "Hard", "Middle", "Soft" }, 1) }),
        .scorpius => &.{ d.knob("REDUCE", 40), d.choice("MODE", &.{ "Compress", "Limit" }, 0), d.knob("ATTACK", 20), d.knob("RELEASE", 25), d.knob("KEY TOP", 0) },
        .altair => &.{ thresh, d.fine("RATIO", 10, 1000, 40), d.knob("ATTACK", 49), d.knob("RELEASE", 43), d.choice("KNEE", &.{ "Hard", "Wide" }, 0) },
        .spica => &.{ thresh, d.fine("RATIO", 10, 1000, 40), d.knob("ATTACK", 50), d.knob("RELEASE", 45), d.tenths("KNEE DB", 0, 360, 60), d.tenths("RANGE DB", 0, 600, 600), d.range("HOLD MS", 0, 500, 5), .{ .name = "LOOK MS", .max = 200, .initial = 30, .digits = 1, .fixed = true }, d.curved("KEY TOP", 500, 20000, 20000) },
        .algol => &([_]Param{ thresh, d.fine("RATIO", 15, 200, 60) } ++ times ++ [_]Param{ d.choice("TIMES", &star.time_names, 0), d.choice("TUBE", &star.Tube.names, 0), d.knob("UNEVEN", 5) }),
        .capella => &([_]Param{ thresh, ratio } ++ times ++ [_]Param{d.toggle("AUTO", false)}),
        .canopus => &([_]Param{ thresh, ratio } ++ times ++ [_]Param{ d.knob("SAG", 60), d.toggle("AUTO", false) }),
        .deneb => &([_]Param{ thresh, ratio } ++ times),
        .arcturus => &([_]Param{ d.tenths("INPUT DB", -200, 400, 60), d.choice("MODE", &.{ "Compress", "Limit" }, 1) } ++ times),
    };
}
fn more(comptime m: Model) []const Param {
    const cut = d.curved("KEY CUT", 20, 500, switch (m) {
        .polaris => 90,
        .procyon, .regulus => 60,
        else => 20,
    });
    const link = d.knob("LINK", if (m == .regulus) 75 else 100);
    const end = [_]Param{ d.toggle("MAKEUP", true), d.tenths("GAIN DB", -240, 360, 0) };
    // What is clean has nothing to color.
    if (m == .spica) return &([_]Param{ cut, link } ++ end);
    return &([_]Param{ d.knob("COLOR", 30), d.choice("CIRCUIT", &star.circuit_names, 0), d.choice("IRON", &star.iron_names, 0), cut, link } ++ end);
}
const words = [Model.count][]const u8{
    "distressor el8 harmonics opto nuke punch",
    "1176 fet limiting amplifier all buttons british",
    "ssl g bus master mix drum auto release",
    "api 2500 thrust old new feedback punch",
    "la-2a la2a opto t4b leveler leveling photocell vocal",
    "dbx 160 over easy snare kick punch",
    "pro-c digital transparent modern mastering look ahead range hold",
    "fairchild 670 manley vari-mu variable mu 6386 glue mastering",
    "neve 33609 2254 diode bridge",
    "el34 6v6 power supply sag bloom amplifier",
    "fuzz transistor sixties console dark",
    "tg12413 chandler emi zener abbey road",
};

pub fn Star(comptime m: Model) type {
    const at = @backingInt(m);
    return struct {
        press: star.Press,
        past: d.Line,
        look: usize = 0,
        gain: f32 = 1,
        sided: bool = false,
        env: f32 = 0,
        const S = @This();
        pub const info = d.Info{ .name = Model.names[at], .what = Model.whats[at], .words = "compressor vintage dynamics star " ++ words[at], .side = "Side", .cv = "Thresh", .env = "Reduce", .mix = 100, .params = own(m) ++ more(m) };
        const P = Reader(info.params);
        fn has(comptime name: []const u8) bool {
            comptime {
                @setEvalBranchQuota(10000);
                for (info.params) |p| if (std.mem.eql(u8, p.name, name)) return true;
                return false;
            }
        }
        pub fn init(alloc: std.mem.Allocator, rate: f32) !S {
            var s = S{ .press = .init(), .past = try .init(alloc, d.Twice.delay + 8 + if (comptime has("LOOK MS")) rate * 0.02 else 0) };
            // So that the panel has a curve to draw before anything plays.
            var first: [info.params.len]f32 = undefined;
            for (&first, info.params) |*v, p| v.* = @floatFromInt(p.initial);
            s.begin(.{ .v = &first }, &.{ .rate = rate });
            return s;
        }
        pub fn deinit(s: *S, alloc: std.mem.Allocator) void {
            s.past.deinit(alloc);
        }
        fn ahead(p: P, rate: f32) usize {
            return if (comptime has("LOOK MS")) @intFromFloat(p.get("LOOK MS") * 0.001 * rate) else 0;
        }
        pub fn begin(s: *S, p: P, c: *const Clock) void {
            const spec = m.spec();
            var set = star.Set{ .model = m, .low = p.get("KEY CUT"), .link = p.part("LINK") };
            if (m == .polaris) {
                set.attack = steps_attack[p.pick("ATTACK")];
                const back = p.pick("RELEASE");
                set.automatic = back == steps_release.len;
                set.release = steps_release[if (set.automatic) 0 else back];
                if (set.automatic) set.slow = 1200;
                set.ratio = steps_ratio[p.pick("RATIO")];
                // Wider the less it does.
                set.knee = ([_]f32{ 8, 5, 2.5 })[p.pick("RATIO")];
            } else {
                set.attack = Core.between(spec.attack[0], spec.attack[1], p.part("ATTACK"));
                set.release = Core.between(spec.release[0], spec.release[1], p.part("RELEASE"));
                if (comptime has("RATIO")) set.ratio = p.get("RATIO");
            }
            if (comptime has("THRESH")) set.threshold = p.get("THRESH");
            if (comptime has("INPUT DB")) {
                // The threshold stands still, and the sound is pushed over it.
                set.push = p.get("INPUT DB");
                set.threshold = -14 - set.push;
            }
            if (comptime has("COLOR")) {
                set.color = p.part("COLOR");
                set.circuit = p.pick("CIRCUIT");
                set.iron = p.pick("IRON");
            }
            if (comptime has("AUTO")) set.automatic = p.on("AUTO");
            switch (m) {
                .procyon => {
                    const curve = p.pick("CURVE");
                    set.ratio = curves[curve];
                    set.knee = if (curve == 5) 8 else if (curve == 7) 1 else 4;
                    // The light one lets go later the more it does.
                    if (curve == 5) {
                        set.automatic = true;
                        set.slow = set.release * 10;
                    }
                    set.harm = @fromBackingInt(@intCast(p.pick("HARM")));
                    if (p.on("KEY BAND")) {
                        set.bell = 6000;
                        set.bell_db = 6;
                    }
                },
                .sirius => {
                    const b = p.pick("BUTTONS");
                    set.all_in = b == buttons.len;
                    set.ratio = buttons[@min(b, buttons.len - 1)];
                },
                .regulus => {
                    set.loops = p.pick("LISTENS") == 1;
                    set.tilt = ([_]f32{ 0, 0.5, 1 })[p.pick("KEY TILT")];
                    set.knee = ([_]f32{ 0.5, 4, 10 })[p.pick("KNEE")];
                },
                .scorpius => {
                    set.threshold = -44 * p.part("REDUCE");
                    set.ratio = if (p.pick("MODE") == 1) 12 else 3.5;
                    set.top_db = 12 * p.part("KEY TOP");
                },
                .altair => set.knee = if (p.pick("KNEE") == 1) 10 else 1,
                .spica => {
                    set.knee = @max(0.01, p.get("KNEE DB"));
                    set.range = p.get("RANGE DB");
                    set.hold = p.get("HOLD MS");
                    set.high = p.get("KEY TOP");
                    set.color = 0;
                },
                .algol => {
                    const t = p.pick("TIMES");
                    if (t > 0) {
                        const f = star.times[t - 1];
                        set.attack = f.attack;
                        set.release = f.release;
                        set.automatic = f.slow != null;
                        set.slow = f.slow;
                    }
                    set.tube = @fromBackingInt(@intCast(p.pick("TUBE")));
                    set.uneven = 0.4 * p.part("UNEVEN");
                },
                .canopus => set.sag = p.part("SAG"),
                .arcturus => set.ratio = if (p.pick("MODE") == 1) 20 else 3,
                else => {},
            }
            s.press.begin(set, c.rate);
            s.sided = c.sided;
            s.look = ahead(p, c.rate);
            // Half of what a signal at full level loses.
            s.gain = d.linear(p.get("GAIN DB") + if (p.on("MAKEUP")) 0.5 * s.press.rests(0) else 0);
        }
        pub fn tick(s: *S, in: Pair, side: Pair, cv: f32) Pair {
            s.past.push(in);
            const key = s.press.listen(if (s.sided) side else in);
            s.press.follow(s.press.level(key) - both(cv * 24), s.sided);
            s.env = @min(1, @max(s.press.cut[0], s.press.cut[1]) / 24);
            return s.press.turn(s.past.tap(s.look), both(0)) * both(s.gain);
        }
        pub fn dry(s: *const S, _: Pair) Pair {
            return s.past.tap(s.look + d.Twice.delay);
        }
        pub fn behind(p: P, rate: f32) u32 {
            return @intCast(ahead(p, rate) + d.Twice.delay);
        }
    };
}
