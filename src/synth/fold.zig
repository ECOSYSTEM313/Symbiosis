//! Wave folders, which make a simple wave rich by turning its peaks back on
//! themselves. Parallel is the timbre circuit of the Buchla 259: five cells
//! side by side, each silent until the wave has passed its threshold, summed
//! with the wave itself. The resistors are those of the schematic, as they are
//! given in the DAFx 2017 model of it by Esqueda and others. Cascade is in the
//! manner of the middle section of the Serge Wave Multipliers, four soft stages
//! one after the other. Triangle and Sine are the ideal ones.
//!
//! A fold has sharp corners, which alias. So no sample is folded on its own:
//! what comes out is the mean of the folder's curve over the way from the last
//! sample to this one, which is the difference of its integral divided by the
//! way.
const std = @import("std");

pub const Model = enum { parallel, cascade, triangle, sine };
pub const names = [_][]const u8{ "Parallel", "Cascade", "Triangle", "Sine" };

const Cell = struct { at: f64, gain: f64, weight: f64 };
/// R1 and R3 in thousands of ohms, and what the summing stage makes of each.
const cells = blk: {
    const r1 = [_]f64{ 10, 49.9, 91, 30, 68 };
    const r3 = [_]f64{ 100, 43.2, 56, 68, 33 };
    const weight = [_]f64{ -12, -27.777, -21.428, 17.647, 36.363 };
    const r2 = 100.0;
    const supply = 6.0;
    var x: [5]Cell = undefined;
    for (&x, r1, r3, weight) |*c, a, b, w| c.* = .{ .at = supply * a / r2, .gain = r2 * b / (a * b + r2 * b + a * r2), .weight = w };
    break :blk x;
};
/// The wave itself, in the sum.
const straight = 5.0;
/// No more than this reaches the cells, and no more comes out of them.
const rail = 10.0;
const most = 4.2;

fn parallel(v: f64) f64 {
    var y = straight * v;
    for (cells) |c| if (@abs(v) > c.at) {
        y += c.weight * c.gain * (v - std.math.sign(v) * c.at);
    };
    return y;
}
fn parallelArea(v: f64) f64 {
    var y = straight * v * v / 2;
    for (cells) |c| if (@abs(v) > c.at) {
        const past = @abs(v) - c.at;
        y += c.weight * c.gain * past * past / 2;
    };
    return y;
}
fn triangle(v: f64) f64 {
    const y = 4 * ((v + 1) / 4 - @floor((v + 1) / 4));
    return if (y <= 2) y - 1 else 3 - y;
}
fn triangleArea(v: f64) f64 {
    const y = 4 * ((v + 1) / 4 - @floor((v + 1) / 4));
    return if (y <= 2) y * y / 2 - y else 3 * y - y * y / 2 - 4;
}

/// The cascade has no integral that can be written down, so it is summed once
/// into a table.
const reach = 12.0;
const points = 4096;
var curve: [points + 1]f64 = undefined;
var area: [points + 1]f64 = undefined;
var made = std.atomic.Value(bool).init(false);
fn positive(x: f64) f64 {
    const soft = 0.12;
    return 0.5 * (x + @sqrt(x * x + soft * soft));
}
/// One stage turns the wave back where it passes one on either side.
fn stage(x: f64) f64 {
    return x - 2 * positive(x - 1) + 2 * positive(-x - 1);
}
fn cascadeOf(v: f64) f64 {
    var x = v;
    for (0..4) |_| x = stage(x);
    return x;
}
/// Main thread, before any folder runs.
pub fn prepare() void {
    if (made.load(.acquire)) return;
    const step = 2 * reach / @as(f64, points);
    var sum: f64 = 0;
    for (0..points + 1) |i| {
        const v = -reach + step * @as(f64, @floatFromInt(i));
        curve[i] = cascadeOf(v);
        if (i > 0) sum += (curve[i - 1] + curve[i]) / 2 * step;
        area[i] = sum;
    }
    made.store(true, .release);
}
fn read(table: *const [points + 1]f64, v: f64) f64 {
    const at = std.math.clamp((v + reach) / (2 * reach), 0, 1) * points;
    const i: usize = @min(points - 1, @as(usize, @intFromFloat(at)));
    return table[i] + (table[i + 1] - table[i]) * (at - @as(f64, @floatFromInt(i)));
}

fn value(model: Model, v: f64) f64 {
    return switch (model) {
        .parallel => parallel(v),
        .cascade => read(&curve, v),
        .triangle => triangle(v),
        .sine => @sin(std.math.pi / 2.0 * v),
    };
}
fn integral(model: Model, v: f64) f64 {
    return switch (model) {
        .parallel => parallelArea(v),
        .cascade => read(&area, v),
        .triangle => triangleArea(v),
        .sine => -2.0 / std.math.pi * @cos(std.math.pi / 2.0 * v),
    };
}

/// One folder on one channel.
pub const Folder = struct {
    last: f64 = 0,

    /// `x` from -1 to 1, `amount` from 0 to 1, `lean` from -1 to 1, which moves
    /// the wave off centre so that one side folds first. At no amount the
    /// parallel folder leaves the shape of the wave as it came.
    pub fn tick(f: *Folder, model: Model, x: f32, amount: f32, lean: f32) f32 {
        const a: f64 = std.math.clamp(amount, 0, 1);
        const span: f64 = switch (model) {
            .parallel => 0.6 + 9.4 * a,
            .cascade => 0.6 + 5.4 * a,
            .triangle => 1 + 6 * a,
            .sine => 1 + 5 * a,
        };
        var v = span * (@as(f64, x) + 0.6 * @as(f64, lean));
        if (!std.math.isFinite(v)) v = 0;
        v = std.math.clamp(v, -rail, rail);
        const way = v - f.last;
        const y = if (@abs(way) < 1e-4) value(model, (v + f.last) / 2) else (integral(model, v) - integral(model, f.last)) / way;
        f.last = v;
        return @floatCast(if (model == .parallel) y / most else y);
    }
};
