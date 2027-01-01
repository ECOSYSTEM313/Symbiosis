//! Explicit offline calibration. Nothing is retained by the live device.
const std = @import("std");
const basin = @import("basin_fit.zig");
const Rev = @import("rev.zig");
const solver = @import("rev_calibration.zig");
const Pair = @import("dsp.zig").Pair;
const params = Rev.info.params;
const Settings = [params.len]i32;
const Alloc = std.mem.Allocator;

fn key(comptime name: []const u8) usize {
    inline for (params, 0..) |p, i| if (comptime std.mem.eql(u8, p.name, name)) return i;
    @compileError(name);
}

fn measure(a: Alloc, v: *const Settings, rate: f32, frames: usize) !basin.Heard {
    const x = try basin.render(Rev, a, v, rate, frames);
    defer a.free(x);
    return basin.hear(a, x, rate, false, true);
}

fn score(room: basin.Heard, wet: basin.Heard) f32 {
    var sum: f32 = 0;
    var n: f32 = 0;
    for (room.seconds, wet.seconds) |want, got| if (want) |t| {
        const err = @log2((got orelse return std.math.inf(f32)) / t);
        sum += err * err;
        n += 1;
    };
    const delay = (wet.late - room.late) / 20;
    return sum / n + delay * delay;
}

pub const Result = struct {
    reference: basin.Fit,
    initial: basin.Heard,
    wet: basin.Heard,
    values: Settings,

    pub fn preset(r: *const Result, w: *std.Io.Writer) !void {
        try w.writeAll(
            \\{"symbiosis_preset":1,"device":{"id":0,"kind":"rev","row":0,"track":0,"settings":[
        );
        for (params, r.values) |p, x| try w.print("{{\"name\":\"{s}\",\"value\":{d}}},\n", .{ p.name, x });
        try w.writeAll(
            \\{"name":"MIX","value":35}],"off":false,"pads":[],"plugin":null,"sample":null,"protein":null,"device":""}}
            \\
        );
    }

    pub fn tell(r: *const Result, w: *std.Io.Writer) !void {
        try w.writeAll("Hz / RT60 s    input   Rev base    Rev fit   Basin fit\n");
        for (basin.bands, 0..) |hz, i| {
            try w.print("{d:>9} ", .{hz});
            for ([_]basin.Heard{ r.reference.room, r.initial, r.wet, r.reference.ours }) |h| {
                if (h.seconds[i]) |t| try w.print("{d:>10.3}", .{t}) else try w.writeAll("         -");
            }
            try w.writeByte('\n');
        }
        try w.writeAll("Echo ms   ");
        for ([_]basin.Heard{ r.reference.room, r.initial, r.wet, r.reference.ours }) |h| try w.print("{d:>10.2}", .{h.late});
        try w.writeByte('\n');
    }
};

pub fn fit(a: Alloc, x: []const Pair, rate: f32, metres: [3]f32) !Result {
    if (!(rate >= 22050 and rate <= 192000)) return error.InvalidRate;
    const frames: f32 = @floatFromInt(x.len);
    if (frames < rate * 0.2 or frames > rate * 60) return error.InvalidDuration;
    for (x) |pair| if (!(@abs(pair[0]) <= 16 and @abs(pair[1]) <= 16)) return error.InvalidResponse;
    var v: Settings = undefined;
    for (&v, params) |*to, p| to.* = p.initial;
    var dims: [3]f32 = undefined;
    inline for (.{ "ROOM W", "ROOM D", "ROOM H" }, metres, &dims) |name, m, *rounded| {
        const i = comptime key(name);
        if (!(m >= 2 and m * 10 <= @as(f32, @floatFromInt(params[i].max)))) return error.InvalidRoom;
        v[i] = @intFromFloat(@round(m * 10));
        rounded.* = @as(f32, @floatFromInt(v[i])) / 10;
    }
    const ref = try basin.fit(a, x, rate);
    var longest: f32 = 0;
    for (ref.room.seconds) |s| if (s) |t| {
        longest = @max(longest, t);
    };
    const n: usize = @intFromFloat(rate * @min(12, longest * 0.8 + 0.4));
    const initial = try measure(a, &v, rate, n);
    var result = Result{ .reference = ref, .initial = initial, .wet = initial, .values = v };
    var target: [3]f32 = undefined;
    inline for (.{ "LOW S", "MID S", "HIGH S" }, &target) |name, *t| t.* = @as(f32, @floatFromInt(ref.values[comptime basin.index(name)])) / 100;
    const match = try solver.solve(dims, target);
    v[key("WALLS")] = @intCast(match.room.wall);
    v[key("FLOOR")] = @intCast(match.room.floor);
    v[key("CEILING")] = @intCast(match.room.ceiling);
    v[key("DECAY")] = match.decay;
    for ([_]i32{ 45, ref.values[basin.index("EARLY")] }) |early| {
        v[key("EARLY")] = early;
        v[key("PRE MS")] = 0;
        const probe = try measure(a, &v, rate, @intFromFloat(rate * 0.4));
        v[key("PRE MS")] = @intFromFloat(std.math.clamp(@round(ref.room.late - probe.late), 0, 250));
        const wet = try measure(a, &v, rate, n);
        if (score(ref.room, wet) < score(ref.room, result.wet)) {
            result.wet = wet;
            result.values = v;
        }
    }
    if (!std.math.isFinite(score(ref.room, result.wet))) return error.IncompleteRender;
    return result;
}

test "Rev 2 validates the capture and exports a bounded, editable calibration" {
    const t = std.testing;
    const a = t.allocator;
    const rate = 24000;
    const dims = [3]f32{ 6, 8, 3 };
    const x = try a.alloc(Pair, rate);
    defer a.free(x);
    @memset(x, @splat(0));
    try t.expectError(error.InvalidDuration, fit(a, x[0..100], rate, dims));
    try t.expectError(error.InvalidRate, fit(a, x, 0, dims));
    try t.expectError(error.Silent, fit(a, x, rate, dims));
    x[0][1] = std.math.nan(f32);
    try t.expectError(error.InvalidResponse, fit(a, x, rate, dims));
    x[0] = @splat(1);
    var noise = @import("dsp.zig").Noise{ .state = 17 };
    for (x[240..], 0..) |*y, i| {
        const time = @as(f32, @floatFromInt(i)) / rate;
        y.* = @splat(noise.next() * 0.05 * @exp(-15 * time));
    }
    const r = try fit(a, x, rate, dims);
    try t.expect(score(r.reference.room, r.wet) < score(r.reference.room, r.initial));
    for (r.values, params) |v, p| try t.expect(v >= p.min and v <= p.max);
    var buf = std.Io.Writer.Allocating.init(a);
    defer buf.deinit();
    try r.preset(&buf.writer);
    try t.expect(std.mem.indexOf(u8, buf.written(), "\"kind\":\"rev\"") != null);
}
