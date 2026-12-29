//! A controller that speaks the language of Symbiosis itself, over Bluetooth or the
//! network. Its orders take the same way as those of a panel or a touch screen, and
//! it sees the same picture. Main thread only.
const std = @import("std");
const wire = @import("control").wire;
const Host = @import("control").Host;
const Control = @import("control.zig");
const Bindings = @import("bindings.zig");
const Live = @import("live.zig");
const Session = @import("../app/session.zig");
const Module = @import("../rack/module.zig");
const Native = @This();

host: Host = .{},
live: Live,

pub fn init(s: *Session) Native {
    return .{ .live = .{ .session = s } };
}
/// Another project is open. The banks stay where they are, the steps do not.
pub fn meet(n: *Native, s: *Session) void {
    if (n.live.session == s) return;
    n.live = .{ .session = s, .bank = n.live.bank };
}
/// Its keys must not go on when it is gone. False if some of them still wait.
pub fn end(n: *Native, now: u64) bool {
    n.live.disconnect(.midi, now);
    return n.live.flush == 0;
}

/// `now` counts nanoseconds, and `time` is the clock of the sound devices. True if the
/// song has heard something. With `locked`, nothing changes the notes of a clip.
pub fn receive(n: *Native, frame: []const u8, now: u64, time: u64, locked: bool) bool {
    var it = n.host.receive(frame, now);
    var any = false;
    while (it.next()) |c| {
        any = true;
        n.obey(&c, time, locked);
    }
    return any;
}
fn obey(n: *Native, c: *const wire.Command, time: u64, locked: bool) void {
    const l = &n.live;
    const s = l.session;
    const action: Control.Action = switch (c.*) {
        .hello, .again, .name => return,
        .midi => |x| return l.receive(time, (&[3]u8{ x.status, x.a, x.b })[0..switch (x.status) {
            0xc0...0xdf, 0xf1, 0xf3 => 2,
            0xf4...0xff => 1,
            else => 3,
        }]),
        .press => |x| switch (x) {
            .play => .play,
            .stop => .stop,
            .toggle => .toggle,
            .panic => .panic,
            .previous => .previous,
            .next => .next,
            .launch => .launch,
            .sequence => if (locked) return else .sequence,
        },
        .scene => |i| .{ .scene = i },
        // These two are finer than a panel, so they do not go through its queue.
        .set => |x| return Bindings.place(s, &s.surface.banks[x.bank].slots[x.slot], @as(f32, @floatFromInt(x.value)) / 65535),
        .turn => |x| return Bindings.turn(s, &s.surface.banks[x.bank].slots[x.slot], x.steps),
        .level => |x| .{ .level = .{ .id = x.id, .value = @intCast((@as(u32, x.value) * most(s, x.id) + 32767) / 65535) } },
        .nudge => |x| .{ .nudge = .{ .id = x.id, .steps = x.steps } },
        .mute => |id| .{ .mute = id },
        .select => |id| .{ .select = id },
        .bank => |i| .{ .surface_bank = i },
        .mix_bank => |by| .{ .mix_bank = by },
        .step => |x| blk: {
            // It was meant for what the controller showed.
            _ = l.steps.view(s);
            if (locked or x.place != place(l)) return;
            break :blk .{ .step = x.step };
        },
        .step_page => |by| .{ .step_page = by },
        .lane => |by| .{ .lane = by },
    };
    l.queue.push(l.queue.link(.panel), time, action);
    l.dispatch(time);
}
fn most(s: *const Session, id: u32) u32 {
    return if (id == s.out.id) Control.master_max else Control.track_max;
}
fn place(l: *const Live) u16 {
    const p = &l.steps;
    return @truncate(std.hash.Wyhash.hash(0, std.mem.asBytes(&[_]u32{ p.clip orelse 0, p.keys, p.kit orelse 0, @intCast(p.page), @intCast(p.lane) })));
}

/// What the controller has to show now.
pub fn state(n: *Native) wire.State {
    const l = &n.live;
    const s = l.session;
    const v = l.view();
    var x = wire.State{
        .song = .{ .playing = v.playing, .muted = v.muted, .track = @intCast(v.number), .channel = v.channel, .master = v.master },
        .levels = .{ .track = share(v.level, Control.track_max), .main = share(v.main, Control.master_max) },
        .scenes = .{ .filled = v.scenes, .playing = v.selected orelse wire.none },
        .banks = .{ .knobs = v.surface_bank, .mix = byte(v.mix_bank), .mixes = byte(v.mix_banks) },
        .steps = .{ .place = place(l), .enabled = v.steps.enabled, .page = byte(v.steps.page), .pages = byte(v.steps.pages), .valid = v.steps.valid, .on = v.steps.on },
        .cursor = if (v.steps.current) |i| i else wire.none,
        .meters = .{ .peak = @max(v.peak, loud(s.out)) },
    };
    for (s.patch.modules.items) |m| if (m.kind == .input) {
        x.meters.input = @max(x.meters.input, v.input, loud(m));
    };
    if (!v.steps.available) x.steps.valid = 0;
    const T = wire.What;
    x.texts[T.track] = .from(v.name[0..v.len]);
    x.texts[T.bank] = .from(v.bank_name.text());
    x.texts[T.lane] = .from(if (v.steps.available) v.steps.lane.text() else v.steps.reason.text());
    for (&v.slots, &s.surface.banks[l.bank].slots, 0..) |*from, *slot, i| {
        const m = slot.resolve(s) orelse continue;
        x.slots[i] = .{
            .kind = switch (from.kind) {
                .knob => .knob,
                .fader => .fader,
                .button => .button,
            },
            .value = @intFromFloat(@round(Bindings.value(m, slot.index) * 65535)),
        };
        x.texts[T.slot + i] = .from(from.name.text());
        x.texts[T.value + i] = .from(from.display.text());
    }
    for (&v.strips, 0..) |*from, i| {
        x.strips[i] = .{ .id = from.id, .level = share(from.level, Control.track_max), .muted = from.muted };
        x.texts[T.strip + i] = .from(from.name.text());
    }
    return x;
}
/// How loud a module is, up to 100 for full scale.
fn loud(m: *const Module) u8 {
    const level: f32 = @bitCast(m.level.load(.monotonic));
    return if (level > 0) @intFromFloat(@round(@min(level, 1) * 100)) else 0;
}
fn share(v: u8, all: u8) u16 {
    return @intCast((@as(u32, @min(v, all)) * 65535 + all / 2) / all);
}
fn byte(v: usize) u8 {
    return @intCast(@min(v, 255));
}
