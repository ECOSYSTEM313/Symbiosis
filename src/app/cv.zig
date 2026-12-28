//! Hardware preferences and manual verification. Only the bus letters live in
//! a song. The physical route is local, and its permission lasts one session.
const std = @import("std");
const Hardware = @import("hardware.zig");
const Interface = @import("interface.zig");
const Session = @import("session.zig");
const Cv = @This();

pub const Oscillator = @import("oscillator.zig");
pub const Field = enum { minus, plus, low, high };
pub const Calibration = struct {
    // Measured mV at -0.5 and +0.5 digital full scale.
    minus: i32 = 0,
    plus: i32 = 0,
    low: i32 = -5000,
    high: i32 = 5000,

    pub fn valid(c: Calibration) bool {
        if (c.minus < -6000 or c.minus > -250 or c.plus < 250 or c.plus > 6000) return false;
        // Reject large offsets, including two readings with reversed polarity.
        const span = c.plus - c.minus;
        const twice = c.plus + c.minus;
        if (@abs(twice) > 200 or @abs(twice) * 10 > span) return false;
        if (c.low > 0 or c.high < 0 or c.low >= c.high or c.low < -10000 or c.high > 10000) return false;
        return 2 * c.low >= twice - 2 * span and 2 * c.high <= twice + 2 * span;
    }
};
pub const Probe = struct { bus: u3, positive: bool };
pub const Action = union(enum) {
    bind,
    confirm,
    clear,
    channel: struct { bus: u3, by: i32 },
    adjust: struct { bus: u3, field: Field, by: i32 },
    probe: Probe,
    arm: u3,
    receive,
    input: i32,
    root: i32,
    tune: u3,
    apply: u3,
    discard,
    forget: u3,
};

uid: Hardware.Uid = .{},
channels: [8]u8 = @splat(0),
calibration: [64]Calibration = @splat(.{}),
confirmed: bool = false,
armed: u8 = 0,
probe: ?Probe = null,
generation: u32 = 0,
receiving: bool = false,
rx_generation: u32 = 0,
rx_id: u32 = 0,
rx_rate: f64 = 0,
rx_count: u32 = 0,
rx_run: u32 = 0,
input: u8 = 1,
root: u7 = 60,
serial: u32 = 0,
tuning: ?u3 = null,
state: Oscillator.State = .idle,
result: ?Oscillator.Fit = null,
tuned_bus: u3 = 0,
fits: [64]?Oscillator.Fit = @splat(null),

pub const Profile = struct {
    uid: []const u8,
    channels: [8]u8,
    calibration: [64]Calibration,
    fits: [64]?Oscillator.Fit = @splat(null),
};
pub fn profile(c: *const Cv) ?Profile {
    if (c.uid.len == 0) return null;
    return .{ .uid = c.uid.text(), .channels = c.channels, .calibration = c.calibration, .fits = c.fits };
}
pub fn restore(p: Profile) Cv {
    var c = Cv{ .uid = .from(p.uid) };
    if (c.uid.len == 0) return .{};
    for (p.channels, 0..) |ch, k| {
        if (ch >= 3 and ch <= 64 and std.mem.findScalar(u8, c.channels[0..k], ch) == null) c.channels[k] = ch;
    }
    for (p.calibration, &c.calibration) |value, *to| {
        if (value.minus >= -6000 and value.minus <= 0 and value.plus >= 0 and value.plus <= 6000 and
            value.low >= -10000 and value.low <= 0 and value.high >= 0 and value.high <= 10000) to.* = value;
    }
    for (p.fits, 0..) |fit, index| {
        if (index >= 2 and c.calibration[index].valid() and fit != null and fit.?.valid())
            c.fits[index] = fit;
    }
    return c;
}
fn resetTune(c: *Cv) void {
    c.result = null;
    c.state = .idle;
    c.tuning = null;
}
pub fn stopInput(x: *Interface) void {
    if (x.input) |i| i.inlet.cv_run.store(0, .release);
    x.cv.receiving = false;
    x.cv.rx_run = 0;
    if (x.cv.tuning != null) off(x) else x.cv.resetTune();
}
pub fn off(x: *Interface) void {
    x.cv.resetTune();
    x.cv.armed = 0;
    x.cv.confirmed = false;
    x.cv.probe = null;
    x.audio.cv.routing.publish(&.{});
}
fn publish(x: *Interface) void {
    x.audio.cv.publish(&x.cv, x.audio.channels);
}
fn bit(bus: u3) u8 {
    return @as(u8, 1) << bus;
}
fn permitted(d: *const Hardware.Device, channel: u8) bool {
    return channel >= 3 and channel <= @min(64, d.outs) and d.permitted >> @intCast(channel - 1) & 1 != 0;
}
fn available(x: *Interface, s: *const Session, ch: u8) bool {
    if (!permitted(&(x.now orelse return false), ch)) return false;
    const pair = (ch - 1) / 2;
    if (x.wish.main == pair or x.wish.cue == pair) return false;
    for (&s.engine.room.pairs) |*p| if (p.load(.acquire) == pair) return false;
    for (s.patch.modules.items) |m| if (m.kind == .outward and m.get(0) == pair) return false;
    return true;
}
fn choose(c: *Cv, d: *const Hardware.Device, bus: u3, by: i32) void {
    var options: [63]u8 = undefined;
    options[0] = 0;
    var n: usize = 1;
    for (3..@min(64, d.outs) + 1) |i| {
        const ch: u8 = @intCast(i);
        if (!permitted(d, ch)) continue;
        if (std.mem.findScalar(u8, &c.channels, ch)) |other| if (other != bus) continue;
        options[n] = ch;
        n += 1;
    }
    const at: i64 = @intCast(std.mem.findScalar(u8, options[0..n], c.channels[bus]) orelse 0);
    c.channels[bus] = options[@intCast(@mod(at + by, @as(i64, @intCast(n))))];
}
const changed = "CV off. Recheck the output device, channel routing and rate, then verify the DC lines again.";
const select = "Choose a bus and a dedicated line output from 3 onwards.";
const busy = "This pair carries audio. Move the master, click, cues or Audio out first.";
const verify = "Verify DC coupling and disconnect all speakers and headphones from the selected outputs first.";

/// Also called by the interface poller after it refreshes the device list.
pub fn allowed(x: *const Interface, d: *const Hardware.Device) bool {
    const now = x.now orelse return false;
    const usual = x.system.usual(.out);
    const alerts = x.system.alerts();
    return d.cvCapable() and d.id == now.id and d.outs == now.outs and d.uid.is(&now.uid) and
        d.transport == now.transport and d.permitted == now.permitted and d.uid.is(&x.wish.uid[1]) and
        d.rate == x.audio.rate and d.rate == now.rate and x.audio.channels == d.outs and x.audio.device == d.id and
        usual != 0 and alerts != 0 and d.id != usual and d.id != alerts;
}

fn namedInput(x: *const Interface) ?*const Hardware.Device {
    const d = x.listener() orelse return null;
    if (!d.cvInput() or !d.uid.is(&x.wish.uid[0])) return null;
    return d;
}
fn followInput(x: *Interface) bool {
    const c = &x.cv;
    const e = x.audio.engine orelse return false;
    const i = x.input orelse return false;
    const d = namedInput(x) orelse return false;
    if (c.rx_generation != e.cv_generation.load(.acquire) or d.id != c.rx_id or
        d.ins != c.rx_count or d.rate != c.rx_rate or i.away or i.wish != d.id or e.inlet != &i.inlet) return false;
    switch (i.state) {
        .off, .asking, .starting => return c.rx_run == 0,
        .open => {
            if (!i.running or i.setup.device != d.id or i.setup.count != d.ins or i.setup.rate != d.rate or
                (c.rx_run != 0 and c.rx_run != i.runs)) return false;
            if (c.rx_run == 0) {
                c.rx_run = i.runs;
                i.inlet.cv_run.store(i.runs, .release);
            }
            return i.inlet.cv_run.load(.acquire) == i.runs;
        },
        else => return false,
    }
}
pub fn tick(x: *Interface) bool {
    const c = &x.cv;
    const was = .{ c.receiving, c.rx_run };
    if (c.receiving and !followInput(x)) stopInput(x);
    const input_changed = was[0] != c.receiving or was[1] != c.rx_run;
    if (!c.confirmed) return input_changed;
    const driver = &x.audio.cv;
    if (driver.fault.load(.acquire) or x.audio.engine == null or x.audio.engine.?.cv_generation.load(.acquire) != c.generation) {
        off(x);
        return true;
    }
    if (c.probe != null and driver.expired.load(.acquire)) {
        c.probe = null;
        publish(x);
        return true;
    }
    if (c.tuning != null) {
        if (driver.progress.take()) |report| {
            if (report.id != c.serial) return input_changed;
            c.state = report.state;
            if (c.state.done()) {
                c.tuned_bus = c.tuning.?;
                c.tuning = null;
                if (c.state == .success and report.result.valid()) c.result = report.result;
                publish(x);
            }
            return true;
        }
    }
    return input_changed;
}

pub fn action(x: *Interface, s: *Session, a: Action) ?[]const u8 {
    const c = &x.cv;
    if (a == .clear) {
        off(x);
        return "All CV outputs off.";
    }
    if (a == .receive and c.receiving) {
        stopInput(x);
        return "CV input disabled.";
    }
    if (a == .discard) {
        const active = c.tuning != null;
        c.resetTune();
        if (active) publish(x);
        return "Tuning cancelled. Previous pitch correction kept.";
    }
    if (c.tuning != null) return "Stop the sweep with ALL OFF first.";
    if (a == .arm and c.armed & bit(a.arm) != 0) {
        c.armed &= ~bit(a.arm);
        publish(x);
        return "CV output disarmed.";
    }
    if (c.probe != null) {
        c.probe = null;
        publish(x);
        if (a == .probe) return "Test ended. Check the meter connection before the next test.";
    }
    if (s.engine.playing.load(.acquire) or s.recording()) return "Stop playback and recording before setting up CV.";
    if (a == .root) {
        c.resetTune();
        c.root = @intCast(std.math.clamp(@as(i32, c.root) +| a.root, 13, 93));
        return null;
    }
    if (a == .input or a == .receive) {
        const d = namedInput(x) orelse return "Choose an external interface by name in LISTENS TO.";
        c.resetTune();
        if (a == .input) {
            c.input = @intCast(1 + @mod(@as(i64, c.input) - 1 + a.input, @as(i64, d.ins)));
            return null;
        }
        if (x.input == null or x.audio.engine != &s.engine or s.engine.inlet != &x.input.?.inlet)
            return "Live audio input unavailable.";
        if (c.input > d.ins) c.input = 1;
        c.receiving = true;
        c.rx_id = d.id;
        c.rx_count = d.ins;
        c.rx_rate = d.rate;
        c.rx_generation = s.engine.cv_generation.load(.acquire);
        return "CV input enabled. Check the input level and coupling before patching.";
    }
    if (x.audio.engine != &s.engine or x.state != .open or x.wish.uid[1].len == 0 or x.misses(.out))
        return "Choose a connected external interface by name in PLAYS THROUGH.";
    const d = x.now orelse return changed;
    if (!d.cvCapable()) return "This interface reports no eligible external line outputs. Channels 1 and 2 are reserved.";
    if (d.rate != x.audio.rate) return "Match the song and device sample rates before using CV.";
    if (!allowed(x, &d)) {
        off(x);
        return "CV needs an explicit interface separate from the Mac's default and alert outputs.";
    }
    if (a == .bind) {
        off(x);
        if (!c.uid.is(&d.uid)) {
            c.uid = d.uid;
            c.channels = @splat(0);
            c.calibration = @splat(.{});
            c.fits = @splat(null);
        }
        x.save();
        return "Choose dedicated DC line outputs. Check the interface mixer and cables before verifying.";
    }
    if (!c.uid.is(&d.uid)) return "Select USE FOR CV on the intended device first.";
    if (a == .channel) {
        if (c.armed != 0) return "Disarm all buses before changing output assignments.";
        off(x);
        const old = c.channels[a.channel.bus];
        c.choose(&d, a.channel.bus, a.channel.by);
        if (old != 0) _ = x.audio.cv.reserved.fetchAnd(~(@as(u64, 1) << @intCast(old - 1)), .acq_rel);
        x.save();
        return null;
    }
    if (a == .adjust) {
        const adj = a.adjust;
        const ch = c.channels[adj.bus];
        if (ch == 0) return select;
        if (c.armed & bit(adj.bus) != 0) return "Disarm this output before changing its calibration.";
        const cal = &c.calibration[ch - 1];
        const old = cal.*;
        switch (adj.field) {
            inline else => |field| {
                const v = &@field(cal, @tagName(field));
                const lo = switch (field) {
                    .minus => -6000,
                    .low => -10000,
                    else => 0,
                };
                const hi = switch (field) {
                    .plus => 6000,
                    .high => 10000,
                    else => 0,
                };
                v.* = std.math.clamp(v.* +| adj.by, lo, hi);
            },
        }
        c.resetTune();
        if (cal.minus != old.minus or cal.plus != old.plus) c.fits[ch - 1] = null;
        x.save();
        return null;
    }
    if (a == .forget) {
        const ch = c.channels[a.forget];
        if (ch == 0) return select;
        if (c.armed != 0) return "Disarm all outputs before clearing a pitch correction.";
        c.resetTune();
        c.fits[ch - 1] = null;
        x.save();
        return "Pitch correction cleared.";
    }
    if (a == .confirm and c.confirmed) {
        off(x);
        return "Verification cleared. All CV outputs off.";
    }
    if (a != .confirm and !c.confirmed) return verify;
    if (a == .confirm) {
        var any = false;
        for (c.channels) |ch| if (ch != 0) {
            if (!available(x, s, ch)) return busy;
            any = true;
        };
        if (!any) return select;
    }
    // Install the device listeners before checking the current AUHAL mapping.
    if (!x.system.verify(x.audio, &d, a == .confirm) or !allowed(x, &d) or x.audio.cv.fault.load(.acquire)) {
        off(x);
        return changed;
    }
    if (a == .confirm) {
        var mask: u64 = 0;
        for (c.channels) |ch| if (ch != 0) {
            mask |= @as(u64, 1) << @intCast(ch - 1);
        };
        x.audio.cv.reserved.store(mask, .release);
        c.generation = s.engine.cv_generation.load(.acquire);
        c.confirmed = true;
        return "Verified for this session. Connect only a meter for the two test levels.";
    }
    const bus = switch (a) {
        .arm, .tune, .apply => |b| b,
        .probe => |p| p.bus,
        else => unreachable,
    };
    const ch = c.channels[bus];
    if (ch == 0) return select;
    if (!available(x, s, ch)) return busy;
    if (c.generation != s.engine.cv_generation.load(.acquire)) {
        off(x);
        return changed;
    }
    if (a == .probe) {
        if (c.armed != 0) return "Disarm all outputs before testing with a meter.";
        c.resetTune();
        c.probe = a.probe;
        x.audio.cv.expired.store(false, .release);
        publish(x);
        return "Five-second meter test. Keep the line disconnected from speakers, headphones and instruments.";
    }
    if (!c.calibration[ch - 1].valid()) return "Check both measured mV readings and set limits inside the measured output range.";
    if (a == .tune or a == .apply) {
        if (c.armed != 0) return "Disarm all outputs before tuning.";
        if (c.calibration[ch - 1].high < 1000) return "The measured limits must include 0 to +1 V.";
        if (a == .apply) {
            const fit = c.result orelse return "Run a sweep first.";
            if (c.tuned_bus != bus or c.state != .success or !fit.valid()) return "Review the sweep on its original bus.";
            c.fits[ch - 1] = fit;
            c.resetTune();
            x.save();
            return "Pitch correction saved for this output.";
        }
        if (c.result != null) return "Apply or discard the previous measurement first.";
        if (x.audio.rate < 8000 or x.audio.rate > 384000) return "Oscillator tuning supports rates from 8 to 384 kHz.";
        if (!c.receiving or !followInput(x) or c.rx_run == 0 or c.input == 0 or c.input > c.rx_count)
            return "Enable CV IN and wait for a live mono return.";
        c.serial +%= 1;
        c.state = .zero;
        c.tuning = bus;
        publish(x);
        return "Measuring pitch at 0 to +1 V. ALL OFF cancels the sweep.";
    }
    c.resetTune();
    c.armed |= bit(bus);
    publish(x);
    return "CV armed. The bus follows the transport.";
}

test {
    _ = @import("cv_tests.zig");
}
