//! Runs a plug-in from another maker as a module of the rack.
//!
//! The main thread loads and frees it and talks to its window. The audio thread
//! renders it. Eight knobs of the panel point at settings of the plug-in, and
//! follow when those are moved in its own window. If it is not installed, the
//! module keeps its place and everything that was saved with it. What differs
//! between Audio Units, CLAP and VST3 is in a file for each of them.
const std = @import("std");
const midi = @import("midi");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const common = @import("plugin/common.zig");
pub const Unit = @import("plugin/unit.zig");
pub const Clap = @import("plugin/clap.zig");
pub const Vst3 = @import("plugin/vst3.zig");
pub const Label = @import("label.zig");
pub const Parameter = common.Parameter;
pub const Desk = common.Desk;
pub const Size = common.Size;
pub const Frame = common.Frame;
pub const place = common.place;
const Pair = sig.Pair;
const both = sig.both;
const Atomic = std.atomic.Value;
const Plugin = @This();

pub const Format = enum {
    unit,
    clap,
    vst3,
    pub fn name(f: Format) []const u8 {
        return switch (f) {
            .unit => "AU",
            .clap => "CLAP",
            .vst3 => "VST3",
        };
    }
    /// The end of the names of its bundles.
    pub fn of(path: []const u8) ?Format {
        const end = std.fs.path.extension(path);
        return if (std.ascii.eqlIgnoreCase(end, ".clap")) .clap else if (std.ascii.eqlIgnoreCase(end, ".vst3")) .vst3 else null;
    }
};
/// What names a plug-in on any computer.
pub const Id = union(Format) {
    unit: Unit.Id,
    clap: Label,
    vst3: Vst3.Id,
    /// As a file names it.
    pub fn text(id: *const Id, alloc: std.mem.Allocator) ![]const u8 {
        return switch (id.*) {
            .unit => |u| std.fmt.allocPrint(alloc, "{x:0>8}{x:0>8}{x:0>8}", .{ u.type, u.subtype, u.maker }),
            .clap => |l| alloc.dupe(u8, l.text()),
            .vst3 => |b| std.fmt.allocPrint(alloc, "{x}", .{&b}),
        };
    }
    pub fn parse(f: Format, from: []const u8) ?Id {
        switch (f) {
            .unit => {
                if (from.len != 24) return null;
                var v: [3]u32 = undefined;
                for (&v, 0..) |*x, i| x.* = std.fmt.parseInt(u32, from[8 * i ..][0..8], 16) catch return null;
                return .{ .unit = .{ .type = v[0], .subtype = v[1], .maker = v[2] } };
            },
            .clap => {
                const l = Label.from(from);
                return if (l.len == 0 or l.len != from.len) null else .{ .clap = l };
            },
            .vst3 => {
                var b: Vst3.Id = undefined;
                if (from.len != 32) return null;
                _ = std.fmt.hexToBytes(&b, from) catch return null;
                return .{ .vst3 = b };
            },
        }
    }
    pub fn same(a: *const Id, b: *const Id) bool {
        return std.meta.eql(a.*, b.*);
    }
};
/// An installed plug-in.
pub const Entry = struct {
    id: Id,
    maker: Label = .{},
    name: Label = .{},
    sort: Sort = .effect,
    /// Its bundle. Audio Units are found by their name alone.
    path: []const u8 = "",
    /// A player makes notes instead of sound.
    pub const Sort = enum { instrument, effect, player };
    /// Every word of the search is somewhere in the name, the maker or the format.
    pub fn matches(e: *const Entry, search: []const u8) bool {
        var words = std.mem.tokenizeScalar(u8, search, ' ');
        while (words.next()) |w| {
            for ([_][]const u8{ e.name.text(), e.maker.text(), std.meta.activeTag(e.id).name() }) |x| {
                if (std.ascii.findIgnoreCase(x, w) != null) break;
            } else return false;
        }
        return true;
    }
    /// In the order of a list: by maker, then by name.
    pub fn before(_: void, a: *const Entry, b: *const Entry) bool {
        const o = std.ascii.orderIgnoreCase(a.maker.text(), b.maker.text());
        if (o != .eq) return o == .lt;
        const n = std.ascii.orderIgnoreCase(a.name.text(), b.name.text());
        return if (n != .eq) n == .lt else @backingInt(std.meta.activeTag(a.id)) < @backingInt(std.meta.activeTag(b.id));
    }
};
/// What a bundle holds. This runs the maker's code, which may do anything, so
/// it is best done by a process of its own.
pub fn look(alloc: std.mem.Allocator, path: []const u8) ![]Entry {
    var all: std.ArrayList(Entry) = .empty;
    errdefer all.deinit(alloc);
    switch (Format.of(path) orelse return error.Plugin) {
        .unit => unreachable,
        .clap => try Clap.look(alloc, path, &all),
        .vst3 => try Vst3.look(alloc, path, &all),
    }
    return all.toOwnedSlice(alloc);
}

pub const knobs = 8;
/// The first two knobs also have a jack.
pub const jacks = 2;
/// The jack of the second sound that some plug-ins listen to.
pub const side_jack = 2 + jacks;
/// Where they begin among the module's own settings.
pub const first_knob = 4;
pub const full = Parameter.full;
pub const params = blk: {
    var a: [first_knob + knobs]Module.Param = undefined;
    a[0] = .{ .name = "MIX", .initial = 100 };
    a[1] = .{ .name = "LEVEL", .max = 200, .initial = 100 };
    a[2] = .{ .name = "CV 1 AMT", .min = -100, .initial = 50 };
    a[3] = .{ .name = "CV 2 AMT", .min = -100, .initial = 50 };
    for (a[first_knob..], 0..) |*p, i| p.* = .{ .name = std.fmt.comptimePrint("KNOB {d}", .{i + 1}), .max = full, .initial = 0 };
    break :blk a;
};

pub const Core = union(Format) {
    unit: *Unit,
    clap: *Clap,
    vst3: *Vst3,
    fn value(c: Core, i: usize) f32 {
        return switch (c) {
            inline else => |x| x.value(i),
        };
    }
    fn set(c: Core, i: usize, v: f32) void {
        switch (c) {
            inline else => |x| x.set(i, v),
        }
    }
    fn note(c: Core, on: bool, pitch: usize, velocity: u7, offset: usize) void {
        switch (c) {
            inline else => |x| x.note(on, @intCast(pitch), velocity, @intCast(offset)),
        }
    }
    fn bend(c: Core, t: *const sig.Turn, offset: usize) void {
        switch (c) {
            inline else => |x| x.bend(t, @intCast(offset)),
        }
    }
    fn close(c: Core) void {
        switch (c) {
            inline else => |x| x.close(),
        }
    }
};

alloc: std.mem.Allocator,
// Main thread, and fixed once the module plays.
core: ?Core = null,
/// What it is, even if it is missing.
entry: ?Entry = null,
parameters: []Parameter = &.{},
/// The state of a plug-in that is missing, as it was saved.
kept: []u8 = &.{},
/// What the knobs of a missing one pointed at.
missed: [knobs]?u32 = @splat(null),
/// Main thread: the knob that waits for a setting to move, and where all of
/// them were when it began to wait.
learning: ?usize = null,
before: []f32 = &.{},
/// Main thread: what the plug-in's window last heard about.
told: [knobs]i32 = @splat(-1),
/// Main thread: whether a cable leads to the side, and whether the plug-in
/// started knowing that.
side: bool = false,
sided: bool = false,
// Shared.
/// The setting behind each knob, or -1.
aims: [knobs]Atomic(i32) = @splat(.init(-1)),
/// The knob positions that the plug-in has received.
sent: [knobs]Atomic(i32) = @splat(.init(-1)),
/// Where a knob went only because its setting did. The setting may be elsewhere
/// again by now, so this must not be sent.
followed: [knobs]Atomic(i32) = @splat(.init(-1)),
/// A cable or a clip moves the setting, so the knob must not follow it.
driven: [knobs]Atomic(bool) = @splat(.init(false)),
/// A plug-in that wants to start again has to rest first. The audio thread lets
/// go of it, and the main thread gives it back.
turn: Atomic(Turn) = .init(.runs),
desk: Desk = .{},
// Audio thread.
/// Where a clip has moved each knob last, and to which setting that went.
ridden: [knobs]struct { usize, f32 } = @splat(.{ 0, -1 }),
/// Notes go past it, because it is off or missing.
past: bool = false,
/// It renders blocks. Otherwise the main thread has it, or is about to.
awake: bool = false,
/// How many cables hold each key, and how hard it was struck.
held: [128]u8 = @splat(0),
struck: [128]u7 = @splat(0),
/// What goes to the plug-in with its next block.
keys: sig.Notes = .{},
/// Where the wheels are that are not at rest.
wheels: [midi.numbers]f32 = @splat(0),
/// Keys that the plug-in itself holds down, and those of them that come up
/// with the next block.
plays: std.StaticBitSet(128) = .empty,
late: std.StaticBitSet(128) = .empty,
/// Frames gathered so far while the module stands in a loop.
fill: usize = 0,
mix: Module.Glide = .{},
gain: Module.Glide = .{},
/// Holds the sound itself back for as long as the plug-in takes, so that the
/// two are together again when MIX adds them up. Belongs to the main thread
/// while the plug-in rests.
dry: []Pair = &.{},
dry_at: usize = 0,

const Turn = enum(u8) { runs, waits, rests };

pub fn deinit(p: *Plugin) void {
    if (p.core) |c| c.close();
    if (p.entry) |e| p.alloc.free(e.path);
    p.alloc.free(p.parameters);
    p.alloc.free(p.kept);
    p.alloc.free(p.before);
    p.alloc.free(p.dry);
}
pub fn hears(p: *const Plugin) bool {
    return switch (p.core orelse return false) {
        inline else => |x| x.hears,
    };
}
pub fn sort(p: *const Plugin) ?Entry.Sort {
    return if (p.entry) |*e| e.sort else null;
}
/// By how many frames its sound comes out late, as it says itself.
pub fn behind(p: *const Plugin) u32 {
    return switch (p.core orelse return 0) {
        inline else => |x| x.late,
    };
}
/// Main thread, while the audio thread has let go of it.
fn wait(p: *Plugin) void {
    const n = if (p.alone()) 0 else p.behind();
    if (n == p.dry.len) return;
    p.alloc.free(p.dry);
    // Without memory for it, the sound itself comes too early.
    p.dry = p.alloc.alloc(Pair, n) catch &.{};
    p.dry_at = 0;
    @memset(p.dry, both(0));
}
/// Nothing goes into it but notes.
fn alone(p: *const Plugin) bool {
    return switch (p.core.?) {
        inline else => |x| x.ins == 0,
    };
}

/// Main thread, before the module is in any plan. Fails if the plug-in is
/// missing or does not start, and leaves the module as it was.
pub fn load(p: *Plugin, m: *Module, e: *const Entry) !void {
    p.desk.rate = m.rate;
    p.desk.offline = m.offline;
    const core: Core = switch (e.id) {
        .unit => |id| .{ .unit = try .open(p.alloc, id, &p.desk) },
        .clap => |id| .{ .clap = try .open(p.alloc, id, e.path, &p.desk) },
        .vst3 => |id| .{ .vst3 = try .open(p.alloc, id, e.path, &p.desk) },
    };
    try p.adopt(m, core, e);
}
/// Takes over a plug-in that has been opened, whatever happens.
pub fn adopt(p: *Plugin, m: *Module, core: Core, e: *const Entry) !void {
    std.debug.assert(p.core == null);
    errdefer core.close();
    const found, const name = switch (core) {
        inline else => |x| .{ try x.survey(), x.name },
    };
    errdefer p.alloc.free(found);
    const path = try p.alloc.dupe(u8, e.path);
    errdefer p.alloc.free(path);
    p.before = try p.alloc.alloc(f32, found.len);
    p.parameters = found;
    p.core = core;
    p.entry = e.*;
    p.entry.?.path = path;
    if (name.len > 0) p.entry.?.name = name;
    p.wait();
    for (&p.aims, 0..) |*a, k| a.store(if (k < found.len) @intCast(k) else -1, .monotonic);
    p.follow(m);
}
fn value(p: *const Plugin, i: usize) f32 {
    return p.core.?.value(i);
}
fn aim(p: *const Plugin, k: usize) ?usize {
    const i = p.aims[k].load(.acquire);
    return if (i < 0) null else @intCast(i);
}
/// Puts every knob where its setting is.
fn follow(p: *Plugin, m: *Module) void {
    for (0..knobs) |k| if (p.aim(k)) |i| m.set(first_knob + k, p.parameters[i].knob(p.value(i)));
}
/// Main thread: points a knob at another setting while the plug-in plays.
pub fn point(p: *Plugin, m: *Module, k: usize, to: ?usize) void {
    // The audio thread looks at the aim before and after it reads the knob, so
    // it never sends the new position to the old setting.
    p.aims[k].store(-1, .release);
    const there = if (to) |i| p.parameters[i].knob(p.value(i)) else 0;
    p.followed[k].store(there, .release);
    m.params[first_knob + k].store(there, .release);
    if (to) |i| p.aims[k].store(@intCast(i), .release);
}
/// Main thread: the next setting that moves in the plug-in's window goes to
/// this knob. Asking twice gives up.
pub fn learn(p: *Plugin, k: usize) void {
    if (p.core == null or p.learning == k) {
        p.learning = null;
        return;
    }
    p.learning = k;
    for (p.before, 0..) |*v, i| v.* = p.value(i);
}
/// Main thread: whether a cable leads to the side now. Many plug-ins do
/// something else as soon as they have a side input, so they only get one then.
/// A `fresh` one is in no plan yet.
pub fn listen(p: *Plugin, side: bool, fresh: bool) void {
    p.side = side;
    if (fresh and p.aside()) p.restart();
}
/// It has not heard yet that something was plugged into the side, or out of it.
fn aside(p: *const Plugin) bool {
    return p.side != p.sided and switch (p.core orelse return false) {
        inline else => |x| x.sided(),
    };
}
/// Whoever plays for a file, between two blocks: gives it to the main thread if
/// that wants it, and tells whether it is still away. So nothing is missed.
pub fn leave(p: *Plugin) bool {
    if (p.turn.load(.acquire) == .waits) p.yield();
    return p.turn.load(.acquire) == .rests;
}
fn yield(p: *Plugin) void {
    switch (p.core.?) {
        inline else => |x| x.rest(),
    }
    p.awake = false;
    p.late = p.plays;
    p.turn.store(.rests, .release);
}
fn restart(p: *Plugin) void {
    p.sided = p.side;
    switch (p.core.?) {
        inline else => |x| x.restart(p.side),
    }
    p.wait();
}
/// Main thread, several times per second. Tells the plug-in's window about the
/// knobs, and the knobs about the window. True if a knob has moved.
pub fn watch(p: *Plugin, m: *Module) bool {
    const c = p.core orelse return false;
    const again = switch (c) {
        inline else => |x| x.tick(),
    };
    switch (p.turn.load(.acquire)) {
        .runs => if (again or p.aside()) p.turn.store(.waits, .release),
        .waits => {},
        .rests => {
            p.restart();
            p.turn.store(.runs, .release);
        },
    }
    var moved = false;
    if (p.learning) |k| for (p.before, 0..) |*old, i| {
        // What a knob or a cable does is not what it waits for.
        const steered = for (0..knobs) |j| {
            const position = m.get(first_knob + j);
            if (p.aim(j) != i or !p.driven[j].load(.acquire) and position == p.sent[j].load(.acquire)) continue;
            old.* = p.parameters[i].at(@as(f32, @floatFromInt(position)) / full);
            break true;
        } else false;
        if (steered or p.value(i) == old.*) continue;
        p.point(m, k, i);
        p.learning = null;
        moved = true;
        break;
    };
    for (0..knobs) |k| {
        const i = p.aim(k) orelse continue;
        if (p.driven[k].load(.acquire)) continue;
        const now = m.get(first_knob + k);
        // Still on its way to the plug-in.
        if (now != p.sent[k].load(.acquire)) continue;
        const there = p.parameters[i].knob(p.value(i));
        if (there != now) {
            p.followed[k].store(there, .release);
            moved = m.params[first_knob + k].cmpxchgStrong(now, there, .release, .monotonic) == null or moved;
        } else if (p.told[k] != now) {
            p.told[k] = now;
            switch (c) {
                inline else => |x| x.tell(i),
            }
        }
    }
    return moved;
}
pub fn knobName(p: *const Plugin, k: usize) ?[]const u8 {
    const i = p.aim(k) orelse return null;
    return p.parameters[i].name.text();
}
/// The value of the setting with the knob in this position.
pub fn shown(p: *const Plugin, k: usize, position: i32) ?f32 {
    const i = p.aim(k) orelse return null;
    return p.parameters[i].at(@as(f32, @floatFromInt(position)) / full);
}
/// The same in the plug-in's own words. Empty if it has none.
pub fn says(p: *const Plugin, k: usize, position: i32) Label {
    const i = p.aim(k) orelse return .{};
    const v = p.shown(k, position) orelse return .{};
    return switch (p.core orelse return .{}) {
        inline else => |x| x.says(i, v),
    };
}

/// What the knobs point at, for a file.
pub fn targets(p: *const Plugin) [knobs]?u32 {
    if (p.core == null) return p.missed;
    var out: [knobs]?u32 = @splat(null);
    for (&out, 0..) |*x, k| if (p.aim(k)) |i| {
        x.* = p.parameters[i].id;
    };
    return out;
}
/// Main thread: everything the plug-in wants to have saved.
pub fn save(p: *const Plugin, alloc: std.mem.Allocator) ![]u8 {
    return switch (p.core orelse return alloc.dupe(u8, p.kept)) {
        inline else => |x| x.save(alloc),
    };
}
/// Main thread, before the module is in any plan. The entry may come from
/// anywhere. A plug-in that is missing leaves a module that holds its place.
pub fn restore(p: *Plugin, m: *Module, e: *const Entry, aimed: []const ?u32, state: []const u8) !void {
    std.debug.assert(p.entry == null);
    var buf: [1024]u8 = undefined;
    var here = e.*;
    if (e.id != .unit) here.path = common.installed(e.path, &buf) orelse "";
    (if (e.id != .unit and here.path.len == 0) error.PluginMissing else p.load(m, &here)) catch |problem| {
        if (problem == error.OutOfMemory) return problem;
        const path = try p.alloc.dupe(u8, e.path);
        errdefer p.alloc.free(path);
        p.kept = try p.alloc.dupe(u8, state);
        p.entry = e.*;
        p.entry.?.path = path;
        for (p.missed[0..@min(knobs, aimed.len)], aimed[0..@min(knobs, aimed.len)]) |*a, b| a.* = b;
        return;
    };
    try p.take(m, aimed, state);
}
/// Main thread: becomes what was saved.
pub fn take(p: *Plugin, m: *Module, aimed: []const ?u32, state: []const u8) !void {
    if (state.len > 0) switch (p.core.?) {
        inline else => |x| try x.restore(state),
    };
    for (0..knobs) |k| {
        const wanted = if (k < aimed.len) aimed[k] else null;
        p.point(m, k, if (wanted) |id| for (p.parameters, 0..) |*x, i| {
            if (x.id == id) break i;
        } else null else null);
    }
}

/// Audio thread.
pub fn process(p: *Plugin, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    const out = &m.out[0].audio.data[0];
    const notes = &m.out[1].notes;
    const d = &p.desk;
    if (from == 0) {
        notes.clear();
        const past = p.sort() == .player and (p.core == null or m.off.load(.monotonic));
        // Whoever stands behind hears the wheels in any case.
        if (p.sort() == .player) for (in.notes[0..in.note_count]) |list| for (list.moves()) |t| {
            _ = notes.turn(t);
        };
        if (in.rewired or past != p.past) p.quiet();
        // Whoever began the notes behind it will not end them.
        if (past != p.past or past and in.rewired) p.late = p.plays;
        p.past = past;
    }
    if (p.core == null) {
        // Whatever is missing lets everything through that it would have changed.
        for (from..to) |i| out[i] = if (p.sort() == .effect) in.sum(0, i) else both(0);
        if (p.past and !in.loop) p.skip(in, notes, to);
        return;
    }
    if (from == 0) {
        // Not every plug-in knows that there is a time before the song.
        d.beat.store(@max(0, ctx.place() / 960), .monotonic);
        d.tempo.store(ctx.tempo, .monotonic);
        d.second.store(@max(0, ctx.secondsTo(ctx.position)), .monotonic);
        if (ctx.playing != d.playing.load(.monotonic) or ctx.jump or ctx.leap) d.changed.store(true, .monotonic);
        d.playing.store(ctx.playing, .monotonic);
        if (!in.loop) p.fill = 0;
    }
    if (!p.awake and p.fill == 0 and p.turn.load(.acquire) == .runs) p.wake();
    if (in.note_count > 0 and !p.past and p.hears()) for (from..to) |i| p.play(in, i, p.fill + i - from);
    if (!in.loop) {
        for (from..to) |i| p.gather(i - from, in, i);
        p.render(m, in, from, to - from);
        for (from..to) |i| out[i] = .{ d.output[0][i - from], d.output[1][i - from] };
        if (p.past) p.skip(in, notes, to) else p.pass(notes, to);
        return;
    }
    // Plug-ins work in blocks. In a loop the module hands out the block before
    // while it gathers the next, so a loop through it is that much longer. Notes
    // would come too late for that, so it plays none.
    if (from == 0) {
        p.late = p.plays;
        p.pass(notes, to);
    }
    for (from..to) |i| {
        out[i] = .{ d.output[0][p.fill], d.output[1][p.fill] };
        p.gather(p.fill, in, i);
        p.fill += 1;
        if (p.fill < sig.block) continue;
        p.render(m, in, i, sig.block);
        d.notes.clear();
        p.fill = 0;
    }
}
fn gather(p: *Plugin, i: usize, in: *const Module.Inputs, frame: usize) void {
    for ([_]*[2][sig.block]f32{ &p.desk.input, &p.desk.side }, [_]usize{ 0, side_jack }) |all, jack| {
        for (all, @as([2]f32, in.sum(jack, frame))) |*to, v| to[i] = if (std.math.isFinite(v)) v else 0;
    }
}
/// Notes that come in go out again.
fn skip(p: *Plugin, in: *const Module.Inputs, to: *sig.Notes, frames: usize) void {
    p.desk.notes.clear();
    if (in.note_count > 0) for (0..frames) |i| p.play(in, i, i);
    p.pass(to, frames);
}
/// Releases come before attacks when several cables deliver on one frame.
fn play(p: *Plugin, in: *const Module.Inputs, frame: usize, offset: usize) void {
    if (!p.past) for (in.notes[0..in.note_count]) |notes| for (notes.moves()) |*t| {
        if (t.frame != frame) continue;
        if (t.pitch == null) p.wheels[t.number] = t.value;
        if (p.awake) _ = p.keys.turn(.{ .frame = @intCast(offset), .lane = 0, .number = t.number, .value = t.value, .pitch = t.pitch });
    };
    for ([_]bool{ false, true }) |on| for (in.notes[0..in.note_count]) |notes| for (notes.slice()) |n| {
        if (n.frame != frame or n.on != on) continue;
        const h = &p.held[n.pitch];
        if (on) {
            h.* +|= 1;
            p.struck[n.pitch] = @max(1, n.velocity);
            p.key(true, n.pitch, @max(1, n.velocity), offset);
        } else if (h.* > 0) {
            h.* -= 1;
            // Another cable may still hold the same key.
            if (h.* == 0) p.key(false, n.pitch, 0, offset);
        }
    };
}
fn key(p: *Plugin, on: bool, pitch: usize, velocity: u7, offset: usize) void {
    if (p.past) {
        p.desk.sound(on, @intCast(pitch), @as(f64, @floatFromInt(velocity)) / 127, @intCast(offset));
    } else if (p.awake) _ = p.keys.push(.{ .frame = @intCast(offset), .on = on, .lane = 0, .pitch = @intCast(pitch), .velocity = velocity, .drum = false });
}
/// The plug-in starts, or is back after a rest. It has forgotten all keys, so
/// those that are still down are struck again.
fn wake(p: *Plugin) void {
    p.awake = true;
    if (p.past) return;
    for (p.wheels, 0..) |v, i| if (v != 0) {
        _ = p.keys.turn(.{ .frame = 0, .lane = 0, .number = @intCast(i), .value = v });
    };
    for (p.held, p.struck, 0..) |h, v, k| if (h > 0) p.key(true, k, v, 0);
}
/// Lets go of all keys, because nobody else may do so any more.
fn quiet(p: *Plugin) void {
    for (&p.held, 0..) |*h, k| if (h.* > 0) {
        h.* = 0;
        if (!p.past) p.key(false, k, 0, 0);
    };
    for (&p.wheels, 0..) |*w, i| if (w.* != 0) {
        w.* = 0;
        if (!p.past and p.awake) _ = p.keys.turn(.{ .frame = 0, .lane = 0, .number = @intCast(i), .value = 0 });
    };
}
/// Hands on the notes that the plug-in has played, in the way that the rack is
/// used to: in the order of time, releases first, and no key ends on the frame
/// on which it begins.
fn pass(p: *Plugin, to: *sig.Notes, frames: usize) void {
    const all = &p.desk.notes;
    defer all.clear();
    var waiting = p.late;
    p.late = .empty;
    var it = waiting.iterator(.{});
    while (it.next()) |k| p.lift(to, @intCast(k), 0, frames);
    if (all.count == 0) return;
    // They should come in order, but who knows.
    std.sort.insertion(sig.Note, all.items[0..all.count], {}, struct {
        fn before(_: void, x: sig.Note, y: sig.Note) bool {
            return x.frame < y.frame;
        }
    }.before);
    var began: [128]i32 = @splat(-1);
    for (all.slice()) |n| {
        const own = began[n.pitch] == n.frame;
        if (!n.on) {
            if (p.plays.isSet(n.pitch)) p.lift(to, n.pitch, n.frame + @intFromBool(own), frames);
            continue;
        }
        if (own or n.frame >= frames) continue;
        // Struck again without a release.
        if (p.plays.isSet(n.pitch)) p.lift(to, n.pitch, n.frame, frames);
        if (!to.push(n)) continue;
        p.plays.set(n.pitch);
        began[n.pitch] = n.frame;
    }
    std.sort.insertion(sig.Note, to.items[0..to.count], {}, struct {
        fn before(_: void, x: sig.Note, y: sig.Note) bool {
            return if (x.frame != y.frame) x.frame < y.frame else !x.on and y.on;
        }
    }.before);
}
fn lift(p: *Plugin, to: *sig.Notes, pitch: u7, frame: usize, frames: usize) void {
    if (frame < frames and to.push(.{ .frame = @intCast(frame), .on = false, .lane = 0, .pitch = pitch, .velocity = 0, .drum = false })) p.plays.unset(pitch) else p.late.set(pitch);
}
/// Sends knobs that were turned and cables that move.
fn steer(p: *Plugin, m: *const Module, in: *const Module.Inputs, at: usize) void {
    const c = p.core.?;
    for (0..knobs) |k| {
        const i = p.aim(k) orelse continue;
        const position = m.params[first_knob + k].load(.acquire);
        if (p.aim(k) != i) continue;
        const x = &p.parameters[i];
        const led = m.led(first_knob + k);
        const base = (led orelse @as(f32, @floatFromInt(position))) / full;
        if (k < jacks and in.count[2 + k] > 0) {
            p.driven[k].store(true, .release);
            const cv = in.sum(2 + k, at)[0];
            const f = base + (if (std.math.isFinite(cv)) cv else 0) * m.heard(2 + k) * 0.01;
            c.set(i, x.at(std.math.clamp(f, 0, 1)));
            p.sent[k].store(position, .release);
            continue;
        }
        if (led != null) {
            const old_aim, const old_base = p.ridden[k];
            // Not again what it has already.
            if (!p.driven[k].swap(true, .release) or old_aim != i or old_base != base) c.set(i, x.at(base));
            p.ridden[k] = .{ i, base };
            p.sent[k].store(position, .release);
            continue;
        }
        const freed = p.driven[k].load(.monotonic);
        if (!freed and p.sent[k].load(.monotonic) == position) continue;
        const follows = p.followed[k].swap(-1, .acquire) == position;
        // If the plug-in moved the knob it is there already, and more exactly.
        if (freed or !follows and x.knob(p.value(i)) != position) c.set(i, x.at(base));
        p.sent[k].store(position, .release);
        if (freed) p.driven[k].store(false, .release);
    }
}
fn render(p: *Plugin, m: *Module, in: *const Module.Inputs, at: usize, frames: usize) void {
    const d = &p.desk;
    const out = &d.output;
    d.notes.clear();
    defer p.keys.clear();
    const turn = p.turn.load(.acquire);
    // For a file, only `leave` lets go of it.
    if (!p.awake or turn != .runs and !(turn == .waits and d.offline)) {
        if (turn == .waits) p.yield();
        p.awake = false;
        for (out) |*c| @memset(c[0..frames], 0);
        p.late = p.plays;
        return;
    }
    p.steer(m, in, at);
    // Those from a loop that is gone may lie behind the end of this block.
    var last: usize = 0;
    var turns = p.keys.moves();
    for (p.keys.slice()) |n| {
        // A wheel that moves with a key moves first.
        while (turns.len > 0 and turns[0].frame <= n.frame) : (turns = turns[1..]) {
            last = @max(last, @min(turns[0].frame, frames - 1));
            p.core.?.bend(&turns[0], last);
        }
        last = @max(last, @min(n.frame, frames - 1));
        p.core.?.note(n.on, n.pitch, n.velocity, last);
    }
    for (turns) |*t| {
        last = @max(last, @min(t.frame, frames - 1));
        p.core.?.bend(t, last);
    }
    const done = switch (p.core.?) {
        inline else => |x| x.run(frames),
    };
    if (!done) for (out) |*c| @memset(c[0..frames], 0);
    d.changed.store(false, .monotonic);
    const dry = !p.alone();
    for (0..frames) |i| {
        const wet = if (dry) p.mix.next(m.heard(0) * 0.01, m.rate) else 1;
        const gain = p.gain.next(m.heard(1) * 0.01, m.rate);
        var x = Pair{ d.input[0][i], d.input[1][i] };
        if (p.dry.len > 0) {
            std.mem.swap(Pair, &x, &p.dry[p.dry_at]);
            p.dry_at = (p.dry_at + 1) % p.dry.len;
        }
        for (0..2) |c| {
            const y = if (std.math.isFinite(out[c][i])) out[c][i] else 0;
            out[c][i] = gain * (y * wet + @as([2]f32, x)[c] * (1 - wet));
        }
    }
}
