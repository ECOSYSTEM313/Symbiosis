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

/// The last three are put together from several messages: a knob that speaks in two
/// halves, and what synths call their parameters, free ones or those that all of them
/// share.
pub const Kind = enum {
    note,
    control,
    program,
    bend,
    pressure,
    fine,
    nrpn,
    rpn,
    /// How hard one key is held. It belongs to the link of that key.
    touch,
    /// Whether it has more than 128 steps.
    pub fn wide(k: Kind) bool {
        return switch (k) {
            .bend, .fine, .nrpn, .rpn => true,
            else => false,
        };
    }
    pub fn numbered(k: Kind) bool {
        return k == .nrpn or k == .rpn;
    }
};
/// One bit for everything on a channel that can be mapped.
pub const words = (4 * 128 + 2 + 63) / 64;
/// A message that belongs to the mapping. Releases have the value zero.
pub const Call = struct {
    /// The receiving endpoint at enqueue time. A replacement can reuse its slot.
    endpoint: u32 = 0,
    /// Per input and channel, counting even messages outside the mapping.
    ordinal: u32 = 0,
    /// A pad-mode change must precede the next pad even in a single packet.
    xl_template: ?u4 = null,
    apc_report: ?@import("surface/apc64_report.zig").Event = null,
    time: u64 = 0,
    port: u8 = 0,
    channel: u4 = 0,
    kind: Kind,
    number: u14 = 0,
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
            0xa0 => .touch,
            0xd0 => .pressure,
            0xe0 => .bend,
            else => return null,
        };
        switch (c.kind) {
            .note => if (x[0] & 0xf0 == 0x80) {
                c.value = 0;
            },
            .control, .touch => {},
            .program => c.value = 127,
            .pressure => {
                c.value = a;
                c.number = 0;
            },
            .bend => {
                c.value = @as(u14, b) << 7 | a;
                c.number = 0;
            },
            .fine, .nrpn, .rpn => unreachable,
        }
        return c;
    }
    /// Only for what is a message of its own.
    pub fn key(c: *const Call) usize {
        return bit(c.kind, @intCast(c.number));
    }
    /// How far it is turned or pressed, from 0 to 1.
    pub fn share(c: *const Call) f32 {
        return @as(f32, @floatFromInt(c.value)) / @as(f32, if (c.kind.wide()) 16383 else 127);
    }
};
fn bit(kind: Kind, number: u7) usize {
    return switch (kind) {
        .note, .control, .program => @as(usize, @backingInt(kind)) * 128 + number,
        .bend => 384,
        .pressure => 385,
        .touch => 386 + @as(usize, number),
        .fine, .nrpn, .rpn => unreachable,
    };
}
/// The messages that a control is made of, by the bits of `Midi.taken`.
pub fn claims(x: *const Source, buf: *[6]usize) []const usize {
    if (x.xd()) {
        buf[0] = bit(.control, 63);
        buf[1] = bit(.control, @intCast(x.number));
        return buf[0..2];
    }
    const numbers: []const u7 = switch (x.kind) {
        .fine => &.{ @intCast(x.number & 31), @intCast(x.number & 31 | 32) },
        .nrpn => &.{ 98, 99, 6, 38, 96, 97 },
        .rpn => &.{ 100, 101, 6, 38, 96, 97 },
        else => {
            buf[0] = bit(x.kind, @intCast(x.number & 127));
            return buf[0..1];
        },
    };
    for (numbers, buf[0..numbers.len]) |n, *b| b.* = bit(.control, n);
    return buf[0..numbers.len];
}
/// What a link needs besides: a key that is pressed further.
pub fn further(l: *const Link) ?usize {
    return if (l.from.kind == .note and l.way == .press) bit(.touch, @intCast(l.from.number & 127)) else null;
}
/// Puts together what comes in several messages, on one channel of one device.
pub const Ear = struct {
    /// The coarse halves of the first 32 controls.
    half: [32]u7 = @splat(0),
    /// Which parameter is meant, if one is, and where it was last.
    parts: [2]u7 = .{ 127, 127 },
    shared: bool = false,
    value: u14 = 0,
    /// This device sends the fine half as well, so the coarse one alone means nothing yet.
    both: bool = false,
    /// A coarse half has come, and the fine one has not.
    waits: bool = false,

    /// What this message completes, if it does.
    pub fn hear(e: *Ear, c: *const Call) ?Call {
        if (c.kind != .control) return null;
        const v: u7 = @intCast(c.value);
        switch (c.number) {
            98...101 => {
                const late = e.finishes(c);
                const before = .{ e.parts, e.shared };
                e.shared = c.number >= 100;
                e.parts[if (c.number & 1 == 1) 0 else 1] = v;
                if (!std.meta.eql(before, .{ e.parts, e.shared })) e.value = 0;
                return late;
            },
            6 => {
                const late = e.finishes(c);
                e.value = @as(u14, v) << 7 | (e.value & 127);
                if (e.both) {
                    e.waits = true;
                    return late;
                }
                e.value &= ~@as(u14, 127);
                return e.parameter(c);
            },
            38 => {
                // Without a parameter this is the finer half of knob 6.
                if (e.parts[0] == 127 and e.parts[1] == 127) return .{ .time = c.time, .port = c.port, .channel = c.channel, .kind = .fine, .number = 6, .value = e.value & ~@as(u14, 127) | v };
                e.both = true;
                e.waits = false;
                e.value = e.value & ~@as(u14, 127) | v;
                return e.parameter(c);
            },
            96, 97 => {
                if (c.number == 96) e.value +|= 1 else e.value -|= 1;
                return e.parameter(c);
            },
            0...5, 7...31 => {
                e.half[@intCast(c.number)] = v;
                return null;
            },
            32...37, 39...63 => {
                const n: u5 = @intCast(c.number - 32);
                return .{ .time = c.time, .port = c.port, .channel = c.channel, .kind = .fine, .number = n, .value = @as(u14, e.half[n]) << 7 | v };
            },
            else => return null,
        }
    }
    /// If the fine half never came, the coarse one was all of it.
    fn finishes(e: *Ear, c: *const Call) ?Call {
        if (!e.waits) return null;
        e.waits = false;
        e.both = false;
        e.value &= ~@as(u14, 127);
        return e.parameter(c);
    }
    fn parameter(e: *const Ear, c: *const Call) ?Call {
        // Both at their end: nothing is meant any more.
        if (e.parts[0] == 127 and e.parts[1] == 127) return null;
        return .{ .time = c.time, .port = c.port, .channel = c.channel, .kind = if (e.shared) .rpn else .nrpn, .number = @as(u14, e.parts[0]) << 7 | e.parts[1], .value = e.value };
    }
};

/// What is turned or pressed.
pub const Source = struct {
    /// A display label and the exact fallback for ports without a persistent ID.
    device: Label = .{},
    /// A nonzero CoreMIDI input ID wins even if a duplicate port's label changes.
    /// Null identifies an older assignment. Only an unnamed legacy source is global.
    input: ?i32 = null,
    /// Manual MAP controls may receive feedback. Discovered synths stay input-only.
    manual: bool = false,
    /// The Launch Control XL template number, independent of the transmitted channel.
    xl_template: ?u4 = null,
    channel: u4 = 0,
    kind: Kind = .control,
    number: u14 = 0,
    /// The largest value of a parameter, for not all of them use all the way.
    top: u14 = 16383,

    /// Older CC links use just the high byte. Only explicitly wide xd knob
    /// assignments also own the CC 63 prefix on their channel.
    pub fn xd(x: *const Source) bool {
        return x.kind == .control and x.top == 1023 and Module.Courier.xdCCNumber(x.number);
    }
    pub fn same(a: *const Source, b: *const Source) bool {
        return a.input == b.input and a.manual == b.manual and a.xl_template == b.xl_template and a.channel == b.channel and a.kind == b.kind and a.number == b.number and a.xd() == b.xd() and std.mem.eql(u8, a.device.text(), b.device.text());
    }
    /// As it is written on the control, if there is room for so little.
    pub fn text(x: *const Source, buf: *[16]u8) []const u8 {
        const names = [_][]const u8{ "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B" };
        return switch (x.kind) {
            .note => std.fmt.bufPrint(buf, "{s}{d}", .{ names[x.number % 12], @as(i32, x.number / 12) - 1 }),
            .fine => std.fmt.bufPrint(buf, "CC{d}+", .{x.number}),
            .nrpn => std.fmt.bufPrint(buf, "NR{d}", .{x.number}),
            .rpn => std.fmt.bufPrint(buf, "RP{d}", .{x.number}),
            .control => std.fmt.bufPrint(buf, "CC{d}{s}", .{ x.number, if (x.xd()) " 10b" else "" }),
            .program => std.fmt.bufPrint(buf, "PC{d}", .{@as(u32, x.number) + 1}),
            .bend => std.fmt.bufPrint(buf, "Bend", .{}),
            .pressure, .touch => std.fmt.bufPrint(buf, "Press", .{}),
        } catch unreachable;
    }
};
/// What it does. Tracks and effects go by the numbers of their modules, so that
/// a link stays with them wherever they move.
pub const Show = enum { previous, next, launch, stop, backup };
pub const Target = union(enum) {
    show: Show,
    section: u32,
    dj: @import("decks.zig").Target,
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
    recall,
    warp_edit,
    song_lanes,
    lane_range,
    lane_smooth,
    lane_reset,
    tempo,
    tap,
    follow,
    /// These follow the performance view's selected page and pitch or drum.
    step: u4,
    sequence: enum { previous, next, lower, higher, toggle },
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
/// The last one is for keys: it follows how hard the key is held, and goes back when it
/// is let go.
pub const Way = enum { absolute, toggle, relative, press };
pub const Takeover = enum { jump, pickup, scale };
/// How endless knobs say how far they were turned back: as 127, 126, or as 63,
/// 62, or as 65, 66.
pub const Code = enum { unknown, two, offset, sign };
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
    before_time: ?u64 = null,
    /// What the lamp shows, if it is known, and when the control was moved last.
    lit: ?u14 = null,
    turned: u64 = 0,

    pub fn same(a: *const Link, b: *const Link) bool {
        return a.from.same(&b.from) and std.meta.eql(a.to, b.to) and a.low == b.low and a.high == b.high and a.way == b.way;
    }
    /// The same link, but nothing is known of where its control is.
    pub fn fresh(l: *const Link) Link {
        return .{ .from = l.from, .to = l.to, .low = l.low, .high = l.high, .way = l.way, .code = l.code, .sure = l.sure, .small = l.small };
    }
    /// How far a new one goes.
    pub fn bound(l: *Link) void {
        // So that each step of a knob is one beat in a minute.
        if (l.to != .tempo) return;
        l.low = tempoShare(60);
        l.high = tempoShare(187);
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
    pub fn steps(l: *Link, value: u14) i32 {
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
    if (l.way == .press) {
        const v = if (c.kind == .touch) c.share() else 0;
        l.held = v != 0;
        return if (sort == .knob) .{ .set = l.low + v * (l.high - l.low) } else .nothing;
    }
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
    l.bound();
    return l;
}
fn wayFor(kind: Kind, sort: Sort) Way {
    return switch (kind) {
        .note, .program => .toggle,
        .control => if (sort == .onoff) .toggle else .absolute,
        .bend, .pressure, .touch => .absolute,
        .fine, .nrpn, .rpn => if (sort == .onoff) .toggle else .absolute,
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
        .section => |id| return if (s.time.set.index(id) != null) .button else null,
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
        .dj => |k| return if (k.number >= 6) null else if (k.op.continuous()) .knob else .button,
        .tempo, .handle => return .knob,
        else => return .button,
    }
}
fn tempoShare(bpm: f32) f32 {
    return std.math.clamp((bpm - Session.slowest) / (Session.fastest - Session.slowest), 0, 1);
}
pub fn tempoAt(share: f32) u32 {
    return @intFromFloat(@round(Session.slowest + std.math.clamp(share, 0, 1) * (Session.fastest - Session.slowest)));
}
/// Where a target is, as a share of its way. Buttons are nowhere.
pub fn current(s: *const Session, to: Target) f32 {
    switch (to) {
        .dj => |k| return @import("decks.zig").current(s, k),
        .setting => |x| {
            const m = s.patch.find(x.id) orelse return 0;
            return m.shareAt(x.index, m.baseValue(x.index));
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
        .tempo => return tempoShare(@floatCast(s.engine.speed())),
        else => return 0,
    }
}
const modes = @as(comptime_int, std.enums.values(Hands.Mode).len);
/// Brings a knob or a choice to a share of its way. `at` is the time.
pub fn put(s: *Session, to: Target, share: f32, at: u64) void {
    switch (to) {
        .dj => |k| return @import("decks.zig").set(s, k, share),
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
        .tempo => Timeline.performTempo(s, Timeline.tempoHere(s), @floatFromInt(tempoAt(share))),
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
    if (l.to == .dj and l.to.dj.op == .jog) {
        if (@import("decks.zig").get(s, l.to.dj.number)) |t| t.deck.send(.{ .jog = @as(f64, @floatFromInt(by)) / 450 });
        return;
    }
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
            const v = m.baseNearest(x.index) + by;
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
        .section => |id| {
            if (s.engine.queued_section.load(.acquire) == id) return if (@mod(beat, 1) < 0.5) 127 else 0;
            return if (s.engine.on_stage.load(.acquire) == id) 127 else 1;
        },
        .show => |action| if (action == .backup) return if (s.engine.backup.load(.acquire) != 0) 127 else 0,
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
/// The same in as many steps as the control has, so that a motor finds its place.
pub fn level(s: *const Session, l: *const Link, beat: f64) u14 {
    if (!l.from.kind.wide()) return lamp(s, l, beat);
    if (sortOf(s, l.to) == .knob) {
        const width = l.high - l.low;
        if (@abs(width) < 0.001) return 0;
        return @intFromFloat(@round(std.math.clamp((current(s, l.to) - l.low) / width, 0, 1) * 16383));
    }
    const v: u14 = lamp(s, l, beat);
    return v << 7 | v;
}
/// The messages that light it.
pub fn messages(x: *const Source, v: u14, out: *[4][3]u8) []const [3]u8 {
    const channel: u8 = x.channel;
    const a: u8 = @intCast(x.number & 127);
    const high: u8 = @intCast(v >> 7);
    const low: u8 = @intCast(v & 127);
    switch (x.kind) {
        .note => out[0] = .{ 0x90 | channel, a, low },
        .control => out[0] = .{ 0xb0 | channel, a, low },
        .program => out[0] = .{ 0xc0 | channel, a, 0 },
        .pressure => out[0] = .{ 0xd0 | channel, low, 0 },
        .touch => out[0] = .{ 0xa0 | channel, a, low },
        .bend => out[0] = .{ 0xe0 | channel, low, high },
        .fine => {
            out[0..2].* = .{ .{ 0xb0 | channel, a & 31, high }, .{ 0xb0 | channel, a & 31 | 32, low } };
            return out[0..2];
        },
        .nrpn, .rpn => {
            const y: u32 = (@as(u32, v) * x.top + 8191) / 16383;
            const first: u8 = if (x.kind == .nrpn) 99 else 101;
            out.* = .{ .{ 0xb0 | channel, first, @intCast(x.number >> 7) }, .{ 0xb0 | channel, first - 1, a }, .{ 0xb0 | channel, 6, @intCast(y >> 7) }, .{ 0xb0 | channel, 38, @intCast(y & 127) } };
            return out;
        },
    }
    return out[0..1];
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
    try equal(Call{ .kind = .touch, .number = 60, .value = 10 }, Call.from(0, 0, .{ 0xa0, 60, 10 }).?);
    var used = std.StaticBitSet(words * 64).empty;
    for ([_]Kind{ .note, .control, .program, .bend, .pressure, .touch }) |k| for (0..if (k == .bend or k == .pressure) 1 else 128) |n| {
        const b = bit(k, @intCast(n));
        try expect(!used.isSet(b));
        used.set(b);
    };
}
test "halves and numbers are put together, whoever sends them and in whatever way" {
    var e = Ear{};
    const say = struct {
        fn f(x: *Ear, number: u7, value: u7) ?Call {
            return x.hear(&.{ .kind = .control, .channel = 2, .number = number, .value = value });
        }
    }.f;
    // A knob in two halves. Later only the finer one comes.
    try equal(null, say(&e, 20, 64));
    try equal(Call{ .kind = .fine, .channel = 2, .number = 20, .value = 64 << 7 | 5 }, say(&e, 52, 5).?);
    try equal(64 << 7 | 6, say(&e, 52, 6).?.value);
    // Without a number, 6 and 38 are such a knob as well.
    try equal(null, say(&e, 6, 1));
    try equal(Call{ .kind = .fine, .channel = 2, .number = 6, .value = 1 << 7 | 9 }, say(&e, 38, 9).?);
    // A parameter with a coarse value only.
    try equal(null, say(&e, 99, 1));
    try equal(null, say(&e, 98, 8));
    try equal(Call{ .kind = .nrpn, .channel = 2, .number = 136, .value = 40 << 7 }, say(&e, 6, 40).?);
    // One with both. From the second time on nothing jumps in between.
    for (0..3) |i| {
        const coarse = say(&e, 6, 41);
        if (i > 0) try equal(null, coarse);
        try equal(41 << 7 | 3, say(&e, 38, 3).?.value);
    }
    try equal(41 << 7 | 4, say(&e, 96, 0).?.value);
    try equal(41 << 7 | 3, say(&e, 97, 0).?.value);
    // Another parameter of the same device does not jump either.
    _ = say(&e, 98, 9);
    try equal(null, say(&e, 6, 0));
    try equal(Call{ .kind = .nrpn, .channel = 2, .number = 137, .value = 77 }, say(&e, 38, 77).?);
    // If the fine half does not come after all, the next message tells.
    try equal(null, say(&e, 6, 5));
    try equal(Call{ .kind = .nrpn, .channel = 2, .number = 137, .value = 5 << 7 }, say(&e, 101, 0).?);
    // The shared ones are others with the same number, and nothing is known of them.
    _ = say(&e, 100, 0);
    try equal(Call{ .kind = .rpn, .channel = 2, .number = 0, .value = 12 << 7 }, say(&e, 6, 12).?);
    _ = say(&e, 101, 127);
    _ = say(&e, 100, 127);
    try equal(null, say(&e, 6, 12));
    // What is sent comes back as the same.
    var out: [4][3]u8 = undefined;
    for ([_]Source{ .{ .kind = .fine, .number = 9, .channel = 4 }, .{ .kind = .nrpn, .number = 1000, .channel = 4 }, .{ .kind = .rpn, .number = 1, .channel = 4 } }) |x| {
        var ear = Ear{};
        for ([_]u14{ 0, 1, 127, 128, 9000, 16383 }) |v| {
            var got: ?Call = null;
            for (messages(&x, v, &out)) |m| got = ear.hear(&Call.from(0, 0, m).?) orelse got;
            try equal(Call{ .kind = x.kind, .number = x.number, .channel = 4, .value = v }, got.?);
        }
    }
    try equal([3]u8{ 0xb4, 38, 127 }, messages(&.{ .kind = .nrpn, .channel = 4, .top = 127 }, 16383, &out)[3]);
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
