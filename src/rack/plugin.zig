//! Runs a plug-in from another maker as a module of the rack.
//!
//! The main thread loads and frees it and talks to its window. The audio thread
//! renders it. Knobs of the panel point at settings of the plug-in, and follow
//! when those are moved in its own window. Every knob can have a jack that moves
//! it, every setting one that tells where it is, and so can every sound that goes
//! in or comes out. Only those that somebody wants to see are on the panel. If the
//! plug-in is not installed, the module keeps its place and everything that was
//! saved with it. What differs between Audio Units, CLAP, VST3 and patches for Pure Data
//! is in a file for each of them.
const std = @import("std");
const midi = @import("midi");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const common = @import("plugin/common.zig");
const Ring = @import("ring.zig").Ring;
pub const Live = @import("plugin/live.zig");
pub const Worker = @import("plugin/worker.zig");
pub const Unit = @import("plugin/unit.zig");
pub const Clap = @import("plugin/clap.zig");
pub const Vst3 = @import("plugin/vst3.zig");
pub const Pd = @import("plugin/pd.zig");
pub const Label = @import("label.zig");
pub const Parameter = common.Parameter;
pub const Desk = common.Desk;
pub const Size = common.Size;
pub const Frame = common.Frame;
pub const place = common.place;
pub const approveFolders = common.approveFolders;
const Pair = sig.Pair;
const both = sig.both;
const Atomic = @import("wide").Value;
const Plugin = @This();

pub const Format = enum {
    unit,
    clap,
    vst3,
    /// A patch for Pure Data. It comes with the song, so it need not be installed.
    pd,
    pub fn name(f: Format) []const u8 {
        return switch (f) {
            .unit => "AU",
            .clap => "CLAP",
            .vst3 => "VST3",
            .pd => "Pd",
        };
    }
    /// The end of the names of its bundles or files.
    pub fn of(path: []const u8) ?Format {
        const end = std.fs.path.extension(path);
        if (std.mem.startsWith(u8, path, Pd.own) or std.ascii.eqlIgnoreCase(end, ".pd")) return if (Pd.possible) .pd else null;
        return if (std.ascii.eqlIgnoreCase(end, ".clap")) .clap else if (std.ascii.eqlIgnoreCase(end, ".vst3")) .vst3 else null;
    }
};
/// What names a plug-in on any computer.
pub const Id = union(Format) {
    unit: Unit.Id,
    clap: Label,
    vst3: Vst3.Id,
    pd: Label,
    /// As a file names it.
    pub fn text(id: *const Id, alloc: std.mem.Allocator) ![]const u8 {
        return switch (id.*) {
            .unit => |u| std.fmt.allocPrint(alloc, "{x:0>8}{x:0>8}{x:0>8}", .{ u.type, u.subtype, u.maker }),
            .clap, .pd => |l| alloc.dupe(u8, l.text()),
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
            inline .clap, .pd => |x| {
                const l = Label.from(from);
                return if (l.len == 0 or l.len != from.len) null else @unionInit(Id, @tagName(x), l);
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
        .pd => try Pd.look(alloc, path, &all),
    }
    return all.toOwnedSlice(alloc);
}

pub const knobs = 32;
/// So many of them are always there, and the others once they point at something.
pub const plain = 8;
/// Where they begin among the module's own settings.
pub const first_knob = 4;
pub const full = Parameter.full;
/// Each knob has a jack, and how far that moves it. The first two are always there.
pub const steady = 2;
pub fn amountAt(k: usize) usize {
    return if (k < steady) 2 + k else first_knob + knobs + k - steady;
}
pub fn cvJack(k: usize) usize {
    return if (k < steady) 2 + k else first_ins + k - steady;
}
/// The knob that a setting of the module is, and the one whose jack it is about.
pub fn knobAt(setting: usize) ?usize {
    return if (setting >= first_knob and setting < first_knob + knobs) setting - first_knob else null;
}
pub fn amountOf(setting: usize) ?usize {
    return if (setting >= first_knob + knobs and setting < first_morph) setting - first_knob - knobs + steady else null;
}
/// Where it stands between its snapshots, sideways and upwards.
pub const first_morph = first_knob + 2 * knobs - steady;
/// How the panel is read: each knob, and then how far its jack moves it.
pub const order = blk: {
    var a: [first_morph + 2]u8 = undefined;
    for (0..first_knob) |i| a[i] = i;
    var n: usize = first_knob;
    for (0..knobs) |k| {
        a[n] = first_knob + k;
        n += 1;
        if (k < steady) continue;
        a[n] = amountAt(k);
        n += 1;
    }
    a[n..][0..2].* = .{ first_morph, first_morph + 1 };
    break :blk a;
};
/// The knob that a jack moves.
pub fn knobOf(jack: usize) ?usize {
    return if (jack >= 2 and jack < side_jack) jack - 2 else if (jack >= first_ins and jack < first_more) jack - first_ins + steady else null;
}
/// The jack of the second sound that some plug-ins listen to.
pub const side_jack = 2 + steady;
/// The jacks of all versions so far, and then those that are there on demand.
const first_ins = side_jack + 1;
pub const first_more = first_ins + knobs - steady;
pub const morph_jack = first_more + common.more_ins;
/// Outputs after the main one, and then settings as CV.
pub const first_out = 2;
pub const first_tap = first_out + common.more_outs;
pub const taps = 8;
fn amount(comptime k: usize) Module.Param {
    return .{ .name = std.fmt.comptimePrint("CV {d} AMT", .{k + 1}), .min = -100, .initial = 50 };
}
pub const params = blk: {
    @setEvalBranchQuota(20000);
    var a: [first_morph + 2]Module.Param = undefined;
    a[0] = .{ .name = "MIX", .initial = 100 };
    a[1] = .{ .name = "LEVEL", .max = 200, .initial = 100 };
    for (a[first_knob..][0..knobs], 0..) |*p, i| p.* = .{ .name = std.fmt.comptimePrint("KNOB {d}", .{i + 1}), .max = full, .initial = 0 };
    for (0..knobs) |k| a[amountAt(k)] = amount(k);
    for (a[first_morph..], [_][]const u8{ "MORPH X", "MORPH Y" }) |*p, name| p.* = .{ .name = name, .max = full, .initial = 0, .digits = 1 };
    break :blk a;
};
pub const ins = blk: {
    @setEvalBranchQuota(20000);
    var a: [morph_jack + 2]Module.Port = undefined;
    a[0] = .{ .name = "In", .type = .audio };
    a[1] = .{ .name = "Notes", .type = .notes };
    a[side_jack] = .{ .name = "Side", .type = .audio };
    for (0..knobs) |k| a[cvJack(k)] = .{ .name = std.fmt.comptimePrint("CV {d}", .{k + 1}), .type = .cv };
    // The side is the second.
    for (a[first_more..morph_jack], 3..) |*p, i| p.* = .{ .name = std.fmt.comptimePrint("In {d}", .{i}), .type = .audio };
    for (a[morph_jack..], [_][]const u8{ "Morph X", "Morph Y" }) |*p, name| p.* = .{ .name = name, .type = .cv };
    break :blk a;
};
pub const outs = blk: {
    @setEvalBranchQuota(20000);
    var a: [first_tap + taps]Module.Port = undefined;
    a[0] = .{ .name = "Out", .type = .audio };
    a[1] = .{ .name = "Notes", .type = .notes };
    for (a[first_out..first_tap], 2..) |*p, i| p.* = .{ .name = std.fmt.comptimePrint("Out {d}", .{i}), .type = .audio };
    for (a[first_tap..], 1..) |*p, i| p.* = .{ .name = std.fmt.comptimePrint("CV {d}", .{i}), .type = .cv };
    break :blk a;
};
/// Some jacks, one bit each.
pub const Jacks = struct {
    in: std.bit_set.Integer(ins.len) = .empty,
    out: std.StaticBitSet(outs.len) = .empty,
    /// Those that every plug-in has on its panel.
    pub const always: Jacks = blk: {
        var j = Jacks{};
        j.in.setRangeValue(.{ .start = 0, .end = first_ins }, true);
        j.out.setRangeValue(.{ .start = 0, .end = first_out }, true);
        break :blk j;
    };
    pub fn has(j: *const Jacks, output: bool, i: usize) bool {
        return if (output) j.out.isSet(i) else j.in.isSet(i);
    }
    pub fn put(j: *Jacks, output: bool, i: usize, on: bool) void {
        if (output) j.out.setValue(i, on) else j.in.setValue(i, on);
    }
    fn plugs(j: *const Jacks) common.Plugs {
        var p = common.Plugs{ .ins = @intFromBool(j.in.isSet(side_jack)) };
        for (0..common.more_ins) |i| p.ins |= @as(u8, @intFromBool(j.in.isSet(first_more + i))) << @intCast(i + 1);
        for (0..common.more_outs) |i| p.outs |= @as(u16, @intFromBool(j.out.isSet(first_out + i))) << @intCast(i);
        return p;
    }
};
/// What somebody has made of the panel: the settings behind the knobs and behind the
/// jacks that tell them, by their numbers in the plug-in, and the jacks to be seen.
pub const Face = struct {
    knobs: [knobs]?u32 = @splat(null),
    taps: [taps]?u32 = @splat(null),
    jacks: Jacks = .always,
    /// Only the knobs. Those of a later version are left out.
    pub fn aimed(at: []const ?u32) Face {
        var f = Face{};
        for (0..@min(knobs, at.len)) |k| f.knobs[k] = at[k];
        return f;
    }
};

/// Four pictures of the whole panel, one in each corner of a square: the first is at the
/// bottom left, the second at the right of it, and the other two are above them.
/// MORPH X and MORPH Y go from one to the other, and everything goes along that is not
/// alike in all of them.
pub const corners = 4;
/// So many settings are looked at in a block, and so many may move. The rest comes with
/// the next ones.
const looks = 512;
const sends = 32;

pub const Core = union(enum) {
    live: *Live,
    unit: *Unit,
    clap: *Clap,
    vst3: *Vst3,
    pd: *Pd,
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
    /// Only for settings that can.
    fn sway(c: Core, i: usize, by: f32) void {
        if (c == .clap) c.clap.sway(i, by);
        if (c == .live) c.live.sway(i, by);
    }
    fn note(c: Core, n: sig.Note, offset: usize) void {
        switch (c) {
            inline else => |x| x.memberNote(n.on, n.pitch, n.velocity, @intCast(offset), n.member),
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
/// Only in an offline copy with process isolation enabled.
worker: ?*Worker = null,
/// Seconds computed from the parent timeline before an offline transfer.
worker_second: ?f64 = null,
worker_music: ?common.Musical = null,
/// What it is, even if it is missing.
entry: ?Entry = null,
parameters: []Parameter = &.{},
/// The state of a plug-in that is missing, as it was saved. Of one that is here, the
/// last state that is known, for the day when it does not give another.
kept: []u8 = &.{},
/// It did not give its state when the song was last saved.
silent: bool = false,
rejected: bool = false,
/// It is installed, and only waits until somebody wakes it.
asleep: bool = false,
// State changes own the plug-in between render calls. Only the main thread waits.
changing: Atomic(bool) = .init(false),
rendering: Atomic(bool) = .init(false),
/// What the panel of a missing one showed.
missed: Face = .{},
/// The snapshots of a missing one.
missed_shots: [corners][]u8 = @splat(&.{}),
/// Opaque state is only used for explicit recalls on the main thread.
shot_states: [corners][]u8 = @splat(&.{}),
/// Main thread: what the window knows of all settings, since they went from one
/// snapshot to another.
known: []f32 = &.{},
/// Main thread: the knob that waits for a setting to move, and where all of
/// them were when it began to wait.
learning: ?usize = null,
/// Its knobs were given out anew, for another patch.
dealt: bool = false,
before: []f32 = &.{},
/// Main thread: somebody wants to know what moves in its window, and what did.
heeds: bool = false,
noticed: ?usize = null,
/// Main thread: what the plug-in's window last heard about.
told: [knobs]i32 = @splat(-1),
/// Main thread: the jacks on the panel. One that gets a cable stays there.
shown_jacks: Jacks = .always,
/// Main thread: where cables lead now, and what the plug-in has started with.
plugs: common.Plugs = .{},
plugged: common.Plugs = .{},
/// Main thread: the setting that somebody has moved without a knob, and that the
/// plug-in's window has not heard about.
asked: ?usize = null,
// Shared.
/// The setting behind each knob, or -1.
aims: [knobs]Atomic(i32) = @splat(.init(-1)),
/// The setting behind each jack that tells one, or -1.
tapped: [taps]Atomic(i32) = @splat(.init(-1)),
/// How far each setting is on its way in each of the snapshots, and which of them there
/// are, one bit each.
shots: [corners][]Atomic(f32) = @splat(&.{}),
filled: Atomic(u8) = .init(0),
/// Everything goes to where MORPH is, also what somebody has turned since.
recall: Atomic(bool) = .init(false),
/// Settings have gone from one to another, and the window has not heard about it.
morphed: Atomic(bool) = .init(false),
/// Settings that are to move without a knob.
asks: Ring(Ask, 256) = .{},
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
/// How far the cable of each knob pushes which setting, if that can be pushed.
swayed: [knobs]struct { usize, f32 } = @splat(.{ 0, 0 }),
/// Where it was between the snapshots, how many settings have still to go there, and
/// which one is next. `all` means that they do so even if they are alike in all.
morph: struct { at: [2]f32 = @splat(std.math.nan(f32)), left: usize = 0, next: usize = 0, all: bool = false } = .{},
/// What each jack that tells a setting has said last.
told_last: [taps]f32 = @splat(0),
/// Notes go past it, because it is off or missing.
past: bool = false,
/// It renders blocks. Otherwise the main thread has it, or is about to.
awake: bool = false,
/// How many cables hold each key, and how hard it was struck.
held: [128]u8 = @splat(0),
/// A shared pitch is not a shared key for MPE. Reconcile these separately
/// across processor pauses and cable changes.
members: [64]?sig.Note = @splat(null),
sent_members: [64]?sig.Note = @splat(null),
struck: [128]u7 = @splat(0),
/// What reached a processor that remained active across a pause.
delivered: std.StaticBitSet(128) = .empty,
pedals: [midi.numbers]f32 = @splat(0),
/// What goes to the plug-in with its next block.
keys: sig.Notes = .{},
/// Where the wheels are that are not at rest.
wheels: [midi.numbers]f32 = @splat(0),
/// Keys that the plug-in itself holds down, and those of them that come up
/// with the next block.
plays: std.StaticBitSet(128) = .empty,
played_members: [64]?sig.Note = @splat(null),
release_members: bool = false,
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
const Ask = struct { index: u32, value: f32 };

/// A worker can outlive its place in the rack through undo or version history.
/// Closing its editor must not tear down the worker or wait for its event loop.
pub fn dismissEditor(p: *const Plugin) void {
    const c = p.core orelse return;
    if (c == .live) c.live.shared.windows.dismiss();
}

pub fn deinit(p: *Plugin) void {
    if (p.worker) |w| w.close(p.alloc);
    if (p.core) |c| c.close();
    if (p.entry) |e| p.alloc.free(e.path);
    p.alloc.free(p.parameters);
    p.alloc.free(p.kept);
    p.alloc.free(p.before);
    p.alloc.free(p.known);
    for (p.shot_states) |state| p.alloc.free(state);
    for (p.shots, p.missed_shots) |a, b| {
        p.alloc.free(a);
        p.alloc.free(b);
    }
    p.alloc.free(p.dry);
}
pub fn hears(p: *const Plugin) bool {
    if (p.worker) |w| return w.hears;
    return switch (p.core orelse return false) {
        inline else => |x| x.hears,
    };
}
pub fn sort(p: *const Plugin) ?Entry.Sort {
    return if (p.entry) |*e| e.sort else null;
}
/// By how many frames its sound comes out late, as it says itself.
pub fn behind(p: *const Plugin) u32 {
    if (p.worker) |w| return w.late.load(.acquire);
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
    if (e.id != .unit and Format.of(e.path) != std.meta.activeTag(e.id)) return error.PluginMissing;
    p.desk.rate = m.rate;
    p.desk.offline = m.offline;
    if (e.id != .pd) @import("mts.zig").provide();
    const core: Core = if (!m.offline and Live.setup != null and e.id != .pd) .{ .live = try Live.open(p.alloc, Live.setup.?, e, &p.desk) } else switch (e.id) {
        .unit => |id| .{ .unit = try .open(p.alloc, id, &p.desk) },
        .clap => |id| .{ .clap = try .open(p.alloc, id, e.path, &p.desk) },
        .vst3 => |id| .{ .vst3 = try .open(p.alloc, id, e.path, &p.desk) },
        .pd => |id| .{ .pd = try .open(p.alloc, id, e.path, &p.desk) },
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
    const before = try p.alloc.alloc(f32, found.len);
    errdefer p.alloc.free(before);
    const known = try p.alloc.alloc(f32, found.len);
    errdefer p.alloc.free(known);
    var got: usize = 0;
    errdefer for (p.shots[0..got]) |*x| {
        p.alloc.free(x.*);
        x.* = &.{};
    };
    for (&p.shots) |*x| {
        x.* = try p.alloc.alloc(Atomic(f32), found.len);
        got += 1;
    }
    p.before = before;
    p.known = known;
    p.parameters = found;
    p.core = core;
    p.entry = e.*;
    p.entry.?.path = path;
    if (name.len > 0) p.entry.?.name = name;
    p.wait();
    for (known, before, 0..) |*v, *previous, i| {
        v.* = p.value(i);
        previous.* = v.*;
    }
    // The first ones that can be turned.
    var k: usize = 0;
    for (found, 0..) |*x, i| if (!x.reads and k < plain) {
        p.aims[k].store(@intCast(i), .monotonic);
        k += 1;
    };
    p.follow(m);
}
/// What goes in and comes out besides the main sounds and the side.
pub fn buses(p: *const Plugin) *const common.Buses {
    return switch (p.core orelse return &.{}) {
        inline else => |x| &x.buses,
    };
}
fn value(p: *const Plugin, i: usize) f32 {
    return p.core.?.value(i);
}
/// The setting behind a knob, and behind a jack that tells one.
pub fn aim(p: *const Plugin, k: usize) ?usize {
    const i = p.aims[k].load(.acquire);
    return if (i < 0) null else @intCast(i);
}
pub fn tap(p: *const Plugin, k: usize) ?usize {
    const i = p.tapped[k].load(.monotonic);
    return if (i < 0) null else @intCast(i);
}
pub fn knobFor(p: *const Plugin, i: usize) ?usize {
    return for (0..knobs) |k| {
        if (p.aim(k) == i) break k;
    } else null;
}
pub fn tapFor(p: *const Plugin, i: usize) ?usize {
    return for (0..taps) |k| {
        if (p.tap(k) == i) break k;
    } else null;
}
/// Main thread: gives a setting a knob of its own, if one is free. Those that are
/// always there come last, because somebody may want to teach them something.
pub fn expose(p: *Plugin, m: *Module, i: usize) ?usize {
    if (p.parameters[i].reads) return null;
    if (p.knobFor(i)) |k| return k;
    const k = for (0..knobs) |n| {
        const k = (n + plain) % knobs;
        if (p.aim(k) == null and p.learning != k) break k;
    } else return null;
    p.point(m, k, i);
    return k;
}
/// Main thread: gives a setting a jack that tells where it is.
pub fn tell(p: *Plugin, i: usize) ?usize {
    const k = p.tapFor(i) orelse for (0..taps) |k| {
        if (p.tap(k) == null) break k;
    } else return null;
    p.tapped[k].store(@intCast(i), .monotonic);
    p.shown_jacks.out.set(first_tap + k);
    return k;
}
/// Main thread, once no cable is left at it: takes a jack from the panel.
pub fn hide(p: *Plugin, output: bool, jack: usize) void {
    p.shown_jacks.put(output, jack, false);
    if (output and jack >= first_tap) p.tapped[jack - first_tap].store(-1, .monotonic);
}
/// Main thread: moves a setting, whether it has a knob or not.
pub fn ask(p: *Plugin, i: usize, share: f32) void {
    if (p.core == null or i >= p.parameters.len or p.parameters[i].reads) return;
    if (p.asked != null and p.asked != i) p.inform(p.asked.?);
    if (p.asks.push(.{ .index = @intCast(i), .value = p.parameters[i].at(std.math.clamp(share, 0, 1)) })) p.asked = i;
}
fn inform(p: *Plugin, i: usize) void {
    p.asked = null;
    switch (p.core.?) {
        inline else => |x| x.tell(i),
    }
}
/// Main thread: how far a setting is on its way, and how the plug-in says it.
pub fn shareOf(p: *const Plugin, i: usize) f32 {
    return p.parameters[i].share(p.value(i));
}
pub fn sayOf(p: *const Plugin, i: usize, share: f32) Label {
    return switch (p.core orelse return .{}) {
        inline else => |x| x.says(i, p.parameters[i].at(share)),
    };
}
/// Whether there is a snapshot in a corner.
pub fn has(p: *const Plugin, corner: usize) bool {
    return if (p.core == null) p.missed_shots[corner].len > 0 or p.shot_states[corner].len > 0 else p.filled.load(.monotonic) >> @intCast(corner) & 1 != 0;
}
/// There are two of them at least, so there is a way between them.
pub fn morphs(p: *const Plugin) bool {
    var n: usize = 0;
    for (0..corners) |k| n += @intFromBool(p.has(k));
    return n > 1;
}
/// Where a corner is, as shares of MORPH X and MORPH Y.
pub fn cornerAt(corner: usize) [2]f32 {
    return .{ @floatFromInt(corner & 1), @floatFromInt(corner >> 1) };
}
/// Main thread: keeps where all settings are now.
pub fn snap(p: *Plugin, corner: usize) !void {
    if (p.core == null) return p.gone();
    const state = try p.save(p.alloc);
    p.alloc.free(p.shot_states[corner]);
    p.shot_states[corner] = state;
    p.capture(corner);
}
/// Explicit recall restores private data too. Continuous morphing only uses
/// exposed parameters and never calls a plug-in state API on the audio thread.
pub fn recallState(p: *Plugin, m: *Module, corner: usize) !void {
    if (p.core == null or !p.has(corner)) return error.NoPreset;
    p.beginChange();
    defer p.endChange();
    try p.replaceState(p.shot_states[corner]);
    try p.catchUp(m);
    if (p.shot_states[corner].len > 0) {
        for (0..knobs) |k| {
            if (p.driven[k].load(.acquire)) continue;
            if (p.aim(k)) |i| p.point(m, k, i);
        }
    }
}
fn capture(p: *Plugin, corner: usize) void {
    for (p.shots[corner], 0..) |*x, i| x.store(p.shareOf(i), .monotonic);
    _ = p.filled.fetchOr(@as(u8, 1) << @intCast(corner), .release);
    p.reveal();
}
pub fn forget(p: *Plugin, corner: usize) void {
    p.alloc.free(p.shot_states[corner]);
    p.shot_states[corner] = &.{};
    p.alloc.free(p.missed_shots[corner]);
    p.missed_shots[corner] = &.{};
    _ = p.filled.fetchAnd(~(@as(u8, 1) << @intCast(corner)), .release);
}
fn reveal(p: *Plugin) void {
    if (p.morphs()) p.shown_jacks.in.setRangeValue(.{ .start = morph_jack, .end = morph_jack + 2 }, true);
}
/// A snapshot for a file: the number of each setting and where it is, or nothing. It
/// belongs to the caller.
pub fn shotOf(p: *const Plugin, alloc: std.mem.Allocator, corner: usize) ![]u8 {
    if (p.core == null) return alloc.dupe(u8, p.missed_shots[corner]);
    if (!p.has(corner)) return &.{};
    var all: std.ArrayList(u8) = .empty;
    errdefer all.deinit(alloc);
    for (p.parameters, p.shots[corner]) |*x, *v| if (!x.reads) {
        var b: [8]u8 = undefined;
        std.mem.writeInt(u32, b[0..4], x.id, .little);
        std.mem.writeInt(u32, b[4..], @bitCast(v.load(.monotonic)), .little);
        try all.appendSlice(alloc, &b);
    };
    return all.toOwnedSlice(alloc);
}
/// Main thread: gets one from a file. A setting that is not in there stays where it is
/// now.
pub fn takeShot(p: *Plugin, corner: usize, bytes: []const u8, opaque_state: []const u8) !void {
    if (bytes.len == 0 and opaque_state.len == 0) return p.forget(corner);
    if (p.worker) |w| try w.snapshot(corner, bytes);
    const state = try p.alloc.dupe(u8, opaque_state);
    errdefer p.alloc.free(state);
    if (p.core == null) {
        const own = try p.alloc.dupe(u8, bytes);
        p.forget(corner);
        p.shot_states[corner] = state;
        p.missed_shots[corner] = own;
        return;
    }
    var at: std.AutoHashMapUnmanaged(u32, u32) = .empty;
    defer at.deinit(p.alloc);
    try at.ensureTotalCapacity(p.alloc, @intCast(p.parameters.len));
    p.alloc.free(p.shot_states[corner]);
    p.shot_states[corner] = state;
    p.capture(corner);
    for (p.parameters, 0..) |*x, i| at.putAssumeCapacity(x.id, @intCast(i));
    var left = bytes;
    while (left.len >= 8) : (left = left[8..]) {
        const v: f32 = @bitCast(std.mem.readInt(u32, left[4..8], .little));
        const i = at.get(std.mem.readInt(u32, left[0..4], .little)) orelse continue;
        if (std.math.isFinite(v)) p.shots[corner][i].store(std.math.clamp(v, 0, 1), .monotonic);
    }
}
/// How much each corner counts at a place. The first are those that there are.
fn weigh(filled: u8, at: [2]f32) ?[corners]f32 {
    // Where only empty corners are near, whatever is next to them counts.
    for ([_]f32{ 0, 0.0001 }) |edge| {
        const x = std.math.clamp(at[0], edge, 1 - edge);
        const y = std.math.clamp(at[1], edge, 1 - edge);
        var w = [corners]f32{ (1 - x) * (1 - y), x * (1 - y), (1 - x) * y, x * y };
        var sum: f32 = 0;
        for (&w, 0..) |*v, k| {
            if (filled >> @intCast(k) & 1 == 0) v.* = 0;
            sum += v.*;
        }
        if (sum == 0) continue;
        for (&w) |*v| v.* /= sum;
        return w;
    }
    return null;
}
/// Whether a knob or an amount has a place on the panel.
pub fn shows(p: *const Plugin, setting: usize) bool {
    if (setting >= first_morph) return p.morphs();
    if (setting < first_knob + plain) return true;
    if (amountOf(setting)) |k| return p.shown_jacks.in.isSet(cvJack(k));
    const k = knobAt(setting).?;
    return p.learning == k or if (p.core == null) p.missed.knobs[k] != null else p.aim(k) != null;
}
/// What a jack is called on this panel.
pub fn jackName(p: *const Plugin, output: bool, i: usize) []const u8 {
    const usual = if (output) outs[i].name else ins[i].name;
    const b = p.buses();
    const own = if (output) blk: {
        if (i >= first_tap) break :blk if (p.tap(i - first_tap)) |x| p.parameters[x].name.text() else "";
        break :blk if (i >= first_out and i - first_out < b.out_count) b.outs[i - first_out].name.text() else "";
    } else if (i >= first_more) (if (i - first_more < b.in_count) b.ins[i - first_more].name.text() else "") else if (i > side_jack) p.knobName(knobOf(i).?) orelse "" else "";
    return if (own.len > 0) own else usual;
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
/// Main thread: from now on `noticed` is the setting that has moved in its window last.
pub fn heed(p: *Plugin, on: bool) void {
    p.noticed = null;
    p.heeds = on and p.core != null;
    if (p.heeds) for (p.before, 0..) |*v, i| {
        v.* = p.value(i);
    };
}
/// Main thread: these jacks have a cable now. Many plug-ins do something else as
/// soon as they have a side input, and some work more for every output, so they only
/// get what is used. A `fresh` one is in no plan yet.
pub fn listen(p: *Plugin, cabled: *const Jacks, fresh: bool) void {
    p.shown_jacks.in.setUnion(cabled.in);
    p.shown_jacks.out.setUnion(cabled.out);
    if (p.worker) |w| w.listen(cabled);
    p.plugs = cabled.plugs();
    if (fresh and p.replugged()) p.restart();
}
/// It has not heard yet that something was plugged in or out.
fn replugged(p: *const Plugin) bool {
    return p.plugs != p.plugged and switch (p.core orelse return false) {
        inline else => |x| x.minds(p.plugged, p.plugs),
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
    p.releaseAll();
    p.turn.store(.rests, .release);
}
pub fn restart(p: *Plugin) void {
    // AU keeps running on latency-only changes and output cable changes.
    const c = p.core.?;
    const unit = c == .unit or (c == .live and c.live.format == .unit and !c.live.failed.load(.acquire));
    if (!unit or p.plugged.ins != p.plugs.ins) {
        p.delivered = .empty;
        p.sent_members = @splat(null);
        p.pedals = @splat(0);
    }
    p.plugged = p.plugs;
    switch (p.core.?) {
        inline else => |x| x.restart(p.plugs),
    }
    // Nobody writes to an output that is off.
    p.desk.more_out = @splat(@splat(@splat(0)));
    p.wait();
}
/// Audio has relinquished the adapter. Allocate first so that even a failed
/// rescan leaves a consistent panel. No old cookie is used while retrying.
pub fn remap(p: *Plugin, m: *Module, x: anytype) !void {
    const f = p.face();
    var next = try x.collect();
    errdefer next.deinit(p.alloc);
    const n = next.parameters.len;
    const before = try p.alloc.alloc(f32, n);
    errdefer p.alloc.free(before);
    const known = try p.alloc.alloc(f32, n);
    errdefer p.alloc.free(known);
    var shots: [corners][]Atomic(f32) = @splat(&.{});
    errdefer for (shots) |shot| p.alloc.free(shot);
    for (&shots) |*shot| shot.* = try p.alloc.alloc(Atomic(f32), n);

    // Old indices are meaningless after this point.
    p.discardEdits();
    p.swayed = @splat(.{ 0, 0 });
    p.noticed = null;
    p.learning = null;
    var index = x.values.index;
    x.values.index = .empty;
    defer index.deinit(p.alloc);
    x.install(next);
    p.alloc.free(p.parameters);
    p.parameters = next.parameters;
    for (p.parameters, 0..) |param, i| {
        before[i] = p.value(i);
        known[i] = before[i];
        const current = param.share(before[i]);
        for (shots, p.shots, 0..) |shot, old, k| {
            const v = if (index.get(param.id)) |j| (if (p.has(k)) old[j].load(.monotonic) else current) else current;
            shot[i] = .init(v);
        }
    }
    for (p.shots) |old| p.alloc.free(old);
    p.shots = shots;
    p.alloc.free(p.before);
    p.alloc.free(p.known);
    p.before = before;
    p.known = known;
    for (f.knobs, 0..) |id, k| {
        const i = p.find(id);
        p.point(m, k, if (i != null and !p.parameters[i.?].reads) i else null);
        p.driven[k].store(false, .release);
    }
    p.dealt = true;
    // Whoever builds a patch wants the control on the panel that has just come.
    if (@TypeOf(x) == *Pd) {
        var k: usize = 0;
        for (p.parameters, 0..) |*param, i| if (!param.reads and !index.contains(param.id) and p.knobFor(i) == null) {
            while (k < knobs and p.aim(k) != null) k += 1;
            if (k == knobs) break;
            p.point(m, k, i);
        };
    }
    for (f.taps, &p.tapped) |id, *tap_| tap_.store(if (p.find(id)) |i| @intCast(i) else -1, .monotonic);
}
/// Main thread, several times per second. Tells the plug-in's window about the
/// knobs, and the knobs about the window. True if a knob has moved.
pub fn watch(p: *Plugin, m: *Module) bool {
    const c = p.core orelse return false;
    const again = switch (c) {
        inline else => |x| x.tick(),
    };
    if (c == .live) {
        const x = c.live;
        const open_window = !x.failed.load(.acquire) and x.shared.editor.load(.acquire);
        m.poked.store(@intFromBool(open_window or again or p.turn.load(.acquire) != .runs), .monotonic);
    }
    switch (p.turn.load(.acquire)) {
        .runs => if (again or p.replugged()) p.turn.store(.waits, .release),
        .waits => {},
        .rests => {
            p.restart();
            if (c == .live and c.live.next != null) {
                p.remap(m, c.live) catch return false;
                p.turn.store(.runs, .release);
                return true;
            }
            switch (c) {
                inline .clap, .pd => |x| if (x.needs_scan.load(.acquire)) {
                    p.remap(m, x) catch return false;
                    p.turn.store(.runs, .release);
                    return true;
                },
                else => {},
            }
            p.turn.store(.runs, .release);
        },
    }
    if (p.asked) |i| if (p.asks.free() == 256) p.inform(i);
    var moved = c == .live and c.live.shared.formatted.swap(false, .acq_rel) or c == .pd and c.pd.news();
    const went = p.morphed.swap(false, .acquire);
    if (went) for (p.known, p.before, 0..) |*old, *b, i| {
        const now = p.value(i);
        b.* = now;
        if (old.* == now) continue;
        old.* = now;
        switch (c) {
            inline else => |x| x.tell(i),
        }
    };
    if (!went and (p.learning != null or p.heeds)) for (p.before, 0..) |*old, i| {
        // What a knob or a cable does is not what it waits for.
        const steered = for (0..knobs) |j| {
            const position = m.get(first_knob + j);
            if (p.aim(j) != i or !p.driven[j].load(.acquire) and position == p.sent[j].load(.acquire)) continue;
            old.* = p.parameters[i].at(@as(f32, @floatFromInt(position)) / full);
            break true;
        } else false;
        if (steered or p.parameters[i].reads or p.value(i) == old.*) continue;
        if (p.learning) |k| {
            p.point(m, k, i);
            p.learning = null;
        } else {
            old.* = p.value(i);
            p.noticed = i;
        }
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

/// The panel, for a file.
pub fn face(p: *const Plugin) Face {
    if (p.core == null) return .{ .knobs = p.missed.knobs, .taps = p.missed.taps, .jacks = p.shown_jacks };
    var f = Face{ .jacks = p.shown_jacks };
    for (&f.knobs, 0..) |*x, k| if (p.aim(k)) |i| {
        x.* = p.parameters[i].id;
    };
    for (&f.taps, 0..) |*x, k| if (p.tap(k)) |i| {
        x.* = p.parameters[i].id;
    };
    return f;
}
/// Main thread: everything the plug-in wants to have saved.
pub fn save(p: *const Plugin, alloc: std.mem.Allocator) ![]u8 {
    return switch (p.core orelse return alloc.dupe(u8, p.kept)) {
        inline else => |x| x.save(alloc),
    };
}
/// The state for the file of a song. One plug-in that does not give its own must not
/// keep the rest of the song from being saved, so the last one that is known goes
/// into the file instead. Without `ask_it` that one goes there in any case.
pub fn saveForSong(p: *Plugin, alloc: std.mem.Allocator, ask_it: bool) ![]u8 {
    // One that nobody has asked yet has nothing to go on with.
    if (!ask_it and (p.kept.len > 0 or p.core == null)) return alloc.dupe(u8, p.kept);
    const state = p.save(alloc) catch |e| {
        if (e == error.OutOfMemory) return e;
        p.silent = true;
        return alloc.dupe(u8, p.kept);
    };
    p.silent = false;
    if (p.core != null) p.keep(state);
    return state;
}
/// If there is no room for it, the one before it stays.
fn keep(p: *Plugin, state: []const u8) void {
    if (state.len == 0 or std.mem.eql(u8, p.kept, state)) return;
    const own = p.alloc.dupe(u8, state) catch return;
    p.alloc.free(p.kept);
    p.kept = own;
}
/// Main thread, before the module is in any plan. The entry may come from
/// anywhere. A plug-in that is missing leaves a module that holds its place.
pub fn restore(p: *Plugin, m: *Module, e: *const Entry, f: *const Face, state: []const u8) !void {
    std.debug.assert(p.entry == null);
    var buf: [1024]u8 = undefined;
    var here = e.*;
    if (e.id == .pd) return p.unpack(m, e, f, state);
    if (e.id != .unit) here.path = common.installed(e.path, &buf) orelse "";
    if (e.id == .unit or here.path.len > 0) {
        if (m.offline) if (Worker.setup) |config| {
            // Failure must cancel this export, never fall back to loading the
            // same bundle in the process that owns the user's session.
            try p.placeholder(e, f, state);
            p.worker = try Worker.open(p.alloc, config, &here, m.rate, f, state);
            return;
        };
        if (p.load(m, &here)) {
            p.applyState(state) catch |problem| {
                if (problem == error.OutOfMemory) return problem;
                // Never replace a rejected state with the plug-in's defaults on save.
                const alloc = p.alloc;
                p.deinit();
                p.* = .{ .alloc = alloc, .rejected = true };
                return p.placeholder(e, f, state);
            };
            p.keep(state);
            p.setFace(m, f);
            return;
        } else |problem| if (problem == error.OutOfMemory) return problem;
    }
    try p.placeholder(e, f, state);
}
/// A patch is in the song as a whole. Where it once came from does not matter.
fn unpack(p: *Plugin, m: *Module, e: *const Entry, f: *const Face, state: []const u8) !void {
    if (!Pd.possible) return p.placeholder(e, f, state);
    p.desk.rate = m.rate;
    p.desk.offline = m.offline;
    const x = Pd.openState(p.alloc, state, e.path, &p.desk) catch |problem| {
        if (problem == error.OutOfMemory) return problem;
        p.rejected = true;
        return p.placeholder(e, f, state);
    };
    try p.adopt(m, .{ .pd = x }, e);
    p.keep(state);
    p.setFace(m, f);
}
/// Holds its place as if it was missing, and does not start.
pub fn rest(p: *Plugin, e: *const Entry, f: *const Face, state: []const u8) !void {
    try p.placeholder(e, f, state);
    p.asleep = true;
}
/// Why there is no plug-in.
fn gone(p: *const Plugin) error{ PluginMissing, PluginAsleep } {
    return if (p.asleep) error.PluginAsleep else error.PluginMissing;
}
fn placeholder(p: *Plugin, e: *const Entry, f: *const Face, state: []const u8) !void {
    const path = try p.alloc.dupe(u8, e.path);
    errdefer p.alloc.free(path);
    p.kept = try p.alloc.dupe(u8, state);
    p.entry = e.*;
    p.entry.?.path = path;
    p.missed = f.*;
    p.shown_jacks = f.jacks;
}

fn beginChange(p: *Plugin) void {
    p.changing.store(true, .seq_cst);
    while (p.rendering.load(.seq_cst)) std.Thread.yield() catch {};
}
fn endChange(p: *Plugin) void {
    p.changing.store(false, .seq_cst);
}
fn discardEdits(p: *Plugin) void {
    while (p.asks.pop() != null) {}
    p.asked = null;
    p.recall.store(false, .monotonic);
    p.morph = .{};
    p.morphed.store(false, .monotonic);
    p.ridden = @splat(.{ 0, -1 });
    if (p.core.? == .vst3) {
        const x = p.core.?.vst3;
        while (x.edits.pop() != null) {}
        while (x.reports.pop() != null) {}
    }
}
fn applyState(p: *Plugin, state: []const u8) !void {
    if (state.len > 0) switch (p.core.?) {
        inline else => |x| try x.restore(state),
    };
}
/// A state can hold another patch, which has knobs of its own.
fn catchUp(p: *Plugin, m: *Module) !void {
    const c = p.core orelse return;
    if (c == .pd and c.pd.needs_scan.load(.acquire)) try p.remap(m, c.pd);
}
/// A controller can reject its chunk after the processor accepted its own.
fn replaceState(p: *Plugin, state: []const u8) !void {
    if (state.len > 0) {
        const previous = try p.save(p.alloc);
        defer p.alloc.free(previous);
        p.applyState(state) catch |problem| {
            p.applyState(previous) catch return error.RollbackFailed;
            return problem;
        };
    }
    p.discardEdits();
}
/// Main thread: becomes what was saved.
pub fn take(p: *Plugin, m: *Module, f: *const Face, state: []const u8) !void {
    p.beginChange();
    defer p.endChange();
    try p.replaceState(state);
    try p.catchUp(m);
    p.keep(state);
    p.setFace(m, f);
}
fn setFace(p: *Plugin, m: *Module, f: *const Face) void {
    for (f.knobs, 0..) |id, k| p.point(m, k, p.find(id));
    for (f.taps, &p.tapped) |id, *x| x.store(if (p.find(id)) |i| @intCast(i) else -1, .monotonic);
    p.shown_jacks = f.jacks;
}
/// What the presets are called that it brings along. It belongs to the caller.
pub fn programs(p: *const Plugin, alloc: std.mem.Allocator) ![]Label {
    return p.programsWithIo(alloc, null);
}
pub fn programsWithIo(p: *const Plugin, alloc: std.mem.Allocator, io: ?std.Io) ![]Label {
    var out: std.ArrayList(Label) = .empty;
    errdefer out.deinit(alloc);
    switch (p.core orelse return &.{}) {
        .live => |x| return x.programs(alloc),
        .unit => |x| try x.programs(alloc, &out),
        .vst3 => if (p.programAt()) |i| for (0..p.parameters[i].steps + 1) |k| {
            try out.append(alloc, p.sayOf(i, @as(f32, @floatFromInt(k)) / @as(f32, @floatFromInt(p.parameters[i].steps))));
        },
        .clap => |x| try x.programs(alloc, io, &out),
        .pd => {},
    }
    return out.toOwnedSlice(alloc);
}
/// The setting that is a list of presets.
fn programAt(p: *const Plugin) ?usize {
    return for (p.parameters, 0..) |*x, i| {
        if (x.program and !x.reads) break i;
    } else null;
}
/// Main thread: becomes one of them. The panel stays as it is.
pub fn program(p: *Plugin, m: *Module, k: usize) !void {
    p.beginChange();
    defer p.endChange();
    switch (p.core orelse return p.gone()) {
        .live => |x| {
            if (x.format == .vst3) {
                const i = p.programAt() orelse return error.NoPreset;
                if (k > p.parameters[i].steps) return error.NoPreset;
                p.discardEdits();
                p.ask(i, @as(f32, @floatFromInt(k)) / @as(f32, @floatFromInt(p.parameters[i].steps)));
                return;
            }
            try x.program(k);
            p.discardEdits();
            p.refresh(m);
        },
        inline .unit, .clap => |x| {
            try x.program(k);
            p.discardEdits();
            p.refresh(m);
        },
        .vst3 => {
            const i = p.programAt() orelse return error.Plugin;
            if (k > p.parameters[i].steps) return error.NoPreset;
            p.discardEdits();
            p.ask(i, @as(f32, @floatFromInt(k)) / @as(f32, @floatFromInt(p.parameters[i].steps)));
        },
        .pd => return error.NoPreset,
    }
}
/// Main thread: becomes what is in a file that this or another program has written for
/// this kind of plug-in. The panel stays as it is.
pub fn open(p: *Plugin, m: *Module, file: []const u8) !void {
    p.beginChange();
    defer p.endChange();
    if (p.core == null) return p.gone();
    switch (p.entry.?.id) {
        .unit => {
            if (file.len == 0) return error.NoPreset;
            try p.replaceState(file);
        },
        .vst3 => {
            const state = try Vst3.unpack(p.alloc, &p.entry.?.id.vst3, file);
            defer p.alloc.free(state);
            try p.replaceState(state);
        },
        .clap, .pd => return error.NoPreset,
    }
    p.refresh(m);
}
/// Everything may be somewhere else now, and the knobs go there as well.
fn refresh(p: *Plugin, m: *Module) void {
    for (0..knobs) |k| if (p.aim(k)) |i| p.point(m, k, i);
}
fn find(p: *const Plugin, id: ?u32) ?usize {
    return for (p.parameters, 0..) |*x, i| {
        if (x.id == id orelse return null) break i;
    } else null;
}

/// Audio thread.
pub fn process(p: *Plugin, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    if (p.worker) |w| return w.render(m, in, ctx, from, to);
    const out = &m.out[0].audio.data[0];
    const notes = &m.out[1].notes;
    const d = &p.desk;
    if (from == 0) {
        notes.clear();
        const past = p.sort() == .player and (p.core == null or m.off.load(.monotonic));
        // Whoever stands behind hears the wheels in any case. A unit gets them like any
        // other message, and gives on what it wants to.
        if (p.sort() == .player and (past or p.entry.?.id != .unit)) for (in.notes[0..in.note_count]) |list| for (list.moves()) |t| {
            _ = notes.turn(t);
        };
        if (in.rewired or past != p.past) p.quiet();
        // Whoever began the notes behind it will not end them.
        if (past != p.past or past and in.rewired) p.releaseAll();
        p.past = past;
    }
    if (p.core == null) {
        // Whatever is missing lets everything through that it would have changed.
        for (from..to) |i| out[i] = if (p.sort() == .effect) in.sum(0, i) else both(0);
        if (from == 0) for (m.out[first_out..]) |*o| switch (o.*) {
            .notes => {},
            inline else => |*x| x.data[0] = @splat(if (@TypeOf(x.data[0][0]) == f32) 0 else both(0)),
        };
        if (p.past and !in.loop) p.skip(in, notes, to);
        return;
    }
    // A loader owns all adapter pointers while changing or rebuilding them.
    // Keep tracking the keyboard and emit silence without blocking audio.
    p.rendering.store(true, .seq_cst);
    defer p.rendering.store(false, .seq_cst);
    if (p.changing.load(.seq_cst) or p.turn.load(.acquire) == .rests) {
        p.awake = false;
        p.keys.clear();
        p.fill = 0;
        if (p.past) {
            if (!in.loop) p.skip(in, notes, to);
        } else {
            if (in.note_count > 0) for (from..to) |i| p.play(in, i, 0);
            p.releaseAll();
            p.desk.notes.clear();
            p.pass(notes, to);
        }
        @memset(out[from..to], both(0));
        for (m.out[first_out..]) |*o| switch (o.*) {
            .notes => {},
            inline else => |*x| @memset(x.data[0][from..to], if (@TypeOf(x.data[0][0]) == f32) 0 else both(0)),
        };
        return;
    }
    defer if (p.turn.load(.acquire) == .waits and !d.offline and !p.awake) p.yield();
    if (from == 0) {
        // Not every plug-in knows that there is a time before the song.
        const music = p.worker_music orelse common.Musical.from(ctx);
        d.musical.set(music);
        // A bar counts as begun within a rounding error of its line. The beat must not lie
        // before it then, for no plug-in expects to be in front of its own bar.
        d.beat.store(@max(0, ctx.place() / 960, music.bar), .monotonic);
        d.tempo.store(ctx.tempo, .monotonic);
        d.second.store(@max(0, p.worker_second orelse ctx.secondsTo(ctx.position)), .monotonic);
        if (ctx.playing != d.playing.load(.monotonic) or ctx.jump or ctx.leap) d.changed.store(true, .monotonic);
        d.playing.store(ctx.playing, .monotonic);
        if (!in.loop) p.fill = 0;
    }
    if (!p.awake and p.fill == 0 and p.turn.load(.acquire) == .runs) p.wake();
    p.inspect(m, from, to, ctx.frames);
    if (in.note_count > 0 and !p.past and p.hears()) for (from..to) |i| p.play(in, i, p.fill + i - from);
    if (!in.loop) {
        for (from..to) |i| p.gather(i - from, in, i);
        p.render(m, in, from, to - from);
        for (from..to) |i| p.hand(m, i, i - from);
        if (p.past) p.skip(in, notes, to) else p.pass(notes, to);
        return;
    }
    // Plug-ins work in blocks. In a loop the module hands out the block before
    // while it gathers the next, so a loop through it is that much longer. Notes
    // would come too late for that, so it plays none.
    if (from == 0) {
        p.releaseAll();
        p.pass(notes, to);
    }
    for (from..to) |i| {
        p.hand(m, i, p.fill);
        p.gather(p.fill, in, i);
        p.fill += 1;
        if (p.fill < sig.block) continue;
        p.render(m, in, i, sig.block);
        d.notes.clear();
        p.fill = 0;
    }
}
fn gather(p: *Plugin, i: usize, in: *const Module.Inputs, frame: usize) void {
    put(&p.desk.input, i, in.sum(0, frame));
    put(&p.desk.side, i, in.sum(side_jack, frame));
    for (p.desk.more_in[0..p.buses().in_count], first_more..) |*to, jack| put(to, i, in.sum(jack, frame));
}
fn put(to: *[2][sig.block]f32, i: usize, x: Pair) void {
    for (to, @as([2]f32, x)) |*c, v| c[i] = if (std.math.isFinite(v)) v else 0;
}
/// One frame of what it has rendered goes to the jacks.
fn hand(p: *const Plugin, m: *Module, frame: usize, i: usize) void {
    const d = &p.desk;
    m.out[0].audio.data[0][frame] = .{ d.output[0][i], d.output[1][i] };
    // Existing cables to buses removed by a layout change must hear silence.
    const count = p.buses().out_count;
    for (m.out[first_out..first_tap], &d.more_out, 0..) |*o, *from, j| {
        o.audio.data[0][frame] = if (j < count) .{ from[0][i], from[1][i] } else both(0);
    }
}
/// Tells where settings are, on the way from the last block to this one.
fn inspect(p: *Plugin, m: *Module, from: usize, to: usize, frames: usize) void {
    for (0..taps) |k| {
        const i = p.tap(k);
        const out = &m.out[first_tap + k].cv.data[0];
        const now = if (i) |x| p.shareOf(x) else 0;
        const step = (now - p.told_last[k]) / @as(f32, @floatFromInt(frames));
        for (from..to) |n| out[n] = p.told_last[k] + step * @as(f32, @floatFromInt(n + 1));
        if (to == frames) p.told_last[k] = now;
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
        if (t.member.id == 0 and t.pitch == null) p.wheels[t.number] = t.value;
        if (p.awake) {
            var movement = t.*;
            movement.frame = @intCast(offset);
            movement.lane = 0;
            _ = p.keys.turn(movement);
        }
    };
    for ([_]bool{ false, true }) |on| for (in.notes[0..in.note_count]) |notes| for (notes.slice()) |n| {
        if (n.frame != frame or n.on != on) continue;
        if (n.member.id != 0) {
            var event = n;
            event.frame = @intCast(offset);
            if (p.past) {
                _ = p.desk.notes.push(event);
            } else {
                if (!remember(&p.members, event)) continue;
                if (p.awake) _ = p.keys.push(event);
            }
            continue;
        }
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
fn hasMember(list: *const [64]?sig.Note, n: sig.Note) ?usize {
    for (list, 0..) |entry, i| if (entry) |e| {
        if (e.member == n.member and e.pitch == n.pitch) return i;
    };
    return null;
}
fn remember(list: *[64]?sig.Note, n: sig.Note) bool {
    if (hasMember(list, n)) |i| {
        list[i] = if (n.on) n else null;
        return true;
    }
    if (n.on) for (list) |*slot| if (slot.* == null) {
        slot.* = n;
        return true;
    };
    return false;
}
fn key(p: *Plugin, on: bool, pitch: usize, velocity: u7, offset: usize) void {
    if (p.past) {
        p.desk.sound(on, @intCast(pitch), @as(f64, @floatFromInt(velocity)) / 127, @intCast(offset));
    } else if (p.awake) _ = p.keys.push(.{ .frame = @intCast(offset), .on = on, .lane = 0, .pitch = @intCast(pitch), .velocity = velocity, .drum = false });
}
/// Reconcile the keyboard with what actually reached the processor. An AU
/// that stayed initialized may still be playing a key released in the gap.
fn wake(p: *Plugin) void {
    p.awake = true;
    // Who knows how far it still thinks that it is pushed.
    for (&p.swayed) |*x| if (x[1] != 0) {
        x[1] = std.math.nan(f32);
    };
    if (p.past) return;
    for (p.wheels, 0..) |v, i| if (v != p.pedals[i]) {
        _ = p.keys.turn(.{ .frame = 0, .lane = 0, .number = @intCast(i), .value = v });
    };
    for (p.sent_members) |entry| if (entry) |n| {
        if (hasMember(&p.members, n) == null) p.stopMember(n);
    };
    for (p.members) |entry| if (entry) |n| {
        if (hasMember(&p.sent_members, n) == null) {
            var attack = n;
            attack.frame = 0;
            _ = p.keys.push(attack);
        }
    };
    for (p.held, p.struck, 0..) |h, v, k| {
        if ((h > 0) != p.delivered.isSet(k)) p.key(h > 0, k, v, 0);
    }
}
/// Lets go of all keys, because nobody else may do so any more.
fn stopMember(p: *Plugin, n: sig.Note) void {
    var end = n;
    end.frame = 0;
    end.on = false;
    end.velocity = 0;
    _ = p.keys.push(end);
}
fn releaseAll(p: *Plugin) void {
    p.late = p.plays;
    p.release_members = true;
}
fn quiet(p: *Plugin) void {
    p.release_members = true;
    for (&p.members) |*entry| if (entry.*) |n| {
        if (!p.past and p.awake) p.stopMember(n);
        entry.* = null;
    };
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
    if (p.release_members) {
        p.release_members = false;
        for (&p.played_members) |*entry| if (entry.*) |n| {
            var end = n;
            end.frame = 0;
            end.velocity = 0;
            end.on = false;
            if (to.push(end)) entry.* = null else p.release_members = true;
        };
    }
    p.late = .empty;
    var it = waiting.iterator(.{});
    while (it.next()) |k| p.lift(to, @intCast(k), 0, frames);
    for (all.moves()) |t| if (t.frame < frames) {
        _ = to.turn(t);
    };
    if (all.count == 0) return;
    // They should come in order, but who knows.
    std.sort.insertion(sig.Note, all.items[0..all.count], {}, struct {
        fn before(_: void, x: sig.Note, y: sig.Note) bool {
            return x.frame < y.frame;
        }
    }.before);
    var began: [128]i32 = @splat(-1);
    for (all.slice()) |n| {
        if (n.member.id != 0) {
            if (n.frame < frames and to.count < to.items.len and remember(&p.played_members, n)) {
                _ = to.push(n);
            } else if (!n.on and hasMember(&p.played_members, n) != null) p.release_members = true;
            continue;
        }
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
    for (0..sends) |_| {
        const x = p.asks.pop() orelse break;
        c.set(x.index, x.value);
    }
    p.wander(m, in, at);
    for (0..knobs) |k| {
        const i = p.aim(k) orelse continue;
        const position = m.params[first_knob + k].load(.acquire);
        if (p.aim(k) != i) continue;
        const x = &p.parameters[i];
        const led = m.led(first_knob + k);
        const base = (led orelse @as(f32, @floatFromInt(position))) / full;
        if (in.count[cvJack(k)] > 0 and !x.sways) {
            p.driven[k].store(true, .release);
            c.set(i, x.at(std.math.clamp(base + p.pull(m, in, k, at), 0, 1)));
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
    // Some settings can be pushed away from where they stand. Then the knob stays free,
    // for a hand or for the plug-in's own window.
    for (0..knobs) |k| {
        const aimed = p.aim(k);
        const push = &p.swayed[k];
        if (push[1] != 0 and push[0] != aimed) {
            c.sway(push[0], 0);
            push.* = .{ 0, 0 };
        }
        const i = aimed orelse continue;
        const x = &p.parameters[i];
        if (!x.sways or in.count[cvJack(k)] == 0 and push[1] == 0) continue;
        const now = p.value(i);
        const by = x.at(std.math.clamp(x.share(now) + p.pull(m, in, k, at), 0, 1)) - now;
        if (by != push[1]) c.sway(i, by);
        push.* = .{ i, by };
    }
}
/// Goes to another place between the snapshots, if MORPH has moved. As long as that rests,
/// everything can be turned as ever.
fn wander(p: *Plugin, m: *const Module, in: *const Module.Inputs, frame: usize) void {
    const filled = p.filled.load(.acquire);
    const w = &p.morph;
    // First of all, for MORPH went there before somebody asked for it.
    const recall = p.recall.swap(false, .acquire);
    if (@popCount(filled) < 2 and !recall and w.left == 0) {
        w.* = .{ .next = w.next };
        return;
    }
    var to: [2]f32 = undefined;
    var led = false;
    for (&to, first_morph.., morph_jack..) |*t, setting, jack| {
        const cv = if (in.count[jack] > 0) in.sum(jack, frame)[0] else 0;
        t.* = std.math.clamp(m.heard(setting) / full + (if (std.math.isFinite(cv)) cv else 0), 0, 1);
        led = led or m.led(setting) != null or in.count[jack] > 0;
    }
    if (recall) {
        w.* = .{ .at = to, .left = p.parameters.len, .next = w.next, .all = true };
    } else if (std.math.isNan(w.at[0]) and !led) {
        // It has only just been loaded, or there was one snapshot before. Everything is
        // where somebody has left it.
        w.at = to;
    } else if (!std.meta.eql(w.at, to)) {
        w.at = to;
        w.left = p.parameters.len;
    }
    if (w.left == 0) return;
    const weights = weigh(filled, w.at) orelse return;
    var best: usize = 0;
    for (weights, 0..) |x, k| if (x > weights[best]) {
        best = k;
    };
    var sent: usize = 0;
    for (0..@min(w.left, looks)) |_| {
        if (sent == sends) break;
        const i = w.next % p.parameters.len;
        w.next = i + 1;
        w.left -= 1;
        const x = &p.parameters[i];
        if (x.reads) continue;
        var v: f32 = 0;
        var low: f32 = 1;
        var high: f32 = 0;
        for (weights, p.shots, 0..) |share, shot, k| if (filled >> @intCast(k) & 1 != 0) {
            const there = shot[i].load(.monotonic);
            low = @min(low, there);
            high = @max(high, there);
            v += share * there;
        };
        if (low == high) {
            if (!w.all) continue;
            v = low;
        }
        // What has steps goes from the one to the other half way.
        if (x.steps > 0 or weights[best] == 1) v = p.shots[best][i].load(.monotonic);
        const next = x.at(v);
        if (@abs(x.share(next) - x.share(p.value(i))) <= 0.00001) continue;
        // A cable, a clip or a macro has this one.
        if (p.knobFor(i)) |k| if (p.driven[k].load(.monotonic)) continue;
        p.core.?.set(i, next);
        sent += 1;
    }
    if (sent > 0) p.morphed.store(true, .release);
    if (w.left == 0) w.all = false;
}
/// How far the jack of a knob moves it, as a share of its way.
fn pull(_: *const Plugin, m: *const Module, in: *const Module.Inputs, k: usize, at: usize) f32 {
    const cv = in.sum(cvJack(k), at)[0];
    return (if (std.math.isFinite(cv)) cv else 0) * m.heard(amountAt(k)) * 0.01;
}
fn render(p: *Plugin, m: *Module, in: *const Module.Inputs, at: usize, frames: usize) void {
    const d = &p.desk;
    const out = &d.output;
    d.notes.clear();
    defer p.keys.clear();
    const turn = p.turn.load(.acquire);
    // For a file, only `leave` lets go of it.
    if (!p.awake or turn != .runs and !(turn == .waits and d.offline)) {
        p.awake = false;
        for (out) |*c| @memset(c[0..frames], 0);
        for (d.more_out[0..p.buses().out_count]) |*o| for (o) |*c| @memset(c[0..frames], 0);
        p.releaseAll();
        return;
    }
    p.steer(m, in, at);
    // Those from a loop that is gone may lie behind the end of this block.
    var last: usize = 0;
    var turns = p.keys.moves();
    for (turns) |t| if (t.member.id == 0 and t.pitch == null) {
        p.pedals[t.number] = t.value;
    };
    for (p.keys.slice()) |n| {
        // A wheel that moves with a key moves first. How hard one key is held makes sense
        // only once it is down.
        while (turns.len > 0 and (turns[0].frame < n.frame or (turns[0].frame == n.frame and turns[0].member.id == 0 and turns[0].pitch == null))) : (turns = turns[1..]) {
            last = @max(last, @min(turns[0].frame, frames - 1));
            p.core.?.bend(&turns[0], last);
        }
        last = @max(last, @min(n.frame, frames - 1));
        p.core.?.note(n, last);
        if (n.member.id == 0) p.delivered.setValue(n.pitch, n.on) else _ = remember(&p.sent_members, n);
    }
    for (turns) |*t| {
        last = @max(last, @min(t.frame, frames - 1));
        p.core.?.bend(t, last);
    }
    const done = switch (p.core.?) {
        inline else => |x| x.run(frames),
    };
    if (!done and p.core.? == .live) p.releaseAll();
    if (!done) for (out) |*c| @memset(c[0..frames], 0);
    for (d.more_out[0..p.buses().out_count]) |*o| for (o) |*c| for (c[0..frames]) |*v| {
        if (!done or !std.math.isFinite(v.*)) v.* = 0;
    };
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
