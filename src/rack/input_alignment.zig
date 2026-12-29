//! Relative timing for a merged input. Split one broadband source to a
//! reference jack on each member. Capture the raw streams once, before any
//! corrections, and compare them on the main thread. This measures neither
//! the output path nor absolute round-trip latency. The only correction we
//! can apply in real time is to hold earlier channels back for the last one.
const std = @import("std");
const Exchange = @import("exchange.zig").Exchange;
const Fourier = @import("starling").tone.Fourier;
const channels = @import("signal.zig").inputs;
const Atomic = @import("wide").Value;
const Self = @This();

pub const max_delay = 2048;
const members = 8;
const window = 8192;
const fade = 128;
const Delays = [members]u16;
const Plan = struct {
    generation: u64 = 0,
    count: usize = 0,
    // Half-open ranges. All channels of a device move together.
    edges: [members + 1]u16 = @splat(0),
    delay: Delays = @splat(0),
    ref: [members]u16 = @splat(0),
    request: u64 = 0,
};

// Main thread.
wish: Plan = .{},
ticket: u64 = 0,
started: u64 = 0,
work: Analysis = undefined,

// Single producer and consumer in each direction. Once completion for a
// ticket is published the callback never touches those samples again until
// the UI asks for a different ticket. Cancel needn't wait for an in-flight
// buffer. An old completion can't satisfy a new request.
plans: Exchange(Plan) = .{ .slots = @splat(.{}) },
breaks: Atomic(u64) = .init(0),
complete: Atomic(u64) = .init(0),
samples: [members][window]f32 = @splat(@splat(0)),

// Input callback only.
request: u64 = 0,
filled: usize = 0,
generation: u64 = 0,
run: ?u32 = null,
expected: u64 = 0,
history: [max_delay + 1][channels]f32 = @splat(@splat(0)),
head: usize = 0,
valid: usize = 0,
old: Delays = @splat(0),
target: Delays = @splat(0),
longest: usize = 0,
changing: usize = 0,

/// Main thread. Frame counts are in the aggregate's native sample rate.
/// Changing the layout or correction cancels a pending measurement.
pub fn configure(x: *Self, widths: []const u16, delays: []const u16) error{InvalidLayout}!void {
    if (widths.len < 2 or widths.len > members or widths.len != delays.len) return error.InvalidLayout;
    var p: Plan = .{ .count = widths.len, .generation = x.wish.generation };
    for (widths, delays, 0..) |width, delay, i| {
        if (width == 0 or width > channels - p.edges[i] or delay > max_delay) return error.InvalidLayout;
        p.edges[i + 1] = p.edges[i] + width;
        p.delay[i] = delay;
    }
    if (!std.mem.eql(u16, &p.edges, &x.wish.edges)) {
        p.generation +%= 1;
    } else if (std.mem.eql(u16, &p.delay, &x.wish.delay)) return;
    x.wish = p;
    x.plans.publish(&x.wish);
}

/// Main thread. Clear when leaving an aggregate, even if the next one
/// might have the same widths. No samples will carry over.
pub fn clear(x: *Self) void {
    x.wish = .{ .generation = x.wish.generation +% 1 };
    x.plans.publish(&x.wish);
}

/// Main thread. One local, one-based input per member, already receiving
/// identical sound. The first 8192 hardware frames after arm are measured.
pub fn arm(x: *Self, refs: []const u16) error{ Busy, InvalidReference }!void {
    if (x.wish.request != 0) return error.Busy;
    if (refs.len < 2 or refs.len != x.wish.count) return error.InvalidReference;
    for (refs, 0..) |local, i| {
        const start = x.wish.edges[i];
        if (local == 0 or local > x.wish.edges[i + 1] - start) return error.InvalidReference;
        x.wish.ref[i] = start + local - 1;
    }
    x.started = x.breaks.load(.acquire);
    x.ticket = @max(1, x.ticket +% 1);
    x.wish.request = x.ticket;
    x.plans.publish(&x.wish);
}

pub fn cancel(x: *Self) void {
    if (x.wish.request == 0) return;
    x.wish.request = 0;
    x.plans.publish(&x.wish);
}

/// Main thread. Null while gathering sound. A result, including an error,
/// is delivered once. Pass successful values to configure to apply them.
pub fn poll(x: *Self) error{ Idle, Interrupted, WeakSignal, Ambiguous, OutOfRange }!?Delays {
    if (x.wish.request == 0) return error.Idle;
    if (x.breaks.load(.acquire) != x.started) {
        x.cancel();
        return error.Interrupted;
    }
    if (x.complete.load(.acquire) != x.wish.request) return null;
    defer x.cancel();
    const delays = try x.work.measure(x.samples[0..x.wish.count]);
    if (x.breaks.load(.acquire) != x.started) return error.Interrupted;
    return delays;
}

/// Input callback. Only the chosen raw channels are copied for calibration.
/// Return whether adjust is needed for this buffer.
pub fn begin(x: *Self, run: u32, count: usize, heard: u64, ticks: f64, raw: []const f32, stride: usize) bool {
    const p = x.plans.take() orelse x.plans.current();
    if (p.count == 0) {
        x.run = null;
        return false;
    }
    const bad = count != p.edges[p.count] or stride < count;
    const gap: i64 = @bitCast(heard -% x.expected);
    const interrupted = bad or (x.run != null and (x.run != run or @as(f64, @floatFromInt(@abs(gap))) > 96 * ticks));
    if (interrupted) _ = x.breaks.fetchAdd(1, .release);
    if (bad) {
        x.run = null;
        return false;
    }
    const frames = raw.len / stride;
    x.expected = heard +% @as(u64, @intFromFloat(@round(@as(f64, @floatFromInt(frames)) * ticks)));
    if (interrupted or x.run == null or p.generation != x.generation) {
        x.valid = 0;
        x.changing = 0;
        x.generation = p.generation;
    } else if (!std.mem.eql(u16, &p.delay, &x.target)) {
        x.old = x.target;
        x.changing = fade;
    }
    x.target = p.delay;
    x.longest = @reduce(.Max, @as(@Vector(members, u16), x.target));
    x.run = run;
    if (p.request != 0) {
        if (x.request != p.request) {
            x.request = p.request;
            x.filled = 0;
        }
        if (x.filled < window) {
            const n = @min(window - x.filled, frames);
            for (p.ref[0..p.count], 0..) |ref, k| {
                for (0..n) |i| x.samples[k][x.filled + i] = raw[i * stride + ref];
            }
            x.filled += n;
            if (x.filled == window) x.complete.store(p.request, .release);
        }
    }
    if (x.longest != 0 or x.changing != 0) return true;
    x.valid = 0;
    return false;
}

/// Input callback, once per sanitized input frame before it becomes public.
/// On a live adjustment keep playing the old positions until enough history
/// exists for the new ones, then crossfade. A new device starts from silence.
pub fn adjust(x: *Self, frame: *[channels]f32) void {
    const p = x.plans.current();
    const width = p.edges[p.count];
    @memcpy(x.history[x.head][0..width], frame[0..width]);
    const mix = x.changing != 0 and x.valid >= x.longest;
    for (0..p.count) |k| {
        const direct = x.changing == 0 or mix;
        const delay = if (direct) x.target[k] else x.old[k];
        if (delay == 0 and !mix) continue;
        const lo = p.edges[k];
        const hi = p.edges[k + 1];
        const to = frame[lo..hi];
        if (delay > x.valid) {
            @memset(to, 0);
            continue;
        }
        const y = x.past(delay)[lo..hi];
        if (!mix or x.old[k] == delay) {
            @memcpy(to, y);
        } else {
            const t = @as(f32, @floatFromInt(x.changing)) / fade;
            const a = x.past(x.old[k])[lo..hi];
            for (to, a, y) |*v, old, new| v.* = if (x.old[k] <= x.valid) old * t + new * (1 - t) else new * (1 - t);
        }
    }
    if (mix) x.changing -= 1;
    x.head = (x.head + 1) % x.history.len;
    x.valid = @min(max_delay, x.valid + 1);
}
fn past(x: *const Self, delay: usize) *const [channels]f32 {
    return &x.history[(x.head + x.history.len - delay) % x.history.len];
}

// Main thread. Padding to twice the recording length gives linear rather
// than circular correlation. Normalize each lag by the energy in the overlap.
const Analysis = struct {
    const size = 2 * window;
    const Wave = struct {
        re: [size]f32,
        im: [size]f32,
        energy: [window + 1]f64,

        fn load(w: *Wave, signal: *const [window]f32, fft: *const Fourier(size)) !void {
            // Difference of two adjacent pairs suppresses DC and frequencies
            // close to Nyquist, where converters often differ the most.
            @memset(&w.re, 0);
            @memset(&w.im, 0);
            w.energy[0] = 0;
            for (signal, 0..) |v, i| {
                if (!std.math.isFinite(v) or @abs(v) > 8) return error.WeakSignal;
                if (i >= 3) w.re[i] = v + signal[i - 1] - signal[i - 2] - signal[i - 3];
                const a: f64 = w.re[i];
                w.energy[i + 1] = w.energy[i] + a * a;
            }
            if (w.energy[window] < 1e-8 * window) return error.WeakSignal;
            fft.run(&w.re, &w.im);
        }
    };
    fft: Fourier(size),
    reference: Wave,
    other: Wave,
    scores: [window + 1]f32,

    fn measure(x: *Analysis, data: []const [window]f32) !Delays {
        x.fft.init();
        try x.reference.load(&data[0], &x.fft);
        var lag: [members]i32 = @splat(0);
        var latest: i32 = 0;
        for (data[1..], 1..) |*signal, k| {
            try x.other.load(signal, &x.fft);
            lag[k] = try x.offset();
            latest = @max(latest, lag[k]);
        }
        var delays: Delays = @splat(0);
        for (lag[0..data.len], 0..) |v, k| {
            if (latest - v > max_delay) return error.OutOfRange;
            delays[k] = @intCast(latest - v);
        }
        return delays;
    }

    fn offset(x: *Analysis) !i32 {
        const a = &x.reference;
        const b = &x.other;
        // The real part of FFT(A * conj(B)) / size at +d is the dot
        // product of a[n] with b[n+d]. Polarity needn't match.
        for (&a.re, &a.im, &b.re, &b.im) |ar, ai, *br, *bi| {
            const real = ar * br.* + ai * bi.*;
            bi.* = ai * br.* - ar * bi.*;
            br.* = real;
        }
        x.fft.run(&b.re, &b.im);
        const center = window / 2;
        var best: usize = 0;
        for (&x.scores, 0..) |*score, i| {
            const left = center -| i;
            const right = i -| center;
            const ea = a.energy[window - right] - a.energy[left];
            const eb = b.energy[window - left] - b.energy[right];
            // Avoid accepting a chance match of small tails.
            score.* = if (ea < a.energy[window] * 0.45 or eb < b.energy[window] * 0.45)
                0
            else
                @floatCast(@abs(b.re[(size + i - center) % size]) / (size * @sqrt(ea * eb)));
            if (score.* > x.scores[best]) best = i;
        }
        if (x.scores[best] < 0.80) return error.Ambiguous;
        // A second, similarly plausible lag is typical of a steady tone.
        for (&x.scores, 0..) |score, i| {
            if ((i + 4 < best or i > best + 4) and score >= 0.9 * x.scores[best]) return error.Ambiguous;
        }
        const delta = @as(i32, @intCast(best)) - center;
        if (@abs(delta) > max_delay) return error.OutOfRange;
        return delta;
    }
};

fn fixture() !*Self {
    const x = try std.testing.allocator.create(Self);
    x.* = .{};
    return x;
}

test "input alignment captures local references before correction and measures eight independent paths in device frames" {
    const x = try fixture();
    defer std.testing.allocator.destroy(x);
    const widths = [_]u16{ 1, 3, 8, 1, 2, 4, 6, 5 };
    const refs = [_]u16{ 1, 2, 8, 1, 1, 3, 2, 4 };
    const known = [_]usize{ 1021, 0, 1, 2048, 500, 893, 1775, 2047 };
    const want = [_]u16{ 1027, 2048, 2047, 0, 1548, 1155, 273, 1 };
    try x.configure(&widths, &.{ 40, 30, 20, 10, 70, 0, 40, 50 });
    try x.arm(&refs);
    try std.testing.expectError(error.Busy, x.arm(&refs));
    var random: std.Random.DefaultPrng = .init(4);
    var signal: [window + max_delay]f32 = undefined;
    for (&signal) |*v| v.* = random.random().float(f32) - 0.5;
    var data: [139 * 30]f32 = undefined;
    var frame: [channels]f32 = undefined;
    var from: usize = 0;
    while (from < window) : (from += 139) {
        try std.testing.expect(try x.poll() == null);
        for (&data) |*v| v.* = random.random().float(f32) - 0.5;
        for (0..139) |i| {
            var offset: usize = i * 30;
            for (widths, refs, known, 0..) |w, c, t, k| {
                const gain: f32 = if (k % 2 == 0) 0.78 else -0.23;
                const at = offset + c - 1;
                data[at] = 0.01 + gain * signal[(from + i + max_delay - t) % signal.len] + 0.002 * data[at];
                offset += w;
            }
        }
        try std.testing.expect(x.begin(1, 30, from, 1, &data, 30));
        for (0..139) |i| {
            @memcpy(frame[0..30], data[30 * i ..][0..30]);
            x.adjust(&frame);
        }
    }
    try std.testing.expectEqual(want, (try x.poll()).?);
    try std.testing.expectError(error.Idle, x.poll());
}

test "input alignment rejects silence, a repeated tone, unrelated noise, excessive spread and invalid samples" {
    const x = try fixture();
    defer std.testing.allocator.destroy(x);
    try x.configure(&.{ 1, 1 }, &.{ 0, 0 });
    var data: [window * 2]f32 = @splat(0);
    var random: std.Random.DefaultPrng = .init(1);
    for (0..5) |case| {
        for (0..window) |i| switch (case) {
            0 => {},
            1 => {
                data[2 * i] = @sin(@as(f32, @floatFromInt(i)) * 0.14);
                data[2 * i + 1] = data[2 * i];
            },
            2 => {
                data[2 * i] = random.random().float(f32);
                data[2 * i + 1] = random.random().float(f32);
            },
            3 => data[2 * i + 1] = if (i > max_delay) data[2 * (i - max_delay - 1)] else 0,
            else => data[2 * i] = std.math.inf(f32),
        };
        try x.arm(&.{ 1, 1 });
        _ = x.begin(1, 2, window * case, 1, &data, 2);
        const err: anyerror = switch (case) {
            1, 2 => error.Ambiguous,
            3 => error.OutOfRange,
            else => error.WeakSignal,
        };
        try std.testing.expectError(err, x.poll());
        try std.testing.expectError(error.Idle, x.poll());
    }
    // Both independently valid offsets can still require too much delay.
    var three: [window * 3]f32 = @splat(0);
    three[3 * 3000] = 0.5;
    three[3 * 1800 + 1] = 0.5;
    three[3 * 4200 + 2] = 0.5;
    try x.configure(&.{ 1, 1, 1 }, &.{ 0, 0, 0 });
    try x.arm(&.{ 1, 1, 1 });
    _ = x.begin(1, 3, 5 * window, 1, &three, 3);
    try std.testing.expectError(error.OutOfRange, x.poll());
}

test "input alignment cancels cleanly and invalidates a capture across a run, format or timing change" {
    const x = try fixture();
    defer std.testing.allocator.destroy(x);
    const invalid = error.InvalidLayout;
    try std.testing.expectError(invalid, x.configure(&.{2}, &.{0}));
    try std.testing.expectError(invalid, x.configure(&.{ 0, 1 }, &.{ 0, 0 }));
    try std.testing.expectError(invalid, x.configure(&.{ 256, 1 }, &.{ 0, 0 }));
    try std.testing.expectError(invalid, x.configure(&.{ 1, 1 }, &.{ 0, max_delay + 1 }));
    try std.testing.expectError(invalid, x.configure(&.{ 1, 1 }, &.{0}));
    try x.configure(&.{ 2, 1 }, &.{ 0, 5 });
    try std.testing.expectError(error.InvalidReference, x.arm(&.{ 1, 2 }));
    try std.testing.expectError(error.InvalidReference, x.arm(&.{ 0, 1 }));
    try std.testing.expectError(error.InvalidReference, x.arm(&.{1}));
    const raw = [_]f32{ 0, 1, 2 };
    try x.arm(&.{ 1, 1 });
    _ = x.begin(1, 3, 0, 1, &raw, 3);
    try std.testing.expect(try x.poll() == null);
    x.cancel();
    try std.testing.expectError(error.Idle, x.poll());
    try x.arm(&.{ 2, 1 });
    _ = x.begin(1, 3, 1, 1, &raw, 3);
    try std.testing.expectEqual(1, x.filled);
    _ = x.begin(2, 3, 2, 1, &raw, 3);
    try std.testing.expectError(error.Interrupted, x.poll());
    try x.arm(&.{ 2, 1 });
    try std.testing.expect(!x.begin(2, 2, 3, 1, &.{ 0, 1 }, 2));
    try std.testing.expectError(error.Interrupted, x.poll());
    try x.arm(&.{ 2, 1 });
    _ = x.begin(2, 3, 4, 1, &raw, 3);
    _ = x.begin(2, 3, 1_000, 1, &raw, 3);
    try std.testing.expectError(error.Interrupted, x.poll());
    x.clear();
    try std.testing.expect(!x.begin(2, 3, 1_001, 1, &raw, 3));
    try std.testing.expectError(error.InvalidReference, x.arm(&.{ 1, 1 }));
}

test "input alignment holds all channels in each bank through ring wrap and never borrows another run's samples" {
    const x = try fixture();
    defer std.testing.allocator.destroy(x);
    try x.configure(&.{ 5, 2, 249 }, &.{ 9, 0, max_delay });
    var frame: [channels]f32 = undefined;
    for (0..3 * max_delay) |i| {
        for (&frame, 0..) |*v, j| v.* = @floatFromInt(1 + i * channels + j);
        try std.testing.expect(x.begin(1, channels, i, 1, &frame, channels));
        x.adjust(&frame);
        for (frame, 0..) |v, j| {
            const shift: usize = if (j < 5) 9 else if (j < 7) 0 else max_delay;
            const wanted: f32 = if (i < shift) 0 else @floatFromInt(1 + (i - shift) * channels + j);
            try std.testing.expectEqual(wanted, v);
        }
    }
    frame = @splat(1);
    try std.testing.expect(x.begin(2, channels, 0, 1, &frame, channels));
    x.adjust(&frame);
    try std.testing.expect(frame[0] == 0 and frame[5] == 1 and frame[255] == 0);
    x.clear();
    try x.configure(&.{ 5, 2, 249 }, &.{ 9, 0, max_delay });
    frame = @splat(1);
    try std.testing.expect(x.begin(2, channels, 1, 1, &frame, channels));
    x.adjust(&frame);
    try std.testing.expect(frame[0] == 0 and frame[5] == 1 and frame[255] == 0);
}

test "input alignment changing compensation during capture crossfades only after history is available" {
    const x = try fixture();
    defer std.testing.allocator.destroy(x);
    try x.configure(&.{ 1, 1 }, &.{ 0, 0 });
    var frame: [channels]f32 = @splat(0);
    try std.testing.expect(!x.begin(1, 2, 0, 1, frame[0..2], 2));
    try x.configure(&.{ 1, 1 }, &.{ 33, 0 });
    for (1..250) |i| {
        frame[0] = @floatFromInt(i);
        frame[1] = -1;
        try std.testing.expect(x.begin(1, 2, i, 1, frame[0..2], 2));
        x.adjust(&frame);
        const dry: f32 = @floatFromInt(i);
        const wet: f32 = @floatFromInt(@min(fade, i -| 34));
        try std.testing.expectApproxEqAbs(dry - 33 * wet / fade, frame[0], 1e-5);
        try std.testing.expectEqual(-1, frame[1]);
    }
}
