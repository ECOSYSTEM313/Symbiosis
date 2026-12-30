//! A patch for Pure Data as an instrument, an effect or a player.
//!
//! The controls on the patch are its settings. The song keeps the patch with all that it
//! needs, so it sounds the same on a computer without it. While a patch is worked on in
//! Pd it is read again whenever it is saved, and the new one takes the place of the old
//! between two blocks. What may go wrong in a patch is held off by pd/machine.zig.
const std = @import("std");
const sig = @import("../signal.zig");
const midi = @import("midi");
const common = @import("common.zig");
const Label = @import("../label.zig");
const Entry = @import("../plugin.zig").Entry;
pub const Machine = @import("pd/machine.zig");
pub const Package = @import("pd/package.zig");
pub const Drawing = @import("pd/drawing.zig");
pub const Draft = @import("pd/draft.zig");
const Parameter = common.Parameter;
const Desk = common.Desk;
const Atomic = @import("wide").Value;
const Pd = @This();
pub const possible = Machine.possible;
pub const Line = Machine.Line;

/// Patches that come with this program. Their path begins with this.
pub const own = "symbiosis:";
const Starter = struct { name: []const u8, files: []const Package.File };
fn part(comptime name: []const u8) Package.File {
    return .{ .name = name, .data = @embedFile("pd/patches/" ++ name) };
}
pub const starters = [_]Starter{
    .{ .name = "Sea Anemone", .files = &.{ part("Sea Anemone.pd"), part("anemone-voice.pd") } },
    .{ .name = "Blowhole", .files = &.{part("Blowhole.pd")} },
    .{ .name = "Fiddler Crab", .files = &.{part("Fiddler Crab.pd")} },
    // Almost nothing, to begin a patch of one's own with.
    .{ .name = "Empty Shell", .files = &.{part("Empty Shell.pd")} },
    .{ .name = "Rock Pool", .files = &.{part("Rock Pool.pd")} },
};
/// What a new patch begins as.
pub fn blank(sort: Entry.Sort) Entry {
    const name = if (sort == .effect) "Rock Pool" else "Empty Shell";
    return .{ .id = .{ .pd = .from(name) }, .maker = .from(maker), .name = .from(name), .sort = if (sort == .effect) .effect else .instrument, .path = if (sort == .effect) own ++ "Rock Pool" else own ++ "Empty Shell" };
}
/// Those that everybody has.
pub fn list(alloc: std.mem.Allocator, all: *std.ArrayList(Entry)) !void {
    if (!possible) return;
    inline for (&starters) |*s| {
        var p = try unpack(alloc, s);
        defer p.deinit();
        try all.append(alloc, .{ .id = .{ .pd = .from(s.name) }, .maker = .from(maker), .name = .from(s.name), .sort = p.about().sort().?, .path = own ++ s.name });
    }
}
fn unpack(alloc: std.mem.Allocator, s: *const Starter) !Package {
    var p = Package.init(alloc);
    errdefer p.deinit();
    for (s.files) |f| try p.add(f.name, f.data);
    return p;
}
const maker = "Pure Data";
/// What a file is, without running it. Nothing for one that is only a part of others.
pub fn look(alloc: std.mem.Allocator, path: []const u8, all: *std.ArrayList(Entry)) !void {
    const folder = std.fs.path.dirname(path) orelse return error.PluginMissing;
    var p = try Package.gather(alloc, folder, std.fs.path.basename(path));
    defer p.deinit();
    const a = p.about();
    if (a.part) return;
    const name = std.fs.path.stem(path);
    try all.append(alloc, .{ .id = .{ .pd = .from(name) }, .maker = .from(maker), .name = .from(name), .sort = a.sort() orelse return, .path = path });
}

/// A patch that runs, and where its files are.
const Room = struct {
    machine: *Machine,
    /// A folder of its own, that goes with it.
    folder: ?[:0]u8 = null,
    /// Where each knob is to go, and whether the patch has heard about it.
    want: []Atomic(f32),
    asked: []Atomic(bool),
    about: Package.About,

    fn close(r: *const Room, alloc: std.mem.Allocator) void {
        r.machine.close();
        if (r.folder) |f| {
            Machine.removeFolder(f);
            alloc.free(f);
        }
        alloc.free(r.want);
        alloc.free(r.asked);
    }
    fn ask(r: *const Room, i: usize, v: f32) void {
        r.want[i].store(v, .monotonic);
        r.asked[i].store(true, .release);
    }
};
const Key = struct { on: bool, pitch: u7, velocity: u7, channel: u4 };
const Event = union(enum) { key: Key, turn: struct { number: u8, value: f32, pitch: ?u7, channel: u4 } };

alloc: std.mem.Allocator,
desk: *Desk,
name: Label = .{},
hears: bool = false,
ins: u32 = 0,
late: u32 = 0,
buses: common.Buses = .{},
values: common.Values = .{},
parameters: []const Parameter = &.{},
// Main thread.
room: Room,
/// It takes the place of the other as soon as the audio thread lets go.
next: ?Room = null,
package: Package,
/// The file that it came from, or nothing.
path: []u8,
/// It is read again whenever that file changes.
linked: bool,
stamp: u64 = 0,
checked: u64 = 0,
needs_scan: Atomic(bool) = .init(false),
/// What the patch has said.
lines: std.ArrayList(Line) = .empty,
/// Another number whenever the patch is another one, or runs anew.
version: u32 = 0,
/// For Undo: what the patch was when somebody last asked, and at which version.
draft: ?*Draft = null,
drafted: u32 = 0,
/// Counts up with every line, for whoever draws them.
heard: usize = 0,
shown: usize = 0,
/// The user allows this patch to write files and to use the network. Never saved.
free: bool = false,
// Audio thread.
events: [512]Event = undefined,
event_count: usize = 0,
/// Frames of a block that is not full, once somebody asks for less than one.
fill: ?usize = null,
gathered: [Machine.inputs][2][sig.block]f32 = @splat(@splat(@splat(0))),
ready: [1 + common.more_outs][2][sig.block]f32 = @splat(@splat(@splat(0))),
fresh: bool = true,

comptime {
    std.debug.assert(sig.block == Machine.block);
}

/// Main thread. From a file, or one of our own.
pub fn open(alloc: std.mem.Allocator, _: Label, path: []const u8, desk: *Desk) !*Pd {
    if (!possible) return error.PluginMissing;
    if (std.mem.startsWith(u8, path, own)) {
        const s = for (&starters) |*s| {
            if (std.mem.eql(u8, s.name, path[own.len..])) break s;
        } else return error.PluginMissing;
        return begin(alloc, desk, try unpack(alloc, s), path, false, &.{});
    }
    if (!std.fs.path.isAbsolute(path)) return error.PluginMissing;
    const p = Package.gather(alloc, std.fs.path.dirname(path).?, std.fs.path.basename(path)) catch |e| return if (e == error.OutOfMemory) e else error.PluginMissing;
    return begin(alloc, desk, p, path, true, &.{});
}
/// As a song has kept it. The path only says where it came from.
pub fn openState(alloc: std.mem.Allocator, state: []const u8, path: []const u8, desk: *Desk) !*Pd {
    if (!possible) return error.PluginMissing;
    const d = try Package.decode(alloc, state);
    defer alloc.free(d.settings);
    return begin(alloc, desk, d.package, path, false, d.settings);
}
/// The package is ours from here on, whatever happens.
fn begin(alloc: std.mem.Allocator, desk: *Desk, given: Package, path: []const u8, linked: bool, now: []const Package.Setting) !*Pd {
    var package = given;
    errdefer package.deinit();
    const x = try alloc.create(Pd);
    errdefer alloc.destroy(x);
    const from = try alloc.dupe(u8, path);
    errdefer alloc.free(from);
    x.* = .{ .alloc = alloc, .desk = desk, .room = undefined, .package = .init(alloc), .path = from, .linked = linked, .name = .from(std.fs.path.stem(package.files.items[0].name)) };
    errdefer x.lines.deinit(alloc);
    x.free = Allowed.has(&package);
    x.room = try x.make(&package, now);
    x.package = package;
    x.settle();
    x.stamp = x.stampOf();
    return x;
}
/// Main thread: runs a patch that nobody hears yet.
fn make(x: *Pd, package: *Package, now: []const Package.Setting) !Room {
    const alloc = x.alloc;
    const first = package.files.items[0].name;
    var folder: ?[:0]u8 = null;
    errdefer if (folder) |f| {
        Machine.removeFolder(f);
        alloc.free(f);
    };
    if (!x.linked) {
        var buf: [512]u8 = undefined;
        folder = try alloc.dupeSentinel(u8, try Machine.temporary(&buf), 0);
        try package.write(folder.?);
    }
    // A patch may be several folders deep in what a song has kept.
    const m = try Machine.open(alloc, &.{
        .folder = folder orelse std.fs.path.dirname(x.path).?,
        .name = first,
        .rate = x.desk.rate,
        .offline = x.desk.offline,
        .free = x.free,
        .hear = .{ .context = x.desk, .call = &play },
    });
    errdefer m.close();
    if (x.linked) x.pack(m, package);
    const a = package.about();
    m.sounds(@min(Machine.inputs, (a.ins + 1) / 2), @max(1, @min(1 + common.more_outs, (a.outs + 1) / 2)));
    const want = try alloc.alloc(Atomic(f32), m.knobs.len);
    errdefer alloc.free(want);
    const asked = try alloc.alloc(Atomic(bool), m.knobs.len);
    for (want, asked, m.knobs) |*w, *q, *k| {
        w.* = .init(k.seen);
        q.* = .init(false);
        // One that a hand presses is not pressed by a song that opens.
        if (k.kind != .button) for (now) |s| if (s.id == k.parameter.id and std.math.isFinite(s.value)) {
            w.* = .init(s.value);
            q.* = .init(true);
        };
    }
    return .{ .machine = m, .folder = folder, .want = want, .asked = asked, .about = a };
}
/// What the patch has opened belongs to it.
fn pack(x: *Pd, m: *Machine, package: *Package) void {
    while (m.names.pop()) |name| package.read(std.fs.path.dirname(x.path).?, name.text()) catch |e| if (e == error.TooLarge) {
        x.say(.of(.wrong, "Its sounds are too large for the song. Keep the folder of the patch."));
    };
}
/// The outside of the patch that runs now.
fn settle(x: *Pd) void {
    const a = &x.room.about;
    x.hears = x.room.machine.listens();
    x.ins = @min(2, @as(u32, @intCast(a.ins)));
    x.buses = .{};
    const all = [_]usize{ x.room.machine.ins, x.room.machine.outs };
    for (all, [_]usize{ 2, 1 }, [_]bool{ true, false }) |count, first, inward| for (first..@max(first, count)) |pair| {
        var buf: [16]u8 = undefined;
        _ = x.buses.add(inward, .from(std.fmt.bufPrint(&buf, "{s} {d}-{d}", .{ if (inward) "adc~" else "dac~", 2 * pair + 1, 2 * pair + 2 }) catch unreachable), 0, 2);
    };
}
pub fn close(x: *Pd) void {
    const alloc = x.alloc;
    x.room.close(alloc);
    if (x.next) |*r| r.close(alloc);
    if (x.draft) |d| d.release();
    x.package.deinit();
    x.values.deinit(alloc);
    x.lines.deinit(alloc);
    alloc.free(x.path);
    alloc.destroy(x);
}
pub const Survey = struct {
    parameters: []Parameter,
    values: common.Values,
    pub fn deinit(s: *Survey, alloc: std.mem.Allocator) void {
        alloc.free(s.parameters);
        s.values.deinit(alloc);
    }
};
pub fn collect(x: *Pd) !Survey {
    const all = try x.alloc.alloc(Parameter, x.room.machine.knobs.len);
    errdefer x.alloc.free(all);
    for (all, x.room.machine.knobs) |*p, *k| p.* = k.parameter;
    const values = try common.Values.init(x.alloc, all);
    for (x.room.want, 0..) |*w, i| values.set(i, w.load(.monotonic));
    return .{ .parameters = all, .values = values };
}
pub fn install(x: *Pd, s: Survey) void {
    x.values.deinit(x.alloc);
    x.values = s.values;
    x.parameters = s.parameters;
    x.needs_scan.store(false, .release);
}
pub fn survey(x: *Pd) ![]Parameter {
    const s = try x.collect();
    x.install(s);
    return s.parameters;
}

pub fn value(x: *const Pd, i: usize) f32 {
    return x.values.get(i);
}
/// Audio thread, or the main thread while the patch rests.
pub fn set(x: *Pd, i: usize, v: f32) void {
    if (i >= x.room.want.len or !std.math.isFinite(v)) return;
    x.room.ask(i, v);
    x.values.set(i, v);
}
/// There is no window that would have to hear it.
pub fn tell(_: *const Pd, _: usize) void {}
pub fn says(x: *const Pd, i: usize, v: f32) Label {
    if (i >= x.parameters.len) return .{};
    const p = &x.parameters[i];
    if (p.steps == 1 and p.min == 0 and p.max == 1) return .from(if (v >= 0.5) "On" else "Off");
    var buf: [32]u8 = undefined;
    const wide = @max(@abs(p.min), @abs(p.max));
    return .from((if (p.steps > 0 or wide >= 1000) std.fmt.bufPrint(&buf, "{d:.0}", .{v}) else if (wide >= 100) std.fmt.bufPrint(&buf, "{d:.1}", .{v}) else if (wide >= 10) std.fmt.bufPrint(&buf, "{d:.2}", .{v}) else std.fmt.bufPrint(&buf, "{d:.3}", .{v})) catch "");
}

// Audio thread.
pub fn memberNote(x: *Pd, on: bool, pitch: u7, velocity: u7, offset: u32, member: midi.Mpe.Member) void {
    x.desk.record(member, on, offset);
    x.push(.{ .key = .{ .on = on, .pitch = pitch, .velocity = velocity, .channel = channelOf(member) } });
}
pub fn bend(x: *Pd, t: *const sig.Turn, _: u32) void {
    x.push(.{ .turn = .{ .number = t.number, .value = t.value, .pitch = t.pitch, .channel = channelOf(t.member) } });
}
fn channelOf(member: midi.Mpe.Member) u4 {
    return if (member.id == 0) 0 else @intCast(member.channel & 15);
}
fn push(x: *Pd, e: Event) void {
    if (x.event_count == x.events.len) return;
    x.events[x.event_count] = e;
    x.event_count += 1;
}
/// What the patch plays, while it is in `run`.
fn play(context: *anyopaque, bytes: [3]u8) void {
    const d: *Desk = @ptrCast(@alignCast(context));
    d.message(bytes, 0);
}
pub fn run(x: *Pd, frames: usize) bool {
    if (!possible) return false;
    defer x.desk.finishBlock();
    const d = x.desk;
    const r = &x.room;
    const m = r.machine;
    m.enter();
    defer m.leave();
    m.start();
    m.obey();
    for (r.asked, r.want, 0..) |*q, *w, i| if (q.load(.monotonic) and q.swap(false, .acquire)) {
        _ = m.turn(i, w.load(.monotonic));
    };
    m.song(d.playing.load(.monotonic), d.tempo.load(.monotonic), d.beat.load(.monotonic), d.second.load(.monotonic), d.changed.load(.monotonic));
    for (x.events[0..x.event_count]) |*e| switch (e.*) {
        .key => |k| m.note(k.channel, k.pitch, if (k.on) @max(1, k.velocity) else 0),
        .turn => |t| switch (t.number) {
            midi.bend => m.bend(t.channel, t.value),
            midi.pressure => m.pressure(t.channel, t.pitch, seven(t.value)),
            else => if (t.number < 120) m.control(t.channel, @intCast(t.number), seven(t.value)),
        },
    };
    x.event_count = 0;
    if (frames == sig.block and x.fill == null) {
        x.work(true);
    } else {
        // A patch works in whole blocks. Whoever wants less gets the one before.
        var at = x.fill orelse blk: {
            x.ready = @splat(@splat(@splat(0)));
            break :blk 0;
        };
        for (0..frames) |i| {
            for (0..m.ins) |k| for (x.gathered[k][0..], x.input(k)) |*to, *from| {
                to[at] = from[i];
            };
            for (0..m.outs) |k| for (x.output(k), &x.ready[k]) |*to, *from| {
                to[i] = from[at];
            };
            at += 1;
            if (at < sig.block) continue;
            at = 0;
            x.work(false);
        }
        x.fill = at;
    }
    for (0..m.knobs.len) |i| if (m.moved(i)) |v| {
        // Somebody turns it right now.
        if (!r.asked[i].load(.monotonic)) x.values.set(i, v);
    };
    m.show();
    return true;
}
fn seven(v: f32) u7 {
    return @intFromFloat(std.math.clamp(@round(v * 127), 0, 127));
}
fn input(x: *Pd, pair: usize) *[2][sig.block]f32 {
    return switch (pair) {
        0 => &x.desk.input,
        1 => &x.desk.side,
        else => &x.desk.more_in[pair - 2],
    };
}
fn output(x: *Pd, pair: usize) *[2][sig.block]f32 {
    return if (pair == 0) &x.desk.output else &x.desk.more_out[pair - 1];
}
/// One block, straight from the module or by way of our own.
fn work(x: *Pd, straight: bool) void {
    const m = x.room.machine;
    for (0..m.ins) |k| for (m.into(k), if (straight) x.input(k) else &x.gathered[k]) |to, *from| {
        to.* = from.*;
    };
    m.hush();
    m.tick();
    for (0..m.outs) |k| for (if (straight) x.output(k) else &x.ready[k], m.from(k)) |*to, from| {
        to.* = from.*;
    };
}
pub fn rest(x: *Pd) void {
    x.fill = null;
    x.event_count = 0;
}
/// Main thread, while it rests.
pub fn restart(x: *Pd, _: common.Plugs) void {
    if (x.next) |r| {
        x.next = null;
        x.swap(r);
    }
}
fn swap(x: *Pd, r: Room) void {
    x.version +%= 1;
    x.drain(x.room.machine);
    x.room.close(x.alloc);
    x.room = r;
    x.fill = null;
    x.event_count = 0;
    x.settle();
    x.needs_scan.store(true, .release);
}
pub fn minds(_: *const Pd, _: common.Plugs, _: common.Plugs) bool {
    return false;
}
/// Several times a second. True if it has to rest and start again.
pub fn tick(x: *Pd) bool {
    if (!possible) return false;
    const m = x.room.machine;
    m.pool.fill();
    x.drain(m);
    if (x.linked) {
        const files = x.package.files.items.len;
        x.pack(m, &x.package);
        if (x.free and x.package.files.items.len != files) Allowed.put(&x.package, true);
        const now: u64 = @intCast(@max(0, @divFloor(std.Io.Clock.awake.now(std.Io.Threaded.global_single_threaded.io()).nanoseconds, 1_000_000)));
        if (now -% x.checked >= 400) {
            x.checked = now;
            const stamp = x.stampOf();
            if (stamp != x.stamp and stamp != 0) {
                x.stamp = stamp;
                x.again() catch x.say(.of(.wrong, "The file could not be read again. The patch from before goes on."));
            }
        }
    }
    return x.next != null or x.needs_scan.load(.acquire);
}
/// What was said since then becomes readable.
fn drain(x: *Pd, m: *Machine) void {
    while (m.lines.pop()) |l| x.say(l);
}
pub fn say(x: *Pd, l: Line) void {
    if (x.lines.items.len == 200) _ = x.lines.orderedRemove(0);
    x.lines.append(x.alloc, l) catch return;
    x.heard += 1;
}
/// Whether there is something new to read.
pub fn news(x: *Pd) bool {
    defer x.shown = x.heard;
    return x.shown != x.heard;
}
/// Whether it waits for the user to allow something.
pub fn asks(x: *const Pd) bool {
    return !x.free and x.room.machine.asked.load(.monotonic);
}
/// What the user has allowed since the program began: exactly these patches, and with
/// them their copies in an export, after an undo or on another track.
const Allowed = struct {
    var lock: Atomic(bool) = .init(false);
    var all: [64]u64 = @splat(0);
    var next: usize = 0;
    fn has(p: *const Package) bool {
        const k = p.fingerprint();
        hold();
        defer lock.store(false, .release);
        return std.mem.findScalar(u64, &all, k) != null;
    }
    fn put(p: *const Package, on: bool) void {
        const k = p.fingerprint();
        hold();
        defer lock.store(false, .release);
        for (&all) |*x| if (x.* == k) {
            x.* = 0;
        };
        if (!on) return;
        all[next] = k;
        next = (next + 1) % all.len;
    }
    fn hold() void {
        while (lock.swap(true, .acquire)) std.atomic.spinLoopHint();
    }
};
/// Changes with every file of the patch.
fn stampOf(x: *const Pd) u64 {
    if (!x.linked) return 0;
    const io = std.Io.Threaded.global_single_threaded.io();
    var dir = std.Io.Dir.cwd().openDir(io, std.fs.path.dirname(x.path).?, .{}) catch return 0;
    defer dir.close(io);
    var h = std.hash.Wyhash.init(0);
    for (x.package.files.items, 0..) |f, i| {
        // While a program saves, a file can be gone for a moment.
        const s = dir.statFile(io, f.name, .{}) catch if (i == 0) return 0 else continue;
        std.hash.autoHash(&h, s.mtime.nanoseconds);
        std.hash.autoHash(&h, s.size);
    }
    return h.final() | 1;
}
/// Where all knobs are now.
fn settings(x: *const Pd, alloc: std.mem.Allocator) ![]Package.Setting {
    const all = try alloc.alloc(Package.Setting, x.parameters.len);
    for (all, x.parameters, 0..) |*s, *p, i| s.* = .{ .id = p.id, .value = x.values.get(i) };
    return all;
}
/// Main thread: runs the patch anew, from its file if it has one. The knobs stay where
/// they are, as far as there still are knobs of these names.
pub fn again(x: *Pd) !void {
    const now = try x.settings(x.alloc);
    defer x.alloc.free(now);
    var package = if (x.linked) try Package.gather(x.alloc, std.fs.path.dirname(x.path).?, std.fs.path.basename(x.path)) else try x.package.copy();
    errdefer package.deinit();
    const r = try x.make(&package, now);
    if (x.next) |*old| old.close(x.alloc);
    x.next = r;
    x.package.deinit();
    x.package = package;
    if (x.free) Allowed.put(&x.package, true);
    x.stamp = x.stampOf();
    x.version +%= 1;
}
/// Main thread: the one that is heard as soon as the audio thread lets go, or already.
pub fn latest(x: *const Pd) *Machine {
    return if (x.next) |*r| r.machine else x.room.machine;
}
/// Main thread: one of its patches has another text now, or it gets a new one. That is
/// about the song and not about a file, so it does not follow its file any more. With
/// `anew` it begins again with it. Otherwise whoever asks has seen to it that what
/// plays is the same already.
pub fn rewrite(x: *Pd, name: []const u8, text: []const u8, anew: bool) !void {
    x.remember();
    const was = x.linked;
    if (was) x.pack(x.room.machine, &x.package);
    x.linked = false;
    errdefer x.linked = was;
    if (anew) {
        var package = try x.package.copy();
        errdefer package.deinit();
        try package.replace(name, text);
        const now = try x.settings(x.alloc);
        defer x.alloc.free(now);
        const r = try x.make(&package, now);
        if (x.next) |*old| old.close(x.alloc);
        x.next = r;
        x.package.deinit();
        x.package = package;
    } else try x.package.replace(name, text);
    if (x.free) Allowed.put(&x.package, true);
    x.version +%= 1;
}
/// Main thread: the patch as it is now, for Undo. It stays the same one for as long as
/// the patch does.
pub fn sketch(x: *Pd) !*Draft {
    if (x.draft) |d| if (x.drafted == x.version or d.same(&x.package, x.linked)) {
        x.drafted = x.version;
        return d;
    };
    const d = try Draft.make(x.alloc, &x.package, x.path, x.linked, x.draft);
    if (x.draft) |old| old.release();
    x.draft = d;
    x.drafted = x.version;
    return d;
}
/// The knobs of the patch that is about to be another one, for whoever brings it back.
fn remember(x: *Pd) void {
    const d = x.draft orelse return;
    // Between two patches nobody knows yet which knobs there are.
    if (x.next != null or x.needs_scan.load(.acquire)) return;
    const now = x.settings(x.alloc) catch return;
    x.alloc.free(d.settings);
    d.settings = now;
}
/// Main thread: Undo brings a patch back. Knobs that both have stay where they are now.
/// One that follows a file is about that file, and what is in there counts.
pub fn revert(x: *Pd, d: *Draft) !void {
    if (x.draft == d and x.drafted == x.version) return;
    if (d.linked and x.linked) return;
    x.remember();
    _ = d.hold();
    errdefer d.release();
    if (!d.linked or std.meta.isError(x.link(d.path))) {
        var all: std.ArrayList(Package.Setting) = .empty;
        defer all.deinit(x.alloc);
        const now = try x.settings(x.alloc);
        defer x.alloc.free(now);
        try all.appendSlice(x.alloc, now);
        for (d.settings) |s| {
            for (now) |t| {
                if (t.id == s.id) break;
            } else try all.append(x.alloc, s);
        }
        var package = try d.unpack(x.alloc);
        errdefer package.deinit();
        const was = .{ x.linked, x.free };
        x.linked = false;
        x.free = Allowed.has(&package);
        errdefer {
            x.linked = was[0];
            x.free = was[1];
        }
        const r = try x.make(&package, all.items);
        if (x.next) |*old| old.close(x.alloc);
        x.next = r;
        x.package.deinit();
        x.package = package;
        x.version +%= 1;
    }
    if (x.draft) |old| old.release();
    x.draft = d;
    x.drafted = x.version;
}
/// Main thread: it may or may not write files and use the network from now on.
pub fn allow(x: *Pd, on: bool) void {
    x.free = on;
    Allowed.put(&x.package, on);
    x.room.machine.free.store(on, .release);
    x.room.machine.asked.store(false, .release);
    // What was refused while it opened is asked for once more.
    if (on) x.again() catch {};
}
/// The file that it once came from: gone, as in the song, or changed since.
pub const Origin = enum { gone, same, other };
pub fn origin(x: *const Pd) Origin {
    if (x.linked) return .same;
    if (!std.fs.path.isAbsolute(x.path)) return .gone;
    return x.compare(x.path);
}
fn compare(x: *const Pd, path: []const u8) Origin {
    var p = Package.gather(x.alloc, std.fs.path.dirname(path).?, std.fs.path.basename(path)) catch return .gone;
    defer p.deinit();
    // It may have found more once it ran.
    for (p.files.items) |f| {
        const g = x.package.find(f.name) orelse return .other;
        if (!std.mem.eql(u8, f.data, g.data)) return .other;
    }
    return .same;
}
/// Main thread: from now on the patch is this file, which is there.
fn link(x: *Pd, path: []const u8) !void {
    const own_path = try x.alloc.dupe(u8, path);
    const old = x.path;
    const was = x.linked;
    x.path = own_path;
    x.linked = true;
    x.again() catch |e| {
        x.path = old;
        x.linked = was;
        x.alloc.free(own_path);
        return e;
    };
    x.alloc.free(old);
}
/// Main thread: takes what is in its file now, if there is one, and begins anew.
pub fn reload(x: *Pd) !void {
    if (x.linked or x.origin() == .gone) return x.again();
    try x.link(x.path);
}
/// Main thread: sees to it that there is a file to be edited, which is read again with
/// every change. If the one that it came from is gone or tells something else than the
/// song, there is a copy in this folder. No file is ever written over.
pub fn settleIn(x: *Pd, root: []const u8) !void {
    switch (x.origin()) {
        .same => return if (!x.linked) x.link(x.path),
        else => {},
    }
    const io = std.Io.Threaded.global_single_threaded.io();
    const first = x.package.files.items[0].name;
    const stem = std.fs.path.stem(first);
    for (1..1000) |n| {
        var buf: [std.fs.max_path_bytes]u8 = undefined;
        const folder = if (n == 1) std.fmt.bufPrint(&buf, "{s}/{s}", .{ root, stem }) catch return error.PluginMissing else std.fmt.bufPrint(&buf, "{s}/{s} {d}", .{ root, stem, n }) catch return error.PluginMissing;
        const path = try std.fs.path.join(x.alloc, &.{ folder, first });
        defer x.alloc.free(path);
        if (std.Io.Dir.cwd().statFile(io, folder, .{})) |_| {
            if (x.compare(path) != .same) continue;
        } else |_| {
            try std.Io.Dir.cwd().createDirPath(io, folder);
            try x.package.write(folder);
        }
        return x.link(path);
    }
    return error.PluginMissing;
}

pub fn save(x: *const Pd, alloc: std.mem.Allocator) ![]u8 {
    const now = try x.settings(alloc);
    defer alloc.free(now);
    return x.package.encode(alloc, now);
}
/// Main thread, while nobody renders. If it is another patch, `needs_scan` says that the
/// settings are others now.
pub fn restore(x: *Pd, state: []const u8) !void {
    var d = try Package.decode(x.alloc, state);
    defer x.alloc.free(d.settings);
    // As long as somebody edits the file, it says what the patch is. Undo and snapshots
    // are about its knobs then.
    if (x.package.same(&d.package) or x.linked and std.mem.eql(u8, x.package.files.items[0].name, d.package.files.items[0].name)) {
        d.package.deinit();
        for (x.parameters, x.room.machine.knobs, 0..) |*p, *k, i| if (k.kind != .button) for (d.settings) |s| if (s.id == p.id) x.set(i, s.value);
        return;
    }
    errdefer d.package.deinit();
    const was = x.linked;
    x.linked = false;
    errdefer x.linked = was;
    // Another patch has not been allowed anything.
    const could = x.free;
    x.free = Allowed.has(&d.package);
    errdefer x.free = could;
    const r = try x.make(&d.package, d.settings);
    x.package.deinit();
    x.package = d.package;
    if (x.next) |*old| old.close(x.alloc);
    x.next = null;
    x.swap(r);
}
