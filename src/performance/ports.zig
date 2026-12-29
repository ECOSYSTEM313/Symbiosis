//! Single-owner Linux control loop. The rack only sees ordinary MIDI and
//! Session commands. A panel can disappear while playback continues.
const std = @import("std");
const drivers = @import("drivers");
const Pigeons = @import("../app/pigeons.zig");
const Control = @import("control.zig");
const Live = @import("live.zig");
const Panel = @import("panel.zig");
const Outgoing = @import("outgoing.zig");
const Touch = drivers.Touch;
const Ports = @This();

live: Live,
options: drivers.Options,
seq: ?drivers.Seq = null,
keys: ?Touch.Keys = null,
display: ?Touch = null,
portable: ?drivers.Handheld = null,
gamepad: Panel.Gamepad = .{},
read_at: u64 = 0,
display_failed: bool = false,
pixels: []u32 = &.{},
alloc: std.mem.Allocator,
panel: Panel = .{},
last: ?Control.View = null,
next_draw: u64 = 0,
retry: u64 = 0,
panic_channel: u8 = 16,
output_held: [16]u128 = @splat(0),
sustain: u16 = 0,
claimed: bool = false,
/// What the engine has sent and what waits for its time.
out: Outgoing = .{},
/// What kept a control from coming back, so that it is said once and not every time.
complaint: ?anyerror = null,
/// Said already: somebody who listens to the output does not read it.
deaf: bool = false,

pub fn enabled(o: drivers.Options) bool {
    return o.handheld or o.midi_in != null or o.midi_out != null or o.panel != null or o.touch != null;
}

/// Missing optional controls can appear after boot. A failed MIDI connection
/// must not prevent a footswitch or a display from coming online.
pub fn connect(p: *Ports) !void {
    var first: ?anyerror = null;
    inline for (.{ connectMidi, connectKeys, connectScreen }) |open| {
        open(p) catch |err| switch (err) {
            // Keys that another program holds for itself come when it lets go.
            error.NoDevice, error.NoMidiDevice, error.MidiPortUnavailable, error.DeviceBusy => {
                if (p.retry == 0) std.debug.print("Waiting for hardware ({s})\n", .{@errorName(err)});
            },
            else => if (first == null) {
                first = err;
            },
        };
    }
    if (first) |err| return err;
}

fn connectMidi(p: *Ports) anyerror!void {
    const o = p.options;
    const s = p.live.session;
    if (p.seq == null and (o.midi_in != null or o.midi_out != null)) {
        p.seq = try drivers.Seq.open(o.midi_in, o.midi_out);
        const seq = &p.seq.?;
        if (o.midi_in) |name| {
            s.ports[0] = .from(name);
            s.arm();
            std.debug.print("MIDI In {d}:{d} ({s})\n", .{ seq.client_id, seq.input_port.?, name });
        }
        if (o.midi_out) |name| {
            s.goals[0] = .from(name);
            p.claimed = Pigeons.tend(s) & 1 != 0;
            s.engine.sending.store(true, .release);
            std.debug.print("MIDI Out {d}:{d} ({s})\n", .{ seq.client_id, seq.output_port.?, name });
        }
    }
}
fn connectKeys(p: *Ports) anyerror!void {
    if (p.options.panel) |path| if (p.keys == null) {
        p.keys = try Touch.Keys.open(path, p.options.grab);
    };
}
fn connectScreen(p: *Ports) anyerror!void {
    const o = p.options;
    if (o.handheld and p.portable == null) {
        var d = try drivers.Handheld.open();
        errdefer d.close();
        p.pixels = try p.alloc.alloc(u32, @as(usize, d.width) * d.height);
        p.portable = d;
        p.last = null;
        std.debug.print("Handheld display {d}x{d}, L/R tabs, hold Select then press Start to exit.\n", .{ d.width, d.height });
    }
    if (o.touch) |path| if (p.display == null) {
        var d = try Touch.open(p.alloc, o.framebuffer orelse "/dev/fb0", path);
        errdefer d.close();
        if (d.width < 240 or d.height < 240) return error.ScreenTooSmall;
        p.pixels = try p.alloc.alloc(u32, @as(usize, d.width) * d.height);
        p.display = d;
        p.panel = .{};
        p.last = null;
        std.debug.print("Performance screen {d}x{d} ({s})\n", .{ d.width, d.height, path });
    };
}

fn dropDisplay(p: *Ports) void {
    if (p.display) |*d| d.close();
    p.display = null;
    if (p.portable) |*d| d.close();
    p.portable = null;
    p.alloc.free(p.pixels);
    p.pixels = &.{};
}

pub fn close(p: *Ports) void {
    if (p.seq) |*seq| {
        p.dropMidi(seq);
    }
    if (p.keys) |*k| k.close();
    p.dropDisplay();
}

fn dropMidi(p: *Ports, seq: *drivers.Seq) void {
    const s = p.live.session;
    s.engine.sending.store(false, .release);
    if (seq.output_port != null) {
        p.panic_channel = 0;
        p.endNotes(seq) catch {};
        p.panic_channel = 16;
        p.output_held = @splat(0);
        p.sustain = 0;
        s.goals[0] = .{};
        _ = Pigeons.tend(s);
        p.live.silence_output = true;
    }
    seq.close();
    p.seq = null;
    p.deaf = false;
}

/// Never send channel-wide All Notes Off to a shared synth. If ALSA is full,
/// resume at precisely the release that did not go through.
fn endNotes(p: *Ports, seq: *drivers.Seq) !void {
    while (p.panic_channel < 16) : (p.panic_channel += 1) {
        const ch = p.panic_channel;
        const bit = @as(u16, 1) << @intCast(ch);
        if (p.sustain & bit != 0) {
            try seq.send(&.{ 0xb0 | ch, 64, 0 });
            p.sustain &= ~bit;
        }
        const held = &p.output_held[ch];
        while (held.* != 0) {
            try seq.send(&.{ 0x80 | ch, @intCast(@ctz(held.*)), 64 });
            held.* &= held.* - 1;
        }
    }
}

fn sent(p: *Ports, x: [3]u8) void {
    const ch: u4 = @truncate(x[0]);
    switch (x[0] & 0xf0) {
        0x80, 0x90 => {
            const bit = @as(u128, 1) << @intCast(x[1]);
            if (x[0] < 0x90 or x[2] == 0) p.output_held[ch] &= ~bit else p.output_held[ch] |= bit;
        },
        0xb0 => if (x[1] == 64) {
            const bit = @as(u16, 1) << ch;
            if (x[2] >= 64) p.sustain |= bit else p.sustain &= ~bit;
        },
        else => {},
    }
}
fn width(status: u8) usize {
    return switch (status) {
        0xc0...0xdf, 0xf1, 0xf3 => 2,
        0xf6...0xff => 1,
        else => 3,
    };
}

/// Each message goes at the audible time that the engine gave it. One that cannot
/// go stays in front of the later ones, so that no note-off overtakes its note.
fn output(p: *Ports, seq: *drivers.Seq, ns: u64) !void {
    const e = &p.live.session.engine;
    if (e.lost.swap(false, .acq_rel) or p.live.silence_output) {
        p.live.silence_output = false;
        p.panic_channel = 0;
        for (0..1024) |_| _ = e.outbox.pop() orelse break;
        p.out.clear();
    }
    try p.endNotes(seq);
    p.out.take(e, !p.claimed, ns);
    try p.out.pass(ns, 256, Wire{ .ports = p, .seq = seq }, Wire.send);
    if (seq.missed != 0 and !p.deaf) {
        p.deaf = true;
        std.debug.print("A program that listens to MIDI Out does not read it. It misses messages; the others get them.\n", .{});
    }
}
const Wire = struct {
    ports: *Ports,
    seq: *drivers.Seq,
    fn send(w: Wire, x: [3]u8) anyerror!void {
        try w.seq.send(x[0..width(x[0])]);
        w.ports.sent(x);
        w.ports.live.sent +|= 1;
    }
};

fn midi(p: *Ports, seq: *drivers.Seq, ns: u64) !void {
    for (0..128) |_| {
        const message = (seq.read() catch |err| switch (err) {
            // Whoever has left may have held notes. The source that was asked for
            // is still there if only somebody else went.
            error.InputOverflow, error.InputDisconnected, error.InputSenderLeft => {
                p.live.disconnect(.midi, ns);
                if (err == error.InputDisconnected and !std.mem.eql(u8, p.options.midi_in.?, "virtual")) return err;
                break;
            },
            else => return err,
        }) orelse break;
        p.live.receive(ns, message.bytes[0..message.len]);
        if (p.live.queue.count != 0) p.live.dispatch(ns);
    }
    if (seq.output_port != null) p.output(seq, ns) catch |err| switch (err) {
        error.WouldBlock => {},
        else => return err,
    };
}

fn meter(value: *std.atomic.Value(u32)) u8 {
    return @intCast(@min(100, value.swap(0, .monotonic) / 10));
}

fn screen(p: *Ports, d: *Touch, ns: u64, peak: *std.atomic.Value(u32), input: *std.atomic.Value(u32), drops: u32) !void {
    var changed = false;
    for (0..64) |_| {
        const event = try d.read() orelse break;
        p.panel.touch(&p.live.queue, &p.live.view(), ns, d.width, d.height, event.x, event.y, switch (event.phase) {
            .down => .down,
            .move => .move,
            .up => .up,
            .cancel => .cancel,
        });
        p.live.dispatch(ns);
        changed = true;
    }
    if (changed) p.last = null;
    if (ns < p.next_draw) return;
    p.next_draw = ns +| 33 * std.time.ns_per_ms;
    var v = p.live.view();
    v.peak = meter(peak);
    v.input = meter(input);
    v.drops = drops;
    if (p.last != null and std.meta.eql(p.last.?, v)) return;
    p.panel.paint(d.width, d.height, p.pixels, &v);
    try d.present(p.pixels);
    p.last = v;
}

fn handheld(p: *Ports, d: *drivers.Handheld, ns: u64, peak: *std.atomic.Value(u32), input: *std.atomic.Value(u32), drops: u32) !void {
    if (ns < p.read_at) return;
    p.read_at = ns +| 6 * std.time.ns_per_ms;
    const body = d.height - Panel.Gamepad.footer;
    for (0..64) |_| {
        const event = d.read() orelse break;
        p.last = null;
        switch (event) {
            .quit => p.gamepad.quit = true,
            .cancel => {
                p.gamepad.cancel();
                p.panel.touch(&p.live.queue, &p.live.view(), ns, d.width, body, 0, 0, .cancel);
            },
            .redraw => {},
            .key => |key| {
                const code: Panel.Gamepad.Key = switch (key.code) {
                    inline else => |k| @field(Panel.Gamepad.Key, @tagName(k)),
                };
                p.gamepad.button(&p.panel, &p.live.queue, &p.live.view(), ns, code, key.pressed);
            },
            .touch => |touch| {
                // A release over the legend still ends a sounding note.
                if (touch.y >= body and touch.phase == .down) continue;
                p.panel.touch(&p.live.queue, &p.live.view(), ns, d.width, body, touch.x, touch.y, switch (touch.phase) {
                    .down => .down,
                    .move => .move,
                    .up => .up,
                });
            },
        }
        p.live.dispatch(ns);
        if (p.gamepad.quit) return;
    }
    if (p.gamepad.holding != null and ns >= p.gamepad.again) {
        p.gamepad.repeat(&p.panel, &p.live.queue, &p.live.view(), ns);
        p.live.dispatch(ns);
        p.last = null;
    }
    if (ns < p.next_draw) return;
    p.next_draw = ns +| 33 * std.time.ns_per_ms;
    var v = p.live.view();
    v.peak = meter(peak);
    v.input = meter(input);
    v.drops = drops;
    if (p.last != null and std.meta.eql(p.last.?, v)) return;
    p.panel.paintHandheld(&p.gamepad, d.width, d.height, p.pixels, &v);
    try d.present(p.pixels);
    p.last = v;
}

pub fn poll(p: *Ports, ns: u64, peak: *std.atomic.Value(u32), input: *std.atomic.Value(u32), drops: u32) void {
    p.live.dispatch(ns);
    if (ns >= p.retry) {
        p.retry = ns +| 2 * std.time.ns_per_s;
        if (p.connect()) |_| {
            p.complaint = null;
        } else |err| if (p.complaint == null or p.complaint.? != err) {
            // Said when it changes. A box without a keyboard keeps a log, and a line
            // every two seconds would bury everything else in it.
            p.complaint = err;
            std.debug.print("Hardware reconnect: {s}\n", .{@errorName(err)});
        }
    }
    if (p.seq) |*seq| p.midi(seq, ns) catch |err| {
        std.debug.print("MIDI offline: {s}\n", .{@errorName(err)});
        p.live.disconnect(.midi, ns);
        p.dropMidi(seq);
    };
    if (p.keys) |*k| for (0..64) |_| {
        const key = (k.read() catch {
            p.live.disconnect(.panel, ns);
            k.close();
            p.keys = null;
            break;
        }) orelse break;
        switch (key.kind) {
            .button => p.live.button(ns, key.code, key.value),
            .relative => p.live.encoder(ns, key.code, key.value),
            .reset => p.live.disconnect(.panel, ns),
        }
        p.live.dispatch(ns);
    };
    if (p.portable) |*d| p.handheld(d, ns, peak, input, drops) catch |err| {
        std.debug.print("Handheld display lost: {s}\n", .{@errorName(err)});
        p.display_failed = true;
    };
    if (p.display) |*d| p.screen(d, ns, peak, input, drops) catch |err| {
        std.debug.print("Display offline: {s}\n", .{@errorName(err)});
        p.live.disconnect(.touch, ns);
        p.dropDisplay();
    };
}
