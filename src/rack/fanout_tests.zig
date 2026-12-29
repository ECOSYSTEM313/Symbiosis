//! Compiler storage and ordering for signals with multiple destinations.
const std = @import("std");
const Patch = @import("patch.zig");
const Module = @import("module.zig");
const sig = @import("signal.zig");
const expect = std.testing.expect;
const equal = std.testing.expectEqual;

fn wide(width: usize) !usize {
    var p = Patch{ .alloc = std.testing.allocator, .rate = 48000 };
    defer p.deinit();
    const source = try p.add(.lfo);
    for (0..width) |_| try p.connect(source, 0, try p.add(.amp), 1);
    const plan = try p.compile();
    defer plan.destroy();
    const producer = &plan.groups[0].nodes[0];
    try equal(source, producer.module);
    try equal(width, producer.ways.len);
    // The walk finishes these leaves in cable order. The plan and the list
    // of listeners run in the opposite order, even for a very wide source.
    for (producer.ways, 0..) |way, i| {
        try equal(p.modules.items[width - i], way.to.module);
        try equal(&plan.groups[i + 1].nodes[0], way.to);
        try equal(1, way.input);
        try equal(0, way.to.ways.len);
    }
    return plan.arena.queryCapacity();
}

test "fanout plan storage grows with the number of listeners" {
    const small = try wide(128);
    const large = try wide(512);
    errdefer std.debug.print("128 outputs {d} bytes, 512 outputs {d} bytes\n", .{ small, large });
    // Four times as many leaves. Allow for arena growth and rounding, but
    // catch the old list of 1 + 2 + ... + 512 permanent entries.
    try expect(large < 7 * small);
}

test "fanout scheduling keeps tracks first, newly ready light groups in walk order and feedback intact" {
    var p = Patch{ .alloc = std.testing.allocator, .rate = 48000 };
    defer p.deinit();
    const track = try p.add(.track);
    const first = try p.add(.lfo);
    const other = try p.add(.amp);
    const heavy = try p.add(.analog);
    const second = try p.add(.lfo);
    const amp = try p.add(.amp);
    const mix = try p.add(.mix);
    const out = try p.add(.out);
    const last = try p.add(.track);
    second.set(0, 4); // Square, starts at +1.
    amp.set(0, 75);
    mix.set(0, 100);
    mix.set(1, 50);
    out.set(0, 100);
    try p.connect(first, 0, other, 1);
    const knob = amp.cvInput(0).?;
    try p.connectCable(.{ .from = second.id, .output = 0, .to = amp.id, .input = knob, .depth = -50 });
    try p.connect(second, 0, amp, 1);
    try p.connect(second, 0, amp, 0);
    try p.connect(amp, 0, mix, 0);
    try p.connect(mix, 0, mix, 1);
    try p.connect(mix, 0, out, 0);
    try p.connectCable(.{ .from = other.id, .output = 0, .to = second.id, .input = 0, .muted = true });
    const plan = try p.compile();
    defer plan.destroy();
    // A FIFO would pick "first" before the newly ready "amp".
    const order = [_]*Module{ last, track, second, amp, mix, out, first, other, heavy };
    try equal(order.len, plan.groups.len);
    for (order, plan.groups, 1..) |m, g, i| {
        try equal(m, g.nodes[0].module);
        try equal(i, g.nodes[0].order);
        try equal(m == mix, g.loop);
    }
    const ways = plan.groups[2].nodes[0].ways;
    try equal(3, ways.len);
    for (ways, [_]u8{ 1, 0, knob }) |way, input| {
        try equal(amp, way.to.module);
        try equal(input, way.input);
    }
    try equal(0, plan.groups[7].nodes[0].ways.len);
    var audio: [3]sig.Pair = @splat(sig.both(0));
    plan.run(&.{ .rate = 48000, .tempo = 120, .position = 0, .increment = 0, .jump = false, .playing = false, .frames = audio.len }, &audio);
    for (audio, [_]f32{ 0.25, 0.375, 0.4375 }) |frame, target| try equal(sig.both(target), frame);
}

test "fanout preserves cable summation order and every destination in shuffled acyclic patches" {
    var prng = std.Random.DefaultPrng.init(0x51a1);
    const random = prng.random();
    var p = Patch{ .alloc = std.testing.allocator, .rate = 48000 };
    defer p.deinit();
    var mixers: [12]*Module = undefined;
    for (&mixers) |*m| {
        p.last_id += random.intRangeAtMost(u32, 1, 4096);
        m.* = try p.add(.mix);
    }
    // Cable insertion order, topological order and module IDs are unrelated.
    for (0..16) |_| {
        random.shuffleWithIndex(*Module, &mixers, u32);
        var cables: [mixers.len * (mixers.len - 1) / 2]Patch.Cable = undefined;
        var count: usize = 0;
        for (mixers, 0..) |to, i| for (mixers[0..i]) |from| {
            cables[count] = .{ .from = from.id, .to = to.id, .output = 0, .input = random.int(u1), .muted = random.boolean() };
            count += 1;
        };
        random.shuffleWithIndex(Patch.Cable, &cables, u32);
        p.cables.clearRetainingCapacity();
        for (cables) |c| try p.connectCable(c);
        const plan = try p.compile();
        defer plan.destroy();
        try equal(mixers.len, plan.groups.len);
        var seen = std.StaticBitSet(mixers.len).empty;
        for (plan.groups, 1..) |g, order| {
            try expect(!g.loop);
            try equal(1, g.nodes.len);
            const n = &g.nodes[0];
            const index = p.indexOf(n.module.id).?;
            try expect(!seen.isSet(index));
            seen.set(index);
            try equal(order, n.order);
            // Check against the original cables, independent of the compiler's
            // index. Native inputs must still add in insertion order.
            var incoming: usize = 0;
            var outgoing: usize = 0;
            for (cables) |c| {
                if (c.muted) continue;
                if (c.to == n.module.id) {
                    try expect(incoming < n.edges.len);
                    const e = n.edges[incoming];
                    try equal(c.from, e.from.id);
                    try equal(c.input, e.input);
                    try expect(e.order > 0 and e.order < order);
                    try equal(e.from, plan.groups[e.order - 1].nodes[0].module);
                    incoming += 1;
                }
                if (c.from == n.module.id) {
                    var matches: usize = 0;
                    for (n.ways) |way| {
                        if (way.to.module.id == c.to and way.input == c.input) matches += 1;
                    }
                    try equal(1, matches);
                    outgoing += 1;
                }
            }
            try equal(incoming, n.edges.len);
            try equal(outgoing, n.ways.len);
        }
    }
}
