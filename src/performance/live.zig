//! The main-thread adapter from portable controls to a Symbiosis session.
//! MIDI notes take the rack's timestamped path, independent of screen refresh.
const std = @import("std");
const Control = @import("control.zig");
const Engine = @import("../rack/engine.zig");
const Session = @import("../app/session.zig");
const Label = @import("../rack/label.zig");
const Hands = @import("../app/hands.zig");
const Steps = @import("steps.zig");
const Bindings = @import("bindings.zig");
const midi = @import("midi");
const Live = @This();

session: *Session,
bank: u2 = 0,
mix_bank: usize = 0,
steps: Steps = .{},
queue: Control.Queue = .{},
mapping: Control.Mapping = .{},
control_channel: ?u4 = null,
held: [16]u128 = @splat(0),
pedal: u16 = 0,
touch: ?u7 = null,
flush: u16 = 0,
touch_release: bool = false,
silence_output: bool = false,
received: u64 = 0,
sent: u64 = 0,

pub fn view(l: *Live) Control.View {
    const s = l.session;
    var v = Control.View{
        .playing = s.engine.playing.load(.acquire),
        .master = s.out.id,
        .main = @intCast(s.out.nearest(0)),
    };
    for (s.strips.items) |*strip| {
        for (strip.clips, 0..) |clip, k| {
            if (clip != null) v.scenes |= @as(u16, 1) << @intCast(k);
        }
    }
    if (s.open.strip < s.strips.items.len) {
        const x = s.strip();
        v.channel = x.channel.id;
        v.level = @intCast(x.channel.nearest(0));
        v.muted = x.channel.nearest(2) != 0;
        v.number = s.open.strip + 1;
        v.selected = if (x.launched) |k| @intCast(k) else null;
        var buf: [Label.room + 8]u8 = undefined;
        const name = s.called(s.open.strip, &buf);
        v.len = @min(name.len, v.name.len);
        @memcpy(v.name[0..v.len], name[0..v.len]);
    }
    const bank = &s.surface.banks[l.bank];
    v.surface_bank = l.bank;
    v.bank_name = .from(bank.name.text());
    for (&bank.slots, &v.slots) |*slot, *copy| {
        const m = slot.resolve(s) orelse continue;
        var label: [48]u8 = undefined;
        var buf: [16]u8 = undefined;
        copy.* = .{
            .active = true,
            .name = .from(Bindings.name(s, slot, m, &label)),
            .kind = switch (slot.kind) {
                .knob => .knob,
                .fader => .fader,
                .button => .button,
            },
            .value = @intFromFloat(@round(Bindings.value(m, slot.index) * 127)),
            .display = .from(Bindings.shown(m, slot.index, &buf)),
        };
    }
    v.mix_banks = (s.strips.items.len + 7) / 8;
    l.mix_bank = @min(l.mix_bank, v.mix_banks -| 1);
    v.mix_bank = l.mix_bank;
    for (&v.strips, 0..) |*strip, i| {
        const n = 8 * l.mix_bank + i;
        if (n >= s.strips.items.len) break;
        const m = s.strips.items[n].channel;
        var label: [Label.room + 8]u8 = undefined;
        strip.* = .{ .id = m.id, .name = .from(s.called(n, &label)), .level = @intCast(m.nearest(0)), .muted = m.nearest(2) != 0 };
    }
    const seq = l.steps.view(s);
    v.steps = .{
        .available = seq.lanes != 0,
        .enabled = seq.enabled,
        .lane = .from(seq.name.text()),
        .reason = if (seq.lanes == 0) .from(seq.name.text()) else .{},
        .lanes = seq.lanes,
        .page = seq.page,
        .pages = seq.pages,
        .count = @intCast(16 - @clz(seq.valid)),
        .valid = seq.valid,
        .on = seq.bits,
        .current = seq.cursor,
    };
    return v;
}

fn send(l: *Live, event: Engine.Played) bool {
    if (l.session.engine.inbox.push(event)) return true;
    // Keep ownership of held notes and retry their releases on the next poll.
    l.flush = 0xffff;
    l.touch_release = true;
    return false;
}

pub fn release(l: *Live, ns: u64) void {
    if (l.touch_release) {
        if (l.touch) |key| {
            if (!l.send(.{ .time = ns, .pitch = key })) return;
            l.touch = null;
        }
        l.touch_release = false;
    }
    while (l.flush != 0) {
        const ch: u4 = @intCast(@ctz(l.flush));
        const bit = @as(u16, 1) << ch;
        if (l.pedal & bit != 0) {
            if (!l.send(.{ .time = ns, .port = 0, .channel = ch, .move = .{ .number = midi.pedal, .value = 0 } })) return;
            l.pedal &= ~bit;
        }
        while (l.held[ch] != 0) {
            const note: u7 = @intCast(@ctz(l.held[ch]));
            if (!l.send(.{ .time = ns, .port = 0, .channel = ch, .pitch = note })) return;
            l.held[ch] &= l.held[ch] - 1;
        }
        l.flush &= ~bit;
    }
}

pub fn disconnect(l: *Live, source: Control.Source, ns: u64) void {
    l.queue.disconnect(source);
    if (source == .midi) l.mapping = .{};
    if (source == .touch) l.touch_release = true;
    if (source == .midi) l.flush = 0xffff;
    l.release(ns);
}

/// One ALSA message. Channel voice data and the touch keyboard are independent
/// sources, even when both are playing the same key.
pub fn receive(l: *Live, ns: u64, bytes: []const u8) void {
    if (bytes.len == 0 or bytes[0] < 128) return;
    l.received +|= 1;
    const status = bytes[0];
    if (status >= 0xf0) {
        switch (status) {
            0xfa, 0xfb => l.queue.push(l.queue.link(.midi), ns, .play),
            0xfc => l.queue.push(l.queue.link(.midi), ns, .stop),
            0xff => l.disconnect(.midi, ns),
            else => {},
        }
        return;
    }
    const ch: u4 = @truncate(status);
    const kind = status & 0xf0;
    if (bytes.len != @as(usize, if (kind == 0xc0 or kind == 0xd0) 2 else 3)) return;
    for (bytes[1..]) |b| if (b > 127) return;
    const a: u7 = @intCast(bytes[1]);
    const b: u7 = if (bytes.len > 2) @intCast(bytes[2]) else 0;
    const channel_bit = @as(u16, 1) << ch;
    if (l.flush & channel_bit != 0) return;
    var event = Engine.Played{ .time = ns, .port = 0, .channel = ch };
    switch (kind) {
        0x80, 0x90 => {
            const bit = @as(u128, 1) << a;
            event.pitch = a;
            event.on = kind == 0x90 and b != 0;
            event.velocity = b;
            if (!event.on and l.held[ch] & bit == 0) return;
            if (l.send(event)) {
                if (event.on) l.held[ch] |= bit else l.held[ch] &= ~bit;
            }
            return;
        },
        0xa0 => event.move = .{ .number = midi.pressure, .value = unit(b), .pitch = a },
        0xb0 => {
            if (l.control_channel == ch and (a >= 20 and a <= 27 or a >= 32 and a <= 61 or a >= 70 and a <= 77) and l.mapping.control(&l.queue, ns, &l.view(), a, b)) return;
            if (a == 120 or a >= 123) {
                l.flush |= channel_bit;
                l.release(ns);
                return;
            }
            if (a == 121) {
                l.mapping = .{};
                for ([_]u8{ midi.pedal, midi.bend, midi.pressure, 1 }) |number| {
                    event.move = .{ .number = number, .value = 0 };
                    if (!l.send(event)) return;
                }
                l.pedal &= ~channel_bit;
                return;
            }
            event.move = .{ .number = a, .value = unit(b) };
            if (l.send(event) and a == midi.pedal) {
                if (b != 0) l.pedal |= channel_bit else l.pedal &= ~channel_bit;
            }
            return;
        },
        0xd0 => event.move = .{ .number = midi.pressure, .value = unit(a) },
        0xe0 => {
            const bend: f32 = @floatFromInt((@as(i32, b) << 7 | a) - 8192);
            event.move = .{ .number = midi.bend, .value = bend / @as(f32, if (bend > 0) 8191 else 8192) };
        },
        else => return,
    }
    _ = l.send(event);
}

fn unit(x: u7) f32 {
    return @as(f32, @floatFromInt(x)) / 127;
}

/// A controller cannot address a module that took a deleted track's place.
fn level(l: *Live, id: u32, value: ?u8, delta: i8) void {
    const m = l.session.patch.find(id) orelse return;
    if (m.kind != .out and m.kind != .channel) return;
    const requested: i32 = if (value) |v| v else m.baseNearest(0) + delta;
    Hands.pick(l.session, .{ .id = id, .index = 0 }, std.math.clamp(requested, 0, if (m.kind == .out) Control.master_max else Control.track_max));
}

pub fn dispatch(l: *Live, ns: u64) void {
    const s = l.session;
    if (l.queue.release) {
        l.queue.release = false;
        l.flush = 0xffff;
        l.touch_release = true;
    }
    l.release(ns);
    while (l.queue.pop()) |e| {
        const count = s.strips.items.len;
        switch (e.action) {
            .surface_bank => |bank| l.bank = bank,
            .parameter => |a| Bindings.set(s, &s.surface.banks[a.bank].slots[a.slot], a.value),
            .mix_bank => |by| l.mix_bank = @intCast(std.math.clamp(@as(i32, @intCast(l.mix_bank)) + by, 0, @as(i32, @intCast((count -| 1) / 8)))),
            .step => |i| l.steps.press(s, .{ .step = i }),
            .step_page => |by| l.steps.press(s, .{ .page = by }),
            .lane => |by| l.steps.press(s, .{ .lane = by }),
            .sequence => l.steps.press(s, .sequence),
            .play => s.engine.perform(true),
            .stop => s.engine.perform(false),
            .toggle => s.toggle(),
            .panic => {
                s.engine.perform(false);
                l.silence_output = true;
                l.flush = 0xffff;
                l.touch_release = true;
                l.release(e.ns);
            },
            .next, .previous => if (count > 0) {
                const n = if (e.action == .next) s.open.strip + 1 else s.open.strip + count - 1;
                s.pick(n % count);
            },
            .select => |id| for (s.strips.items, 0..) |*x, i| {
                if (x.channel.id == id) {
                    s.pick(i);
                    break;
                }
            },
            .scene => |scene| if (scene < Session.scenes and l.view().scenes & (@as(u16, 1) << @intCast(scene)) != 0) {
                s.launchScene(scene);
                s.show(.{ .strip = s.open.strip, .scene = scene });
            },
            .launch => if (count != 0 and s.at(s.open) != null) s.launch(s.open),
            .mute => |id| if (s.patch.find(id)) |m| {
                if (m.kind == .channel) {
                    Hands.pick(s, .{ .id = id, .index = 2 }, @intFromBool(m.baseNearest(2) == 0));
                    s.balance();
                }
            },
            .level => |a| l.level(a.id, a.value, 0),
            .nudge => |a| l.level(a.id, null, a.steps),
            .key => |k| {
                if (k.velocity == 0 and l.touch != k.pitch) continue;
                l.touch_release = true;
                l.release(e.ns);
                if (k.velocity > 0 and !l.touch_release and l.send(.{ .time = e.ns, .pitch = k.pitch, .velocity = k.velocity, .on = true })) l.touch = k.pitch;
            },
        }
    }
}

/// Linux input-event-codes. MIDI and other backends can submit the same
/// Actions without implementing the Linux input protocol.
pub fn button(l: *Live, ns: u64, code: u16, value: i32) void {
    if (value != 1) return;
    const action: Control.Action = switch (code) {
        57, 164, 256, 304 => .toggle, // Space, Play/Pause, BTN_0, South
        1, 128, 166, 257, 305 => .stop,
        105, 165, 258 => .previous,
        106, 163, 259 => .next,
        28, 260 => .launch,
        50, 113, 261 => .{ .mute = l.view().channel },
        25, 262 => .panic,
        59...68 => .{ .scene = @intCast(code - 59) },
        87, 88 => .{ .scene = @intCast(code - 77) },
        103, 108, 114, 115 => .{ .nudge = .{ .id = l.view().channel, .steps = if (code == 103 or code == 115) 1 else -1 } },
        else => return,
    };
    l.queue.push(l.queue.link(.panel), ns, action);
}

pub fn encoder(l: *Live, ns: u64, code: u16, steps: i32) void {
    if (steps == 0 or (code != 7 and code != 8 and code != 6)) return;
    const v = l.view();
    l.queue.push(l.queue.link(.panel), ns, .{ .nudge = .{ .id = if (code == 6) v.master else v.channel, .steps = @intCast(std.math.clamp(steps, -100, 100)) } });
}
