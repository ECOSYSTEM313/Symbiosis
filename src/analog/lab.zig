//! Fixed-grid, offline circuit measurements. No audio hardware or plug-in imports.
const std = @import("std");
const wdf = @import("wdf.zig");
const Board = @import("board.zig");
const network = @import("network.zig");
pub const tone = @import("tone_stack.zig");
pub const diode = @import("diode_bench.zig");

pub fn pulse(ms: f64) f64 {
    return std.math.clamp(@min((ms - 1) * 8, (7.25 - ms) * 8), 0, 1);
}

pub fn main(init: std.process.Init) !void {
    const a = init.arena.allocator();
    const args = try init.minimal.args.toSlice(a);
    var buf: [4096]u8 = undefined;
    var out = std.Io.File.stdout().writerStreaming(init.io, &buf);
    try command(a, args[1..], &out.interface);
    try out.interface.flush();
}

pub fn command(alloc: std.mem.Allocator, args: []const [:0]const u8, w: *std.Io.Writer) !void {
    if (args.len == 2 and std.mem.eql(u8, args[0], "measure")) {
        if (args[1].len > 16384) return error.RequestTooLarge;
        const job = try std.json.parseFromSlice(Job, alloc, args[1], .{});
        defer job.deinit();
        const result = try measure(job.value);
        try std.json.Stringify.value(result, .{}, w);
        return w.writeByte('\n');
    }
    if (args.len != 6 or !std.mem.eql(u8, args[0], "trace")) return error.InvalidArguments;
    const nonlinear = std.mem.eql(u8, args[1], "diode");
    const stack = std.mem.eql(u8, args[1], "stack");
    const rectangular = std.mem.eql(u8, args[1], "rc-pulse");
    if (!nonlinear and !stack and !rectangular and !std.mem.eql(u8, args[1], "rc")) return error.InvalidModel;
    const sample_rate: f64 = @floatFromInt(try std.fmt.parseInt(u32, args[2], 10));
    const samples = try std.fmt.parseInt(usize, args[3], 10);
    const hz = try std.fmt.parseFloat(f64, args[4]);
    const peak = try std.fmt.parseFloat(f64, args[5]);
    if (sample_rate < 8000 or sample_rate > 384000 or samples == 0 or samples > 1000000 or !(hz > 0 and hz < sample_rate / 2) or !(peak > 0 and peak <= 24)) return error.InvalidStimulus;
    const board = Board.example();
    var list: [network.max_parts]network.Part = undefined;
    var rc = try network.compile(if (stack) try tone.parts(.{}, &list) else board.netlist(&list), sample_rate);
    var clipper = try diode.Circuit.init(.{}, sample_rate, 1);
    try w.writeAll("time_s,input_v,output_v\n");
    for (0..samples) |i| {
        const t = @as(f64, @floatFromInt(i)) / sample_rate;
        const x = peak * (if (rectangular) pulse(t * 1000) else @sin(std.math.tau * hz * t));
        const y = if (nonlinear) try clipper.tick(x) else rc.tick(x);
        if (!std.math.isFinite(y)) return error.NonFiniteOutput;
        try w.print("{d:.12},{d:.12},{d:.12}\n", .{ t, x, y });
    }
}

// Worker protocol. Only numbers, electrical nets and model names cross the
// process boundary. A drawing's notes, sources and project path stay in Studio.
pub const Fixture = enum { drawing, diodes, stack };
pub const Job = struct {
    fixture: Fixture = .drawing,
    parts: []const network.Part = &.{},
    clipper: diode.Params = .{},
    bridge: tone.Params = .{},
    factor: u8 = 1,
    hz: u16 = 1000,
    peak: f64 = 1,
};
pub const rate = 48000;
pub const points = 192;
pub const Report = struct {
    peak_v: f64 = 0,
    rms_v: f64 = 0,
    dc_v: f64 = 0,
    gain_db: f64 = 0,
    phase_deg: f64 = 0,
    residual_pct: f64 = 0,
    max_iterations: u8 = 0,
    residual_a: f64 = 0,
    wdf_error_v: ?f64 = null,
    trace: [points]f32 = @splat(0),
};

fn connected(part: network.Part, a: u8, b: u8) bool {
    return (part.a == a and part.b == b) or (part.b == a and part.a == b);
}

// A second formulation with its own state and no nodal matrix.
fn reference(job: Job) !?wdf.HighPass {
    if (job.fixture != .drawing or job.parts.len != 2) return null;
    const i: usize = @intFromBool(job.parts[0].kind == .resistor);
    const cap = job.parts[i];
    const r = job.parts[1 - i];
    if (cap.kind != .capacitor or r.kind != .resistor or !connected(cap, 1, 2) or !connected(r, 2, 0)) return null;
    return try wdf.HighPass.init(r.value, cap.value, rate);
}

/// Settle for 200 ms and analyze another 100 ms. All accepted stimuli
/// have an integer number of cycles in both windows. The residual includes
/// harmonics, settling and numerical noise. It is not a hardware THD rating.
pub fn measure(job: Job) !Report {
    if (job.hz < 20 or job.hz > 12000 or job.hz % 10 != 0 or !(job.peak > 0 and job.peak <= 24)) return error.InvalidStimulus;
    if (job.parts.len > network.max_parts) return error.TooManyParts;
    if (job.fixture != .diodes and job.factor != 1) return error.InvalidFactor;
    var list: [network.max_parts]network.Part = undefined;
    var rc: network.Network = undefined;
    var pair: diode.Circuit = undefined;
    switch (job.fixture) {
        .drawing => rc = try network.compile(job.parts, rate),
        .stack => rc = try network.compile(try tone.parts(job.bridge, &list), rate),
        .diodes => pair = try diode.Circuit.init(job.clipper, rate, job.factor),
    }
    var check = try reference(job);
    var report = Report{};
    const n = rate / 10;
    const step = std.math.tau * @as(f64, @floatFromInt(job.hz)) / rate;
    var in_phase: f64 = 0;
    var quadrature: f64 = 0;
    var energy: f64 = 0;
    var dc: f64 = 0;
    for (0..n * 3) |i| {
        const phase = step * @as(f64, @floatFromInt(i));
        const x = job.peak * @sin(phase);
        const y = if (job.fixture == .diodes) try pair.tick(x) else rc.tick(x);
        if (!std.math.isFinite(y) or @abs(y) > 1e6) return error.NonFiniteOutput;
        if (job.fixture == .diodes) {
            report.max_iterations = @max(report.max_iterations, pair.last_iterations);
            report.residual_a = @max(report.residual_a, pair.last_residual);
        }
        if (check) |*hp| {
            const err = @abs(y - hp.tick(x));
            if (!std.math.isFinite(err)) return error.NonFiniteOutput;
            report.wdf_error_v = @max(report.wdf_error_v orelse 0, err);
        }
        if (i < n * 2) continue;
        const j = i - n * 2;
        if (j < points) report.trace[j] = @floatCast(y);
        report.peak_v = @max(report.peak_v, @abs(y));
        in_phase += y * @sin(phase);
        quadrature += y * @cos(phase);
        energy += y * y;
        dc += y;
    }
    in_phase *= 2.0 / @as(f64, n);
    quadrature *= 2.0 / @as(f64, n);
    const fundamental = in_phase * in_phase + quadrature * quadrature;
    report.rms_v = @sqrt(energy / n);
    report.dc_v = dc / n;
    report.phase_deg = std.math.atan2(quadrature, in_phase) * (180.0 / std.math.pi);
    report.gain_db = 20 * std.math.log10(@max(1e-12, @sqrt(fundamental) / job.peak));
    const residual = @max(0, energy / n - report.dc_v * report.dc_v - 0.5 * fundamental);
    if (energy > 1e-18) report.residual_pct = 100 * @sqrt(residual * n / energy);
    return report;
}

test "Circuit Lab checks the drawn network, loaded bridge and nonlinear response" {
    const board = Board.example();
    var list: [network.max_parts]network.Part = undefined;
    const parts = board.netlist(&list);
    const drawing = try measure(.{ .parts = parts });
    const analog = try network.response(parts, @as(f64, rate) / std.math.pi * @tan(std.math.pi * 1000 / @as(f64, rate)));
    try std.testing.expectApproxEqAbs(20 * std.math.log10(analog.gain), drawing.gain_db, 1e-6);
    try std.testing.expect(drawing.residual_pct < 0.001);
    try std.testing.expect(drawing.wdf_error_v.? < 2e-12);
    std.mem.swap(network.Part, &parts[0], &parts[1]);
    for (parts) |*p| std.mem.swap(u8, &p.a, &p.b);
    const reversed = try measure(.{ .parts = parts, .hz = 50 });
    try std.testing.expect(reversed.wdf_error_v.? < 2e-12);
    parts[0].kind = .capacitor;
    parts[1].kind = .resistor;
    const lowpass = try measure(.{ .parts = parts });
    try std.testing.expect(lowpass.wdf_error_v == null);
    const stack = try measure(.{ .fixture = .stack });
    try std.testing.expectApproxEqAbs(@as(f64, -18.66), stack.gain_db, 0.025);
    const soft = try measure(.{ .fixture = .diodes, .peak = 0.01 });
    const hot = try measure(.{ .fixture = .diodes, .peak = 2, .factor = 4 });
    try std.testing.expect(hot.max_iterations > 0 and hot.residual_pct > soft.residual_pct + 5);
    try std.testing.expectError(error.MissingGround, measure(.{}));
    try std.testing.expectError(error.InvalidStimulus, measure(.{ .hz = 0 }));
    try std.testing.expectError(error.InvalidFactor, measure(.{ .factor = 4 }));
}
