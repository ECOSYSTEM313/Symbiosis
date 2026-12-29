//! Physical output only. The rack knows bus letters and volts. The callback
//! alone converts those to samples, after all audio and monitoring are done.
const std = @import("std");
const Cv = @import("cv.zig");
const Midi = @import("midi.zig");
const Engine = @import("../rack/engine.zig");
const sig = @import("../rack/signal.zig");
const Exchange = @import("../rack/exchange.zig").Exchange;
const Output = @This();
const Atomic = @import("wide").Value;

const Line = struct {
    channel: u8 = 0,
    low: f32 = 0,
    high: f32 = 0,
    zero: f32 = 0,
    scale: f32 = 0,
    fit: ?Cv.Oscillator.Fit = null,

    fn from(ch: u8, c: Cv.Calibration) Line {
        if (!c.valid()) return .{};
        const span: f32 = @floatFromInt(c.plus - c.minus);
        const center: f32 = @floatFromInt(c.plus + c.minus);
        return .{
            .channel = ch,
            .low = @as(f32, @floatFromInt(c.low)) / 1000,
            .high = @as(f32, @floatFromInt(c.high)) / 1000,
            .zero = -center / (2 * span),
            .scale = 1000 / span,
        };
    }
    fn sample(line: Line, volts: f32) f32 {
        if (!std.math.isFinite(volts)) return line.zero;
        return std.math.clamp(line.zero + std.math.clamp(volts, line.low, line.high) * line.scale, -1, 1);
    }
};
const Sweep = struct { bus: u3, input: u8, root: u7, id: u32, run: u32 };
const Progress = struct {
    id: u32 = 0,
    state: Cv.Oscillator.State = .idle,
    result: Cv.Oscillator.Fit = .{},
};
const Route = struct {
    generation: u32 = 0,
    channels: u32 = 0,
    lines: [8]Line = @splat(.{}),
    probe: ?Cv.Probe = null,
    tune: ?Sweep = null,
    deadline: u64 = 0,
};

routing: Exchange(Route) = .{ .slots = @splat(.{}) },
// Reverse direction. The UI accepts reports only for the current sweep.
progress: Exchange(Progress) = .{ .slots = @splat(.{}) },
/// Hold designated sockets silent even if a new audio route forces
/// disarming. Release them by unassigning the channel or closing the device.
reserved: Atomic(u64) = .init(0),
fault: Atomic(bool) = .init(false),
expired: Atomic(bool) = .init(false),
// Everything below belongs to the audio thread.
voltage: sig.Voltage = .{},
oscillator: Cv.Oscillator = .{},
samples: [sig.Sides.room]f32 = undefined,
remaining: u32 = 0,
last: [8]f32 = @splat(0),
fade: [8]u32 = @splat(0),

pub fn publish(o: *Output, cv: *const Cv, channels: u32) void {
    var route = Route{ .channels = channels, .generation = cv.generation };
    if (cv.tuning) |bus| {
        const ch = cv.channels[bus];
        route.tune = .{ .bus = bus, .input = cv.input, .root = cv.root, .id = cv.serial, .run = cv.rx_run };
        route.deadline = Midi.now() +| @as(u64, @intFromFloat(Midi.second() * 5));
        route.lines[bus] = Line.from(ch, cv.calibration[ch - 1]);
    } else if (cv.probe) |p| {
        route.probe = p;
        route.deadline = Midi.now() +| @as(u64, @intFromFloat(Midi.second() * 5));
        route.lines[p.bus].channel = cv.channels[p.bus];
    } else for (cv.channels, 0..) |ch, i| {
        if (ch > 0 and ch <= 64 and cv.armed >> @intCast(i) & 1 != 0) {
            route.lines[i] = Line.from(ch, cv.calibration[ch - 1]);
            route.lines[i].fit = cv.fits[ch - 1];
        }
    }
    o.routing.publish(if (cv.confirmed and (cv.armed != 0 or cv.probe != null or cv.tuning != null)) &route else &.{});
}

/// Before Engine.render. No extra buffer clearing in an ordinary song.
pub fn begin(o: *Output, sides: *sig.Sides, rate: f64) void {
    if (o.routing.take()) |route| {
        o.remaining = if (route.probe != null or route.tune != null) @intFromFloat(rate * 5) else 0;
        if (route.tune) |t| o.oscillator.start(@floatCast(rate), t.root);
        // Several edits can arrive in one buffer. Even a bus with the
        // same letter might now point at another jack or calibration.
        o.last = @splat(0);
        o.fade = @splat(0);
    }
    const r = o.routing.current();
    sides.calibration = null;
    sides.cv = null;
    if (r.channels == 0 or r.probe != null or o.fault.load(.acquire)) return;
    if (r.tune) |t| {
        if (!o.oscillator.state.done()) sides.calibration = .{ .channel = t.input - 1, .data = &o.samples };
    } else sides.cv = &o.voltage;
}
fn trip(o: *Output) void {
    o.fault.store(true, .release);
}

fn blank(reserved: u64, wide: usize, data: []f32) void {
    var mask = reserved;
    while (mask != 0) : (mask &= mask - 1) {
        var i: usize = @ctz(mask);
        if (i >= wide) break;
        while (i < data.len) : (i += wide) data[i] = 0;
    }
}

/// Refuse the whole group if one output has become an audio destination.
/// This also catches moving a direct output by automation mid-buffer.
pub fn insert(o: *Output, e: *const Engine, sides: *const sig.Sides, wide: usize, data: []f32) void {
    const r = o.routing.current();
    const reserved = o.reserved.load(.acquire);
    blank(reserved, wide, data);
    if (r.channels == 0 or o.fault.load(.acquire)) return;
    if (r.generation != e.cv_generation.load(.acquire) or wide != r.channels or wide > 64 or
        e.host != null or data.len != sides.frames * wide) return o.trip();
    var used: u64 = 0;
    for (r.lines) |line| {
        if (line.channel == 0) continue;
        if (line.channel < 3 or line.channel > wide) return o.trip();
        const channel = line.channel - 1;
        const mask = @as(u64, 1) << @intCast(channel);
        const pair = channel / 2;
        if (used & mask != 0 or sides.used >> @intCast(pair) & 1 != 0 or sides.main == pair or
            e.cue.load(.acquire) == pair) return o.trip();
        for (&e.room.pairs) |*dest| if (dest.load(.acquire) == pair) return o.trip();
        used |= mask;
    }
    // A route was withdrawn while the rack ran. Never write the old one.
    if (o.routing.waiting() or used & reserved != used) return;
    defer if (o.fault.load(.acquire) or o.routing.waiting() or r.generation != e.cv_generation.load(.acquire))
        blank(used, wide, data);
    if (r.tune) |t| {
        const detector = &o.oscillator;
        if (detector.state.done()) return;
        const tap = sides.calibration orelse return o.trip();
        const inlet = e.inlet orelse return o.trip();
        // The live callback and the simulated interface both supply host
        // ticks. Count the delay to the actual presentation of this block.
        const clock = e.time orelse return o.trip();
        const line = r.lines[t.bus];
        if (line.channel == 0 or tap.collected != sides.frames or inlet.cv_run.load(.acquire) != t.run or
            e.playing.load(.acquire) or o.remaining < sides.frames or @max(clock.now, clock.heard) >= r.deadline) return o.trip();
        o.remaining -= @intCast(sides.frames);
        const before = detector.state;
        for (tap.data[0..sides.frames], 0..) |v, i| {
            const volts = detector.step(v);
            if (detector.state.done()) break;
            data[i * wide + line.channel - 1] = line.sample(volts);
        }
        if (inlet.cv_run.load(.acquire) != t.run or e.playing.load(.acquire)) return o.trip();
        if (before != detector.state)
            o.progress.publish(&.{ .id = t.id, .state = detector.state, .result = detector.result });
        return;
    }
    const ramp: u32 = @max(1, @as(u32, @intFromFloat(e.rate * 0.003)));
    if (r.probe) |p| {
        if (e.playing.load(.acquire) or Midi.now() >= r.deadline) o.remaining = 0;
        const level: f32 = if (p.positive) 0.5 else -0.5;
        const duration: u32 = @intFromFloat(e.rate * 5);
        const ch = r.lines[p.bus].channel - 1;
        for (0..sides.frames) |i| {
            const weight = @min(ramp, o.remaining, duration - o.remaining);
            data[i * wide + ch] = level * @as(f32, @floatFromInt(weight)) / @as(f32, @floatFromInt(ramp));
            o.remaining -|= 1;
        }
        if (o.remaining == 0) o.expired.store(true, .release);
        return;
    }
    if (sides.cv != &o.voltage) return o.trip();
    for (r.lines, 0..) |line, bus| {
        if (line.channel == 0) continue;
        const mask = @as(u8, 1) << @intCast(bus);
        for (0..sides.frames) |i| {
            // Preserve pulse edges. Glide to calibrated zero only on loss
            // of the source, including transport stops within a callback.
            if (o.voltage.active[i] & mask != 0) {
                var volts = o.voltage.volts[bus][i];
                if (o.voltage.pitch[i] & mask != 0) {
                    if (line.fit) |fit| volts = fit.scale * volts + fit.offset;
                }
                o.last[bus] = line.sample(volts);
                o.fade[bus] = ramp;
            } else if (o.fade[bus] != 0) {
                o.last[bus] += (line.zero - o.last[bus]) / @as(f32, @floatFromInt(o.fade[bus]));
                o.fade[bus] -= 1;
            } else o.last[bus] = line.zero;
            data[i * wide + line.channel - 1] = o.last[bus];
        }
    }
}

/// A high-pass filter on every physical audio channel, followed by a hard
/// sample ceiling. These states are never fed the control voltage samples.
pub const Protection = struct {
    dc: [sig.pairs * 2]f32 = @splat(0),

    pub fn filter(p: *Protection, rate: f64, channels: usize, data: []f32) void {
        const alpha: f32 = @floatCast(1 - @exp(-2.0 * std.math.pi * 5.0 / rate));
        var i: usize = 0;
        while (i < data.len) : (i += channels) {
            for (data[i..][0..channels], p.dc[0..channels]) |*sample, *dc| {
                const ac = std.math.clamp(sample.*, -1, 1) - dc.*;
                dc.* += alpha * ac;
                sample.* = std.math.clamp(ac, -1, 1);
            }
        }
    }
};
