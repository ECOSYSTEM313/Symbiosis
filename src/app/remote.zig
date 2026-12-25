//! Knobs, faders, keys and buttons of MIDI devices that turn what is on the
//! screen. A link joins one of them with one target. The project keeps them.
//! Main thread only, apart from `Call`.
const std = @import("std");
const Session = @import("session.zig");
const Module = @import("../rack/module.zig");
const Label = @import("../rack/label.zig");
const Options = @import("options.zig");
const Hands = @import("hands.zig");
const Recorder = @import("recorder.zig");
const Takes = @import("takes.zig");
const Versions = @import("versions.zig");
const Apart = @import("apart.zig");
const Timeline = @import("timeline.zig");
const grid = @import("ui/grid.zig");
const clip = @import("ui/clip.zig");
const style = @import("ui/style.zig");
const Remote = @This();

pub const Kind = enum { note, control, program, bend, pressure };
/// One bit for everything on a channel that can be mapped.
pub const words = (3 * 128 + 2 + 63) / 64;
/// A message that belongs to the mapping. Releases have the value zero.
pub const Call = struct {
    time: u64 = 0,
    port: u8 = 0,
    channel: u4 = 0,
    kind: Kind,
    number: u7 = 0,
    value: u14,

    pub fn from(port: u8, time: u64, x: [3]u8) ?Call {
        const a: u7 = @intCast(x[1] & 127);
        const b: u7 = @intCast(x[2] & 127);
        var c = Call{ .time = time, .port = port, .channel = @truncate(x[0]), .kind = undefined, .number = a, .value = b };
        c.kind = switch (x[0] & 0xf0) {
            0x80, 0x90 => .note,
            // The last eight are about the whole channel.
            0xb0 => if (a < 120) .control else return null,
            0xc0 => .program,
            0xd0 => .pressure,
            0xe0 => .bend,
            else => return null,
        };
        switch (c.kind) {
            .note => if (x[0] & 0xf0 == 0x80) {
                c.value = 0;
            },
            .control => {},
            .program => c.value = 127,
            .pressure => {
                c.value = a;
                c.number = 0;
            },
            .bend => {
                c.value = @as(u14, b) << 7 | a;
                c.number = 0;
            },
        }
        return c;
    }
    pub fn key(c: *const Call) usize {
        return bit(c.kind, c.number);
    }
    /// How far it is turned or pressed, from 0 to 1.
    pub fn share(c: *const Call) f32 {
        return @as(f32, @floatFromInt(c.value)) / @as(f32, if (c.kind == .bend) 16383 else 127);
    }
};
fn bit(kind: Kind, number: u7) usize {
    return switch (kind) {
        .note, .control, .program => @as(usize, @backingInt(kind)) * 128 + number,
        .bend => 384,
        .pressure => 385,
    };
}

/// What is turned or pressed.
pub const Source = struct {
    /// By name. While it is not there, every other device will do.
    device: Label = .{},
    channel: u4 = 0,
    kind: Kind = .control,
    number: u7 = 0,
    pub fn same(a: *const Source, b: *const Source) bool {
        return a.channel == b.channel and a.kind == b.kind and a.number == b.number and std.mem.eql(u8, a.device.text(), b.device.text());
    }
    /// As it is written on the control, if there is room for so little.
    pub fn text(x: *const Source, buf: *[16]u8) []const u8 {
        const names = [_][]const u8{ "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B" };
        return switch (x.kind) {
            .note => std.fmt.bufPrint(buf, "{s}{d}", .{ names[x.number % 12], @as(i32, x.number / 12) - 1 }),
            .control => std.fmt.bufPrint(buf, "CC{d}", .{x.number}),
            .program => std.fmt.bufPrint(buf, "PC{d}", .{@as(u32, x.number) + 1}),
            .bend => std.fmt.bufPrint(buf, "Bend", .{}),
            .pressure => std.fmt.bufPrint(buf, "Press", .{}),
        } catch unreachable;
    }
};
/// What it does. Tracks and effects go by the numbers of their modules, so that
/// a link stays with them wherever they move.
pub const Target = union(enum) {
    setting: struct { id: u32, index: u16 },
    power: u32,
    clip: struct { id: u32, scene: u8 },
    stop: u32,
    arm: u32,
    /// The timeline has a track again.
    home: u32,
    /// What the clips of a track do with the knobs, and that they move those
    /// again that somebody has turned.
    mode: u32,
    yield,
    scene: u8,
    stop_all,
    play,
    record,
    tempo,
    tap,
    follow,
    /// These are about the open clip.
    seed,
    part,
    earlier,
    later,
    lane: u2,
    /// What can be done with the takes of the open sound clip, one of them by its
    /// number for the open section, or silence for 0, and a knob of the clip.
    takes: Takes.Deed,
    use: u16,
    handle: clip.Handle,
    /// Starts an export or ends it, and one of its choices by its number.
    bounce,
    option: u8,
    /// Takes the open sound clip apart in one of two ways, or ends that.
    apart: Apart.Want,
    /// What can be done with the versions of the song, and on the timeline.
    version: Versions.Deed,
    time: Timeline.Deed,
    /// These go through the grid, or from clip to clip on the timeline.
    left,
    right,
    up,
    down,
    launch,
};
pub const Way = enum { absolute, toggle, relative };
pub const Takeover = enum { jump, pickup, scale };
/// How endless knobs say how far they were turned back: as 127, 126, or as 63,
/// 62, or as 65, 66.
const Code = enum { unknown, two, offset, sign };
pub const Link = struct {
    from: Source,
    to: Target,
    /// Shares of the way that the target can go. It can also be turned around.
    low: f32 = 0,
    high: f32 = 1,
    way: Way = .absolute,

    // Not in the project.
    code: Code = .unknown,
    sure: bool = false,
    small: bool = false,
    /// Where the control was last, and whether that was more than half of the way.
    last: ?f32 = null,
    held: bool = false,
    /// It has been where the target is.
    caught: bool = false,
    /// Where exactly the target should be, and where that has brought it.
    aim: f32 = 0,
    got: ?f32 = null,
    /// How often the same small number came twice, and which one it was.
    again: u8 = 0,
    before: ?u14 = null,
    /// What the lamp shows, if it is known, and when the control was moved last.
    lit: ?u7 = null,
    turned: u64 = 0,

    pub fn same(a: *const Link, b: *const Link) bool {
        return a.from.same(&b.from) and std.meta.eql(a.to, b.to) and a.low == b.low and a.high == b.high and a.way == b.way;
    }
    /// The same link, but nothing is known of where its control is.
    pub fn fresh(l: *const Link) Link {
        return .{ .from = l.from, .to = l.to, .low = l.low, .high = l.high, .way = l.way, .code = l.code, .sure = l.sure, .small = l.small };
    }
    /// An endless knob says 1, 1, 1, but no other knob says anything twice.
    pub fn sense(l: *Link, c: *const Call) void {
        if (l.from.kind != .control or l.way != .absolute) return;
        const small = switch (c.value) {
            1...3, 61...63, 65...67, 125...127 => true,
            else => false,
        };
        if (small and l.before == c.value) l.again += 1;
        l.before = c.value;
        if (l.again > 1) l.way = .relative;
    }
    /// Steps of an endless knob. It cannot always be told at first how it speaks.
    fn steps(l: *Link, value: u14) i32 {
        const v: i32 = value;
        switch (v) {
            1...32 => {
                // Then 65 was a step back, after all.
                if (l.code == .offset and !l.sure) l.code = .sign;
                l.small = true;
            },
            33...63 => if (l.code == .unknown or l.code == .offset) {
                l.code = .offset;
                l.sure = true;
            },
            65...96 => if (l.code == .unknown) {
                l.code = if (l.small) .sign else .offset;
            },
            97...127 => if (l.code == .unknown) {
                l.code = .two;
            },
            else => return 0,
        }
        return switch (l.code) {
            .unknown => v,
            .two => if (v < 64) v else v - 128,
            .offset => v - 64,
            .sign => if (v < 64) v else 64 - v,
        };
    }
};
/// What sort of thing a target is: one that turns, one of several, one that is
/// on or off, or one that happens.
pub const Sort = enum { knob, choice, onoff, button };
pub const Deed = union(enum) { nothing, press, on: bool, set: f32, by: i32 };
/// What a call means for a target that is at `now`.
pub fn read(l: *Link, c: *const Call, sort: Sort, now: f32, takeover: Takeover) Deed {
    const v = c.share();
    const down = if (c.kind == .note) c.value > 0 else v >= 0.5;
    const pressed = down and (!l.held or c.kind == .note or c.kind == .program);
    l.held = down;
    if (l.way == .relative and c.kind == .control) {
        const n = l.steps(c.value);
        if (n == 0) return .nothing;
        return switch (sort) {
            .button => if (n > 0) .press else .nothing,
            .onoff => .{ .on = (n > 0) != (l.low > l.high) },
            .knob, .choice => .{ .by = if (l.low > l.high) -n else n },
        };
    }
    switch (sort) {
        .button => return if (pressed) .press else .nothing,
        .onoff => {
            if (l.way == .toggle) return if (pressed) .{ .on = now < 0.5 } else .nothing;
            // As long as it is held.
            return .{ .on = down != (l.low > l.high) };
        },
        .knob, .choice => {},
    }
    if (l.way == .toggle) {
        if (!pressed) return .nothing;
        if (sort == .choice) return .{ .by = 1 };
        return .{ .set = if (@abs(now - l.high) < @abs(now - l.low)) l.low else l.high };
    }
    // How hard a key is hit counts, but not that it is let go.
    if (c.kind == .note and c.value == 0) return .nothing;
    const width = l.high - l.low;
    const to = l.low + v * width;
    defer l.last = v;
    if (takeover == .jump or c.kind == .note or c.kind == .program or @abs(width) < 0.001) return .{ .set = to };
    // Somebody else has turned it, so that the control is not where it is.
    if (l.got) |g| if (@abs(g - now) > 0.0001) {
        l.caught = false;
    };
    const at = std.math.clamp((now - l.low) / width, 0, 1);
    const close = 0.012;
    if (@abs(v - at) < close) l.caught = true;
    const last = l.last orelse return if (l.caught) .{ .set = to } else .nothing;
    if ((last <= at) != (v < at)) l.caught = true;
    if (l.caught) return .{ .set = to };
    if (takeover == .pickup) return .nothing;
    // Both reach the end of the way together.
    const from = if (l.got != null and @abs(l.got.? - now) <= 0.0001) std.math.clamp((l.aim - l.low) / width, 0, 1) else at;
    const next = if (v > last) from + (1 - from) * (v - last) / (1 - last) else if (v < last) from - from * (last - v) / last else from;
    return .{ .set = l.low + next * width };
}

links: std.ArrayList(Link) = .empty,
pub const most = 512;

pub fn deinit(r: *Remote, alloc: std.mem.Allocator) void {
    r.links.deinit(alloc);
}
pub fn find(r: *const Remote, to: Target) ?*Link {
    for (r.links.items) |*l| if (std.meta.eql(l.to, to)) return l;
    return null;
}
pub fn remove(r: *Remote, to: Target) void {
    for (r.links.items, 0..) |*l, i| if (std.meta.eql(l.to, to)) {
        _ = r.links.orderedRemove(i);
        return;
    };
}
/// Joins a target with a control. A target has only one, but a control can turn
/// as many as it likes.
pub fn join(r: *Remote, alloc: std.mem.Allocator, from: Source, to: Target, sort: Sort) !*Link {
    if (r.find(to)) |l| {
        if (l.from.same(&from)) return l;
        // The way it goes stays, unless this is another kind of control.
        const other = (l.from.kind == .control) != (from.kind == .control) or l.way == .relative;
        l.* = .{ .from = from, .to = to, .low = l.low, .high = l.high, .way = if (other) wayFor(from.kind, sort) else l.way };
        return l;
    }
    if (r.links.items.len == most) return error.TooManyLinks;
    try r.links.append(alloc, .{ .from = from, .to = to, .way = wayFor(from.kind, sort) });
    const l = &r.links.items[r.links.items.len - 1];
    // So that each step of a knob is one beat in a minute.
    if (to == .tempo) {
        l.low = tempoShare(60);
        l.high = tempoShare(187);
    }
    return l;
}
fn wayFor(kind: Kind, sort: Sort) Way {
    return switch (kind) {
        .note, .program => .toggle,
        .control => if (sort == .onoff) .toggle else .absolute,
        .bend, .pressure => .absolute,
    };
}
/// A module got another number.
pub fn rename(r: *Remote, old: u32, new: u32) void {
    for (r.links.items) |*l| switch (l.to) {
        .setting => |*x| if (x.id == old) {
            x.id = new;
        },
        .clip => |*x| if (x.id == old) {
            x.id = new;
        },
        .power, .stop, .arm, .home, .mode => |*id| if (id.* == old) {
            id.* = new;
        },
        else => {},
    };
}
/// Lets go of targets that are gone.
pub fn prune(r: *Remote, s: *const Session) void {
    var n: usize = 0;
    for (r.links.items) |l| if (sortOf(s, l.to) != null) {
        r.links.items[n] = l;
        n += 1;
    };
    r.links.shrinkRetainingCapacity(n);
}

fn stripOf(s: *const Session, id: u32) ?usize {
    for (s.strips.items, 0..) |*x, i| if (x.module.id == id) return i;
    return null;
}
/// Null if there is no such thing.
pub fn sortOf(s: *const Session, to: Target) ?Sort {
    switch (to) {
        .setting => |x| {
            const m = s.patch.find(x.id) orelse return null;
            if (x.index >= m.params.len) return null;
            const p = &Module.describe(m.kind).params[x.index];
            const names = p.labels orelse return .knob;
            return if (names.len == 2) .onoff else .choice;
        },
        .power => |id| {
            const m = s.patch.find(id) orelse return null;
            return if (m.switches()) .onoff else null;
        },
        .clip => |x| {
            const i = stripOf(s, x.id) orelse return null;
            return if (x.scene < Session.scenes and s.strips.items[i].sort() != .back) .button else null;
        },
        .stop => |id| return if (stripOf(s, id) != null) .button else null,
        .arm => |id| {
            const i = stripOf(s, id) orelse return null;
            return if (s.strips.items[i].sort() == .audio) .onoff else null;
        },
        .mode => |id| {
            const i = stripOf(s, id) orelse return null;
            return if (s.strips.items[i].sort().plays()) .choice else null;
        },
        .home => |id| {
            const i = stripOf(s, id) orelse return null;
            return if (s.strips.items[i].sort() != .back) .button else null;
        },
        .scene => |i| return if (i < Session.scenes) .button else null,
        .option => |i| return if (i >= std.enums.values(Options.Id).len) null else if (Options.about(@fromBackingInt(@intCast(i))).values.len == 2) .onoff else .choice,
        .play, .record, .follow, .lane, .bounce, .apart => return .onoff,
        .takes => |deed| return switch (deed) {
            .record, .listen, .mute, .like => .onoff,
            else => .button,
        },
        .version => |deed| return if (deed == .look) .onoff else .button,
        .time => |deed| return switch (deed) {
            .loop, .punch, .write, .click => .onoff,
            else => .button,
        },
        .tempo, .handle => return .knob,
        else => return .button,
    }
}
fn tempoShare(bpm: f32) f32 {
    return (bpm - Session.slowest) / (Session.fastest - Session.slowest);
}
pub fn tempoAt(share: f32) u32 {
    return @intFromFloat(@round(Session.slowest + std.math.clamp(share, 0, 1) * (Session.fastest - Session.slowest)));
}
/// Where a target is, as a share of its way. Buttons are nowhere.
pub fn current(s: *const Session, to: Target) f32 {
    switch (to) {
        .setting => |x| {
            const m = s.patch.find(x.id) orelse return 0;
            return m.shareAt(x.index, m.heard(x.index));
        },
        .mode => |id| return if (stripOf(s, id)) |i| @as(f32, @floatFromInt(@backingInt(s.strips.items[i].mode))) / (modes - 1) else 0,
        .power => |id| return if (s.patch.find(id)) |m| @floatFromInt(@intFromBool(!m.off.load(.monotonic))) else 0,
        .arm => |id| return if (stripOf(s, id)) |i| @floatFromInt(@intFromBool(s.strips.items[i].armed)) else 0,
        .play => return @floatFromInt(@intFromBool(s.engine.playing.load(.monotonic))),
        .record => return @floatFromInt(@intFromBool(s.recording())),
        .bounce => return @floatFromInt(@intFromBool(s.bouncing)),
        .apart => |want| return @floatFromInt(@intFromBool(s.parting == want)),
        .version => |deed| return @floatFromInt(@intFromBool(deed == .look and s.looking)),
        .time => |deed| return @floatFromInt(@intFromBool(switch (deed) {
            .loop => s.time.loop.on,
            .punch => s.time.punch,
            .write => s.chronicle.on(),
            .click => s.time.click.on,
            else => false,
        })),
        .option => |i| {
            const id: Options.Id = @fromBackingInt(@intCast(i));
            return @as(f32, @floatFromInt(s.bounce.picked.get(id))) / @as(f32, @floatFromInt(Options.about(id).values.len - 1));
        },
        .follow => return @floatFromInt(@intFromBool(s.engine.follow.load(.monotonic))),
        .lane => |i| return if (s.slot()) |n| @floatFromInt(@intFromBool(n.clip.silent >> i & 1 == 0)) else 0,
        .takes => |deed| {
            const c = s.sound() orelse return @floatFromInt(@intFromBool(deed == .record and s.recording()));
            const x = c.comp.open();
            return @floatFromInt(@intFromBool(switch (deed) {
                .record => Recorder.running(s, s.open.strip) != null,
                .listen => Takes.heard(s) == x.number,
                .mute => x.muted,
                .like => x.liked,
                else => false,
            }));
        },
        .handle => |h| return if (s.sound()) |c| style.share(clip.handles.getPtrConst(h), clip.valueOf(c, h)) else 0,
        .tempo => return tempoShare(@floatCast(Timeline.tempoOf(s, Timeline.tempoHere(s)))),
        else => return 0,
    }
}
const modes = @as(comptime_int, std.enums.values(Hands.Mode).len);
/// Brings a knob or a choice to a share of its way. `at` is the time.
pub fn put(s: *Session, to: Target, share: f32, at: u64) void {
    switch (to) {
        .setting => |x| {
            const m = s.patch.find(x.id) orelse return;
            const k = Hands.Knob{ .id = x.id, .index = x.index };
            if (m.about.params[x.index].labels == null) {
                Hands.hold(s, k, at);
                return Hands.turn(s, k, share);
            }
            Hands.pick(s, k, @intFromFloat(m.valueAt(x.index, share)));
            // It could be a solo.
            s.balance();
        },
        .mode => |id| if (stripOf(s, id)) |i| s.setMode(i, @fromBackingInt(@intFromFloat(@round(std.math.clamp(share, 0, 1) * (modes - 1))))),
        .tempo => Timeline.setTempo(s, Timeline.tempoHere(s), @floatFromInt(tempoAt(share))),
        .handle => |h| clip.set(s, h, style.valueAt(clip.handles.getPtrConst(h), std.math.clamp(share, 0, 1))),
        .option => |i| {
            const id: Options.Id = @fromBackingInt(@intCast(i));
            s.bounce.picked.set(id, optionAt(id, share));
        },
        else => {},
    }
}
pub fn optionAt(id: Options.Id, share: f32) u8 {
    return @intFromFloat(@round(std.math.clamp(share, 0, 1) * @as(f32, @floatFromInt(Options.about(id).values.len - 1))));
}
/// Turns a knob or a choice by some steps of an endless knob, or on to the next
/// choice.
pub fn turn(s: *Session, l: *Link, by: i32) void {
    if (l.to == .option) {
        const id: Options.Id = @fromBackingInt(@intCast(l.to.option));
        const last: i32 = @intCast(Options.about(id).values.len - 1);
        const v = @as(i32, s.bounce.picked.get(id)) + by;
        return s.bounce.picked.set(id, @intCast(if (l.way == .toggle) @mod(v, last + 1) else std.math.clamp(v, 0, last)));
    }
    if (l.to == .mode) {
        const i = stripOf(s, l.to.mode) orelse return;
        const v = @as(i32, @backingInt(s.strips.items[i].mode)) + by;
        return s.setMode(i, @fromBackingInt(@intCast(if (l.way == .toggle) @mod(v, modes) else std.math.clamp(v, 0, modes - 1))));
    }
    const now = current(s, l.to);
    const n: f32 = @floatFromInt(by);
    const from = @min(l.low, l.high);
    const to = @max(l.low, l.high);
    if (l.to == .handle) {
        const p = clip.handles.getPtrConst(l.to.handle);
        return follow(s, l, now, n * @max((to - from) / 128, 0.5 / @as(f32, @floatFromInt(p.max - p.min))), from, to);
    }
    if (l.to == .setting) if (s.patch.find(l.to.setting.id)) |m| {
        const x = l.to.setting;
        const p = &m.about.params[x.index];
        if (p.labels) |all| {
            const last: i32 = @intCast(all.len - 1);
            const v = m.nearest(x.index) + by;
            // A button goes round, and a knob ends.
            Hands.pick(s, .{ .id = x.id, .index = x.index }, if (l.way == .toggle) @mod(v, last + 1) else std.math.clamp(v, 0, last));
            return s.balance();
        }
        // Whatever has only a few steps does not take many turns.
        const size = @max((to - from) / 128, 0.5 / @as(f32, @floatFromInt(@max(1, p.max - p.min))));
        return follow(s, l, now, n * size, from, to);
    };
    follow(s, l, now, n / (Session.fastest - Session.slowest), from, to);
}
/// Small steps add up, although most settings only know whole numbers.
fn follow(s: *Session, l: *Link, now: f32, by: f32, from: f32, to: f32) void {
    if (l.got != now) l.aim = now;
    place(s, l, std.math.clamp(l.aim + by, from, to));
}
pub fn place(s: *Session, l: *Link, share: f32) void {
    l.aim = share;
    put(s, l.to, share, l.turned);
    l.got = current(s, l.to);
}
/// What a lamp beside the control shows. Clips blink while they wait.
pub fn lamp(s: *const Session, l: *const Link, beat: f64) u7 {
    switch (l.to) {
        .clip => |x| {
            const i = stripOf(s, x.id) orelse return 0;
            const c = s.at(.{ .strip = i, .scene = x.scene });
            return switch (grid.look(s, .{ .strip = i, .scene = x.scene })) {
                .empty => 0,
                .idle => if (c != null and c.?.recording()) 127 else 1,
                .waits => if (@mod(beat, 1) < 0.5) 127 else 0,
                .plays => 127,
            };
        },
        // Whether it is the one that is heard in the open section.
        .use => |number| {
            const c = s.sound() orelse return 0;
            const take = if (number == 0) Takes.silence else c.comp.find(number) orelse return 0;
            return if (c.comp.parts[Takes.section(c)].take == take) 127 else 1;
        },
        // Something waits for the timeline, or is on its way there.
        .home => |id| return if (stripOf(s, id)) |i| (if (Session.Groups.astray(s, i)) 127 else 0) else 0,
        .time => |deed| switch (deed) {
            .back => return for (0..s.strips.items.len) |i| {
                if (s.astray(i)) break 127;
            } else 0,
            .write => if (s.chronicle.state == .waits or s.chronicle.state == .ends) return if (@mod(beat, 1) < 0.5) 127 else 0,
            else => {},
        },
        else => {},
    }
    const now = current(s, l.to);
    switch (sortOf(s, l.to) orelse return 0) {
        .button => return 0,
        .onoff => return if (now >= 0.5) 127 else 0,
        .knob, .choice => {
            const width = l.high - l.low;
            if (@abs(width) < 0.001) return 0;
            return @intFromFloat(@round(std.math.clamp((now - l.low) / width, 0, 1) * 127));
        },
    }
}
/// The message that lights it.
pub fn message(x: *const Source, v: u7) [3]u8 {
    return switch (x.kind) {
        .note => .{ 0x90 | @as(u8, x.channel), x.number, v },
        .control => .{ 0xb0 | @as(u8, x.channel), x.number, v },
        .program => .{ 0xc0 | @as(u8, x.channel), x.number, 0 },
        .pressure => .{ 0xd0 | @as(u8, x.channel), v, 0 },
        .bend => .{ 0xe0 | @as(u8, x.channel), v, v },
    };
}

const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const near = std.testing.expectApproxEqAbs;
fn cc(value: u14) Call {
    return .{ .kind = .control, .number = 20, .value = value };
}
test "messages become calls" {
    try equal(Call{ .port = 2, .time = 9, .channel = 3, .kind = .control, .number = 7, .value = 100 }, Call.from(2, 9, .{ 0xb3, 7, 100 }).?);
    try equal(0, Call.from(0, 0, .{ 0x82, 60, 90 }).?.value);
    try equal(8192, Call.from(0, 0, .{ 0xe0, 0, 64 }).?.value);
    try near(1, Call.from(0, 0, .{ 0xe0, 127, 127 }).?.share(), 1e-6);
    try equal(33, Call.from(0, 0, .{ 0xd0, 33, 0 }).?.value);
    try equal(null, Call.from(0, 0, .{ 0xb0, 123, 0 }));
    try equal(null, Call.from(0, 0, .{ 0xa0, 60, 10 }));
    var used = std.StaticBitSet(words * 64).empty;
    for (std.enums.values(Kind)) |k| for (0..if (k == .bend or k == .pressure) 1 else 128) |n| {
        const b = bit(k, @intCast(n));
        try expect(!used.isSet(b));
        used.set(b);
    };
}
test "buttons, switches and knobs understand the same control in their own way" {
    var l = Link{ .from = .{}, .to = .play, .way = .toggle };
    // A button that says 127 when it is pressed and 0 when it is let go.
    try equal(Deed.press, read(&l, &cc(127), .button, 0, .jump));
    try equal(Deed.nothing, read(&l, &cc(0), .button, 0, .jump));
    try equal(Deed{ .on = true }, read(&l, &cc(127), .onoff, 0, .jump));
    try equal(Deed.nothing, read(&l, &cc(0), .onoff, 1, .jump));
    try equal(Deed{ .on = false }, read(&l, &cc(127), .onoff, 1, .jump));
    // A fader across the middle presses once.
    _ = read(&l, &cc(0), .button, 0, .jump);
    var presses: usize = 0;
    for (0..128) |v| presses += @intFromBool(read(&l, &cc(@intCast(v)), .button, 0, .jump) == .press);
    try equal(1, presses);
    // Only as long as it is held.
    l = .{ .from = .{ .kind = .note }, .to = .play };
    const key = Call{ .kind = .note, .number = 60, .value = 40 };
    const let = Call{ .kind = .note, .number = 60, .value = 0 };
    try equal(Deed{ .on = true }, read(&l, &key, .onoff, 0, .jump));
    try equal(Deed{ .on = false }, read(&l, &let, .onoff, 1, .jump));
    // A key throws a knob from one end to the other.
    l.way = .toggle;
    l.low = 0.2;
    l.high = 0.7;
    try equal(Deed{ .set = 0.7 }, read(&l, &key, .knob, 0.1, .jump));
    try equal(Deed.nothing, read(&l, &let, .knob, 0.7, .jump));
    try equal(Deed{ .set = 0.2 }, read(&l, &key, .knob, 0.7, .jump));
    try equal(Deed{ .by = 1 }, read(&l, &key, .choice, 0.7, .jump));
}
test "a control takes over a target in three ways" {
    // At once.
    var l = Link{ .from = .{}, .to = .tempo, .low = 1, .high = 0 };
    try near(0.25, read(&l, &.{ .kind = .bend, .value = 12287 }, .knob, 0.9, .jump).set, 1e-3);
    // Once it was where the target is.
    l = .{ .from = .{}, .to = .tempo };
    var now: f32 = 0.5;
    for ([_]u14{ 10, 40, 60 }) |v| try equal(Deed.nothing, read(&l, &cc(v), .knob, now, .pickup));
    for ([_]u14{ 66, 90, 20 }) |v| {
        now = read(&l, &cc(v), .knob, now, .pickup).set;
        l.got = now;
        try near(@as(f32, @floatFromInt(v)) / 127, now, 1e-6);
    }
    // The mouse has turned it in the meantime.
    now = 0.8;
    try equal(Deed.nothing, read(&l, &cc(30), .knob, now, .pickup));
    try equal(Deed.nothing, read(&l, &cc(80), .knob, now, .pickup));
    try expect(read(&l, &cc(110), .knob, now, .pickup) == .set);
    // Both arrive at the end together, and never apart from there on.
    for ([_]bool{ true, false }) |up| {
        l = .{ .from = .{}, .to = .tempo };
        now = if (up) 0.2 else 0.7;
        const goal: f32 = if (up) 1 else 0;
        try equal(Deed.nothing, read(&l, &cc(if (up) 90 else 30), .knob, now, .scale));
        var v: u14 = if (up) 90 else 30;
        while (v != if (up) @as(u14, 127) else 0) {
            if (up) v += 1 else v -= 1;
            const next = read(&l, &cc(v), .knob, now, .scale).set;
            try expect(@abs(next - now) < 0.03);
            try expect(if (up) next > now else next < now);
            now = next;
            l.aim = now;
            l.got = now;
        }
        try near(goal, now, 1e-5);
        now = read(&l, &cc(64), .knob, now, .scale).set;
        try near(64.0 / 127.0, now, 1e-6);
    }
}
test "endless knobs are recognized, whatever they say for a step back" {
    // Right three times, then left twice.
    for ([_][5]u14{ .{ 1, 1, 1, 127, 126 }, .{ 65, 65, 65, 63, 62 }, .{ 1, 1, 1, 65, 66 } }) |says| {
        var l = Link{ .from = .{}, .to = .tempo };
        for (says[0..3]) |v| l.sense(&cc(v));
        try equal(Way.relative, l.way);
        for (says, [_]i32{ 1, 1, 1, -1, -2 }) |v, by| try equal(Deed{ .by = by }, read(&l, &cc(v), .knob, 0.5, .pickup));
        for (says, [_]i32{ 1, 1, 1, -1, -2 }) |v, by| try equal(Deed{ .by = by }, read(&l, &cc(v), .knob, 0.5, .pickup));
    }
    // Left first. Only the third kind is taken for another one until it turns.
    for ([_][3]u14{ .{ 127, 127, 1 }, .{ 63, 63, 65 } }) |says| {
        var l = Link{ .from = .{}, .to = .tempo, .way = .relative };
        for (says, [_]i32{ -1, -1, 1 }) |v, by| try equal(Deed{ .by = by }, read(&l, &cc(v), .knob, 0.5, .jump));
    }
    var l = Link{ .from = .{}, .to = .tempo, .way = .relative };
    _ = read(&l, &cc(65), .knob, 0.5, .jump);
    try equal(Deed{ .by = 1 }, read(&l, &cc(1), .knob, 0.5, .jump));
    try equal(Deed{ .by = -1 }, read(&l, &cc(65), .knob, 0.5, .jump));
    // An ordinary knob is none, however slowly it is turned.
    l = .{ .from = .{}, .to = .tempo };
    for ([_]u14{ 60, 61, 62, 63, 64, 65, 66, 65, 64, 63 }) |v| l.sense(&cc(v));
    try equal(Way.absolute, l.way);
}
