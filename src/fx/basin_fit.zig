//! Listens to the response of a real room and finds the settings of Great Basin that
//! come closest: how long each band lasts, when the tail comes, and how it builds up.
//!
//! How long a room lasts is read from its sound added up from the end, after Manfred
//! Schroeder, "New Method of Measuring Reverberation Time" (1965). The device itself is
//! played and measured in the same way, so that what it says is what it does.
const std = @import("std");
const d = @import("dsp.zig");
const Basin = @import("basin.zig");
const Pair = d.Pair;
const both = d.both;
const Alloc = std.mem.Allocator;
const params = Basin.info.params;

pub const bands = [_]f32{ 125, 250, 500, 1000, 2000, 4000, 8000 };
const Seconds = [bands.len]?f32;
/// Slices of the beginning, five milliseconds each.
const slices = 40;
const slice = 0.005;
pub const Values = [params.len]i32;

/// What there is to say about a response, without the sound that comes straight.
pub const Heard = struct {
    /// How long each band takes to fall by 60 dB, where that can be told.
    seconds: Seconds = @splat(null),
    /// The energy in each band in dB, against the mean of all.
    power: [bands.len]f32 = @splat(0),
    /// Milliseconds from the first sound to the first echo.
    late: f32 = 0,
    /// The energy up to the end of each slice, as a share of all.
    grows: [slices]f32 = @splat(0),
};
pub const Fit = struct {
    /// As they stand on the panel.
    values: Values,
    /// The room, and the device with these settings.
    room: Heard,
    ours: Heard,
    /// The largest difference in how long a band lasts, as a share.
    pub fn off(f: *const Fit) f32 {
        var worst: f32 = 0;
        for (f.room.seconds, f.ours.seconds) |a, b| if (a) |x| if (b) |y| {
            worst = @max(worst, @abs(y / x - 1));
        };
        return worst;
    }
    pub fn tell(f: *const Fit, w: *std.Io.Writer) !void {
        try w.writeAll("Great Basin:");
        for (params, f.values) |p, v| if (v != p.initial) try w.print("  {s} {d}", .{ p.name, @as(f32, @floatFromInt(v)) / std.math.pow(f32, 10, @floatFromInt(p.digits)) });
        try w.writeAll("\n     Hz   room s   ours s   an equalizer after it, dB\n");
        for (bands, f.room.seconds, f.ours.seconds, f.room.power, f.ours.power) |hz, a, b, p, q| {
            try w.print("{d:>7} ", .{hz});
            for ([_]?f32{ a, b }) |x| if (x) |v| try w.print("{d:>8.2} ", .{v}) else try w.writeAll("       - ");
            try w.print("{s}{d:>8.1}\n", .{ if (p < q) "  -" else "  +", @abs(p - q) });
        }
    }
};

/// Without `whole` only the beginning is looked at. In the sound of the device there is
/// nothing that comes straight.
pub fn hear(alloc: Alloc, x: []const Pair, rate: f32, straight: bool, whole: bool) !Heard {
    var out = Heard{};
    var top: f32 = 0;
    for (x) |v| top = @max(top, d.loudest(v));
    if (!(top > 1e-7) or !std.math.isFinite(top)) return error.Silent;
    var from: usize = 0;
    if (straight) {
        while (d.loudest(x[from]) < top * 0.1) from += 1;
        from = @min(x.len - 1, from + @as(usize, @intFromFloat(0.0025 * rate)));
    }
    const y = x[from..];
    const each: usize = @intFromFloat(slice * rate);
    // The first echo is the first millisecond that is not far below the loudest one.
    const short: usize = @max(1, @as(usize, @intFromFloat(0.001 * rate)));
    var loudest: f64 = 0;
    var i: usize = 0;
    while (i + short <= y.len) : (i += short) loudest = @max(loudest, energy(y[i..][0..short]));
    i = 0;
    while (i + short <= y.len and energy(y[i..][0..short]) < loudest * 0.02) i += short;
    out.late = @as(f32, @floatFromInt(i + if (straight) @as(usize, @intFromFloat(0.0025 * rate)) else 0)) * 1000 / rate;
    const all = energy(y[0..@min(y.len, slices * each)]);
    var sum: f64 = 0;
    for (&out.grows, 0..) |*g, k| {
        const a = @min(y.len, k * each);
        sum += energy(y[a..@min(y.len, a + each)]);
        g.* = @floatCast(sum / @max(all, 1e-20));
    }
    if (!whole) return out;
    const power = try alloc.alloc(f32, y.len);
    defer alloc.free(power);
    var mean: f32 = 0;
    for (bands, &out.seconds, &out.power) |hz, *s, *p| {
        if (hz > rate * 0.4) continue;
        const setup = d.Svf.Setup.init(.band, hz, 1.4, 0, rate);
        var one = d.Svf{};
        var two = d.Svf{};
        var total: f64 = 0;
        for (y, power) |v, *e| {
            const z = two.tick(&setup, one.tick(&setup, v));
            e.* = @reduce(.Add, z * z);
            total += e.*;
        }
        s.* = lasts(power, rate);
        p.* = @floatCast(10 * @log10(@max(total, 1e-20)));
        mean += p.* / bands.len;
    }
    for (&out.power) |*p| p.* -= mean;
    return out;
}
fn energy(x: []const Pair) f64 {
    var sum: f64 = 0;
    for (x) |v| sum += @reduce(.Add, v * v);
    return sum;
}
/// From -5 to -25 dB, or to -15 if there is no more of it.
fn lasts(power: []const f32, rate: f32) ?f32 {
    // Where a recording has nothing but its own noise, the room is over.
    const tenth = power.len / 10;
    if (tenth == 0) return null;
    var floor: f64 = 0;
    for (power[power.len - tenth ..]) |v| floor += v;
    floor /= @floatFromInt(tenth);
    const step: usize = @max(1, @as(usize, @intFromFloat(rate * 0.02)));
    var end = power.len;
    while (end > step) : (end -= step) {
        var sum: f64 = 0;
        for (power[end - step .. end]) |v| sum += v;
        if (sum / @as(f64, @floatFromInt(step)) > floor * 4) break;
    }
    if (end <= 2 * step) return null;
    var total: f64 = 0;
    for (power[0..end]) |v| total += v;
    if (total <= 0) return null;
    // The best line through the curve, in dB for each frame.
    for ([_]f64{ -25, -15 }) |lowest| {
        var left = total;
        var n: f64 = 0;
        var sx: f64 = 0;
        var sy: f64 = 0;
        var sxx: f64 = 0;
        var sxy: f64 = 0;
        var reached = false;
        for (power[0..end], 0..) |v, i| {
            if (i % 16 == 0) {
                const db = 10 * @log10(@max(left / total, 1e-20));
                if (db < lowest) {
                    reached = true;
                    break;
                }
                if (db <= -5) {
                    const t = @as(f64, @floatFromInt(i)) / rate;
                    n += 1;
                    sx += t;
                    sy += db;
                    sxx += t * t;
                    sxy += t * db;
                }
            }
            left -= v;
        }
        // The curve bends down where the sound was cut, so there has to be some left.
        if (!reached or n < 8 or 10 * @log10(@max(floor * @as(f64, @floatFromInt(end)) / total, 1e-20)) > lowest) continue;
        const slope = (n * sxy - sx * sy) / (n * sxx - sx * sx);
        if (slope >= 0) continue;
        return @floatCast(-60 / slope);
    }
    return null;
}

/// The device alone after one click.
fn play(alloc: Alloc, values: *const Values, rate: f32, frames: usize) ![]Pair {
    return render(Basin, alloc, values, rate, frames);
}

pub fn render(comptime Device: type, alloc: Alloc, values: *const [Device.info.params.len]i32, rate: f32, frames: usize) ![]Pair {
    var s = try Device.init(alloc, rate);
    defer s.deinit(alloc);
    const out = try alloc.alloc(Pair, frames);
    var v: [Device.info.params.len]f32 = undefined;
    for (&v, values) |*to, x| to.* = @floatFromInt(x);
    var clock = d.Clock{ .rate = rate };
    for (out, 0..) |*y, i| {
        if (i % 64 == 0) {
            clock.frames = @min(64, frames - i);
            s.begin(.{ .v = &v }, &clock);
        }
        y.* = s.tick(if (i == 0) both(1) else both(0), both(0), 0);
    }
    return out;
}
pub fn index(comptime name: []const u8) usize {
    inline for (params, 0..) |p, i| if (comptime std.mem.eql(u8, p.name, name)) return i;
    @compileError("no setting is called " ++ name);
}
fn put(values: *Values, i: usize, v: f32) void {
    values[i] = @intFromFloat(std.math.clamp(@round(v), @as(f32, @floatFromInt(params[i].min)), @as(f32, @floatFromInt(params[i].max))));
}
/// How far the panel is from what is wanted, in octaves of time, squared.
fn miss(values: *const Values, wanted: *const Seconds, rate: f32) f32 {
    var v: [params.len]f32 = undefined;
    for (&v, values) |*to, x| to.* = @floatFromInt(x);
    var sum: f32 = 0;
    for (bands, wanted) |hz, w| if (w) |t| {
        const x = @log2(Basin.lasts(&v, hz, rate) / t);
        sum += x * x;
    };
    return sum;
}
/// The five knobs for the decay, one after the other, in smaller and smaller steps.
fn decay(values: *Values, wanted: *const Seconds, rate: f32) void {
    const knobs = [_]usize{ index("LOW S"), index("MID S"), index("HIGH S"), index("LOW HZ"), index("HIGH HZ") };
    // No band is asked for much more than any was heard to do.
    var longest: f32 = 0;
    for (wanted) |w| if (w) |t| {
        longest = @max(longest, t);
    };
    var best = miss(values, wanted, rate);
    var step: f32 = 1.6;
    while (step > 1.004) {
        var better = false;
        for (knobs, 0..) |k, n| for ([_]f32{ step, 1 / step }) |by| {
            var next = values.*;
            put(&next, k, @as(f32, @floatFromInt(values[k])) * by);
            if (n < 3 and @as(f32, @floatFromInt(next[k])) > 150 * longest) continue;
            const now = miss(&next, wanted, rate);
            if (now < best * 0.9999) {
                best = now;
                values.* = next;
                better = true;
            }
        };
        if (!better) step = @sqrt(step);
    }
}
/// How differently two rooms build up.
fn differs(a: *const Heard, b: *const Heard) f32 {
    var sum: f32 = 0;
    for (a.grows, b.grows) |x, y| sum += (x - y) * (x - y);
    return sum / slices;
}

/// Takes a second or a few, not on the audio thread.
pub fn fit(alloc: Alloc, response: []const Pair, rate: f32) !Fit {
    const room = try hear(alloc, response, rate, true, true);
    var known: usize = 0;
    var longest: f32 = 0;
    for (room.seconds) |s| if (s) |t| {
        known += 1;
        longest = @max(longest, t);
    };
    if (known < 3) return error.NoDecay;
    var values: Values = undefined;
    for (&values, params) |*v, p| v.* = p.initial;
    put(&values, index("LOW CUT"), 20);
    put(&values, index("PRE MS"), room.late);
    for ([_]usize{ index("LOW S"), index("MID S"), index("HIGH S") }, [_]usize{ 1, 3, 5 }) |k, band| put(&values, k, 100 * (room.seconds[band] orelse longest));

    // First how it builds up, for which the beginning is enough.
    decay(&values, &room.seconds, rate);
    const start: usize = @intFromFloat(rate * (slices * slice + @min(0.25, room.late / 1000)));
    var best: f32 = std.math.inf(f32);
    for ([_][]const i32{ &.{ 10, 25, 40, 55, 70, 85, 100 }, &.{ -8, -4, 4, 8 } }, 0..) |sizes, pass| {
        const middle = values[index("SIZE")];
        for (sizes) |size| for ([_]i32{ 0, 20, 40, 70, 100 }) |early| {
            var next = values;
            put(&next, index("SIZE"), @floatFromInt(if (pass == 0) size else middle + size));
            put(&next, index("EARLY"), @floatFromInt(early));
            const sound = try play(alloc, &next, rate, start);
            defer alloc.free(sound);
            // Both from the same moment on: after the sound that comes straight.
            const now = differs(&room, &(hear(alloc, sound[@intFromFloat(0.0025 * rate)..], rate, false, false) catch continue));
            if (now < best) {
                best = now;
                values = next;
            }
        };
    }
    // Then how long it lasts, corrected by what the device really does.
    const whole: usize = @intFromFloat(rate * @min(12, longest * 0.8 + 0.4));
    var wanted = room.seconds;
    var out: ?Fit = null;
    for (0..4) |_| {
        decay(&values, &wanted, rate);
        const sound = try play(alloc, &values, rate, whole);
        defer alloc.free(sound);
        const ours = try hear(alloc, sound, rate, false, true);
        const now = Fit{ .values = values, .room = room, .ours = ours };
        if (out == null or now.off() < out.?.off()) out = now;
        for (&wanted, room.seconds, ours.seconds) |*w, a, b| if (a) |x| if (b) |y| {
            w.* = w.*.? * x / y;
        };
    }
    return out.?;
}

const Fossil = @import("fossil.zig");
test "Great Basin lasts as long as a room that it has listened to, in every band" {
    const alloc = std.testing.allocator;
    const rate = 48000;
    // The last one is noise in bands, each with an end of its own, as large rooms have it.
    const falls = [bands.len]f32{ 3.0, 2.6, 2.1, 1.7, 1.3, 0.9, 0.6 };
    for ([_]?usize{ 0, 1, 2, 5, null }, [_]f32{ 0.12, 0.06, 0.06, 0.05, 0.12 }) |space, most| {
        const shape = Fossil.Shape{ .space = space orelse 0 };
        const n = if (space == null) 3 * rate else shape.frames(null, rate)[0];
        const x = try alloc.alloc(Pair, n);
        defer alloc.free(x);
        var noise = d.Noise{ .state = 7 };
        if (space == null) {
            @memset(x, both(0));
            for (bands, falls) |hz, seconds| {
                const setup = d.Svf.Setup.init(.band, hz, 1.4, 0, rate);
                var one = d.Svf{};
                var two = d.Svf{};
                for (x, 0..) |*y, i| {
                    const t = @as(f32, @floatFromInt(i)) / rate;
                    y.* += two.tick(&setup, one.tick(&setup, noise.pair())) * both(0.05 * @exp(-3 * std.math.ln10 * t / seconds));
                }
            }
        } else for (x, 0..) |*y, i| y.* = shape.at(null, i, rate);
        // The sound itself, and what a microphone adds.
        x[0] += both(1);
        for (x) |*y| y.* += noise.pair() * both(1e-6);
        const f = try fit(alloc, x, rate);
        errdefer {
            std.debug.print("{s}: off by {d:.1} % at the worst\n", .{ if (space) |k| Fossil.spaces[k].name else "Falls", f.off() * 100 });
            for (bands, f.room.seconds, f.ours.seconds) |hz, a, b| std.debug.print("  {d} Hz: {?d:.2} s, ours {?d:.2} s\n", .{ hz, a, b });
        }
        for (f.room.seconds) |s| try std.testing.expect(s != null);
        if (space == null) for (f.room.seconds, falls) |a, b| try std.testing.expect(@abs(a.? / b - 1) < 0.15);
        try std.testing.expect(f.off() < most);
        if (shows) {
            var buf: [2048]u8 = undefined;
            var w = std.Io.Writer.fixed(&buf);
            try f.tell(&w);
            std.debug.print("{s}", .{w.buffered()});
        }
    }
}
/// For whoever works on this.
const shows = false;
