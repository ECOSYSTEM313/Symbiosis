//! What comes in at a jack may be anything. A module that broke further up must not
//! take the next one with it: the song goes on, whatever one device does.
const std = @import("std");
const Module = @import("module.zig");
const sig = @import("signal.zig");

/// None of these is a pitch, a gate or a level.
const wild = [_]f32{ std.math.nan(f32), std.math.inf(f32), -1e30, 3e9 };

/// These are not played by what stands at their jacks alone.
fn apart(kind: Module.Kind) bool {
    return switch (kind) {
        .track, .tape, .plugin => true,
        else => false,
    };
}

const Bench = struct {
    m: *Module,
    in: *Module.Inputs,
    notes: sig.Notes = .{},
    at: usize = 0,

    /// One block. `jack` gets `value`, or all of them do. The others go up and down,
    /// so that gates open again and again.
    fn block(b: *Bench, jack: ?usize, value: f32) void {
        const rest: f32 = if (b.at % 2 == 0) 1 else 0;
        for (0..Module.max_in) |k| {
            const x = if (jack == null or jack.? == k) value else rest;
            for (0..b.in.voices) |v| @memset(&b.in.values[k][v], sig.both(x));
        }
        b.notes.clear();
        if (b.at % 8 == 0) _ = b.notes.push(.{ .frame = 0, .lane = 0, .drum = false, .on = true, .pitch = 60, .velocity = 100 });
        if (b.at % 8 == 6) _ = b.notes.push(.{ .frame = 0, .lane = 0, .drum = false, .on = false, .pitch = 60, .velocity = 0 });
        const rate: f64 = b.m.rate;
        const ctx = sig.Context{ .rate = rate, .tempo = 120, .playing = true, .jump = b.at == 0, .position = @as(f64, @floatFromInt(b.at * sig.block)) * 1920 / rate, .increment = 1920 / rate, .frames = sig.block };
        b.m.process(b.in, &ctx, 0, sig.block);
        b.at += 1;
    }
};

test "no number at a jack stops a module: not one that is none, nor one that is far out" {
    const alloc = std.testing.allocator;
    const in = try alloc.create(Module.Inputs);
    defer alloc.destroy(in);
    for (std.enums.values(Module.Kind)) |kind| {
        if (apart(kind)) continue;
        for ([_]f32{ 48000, 192000 }) |rate| {
            const m = try Module.create(alloc, kind, 7, rate);
            defer m.release();
            in.* = .{ .values = undefined, .count = @splat(2), .voices = 2, .notes = undefined, .note_count = 1, .rewired = false };
            var b = Bench{ .m = m, .in = in };
            in.notes[0] = &b.notes;
            // It plays for a moment first, so that its voices are awake.
            for (0..4) |_| b.block(null, 0.5);
            for (wild) |x| {
                for (0..2) |_| b.block(null, x);
                // At the usual rate every jack by itself as well: a gate that is no
                // number never opens, and would hide what the next jack does.
                if (rate == 48000) for (0..m.about.in.len) |jack| for (0..2) |_| b.block(jack, x);
            }
        }
    }
}
