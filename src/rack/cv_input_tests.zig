//! All signals come from memory. No device or microphone is opened.
const std = @import("std");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const Session = @import("../app/session.zig");
const Project = @import("../app/project.zig");
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const near = std.testing.expectApproxEqAbs;

const Source = struct {
    data: [sig.inputs][sig.block]f32 = @splat(@splat(0)),
    fn context(x: *const Source) sig.Context {
        return .{
            .playing = false,
            .jump = false,
            .rate = 48000,
            .tempo = 120,
            .increment = 0.04,
            .position = 0,
            .frames = sig.block,
            .input = .{ .count = sig.inputs, .data = &x.data, .cv_enabled = true },
        };
    }
};

fn process(m: *Module, ctx: *const sig.Context) void {
    m.state.cv_in.process(m, ctx, 0, ctx.frames);
    m.finish(ctx.frames);
}

test "CV In converts a chosen live input to pitch, gate, normalized modulation, envelope and volts" {
    const m = try Module.create(alloc, .cv_in, 1, 48000);
    defer m.release();
    m.set(0, 64);
    m.set(1, 8002);
    m.set(2, -1);
    m.set(3, 48);
    var source = Source{};
    source.data[0] = @splat(-1);
    source.data[63] = @splat(0.5);
    const ctx = source.context();
    process(m, &ctx);
    try expect(m.state.cv_in.changed());
    try expect(!m.state.cv_in.changed());
    const reading = m.state.cv_in.reading();
    try equal(64, reading.input);
    try equal(4000, reading.mv);
    try expect(reading.gate and !reading.peak);
    try near(3, m.out[0].cv.data[0][0], 1e-6);
    try equal(1, m.out[1].cv.data[0][0]);
    try near(0.8, m.out[2].cv.data[0][0], 1e-6);
    const attack = m.out[3].cv.data[0][63];
    try near(0.8 * (1 - @exp(-64.0 / 240.0)), attack, 0.00001);
    try near(4, m.out[4].cv.data[0][0], 1e-6);
    m.set(2, 0);
    source.data[63] = @splat(0);
    process(m, &ctx);
    try near(attack * @exp(-64.0 / 4800.0), m.out[3].cv.data[0][63], 0.00001);
    m.set(0, 1);
    process(m, &ctx);
    try near(-8.002, m.out[4].cv.data[0][0], 0.00001);
    try equal(-8002, m.state.cv_in.reading().mv);
    try expect(m.state.cv_in.reading().peak);
    try equal(-1, m.out[2].cv.data[0][0]);
    try expect(m.out[3].cv.data[0][0] > 0 and m.out[3].cv.data[0][0] < 0.01);
}

test "CV In gate hysteresis rejects noisy edges and bad samples clear the control state" {
    const m = try Module.create(alloc, .cv_in, 1, 48000);
    defer m.release();
    m.set(3, 36);
    m.set(4, 20);
    var source = Source{};
    source.data[0][0..10].* = .{ 0.19, 0.2, 0.18, 0.12, 0.1, 0.19, 0.21, std.math.nan(f32), 0.15, std.math.inf(f32) };
    source.data[0][63] = std.math.floatMax(f32);
    const ctx = source.context();
    process(m, &ctx);
    try std.testing.expectEqualSlices(f32, &.{ 0, 1, 1, 1, 0, 0, 1, 0, 0, 0 }, m.out[1].cv.data[0][0..10]);
    for (m.out) |*out| {
        try equal(0, out.cv.data[0][7]);
        try equal(0, out.cv.data[0][9]);
        for (out.cv.data[0]) |sample| try expect(std.math.isFinite(sample));
    }
    try equal(10, m.out[4].cv.data[0][63]);
    source.data[0] = @splat(0.15);
    process(m, &ctx);
    try equal(1, m.out[1].cv.data[0][0]);
    source.data[1] = @splat(0.15);
    m.set(0, 2);
    process(m, &ctx);
    try equal(0, m.out[1].cv.data[0][0]);
}

test "CV In drops all jacks on unplug, disabled permission, host input or missing channels" {
    const m = try Module.create(alloc, .cv_in, 1, 48000);
    defer m.release();
    m.set(0, 2);
    var source = Source{};
    var return_data: [sig.Sides.room]f32 = undefined;
    const sides = try alloc.create(sig.Sides);
    defer alloc.destroy(sides);
    sides.* = .{ .calibration = .{ .channel = 1, .data = &return_data } };
    const ctx = source.context();
    for (0..5) |k| {
        source.data[1] = @splat(0.5);
        process(m, &ctx);
        try equal(1, m.out[1].cv.data[0][0]);
        var lost = ctx;
        switch (k) {
            0 => lost.input = null,
            1 => lost.input.?.cv_enabled = false,
            2 => lost.input.?.bare = true,
            3 => lost.sides = sides,
            else => lost.input.?.count = 1,
        }
        process(m, &lost);
        try equal(0, m.state.cv_in.reading().input);
        for (m.out) |*out| {
            try equal(0, out.count());
            for (out.cv.data[0]) |sample| try equal(0, sample);
        }
        // A replacement signal between the two thresholds starts low.
        source.data[1] = @splat(0.10);
        process(m, &ctx);
        try equal(1, m.out[1].count());
        try equal(0, m.out[1].cv.data[0][0]);
        try expect(m.out[3].cv.data[0][0] < 0.002);
    }
}

test "CV In retains calibration and cables through project saves, and offline copies ignore even an enabled input" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const input = try s.load(0, .{ .kind = .cv_in }, null);
    input.set(0, 5);
    input.set(1, 7999);
    input.set(2, 12);
    input.set(3, 48);
    const output = try s.load(0, .{ .kind = .cv_out }, null);
    output.set(3, 48);
    try s.connect(.{ .from = input.id, .output = 0, .to = output.id, .input = 0 });
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const restored = try Project.read(alloc, 48000, text);
    defer restored.destroy();
    const offline = try Project.fork(alloc, restored, 48000);
    defer offline.destroy();
    const sides = try alloc.create(sig.Sides);
    defer alloc.destroy(sides);
    const cv = try alloc.create(sig.Voltage);
    defer alloc.destroy(cv);
    sides.* = .{ .cv = cv };
    var source = Source{};
    source.data[4] = @splat(0.25);
    var ctx = source.context();
    ctx.playing = true;
    ctx.sides = sides;
    for ([_]*Session{ restored, offline }) |song| {
        const m = song.patch.find(input.id).?;
        for (0..m.params.len) |index| try equal(input.get(index), m.get(index));
        const plan = try song.patch.compile();
        defer plan.destroy();
        var out: [sig.block]sig.Pair = @splat(sig.both(0));
        sides.begin(ctx.frames);
        plan.run(&ctx, &out);
        if (song == restored) {
            try equal(1, cv.active[0]);
            try equal(1, cv.pitch[0]);
            try near(2.01175, cv.volts[0][0], 1e-6);
        } else {
            try equal(0, cv.active[0]);
            try equal(0, cv.pitch[0]);
            try equal(0, m.out[0].count());
        }
    }
}
