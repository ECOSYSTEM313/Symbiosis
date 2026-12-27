//! Zones, by themselves and with something behind them.
const std = @import("std");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const Patch = @import("patch.zig");
const Engine = @import("engine.zig");
const Zones = @import("zones.zig");
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const near = std.testing.expectApproxEqAbs;
const at = Zones.at;

const Rig = struct {
    m: *Module,
    in: *Module.Inputs,
    list: *sig.Notes,
    fn init() !Rig {
        const m = try Module.create(alloc, .zones, 1, 48000);
        m.refs = 1;
        const in = try alloc.create(Module.Inputs);
        const list = try alloc.create(sig.Notes);
        list.* = .{};
        in.note_count = 1;
        in.notes[0] = list;
        in.rewired = false;
        m.state.zones.fed = 0xf;
        return .{ .m = m, .in = in, .list = list };
    }
    fn deinit(r: *const Rig) void {
        r.m.release();
        alloc.destroy(r.in);
        alloc.destroy(r.list);
    }
    fn add(r: *const Rig, frame: u16, pitch: u7, velocity: u7) void {
        _ = r.list.push(.{ .frame = frame, .on = velocity > 0, .lane = 1, .pitch = pitch, .velocity = velocity, .drum = false, .offset = 7 });
    }
    fn go(r: *const Rig) void {
        r.m.state.zones.process(r.m, r.in, sig.block);
        r.list.clear();
    }
    fn heard(r: *const Rig, zone: usize) []const @import("midi").Note {
        return r.m.out[zone].notes.slice();
    }
};

test "each zone plays its own keys and strengths, and moves them" {
    const r = try Rig.init();
    defer r.deinit();
    const m = r.m;
    m.set(at(0, .high), 59);
    // It does not matter which end is the higher one.
    m.set(at(1, .low), 127);
    m.set(at(1, .high), 60);
    m.set(at(1, .shift), 12);
    m.set(at(2, .from), 100);
    m.set(at(3, .on), 0);
    r.add(3, 59, 80);
    r.add(5, 60, 110);
    r.go();
    try expect(r.heard(0).len == 1 and r.heard(0)[0].pitch == 59 and r.heard(0)[0].frame == 3);
    // All that belongs to a note goes along.
    try expect(r.heard(1).len == 1 and r.heard(1)[0].pitch == 72 and r.heard(1)[0].velocity == 110 and r.heard(1)[0].offset == 7);
    try expect(r.heard(2).len == 1 and r.heard(2)[0].pitch == 60);
    try equal(0, r.heard(3).len);
    // Whatever happens to the knobs, a note ends where it began.
    m.set(at(1, .shift), -5);
    m.set(at(1, .on), 0);
    m.set(at(2, .from), 127);
    r.add(0, 60, 0);
    r.go();
    try expect(r.heard(1).len == 1 and !r.heard(1)[0].on and r.heard(1)[0].pitch == 72);
    try expect(r.heard(2).len == 1 and !r.heard(2)[0].on);
    try equal(0, r.heard(0).len);
}
test "zones take turns, but only those that something hears" {
    const r = try Rig.init();
    defer r.deinit();
    r.m.state.zones.fed = 0b1011;
    r.m.set(Zones.mode, @backingInt(Zones.Mode.turns));
    var want = [_]usize{ 0, 1, 3, 0, 1 };
    for (&want) |z| {
        r.add(0, 60, 90);
        r.add(9, 60, 0);
        r.go();
        for (0..Zones.count) |k| try equal(@as(usize, if (k == z) 2 else 0), r.heard(k).len);
    }
    r.m.set(Zones.mode, @backingInt(Zones.Mode.first));
    r.m.set(at(0, .low), 61);
    r.add(0, 60, 90);
    r.go();
    try expect(r.heard(0).len == 0 and r.heard(1).len == 1 and r.heard(3).len == 0);
    r.m.set(Zones.mode, @backingInt(Zones.Mode.random));
    r.m.set(at(0, .low), 0);
    var many: [Zones.count]usize = @splat(0);
    for (0..300) |i| {
        r.add(0, @intCast(20 + i % 30), 90);
        r.add(9, @intCast(20 + i % 30), 0);
        r.go();
        for (&many, 0..) |*n, k| n.* += r.heard(k).len / 2;
    }
    try expect(many[0] > 60 and many[1] > 60 and many[2] == 0 and many[3] > 60);
    try equal(300, many[0] + many[1] + many[3]);
}
test "wheels reach every zone, and the pressure of a key follows its note" {
    const r = try Rig.init();
    defer r.deinit();
    r.m.set(at(0, .high), 40);
    r.m.set(at(1, .shift), 7);
    r.add(0, 60, 90);
    _ = r.list.turn(.{ .frame = 1, .lane = 1, .number = 1, .value = 0.5 });
    _ = r.list.turn(.{ .frame = 2, .lane = 1, .number = 128, .value = 0.7, .pitch = 60 });
    r.go();
    try equal(1, r.m.out[0].notes.moves().len);
    try equal(2, r.m.out[1].notes.moves().len);
    try equal(@as(?u7, 67), r.m.out[1].notes.moves()[1].pitch);
    try equal(@as(?u7, 60), r.m.out[2].notes.moves()[1].pitch);
}
test "no note hangs in any zone, whatever is turned while keys are down" {
    const r = try Rig.init();
    defer r.deinit();
    const second = try alloc.create(sig.Notes);
    defer alloc.destroy(second);
    second.* = .{};
    r.in.notes[1] = second;
    r.in.note_count = 2;
    var seed = std.Random.DefaultPrng.init(7);
    const random = seed.random();
    var down: [2][128]bool = @splat(@splat(false));
    var sounds: [Zones.count][128]bool = @splat(@splat(false));
    for (0..6000) |round| {
        const last = round >= 5990;
        for ([_]*sig.Notes{ r.list, second }, &down) |list, *mine| {
            list.clear();
            var frame: u16 = 0;
            // Now and then far more than there is room for.
            const many: usize = if (last) 128 else if (random.uintLessThan(u32, 40) == 0) 120 else random.uintLessThan(usize, 5);
            for (0..many) |i| {
                const p: u7 = if (last) @intCast(i) else random.int(u7);
                if (last and !mine[p]) continue;
                mine[p] = !mine[p];
                _ = list.push(.{ .frame = frame, .on = mine[p], .lane = 0, .pitch = p, .velocity = if (mine[p]) random.intRangeAtMost(u7, 1, 127) else 0, .drum = false });
                frame = @min(frame + random.uintLessThan(u16, 3), sig.block - 1);
                // No key ends on the frame on which it begins.
                if (!last) frame = @min(frame + 1, sig.block - 1);
                if (frame == sig.block - 1) break;
            }
        }
        if (!last) {
            const i = random.uintLessThan(usize, r.m.params.len);
            const p = &r.m.about.params[i];
            r.m.set(i, random.intRangeAtMost(i32, p.min, p.max));
            r.m.state.zones.fed = random.int(u4);
            r.in.rewired = random.uintLessThan(u32, 200) == 0;
            if (r.in.rewired) down = @splat(@splat(false));
        }
        if (r.in.rewired) {
            // Whoever is new has no keys that were down before.
            r.list.clear();
            second.clear();
        }
        r.m.state.zones.process(r.m, r.in, sig.block);
        for (&sounds, 0..) |*zone, z| {
            var before: u16 = 0;
            for (r.heard(z)) |n| {
                try expect(n.frame >= before);
                before = n.frame;
                try expect(zone[n.pitch] != n.on);
                zone[n.pitch] = n.on;
            }
        }
    }
    for (&sounds) |*zone| for (zone) |on| try expect(!on);
    for (r.m.state.zones.total) |n| try equal(0, n);
    for (&r.m.state.zones.lit) |*w| for (w) |*x| try equal(0, x.load(.monotonic));
}
test "a blend sets the level and the side of each layer" {
    var engine = Engine{ .alloc = alloc, .rate = 48000 };
    defer engine.deinit();
    var patch = Patch{ .alloc = alloc, .rate = 48000 };
    defer patch.deinit();
    const blend = try patch.add(.blend);
    const out = try patch.add(.out);
    try patch.connect(blend, 0, out, 0);
    const in = try alloc.create(Module.Inputs);
    defer alloc.destroy(in);
    for (0..4) |k| {
        in.count[k] = 1;
        in.values[k][0] = @splat(sig.both(1));
    }
    blend.set(0, 50);
    blend.set(1, 0);
    blend.set(4 + 2, -100);
    blend.set(3, 200);
    blend.set(4 + 3, 50);
    blend.state.blend.process(blend, in, 0, sig.block);
    const y = blend.out[0].audio.data[0][10];
    try near(0.5 + 1 + 1, y[0], 0.0001);
    try near(0.5 + 0 + 2, y[1], 0.0001);
}

test "MPE Zones transpose each member independently through a shared pitch and a rewire" {
    const r = try Rig.init();
    defer r.deinit();
    r.m.set(Zones.mode, @backingInt(Zones.Mode.turns));
    r.m.set(at(0, .shift), 12);
    r.m.set(at(1, .shift), -12);
    const a = @import("midi").Mpe.Member{ .channel = 1, .id = 101 };
    const b = @import("midi").Mpe.Member{ .channel = 2, .id = 102 };
    for ([_]@import("midi").Mpe.Member{ a, b }) |member| {
        _ = r.list.push(.{ .frame = 3, .on = true, .pitch = 60, .velocity = 70, .member = member, .drum = false, .lane = 0 });
        _ = r.list.turn(.{ .frame = 3, .pitch = 60, .member = member, .lane = 0, .number = 74, .value = 0.75 });
    }
    _ = r.list.push(.{ .frame = 6, .on = false, .pitch = 60, .velocity = 55, .member = a, .drum = false, .lane = 0 });
    r.go();
    try equal(2, r.heard(0).len);
    try equal(1, r.heard(1).len);
    try equal(72, r.heard(0)[0].pitch);
    try equal(55, r.heard(0)[1].velocity);
    try equal(48, r.heard(1)[0].pitch);
    try equal(a, r.m.out[0].notes.moves()[0].member);
    try equal(72, r.m.out[0].notes.moves()[0].pitch.?);
    try equal(b, r.m.out[1].notes.moves()[0].member);
    try equal(48, r.m.out[1].notes.moves()[0].pitch.?);
    r.in.rewired = true;
    r.go();
    try equal(0, r.heard(0).len);
    try equal(1, r.heard(1).len);
    try expect(!r.heard(1)[0].on);
    try equal(b, r.heard(1)[0].member);
}
