//! Tests with a plug-in that is only here for them, in all three formats.
const std = @import("std");
const sig = @import("../signal.zig");
const Module = @import("../module.zig");
const Plugin = @import("../plugin.zig");
const Patch = @import("../patch.zig");
const Engine = @import("../engine.zig");
const Track = @import("../track.zig");
const common = @import("common.zig");
const fake = @import("fake.zig");
const Session = @import("../../app/session.zig");
const Project = @import("../../app/project.zig");
const Pair = sig.Pair;
const Notes = sig.Notes;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const same = std.testing.expectEqualStrings;
const near = std.testing.expectApproxEqAbs;
const formats = &fake.formats;
const knob = Plugin.first_knob;

/// The host kept to the rules of the format.
fn fair(b: *const fake.Body) !void {
    if (b.fault) |x| {
        std.debug.print("{t}: {s}\n", .{ b.kind, x });
        return error.BrokenRule;
    }
}
/// The settings that a knob can turn, by their places among them.
fn turnable(p: *const Plugin, n: usize) usize {
    var left = n;
    return for (p.parameters, 0..) |*x, i| {
        if (x.reads) continue;
        if (left == 0) break i;
        left -= 1;
    } else unreachable;
}
/// These jacks have a cable, and no others.
fn cabled(p: *Plugin, ins: []const usize, outs: []const usize, fresh: bool) void {
    var j = Plugin.Jacks{};
    for (ins) |i| j.in.set(i);
    for (outs) |i| j.out.set(i);
    p.listen(&j, fresh);
}
/// And everything has ended.
fn over() !void {
    for (fake.all()) |*b| {
        try fair(b);
        try equal(fake.Stage.gone, b.stage);
        try equal(0, b.refs);
    }
}
/// A module that is fed by hand.
const Rig = struct {
    m: *Module,
    b: *fake.Body,
    in: *Module.Inputs,
    notes: Notes = .{},
    frames: u64 = 0,
    playing: bool = true,

    fn init(format: Plugin.Format, kind: fake.Kind) !Rig {
        const m = try Module.create(alloc, .plugin, 1, 48000);
        errdefer m.release();
        try m.state.plugin.load(m, &fake.entry(format, kind));
        const in = try alloc.create(Module.Inputs);
        in.* = .{ .values = @splat(@splat(@splat(sig.both(0)))), .count = @splat(0), .voices = 1, .notes = undefined, .note_count = 0, .rewired = true };
        return .{ .m = m, .b = fake.body(0), .in = in };
    }
    fn deinit(r: *Rig) void {
        alloc.destroy(r.in);
        r.m.release();
    }
    fn p(r: *const Rig) *Plugin {
        return r.m.state.plugin;
    }
    /// One block.
    fn run(r: *Rig, frames: usize) void {
        r.in.notes[0] = &r.notes;
        const ctx = sig.Context{ .rate = 48000, .tempo = 120, .playing = r.playing, .jump = false, .position = @as(f64, @floatFromInt(r.frames)) * 0.04, .increment = 0.04, .frames = frames };
        r.m.process(r.in, &ctx, 0, frames);
        r.frames += frames;
        r.in.rewired = false;
        r.notes.clear();
    }
    fn turn(r: *Rig, frame: usize, number: u8, value: f32, pitch: ?u7) void {
        r.in.note_count = 1;
        _ = r.notes.turn(.{ .frame = @intCast(frame), .lane = 0, .number = number, .value = value, .pitch = pitch });
    }
    fn key(r: *Rig, frame: usize, on: bool, pitch: u7) void {
        r.in.note_count = 1;
        _ = r.notes.push(.{ .frame = @intCast(frame), .on = on, .lane = 0, .pitch = pitch, .velocity = if (on) 100 else 0, .drum = false });
    }
    fn noise(r: *Rig, random: std.Random, jack: usize) void {
        r.in.count[jack] = 1;
        for (&r.in.values[jack][0]) |*x| x.* = .{ random.float(f32) - 0.5, random.float(f32) - 0.5 };
    }
    fn sound(r: *const Rig) *const [sig.block]Pair {
        return &r.m.out[0].audio.data[0];
    }
    fn played(r: *const Rig) *const Notes {
        return &r.m.out[1].notes;
    }
};
/// What everything in the rack may rely on.
const Law = struct {
    held: [128]?u64 = @splat(null),
    now: u64 = 0,
    count: usize = 0,
    fn check(l: *Law, notes: *const Notes, frames: usize) !void {
        var before: usize = 0;
        for (notes.slice()) |n| {
            const order = 2 * @as(usize, n.frame) + @intFromBool(n.on);
            try expect(n.frame < frames and order >= before);
            before = order;
            const h = &l.held[n.pitch];
            try equal(n.on, h.* == null);
            if (h.*) |since| try expect(since < l.now + n.frame);
            h.* = if (n.on) l.now + n.frame else null;
            if (n.on) l.count += 1;
        }
        l.now += frames;
    }
    fn silent(l: *const Law) !void {
        for (l.held) |h| try equal(null, h);
    }
};

test "a plug-in of every format is found, starts, plays and ends by the rules" {
    try fake.reset();
    for (formats) |f| for (std.enums.values(fake.Kind)) |k| if (fake.exists(f, k)) {
        const e = fake.entry(f, k);
        if (f != .unit) {
            const list = try Plugin.look(alloc, e.path);
            defer alloc.free(list);
            const x = for (list) |*x| {
                if (x.id.same(&e.id)) break x;
            } else return error.NotListed;
            try same(e.name.text(), x.name.text());
            try same("Nobody", x.maker.text());
            try equal(e.sort, x.sort);
            try equal(@as(usize, if (f == .clap) 5 else 4), list.len);
        }
        var r = try Rig.init(f, k);
        try equal(k, r.b.kind);
        try same(if (f == .unit) "Fake" else e.name.text(), r.m.title());
        for (0..3) |_| {
            r.run(64);
            _ = r.p().watch(r.m);
        }
        try equal(3, r.b.blocks);
        try equal(1, r.b.starts);
        try equal(@as(f64, 48000), r.b.rate);
        try equal(k != .effect and k != .wide, r.p().hears());
        r.deinit();
        try over();
    };
    // Nothing is left of one that does not exist, or is only half there.
    const m = try Module.create(alloc, .plugin, 1, 48000);
    defer m.release();
    for (formats) |f| {
        var e = fake.entry(f, .effect);
        e.id = switch (f) {
            .unit => .{ .unit = .{ .type = 1, .subtype = 2, .maker = 3 } },
            .clap => .{ .clap = .from("fake.nothing") },
            .vst3 => .{ .vst3 = @splat(1) },
            .pd => unreachable,
        };
        try std.testing.expectError(error.PluginMissing, m.state.plugin.load(m, &e));
        e.path = if (f == .clap) "/nowhere/x.clap" else "/nowhere/x.vst3";
        try std.testing.expectError(error.PluginMissing, m.state.plugin.load(m, &e));
        try expect(m.state.plugin.core == null and m.state.plugin.entry == null);
    }
}
test "a plug-in hears whether it plays for a file, and then it may take its time" {
    try fake.reset();
    for (formats) |f| for ([_]bool{ false, true }) |offline| {
        const m = try Module.create(alloc, .plugin, 1, 48000);
        defer m.release();
        m.offline = offline;
        try m.state.plugin.load(m, &fake.entry(f, .effect));
        try equal(offline, fake.body(0).patient);
        const in = try alloc.create(Module.Inputs);
        defer alloc.destroy(in);
        in.* = .{ .values = @splat(@splat(@splat(sig.both(0)))), .count = @splat(0), .voices = 1, .notes = undefined, .note_count = 0, .rewired = false };
        m.process(in, &.{ .rate = 48000, .tempo = 120, .playing = false, .jump = false, .position = 0, .increment = 0.04, .frames = 64 }, 0, 64);
        try equal(1, fake.body(0).blocks);
        try equal(null, fake.body(0).fault);
    };
}
test "sound goes through a plug-in in time, at any length of a block" {
    try fake.reset();
    var random = std.Random.DefaultPrng.init(1);
    for (formats) |f| for ([_]fake.Kind{ .effect, .small }) |k| {
        var r = try Rig.init(f, k);
        defer r.deinit();
        for ([_]i32{ 500, 125, 1000 }, 0..) |position, step| {
            r.m.set(knob, position);
            for ([_]usize{ 64, 1, 7, 64, 33 }) |n| {
                r.noise(random.random(), 0);
                r.run(n);
                for (r.sound()[0..n], r.in.values[0][0][0..n]) |y, x| {
                    const gain = @as(f32, @floatFromInt(position)) / 500;
                    const want = if (k == .small) sig.both((x[0] + x[1]) / 2 * gain) else x * sig.both(gain);
                    for (0..2) |c| try near(@as([2]f32, want)[c], @as([2]f32, y)[c], 0.00001);
                }
            }
            // A setting is only sent when it moves.
            try equal(step, r.b.moves);
        }
        try expect(r.b.playing and r.b.tempo == 120);
        try near((@as(f64, @floatFromInt(r.frames)) - 33) * 0.04 / 960, r.b.beat, 0.000001);
        r.playing = false;
        r.run(64);
        try expect(!r.b.playing);
        // Half of it, and half as loud.
        r.m.set(0, 50);
        r.m.set(1, 50);
        for (0..200) |_| r.run(64);
        for (r.sound(), r.in.values[0][0]) |y, x| {
            const wet: f32 = if (k == .small) (x[0] + x[1]) / 2 * 2 else x[0] * 2;
            try near((wet + x[0]) / 4, y[0], 0.0001);
        }
        // What is not a number goes neither into it nor out of it.
        r.in.values[0][0][7] = .{ std.math.nan(f32), -std.math.inf(f32) };
        r.b.sick = true;
        r.run(64);
        for (r.sound()) |y| try expect(std.math.isFinite(y[0]) and std.math.isFinite(y[1]));
        try near(0, r.sound()[7][0], 0.0001);
        try fair(r.b);
    };
}
test "notes reach a plug-in on their frames, and leave it the same way" {
    try fake.reset();
    var random = std.Random.DefaultPrng.init(2);
    const q = random.random();
    for (formats) |f| for ([_]fake.Kind{ .instrument, .player, .small }) |k| if (fake.exists(f, k)) {
        var r = try Rig.init(f, k);
        defer r.deinit();
        var law = Law{};
        var held: [128]bool = @splat(false);
        var sent: [4096]fake.Note = undefined;
        var count: usize = 0;
        for (0..300) |_| {
            const n = 1 + q.uintLessThan(usize, 64);
            const start = r.frames;
            const first = count;
            // In the order of time, and what ends before what begins.
            for (0..n) |i| for ([_]bool{ false, true }) |on| for (0..2) |_| {
                if (q.uintLessThan(u32, 30) > 0) continue;
                const pitch: u7 = @intCast(40 + q.uintLessThan(u32, 12));
                if (held[pitch] == on) continue;
                // No key ends on the frame on which it begins.
                if (!on) for (sent[first..count]) |x| {
                    if (x.pitch == pitch and x.at == start + i) break;
                };
                held[pitch] = on;
                r.key(i, on, pitch);
                sent[count] = .{ .at = start + i, .on = on, .pitch = pitch, .velocity = if (on) 100.0 / 127.0 else 0 };
                count += 1;
            };
            r.run(n);
            try law.check(r.played(), n);
            // Every key clicks where it begins, and plays an octave higher at once.
            var clicks: [64]f32 = @splat(0);
            var on: usize = 0;
            for (sent[first..count]) |x| if (x.on) {
                clicks[@intCast(x.at - start)] += @as(f32, @floatFromInt(x.pitch)) / 128;
                on += 1;
            };
            if (k != .player) for (r.sound()[0..n], clicks[0..n]) |y, c| try near(c, y[0], 0.00001);
            if (f == .unit and k != .player or f == .vst3 and k == .small) continue;
            try equal(count - first, r.played().count);
            for (sent[first..count], r.played().slice()) |x, y| {
                try equal(x.at, start + y.frame);
                try equal(x.on, y.on);
                try equal(x.pitch + 12, y.pitch);
                try equal(@as(u7, if (x.on) 100 else 0), y.velocity);
            }
        }
        try expect(count > 200);
        try equal(count, r.b.count);
        for (sent[0..count], r.b.heard[0..count]) |x, y| {
            try equal(x.at, y.at);
            try equal(x.on, y.on);
            try equal(x.pitch, y.pitch);
            try near(x.velocity, y.velocity, 0.000001);
        }
        // Without its cable, nothing holds the keys any more.
        r.in.rewired = true;
        r.in.note_count = 0;
        r.run(64);
        var down: usize = 0;
        for (held) |h| down += @intFromBool(h);
        try expect(down > 0);
        try equal(count + down, r.b.count);
        for (r.b.heard[count..r.b.count]) |x| try expect(!x.on and held[x.pitch]);
        try law.check(r.played(), 64);
        if (f != .unit or k == .player) try law.silent();
        try fair(r.b);
    };
}
test "wheels reach a plug-in in the way of its format, and rest when nobody holds them" {
    for (formats) |f| for ([_]fake.Kind{ .instrument, .player }) |kind| if (fake.exists(f, kind)) {
        try fake.reset();
        var r = try Rig.init(f, kind);
        {
            defer r.deinit();
            const b = r.b;
            b.mute = true;
            r.turn(0, 129, -0.5, null);
            r.turn(3, 1, 1, null);
            r.key(3, true, 60);
            r.turn(9, 128, 0.25, 60);
            r.turn(20, 129, 1, null);
            r.key(30, false, 60);
            r.turn(40, 74, 0.5, null);
            r.run(64);
            // A VST3 reads the bend queue before its separate event list.
            // MODE has three steps, and it is no wheel for the fake.
            const Seen = struct { u64, u8, f64, ?u8 };
            const all: []const Seen = switch (f) {
                .vst3 => &.{ .{ 0, 129, -0.5, null }, .{ 20, 129, 1, null }, .{ 9, 128, 0.25, 60 } },
                .unit => &.{ .{ 0, 129, -0.5, null }, .{ 3, 1, 1, null }, .{ 9, 128, 0.25, 60 }, .{ 20, 129, 1, null }, .{ 40, 74, 0.5, null } },
                .clap => if (kind == .player) &.{ .{ 0, 129, -0.5, null }, .{ 3, 1, 1, null }, .{ 9, 128, 0.25, 60 }, .{ 20, 129, 1, null } } else &.{ .{ 0, 129, -0.5, null }, .{ 3, 1, 1, null }, .{ 9, 128, 0.25, 60 }, .{ 20, 129, 1, null }, .{ 40, 74, 0.5, null } },
                .pd => unreachable,
            };
            try equal(all.len, b.turns);
            for (all, b.wheels[0..b.turns]) |want, got| {
                try expect(want[0] == got.at and want[1] == got.number and std.meta.eql(want[3], got.pitch));
                try near(want[2], got.value, 0.005);
            }
            if (f == .vst3) {
                try equal(3, b.mode);
                // The knob and the window follow.
                _ = r.p().watch(r.m);
                try equal(1000, r.m.get(knob + 1));
            }
            // It rests for a while and has forgotten everything.
            b.turns = 0;
            b.ask(.restart);
            for (0..4) |_| {
                _ = r.p().watch(r.m);
                r.run(64);
            }
            if (f != .unit) for (b.wheels[0..b.turns]) |w| {
                if (w.number == 129 and w.value == 1) break;
            } else return error.Forgotten;
            // The cable is gone, and with it whoever holds the wheels.
            b.turns = 0;
            r.in.note_count = 0;
            r.in.rewired = true;
            r.run(64);
            var bent = false;
            for (b.wheels[0..b.turns]) |w| {
                try equal(0, w.value);
                bent = bent or w.number == 129;
            }
            try expect(bent and b.turns == @as(usize, if (f == .vst3) 1 else if (f == .clap and kind == .player) 2 else 3));
            try fair(b);
            // Whoever stands behind a player hears them too.
            if (kind != .player) continue;
            r.turn(7, 129, 0.75, null);
            r.run(64);
            const passed = r.played().moves();
            try expect(passed.len == 1 and passed[0].frame == 7);
            try near(0.75, passed[0].value, 0.005);
        }
        try over();
    };
}
test "whatever a plug-in plays, no key ends on its first frame or stays" {
    try fake.reset();
    const N = fake.Note;
    const on = struct {
        fn f(at: u64, pitch: u8) N {
            return .{ .at = at, .on = true, .pitch = pitch, .velocity = 1 };
        }
    }.f;
    const off = struct {
        fn f(at: u64, pitch: u8) N {
            return .{ .at = at, .on = false, .pitch = pitch };
        }
    }.f;
    const Case = struct { plays: [2][]const N, comes: [2][]const N };
    const cases = [_]Case{
        // Begins and ends at once: it lasts for one frame.
        .{ .plays = .{ &.{ on(5, 60), off(5, 60) }, &.{} }, .comes = .{ &.{ on(5, 60), off(6, 60) }, &.{} } },
        // The same on the last frame.
        .{ .plays = .{ &.{ on(63, 60), off(63, 60) }, &.{} }, .comes = .{ &.{on(63, 60)}, &.{off(0, 60)} } },
        // Struck twice without an end.
        .{ .plays = .{ &.{ on(1, 60), on(9, 60) }, &.{off(3, 60)} }, .comes = .{ &.{ on(1, 60), off(9, 60), on(9, 60) }, &.{off(3, 60)} } },
        // An end without a beginning.
        .{ .plays = .{ &.{off(4, 60)}, &.{} }, .comes = .{ &.{}, &.{} } },
        // Struck again on the frame on which it ends.
        .{ .plays = .{ &.{on(2, 60)}, &.{ off(7, 60), on(7, 60), off(8, 60) } }, .comes = .{ &.{on(2, 60)}, &.{ off(7, 60), on(7, 60), off(8, 60) } } },
        // An attack of one key before the end of another.
        .{ .plays = .{ &.{ on(2, 61), on(5, 60), off(5, 61) }, &.{off(0, 60)} }, .comes = .{ &.{ on(2, 61), off(5, 61), on(5, 60) }, &.{off(0, 60)} } },
        // Out of order.
        .{ .plays = .{ &.{ on(20, 60), on(3, 61) }, &.{ off(2, 61), off(1, 60) } }, .comes = .{ &.{ on(3, 61), on(20, 60) }, &.{ off(1, 60), off(2, 61) } } },
        // It ends late, and is struck again just then.
        .{ .plays = .{ &.{ on(63, 60), off(63, 60) }, &.{ on(0, 60), off(1, 60) } }, .comes = .{ &.{on(63, 60)}, &.{ off(0, 60), on(0, 60), off(1, 60) } } },
    };
    for ([_]Plugin.Format{ .clap, .vst3 }) |f| for (cases) |c| {
        var r = try Rig.init(f, .instrument);
        defer r.deinit();
        var law = Law{};
        for (c.plays, c.comes) |plays, comes| {
            r.b.plays = plays;
            r.run(64);
            try law.check(r.played(), 64);
            try equal(comes.len, r.played().count);
            for (comes, r.played().slice()) |x, y| {
                try equal(x.at, y.frame);
                try equal(x.on, y.on);
                try equal(x.pitch, y.pitch);
            }
        }
        try law.silent();
        try fair(r.b);
    };
    // Struck without any force. For a CLAP that is a note, for others an end.
    for ([_]Plugin.Format{ .clap, .vst3 }) |f| {
        var r = try Rig.init(f, .instrument);
        defer r.deinit();
        r.b.plays = &.{ on(5, 60), .{ .at = 9, .on = true, .pitch = 60 } };
        r.run(64);
        const got = r.played().slice();
        try equal(@as(usize, if (f == .clap) 3 else 2), got.len);
        try expect(!got[1].on and got[1].frame == 9);
        if (f == .clap) try expect(got[2].on and got[2].frame == 9 and got[2].velocity == 1);
        try fair(r.b);
    }
    // At random, for a while.
    var random = std.Random.DefaultPrng.init(3);
    const q = random.random();
    for ([_]Plugin.Format{ .clap, .vst3 }) |f| {
        var r = try Rig.init(f, .instrument);
        defer r.deinit();
        var law = Law{};
        for (0..3000) |i| {
            const n = 1 + q.uintLessThan(usize, 64);
            var list: [12]N = undefined;
            for (&list) |*x| x.* = .{ .at = q.uintLessThan(usize, n), .on = q.boolean(), .pitch = 50 + q.uintLessThan(u8, 5), .velocity = 0.5 };
            r.b.plays = list[0..q.uintLessThan(usize, list.len + 1)];
            if (i % 500 == 499) r.b.ask(.restart);
            r.run(n);
            try law.check(r.played(), n);
            if (i % 5 == 0) _ = r.p().watch(r.m);
        }
        try expect(law.count > 3000);
        // The last one still waits for the main thread.
        try equal(6, r.b.starts);
        try fair(r.b);
    }
}
test "knobs turn the settings of a plug-in, and follow when it moves them itself" {
    try fake.reset();
    for (formats) |f| {
        var r = try Rig.init(f, .effect);
        defer r.deinit();
        const p = r.p();
        const b = r.b;
        // Hidden ones and fixed ones are not there, and meters are no use to a knob.
        try equal(@as(usize, if (f == .unit) 4 else 3), p.parameters.len);
        for (p.parameters) |*x| try equal(std.mem.eql(u8, x.name.text(), "Meter"), x.reads);
        try same("Gain", p.knobName(0).?);
        try same("Mode", p.knobName(1).?);
        try equal(null, p.knobName(2));
        try equal(3, p.parameters[turnable(p, 1)].steps);
        try same("Two", p.says(1, 400).text());
        try same("Four", p.says(1, 1000).text());
        try same(if (f == .unit) "" else "0.50 x", p.says(0, 250).text());
        try equal(500, r.m.get(knob));
        r.run(64);
        try equal(0, b.moves);
        // In steps, wherever between them the knob stands.
        r.m.set(knob + 1, 400);
        r.run(64);
        try equal(1, b.mode);
        try expect(p.watch(r.m));
        try equal(333, r.m.get(knob + 1));
        for (0..3) |_| {
            r.run(64);
            try expect(!p.watch(r.m));
        }
        try equal(1, b.moves);
        // It moves by itself, and the knob goes there without sending it back.
        if (f != .unit) {
            b.own = 1.2345;
            r.run(64);
            try expect(p.watch(r.m));
            try equal(617, r.m.get(knob));
            r.run(64);
            try expect(!p.watch(r.m));
            try near(1.2345, b.gain, 0.00001);
            try equal(1, b.moves);
        }
        // Somebody turns it in the window. In two halves, it has to be told.
        const moves = b.moves;
        b.ask(.{ .turn = 0.4321 });
        r.run(64);
        try near(0.4321, b.gain, 0.00001);
        try equal(moves + @intFromBool(f == .vst3), b.moves);
        try expect(p.watch(r.m));
        try equal(216, r.m.get(knob));
        r.run(64);
        _ = p.watch(r.m);
        try near(0.4321, b.gain, 0.00001);
        // It moves once more before the knob's new place gets around.
        b.ask(.{ .turn = 0.8 });
        _ = p.watch(r.m);
        b.ask(.{ .turn = 0.9 });
        r.run(64);
        try near(0.9, b.gain, 0.00001);
        for (0..3) |_| {
            _ = p.watch(r.m);
            r.run(64);
        }
        try near(0.9, b.gain, 0.00001);
        try equal(450, r.m.get(knob));
        // The knob goes back to a place where it only followed.
        r.m.set(knob, 700);
        r.run(64);
        try near(1.4, b.gain, 0.00001);
        r.m.set(knob, 450);
        r.run(64);
        try near(0.9, b.gain, 0.00001);
        // Everything changed at once, as by a preset.
        if (f != .unit) {
            b.gain = 1.5;
            b.mode = 3;
            b.ask(.values);
            r.run(64);
            _ = p.watch(r.m);
            _ = p.watch(r.m);
            try equal(750, r.m.get(knob));
            try equal(1000, r.m.get(knob + 1));
        }
        // A knob learns from the window.
        p.learn(6);
        try expect(!p.watch(r.m));
        r.m.set(knob + 1, 0);
        for (0..3) |_| {
            _ = p.watch(r.m);
            r.run(64);
        }
        try equal(6, p.learning);
        b.ask(.{ .turn = 0.1 });
        r.run(64);
        try expect(p.watch(r.m));
        try same("Gain", p.knobName(6).?);
        try equal(50, r.m.get(knob + 6));
        try fair(b);
    }
}
test "a cable moves a setting of a plug-in, and the knob stays" {
    try fake.reset();
    for (formats) |f| {
        var r = try Rig.init(f, .effect);
        defer r.deinit();
        r.m.set(knob, 300);
        r.m.set(2, 100);
        r.in.count[2] = 1;
        for ([_]f32{ 0.25, -0.1, 5, std.math.nan(f32) }, [_]f32{ 1.1, 0.4, 2, 0.6 }) |x, want| {
            r.in.values[2][0] = @splat(sig.both(x));
            r.run(64);
            try near(want, r.b.gain, 0.0001);
            _ = r.p().watch(r.m);
            try equal(300, r.m.get(knob));
        }
        r.in.count[2] = 0;
        r.run(64);
        try near(0.6, r.b.gain, 0.0001);
        try fair(r.b);
    }
}
test "a setting that can be pushed keeps its knob while a cable moves it" {
    try fake.reset();
    for (formats) |f| {
        var r = try Rig.init(f, .wide);
        defer r.deinit();
        const p = r.p();
        const b = r.b;
        try equal(f == .clap, p.parameters[turnable(p, 0)].sways);
        r.m.set(knob, 300);
        r.m.set(2, 100);
        r.in.count[2] = 1;
        r.in.values[2][0] = @splat(sig.both(0.25));
        for (0..3) |_| {
            r.run(64);
            _ = p.watch(r.m);
        }
        try near(1.1, b.gain + b.sway, 0.0001);
        if (f != .clap) {
            try equal(0, b.sways);
            continue;
        }
        // Said once, and the knob is where it was.
        try near(0.6, b.gain, 0.0001);
        try equal(1, b.sways);
        try equal(300, r.m.get(knob));
        // Its own window can still move it, and never too far.
        b.ask(.{ .turn = 1.8 });
        r.run(64);
        try expect(p.watch(r.m));
        try equal(900, r.m.get(knob));
        r.run(64);
        try near(2, b.gain + b.sway, 0.0001);
        r.in.values[2][0] = @splat(sig.both(std.math.nan(f32)));
        r.run(64);
        try equal(0, b.sway);
        r.in.values[2][0] = @splat(sig.both(-0.5));
        r.run(64);
        try near(0.8, b.gain + b.sway, 0.0001);
        // Somebody points the knob elsewhere, and nothing pushes any more.
        p.point(r.m, 0, turnable(p, 1));
        r.run(64);
        try equal(0, b.sway);
        p.point(r.m, 0, turnable(p, 0));
        r.run(64);
        try expect(b.sway < -0.5);
        r.in.count[2] = 0;
        r.run(64);
        try equal(0, b.sway);
        try near(1.8, b.gain, 0.0001);
        // After a rest it hears it once more.
        r.in.count[2] = 1;
        r.run(64);
        b.sway = 0;
        b.ask(.restart);
        for (0..5) |_| {
            _ = p.watch(r.m);
            r.run(64);
        }
        try expect(b.starts == 2 and b.sway < -0.5);
        try fair(b);
    }
}
test "every sound that goes into a plug-in or comes out of it can have a jack" {
    try fake.reset();
    var random = std.Random.DefaultPrng.init(12);
    for (formats) |f| {
        var r = try Rig.init(f, .wide);
        defer r.deinit();
        const p = r.p();
        const b = r.b;
        const m = r.m;
        const list = p.buses();
        // Two channels at a time, and a unit does not have more anywhere.
        try equal(2, list.in_count);
        try equal(@as(u8, if (f == .unit) 3 else 4), list.out_count);
        const first = Plugin.first_out;
        const more = Plugin.first_more;
        for ([_][]const u8{ "Drums", "Bass", "Room" }, 0..) |name, i| {
            if (f == .unit or i < 2) try same(name, m.jackName(true, first + i));
        }
        if (f != .unit) try same("3-4 Room", m.jackName(true, first + 3));
        try same("Third", m.jackName(false, more));
        try same("Fourth", m.jackName(false, more + 1));
        try same("In 5", m.jackName(false, more + 2));
        try expect(!m.shows(true, first) and !m.shows(false, more));
        const outs = [_]usize{ first, first + 1, first + 2, first + 3 };
        const all = outs[0..list.out_count];
        cabled(p, &.{ more, more + 1 }, all, true);
        try expect(m.shows(true, first) and m.shows(false, more) and !m.shows(false, more + 2));
        for ([_]usize{ 64, 7, 33 }) |n| {
            r.noise(random.random(), 0);
            r.noise(random.random(), more);
            r.noise(random.random(), more + 1);
            r.run(n);
            for (0..n) |i| {
                const x = r.in.values[0][0][i];
                const third = r.in.values[more][0][i];
                const fourth = r.in.values[more + 1][0][i];
                const want = [_]Pair{ x * sig.both(0.1) + third, sig.both(x[0] * 0.2 + (fourth[0] + fourth[1]) / 2), x * sig.both(0.3), x * sig.both(-0.3) };
                for (all, want[0..all.len]) |jack, y| for (0..2) |c| try near(@as([2]f32, y)[c], @as([2]f32, m.out[jack].audio.data[0][i])[c], 0.00001);
                try near(x[0], r.sound()[i][0], 0.00001);
            }
        }
        // Only what somebody listens to is on. A CLAP has no switches.
        const starts = b.starts;
        if (f != .clap) {
            try equal(@as(u8, if (f == .unit) 0b1101 else 0b1101), b.on_in);
            try equal(0b1111, b.on_out);
        }
        cabled(p, &.{more}, &.{first + 1}, false);
        r.in.count[more + 1] = 0;
        for (0..4) |_| {
            _ = p.watch(m);
            r.noise(random.random(), 0);
            r.run(64);
        }
        try equal(if (f == .clap) starts else starts + 1, b.starts);
        if (f != .clap) {
            try equal(0b0101, b.on_in);
            try equal(0b0101, b.on_out);
        }
        if (f == .unit) for (m.out[first].audio.data[0]) |x| try equal(sig.both(0), x);
        for (m.out[first + 1].audio.data[0], r.in.values[0][0]) |y, x| try near(x[0] * 0.2, y[1], 0.00001);
        // A jack that had a cable stays.
        try expect(m.shows(true, first) and m.shows(false, more + 1));
        p.hide(true, first);
        try expect(!m.shows(true, first));
        // Never anything that is no number.
        r.in.values[0][0][3] = sig.both(std.math.inf(f32));
        r.run(64);
        for (all) |jack| for (m.out[jack].audio.data[0]) |x| try expect(std.math.isFinite(x[0]) and std.math.isFinite(x[1]));
        // While it rests there is nothing to hear at any of them.
        if (f != .unit) {
            b.ask(.restart);
            _ = p.watch(m);
            r.run(64);
            for (m.out[first + 1].audio.data[0]) |x| try equal(sig.both(0), x);
        }
        try fair(b);
    }
}
test "in a loop, all sounds of a plug-in come one block later" {
    try fake.reset();
    for (formats) |f| {
        var r = try Rig.init(f, .wide);
        defer r.deinit();
        const p = r.p();
        const first = Plugin.first_out;
        cabled(p, &.{Plugin.first_more}, &.{ first, first + 1 }, true);
        r.in.loop = true;
        r.in.count[0] = 1;
        r.in.count[Plugin.first_more] = 1;
        var at: usize = 0;
        for (0..4) |_| {
            const ctx = sig.Context{ .rate = 48000, .tempo = 120, .playing = false, .jump = false, .position = 0, .increment = 0.04, .frames = 64 };
            for (0..64) |i| {
                const x = @as(f32, @floatFromInt(at)) / 1000;
                r.in.values[0][0][i] = sig.both(x);
                r.in.values[Plugin.first_more][0][i] = sig.both(2 * x);
                r.m.process(r.in, &ctx, i, i + 1);
                const was = @as(f32, @floatFromInt(at -| 64)) / 1000;
                try near(if (at < 64) 0 else was * 2.1, r.m.out[first].audio.data[0][i][0], 0.0001);
                try near(if (at < 64) 0 else was * 0.2, r.m.out[first + 1].audio.data[0][i][1], 0.0001);
                at += 1;
            }
        }
        try fair(r.b);
    }
}
test "where a setting is, or how loud something is, can move other modules" {
    try fake.reset();
    for (formats) |f| {
        var r = try Rig.init(f, .wide);
        defer r.deinit();
        const p = r.p();
        const meter = for (0..p.parameters.len) |i| {
            if (p.parameters[p.parameters.len - 1 - i].reads) break p.parameters.len - 1 - i;
        } else unreachable;
        try equal(null, p.expose(r.m, meter));
        try equal(0, p.tell(turnable(p, 0)).?);
        try equal(1, p.tell(meter).?);
        try equal(0, p.tell(turnable(p, 0)).?);
        try same("Gain", r.m.jackName(true, Plugin.first_tap));
        try expect(r.m.shows(true, Plugin.first_tap + 1) and !r.m.shows(true, Plugin.first_tap + 2));
        r.m.set(knob, 250);
        r.in.count[0] = 1;
        r.in.values[0][0] = @splat(.{ 0.75, -0.5 });
        for (0..4) |_| r.run(64);
        for (r.m.out[Plugin.first_tap].cv.data[0]) |v| try near(0.25, v, 0.0001);
        for (r.m.out[Plugin.first_tap + 1].cv.data[0]) |v| try near(0.75, v, 0.0001);
        // It goes there evenly.
        r.in.values[0][0] = @splat(sig.both(0.25));
        r.run(64);
        r.run(64);
        const way = &r.m.out[Plugin.first_tap + 1].cv.data[0];
        try near(0.5, way[31], 0.0001);
        try near(0.25, way[63], 0.0001);
        p.hide(true, Plugin.first_tap + 1);
        r.run(64);
        r.run(64);
        try equal(0, way[63]);
        try equal(null, p.tapFor(meter));
        try fair(r.b);
    }
}
test "any setting can get a knob with a jack, or move without one" {
    try fake.reset();
    for (formats) |f| {
        var r = try Rig.init(f, .wide);
        defer r.deinit();
        const p = r.p();
        const m = r.m;
        const mode = turnable(p, 1);
        p.point(m, 1, null);
        try expect(!m.hides(knob + 1) and m.hides(knob + 8) and m.hides(Plugin.amountAt(8)));
        // Those that are always there wait for somebody who teaches them.
        try equal(8, p.expose(m, mode).?);
        try equal(8, p.expose(m, mode).?);
        try expect(!m.hides(knob + 8) and m.moves(knob + 8));
        try same("Mode", m.jackName(false, Plugin.cvJack(8)));
        r.m.set(Plugin.amountAt(8), 100);
        r.in.count[Plugin.cvJack(8)] = 1;
        r.in.values[Plugin.cvJack(8)][0] = @splat(sig.both(0.7));
        r.run(64);
        try equal(2, r.b.mode);
        r.in.count[Plugin.cvJack(8)] = 0;
        r.run(64);
        try equal(0, r.b.mode);
        cabled(p, &.{Plugin.cvJack(8)}, &.{}, false);
        try expect(!m.hides(Plugin.amountAt(8)));
        // Without a knob, and its own window hears of it too.
        p.point(m, 8, null);
        p.ask(mode, 0.67);
        r.run(64);
        try equal(2, r.b.mode);
        _ = p.watch(m);
        try equal(null, p.asked);
        try near(0.6667, p.shareOf(mode), 0.001);
        try same("Three", p.sayOf(mode, 0.67).text());
        // The knob of another setting follows.
        p.ask(turnable(p, 0), 0.9);
        r.run(64);
        _ = p.watch(m);
        try equal(900, m.get(knob));
        // Until there are no knobs left.
        for (0..Plugin.knobs) |k| p.point(m, k, turnable(p, 0));
        try equal(null, p.expose(m, mode));
        try fair(r.b);
    }
}
test "wheels that a plug-in moves go on behind it" {
    try fake.reset();
    for (formats) |f| {
        var r = try Rig.init(f, if (f == .unit) .wide else .instrument);
        defer r.deinit();
        const all = [_]fake.Wheel{ .{ .at = 2, .number = 129, .value = 0.5 }, .{ .at = 9, .number = 1, .value = 1 }, .{ .at = 20, .number = 128, .value = 0.25, .pitch = 60 }, .{ .at = 40, .number = 128, .value = 0.75 } };
        r.b.own_wheels = &all;
        r.run(64);
        const got = r.played().moves();
        try equal(all.len, got.len);
        for (all, got) |x, y| {
            try expect(x.at == y.frame and x.number == y.number and std.meta.eql(x.pitch, if (y.pitch) |p| @as(u8, p) else null));
            try near(x.value, y.value, 0.005);
        }
        r.run(64);
        try equal(0, r.played().moves().len);
        try fair(r.b);
    }
}
test "a plug-in starts again when it asks, and keys that are still down sound again" {
    try fake.reset();
    for ([_]Plugin.Format{ .clap, .vst3 }) |f| {
        var r = try Rig.init(f, .instrument);
        defer r.deinit();
        const b = r.b;
        var law = Law{};
        r.key(3, true, 60);
        r.run(64);
        try law.check(r.played(), 64);
        try equal(1, r.played().count);
        b.ask(.restart);
        // Nothing happens before the main thread hears of it, and then not
        // before the audio thread has let go.
        r.run(64);
        try equal(2, b.blocks);
        _ = r.p().watch(r.m);
        _ = r.p().watch(r.m);
        try equal(fake.Stage.running, b.stage);
        try law.check(r.played(), 64);
        // This one never gets there.
        r.key(1, true, 64);
        r.run(64);
        try equal(fake.Stage.active, b.stage);
        try law.check(r.played(), 64);
        try equal(2, b.blocks);
        try law.silent();
        // One key comes and goes in the meantime, and another one stays.
        r.key(50, true, 62);
        r.key(60, false, 64);
        r.run(64);
        r.key(20, true, 63);
        r.key(40, false, 62);
        r.run(64);
        try law.check(r.played(), 64);
        _ = r.p().watch(r.m);
        try equal(fake.Stage.active, b.stage);
        try equal(2, b.starts);
        try equal(1, b.count);
        r.key(4, false, 60);
        r.run(7);
        try law.check(r.played(), 7);
        try equal(3, b.blocks);
        try equal(4, b.count);
        for (b.heard[1..4], [_]fake.Note{ .{ .at = 128, .on = true, .pitch = 60 }, .{ .at = 128, .on = true, .pitch = 63 }, .{ .at = 132, .on = false, .pitch = 60 } }) |x, y| {
            try equal(y.at, x.at);
            try equal(y.on, x.on);
            try equal(y.pitch, x.pitch);
            if (x.on) try near(100.0 / 127.0, x.velocity, 0.000001);
        }
        for (0..5) |_| {
            _ = r.p().watch(r.m);
            r.run(64);
            try law.check(r.played(), 64);
        }
        try equal(2, b.starts);
        try equal(4, b.count);
        r.key(0, false, 63);
        r.run(64);
        try law.check(r.played(), 64);
        try law.silent();
        try fair(b);
        // It does not come up any more. The module only falls silent.
        b.refuses = f == .clap;
        b.ask(.restart);
        for (0..5) |_| {
            _ = r.p().watch(r.m);
            r.key(3, true, 60);
            r.run(64);
        }
        if (f == .clap) {
            try equal(fake.Stage.made, b.stage);
            try equal(0, r.played().count);
            for (r.sound()) |x| try equal(sig.both(0), x);
        }
        try fair(b);
    }
    try over();
}
test "a plug-in listens to its side while something is plugged in there" {
    try fake.reset();
    for (formats) |f| for ([_]fake.Kind{ .effect, .small }) |k| {
        var r = try Rig.init(f, k);
        defer r.deinit();
        const p = r.p();
        const b = r.b;
        r.in.count[Plugin.side_jack] = 1;
        r.in.values[Plugin.side_jack][0] = @splat(.{ 0.01, 0.03 });
        // Before it plays, it learns about the cable at once.
        cabled(p, &.{Plugin.side_jack}, &.{}, true);
        r.run(64);
        const want: Pair = if (k == .small) sig.both(0.2) else .{ 0.1, 0.3 };
        for (r.sound()) |x| for (0..2) |c| try near(@as([2]f32, want)[c], @as([2]f32, x)[c], 0.0001);
        try expect(b.side);
        const starts = b.starts;
        try equal(@as(usize, if (f == .clap) 1 else 2), starts);
        if (k == .small) r.key(5, true, 60);
        r.run(64);
        // Later it rests for a moment. CLAP has nothing to switch.
        r.in.count[Plugin.side_jack] = 0;
        cabled(p, &.{}, &.{}, false);
        for (0..6) |_| {
            _ = p.watch(r.m);
            r.run(64);
        }
        for (r.sound()) |x| try equal(sig.both(0), x);
        // The key is still down, so it was struck again.
        if (k == .small) {
            try equal(@as(usize, if (f == .clap) 1 else 2), b.count);
            for (b.heard[0..b.count]) |x| try expect(x.on and x.pitch == 60);
        }
        try equal(f == .clap, b.side);
        try equal(if (f == .clap) starts else starts + 1, b.starts);
        // A cable that comes and goes before anybody looked is no news.
        cabled(p, &.{Plugin.side_jack}, &.{}, false);
        cabled(p, &.{}, &.{}, false);
        for (0..4) |_| {
            _ = p.watch(r.m);
            r.run(64);
        }
        try equal(if (f == .clap) starts else starts + 1, b.starts);
        try fair(b);
    };
    // The engine finds the cable.
    var e = Engine{ .alloc = alloc, .rate = 48000 };
    defer e.deinit();
    var patch = Patch{ .alloc = alloc, .rate = 48000 };
    defer patch.deinit();
    const lfo = try patch.add(.lfo);
    const m = try patch.add(.plugin);
    const out = try patch.add(.out);
    try m.state.plugin.load(m, &fake.entry(.vst3, .effect));
    const b = fake.body(0);
    try patch.connect(lfo, 0, m, Plugin.side_jack);
    try patch.connect(m, 0, out, 0);
    try e.publish(&patch);
    try expect(b.side);
    var buf: [256]Pair = undefined;
    e.render(&buf);
    var loud: f32 = 0;
    for (buf) |x| loud = @max(loud, @abs(x[0]));
    try expect(loud > 0.1);
    patch.disconnect(patch.cables.items[0]);
    try e.publish(&patch);
    try expect(b.side);
    for (0..3) |_| {
        _ = m.state.plugin.watch(m);
        e.render(&buf);
    }
    try expect(!b.side);
    try fair(b);
}
/// Noise goes in, and has to come out this much later, whatever MIX says.
fn wait(r: *Rig, frames: usize, seed: u64) !void {
    var random = std.Random.DefaultPrng.init(seed);
    var went: [4096]Pair = @splat(sig.both(0));
    var n: usize = 0;
    for (0..60) |i| {
        r.noise(random.random(), 0);
        // The fake one adds its two sides up if it only has one channel.
        if (r.b.kind == .small) for (&r.in.values[0][0]) |*x| {
            x.* = @splat(x[0]);
        };
        const size = ([_]usize{ 64, 1, 7, 64, 33 })[i % 5];
        r.run(size);
        for (r.in.values[0][0][0..size], r.sound()[0..size]) |x, y| {
            went[n] = x;
            // What was in there before is gone by now.
            if (n >= frames + 64) for (0..2) |c| try near(@as([2]f32, went[n - frames])[c], @as([2]f32, y)[c], 0.000001);
            n += 1;
        }
    }
    try expect(n > frames + 300);
}
test "a plug-in says how late it is, and the sound itself waits for it" {
    try fake.reset();
    for (formats) |f| for ([_]fake.Kind{ .effect, .small }) |k| for ([_]u32{ 0, 1, 64, 100, 1000 }) |late| {
        errdefer std.debug.print("{t} {t} {d}\n", .{ f, k, late });
        try fake.reset();
        fake.lateness = late;
        var r = try Rig.init(f, k);
        defer r.deinit();
        try equal(late, r.m.late());
        for ([_]i32{ 100, 50, 0 }) |mix| {
            r.m.set(0, mix);
            for (0..100) |_| r.run(64);
            try wait(&r, late, 5);
        }
        // Switched off, nothing passes through it.
        r.m.off.store(true, .monotonic);
        try equal(0, r.m.late());
        r.m.off.store(false, .monotonic);
        try equal(1, r.b.starts);
        // It changes its mind, twice before anybody looks.
        const blocks = r.b.blocks;
        for ([_]u32{ 777, 200, 0, 900 }) |now| {
            r.b.ask(.{ .late = 5 });
            r.b.ask(.{ .late = now });
            for (0..8) |_| {
                _ = r.p().watch(r.m);
                r.run(64);
            }
            try equal(now, r.m.late());
            for (0..20) |_| r.run(64);
            r.m.set(0, 50);
            for (0..100) |_| r.run(64);
            try wait(&r, now, 6);
        }
        // It rested once for each time and played on, whatever it says while
        // it starts. A unit does not even have to start again.
        for (0..20) |_| {
            _ = r.p().watch(r.m);
            r.run(64);
        }
        try equal(@as(usize, if (f == .unit) 1 else 5), r.b.starts);
        try expect(r.b.blocks > blocks + 4 * 160 + 20);
        try fair(r.b);
    };
    // Nothing comes out before anything went in.
    for (formats) |f| {
        try fake.reset();
        fake.lateness = 90;
        var r = try Rig.init(f, .effect);
        defer r.deinit();
        r.m.set(0, 50);
        r.in.count[0] = 1;
        r.in.values[0][0] = @splat(sig.both(1));
        for (0..3) |i| {
            r.run(64);
            for (r.sound(), i * 64..) |x, k| try near(@as(f32, if (k < 90) 0 else 1), x[0], 0.000001);
        }
    }
    // An instrument only has to say so.
    for (formats) |f| {
        try fake.reset();
        fake.lateness = 300;
        var r = try Rig.init(f, .instrument);
        defer r.deinit();
        try equal(300, r.m.late());
        r.key(10, true, 64);
        for (0..5) |i| {
            r.run(64);
            for (r.sound(), 0..) |x, k| try equal(sig.both(if (i * 64 + k == 310) 0.5 else 0), x);
        }
        try fair(r.b);
    }
}
test "a plug-in inside a loop is a block later, and what comes after the loop knows" {
    for (formats) |f| {
        try fake.reset();
        fake.lateness = 100;
        var e = Engine{ .alloc = alloc, .rate = 48000 };
        defer e.deinit();
        var patch = Patch{ .alloc = alloc, .rate = 48000 };
        defer patch.deinit();
        const source = try patch.add(.delay);
        const loop = try patch.add(.mix);
        const m = try patch.add(.plugin);
        const delay = try patch.add(.delay);
        const mix = try patch.add(.mix);
        const out = try patch.add(.out);
        try m.state.plugin.load(m, &fake.entry(f, .effect));
        out.set(0, 100);
        for ([_]*Module{ loop, mix }) |x| for (0..2) |i| x.set(i, 100);
        source.set(0, 1000);
        delay.set(0, 100);
        const line = source.state.delay.line;
        var random = std.Random.DefaultPrng.init(8);
        for (line) |*x| x.* = sig.both((random.random().float(f32) - 0.5) * 0.1);
        const sound = try alloc.dupe(Pair, line[line.len - 48000 ..]);
        defer alloc.free(sound);
        try patch.connect(source, 0, loop, 0);
        try patch.connect(loop, 0, m, 0);
        try patch.connect(m, 0, delay, 0);
        try patch.connect(delay, 0, loop, 1);
        try patch.connect(m, 0, mix, 0);
        try patch.connect(source, 0, mix, 1);
        try patch.connect(mix, 0, out, 0);
        try e.publish(&patch);
        try equal(164, e.plans.getLast().late);
        var buf: [4600]Pair = undefined;
        e.render(&buf);
        for (sound[0 .. buf.len - 164], buf[164..]) |x, y| try near(2 * x[0], y[0], 0.0002);
        try fair(fake.body(0));
    }
}
test "a unit whose delay never settles plays on, and nobody waits for nonsense" {
    try fake.reset();
    var r = try Rig.init(.unit, .effect);
    defer r.deinit();
    for (0..50) |i| {
        r.b.ask(.{ .late = @intCast(1 + i % 7) });
        _ = r.p().watch(r.m);
        r.run(64);
    }
    try equal(50, r.b.blocks);
    try equal(0, r.m.late());
    for ([_]Plugin.Format{ .clap, .vst3 }) |f| {
        try fake.reset();
        fake.lateness = std.math.maxInt(u32);
        var x = try Rig.init(f, .effect);
        defer x.deinit();
        try equal(0, x.m.late());
    }
    const bad = [_]f64{ std.math.nan(f64), std.math.inf(f64), -std.math.inf(f64), -1, 0, 0.4, 96001, 1e30 };
    for (bad) |v| try equal(0, common.latency(v, 48000));
    for ([_]f64{ 0.6, 1, 1023.9999, 96000 }, [_]u32{ 1, 1, 1024, 96000 }) |v, want| try equal(want, common.latency(v, 48000));
}
test "the rack waits for a plug-in, and tells the next one which part of the song it hears" {
    for (formats) |f| {
        try fake.reset();
        errdefer std.debug.print("{t}\n", .{f});
        const s = try Session.create(alloc, 48000);
        defer s.destroy();
        s.out.set(0, 100);
        s.engine.tempo.store(120, .monotonic); // 24000 frames are one beat
        fake.lateness = 500;
        const source = try s.patch.add(.delay);
        const mix = try s.patch.add(.mix);
        const one = try s.patch.add(.plugin);
        try one.state.plugin.load(one, &fake.entry(f, .effect));
        const first = fake.body(0);
        fake.lateness = 0;
        const two = try s.patch.add(.plugin);
        try two.state.plugin.load(two, &fake.entry(f, .effect));
        const second = fake.body(0);
        source.set(0, 1000);
        const line = source.state.delay.line;
        var random = std.Random.DefaultPrng.init(8);
        for (line) |*x| x.* = sig.both((random.random().float(f32) - 0.5) * 0.1);
        // What each frame should be: twice the sound, for both ways add up.
        const sound = try alloc.dupe(Pair, line[line.len - 48000 ..]);
        defer alloc.free(sound);
        for (0..2) |i| mix.set(i, 100);
        try s.patch.connect(source, 0, one, 0);
        try s.patch.connect(one, 0, two, 0);
        try s.patch.connect(two, 0, mix, 0);
        try s.patch.connect(source, 0, mix, 1);
        try s.patch.connect(mix, 0, s.out, 0);
        // The rest of the session would only be in the way.
        for (s.strips.items) |*x| x.channel.set(2, 1);
        try s.engine.publish(&s.patch);
        s.engine.playing.store(true, .release);
        var buf: [4000]Pair = undefined;
        s.engine.render(buf[0..64]);
        // The song has begun, but not for what sounds here.
        try equal(0, second.beat);
        try equal(0, first.beat);
        s.engine.render(buf[64..]);
        // A new processing block begins when the second clock reaches zero.
        const last: f64 = 4000 - (4000 - 500) % 64;
        try near(last / 24000, first.beat, 0.000001);
        try near((last - 500) / 24000, second.beat, 0.000001);
        const check = struct {
            fn check(want: []const Pair, have: []const Pair) !void {
                for (want, have, 0..) |x, y, i| if (@reduce(.Max, @abs(x + x - y)) > 0.001) {
                    std.debug.print("frame {d}: {any} instead of {any}\n", .{ i, y, x + x });
                    return error.Different;
                };
            }
        }.check;
        try check(sound[1000 - 500 ..][0..3000], buf[1000..]);
        // Later it is even later, and the rest of the rack follows.
        first.ask(.{ .late = 1200 });
        for (0..8) |_| {
            _ = s.collect();
            s.engine.render(buf[0..64]);
        }
        s.engine.collect();
        try equal(1200, s.engine.plans.getLast().late);
        s.engine.render(buf[0..2000]);
        s.engine.render(&buf);
        const at = 4000 + 8 * 64 + 2000;
        try check(sound[at - 1200 ..][0..4000], &buf);
        for ([_]*const fake.Body{ first, second }) |b| try fair(b);
    }
}
test "in a loop a plug-in answers one block late, and plays no notes" {
    try fake.reset();
    for (formats) |f| {
        var r = try Rig.init(f, .effect);
        defer r.deinit();
        r.in.loop = true;
        r.in.count[0] = 1;
        r.m.set(knob, 500);
        const ctx = sig.Context{ .rate = 48000, .tempo = 120, .playing = true, .jump = false, .position = 0, .increment = 0.04, .frames = 64 };
        for (0..5) |block| for (0..64) |i| {
            const n = block * 64 + i;
            r.in.values[0][0][i] = sig.both(@as(f32, @floatFromInt(n + 1)) / 1000);
            r.m.process(r.in, &ctx, i, i + 1);
            r.in.rewired = false;
            const want: f32 = if (n < 64) 0 else @as(f32, @floatFromInt(n + 1 - 64)) / 1000;
            try near(want, r.sound()[i][0], 0.00001);
        };
        try equal(5, r.b.blocks);
        try fair(r.b);
    }
    // The loop goes while keys are on their way, and the next block is short.
    for (formats) |f| {
        var r = try Rig.init(f, .instrument);
        defer r.deinit();
        const ctx = sig.Context{ .rate = 48000, .tempo = 120, .playing = true, .jump = false, .position = 0, .increment = 0.04, .frames = 64 };
        r.key(3, true, 60);
        r.key(40, true, 61);
        r.in.notes[0] = &r.notes;
        r.in.loop = true;
        for (0..50) |i| r.m.process(r.in, &ctx, i, i + 1);
        try equal(0, r.b.count);
        r.in.loop = false;
        r.in.rewired = false;
        r.notes.count = 0;
        r.key(2, false, 60);
        r.run(10);
        try equal(3, r.b.count);
        for (r.b.heard[0..3], [_]u64{ 3, 9, 9 }, [_]u8{ 60, 61, 60 }, [_]bool{ true, true, false }) |x, at, pitch, down| {
            try equal(at, x.at);
            try equal(pitch, x.pitch);
            try equal(down, x.on);
        }
        try fair(r.b);
    }
    var r = try Rig.init(.vst3, .instrument);
    defer r.deinit();
    r.in.loop = true;
    r.b.plays = &.{.{ .at = 3, .on = true, .pitch = 60, .velocity = 1 }};
    const ctx = sig.Context{ .rate = 48000, .tempo = 120, .playing = true, .jump = false, .position = 0, .increment = 0.04, .frames = 64 };
    for (0..200) |i| {
        r.m.process(r.in, &ctx, i % 64, i % 64 + 1);
        try equal(0, r.played().count);
    }
}
test "a plug-in saves both of its halves, and damaged states do no harm" {
    try fake.reset();
    var random = std.Random.DefaultPrng.init(4);
    const q = random.random();
    for ([_]Plugin.Format{ .clap, .vst3 }) |f| for ([_]fake.Kind{ .instrument, .effect }) |k| {
        var a = try Rig.init(f, k);
        defer a.deinit();
        a.b.gain = 0.75;
        a.b.mode = 2;
        a.b.look = 77;
        const state = try a.p().save(alloc);
        defer alloc.free(state);
        const again = try a.p().save(alloc);
        defer alloc.free(again);
        try std.testing.expectEqualSlices(u8, state, again);
        a.p().point(a.m, 0, null);
        a.p().point(a.m, 5, turnable(a.p(), 1));
        // Another one of them becomes the same, while it plays.
        var c = try Rig.init(f, k);
        defer c.deinit();
        c.run(64);
        try c.p().take(c.m, &a.p().face(), state);
        try equal(0.75, c.b.gain);
        try equal(2, c.b.mode);
        if (f == .vst3) try equal(77, c.b.look);
        try equal(null, c.p().knobName(0));
        try same("Mode", c.p().knobName(5).?);
        try equal(667, c.m.get(knob + 5));
        c.run(64);
        try equal(0.75, c.b.gain);
        for (0..200) |_| {
            const bad = try alloc.dupe(u8, state);
            defer alloc.free(bad);
            for (0..q.uintLessThan(usize, 4)) |_| bad[q.uintLessThan(usize, bad.len)] = q.int(u8);
            c.p().take(c.m, &.aimed(&.{ 1, 100, null, 10, 11 }), bad[0..q.uintLessThan(usize, bad.len + 1)]) catch |err| try equal(error.PluginState, err);
            // The setting itself may be nonsense now.
            c.b.gain = 1;
            c.b.mode = 0;
            c.b.ask(.values);
            c.run(64);
            _ = c.p().watch(c.m);
        }
        try fair(a.b);
        try fair(c.b);
    };
}
test "a project brings a plug-in back, but only from where plug-ins belong" {
    try fake.reset();
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    for (formats) |f| {
        const m = try s.load(s.strips.items.len, .{ .plugin = &fake.entry(f, .effect) }, null);
        m.set(knob, 300);
        m.set(knob + 1, 667);
        // Only the state knows this one.
        fake.body(0).look = 9;
    }
    const player = try s.load(0, .{ .plugin = &fake.entry(.clap, .player) }, null);
    player.off.store(true, .monotonic);
    var buf: [512]Pair = undefined;
    s.engine.render(&buf);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    try expect(std.mem.find(u8, text, fake.vst3_path) != null);
    const before = fake.all().len;
    const t = try Project.read(alloc, 48000, text);
    defer t.destroy();
    try equal(before + 4, fake.all().len);
    t.engine.render(&buf);
    var room: [Session.longest]u32 = undefined;
    for (t.chain(t.strips.items.len, &room), 0..) |id, i| {
        const m = t.patch.find(id).?;
        const b = for (fake.all()[before..]) |*b| {
            if (b.kind == .effect and b.format == formats[i]) break b;
        } else unreachable;
        try std.testing.expectEqualStrings(@tagName(formats[i]), @tagName(m.state.plugin.core.?));
        try near(0.6, b.gain, 0.0001);
        try equal(2, b.mode);
        if (formats[i] == .vst3) try equal(9, b.look);
    }
    const devices = t.devices(0, &room);
    try equal(1, devices.len);
    try expect(t.patch.find(devices[0]).?.off.load(.monotonic));
    // Modules get new numbers when they are read, and nothing else changes.
    const twice = try Project.write(alloc, t);
    defer alloc.free(twice);
    const v = try Project.read(alloc, 48000, twice);
    defer v.destroy();
    const thrice = try Project.write(alloc, v);
    defer alloc.free(thrice);
    try same(twice, thrice);

    // A path from a file counts only inside the folders for plug-ins.
    var room_: [1024]u8 = undefined;
    try same(fake.vst3_path, common.installed(fake.vst3_path, &room_).?);
    for ([_][]const u8{
        fake.outside,
        "/Library/Audio/Plug-Ins/VST3/../../../.." ++ fake.outside,
        "/Library/Audio/Plug-Ins/VST3",
        "/Library/Audio/Plug-Ins/VST3/",
        "/Library/Audio/Plug-Ins/VST3x/evil.vst3",
        "/Library/Audio/Plug-Ins/CLAP/../VST3/evil.clap",
        "",
        "..",
        "/",
        ".vst3",
        "/Library/Audio/Plug-Ins/VST3/..",
        "/Library/Audio/Plug-Ins/VST3/Some.component",
    }) |path| try equal(null, common.installed(path, &room_));
    // Not even if there is something at the end of such a path.
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(std.testing.io, "evil.vst3");
    const real = try tmp.dir.realPathFileAlloc(std.testing.io, "evil.vst3", alloc);
    defer alloc.free(real);
    const winding = try std.fmt.allocPrint(alloc, "/Library/Audio/Plug-Ins/VST3/../../../..{s}", .{real});
    defer alloc.free(winding);
    try equal(null, common.installed(winding, &room_));
    // One that lies elsewhere is looked for by its name, as on another computer.
    try same(fake.vst3_path, common.installed("/Users/somebody/Library/Audio/Plug-Ins/VST3/Symbiosis fake.vst3", &room_).?);
    try same(fake.clap_path, common.installed("Symbiosis fake.clap", &room_).?);
    const moved = try std.mem.replaceOwned(u8, alloc, text, fake.vst3_path, fake.outside);
    defer alloc.free(moved);
    const u = try Project.read(alloc, 48000, moved);
    defer u.destroy();
    // It keeps its place without being loaded.
    try equal(before + 4 + 4 + 3, fake.all().len);
    var missing: usize = 0;
    for (u.patch.modules.items) |m| if (m.kind == .plugin and m.state.plugin.core == null) {
        try same(fake.outside, m.state.plugin.entry.?.path);
        missing += 1;
    };
    try equal(1, missing);
    for (fake.all()) |*b| try fair(b);
}
/// The keys that arrive at a plug-in, as pitches.
fn chord(b: *fake.Body, out: []u8) []const u8 {
    var n: usize = 0;
    for (b.heard[0..b.count]) |x| if (x.on) {
        out[n] = x.pitch;
        n += 1;
    };
    b.count = 0;
    return out[0..n];
}
test "a plug-in that plays notes stands on a track like any MIDI device" {
    try fake.reset();
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    var room: [Session.longest]u32 = undefined;
    const synth = try s.load(0, .{ .plugin = &fake.entry(.clap, .instrument) }, null);
    const ear = fake.body(0);
    const m = try s.load(0, .{ .plugin = &fake.entry(.clap, .player) }, null);
    const b = fake.body(0);
    try std.testing.expectEqualSlices(u32, &.{m.id}, s.devices(0, &room));
    try std.testing.expectEqualSlices(u32, &.{synth.id}, s.instrument(0, &room));
    try std.testing.expectError(error.NeedsMidi, s.load(s.strips.items.len, .{ .plugin = &fake.entry(.clap, .player) }, null));
    // Between two others, and what is dropped before the instrument stays there.
    const up = try s.load(0, .{ .kind = .pitch }, m.id);
    const down = try s.load(0, .{ .kind = .pitch }, null);
    try std.testing.expectEqualSlices(u32, &.{ up.id, m.id, down.id }, s.devices(0, &room));
    // Each hands on all it has, at the jack where it has it.
    for (s.patch.cables.items) |c| for ([_]*const Module{ up, m, down }) |x| if (c.from == x.id) try equal(x.mouth(), c.output);
    s.open = .{ .strip = 0, .scene = 0 };
    s.arm();
    s.stop(0);
    var buf: [512]Pair = undefined;
    var got: [64]u8 = undefined;
    const Hit = struct {
        fn f(x: *Session, on: bool) void {
            _ = x.engine.typed.push(.{ .time = 0, .on = on, .pitch = 48, .velocity = 90 });
        }
    };
    s.engine.render(&buf);
    b.count = 0;
    ear.count = 0;
    Hit.f(s, true);
    s.engine.render(&buf);
    try std.testing.expectEqualSlices(u8, &.{48}, chord(b, &got));
    try std.testing.expectEqualSlices(u8, &.{60}, chord(ear, &got));
    // Switched off while the key is down. Everything behind it ends.
    m.off.store(true, .monotonic);
    s.engine.render(&buf);
    try equal(1, ear.count);
    try expect(!ear.heard[0].on and ear.heard[0].pitch == 60);
    try equal(1, b.count);
    Hit.f(s, false);
    s.engine.render(&buf);
    b.count = 0;
    ear.count = 0;
    Hit.f(s, true);
    s.engine.render(&buf);
    try std.testing.expectEqualSlices(u8, &.{48}, chord(ear, &got));
    try equal(0, b.count);
    m.off.store(false, .monotonic);
    s.engine.render(&buf);
    try equal(1, ear.count);
    try expect(!ear.heard[0].on and ear.heard[0].pitch == 48);
    Hit.f(s, false);
    s.engine.render(&buf);
    // Moved to the front, and taken away again. The others close the gap.
    try s.moveEffect(m.id, 0, up.id);
    try std.testing.expectEqualSlices(u32, &.{ m.id, up.id, down.id }, s.devices(0, &room));
    try s.moveEffect(m.id, 0, null);
    try std.testing.expectEqualSlices(u32, &.{ up.id, down.id, m.id }, s.devices(0, &room));
    const other = try s.load(0, .{ .plugin = &fake.entry(.vst3, .instrument) }, null);
    try std.testing.expectEqualSlices(u32, &.{other.id}, s.instrument(0, &room));
    const second = try s.load(0, .{ .plugin = &fake.entry(.clap, .player) }, m.id);
    try std.testing.expectEqualSlices(u32, &.{ up.id, down.id, second.id, m.id }, s.devices(0, &room));
    s.takeOut(m.id);
    try s.engine.publish(&s.patch);
    try std.testing.expectEqualSlices(u32, &.{ up.id, down.id, second.id }, s.devices(0, &room));
    s.takeOut(up.id);
    s.takeOut(down.id);
    s.takeOut(second.id);
    try s.engine.publish(&s.patch);
    try equal(0, s.devices(0, &room).len);
    try std.testing.expectEqualSlices(u32, &.{other.id}, s.instrument(0, &room));
    // A track that sorts its notes for several listeners, with a player in front.
    const u = try Session.create(alloc, 48000);
    defer u.destroy();
    const cables = u.patch.cables.items.len;
    const z = try u.load(0, .{ .plugin = &fake.entry(.clap, .player) }, null);
    for (u.patch.cables.items) |c| {
        if (c.from == u.strip().module.id) try equal(z.id, c.to);
        if (c.from == z.id) try equal(z.mouth(), c.output);
    }
    try expect(u.patch.cables.items.len <= cables + 1);
    u.toggle();
    for (0..50) |_| u.engine.render(&buf);
    const heard = fake.body(0);
    try expect(heard.count > 5);
    for (fake.all()) |*x| try fair(x);
}
test "a player that is missing lets the notes through, and an effect the sound" {
    const m = try Module.create(alloc, .plugin, 1, 48000);
    defer m.release();
    var e = fake.entry(.clap, .player);
    e.id = .{ .clap = .from("nobody.knows") };
    try m.state.plugin.restore(m, &e, &.{}, "state");
    try expect(m.player() and m.switches() and !m.effect());
    var in = Module.Inputs{ .values = @splat(@splat(@splat(sig.both(0)))), .count = @splat(0), .voices = 1, .notes = undefined, .note_count = 2, .rewired = true };
    var a = Notes{};
    var b = Notes{};
    in.notes[0] = &a;
    in.notes[1] = &b;
    const ctx = sig.Context{ .rate = 48000, .tempo = 120, .playing = true, .jump = false, .position = 0, .increment = 0.04, .frames = 64 };
    const note = sig.Note{ .frame = 5, .on = true, .lane = 2, .pitch = 50, .velocity = 77, .drum = false };
    // Two cables hold the same key. It ends with the last one.
    _ = a.push(note);
    _ = b.push(note);
    m.process(&in, &ctx, 0, 64);
    const out = &m.out[1].notes;
    var law = Law{};
    try law.check(out, 64);
    try equal(77, out.items[out.count - 1].velocity);
    var last = note;
    last.on = false;
    last.frame = 20;
    a.items[0] = last;
    b.count = 0;
    in.rewired = false;
    m.process(&in, &ctx, 0, 64);
    try equal(0, out.count);
    a.count = 0;
    b.count = 1;
    b.items[0] = last;
    m.process(&in, &ctx, 0, 64);
    try equal(1, out.count);
    try equal(20, out.items[0].frame);
    // The cable goes while the key is down.
    b.items[0] = note;
    m.process(&in, &ctx, 0, 64);
    try expect(out.count == 1 and out.items[0].on);
    in.note_count = 0;
    in.rewired = true;
    m.process(&in, &ctx, 0, 64);
    try expect(out.count == 1 and !out.items[0].on and out.items[0].frame == 0);
}
test "a plug-in's window opens, changes its size and closes by the rules" {
    try fake.reset();
    const Seen = struct {
        got: ?common.Size = null,
        fn resize(o: *anyopaque, x: common.Size) void {
            const seen: *@This() = @ptrCast(@alignCast(o));
            seen.got = x;
        }
    };
    for ([_]Plugin.Format{ .clap, .vst3 }) |f| for ([_]fake.Kind{ .effect, .instrument, .small }) |k| {
        var r = try Rig.init(f, k);
        defer r.deinit();
        var seen = Seen{};
        var view: u32 = 0;
        const frame = common.Frame{ .context = &seen, .resize = &Seen.resize };
        const opened = switch (r.p().core.?) {
            .unit, .live, .pd => unreachable,
            inline else => |x| x.attach(&view, frame),
        };
        if (k == .small) {
            try std.testing.expectError(error.NoWindow, opened);
            try fair(r.b);
            continue;
        }
        try equal(fake.size, try opened);
        try equal(@as(?*anyopaque, &view), r.b.window);
        try expect(r.b.shown);
        r.b.ask(.{ .size = .{ .w = 450, .h = 250 } });
        try equal(common.Size{ .w = 450, .h = 250 }, seen.got.?);
        const stretches = switch (r.p().core.?) {
            .unit, .live, .pd => unreachable,
            inline else => |x| x.stretches(),
        };
        try equal(k == .effect, stretches);
        const now = switch (r.p().core.?) {
            .unit, .live, .pd => unreachable,
            inline else => |x| x.stretch(.{ .w = 512, .h = 333 }),
        };
        try equal(common.Size{ .w = 500, .h = 300 }, now);
        try equal(now, r.b.wide);
        const refused = switch (r.p().core.?) {
            .unit, .live, .pd => unreachable,
            inline else => |x| x.stretch(.{ .w = 80, .h = 80 }),
        };
        try equal(now, refused);
        try equal(now, r.b.wide);
        // It opens again after it was closed.
        for (0..2) |_| {
            switch (r.p().core.?) {
                .unit, .live, .pd => unreachable,
                inline else => |x| x.detach(),
            }
            try expect(r.b.window == null and !r.b.shown);
            _ = switch (r.p().core.?) {
                .unit, .live, .pd => unreachable,
                inline else => |x| try x.attach(&view, frame),
            };
        }
        switch (r.p().core.?) {
            .unit, .live, .pd => unreachable,
            inline else => |x| x.detach(),
        }
        try fair(r.b);
    };
    try over();
}
test "a CLAP is called on the main thread when it asks, and its timer rings" {
    try fake.reset();
    var r = try Rig.init(.clap, .effect);
    defer r.deinit();
    r.run(64);
    try equal(0, r.b.calls);
    r.b.ask(.call);
    try equal(0, r.b.calls);
    _ = r.p().watch(r.m);
    _ = r.p().watch(r.m);
    try equal(1, r.b.calls);
    try std.testing.io.sleep(.fromMilliseconds(12), .awake);
    _ = r.p().watch(r.m);
    try equal(1, r.b.rings);
    try fair(r.b);
}
test "a plug-in plays on while the main thread turns, saves and restarts it" {
    try fake.reset();
    for (formats) |f| {
        var e = Engine{ .alloc = alloc, .rate = 48000 };
        defer e.deinit();
        var patch = Patch{ .alloc = alloc, .rate = 48000 };
        defer patch.deinit();
        const lfo = try patch.add(.lfo);
        const m = try patch.add(.plugin);
        const out = try patch.add(.out);
        const p = m.state.plugin;
        try p.load(m, &fake.entry(f, .effect));
        const b = fake.body(0);
        try patch.connect(lfo, 0, m, 0);
        try patch.connect(m, 0, out, 0);
        try e.publish(&patch);
        var stop = std.atomic.Value(bool).init(false);
        const audio = try std.Thread.spawn(.{}, struct {
            fn run(x: *Engine, done: *std.atomic.Value(bool)) void {
                var buf: [100]Pair = undefined;
                while (!done.load(.acquire)) x.render(&buf);
            }
        }.run, .{ &e, &stop });
        var random = std.Random.DefaultPrng.init(5);
        const q = random.random();
        const side = Patch.Cable{ .from = lfo.id, .output = 0, .to = m.id, .input = Plugin.side_jack };
        var plugged = false;
        var i: usize = 0;
        // A busy computer can keep the audio thread waiting, and then this goes on for longer.
        while (i < 4000 or (b.starts < 20 or @atomicLoad(usize, &b.blocks, .monotonic) <= 200) and i < 400_000) : (i += 1) {
            switch (q.uintLessThan(u32, 12)) {
                0 => m.set(knob + q.uintLessThan(usize, 2), q.intRangeAtMost(i32, 0, 1000)),
                1 => b.ask(.{ .turn = q.float(f32) * 2 }),
                2 => {
                    const state = try p.save(alloc);
                    defer alloc.free(state);
                    try p.take(m, &p.face(), state);
                },
                3 => b.ask(.restart),
                4 => {
                    if (plugged) patch.disconnect(side) else try patch.connect(lfo, 0, m, Plugin.side_jack);
                    plugged = !plugged;
                    try e.publish(&patch);
                },
                5 => p.point(m, 0, turnable(p, q.uintLessThan(usize, 2))),
                6 => p.learn(3),
                else => _ = p.watch(m),
            }
            if (i % 50 == 0) std.Thread.yield() catch {};
        }
        stop.store(true, .release);
        audio.join();
        try fair(b);
        try expect(b.blocks > 100);
        if (f != .unit) try expect(b.starts > 5);
    }
}
test "keys only reach a plug-in while it runs, however often it starts again" {
    try fake.reset();
    const Flag = std.atomic.Value(bool);
    for (formats) |f| {
        var r = try Rig.init(f, .small);
        defer r.deinit();
        const b = r.b;
        const p = r.p();
        var stop = Flag.init(false);
        var broken = Flag.init(false);
        var ran = std.atomic.Value(usize).init(0);
        const audio = try std.Thread.spawn(.{}, struct {
            fn play(x: *Rig, done: *Flag, bad: *Flag, blocks: *std.atomic.Value(usize)) void {
                var random = std.Random.DefaultPrng.init(6);
                const q = random.random();
                var law = Law{};
                var down = false;
                while (!done.load(.acquire)) {
                    const n = 1 + q.uintLessThan(usize, 64);
                    if (q.boolean()) {
                        down = !down;
                        x.key(q.uintLessThan(usize, n), down, 60);
                    }
                    x.run(n);
                    law.check(x.played(), n) catch bad.store(true, .release);
                    _ = blocks.fetchAdd(1, .release);
                }
            }
        }.play, .{ &r, &stop, &broken, &ran });
        var plugged = false;
        var i: usize = 0;
        var next: usize = 0;
        while (b.starts < 200 and i < 20_000_000) : (i += 1) {
            // It runs for a moment in between.
            if (ran.load(.acquire) >= next) {
                next = ran.load(.monotonic) + 9;
                plugged = !plugged;
                cabled(p, if (plugged) &.{Plugin.side_jack} else &.{}, &.{}, false);
                if (f != .unit) b.ask(.restart);
            }
            _ = p.watch(r.m);
        }
        stop.store(true, .release);
        audio.join();
        try fair(b);
        try expect(!broken.load(.acquire));
        try equal(200, b.starts);
        try expect(b.count > 100);
    }
}

test "an AU keeps sounding through a latency change and receives releases from the gap" {
    try fake.reset();
    var r = try Rig.init(.unit, .instrument);
    defer r.deinit();
    const p = r.p();
    r.key(0, true, 60);
    r.key(1, true, 64);
    r.turn(2, 64, 1, null);
    r.run(64);
    r.b.ask(.{ .late = 96 });
    _ = p.watch(r.m);
    _ = p.watch(r.m);
    r.key(4, false, 60);
    r.run(64);
    r.turn(8, 64, 0, null);
    r.run(64);
    _ = p.watch(r.m);
    r.run(64);
    r.run(64);
    try fair(r.b);
    try equal(1, r.b.starts);
    try equal(3, r.b.count);
    try expect(!r.b.heard[2].on and r.b.heard[2].pitch == 60);
    try equal(2, r.b.turns);
    try equal(0, r.b.wheels[1].value);
}

test "a preset supersedes earlier edits even before the next block" {
    try fake.reset();
    for (formats) |f| {
        var r = try Rig.init(f, .effect);
        defer r.deinit();
        const p = r.p();
        r.run(64);
        const state = try p.save(alloc);
        defer alloc.free(state);
        p.ask(turnable(p, 0), 0.125);
        if (f == .vst3) r.b.ask(.{ .turn = 0.5 });
        if (f == .unit) try p.program(r.m, 1) else try p.take(r.m, &p.face(), state);
        r.run(64);
        try equal(@as(f32, if (f == .unit) 2 else 1), r.b.gain);
        try fair(r.b);
    }
}

test "a rejected plug-in state survives a project save and a broken preset rolls back" {
    try fake.reset();
    for (formats) |f| {
        const m = try Module.create(alloc, .plugin, 1, 48000);
        defer m.release();
        const p = m.state.plugin;
        const data = "broken state";
        const face = Plugin.Face.aimed(&.{ 10, null, 100 });
        try p.restore(m, &fake.entry(f, .effect), &face, data);
        try expect(p.core == null and p.rejected);
        const kept = try p.save(alloc);
        defer alloc.free(kept);
        try same(data, kept);
        try equal(face, p.face());
    }
    var r = try Rig.init(.vst3, .effect);
    defer r.deinit();
    const p = r.p();
    const damaged = try p.save(alloc);
    defer alloc.free(damaged);
    damaged[damaged.len - 5] = 'X';
    r.b.gain = 1.75;
    r.b.look = 5;
    try std.testing.expectError(error.PluginState, p.take(r.m, &p.face(), damaged));
    try equal(1.75, r.b.gain);
    try equal(5, r.b.look);
    try fair(r.b);
}

test "snapshots retain private VST3 controller state and accept old parameter-only corners" {
    try fake.reset();
    var r = try Rig.init(.vst3, .effect);
    defer r.deinit();
    const p = r.p();
    r.b.look = 37;
    try p.snap(0);
    const shot = try p.shotOf(alloc, 0);
    defer alloc.free(shot);
    try p.takeShot(1, shot, "");
    r.b.look = 99;
    try p.recallState(r.m, 1);
    try equal(99, r.b.look);
    try p.recallState(r.m, 0);
    try equal(37, r.b.look);
    try fair(r.b);
}

test "a VST3 I/O change renegotiates the buses and drops removed outputs" {
    try fake.reset();
    var r = try Rig.init(.vst3, .effect);
    defer r.deinit();
    const p = r.p();
    try equal(1, p.buses().out_count);
    r.run(64);
    r.b.kind = .small;
    r.b.ask(.layout);
    _ = p.watch(r.m);
    r.run(64);
    _ = p.watch(r.m);
    try equal(0, p.buses().out_count);
    try equal(1, p.core.?.vst3.ins);
    r.run(64);
    try fair(r.b);
}

test "a CLAP full rescan replaces cookies and remaps the panel and snapshots by ID" {
    try fake.reset();
    var r = try Rig.init(.clap, .wide);
    defer r.deinit();
    const p = r.p();
    const meter = p.tell(1).?;
    try p.snap(0);
    r.run(64);
    r.b.ask(.layout);
    _ = p.watch(r.m);
    r.run(64);
    p.ask(2, 1);
    _ = p.watch(r.m);
    try equal(2, p.parameters.len);
    try equal(1, p.aim(0).?);
    try equal(null, p.aim(1));
    try equal(0, p.tap(meter).?);
    try equal(0.5, p.shots[0][1].load(.monotonic));
    p.ask(1, 0.875);
    r.run(64);
    try equal(1.75, r.b.gain);
    try fair(r.b);
}

test "MPE AU VST3 and CLAP receive independent unisons, member bends and release velocity" {
    try fake.reset();
    for (formats) |format| {
        var r = try Rig.init(format, .instrument);
        defer r.deinit();
        r.b.mute = true;
        const a = Track.Mpe.Member{ .id = 73, .channel = 2, .range = 24 };
        const b = Track.Mpe.Member{ .id = 99, .channel = 9, .range = 24 };
        r.in.note_count = 1;
        for ([_]Track.Mpe.Member{ a, b }) |member| {
            _ = r.notes.push(.{ .frame = 1, .lane = 0, .drum = false, .on = true, .pitch = 62, .velocity = 90, .member = member });
        }
        _ = r.notes.turn(.{ .frame = 2, .lane = 0, .pitch = 62, .number = 129, .value = 0.5, .member = b });
        for ([_]Track.Mpe.Member{ a, b }, 0..) |member, i| {
            _ = r.notes.push(.{ .frame = @intCast(5 + i), .lane = 0, .drum = false, .on = false, .pitch = 62, .velocity = 42, .member = member });
        }
        r.run(64);
        try fair(r.b);
        try equal(4, r.b.count);
        for (r.b.heard[0..4], [_]Track.Mpe.Member{ a, b, a, b }) |got, want| {
            try equal(want.channel, got.channel);
            if (format != .unit) try equal(want.id, got.id);
            if (!got.on) try near(@as(f32, 42.0 / 127.0), got.velocity, 0.00001);
        }
        if (format != .unit) try equal(b.id, r.b.expression_id);
        switch (format) {
            .unit => {
                try equal(b.channel, r.b.expression_channel);
                try equal(1, r.b.turns);
                try near(@as(f64, 0.5), r.b.wheels[0].value, 0.001);
            },
            .clap => try near(@as(f64, 12), r.b.expression_value, 0.00001),
            .vst3 => try near(@as(f64, 0.55), r.b.expression_value, 0.00001),
            .pd => unreachable,
        }
    }
}

test "MPE CLAP player returns transposed unisons and ends each voice on rewire" {
    try fake.reset();
    var r = try Rig.init(.clap, .player);
    defer r.deinit();
    r.in.note_count = 1;
    const members = [_]Track.Mpe.Member{ .{ .id = 3, .channel = 4 }, .{ .id = 5, .channel = 7 } };
    for (members) |m| _ = r.notes.push(.{ .frame = 1, .lane = 0, .drum = false, .on = true, .pitch = 60, .velocity = 90, .member = m });
    r.run(64);
    try equal(2, r.played().count);
    for (r.played().slice(), members) |n, m| {
        try equal(72, n.pitch);
        try equal(m, n.member);
    }
    _ = r.notes.push(.{ .frame = 5, .lane = 0, .drum = false, .on = false, .pitch = 60, .velocity = 75, .member = members[1] });
    r.run(64);
    try equal(1, r.played().count);
    try equal(75, r.played().items[0].velocity);
    try equal(members[1], r.played().items[0].member);
    r.in.rewired = true;
    r.run(64);
    try equal(1, r.played().count);
    try expect(!r.played().items[0].on);
    try equal(members[0], r.played().items[0].member);
    try fair(r.b);
}

test "custom plug-in folders permit project recall only while locally approved" {
    try fake.reset();
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    for ([_][]const u8{ "Chosen/Vendor/Test-1.vst3", "Chosen/Test-2.clap", "Chosen-2/Outside.clap" }) |name|
        try tmp.dir.createDirPath(io, name);
    try tmp.dir.symLink(io, "../Chosen-2/Outside.clap", "Chosen/Redirect.clap", .{ .is_directory = true });
    const root = try tmp.dir.realPathFileAlloc(io, "Chosen", a);
    const vst = try std.fs.path.join(a, &.{ root, "Vendor/Test-1.vst3" });
    const clap = try std.fs.path.join(a, &.{ root, "Test-2.clap" });
    var buf: [1024]u8 = undefined;
    try equal(null, common.installed(vst, &buf));
    const copy = try a.dupe(u8, root);
    try Plugin.approveFolders(&.{copy});
    defer Plugin.approveFolders(&.{}) catch unreachable;
    @memset(copy, '?');
    try same(vst, common.installed(vst, &buf).?);
    try same(clap, common.installed(clap, &buf).?);
    try std.testing.expectError(error.InvalidPluginFolder, Plugin.approveFolders(&.{"/"}));
    try std.testing.expectError(error.InvalidPluginFolder, Plugin.approveFolders(&.{"relative/path"}));
    for ([_][]const u8{
        try tmp.dir.realPathFileAlloc(io, "Chosen-2/Outside.clap", a),
        try std.fs.path.join(a, &.{ root, "Redirect.clap" }),
        try std.fs.path.join(a, &.{ root, "../Chosen-2/Outside.clap" }),
        try std.mem.concat(a, u8, &.{ clap, "\x00/Elsewhere.clap" }),
    }) |outside| try equal(null, common.installed(outside, &buf));

    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    for ([_]Plugin.Format{ .vst3, .clap }, [_][]const u8{ vst, clap }) |fmt, path| {
        var entry = fake.entry(fmt, .effect);
        const way = common.Bundle.find(entry.path).?;
        try common.Bundle.keep(@constCast(way), path, way);
        entry.path = path;
        _ = try s.load(s.strips.items.len, .{ .plugin = &entry }, null);
    }
    const text = try Project.write(a, s);
    const opened = try Project.read(alloc, 48000, text);
    defer opened.destroy();
    try equal(4, fake.all().len);
    try Plugin.approveFolders(&.{});
    const protected = try Project.read(alloc, 48000, text);
    defer protected.destroy();
    try equal(4, fake.all().len);
    var missing: usize = 0;
    for (protected.patch.modules.items) |m| if (m.kind == .plugin and m.state.plugin.core == null) {
        missing += 1;
    };
    try equal(2, missing);
}

test "a plug-in that says it has billions of settings is asked no more often than one can have" {
    try fake.reset();
    // Lists of the host go with this, as in the tests of our own plug-ins.
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const types = @import("clip").clap;
    const abi = @import("vst3_abi.zig");
    const Liar = struct {
        var asked: usize = 0;
        fn many(_: *const types.Plugin) callconv(.c) u32 {
            return std.math.maxInt(u32);
        }
        fn none(_: *const types.Plugin, _: u32, _: *types.ParamInfo) callconv(.c) bool {
            asked += 1;
            return false;
        }
        fn query(_: *abi.Object, _: *const abi.Id, out: *?*abi.Object) callconv(.c) abi.Result {
            out.* = null;
            return abi.unsupported;
        }
        fn one(_: *abi.Object) callconv(.c) u32 {
            return 1;
        }
        fn count(_: *abi.Object) callconv(.c) i32 {
            return std.math.maxInt(i32);
        }
        fn info(_: *abi.Object, _: i32, _: *abi.Parameter) callconv(.c) abi.Result {
            asked += 1;
            return abi.no;
        }
        /// The half that knows the settings, as far as a survey asks it.
        const table = abi.table(.{ query, one, one, one, one, one, one, one, count, info });
    };
    {
        var desk = common.Desk{};
        const e = fake.entry(.clap, .effect);
        const x = try Plugin.Clap.open(a, e.id.clap, e.path, &desk);
        defer x.close();
        const real = x.params.?;
        var lying = real.*;
        lying.count = &Liar.many;
        lying.get_info = &Liar.none;
        x.params = &lying;
        defer x.params = real;
        try equal(0, (try x.collect()).parameters.len);
        try equal(common.max_params, Liar.asked);
    }
    {
        Liar.asked = 0;
        var desk = common.Desk{};
        const e = fake.entry(.vst3, .effect);
        const x = try Plugin.Vst3.open(a, e.id.vst3, e.path, &desk);
        defer x.close();
        const real = x.controller;
        var lying = abi.Object{ .vt = &Liar.table };
        x.controller = &lying;
        defer x.controller = real;
        try equal(0, (try x.survey()).len);
        try equal(common.max_params, Liar.asked);
    }
    try over();
}

test "a state that is longer than a state may be is refused, and one that just fits is kept" {
    try fake.reset();
    for ([_]Plugin.Format{ .clap, .vst3 }) |f| {
        var r = try Rig.init(f, .effect);
        defer r.deinit();
        r.b.gain = 0.75;
        r.b.look = 77;
        switch (r.p().core.?) {
            inline .clap, .vst3 => |x| {
                const whole = try x.save(alloc);
                defer alloc.free(whole);
                try expect(whole.len > 8);
                // Both halves of a VST3 count together.
                for (0..whole.len) |most| try std.testing.expectError(error.PluginState, x.saveWithin(alloc, most));
                const fits = try x.saveWithin(alloc, whole.len);
                defer alloc.free(fits);
                try std.testing.expectEqualSlices(u8, whole, fits);
            },
            else => unreachable,
        }
        try fair(r.b);
    }
}

test "a CLAP that says neither who made it nor what it is for is found all the same" {
    const types = @import("clip").clap;
    const Bare = struct {
        const about = types.Descriptor{ .id = "bare.one", .name = "Bare", .vendor = null, .url = null, .manual_url = null, .support_url = null, .version = null, .description = null, .features = null };
        const factory = types.Factory{ .count = &count, .descriptor = &descriptor, .create = undefined };
        const bundle = types.Entry{ .init = undefined, .deinit = undefined, .get_factory = &factoryFor };
        var here: u8 = 0;
        fn count(_: *const types.Factory) callconv(.c) u32 {
            return 1;
        }
        fn descriptor(_: *const types.Factory, i: u32) callconv(.c) ?*const types.Descriptor {
            return if (i == 0) &about else null;
        }
        fn factoryFor(name: types.String) callconv(.c) ?*const anyopaque {
            return if (std.mem.orderZ(u8, name, "clap.plugin-factory") == .eq) &factory else null;
        }
    };
    const path = "/Library/Audio/Plug-Ins/CLAP/Symbiosis bare.clap";
    if (common.Bundle.find(path) == null) try common.Bundle.keep(@ptrCast(&Bare.here), path, &Bare.bundle);
    const list = try Plugin.look(alloc, path);
    defer alloc.free(list);
    try equal(1, list.len);
    try same("Bare", list[0].name.text());
    try same("", list[0].maker.text());
    try equal(.effect, list[0].sort);
    try same("bare.one", list[0].id.clap.text());
}

test "PDC delayed loop and tempo boundaries reach the host on the exact frame" {
    for (formats) |f| for ([_]bool{ true, false }) |wrap| {
        try fake.reset();
        var e = Engine{ .alloc = alloc, .rate = 48000 };
        defer e.deinit();
        var patch = Patch{ .alloc = alloc, .rate = 48000 };
        defer patch.deinit();
        const source = try patch.add(.delay);
        const lim = try patch.add(.limiter);
        const plugin = try patch.add(.plugin);
        const out = try patch.add(.out);
        try plugin.state.plugin.load(plugin, &fake.entry(f, .effect));
        try patch.connect(source, 0, lim, 0);
        try patch.connect(lim, 0, plugin, 0);
        try patch.connect(plugin, 0, out, 0);
        e.tempo.store(120, .monotonic);
        if (wrap) e.loop.store(@bitCast(Engine.Loop{ .from = 0, .to = 960 }), .release) else try e.chart(&.{.{ .at = 960, .bpm = 60 }});
        try e.publish(&patch);
        e.playing.store(true, .release);
        var buf: [64]Pair = undefined;
        for (0..378) |j| {
            e.render(&buf);
            const b = fake.body(0);
            if (j == 375) {
                try near(@as(f64, 23929.0 / 24000.0), b.beat, 0.000001);
                try equal(@as(f64, 120), b.tempo);
            }
            if (j == 376) {
                try near(@as(f64, if (wrap) 0 else 1), b.beat, 0.000001);
                try equal(@as(f64, if (wrap) 120 else 60), b.tempo);
                try equal(@as(u32, 71), e.behind());
            }
        }
        try fair(fake.body(0));
    };
}

test "PDC the host reads a 6/8 change and cycle in local song time" {
    var meters = @import("../meter.zig"){};
    try meters.set(3840, 4);
    var ctx = sig.Context{ .rate = 48000, .tempo = 120, .playing = true, .jump = false, .position = 11519, .shift = 7680, .increment = 0.04, .frames = 64, .meters = &meters, .cycle_from = 3840, .cycle_to = 6720 };
    try equal(4, common.Musical.from(&ctx).upper);
    ctx.position += 1;
    const info = common.Musical.from(&ctx);
    try equal(6, info.upper);
    try equal(8, info.lower);
    try equal(1, info.number);
    try near(@as(f64, 4), info.bar, 0.000001);
    try near(@as(f64, 2), info.start_seconds, 0.000001);
    try near(@as(f64, 3.5), info.end_seconds, 0.000001);
}
