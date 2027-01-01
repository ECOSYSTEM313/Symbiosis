const std = @import("std");
const testing = std.testing;
const protein = @import("protein");
const osc = @import("osc.zig");
const Voice = osc.Voice;
const c4 = 60 << 8;
const a4 = 69 << 8;

fn asFloat(y: i32) f32 {
    return @as(f32, @floatFromInt(y)) * 0x1p-31;
}

test "the base waveform tracks Tide Pool from the live Protein library" {
    const source = for (protein.library.all) |item| {
        if (std.mem.startsWith(u8, item.text, "protein osc Tide Pool\n")) break item.text;
    } else return error.MissingTidePool;
    var fault = protein.Program.Fault{};
    const program = try protein.Program.compile(testing.allocator, source, &fault);
    const run = try protein.Run.create(testing.allocator, program, 48000, 1);
    defer run.destroy();
    try testing.expectEqual(3, run.program.knob_count);

    var v = Voice{};
    v.set(0, 23);
    v.set(6, 409);
    v.set(7, 512);
    var knobs: [protein.Program.most_knobs]f32 = @splat(0);
    knobs[0] = 409.0 / 1023.0;
    knobs[1] = 0.05 + 0.9 * 512.0 / 1023.0;
    knobs[2] = 6.9;
    var delta: f64 = 0;
    var samples: [64]i32 = undefined;
    for (0..32) |_| {
        run.turn(&knobs, samples.len);
        for (run.program.sort.inputs(), 0..) |_, i| @memset(run.input(i), protein.Run.both(0));
        try testing.expect(run.go(0, &.{}, 0, samples.len));
        v.render(c4, 0, &samples);
        for (run.output(), samples) |x, y| {
            const difference: f64 = asFloat(y) - x[0];
            delta += difference * difference;
        }
    }
    // The desktop VM and the xd convert pitch via different approximations.
    try testing.expect(@sqrt(delta / 2048) < 0.002);
}

test "A4, fractional pitch and the upper phase limit" {
    try testing.expectApproxEqAbs(440, osc.pitchStep(a4) * 48000, 0.001);
    try testing.expectApproxEqAbs(osc.pitchStep(70 << 8), osc.pitchStep(a4 + 255), 0.000001);
    try testing.expect(osc.pitchStep(0) > 0);
    try testing.expect(osc.pitchStep(65535) <= 0.49);
}

test "all eight controls change the sound, trigger preserves settings" {
    var ref = Voice{};
    var plain: [1024]i32 = undefined;
    ref.render(a4, 0, &plain);
    for (0..8) |index| {
        var v = Voice{};
        v.set(@intCast(index), if (index >= 6) 828 else 87);
        var changed: [1024]i32 = undefined;
        var repeat: [1024]i32 = undefined;
        v.render(a4, 0, &changed);
        v.trigger();
        v.render(a4, 0, &repeat);
        try testing.expectEqualSlices(i32, &changed, &repeat);
        try testing.expect(!std.mem.eql(i32, &plain, &changed));
    }
}

test "the signal is continuous across arbitrary callback sizes and bounded at extremes" {
    var a = Voice{};
    var b = Voice{};
    var whole: [2080]i32 = undefined;
    var pieces: [2080]i32 = undefined;
    a.render(c4, 0, &whole);
    var i: usize = 0;
    for (0..65) |n| {
        b.render(c4, 0, pieces[i..][0..n]);
        i += n;
    }
    try testing.expectEqualSlices(i32, &whole, &pieces);
    for (0..8) |slot| b.set(@intCast(slot), 65535);
    b.set(65535, 65535);
    for ([_]u16{ 0, c4, a4, 32767, 65535 }) |pitch| {
        for ([_]i32{ -2147483648, 0, 2147483647 }) |lfo| {
            b.render(pitch, lfo, &pieces);
            for (pieces) |s| try testing.expect(@abs(asFloat(s)) <= 0.99);
        }
    }
}

test "identical pitches under ring modulation do not sustain a DC bias" {
    var v = Voice{};
    v.set(0, 0);
    v.set(3, 100);
    var y: [64]i32 = undefined;
    var sum: f64 = 0;
    for (0..1000) |i| {
        v.render(a4, 0, &y);
        if (i > 500) for (y) |s| {
            sum += asFloat(s);
        };
    }
    try testing.expect(@abs(sum) / (499 * 64) < 0.005);
}
