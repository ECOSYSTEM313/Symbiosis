//! Observe the complete module through audio and CV, including transitions
//! inside a rack block. The stereo ramps identify both slice and sample index.
const std = @import("std");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const Slice = @import("slicex4.zig");
const P = Slice.P;
const Pair = sig.Pair;
const both = sig.both;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const rate = 16000;
const step = rate / 8; // 1/16 at 120 BPM
const cycle = step * 16;
const probe = 191; // past attack and de-click, odd for half-speed interpolation
const flat = Pair{ 0.39, -0.133 };

fn sample(slice: usize, pos: f32) Pair {
    return .{ (@as(f32, @floatFromInt(slice)) + 1) * 0.032, -0.7 + pos * 0.00025 };
}

fn near(a: Pair, b: Pair) !void {
    try std.testing.expectApproxEqAbs(a[0], b[0], 0.00001);
    try std.testing.expectApproxEqAbs(a[1], b[1], 0.00001);
}

const Frame = struct { audio: Pair, hit: f32, step_cv: f32, slice_cv: f32 };
const Rig = struct {
    m: *Module,
    in: *Module.Inputs,
    out: []Frame,
    cursor: usize = 0,
    playing: bool = true,
    jump: bool = true,
    block: usize = sig.block,

    fn init() !Rig {
        const m = try Module.create(alloc, .slice_x4, 1, rate);
        errdefer m.release();
        const in = try alloc.create(Module.Inputs);
        errdefer alloc.destroy(in);
        in.* = .{ .count = @splat(0), .voices = 1, .note_count = 0, .rewired = false, .values = undefined, .notes = undefined };
        // Isolate the slice head. Tests opt into each other lane separately.
        for (1..4) |row| m.set(P.dest(row) + 2, 1);
        return .{ .m = m, .in = in, .out = try alloc.alloc(Frame, cycle) };
    }
    fn deinit(r: *Rig) void {
        r.m.release();
        alloc.destroy(r.in);
        alloc.free(r.out);
    }
    fn load(r: *Rig, source_rate: u32, constant: bool) !void {
        const span = source_rate / 8;
        const pcm = try alloc.alloc(Pair, 16 * span);
        for (pcm, 0..) |*v, i| v.* = if (constant) flat else sample(i / span, @floatFromInt(i % span));
        const src = try Slice.Source.take(alloc, "Ramps", source_rate, pcm);
        r.m.state.slice_x4.source.store(src, .release);
        r.set(.source, 1);
    }
    fn set(r: *Rig, id: P.Id, value: i32) void {
        r.m.set(P.ix(id), value);
    }
    fn seek(r: *Rig, frame: usize) void {
        r.cursor = frame;
        r.jump = true;
    }
    fn feed(r: *Rig, audio: Pair, hold: bool) void {
        r.in.count[0] = 1;
        r.in.count[1] = 1;
        @memset(&r.in.values[0][0], audio);
        @memset(&r.in.values[1][0], both(if (hold) 1 else 0));
    }
    fn run(r: *Rig, n: usize) []const Frame {
        const ticks = 1920.0 / @as(f64, rate);
        var k: usize = 0;
        while (k < n) {
            const count = @min(r.block, n - k);
            r.m.process(r.in, &.{
                .rate = rate,
                .tempo = 120,
                .playing = r.playing,
                .position = @as(f64, @floatFromInt(r.cursor)) * ticks,
                .jump = r.jump,
                .increment = if (r.playing) ticks else 0,
                .frames = count,
            }, 0, count);
            for (r.out[k..][0..count], 0..) |*y, i| y.* = .{
                .audio = r.m.out[0].audio.data[0][i],
                .hit = r.m.out[1].cv.data[0][i],
                .step_cv = r.m.out[2].cv.data[0][i],
                .slice_cv = r.m.out[3].cv.data[0][i],
            };
            if (r.playing) r.cursor += count;
            r.jump = false;
            k += count;
        }
        return r.out[0..n];
    }
};

test "Slice X4 step locks reverse within a slice, interpolate below unity and end at the next step" {
    var r = try Rig.init();
    defer r.deinit();
    try r.load(rate, false);
    r.m.set(P.lock(0, 0, 0), 5);
    r.m.set(P.lock(0, 0, 1), -12);
    r.m.set(P.lock(0, 0, 2), 70);
    r.m.set(P.lock(0, 0, 4), 1);
    r.m.set(P.lock(0, 0, 5), 20);
    r.m.set(P.lock(0, 1, 1), 12);
    r.m.set(P.cell(0, 3), 0);
    const y = r.run(step * 4);
    try near(sample(4, step - 1 - probe * 0.5) * both(0.7), y[probe].audio);
    try equal(@as(f32, 0.25), y[probe].slice_cv);
    try near(both(0), y[step / 2].audio); // gate closed
    try near(sample(1, 2 * probe), y[step + probe].audio);
    try near(both(0), y[step + step / 2 + probe].audio); // twice as fast
    try near(sample(2, probe), y[2 * step + probe].audio);
    try equal(@as(f32, 0.125), y[2 * step].step_cv);
    try near(both(0), y[3 * step + probe].audio);
    try equal(@as(f32, 0), y[3 * step].hit);
}

test "Slice X4 swung rolls split each step exactly, with independent lengths and mute" {
    var r = try Rig.init();
    defer r.deinit();
    try r.load(rate, false);
    r.set(.swing, 75);
    r.set(.length_a, 2);
    r.set(.length_b, 3);
    r.set(.length_c, 4);
    r.set(.length_d, 5);
    r.m.set(P.lock(0, 0, 3), 2); // three hits over 3000 samples
    r.m.set(P.lock(0, 1, 3), 3); // four over 1000
    const hits = [_]usize{ 0, 1000, 2000, 3000, 3250, 3500, 3750, 4000, 5000, 6000, 7000 };
    const y = r.run(7200);
    var found: usize = 0;
    for (y, 0..) |v, i| if (v.hit == 1 and (i == 0 or y[i - 1].hit == 0)) {
        try expect(found < hits.len);
        try equal(hits[found], i);
        found += 1;
    };
    try equal(hits.len, found);
    try near(sample(0, probe), y[4000 + probe].audio);
    for (&r.m.state.slice_x4.display.rows, [_]u8{ 1, 0, 3, 3 }) |*row, expected| try equal(expected, row.load(.monotonic));
    r.set(.mute_a, 1);
    r.seek(0);
    const plain = r.run(4300);
    try equal(@as(f32, 0), plain[1000].hit);
    try near(sample(2, probe), plain[4000 + probe].audio);
    // Every whole percentage here falls exactly on a sample. Conversion
    // through f32 first could delay the offbeat by one frame (e.g. 55%).
    for (50..76) |swing| {
        r.set(.swing, @intCast(swing));
        r.seek(0);
        const edge = 2 * step * swing / 100;
        const swung = r.run(edge + 1);
        try equal(@as(f32, 0), swung[edge - 1].hit);
        try equal(@as(f32, 1), swung[edge].hit);
    }
}

test "Slice X4 full-gate polyphony lets a slower source ring across the next step" {
    var r = try Rig.init();
    defer r.deinit();
    try r.load(rate / 2, false);
    r.set(.play, 1);
    r.m.set(P.lock(0, 0, 1), -12);
    const y = r.run(3 * step);
    // The first head advances by 1/4 of a source sample per output sample.
    // The next head, at normal pitch, advances by 1/2.
    try near(sample(0, 375), y[1500].audio);
    try near(sample(0, 625) + sample(1, 250), y[step + 500].audio);
    try near(sample(2, 250), y[2 * step + 500].audio);
}

test "Slice X4 a filter lock changes mode per step and a glitch lane can override rolls" {
    var r = try Rig.init();
    defer r.deinit();
    try r.load(rate, true);
    r.set(.mute_b, 0);
    r.set(.env, 0);
    r.set(.lfo, 0);
    for (0..2) |i| {
        r.m.set(P.cell(1, i), 1);
        r.m.set(P.lock(1, i, 0), @intCast(i)); // low-pass then high-pass
        r.m.set(P.lock(1, i, 1), 720);
    }
    const y = r.run(2 * step);
    try near(flat, y[step / 2].audio);
    try near(both(0), y[step + step / 2].audio);
    r.set(.mute_b, 1);
    r.set(.mute_c, 0);
    r.set(.dest_c, @backingInt(P.Target.glitch));
    r.m.set(P.cell(2, 0), 1);
    r.m.set(P.lock(2, 0, 0), 1); // 6-bit crush
    r.m.set(P.lock(2, 0, 1), 100);
    r.m.set(P.lock(2, 0, 2), 1);
    r.seek(0);
    const z = r.run(2 * step);
    try near(Pair{ 0.375, -0.125 }, z[probe].audio);
    try equal(@as(f32, 1), z[step / 2].hit);
    try near(flat, z[step + probe].audio);
}

test "Slice X4 monitors an empty source, swaps complete live loops and holds by knob or CV through a seek" {
    var r = try Rig.init();
    defer r.deinit();
    const display = &r.m.state.slice_x4.display;
    const a = Pair{ 0.3, -0.12 };
    const b = Pair{ -0.45, 0.9 };
    const c = Pair{ 0.19, 0.54 };
    r.playing = false;
    r.feed(a, false);
    try near(a, r.run(16)[0].audio);
    r.playing = true;
    const first = r.run(cycle);
    try near(a, first[probe].audio);
    try expect(!display.captured.load(.acquire));
    r.set(.hold, 1);
    r.feed(b, false);
    try near(a, r.run(cycle)[probe].audio);
    try expect(display.captured.load(.acquire));
    try equal(@as(u8, 16), display.count.load(.acquire));
    r.set(.hold, 0);
    try near(a, r.run(cycle)[probe].audio); // capture b while playing a
    r.feed(c, false);
    try near(b, r.run(cycle)[probe].audio);
    r.feed(a, true);
    try near(b, r.run(cycle)[probe].audio); // high CV rejects c
    r.seek(0);
    try near(b, r.run(step)[probe].audio);
    r.feed(c, false);
    r.seek(0);
    try near(c, r.run(step)[probe].audio);
    try expect(!display.captured.load(.acquire));
    try equal(@as(u8, 0), display.count.load(.acquire));
}

test "Slice X4 stopped previews are independent of the clock and jump resets the seeded pattern and tails" {
    var r = try Rig.init();
    defer r.deinit();
    try r.load(rate, false);
    r.playing = false;
    try near(both(0), r.run(step)[probe].audio);
    r.m.state.slice_x4.preview.store(6, .release);
    const preview = r.run(step);
    try near(sample(6, probe), preview[probe].audio);
    try equal(@as(f32, 0), preview[probe].step_cv);
    try equal(@as(u8, 255), r.m.state.slice_x4.display.rows[0].load(.monotonic));
    r.playing = true;
    r.set(.chance, 100);
    r.set(.range, 6);
    r.set(.mute_d, 0);
    r.m.set(P.cell(3, 0), 1);
    r.seek(0);
    const before = try alloc.dupe(Frame, r.run(3 * step));
    defer alloc.free(before);
    _ = r.run(4 * step);
    r.seek(0);
    r.block = 17;
    for (before, r.run(before.len)) |a, b| {
        try near(a.audio, b.audio);
        try equal(a.hit, b.hit);
        try equal(a.slice_cv, b.slice_cv);
    }
    r.playing = false;
    for (r.run(64)) |v| {
        try near(both(0), v.audio);
        try equal(@as(f32, 0), v.hit);
    }
}

test "Slice X4 swung capture retains real-time onset positions, and stopped freeze previews release cleanly" {
    var r = try Rig.init();
    defer r.deinit();
    r.set(.swing, 75);
    r.set(.mode, 1);
    r.set(.hold, 1);
    r.feed(both(0), false);
    _ = r.run(3 * step / 2);
    r.feed(flat, false);
    _ = r.run(128);
    r.feed(both(0), false);
    _ = r.run(cycle - 3 * step / 2 - 128 + 10);
    const v = r.m.state.slice_x4;
    try equal(2, v.map.count);
    try equal(3 * step / 2, v.map.cuts[1]);
    r.set(.mode, 0);
    r.set(.mute_c, 0);
    r.set(.spectrum, 0);
    r.m.set(P.cell(2, 1), 1);
    r.playing = false;
    r.feed(flat, false);
    v.preview.store(1, .release);
    _ = r.run(step * 2);
    for (r.run(128)) |frame| try near(flat, frame.audio);
    try equal(@as(f32, 0), v.plan.fx.spectral);
}

test "Slice X4 performance pads roll, loop and stop, and the dice repeat" {
    var r = try Rig.init();
    defer r.deinit();
    try r.load(rate, false);
    r.set(.fx_x4, 1);
    var hits: usize = 0;
    var was: f32 = 0;
    for (r.run(step)) |v| {
        if (v.hit > 0 and was == 0) hits += 1;
        was = v.hit;
    }
    try equal(@as(usize, 4), hits);
    r.set(.fx_x4, 0);
    r.set(.fx_loop, 1);
    r.seek(0);
    const looped = r.run(3 * step);
    try near(looped[probe].audio, looped[2 * step + probe].audio);
    r.set(.fx_loop, 0);
    r.set(.fx_stop, 1);
    r.seek(0);
    const stopped = r.run(8 * step);
    try near(both(0), stopped[7 * step + probe].audio);
    r.set(.fx_stop, 0);
    r.set(.chaos, 100);
    r.seek(0);
    const a = try alloc.dupe(Frame, r.run(8 * step));
    defer alloc.free(a);
    r.seek(0);
    for (a, r.run(a.len)) |x, y| try near(x.audio, y.audio);
}

test "Slice X4 performance controls follow the existing four-row lock matrix" {
    try equal(48, P.dest(0));
    try equal(59, P.ix(.mute_d));
    try equal(60, P.cell(0, 0));
    try equal(507, P.lock(3, 15, 5));
    try equal(508, P.ix(.chaos));
    try equal(525, P.ix(.fx_throw));
    try std.testing.expectEqualStrings("D16 LOCK 6", P.params[P.lock(3, 15, 5)].name);
    try std.testing.expectEqualStrings("CHAOS", P.params[P.ix(.chaos)].name);
    try std.testing.expectEqualStrings("PAD THROW", P.params[P.ix(.fx_throw)].name);
}
