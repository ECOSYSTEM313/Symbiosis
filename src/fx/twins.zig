//! Twin Buttes for guitar and Two Whales for bass: two amplifiers side by side, each
//! put together from the parts of any amplifier in `amps.zig`. What comes in can go
//! to both, or its lows to one and its highs to the other. In mono both play through
//! one cabinet. In stereo each has its own, one on the left and one on the right.
const std = @import("std");
const d = @import("dsp.zig");
pub const amps = @import("amps.zig");
pub const Cabs = @import("cabs.zig");
const Four = @import("four.zig");
const Amp = amps.Amp;
const Pair = d.Pair;
const both = d.both;

pub const Mode = enum {
    mono,
    stereo,
    each,
    pub const names = [_][]const u8{ "Mono", "Stereo", "Left/right" };
};
/// The settings that both heads have, in their order.
pub const Slot = enum { amp, gain, bass, mid, treble, presence, master, level, preamp, tone, power, tubes, supply, sag, bias, back, volts, cab, mic, edge };
pub const slots = std.enums.values(Slot).len;
/// What stands in front of them.
pub const Shared = enum { mode, blend, width, split, phase, distance, room, direct, input, output };
pub const shared = std.enums.values(Shared).len;
/// Where a setting of a head stands in the list.
pub fn at(head: usize, s: Slot) usize {
    return shared + head * slots + @backingInt(s);
}
/// The first entry of a choice that means what the amplifier came with.
fn orOwn(comptime names: []const []const u8) []const []const u8 {
    return &([_][]const u8{"Own"} ++ names[0..names.len].*);
}
/// No split at the bottom of the knob.
pub const unsplit = 40;
/// A full scale of what comes in is so many volts from a pickup.
const pickup = 1.5;

fn Twins(comptime name: []const u8, comptime what: []const u8, comptime words: []const u8, comptime list: []const Amp, comptime first: [2]usize) type {
    return struct {
        const Self = @This();
        /// The amplifiers to choose from. Their parts can be of any.
        pub const own = list;
        const names = blk: {
            var a: [list.len][]const u8 = undefined;
            for (&a, list) |*n, x| n.* = Amp.names[@backingInt(x)];
            break :blk a;
        };
        const settings = blk: {
            @setEvalBranchQuota(20000);
            var p: [shared + 2 * slots]d.Param = undefined;
            for (std.enums.values(Shared), p[0..shared]) |s, *x| x.* = switch (s) {
                .mode => d.choice("MODE", &Mode.names, 1),
                .blend => d.knob("BLEND", 50),
                .width => d.knob("WIDTH", 100),
                .split => d.curved("SPLIT HZ", unsplit, 2000, unsplit),
                .phase => d.choice("PHASE B", &.{ "Normal", "Turned" }, 0),
                .distance => d.curved("DIST CM", 1, 100, 5),
                .room => d.knob("ROOM", 8),
                .direct => d.knob("DIRECT", 0),
                .input => d.tenths("IN DB", -240, 240, 0),
                .output => d.tenths("OUT DB", -240, 240, 0),
            };
            for ([_][]const u8{ " A", " B" }, first, 0..) |side, amp, h| for (std.enums.values(Slot)) |s| {
                p[at(h, s)] = switch (s) {
                    .amp => d.choice("AMP" ++ side, &names, amp),
                    .gain => d.knob("GAIN" ++ side, 45),
                    .bass => d.knob("BASS" ++ side, 50),
                    .mid => d.knob("MID" ++ side, 50),
                    .treble => d.knob("TREBLE" ++ side, 50),
                    .presence => d.knob("PRES" ++ side, 40),
                    .master => d.knob("MASTER" ++ side, 50),
                    .level => d.tenths("LEVEL" ++ side, -240, 120, 0),
                    .preamp => d.choice("PREAMP" ++ side, orOwn(&Amp.names), 0),
                    .tone => d.choice("TONE" ++ side, orOwn(&Amp.names), 0),
                    .power => d.choice("POWER" ++ side, orOwn(&Amp.names), 0),
                    .tubes => d.choice("TUBES" ++ side, orOwn(&amps.Bottle.names), 0),
                    .supply => d.choice("SUPPLY" ++ side, orOwn(&amps.Supply.names), 0),
                    .sag => d.range("SAG" ++ side, 0, 200, 100),
                    .bias => d.range("BIAS" ++ side, -100, 100, 0),
                    .back => d.range("FEEDBK" ++ side, 0, 200, 100),
                    .volts => d.range("VOLTS" ++ side, 50, 120, 100),
                    .cab => d.choice("CAB" ++ side, orOwn(&Cabs.Cab.names), 0),
                    .mic => d.choice("MIC" ++ side, &Cabs.Mic.names, 0),
                    .edge => d.knob("EDGE" ++ side, 30),
                };
            };
            break :blk p;
        };
        pub const info = d.Info{ .name = name, .what = what, .words = words, .cv = "Gain", .params = &settings };

        /// What one head is made of, after its choices.
        pub const Choice = struct {
            amp: Amp,
            build: amps.Build,
            cab: Cabs.Cab,
            pub fn of(v: []const f32, head: usize) Choice {
                const pick = struct {
                    fn f(x: []const f32, h: usize, s: Slot) usize {
                        return @intFromFloat(@max(0, @round(x[at(h, s)])));
                    }
                    fn part(x: []const f32, h: usize, s: Slot, a: Amp) Amp {
                        const i = f(x, h, s);
                        return if (i == 0) a else @fromBackingInt(@intCast(i - 1));
                    }
                };
                const amp = list[pick.f(v, head, .amp)];
                const power = pick.part(v, head, .power, amp);
                const tubes = pick.f(v, head, .tubes);
                const supply = pick.f(v, head, .supply);
                const cab = pick.f(v, head, .cab);
                return .{ .amp = amp, .build = .{
                    .front = pick.part(v, head, .preamp, amp),
                    .tone = pick.part(v, head, .tone, amp),
                    .power = power,
                    .bottle = if (tubes == 0 or amps.bottleOf(power) == null) null else @fromBackingInt(@intCast(tubes - 1)),
                    .supply = if (supply == 0) amps.supplyOf(power) else supply - 1,
                }, .cab = if (cab == 0) Cabs.own(amp) else @fromBackingInt(@intCast(cab - 1)) };
            }
        };

        four: [2]Four = @splat(.{}),
        heads: [2]One = @splat(.{}),
        cabs: Cabs,
        /// The two halves of the split, twice each so that they add up.
        low: [2]d.Svf = @splat(.{}),
        high: [2]d.Svf = @splat(.{}),
        low_setup: d.Svf.Setup = .{},
        high_setup: d.Svf.Setup = .{},
        /// What glides from one block to the next, and where to.
        now: Glides = .{},
        to: Glides = .{},
        near: f32 = 1,
        fades: f32 = 1,
        count: u8 = 0,
        ready: bool = false,
        /// How loud each head plays, for the panel, as float bits.
        shown: [2]std.atomic.Value(u32) = @splat(.init(0)),
        loud: [2]f32 = @splat(0),

        const Glides = struct {
            weights: Pair = both(0),
            /// Left and right, of the first cabinet and of the second.
            first: Pair = both(0),
            second: Pair = both(0),
            /// How much of it the second head plays through the first cabinet, how far
            /// left and right stay apart on the way in, and how far lows and highs do.
            guest: f32 = 0,
            apart: f32 = 0,
            split: f32 = 0,
            room: f32 = 0,
            direct: f32 = 0,
            input: f32 = 1,
            output: f32 = 1,
            phase: f32 = 1,
        };
        /// A head and what is asked of it.
        const One = struct {
            head: amps.Head = .{},
            want: amps.Build = .{},
            box: Cabs.Place = .{},
            boxed: Cabs.Place = .{},
            driver: Cabs.Cab = .four_green,
            turns: amps.Turns = .{},
            turned: amps.Turns = .{},
            trim: f32 = 1,
            /// It is silent for a moment while it is taken apart.
            open: f32 = 1,
            closing: bool = false,
        };
        /// The settings of a head move along every so many frames.
        const often = 32;

        pub fn init(alloc: std.mem.Allocator, rate: f32) !Self {
            _ = amps.book();
            return .{ .cabs = try .init(alloc, rate) };
        }
        pub fn deinit(s: *Self, alloc: std.mem.Allocator) void {
            s.cabs.deinit(alloc);
        }
        pub fn begin(s: *Self, p: d.Reader(info.params), c: *const d.Clock) void {
            const rate = c.rate;
            s.near = d.reach(8, rate);
            s.fades = 1 / (0.006 * rate);
            const mode: Mode = @fromBackingInt(@intCast(p.pick("MODE")));
            const blend = p.part("BLEND");
            // One cabinet hears the sum of both. With two, the middle is all of each.
            s.to.weights = if (mode == .mono) .{ 1 - blend, blend } else .{ @min(1, 2 - 2 * blend), @min(1, 2 * blend) };
            const width = p.part("WIDTH");
            s.to.first = if (mode == .mono) both(1) else .{ 0.5 + 0.5 * width, 0.5 - 0.5 * width };
            s.to.second = if (mode == .mono) both(0) else .{ 0.5 - 0.5 * width, 0.5 + 0.5 * width };
            s.to.guest = if (mode == .mono) 1 else 0;
            s.to.apart = if (mode == .each) 1 else 0;
            s.to.room = p.part("ROOM") * (0.3 + 0.7 * @min(1, p.get("DIST CM") / 40));
            s.to.direct = p.part("DIRECT");
            s.to.input = p.gain("IN DB") * pickup;
            s.to.output = p.gain("OUT DB");
            s.to.phase = if (p.on("PHASE B")) -1 else 1;
            const hz = p.get("SPLIT HZ");
            s.to.split = if (hz > unsplit) 1 else 0;
            if (hz > unsplit) {
                s.low_setup = .init(.low, hz, std.math.sqrt1_2, 0, rate);
                s.high_setup = .init(.high, hz, std.math.sqrt1_2, 0, rate);
            }
            const first_cab = Choice.of(p.v, 0).cab;
            for (&s.heads, 0..) |*one, h| {
                const chosen = Choice.of(p.v, h);
                const part = struct {
                    fn f(v: []const f32, i: usize, x: Slot) f64 {
                        return v[at(i, x)] * 0.01;
                    }
                }.f;
                one.want = chosen.build;
                // In mono both drive the first cabinet.
                const cab = if (mode == .mono) first_cab else chosen.cab;
                one.box = .{ .cab = cab, .mic = @fromBackingInt(@intFromFloat(p.v[at(h, .mic)])), .edge = p.v[at(h, .edge)] * 0.01, .cm = p.get("DIST CM") };
                one.trim = d.linear(p.v[at(h, .level)] * 0.1) * trimOf(chosen.build);
                one.turns = .{
                    .gain = part(p.v, h, .gain),
                    .tone = .{ .bass = part(p.v, h, .bass), .mid = part(p.v, h, .mid), .treble = part(p.v, h, .treble) },
                    .presence = part(p.v, h, .presence),
                    .master = part(p.v, h, .master),
                    .sag = part(p.v, h, .sag),
                    .bias = part(p.v, h, .bias),
                    .back = part(p.v, h, .back),
                    .volts = part(p.v, h, .volts),
                };
                if (!s.ready) s.build(one, h);
            }
            if (!s.ready) s.now = s.to;
            s.ready = true;
        }
        fn build(s: *Self, one: *One, h: usize) void {
            one.head.prepare(one.want, Cabs.boxOf(one.box.cab).driver, 4 * s.cabs.rate);
            one.head.turn(one.turns);
            one.turned = one.turns;
            one.driver = one.box.cab;
            s.cabs.place(h, one.box);
            one.boxed = one.box;
            s.four[h] = .{};
            one.closing = false;
        }
        /// Every so many frames the knobs come a little closer to where they were put.
        fn follow(s: *Self) void {
            for (&s.heads, 0..) |*one, h| {
                if (!one.want.eql(one.head.build) or one.box.cab != one.driver) {
                    one.closing = true;
                    continue;
                }
                if (!std.meta.eql(one.box, one.boxed)) {
                    one.boxed.mic = one.box.mic;
                    one.boxed.edge = closer(f32, one.boxed.edge, one.box.edge);
                    one.boxed.cm = closer(f32, one.boxed.cm, one.box.cm);
                    s.cabs.place(h, one.boxed);
                }
                if (std.meta.eql(one.turned, one.turns)) continue;
                const a = &one.turned;
                const b = one.turns;
                inline for (.{ "gain", "presence", "master", "sag", "bias", "back", "volts" }) |x| @field(a, x) = closer(f64, @field(a, x), @field(b, x));
                inline for (.{ "bass", "mid", "treble" }) |x| @field(a.tone, x) = closer(f64, @field(a.tone, x), @field(b.tone, x));
                one.head.turn(one.turned);
            }
        }
        fn closer(comptime T: type, a: T, b: T) T {
            return if (@abs(b - a) < 0.001) b else a + (b - a) * 0.12;
        }
        pub fn tick(s: *Self, x: Pair, _: Pair, cv: f32) Pair {
            if (s.count == 0) {
                s.follow();
                for (&s.shown, &s.loud) |*to, *v| {
                    to.store(@bitCast(v.*), .monotonic);
                    v.* *= 0.97;
                }
            }
            s.count = (s.count + 1) % often;
            const near = s.near;
            inline for (.{ "guest", "apart", "split", "room", "direct", "input", "output", "phase" }) |n| @field(s.now, n) += (@field(s.to, n) - @field(s.now, n)) * near;
            inline for (.{ "weights", "first", "second" }) |n| @field(s.now, n) += (@field(s.to, n) - @field(s.now, n)) * both(near);
            const drive = if (cv == 0) s.now.input else s.now.input * d.linear(cv * 24);
            // A cable for each side, or the sum of both for everybody.
            const sum = both(0.5 * (x[0] + x[1]));
            const cable = sum + (x - sum) * both(s.now.apart);
            var in = d.limit(cable, 16) * both(drive);
            if (s.now.split > 0.0001) {
                const low = s.low[1].tick(&s.low_setup, s.low[0].tick(&s.low_setup, in));
                const high = s.high[1].tick(&s.high_setup, s.high[0].tick(&s.high_setup, in));
                in += (Pair{ low[0], high[1] } - in) * both(s.now.split);
            }
            var air = [2]f32{ 0, 0 };
            var wire = [2]f32{ 0, 0 };
            const inputs: [2]f32 = in;
            const weights: [2]f32 = s.now.weights;
            const wanted: [2]f32 = s.to.weights;
            for (&s.heads, 0..) |*one, h| {
                if (one.closing) {
                    one.open -= s.fades;
                    if (one.open <= 0) {
                        one.open = 0;
                        s.build(one, h);
                    }
                } else one.open = @min(1, one.open + s.fades * 0.3);
                // Nobody has to work who is not heard.
                if (weights[h] < 0.0005 and wanted[h] == 0) continue;
                var a: [4]Pair = undefined;
                for (s.four[h].up(both(inputs[h])), &a) |v, *y| {
                    const heard = one.head.tick(v[0]);
                    y.* = .{ @floatCast(heard.air), @floatCast(heard.wire) };
                }
                s.loud[h] = @max(s.loud[h], @as(f32, @abs(a[0][1])));
                const y = s.four[h].down(a) * both(one.trim * one.open * weights[h] * (if (h == 1) s.now.phase else 1));
                air[h] = y[0];
                wire[h] = y[1];
            }
            const guest = s.now.guest;
            air = .{ air[0] + air[1] * guest, air[1] * (1 - guest) };
            wire = .{ wire[0] + wire[1] * guest, wire[1] * (1 - guest) };
            const y = s.cabs.tick(air, wire, s.now.room);
            const out = both(y[0]) * s.now.first + both(y[1]) * s.now.second;
            return (out * both(1 - s.now.direct) + cable * both(s.now.direct)) * both(s.now.output);
        }
    };
}
/// What makes them all about as loud, with the knobs where they are at first.
fn trimOf(b: amps.Build) f32 {
    return switch (b.front) {
        .prairie => 0.55,
        .wheatfield => 0.41,
        .salt_flat => 0.29,
        .chalk_cliff => 0.28,
        .slate => 0.48,
        .granite => 0.26,
        .lighthouse => 0.2,
        .lava_field => 0.26,
        .ice_shelf => 0.43,
        .old_harbor => 0.29,
        .deep_trench => 0.2,
        .peat_bog => 0.56,
        .sequoia => 0.24,
        .long_canyon => 0.48,
        .steel_pier => 0.57,
    };
}

pub const Buttes = Twins("Twin Buttes", "Two guitar amps", "amp amplifier guitar head cab cabinet stack tube valve frankenstein dual rig marshall fender vox mesa hiwatt soldano jazz chorus amp simulator modular", &Amp.guitar, .{ 4, 3 });
pub const Whales = Twins("Two Whales", "Two bass amps", "amp amplifier bass head cab cabinet stack tube valve frankenstein dual rig ampeg svt portaflex sunn acoustic gallien krueger amp simulator modular biamp", &Amp.bass, .{ 1, 0 });
