// The reference is the Lab interpreter, seeded with the same note, input and
// normalized defaults. The portable output stage adds a gate and a ±1 limit.
const std = @import("std");
const lab = @import("lab");

pub fn compare(comptime device: type, source: []const u8) !void {
    var fault: lab.Program.Fault = .{};
    const alloc = std.testing.allocator;
    const p = try lab.Program.compile(alloc, source, &fault);
    const run = try lab.Run.create(alloc, p, 48000, 1);
    defer run.destroy();
    var voice = device.Voice.init(48000);
    var knobs: [lab.Program.most_knobs]f32 = @splat(0);
    for (p.knobs, 0..) |k, i| knobs[i] = k.start;
    var peak: f32 = 0;
    var delta: f32 = 0;
    var envelope: f32 = 0;
    for (0..24) |block| {
        const gate = block < 18;
        run.turn(&knobs, lab.Run.block);
        for (p.sort.inputs(), 0..) |in, j| {
            const frame: lab.Run.Pair = if (std.mem.eql(u8, in, "gate")) @splat(@floatFromInt(@intFromBool(gate))) else if (std.mem.eql(u8, in, "in")) .{ 0.27, -0.14 } else @splat(0);
            @memset(run.input(j), frame);
        }
        try std.testing.expect(run.go(0, &.{}, 0, lab.Run.block));
        for (run.output()) |expected| {
            const actual = voice.process(device.defaults, 261.625565, gate, .{ 0.27, -0.14 });
            envelope = if (p.sort != .osc) 1 else std.math.clamp(envelope + @as(f32, if (gate) 250 else -33.333333) / 48000, 0, 1);
            inline for (actual, 0..) |v, i| {
                const ref = std.math.clamp(expected[i] * envelope, -1, 1);
                peak = @max(peak, @abs(ref));
                delta = @max(delta, @abs(v - ref));
            }
        }
    }
    if (delta > 0.002 or peak < 0.00001) {
        std.debug.print("{s} peak {d}, difference {d}\n", .{ p.title.text(), peak, delta });
        return error.LabMismatch;
    }
}
