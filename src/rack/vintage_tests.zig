//! The circuits of old synthesizers in the rack: one by one, and as voices.
const std = @import("std");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const Voices = @import("voices.zig");
const Hand = @import("tests.zig").Hand;
const Session = @import("../app/session.zig");
const Project = @import("../app/project.zig");
const Ready = @import("../app/voice.zig").Ready;
const Pair = sig.Pair;
const alloc = std.testing.allocator;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;

pub fn energy(x: []const Pair) f32 {
    var sum: f32 = 0;
    for (x) |y| sum += @reduce(.Add, y * y);
    return sum;
}
/// A module by itself, with a cable for each voice in every jack.
pub const Bench = struct {
    hand: *Hand,
    m: *Module,
    pub fn init(kind: Module.Kind) !Bench {
        const h = try alloc.create(Hand);
        errdefer alloc.destroy(h);
        h.in.count = @splat(0);
        return .{ .hand = h, .m = try .create(alloc, kind, 3, 48000) };
    }
    pub fn deinit(b: Bench) void {
        b.m.release();
        alloc.destroy(b.hand);
    }
    pub fn plug(b: Bench, jack: []const u8, voices: usize) usize {
        for (Module.describe(b.m.kind).in, 0..) |port, i| if (std.mem.eql(u8, port.name, jack)) {
            b.hand.in.count[i] = voices;
            for (0..voices) |v| b.hand.hold(i, v, 0);
            return i;
        };
        unreachable;
    }
    pub fn set(b: Bench, name: []const u8, v: i32) void {
        std.debug.assert(b.m.setNamed(name, v));
    }
    pub fn run(b: Bench, voices: usize) void {
        b.hand.run(b.m, voices, 64);
    }
    pub fn audio(b: Bench, voice: usize) []const Pair {
        return &b.m.out[0].audio.data[voice];
    }
};

test "a module sounds the same frame by frame, as in a loop, and in whole blocks" {
    const h = try alloc.create(Hand);
    defer alloc.destroy(h);
    for (std.enums.values(Module.Kind)) |kind| {
        // These only ever see whole blocks, or have a test of their own.
        if (Module.device(kind)) continue;
        switch (kind) {
            .track, .tape, .voices, .grain, .plugin => continue,
            else => {},
        }
        const a = try Module.create(alloc, kind, 5, 48000);
        defer a.release();
        const b = try Module.create(alloc, kind, 5, 48000);
        defer b.release();
        var random = std.Random.DefaultPrng.init(6);
        const r = random.random();
        const voices: usize = if (Module.poly(kind)) 3 else 1;
        for (0..40) |n| {
            for (0..Module.max_in) |jack| {
                h.in.count[jack] = if (jack % 2 == 0) voices else 1;
                for (0..voices) |v| {
                    const still = (r.float(f32) * 2 - 1) * @as(f32, if (n % 5 == 0) 0 else 1);
                    const rough = r.boolean();
                    for (&h.in.values[jack][v]) |*x| x.* = if (rough) .{ r.float(f32) - 0.5, r.float(f32) - 0.5 } else sig.both(still);
                }
            }
            // The mix of an effect glides in steps, which are smaller here, and a
            // Protein asks for a time once in each step.
            const steps = Module.inserts(kind) or Module.Protein.sortOf(kind) != null;
            if (n == 0 or n % 8 == 7 and !steps) for (Module.describe(kind).params, 0..) |p, i| {
                const v = r.intRangeAtMost(i32, p.min, p.max);
                a.set(i, v);
                b.set(i, v);
            };
            h.in.voices = voices;
            h.in.note_count = 0;
            h.in.part_count = 0;
            h.in.rewired = false;
            h.in.asleep = 0;
            h.in.pads = &@splat(null);
            const ctx = sig.Context{ .rate = 48000, .tempo = 120, .playing = false, .jump = false, .position = 0, .increment = 0, .frames = 64 };
            a.process(&h.in, &ctx, 0, 64);
            h.in.loop = true;
            for (0..64) |i| b.process(&h.in, &ctx, i, i + 1);
            h.in.loop = false;
            for (a.out[0..Module.describe(kind).out.len], b.out[0..Module.describe(kind).out.len], 0..) |*x, *y, jack| {
                errdefer std.debug.print("{t}, jack {d}, block {d}\n", .{ kind, jack, n });
                try equal(x.count(), y.count());
                for (0..x.count()) |v| for (0..64) |i| {
                    errdefer std.debug.print("voice {d}, frame {d}: {any} {any}\n", .{ v, i, x.at(v, i), y.at(v, i) });
                    try expect(@reduce(.Max, @abs(x.at(v, i) - y.at(v, i))) < 0.0001);
                };
            }
        }
    }
}

test "the voices of a circuit keep to themselves, and rest when nobody hears them" {
    for ([_]Module.Kind{ .ir3109, .diode_ladder, .ladder, .vesta1_vcf, .korg35, .ssm2040, .cem3320, .sem_vcf, .pole_vcf, .bare_vcf, .logic_vcf, .bridge_vcf, .ba662, .cem3360, .ring_mod, .vector_mixer }) |kind| {
        errdefer std.debug.print("{t}\n", .{kind});
        const alone = try Bench.init(kind);
        defer alone.deinit();
        const among = try Bench.init(kind);
        defer among.deinit();
        const names: []const []const u8 = switch (kind) {
            .ring_mod => &.{ "X", "Y" },
            .vector_mixer => &.{ "A", "C" },
            else => &.{"In"},
        };
        var random = std.Random.DefaultPrng.init(6);
        const r = random.random();
        for (0..60) |n| {
            for (names) |name| {
                const one = alone.plug(name, 8);
                const all = among.plug(name, 8);
                for (0..64) |i| for (0..8) |v| {
                    const x = r.float(f32) - 0.5;
                    if (v == 3) alone.hand.in.values[one][v][i] = sig.both(x);
                    among.hand.in.values[all][v][i] = sig.both(x);
                };
            }
            alone.run(8);
            among.run(8);
            if (n < 2) continue;
            // The other voices only share the number of steps of the solver.
            for (alone.audio(3), among.audio(3)) |x, y| try expect(@reduce(.Max, @abs(x - y)) < 0.0005);
            // Resonance takes a lot of level from the diode ladder.
            try expect(energy(alone.audio(3)) > 0.0001 and energy(among.audio(5)) > 0.0001);
            for ([_]usize{ 0, 2, 4, 7 }) |v| try equal(0, energy(alone.audio(v)));
        }
    }
    for ([_]Module.Kind{ .model_d, .vesta1_vco, .cem3340, .ssm2030, .discrete_vco, .juno_dco, .acid_vco, .ms_vco, .cem3394, .gas_tubes }) |kind| {
        errdefer std.debug.print("{t}\n", .{kind});
        const b = try Bench.init(kind);
        defer b.deinit();
        const jack = b.plug("Pitch", 8);
        for (0..8) |v| b.hand.hold(jack, v, @as(f32, @floatFromInt(v)) / 7);
        for (0..20) |_| b.run(8);
        for (0..8) |v| try expect(energy(b.audio(v)) > 0.5);
        b.hand.in.asleep = 0b0100_0010;
        const ctx = sig.Context{ .rate = 48000, .tempo = 120, .playing = false, .jump = false, .position = 0, .increment = 0, .frames = 64 };
        b.m.process(&b.hand.in, &ctx, 0, 64);
        for (0..8) |v| try expect((energy(b.audio(v)) == 0) == (v == 1 or v == 6));
        b.hand.in.asleep = 0xff;
        b.m.process(&b.hand.in, &ctx, 0, 64);
        for (0..8) |v| try equal(0, energy(b.audio(v)));
        b.run(8);
        for (0..8) |v| try expect(energy(b.audio(v)) > 0.5);
    }
}

test "filters of old synthesizers follow the cutoff and its jacks by octaves" {
    for ([_]Module.Kind{ .ir3109, .ladder, .vesta1_vcf, .korg35, .ssm2040, .cem3320, .sem_vcf, .pole_vcf, .bare_vcf, .logic_vcf, .bridge_vcf }) |kind| {
        errdefer std.debug.print("{t}\n", .{kind});
        // How much of a tone of 2 kHz is left, with the filter opened three
        // octaves above 250 Hz by its knob, its CV, or a key.
        var left: [4]f32 = undefined;
        for (&left, 0..) |*sum, way| {
            const b = try Bench.init(kind);
            defer b.deinit();
            const in = b.plug("In", 1);
            const cutoff = b.plug("Cutoff", 1);
            const pitch = b.plug("Pitch", 1);
            b.set("RESO", 0);
            b.set("DRIVE DB", -24);
            b.set("KEY", 100);
            b.set("CV AMT", 50);
            b.set("CUTOFF", if (way == 0) 2000 else 250);
            // Fifty percent of eight octaves.
            if (way == 1) b.hand.hold(cutoff, 0, 0.75);
            if (way == 2) b.hand.hold(pitch, 0, 3);
            sum.* = 0;
            for (0..200) |n| {
                for (&b.hand.in.values[in][0], 0..) |*x, i| x.* = sig.both(0.5 * @sin(2 * std.math.pi * 2000.0 / 48000.0 * @as(f32, @floatFromInt((n * 64 + i) % 24))));
                b.run(1);
                if (n >= 100) sum.* += energy(b.audio(0));
            }
        }
        for (left[1..3]) |x| try std.testing.expectApproxEqRel(left[0], x, 0.01);
        try expect(left[3] < left[0] / 30);
    }
}

test "the swoop envelope waits below, shoots past, settles where the filter is, and goes back" {
    const b = try Bench.init(.swoop);
    defer b.deinit();
    const gate = b.plug("Gate", 2);
    b.set("ATTACK", 100);
    b.set("DECAY", 200);
    b.set("RELEASE", 200);
    b.set("DIP", 40);
    b.set("PEAK", 70);
    const out = struct {
        fn last(x: Bench, voice: usize) f32 {
            return x.m.out[0].cv.data[voice][63];
        }
    };
    b.run(2);
    try std.testing.expectApproxEqAbs(-0.4, out.last(b, 0), 1e-4);
    // One key: the other voice keeps waiting.
    b.hand.hold(gate, 0, 1);
    var high: f32 = -1;
    var reached: usize = 0;
    // 100 ms are 75 blocks of 64 frames.
    for (0..600) |n| {
        b.run(2);
        for (b.m.out[0].cv.data[0]) |y| if (y > high) {
            high = y;
            reached = n;
        };
    }
    try std.testing.expectApproxEqAbs(0.7, high, 1e-3);
    try expect(reached > 70 and reached < 80);
    try std.testing.expectApproxEqAbs(0, out.last(b, 0), 0.01);
    try std.testing.expectApproxEqAbs(-0.4, out.last(b, 1), 1e-4);
    b.hand.hold(gate, 0, 0);
    for (0..600) |_| b.run(2);
    try std.testing.expectApproxEqAbs(-0.4, out.last(b, 0), 1e-3);
}

test "with LEGATO a voice slides between keys that overlap, and otherwise starts afresh" {
    const Run = struct {
        v: Voices = .{},
        out: [6]sig.Signal = @splat(.silent(.cv)),
        /// One block of 64 frames with keys that go down or up on their frame.
        fn block(x: *@This(), used: usize, legato: bool, keys: []const struct { u16, bool, u7 }) void {
            var notes = sig.Notes{};
            for (keys) |k| _ = notes.push(.{ .frame = k[0], .on = k[1], .lane = 0, .pitch = k[2], .velocity = 100, .drum = false });
            x.v.process(&.{ .used = used, .glide = 0.02, .legato = legato }, &.{&notes}, &x.out, 64);
        }
        fn pitch(x: *const @This(), i: usize) f32 {
            return x.out[0].cv.data[0][i];
        }
        fn gate(x: *const @This(), i: usize) f32 {
            return x.out[1].cv.data[0][i];
        }
    };
    var x = Run{};
    x.block(1, true, &.{.{ 5, true, 72 }});
    // Nothing to slide from.
    try equal(0, x.gate(4));
    try equal(1, x.gate(5));
    try equal(1, x.pitch(5));
    x.block(1, true, &.{ .{ 10, true, 60 }, .{ 40, false, 72 } });
    for (0..64) |i| try equal(1, x.gate(i));
    try equal(1, x.pitch(9));
    try expect(x.pitch(10) > 0.95 and x.pitch(40) < 0.6 and x.pitch(63) > 0.2);
    // Let go, and played again: a new start, without a slide.
    x.block(1, true, &.{ .{ 0, false, 60 }, .{ 20, true, 84 } });
    try equal(0, x.gate(0));
    try equal(0, x.gate(19));
    try equal(1, x.gate(20));
    try equal(2, x.pitch(20));
    // The first key is still down when the second one goes.
    x.block(1, true, &.{ .{ 0, true, 72 }, .{ 32, false, 72 } });
    for (0..64) |i| try equal(1, x.gate(i));
    try expect(x.pitch(31) < 1.6 and x.pitch(63) > x.pitch(31) + 0.1);
    // Without it every key starts the voice, and slides from wherever it was.
    x = .{};
    x.block(1, false, &.{ .{ 5, true, 72 }, .{ 30, true, 60 } });
    try expect(x.pitch(5) < 0.1);
    try equal(1, x.gate(29));
    try equal(0, x.gate(30));
    try equal(1, x.gate(31));
    // With several voices, each key still has an envelope of its own.
    x = .{};
    x.block(4, true, &.{ .{ 5, true, 72 }, .{ 30, true, 60 } });
    var open: f32 = 0;
    for (0..4) |v| open += x.out[1].cv.data[v][31];
    try equal(2, open);
}

test "the ladders of GLIESE_710 whistle at the end of the knob, wherever the cutoff is" {
    for ([_]i32{ 13, 14 }) |model| for ([_]i32{ 0, 1, 35, 100 }) |saturate| for ([_]i32{ 60, 1000, 12000 }) |hz| for ([_]i32{ 85, 95 }) |reso| {
        const b = try Bench.init(.filter);
        defer b.deinit();
        const in = b.plug("In", 1);
        for ([_]struct { []const u8, i32 }{ .{ "MODEL", model }, .{ "SATURATE", saturate }, .{ "CUTOFF", hz }, .{ "RESO", reso } }) |x| b.set(x[0], x[1]);
        for (0..1500) |n| {
            // A click, and nothing after it.
            b.hand.hold(in, 0, if (n == 0) 0.5 else 0);
            b.run(1);
        }
        errdefer std.debug.print("model {d}, saturation {d}, {d} Hz, resonance {d}: {d}\n", .{ model, saturate, hz, reso, energy(b.audio(0)) });
        try expect((energy(b.audio(0)) > 0.05) == (reso == 95 and saturate > 0));
    };
}

test "every ready-made voice plays in tune, falls silent, rests, and comes back from a file" {
    try voicesFrom(0);
}
test "so does every other one of them" {
    try voicesFrom(1);
}
test "the synthesizers with names do all of that as well" {
    for (std.enums.values(Ready)) |x| {
        errdefer std.debug.print("{t}\n", .{x});
        try playsAndRests(.{ .ready = x });
    }
}
test "the wheel brings Condor's ring modulator in, and pressing a held key opens it" {
    const Run = struct {
        /// How loud it is, and how much of that is in quick changes.
        fn f(move: ?sig.Move, out: []Pair) !f32 {
            const s = try Session.create(alloc, 48000);
            defer s.destroy();
            _ = try s.load(0, .{ .ready = .condor }, null);
            if (move) |m| _ = s.engine.inbox.push(.{ .time = 0, .move = m });
            _ = s.engine.inbox.push(.{ .time = 0, .on = true, .pitch = 57, .velocity = 100 });
            s.engine.render(out);
            var quick: f32 = 0;
            var all: f32 = 0;
            for (out[12001..], out[12000 .. out.len - 1]) |x, before| {
                quick += (x[0] - before[0]) * (x[0] - before[0]);
                all += x[0] * x[0];
            }
            return quick / all;
        }
    };
    const n = 24000;
    const heard = try alloc.alloc(Pair, 3 * n);
    defer alloc.free(heard);
    const plain = try Run.f(null, heard[0..n]);
    const wheel = try Run.f(.{ .number = 1, .value = 1 }, heard[n..][0..n]);
    const pressed = try Run.f(.{ .number = 128, .value = 1 }, heard[2 * n ..]);
    var apart: f32 = 0;
    var all: f32 = 0;
    for (heard[0..n], heard[n..][0..n]) |a, b| {
        apart += (a[0] - b[0]) * (a[0] - b[0]);
        all += a[0] * a[0];
    }
    errdefer std.debug.print("{d} {d} {d}, apart {d}\n", .{ plain, wheel, pressed, apart / all });
    try expect(apart > 0.05 * all);
    try expect(pressed > 1.5 * plain);
}

fn voicesFrom(first: usize) !void {
    var i: usize = 0;
    for (std.enums.values(Module.Kind)) |kind| if (Module.oscillates(kind)) {
        defer i += 1;
        if (i % 2 != first) continue;
        errdefer std.debug.print("{t}\n", .{kind});
        try playsAndRests(.{ .voice = kind });
    };
}
fn playsAndRests(item: Session.Item) !void {
    const rate = 24000;
    const heard = try alloc.alloc(Pair, rate / 2);
    defer alloc.free(heard);
    const s = try Session.create(alloc, rate);
    defer s.destroy();
    _ = try s.load(0, item, null);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const t = try Project.read(alloc, rate, text);
    defer t.destroy();
    try equal(s.patch.modules.items.len, t.patch.modules.items.len);
    try equal(s.patch.cables.items.len, t.patch.cables.items.len);
    // Nothing sounds before a key goes down.
    s.engine.render(heard);
    try expect(energy(heard) < 0.0001);
    _ = s.engine.inbox.push(.{ .time = 0, .on = true, .pitch = 57, .velocity = 100 });
    s.engine.render(heard);
    errdefer std.debug.print("energy {d}\n", .{energy(heard)});
    try expect(energy(heard) > 5);
    if (item == .ready and moving(item.ready)) {
        // Repeat on a second key through the recalled project. Each test
        // includes the original rhythmic and spectral processing.
        try checkTones(item.ready, 57, heard, rate);
        t.engine.render(heard);
        try expect(t.engine.inbox.push(.{ .time = 0, .on = true, .pitch = 62, .velocity = 100 }));
        t.engine.render(heard);
        try expect(energy(heard) > 5);
        try checkTones(item.ready, 62, heard, rate);
    } else if (!(item == .voice and item.voice == .granular or item == .ready and (item.ready == .ant_colony or item.ready == .marsh_frogs))) {
        // At A3 a sub one octave down repeats at 110 Hz. These bass
        // patches transpose once before dividing a second time.
        const bass = item == .ready and switch (item.ready) {
            .king_fly, .kf_ant, .dark_lord, .dark_velvet, .dark_relay, .dark_claw => true,
            else => false,
        };
        try checkPeriod(heard[rate / 6 ..], @as(f32, rate) / (if (bass) @as(f32, 55) else 110));
    }
    _ = s.engine.inbox.push(.{ .time = 0, .on = false, .pitch = 57, .velocity = 0 });
    for (0..9) |_| s.engine.render(heard);
    try expect(energy(heard) < 0.0001);
    // And then costs nothing, for none of its voices is asked for anything. The
    // release of a pad takes its time.
    const rests = struct {
        fn f(all: []const *Module) bool {
            for (all) |osc| if (Module.oscillates(osc.kind)) {
                for (0..8) |v| if (osc.out[0].audio.data[v][0][0] != 0) return false;
            };
            return true;
        }
    }.f;
    for (0..12) |_| if (!rests(s.patch.modules.items)) s.engine.render(heard);
    try expect(rests(s.patch.modules.items));
}
fn moving(key: Ready) bool {
    // Piano beating and inharmonic resonator modes are not periodic. Test
    // a pitched component on two keys, including a project round trip.
    if (@import("../app/voice.zig").programRole(key)) |role| {
        if (role == .piano or role == .percussion) return true;
    }
    return switch (key) {
        .dark_hive, .daphne_ex, .leto_stab, .leto_cascade, .ceres_relay, .ceres_lattice, .artemis_loom, .artemis_bit, .helix_grid, .traveler_spire => true,
        else => false,
    };
}

/// Fraction of power at a pitched component by quadrature correlation.
/// Gated arpeggios, tape and moving filters need not repeat as waveforms.
fn tone(x: []const Pair, note: f64, rate: f64) f64 {
    const step = std.math.tau * 440 * @exp2((note - 69) / 12) / rate;
    var re: f64 = 0;
    var im: f64 = 0;
    var power: f64 = 0;
    for (x, 0..) |pair, i| {
        const angle = step * @as(f64, @floatFromInt(i));
        const a: f64 = pair[0];
        re += a * @cos(angle);
        im += a * @sin(angle);
        power += a * a;
    }
    if (power == 0) return 0;
    return 2 * (re * re + im * im) / (power * @as(f64, @floatFromInt(x.len)));
}

fn checkTones(key: Ready, note: u7, heard: []const Pair, rate: f64) !void {
    if (key == .dark_hive) {
        // Three consecutive notes of the seeded 7.1 Hz sequence. Listen
        // between glides. The minor grid requantizes after transposition.
        const sequence: [3]f64 = if (note == 57) .{ 32, 34, 31 } else .{ 38, 39, 36 };
        for (sequence, [_]usize{ 1200, 4650, 7750 }, [_]usize{ 3760, 6720, 10450 }) |pitch, start, end| {
            const x = heard[start..end];
            const share = tone(x, pitch, rate);
            try expect(share > 0.3 and share > @max(tone(x, pitch - 1, rate), tone(x, pitch + 1, rate)) + 0.05);
        }
        return;
    }
    const x = heard[heard.len / 3 ..];
    // The stab is in chord mode, with a strong major third. Relay's
    // suboscillator is the lowest stable component.
    const pitch = @as(f64, @floatFromInt(note)) + switch (key) {
        .leto_stab => @as(f64, 4),
        .ceres_relay => -12,
        else => 0,
    };
    const share = @max(tone(x, pitch - 0.1, rate), tone(x, pitch, rate), tone(x, pitch + 0.1, rate));
    const adjacent = @max(tone(x, pitch - 1, rate), tone(x, pitch + 1, rate));
    errdefer std.debug.print("{t} key {d}, pitch share {d}, adjacent {d}\n", .{ key, note, share, adjacent });
    try expect(share > 0.01 and share > 3 * adjacent);
}

fn checkPeriod(x: []const Pair, period: f32) !void {
    var best: f32 = 0;
    var cents: f32 = 0;
    for (0..21) |k| {
        const c = @as(f32, @floatFromInt(k)) - 10;
        const y = again(x, period * @exp2(-c / 1200));
        if (y > best) {
            best = y;
            cents = c;
        }
    }
    errdefer std.debug.print("{d} at {d} cents\n", .{ best, cents });
    for ([_]f32{ -100, 100 }) |c| try expect(best > 0.85 and best > again(x, period * @exp2(-c / 1200)) + 0.01);
}

/// How well a sound repeats after a time that lies between frames.
fn again(x: []const Pair, period: f32) f32 {
    const whole: usize = @intFromFloat(period);
    const part = period - @floor(period);
    var ab: f32 = 0;
    var aa: f32 = 0;
    var bb: f32 = 0;
    for (x[0 .. x.len - whole - 1], 0..) |a, k| {
        const b = x[k + whole][0] * (1 - part) + x[k + whole + 1][0] * part;
        ab += a[0] * b;
        aa += a[0] * a[0];
        bb += b * b;
    }
    return ab / @sqrt(aa * bb);
}

test "C1 Circuit IR3109 profile changes response, keeps stereo paired and slots reproducible" {
    var results: [5][2][64]Pair = undefined;
    for (&results, 0..) |*block, i| {
        const b = try Bench.init(.ir3109);
        defer b.deinit();
        const jack = b.plug("In", 2);
        b.set("CHARACTER", if (i < 2) 0 else 100);
        b.set("SPREAD", if (i == 0 or i == 2) 0 else 100);
        if (i == 1) b.set("CAP BP", -2000);
        for (0..2) |v| b.hand.hold(jack, v, 0.75);
        b.run(2);
        for (block, 0..) |*out, v| {
            out.* = b.audio(v)[0..64].*;
            for (out) |pair| try expect(std.math.isFinite(pair[0]) and pair[0] == pair[1]);
        }
    }
    try equal(results[0], results[1]);
    try equal(results[2][0], results[2][1]);
    try equal(results[3], results[4]);
    try expect(!std.mem.eql(u8, std.mem.asBytes(&results[0]), std.mem.asBytes(&results[2])));
    try expect(!std.mem.eql(u8, std.mem.asBytes(&results[3][0]), std.mem.asBytes(&results[3][1])));
}

test "rack panel controls recover Hz, milliseconds and linear values after smoothing" {
    const values = @import("vintage.zig").panelValues;
    for ([_]Module.Kind{ .mn_filter, .pr_filter, .pr_env, .rm_poles, .rm_modes, .rm_contour, .ap_env, .ap_window, .ap_space, .dl_filter, .transient }) |kind| {
        const m = try Module.create(alloc, kind, 1, 48000);
        defer m.release();
        _ = m.follow(sig.block);
        const panel = values(m);
        const count = @min(m.about.params.len, panel.len);
        for (m.about.params[0..count], panel[0..count]) |param, actual| {
            try std.testing.expectApproxEqAbs(@as(f32, @floatFromInt(param.initial)), actual, 0.001);
        }
        for (panel[count..]) |empty| try equal(@as(f32, 0), empty);
    }
}
