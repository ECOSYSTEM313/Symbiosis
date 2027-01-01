//! Exercise the rack entry point with real MIDI blocks and CV jacks.
//! The synth's private voice layout is intentionally not part of these tests.
const std = @import("std");
const midi = @import("midi");
const Module = @import("module.zig");
const sig = @import("signal.zig");
const P = @import("wave16_params.zig");
const Wav = @import("wave16_wav.zig");
const Bank = @import("wave16_bank.zig");
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const rate = 48000;

const Rig = struct {
    m: *Module,
    in: *Module.Inputs,
    events: sig.Notes = .{},
    ctx: sig.Context = .{ .rate = rate, .tempo = 120, .playing = true, .jump = false, .position = 0, .increment = 0.04, .frames = sig.block },

    fn init(r: *Rig, a: std.mem.Allocator) !void {
        const m = try Module.create(a, .wave16, 42, rate);
        errdefer m.release();
        r.* = .{ .m = m, .in = try alloc.create(Module.Inputs) };
        r.in.* = .{ .values = undefined, .count = @splat(0), .voices = 1, .notes = undefined, .note_count = 1, .rewired = false };
        r.in.notes[0] = &r.events;
    }
    fn deinit(r: *Rig) void {
        r.m.release();
        alloc.destroy(r.in);
    }
    fn set(r: *Rig, which: P.Id, value: i32) void {
        r.m.set(P.ix(which), value);
    }
    fn chord(r: *Rig, on: bool) void {
        for (0..16) |i| {
            const ok = r.events.push(.{ .pitch = @intCast(49 + i * 2), .frame = 0, .on = on, .velocity = if (on) 94 else 0, .lane = 0, .drum = false });
            std.debug.assert(ok);
        }
    }
    fn cv(r: *Rig, jack: usize, value: f32) void {
        r.in.count[jack] = 1;
        @memset(&r.in.values[jack][0], sig.both(value));
    }
    fn run(r: *Rig) void {
        r.m.process(r.in, &r.ctx, 0, sig.block);
        r.events.clear();
        r.in.rewired = false;
        r.ctx.position += r.ctx.increment * sig.block;
    }
    fn isolate(r: *Rig) void {
        for (0..P.slots) |i| r.m.set(P.route(i), 0);
        r.set(.table_a, 0);
        r.set(.pos_a, 0);
        r.set(.warp_a, 0);
        r.set(.level_b, 0);
        r.set(.sub, 0);
        r.set(.unison, 1);
        r.set(.cross, 0);
        r.set(.filter, 4);
        r.set(.attack, 1);
        r.set(.sustain, 100);
        _ = r.m.follow(rate);
    }
    fn harmonic(r: *Rig, partial: usize, sign: f32) !void {
        var frame: [Wav.cycle]f32 = undefined;
        for (&frame, 0..) |*s, i| {
            const phase: f32 = @floatFromInt((i * partial) % frame.len);
            s.* = sign * @sin(std.math.tau * phase / Wav.cycle);
        }
        const bytes = try Wav.encode(alloc, &frame);
        defer alloc.free(bytes);
        try r.m.state.wave16.user.load(alloc, 0, "Partial", bytes, .peak);
        r.set(.table_a, Bank.names.len - 1);
    }

    /// Measure the sustained fundamental in a single-sine patch. Ignore the
    /// beginning of each change so that the bend and parameter ramps settle.
    fn frequency(r: *Rig) !f64 {
        for (0..48) |_| r.run();
        var prev: f64 = 0;
        var crossings: usize = 0;
        var first: f64 = 0;
        var last: f64 = 0;
        for (0..64) |b| {
            r.run();
            for (r.m.out[0].audio.data[0], 0..) |pair, i| {
                const v: f64 = pair[0] + pair[1];
                if (prev < 0 and v >= 0) {
                    last = @as(f64, @floatFromInt(b * sig.block + i)) - v / (v - prev);
                    if (crossings == 0) first = last;
                    crossings += 1;
                }
                prev = v;
            }
        }
        if (crossings < 4) return error.NoOscillation;
        return @as(f64, @floatFromInt(crossings - 1)) * rate / (last - first);
    }
};

test "Wave 16 chord traverses every cross and warp mode without allocating, releases and resets" {
    var init_heap = std.testing.FailingAllocator.init(alloc, .{});
    var r: Rig = undefined;
    try r.init(init_heap.allocator());
    defer r.deinit();
    r.set(.voices, 16);
    r.set(.unison, 4);
    r.set(.attack, 1);
    r.set(.release, 3);
    r.set(.depth, 86);
    r.set(.amount_a, 27);
    r.set(.amount_b, -18);
    r.set(.spread, 90);
    r.cv(2, 0.15);
    r.cv(3, 0.32);
    r.cv(4, -0.23);
    const route = P.route(P.slots - 1);
    r.m.set(route, @backingInt(P.Source.cv1));
    r.m.set(route + 1, @backingInt(P.Dest.pan));
    r.m.set(route + 2, 65);
    _ = r.m.follow(rate);
    // Guard the live allocator and any copies made during construction.
    init_heap.fail_index = init_heap.alloc_index;
    init_heap.resize_fail_index = init_heap.resize_index;
    const freed = init_heap.freed_bytes;
    var audio_heap = std.testing.FailingAllocator.init(alloc, .{ .fail_index = 0, .resize_fail_index = 0 });
    r.m.alloc = audio_heap.allocator();
    defer r.m.alloc = init_heap.allocator();

    r.chord(true);
    try expect(r.events.turn(.{ .lane = 0, .frame = 9, .number = midi.pressure, .value = 0.64 }));
    try expect(r.events.turn(.{ .lane = 0, .frame = 23, .number = midi.modulation, .value = 0.72 }));
    var stereo: f32 = 0;
    var peak: f32 = 0;
    var env: f32 = 0;
    for (0..P.cross_modes.len) |cross| {
        r.set(.cross, @intCast(cross));
        for (0..P.modes.len) |mode| {
            r.set(.warp_a, @intCast(mode));
            r.set(.warp_b, @intCast(P.modes.len - 1 - mode));
            r.set(.filter, @intCast(mode % P.filters.len));
            r.set(.pos_a, @intCast(mode * 1000 / (P.modes.len - 1)));
            for (0..2) |_| {
                r.run();
                for (r.m.out[0].audio.data[0], r.m.out[1].cv.data[0], r.m.out[2].cv.data[0]) |p, amp, lfo| {
                    try expect(std.math.isFinite(p[0]) and std.math.isFinite(p[1]));
                    try expect(std.math.isFinite(amp) and std.math.isFinite(lfo));
                    peak = @max(peak, @abs(p[0]), @abs(p[1]));
                    stereo = @max(stereo, @abs(p[0] - p[1]));
                    env = @max(env, amp);
                }
            }
        }
    }
    // Verify the count published to the panel, independent of MIDI cable width.
    try std.testing.expectEqual(16, r.m.state.wave16.display.count.load(.acquire));
    try expect(peak > 0.005 and peak <= 1);
    try expect(stereo > 0.0001 and env > 0.05);
    r.chord(false);
    for (0..120) |_| r.run();
    try std.testing.expectEqual(0, r.m.state.wave16.display.count.load(.acquire));
    for (r.m.out[0].audio.data[0]) |p| try expect(@reduce(.Max, @abs(p)) < 0.001);

    r.chord(true);
    for (0..4) |_| r.run();
    r.in.rewired = true;
    r.run();
    for (r.m.out[0].audio.data[0]) |p| try std.testing.expectEqual(sig.both(0), p);
    try expect(!audio_heap.has_induced_failure and !init_heap.has_induced_failure);
    try std.testing.expectEqual(freed, init_heap.freed_bytes);
    try std.testing.expectEqual(0, audio_heap.freed_bytes);
}

test "Wave 16 follows song tuning, pitch CV and MIDI member bends" {
    var r: Rig = undefined;
    try r.init(alloc);
    defer r.deinit();
    // Analog Arc begins with a sine. Isolate that frame and remove all
    // modulation so the measured zero crossings refer to this key alone.
    r.isolate();
    r.set(.bend, 12);
    _ = r.m.follow(rate);
    const key = sig.Note{ .frame = 12, .lane = 0, .drum = false, .on = true, .velocity = 110, .pitch = 69, .member = .{ .id = 81, .channel = 7, .range = 12 } };
    try expect(r.events.push(key));
    r.run();
    for (r.m.out[0].audio.data[0][0..12]) |p| try std.testing.expectEqual(sig.both(0), p);
    try std.testing.expectApproxEqAbs(@as(f64, 440), try r.frequency(), 1);
    var tuning = sig.Table{ .serial = 7 };
    tuning.off[69] = 12;
    r.ctx.tuning = &tuning;
    try std.testing.expectApproxEqAbs(@as(f64, 880), try r.frequency(), 2);
    r.cv(1, -1);
    try std.testing.expectApproxEqAbs(@as(f64, 440), try r.frequency(), 1);
    try expect(r.events.turn(.{ .member = .{ .id = 82, .channel = 8, .range = 12 }, .lane = 0, .frame = 0, .number = midi.bend, .value = 1 }));
    try std.testing.expectApproxEqAbs(@as(f64, 440), try r.frequency(), 1);
    try expect(r.events.turn(.{ .member = key.member, .lane = 0, .frame = 0, .number = midi.bend, .value = 1 }));
    try std.testing.expectApproxEqAbs(@as(f64, 880), try r.frequency(), 2);
}

test "Wave 16 separates member Slide CC73 and Timbre CC74" {
    var r: Rig = undefined;
    try r.init(alloc);
    defer r.deinit();
    r.isolate();
    r.set(.pos_b, 0);
    for ([_]P.Source{ .slide, .timbre }, [_]P.Dest{ .pos_a, .pos_b }, 0..) |source, dest, i| {
        r.m.set(P.route(i), @backingInt(source));
        r.m.set(P.route(i) + 1, @backingInt(dest));
        r.m.set(P.route(i) + 2, 100);
    }
    _ = r.m.follow(rate);
    const member = midi.Mpe.Member{ .id = 81, .channel = 7 };
    try expect(r.events.push(.{ .frame = 13, .lane = 0, .drum = false, .on = true, .velocity = 110, .pitch = 69, .member = member }));
    try expect(r.events.turn(.{ .member = member, .lane = 0, .frame = 13, .number = 73, .value = 0.25 }));
    try expect(r.events.turn(.{ .member = member, .lane = 0, .frame = 13, .number = 74, .value = 0.75 }));
    try expect(r.events.turn(.{ .member = .{ .id = 82, .channel = 8 }, .lane = 0, .frame = 30, .number = 74, .value = 0.5 }));
    r.run();
    r.run();
    const display = &r.m.state.wave16.display;
    try std.testing.expectApproxEqAbs(@as(f32, 0.25), display.pos[0].load(.monotonic), 0.0001);
    try std.testing.expectApproxEqAbs(@as(f32, 0.75), display.pos[1].load(.monotonic), 0.0001);
}

test "Wave 16 keeps the high pitch mip limit until a downward glide finishes" {
    var r: Rig = undefined;
    try r.init(alloc);
    defer r.deinit();
    r.isolate();
    // The sole partial starts above Nyquist and ends at 7040 Hz.
    try r.harmonic(128, 1);
    try expect(r.events.push(.{ .frame = 0, .lane = 0, .drum = false, .on = true, .velocity = 110, .pitch = 69 }));
    for (0..3) |_| r.run();
    r.cv(1, -3);
    r.run();
    for (r.m.out[0].audio.data[0]) |p| try expect(@abs(p[0]) < 0.001);
    r.run();
    var peak: f32 = 0;
    for (r.m.out[0].audio.data[0]) |p| peak = @max(peak, @abs(p[0]));
    try expect(peak > 0.05);
}

test "Wave 16 softens dry table replacement between voice control ticks" {
    var r: Rig = undefined;
    try r.init(alloc);
    defer r.deinit();
    r.isolate();
    try r.harmonic(1, 1);
    try expect(r.events.push(.{ .frame = 13, .lane = 0, .drum = false, .on = true, .velocity = 110, .pitch = 69 }));
    for (0..3) |_| r.run();
    const audio = &r.m.out[0].audio.data[0];
    // Invert the active user table, then switch to the factory sine.
    for (0..2) |i| {
        var previous = audio[sig.block - 1][0];
        try expect(@abs(previous) > 0.05);
        if (i == 0) try r.harmonic(1, -1) else r.set(.table_a, 0);
        r.run();
        for (audio[0..16]) |p| {
            try expect(@abs(previous - p[0]) < 0.05);
            previous = p[0];
        }
    }
}

fn reportEnabled() !bool {
    const flag = std.testing.environ.getAlloc(alloc, "SYMBIOSIS_WAVE16_BENCH") catch |err| switch (err) {
        error.EnvironmentVariableMissing => return false,
        else => return err,
    };
    defer alloc.free(flag);
    return std.mem.eql(u8, flag, "1");
}

// SYMBIOSIS_WAVE16_BENCH=1 CL1/Tools/zig build test-app -Doptimize=ReleaseFast -- 'Wave 16 benchmark'
test "Wave 16 benchmark" {
    if (@import("builtin").mode == .debug or !try reportEnabled()) return error.SkipZigTest;
    var r: Rig = undefined;
    try r.init(alloc);
    defer r.deinit();
    r.chord(true);
    const io = std.testing.io;
    const blocks = 3 * rate / sig.block;
    for ([_]i32{ 1, 4 }) |unison| {
        r.set(.unison, unison);
        for (0..160) |_| r.run();
        try std.testing.expectEqual(16, r.m.state.wave16.display.count.load(.acquire));
        const start = std.Io.Clock.awake.now(io).nanoseconds;
        var checksum: f64 = 0;
        for (0..blocks) |i| {
            r.run();
            checksum += @abs(r.m.out[0].audio.data[0][i % sig.block][0]);
        }
        const ns: f64 = @floatFromInt(std.Io.Clock.awake.now(io).nanoseconds - start);
        try expect(std.math.isFinite(checksum) and checksum > 0);
        const budget = 1e9 * @as(f64, sig.block) / rate;
        std.debug.print("Wave 16, 16 notes, {d} unison, {d} Hz, {d} frames, {d} blocks, {d:.3} us/block, {d:.2}% of one real-time budget\n", .{ unison, rate, sig.block, blocks, ns / (1000 * blocks), 100 * ns / (blocks * budget) });
    }
}

const patches = Module.Wave16.Patches;
// Keep each original slot paired with its oscillator A table and scan position,
// so reordering just the sounds under the old labels is caught too.
const original = [_]struct { []const u8, []const u8, i32 }{
    .{ "Solar Flare", "Solar Wind", 370 },
    .{ "Vector Bass", "Analog Arc", 537 },
    .{ "Low Current", "Fold Engine", 98 },
    .{ "Alloy Keys", "Analog Arc", 102 },
    .{ "Ice Chime", "Glass Bell", 134 },
    .{ "Silk Choir", "Vox Drift", 460 },
    .{ "Glass Tide", "Glass Bell", 510 },
    .{ "Brass Arc", "Analog Arc", 493 },
    .{ "Needle Lead", "Analog Arc", 636 },
    .{ "Orbit Pluck", "Pulse Loom", 153 },
    .{ "Static Bloom", "Solar Wind", 430 },
    .{ "Init Sine", "Analog Arc", 0 },
};

test "Wave 16 three factory banks preserve the original slots and recall distinct parameters" {
    try std.testing.expectEqual(3 * original.len, patches.names.len);
    var r: Rig = undefined;
    try r.init(alloc);
    defer r.deinit();
    for (patches.names, 0..) |name, program| {
        errdefer std.debug.print("Wave 16 recall failed for {s}\n", .{name});
        try expect(name.len != 0);
        for (patches.names[0..program]) |earlier| try expect(!std.ascii.eqlIgnoreCase(name, earlier));
        // Start from arbitrary settings, including the very last matrix cell.
        for (&P.params, 0..) |*param, i| r.m.set(i, param.max);
        patches.load(r.m, program);
        // A search starting at slot zero must find this exact slot. Any
        // identical parameter list in an earlier slot would win instead.
        try std.testing.expectEqual(program, patches.match(r.m, 0).?);
        const preview = patches.preview(program);
        try expect(preview.bank < Bank.names.len - 1);
        if (program < original.len) {
            const old_name, const table, const position = original[program];
            try std.testing.expectEqualStrings(old_name, name);
            try std.testing.expectEqualStrings(table, Bank.names[preview.bank]);
            try std.testing.expectEqual(position, r.m.get(P.ix(.pos_a)));
        }
        try std.testing.expectEqual(r.m.get(P.ix(.table_a)), @as(i32, @intCast(preview.bank)));
        try std.testing.expectApproxEqAbs(@as(f32, @floatFromInt(r.m.get(P.ix(.pos_a)))) / 1000, preview.pos, 0.00001);
    }
}

const Levels = struct {
    peak: f64 = 0,
    power: [3]f64 = @splat(0),
    frames: usize = 0,

    fn add(l: *Levels, pair: sig.Pair) void {
        const left: f64 = pair[0];
        const right: f64 = pair[1];
        const mono = (left + right) * 0.5;
        l.peak = @max(l.peak, @abs(left), @abs(right));
        l.power[0] += left * left;
        l.power[1] += right * right;
        l.power[2] += mono * mono;
        l.frames += 1;
    }

    fn dbfs(amplitude: f64) f64 {
        return 20 * @log10(@max(amplitude, 1e-12));
    }

    fn check(l: Levels, name: []const u8, pitch: u7, report: bool) !void {
        const n: f64 = @floatFromInt(l.frames);
        const stereo = @sqrt((l.power[0] + l.power[1]) / (2 * n));
        const mono = @sqrt(l.power[2] / n);
        if (report) std.debug.print("Wave 16 {s} MIDI {d}: RMS {d:.2} dBFS stereo, {d:.2} dBFS mono, peak {d:.2} dBFS\n", .{ name, pitch, dbfs(stereo), dbfs(mono), dbfs(l.peak) });
        // Allow short plucks and slow attacks. Reject a silent channel,
        // destructive mono cancellation, non-finite output or clipping.
        for (l.power) |energy| try expect(std.math.isFinite(energy) and @sqrt(energy / n) > 0.00001);
        try expect(l.peak > 0.001 and l.peak <= 1);
    }
};

test "Wave 16 benchmark every factory program recalls, lights a held note and produces finite stereo and mono" {
    const report = try reportEnabled();
    // Identical module IDs give each rig the same note seed, so random pan,
    // noise and unison phase cannot masquerade as a response to a macro.
    var r: Rig = undefined;
    try r.init(alloc);
    defer r.deinit();
    var variants: [2]Rig = undefined;
    try variants[0].init(alloc);
    defer variants[0].deinit();
    try variants[1].init(alloc);
    defer variants[1].deinit();
    for (patches.names, 0..) |name, program| {
        errdefer std.debug.print("Wave 16 audio failed for {s}\n", .{name});
        const pitch: u7 = if (program % 2 == 0) 57 else 65;
        const mask = @as(u64, 1) << @truncate(pitch);
        const live = &r.m.state.wave16.display;
        const onset = 21;
        for ([_]*Rig{ &r, &variants[0], &variants[1] }) |rig| {
            patches.load(rig.m, program);
            _ = rig.m.follow(rate);
            rig.in.rewired = true;
            try expect(rig.events.push(.{ .pitch = pitch, .frame = onset, .on = true, .velocity = 98, .lane = 0, .drum = false }));
        }
        var levels: Levels = .{};
        var change: [2]f64 = @splat(0);
        const blocks = (rate + onset + sig.block - 1) / sig.block;
        for (0..blocks) |block| {
            r.run();
            const audio = &r.m.out[0].audio.data[0];
            const start = if (block == 0) @as(usize, onset) else 0;
            for (audio[start..@min(sig.block, start + rate - levels.frames)]) |pair| levels.add(pair);
            // Turn each macro independently while the note is held. Compare
            // the first quarter second, including the attack on slow pads.
            if (block * sig.block >= rate / 4) continue;
            for (&variants, [_]P.Id{ .macro1, .macro2 }, &change) |*variant, control, *energy| {
                if (block == 1) variant.set(control, if (r.m.get(P.ix(control)) < 50) 100 else 0);
                variant.run();
                for (audio, variant.m.out[0].audio.data[0]) |dry, moved| {
                    const delta = dry - moved;
                    energy.* += @reduce(.Add, delta * delta);
                }
                if (block == 0) try std.testing.expectEqual(0, energy.*);
            }
        }
        try std.testing.expectEqual(rate, levels.frames);
        try levels.check(name, pitch, report);
        for (change, 0..) |energy, i| {
            errdefer std.debug.print("Macro {d} difference energy {d}\n", .{ i + 1, energy });
            // Init Sine is deliberately an empty matrix for patch design.
            if (program == 11) try std.testing.expectEqual(0, energy) else try expect(std.math.isFinite(energy) and energy > 1e-12);
        }
        try std.testing.expectEqual(mask, live.held[pitch / 64].load(.monotonic));
        try expect(r.events.push(.{ .pitch = pitch, .frame = 5, .on = false, .velocity = 0, .lane = 0, .drum = false }));
        r.run();
        try std.testing.expectEqual(0, live.held[pitch / 64].load(.monotonic));
    }
}
