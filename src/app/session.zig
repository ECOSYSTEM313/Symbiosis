//! The open project: MIDI tracks with a grid of clips, and the one rack that
//! they all play through. Main thread only, apart from what `engine` and the
//! tracks share.
const std = @import("std");
const chrono = @import("clip");
const library = @import("grain");
const Engine = @import("../rack/engine.zig");
const Patch = @import("../rack/patch.zig");
const Module = @import("../rack/module.zig");
const Track = @import("../rack/track.zig");
const Drum = @import("../rack/drum.zig");
const Plugin = Module.Plugin;
const drums = @import("drums");
const Clip = Track.Clip;
const Session = @This();
pub const Style = chrono.Flavor.Id;
pub const max_strips = 8;
pub const scenes = 8;
pub const rows = 2 * max_strips;
pub const slowest = 40;
pub const fastest = 240;

/// A clip and the choices it was written from.
pub const Slot = struct { clip: Clip, style: Style, seed: u16 };
/// Modules stand on rows, side by side in this order. They go together with
/// the track whose module `owner` names.
pub const Place = struct { id: u32, row: u8, owner: u32 };
/// One column of the grid.
pub const Strip = struct {
    module: *Module,
    channel: *Module,
    clips: [scenes]?*Slot = @splat(null),
    /// The scene whose clip plays, or will from the next bar on.
    launched: ?usize = null,
};
pub const Sort = enum { synth, drums };
pub const Spot = struct { strip: usize, scene: usize };

engine: Engine,
patch: Patch,
places: std.ArrayList(Place) = .empty,
strips: std.ArrayList(Strip) = .empty,
/// What the clip editor shows. The keys play this track.
open: Spot = .{ .strip = 0, .scene = 0 },
last_clip: u32 = 0,
/// The lane that the keys play.
keys: u32 = 0,
capture: bool = false,
/// Recorded notes move to the nearest sixteenth.
snap: bool = true,
out: *Module = undefined,

const Setting = struct { []const u8, i32 };
/// What a new drum rack holds, from the kick on key 36 up to key 51.
const kit = [Drum.pads]struct { kind: drums.Kind, level: i32 = 100, pan: i32 = 0, choke: i32 = 0, set: []const Setting = &.{} }{
    .{ .kind = .vampyre },
    .{ .kind = .stone_temple, .level = 60, .pan = 20, .set = &.{ .{ "STONE", 3 }, .{ "SIZE", 18 }, .{ "DECAY", 12 }, .{ "SPACE", 10 } } },
    .{ .kind = .mutant_snare },
    .{ .kind = .monster_clap },
    .{ .kind = .dark_wizard },
    .{ .kind = .butterfly_fm, .pan = -30, .set = &.{ .{ "VOICE", 2 }, .{ "TUNE", -5 } } },
    .{ .kind = .monster_hat, .level = 70, .pan = 10, .choke = 1 },
    .{ .kind = .butterfly_fm, .pan = -15, .set = &.{ .{ "VOICE", 2 }, .{ "TUNE", -2 } } },
    .{ .kind = .monster_hat, .level = 55, .pan = 10, .choke = 1, .set = &.{ .{ "CLOSED D", 60 }, .{ "TONE", 80 } } },
    .{ .kind = .water_temple, .pan = -5, .set = &.{.{ "VOICE", 4 }} },
    .{ .kind = .monster_hat, .level = 70, .pan = 10, .choke = 1 },
    .{ .kind = .neutron_death, .level = 80, .pan = 10 },
    .{ .kind = .butterfly_snare, .level = 80, .pan = 25, .set = &.{ .{ "PLAY", 1 }, .{ "VOICE", 5 } } },
    .{ .kind = .ton618, .level = 70 },
    .{ .kind = .butterfly_fx, .level = 70, .pan = 30, .set = &.{.{ "MODEL", 2 }} },
    .{ .kind = .monster_hat, .level = 45, .pan = -25, .set = &.{ .{ "MODEL", 5 }, .{ "PLAY", 2 }, .{ "OPEN DEC", 500 } } },
};

/// Without any module. Something has to fill it before it is used.
pub fn blank(alloc: std.mem.Allocator, rate: f64) !*Session {
    const s = try alloc.create(Session);
    s.* = .{ .engine = .{ .alloc = alloc, .rate = rate }, .patch = .{ .alloc = alloc, .rate = @floatCast(rate) } };
    return s;
}
/// The project that greets you: one track, one clip and a patch.
pub fn create(alloc: std.mem.Allocator, rate: f64) !*Session {
    const s = try blank(alloc, rate);
    errdefer s.destroy();
    const track = try s.put(.track, 0, 0);
    const me = track.id;
    s.places.items[0].owner = me;
    const voices = try s.put(.voices, 0, me);
    const osc = try s.put(.analog, 0, me);
    const adsr = try s.put(.adsr, 0, me);
    const filter = try s.put(.filter, 1, me);
    const amp = try s.put(.amp, 1, me);
    const grain = try s.put(.grain, 1, me);
    const pads = try s.putKit(2, me);
    const mix = try s.put(.mix, 1, me);
    const delay = try s.put(.delay, 1, me);
    const channel = try s.put(.channel, 1, me);
    s.out = try s.put(.out, 1, 0);
    // The melody, and what is played by hand, go through a patch of single
    // parts. Grain plays the bass and the chords, and the drum rack the drums.
    try s.voice(track, Track.first_lane, voices, osc, adsr, filter, amp);
    const p = &s.patch;
    for (Track.first_lane + 1..Track.first_lane + Track.drum_lane) |i| try p.connect(track, @intCast(i), grain, 0);
    try p.connect(track, Track.first_lane + Track.drum_lane, pads, 0);
    try p.connect(amp, 0, mix, 0);
    try p.connect(grain, 0, mix, 1);
    try p.connect(pads, 0, mix, 2);
    // A tape echo made of cables: the mix feeds the delay, which feeds the mix.
    try p.connect(mix, 0, delay, 0);
    try p.connect(delay, 0, mix, 3);
    try p.connect(mix, 0, channel, 0);
    try p.connect(channel, 0, s.out, 0);
    // Leaves room for both voices at full swing.
    mix.set(0, 70);
    mix.set(1, 80);
    mix.set(2, 40);
    try s.strips.append(alloc, .{ .module = track, .channel = channel });
    try s.newClip(s.open);
    s.slot().?.style = .techno;
    s.slot().?.seed = 8222;
    s.slot().?.clip.sequencer = true;
    s.dress();
    s.setLength(s.slot().?.clip.settings.steps());
    s.strips.items[0].launched = 0;
    s.commit();
    s.arm();
    try s.engine.publish(p);
    return s;
}
fn voice(s: *Session, track: *Module, jack: u8, voices: *Module, osc: *Module, adsr: *Module, filter: *Module, amp: *Module) !void {
    const p = &s.patch;
    try p.connect(track, jack, voices, 0);
    try p.connect(voices, 0, osc, 0);
    try p.connect(voices, 1, osc, 1);
    try p.connect(voices, 1, adsr, 0);
    try p.connect(osc, 0, filter, 0);
    try p.connect(adsr, 0, filter, 1);
    try p.connect(voices, 0, filter, 2);
    try p.connect(filter, 0, amp, 0);
    try p.connect(adsr, 0, amp, 1);
    try p.connect(voices, 2, amp, 2);
}
/// Playback must have stopped calling the engine.
pub fn destroy(s: *Session) void {
    const alloc = s.engine.alloc;
    s.engine.deinit();
    s.patch.deinit();
    for (s.strips.items) |x| for (x.clips) |c| if (c) |y| alloc.destroy(y);
    s.strips.deinit(alloc);
    s.places.deinit(alloc);
    alloc.destroy(s);
}
/// Takes over everything from another project, which is gone afterwards.
/// Playback goes on and changes over by itself.
pub fn become(s: *Session, other: *Session) !void {
    try s.engine.publish(&other.patch);
    s.engine.playing.store(false, .release);
    s.engine.tempo.store(other.engine.tempo.load(.monotonic), .monotonic);
    inline for (.{ "patch", "places", "strips", "open", "last_clip", "keys", "capture", "snap", "out" }) |f| std.mem.swap(@FieldType(Session, f), &@field(s, f), &@field(other, f));
    other.destroy();
}

/// Adds a module at the end of a row. The caller publishes.
pub fn put(s: *Session, kind: Module.Kind, row: u8, owner: u32) !*Module {
    try s.places.ensureUnusedCapacity(s.engine.alloc, 1);
    const m = try s.patch.add(kind);
    s.places.appendAssumeCapacity(.{ .id = m.id, .row = row, .owner = owner });
    if (kind == .grain) {
        // The clip decides the notes, so Grain must not add its own. Scatter
        // would snap to Grain's scale and its echo would double the patch's.
        const Id = library.controls.Id;
        for ([_]Id{ .scatter, .delay, .reverb, .size, .drums }, [_]i32{ 0, 0, 20, 45, 150 }) |id, v| m.set(@backingInt(id), v);
    }
    return m;
}
/// A drum rack with a synth on every pad.
fn putKit(s: *Session, row: u8, owner: u32) !*Module {
    const rack = try s.put(.drums, row, owner);
    errdefer s.drop(rack.id);
    for (kit, 0..) |k, i| {
        const m = (try s.patch.setPad(rack, @intCast(i), Module.drum(k.kind))).?;
        for (k.set) |x| std.debug.assert(m.setNamed(x[0], x[1]));
        rack.set(Drum.level + i, k.level);
        rack.set(Drum.side + i, k.pan);
        rack.set(Drum.choke + i, k.choke);
    }
    return rack;
}
/// Another synth on a pad, or none. It starts with its own settings.
pub fn setPad(s: *Session, rack: u32, pad: u8, kind: ?drums.Kind) !void {
    const m = s.patch.find(rack) orelse return;
    _ = try s.patch.setPad(m, pad, if (kind) |k| Module.drum(k) else null);
    try s.engine.publish(&s.patch);
}
/// The new module belongs to the open track. An effect goes between its channel
/// and all that leads there, so that it is heard at once.
pub fn addModule(s: *Session, kind: Module.Kind, row: u8) !*Module {
    const owner = s.strip().module.id;
    const m = if (kind == .drums) try s.putKit(row, owner) else try s.put(kind, row, owner);
    errdefer s.takeOut(m.id);
    if (Module.inserts(kind)) {
        const channel = s.strip().channel;
        try s.patch.connect(m, 0, channel, 0);
        for (s.patch.cables.items) |*c| if (c.to == channel.id and c.input == 0 and c.from != m.id) {
            c.to = m.id;
        };
        for (s.places.items) |p| if (p.id == channel.id) {
            s.moveModule(m.id, p.row, channel.id);
            break;
        };
    }
    try s.engine.publish(&s.patch);
    return m;
}
/// Removes a module. The cables on both sides of an effect are joined, so that
/// the sound goes on without it.
fn takeOut(s: *Session, id: u32) void {
    const m = s.patch.find(id) orelse return;
    if (Module.inserts(m.kind)) {
        const cables = &s.patch.cables;
        const all = cables.items.len;
        for (0..all) |i| for (0..all) |k| {
            const a = cables.items[i];
            const b = cables.items[k];
            if (a.to != id or a.input != 0 or b.from != id or b.output != 0) continue;
            const from = s.patch.find(a.from).?;
            const to = s.patch.find(b.to).?;
            // In a loop of two, nothing would be left to slow it down.
            if (from == to or from.id == id) continue;
            // They may already be joined.
            s.patch.connect(from, a.output, to, b.input) catch {};
        };
    }
    s.drop(id);
}
/// The effects of a track in the order of the sound: those that stand one after
/// the other right before its channel.
pub fn chain(s: *const Session, i: usize, out: *[longest]u32) []const u32 {
    var n: usize = 0;
    var next = s.strips.items[i].channel.id;
    while (n < longest) {
        // Where several sounds meet, the chain begins.
        var from: ?Patch.Cable = null;
        var many: usize = 0;
        for (s.patch.cables.items) |c| if (c.to == next and c.input == 0) {
            from = c;
            many += 1;
        };
        const c = from orelse break;
        if (many > 1 or c.output != 0 or !Module.inserts(s.patch.find(c.from).?.kind)) break;
        if (std.mem.indexOfScalar(u32, out[0..n], c.from) != null) break;
        out[n] = c.from;
        n += 1;
        next = c.from;
    }
    std.mem.reverse(u32, out[0..n]);
    return out[0..n];
}
pub const longest = 64;
/// Puts an effect of a chain before another one, or at the end of a track. Its
/// other cables stay as they are.
pub fn moveEffect(s: *Session, id: u32, to: usize, before: ?u32) !void {
    if (before == id) return;
    var room: [longest]u32 = undefined;
    const channel = s.strips.items[to].channel.id;
    const goal = before orelse channel;
    if (before) |b| if (std.mem.indexOfScalar(u32, s.chain(to, &room), b) == null) return;
    const next = for (0..s.strips.items.len) |i| {
        const all = s.chain(i, &room);
        const place = std.mem.indexOfScalar(u32, all, id) orelse continue;
        break if (place + 1 < all.len) all[place + 1] else s.strips.items[i].channel.id;
    } else return;
    if (next == goal) return;
    const old = try s.patch.alloc.dupe(Patch.Cable, s.patch.cables.items);
    defer s.patch.alloc.free(old);
    errdefer @memcpy(s.patch.cables.items, old);
    // One cable leads on from it. All others change only their end.
    for (s.patch.cables.items) |*c| {
        if (c.input != 0) continue;
        if (c.from == id and c.output == 0 and c.to == next) c.to = goal else if (c.to == id) c.to = next else if (c.to == goal) c.to = id;
    }
    try s.engine.publish(&s.patch);
    for (s.places.items) |*p| if (p.id == id) {
        p.owner = s.strips.items[to].module.id;
    };
    for (s.places.items) |p| if (p.id == goal) {
        s.moveModule(id, p.row, goal);
        break;
    };
}
/// Loads an Audio Unit into a new module of the open track.
pub fn addPlugin(s: *Session, id: Plugin.Id, row: u8) !*Module {
    const m = try s.put(.plugin, row, s.strip().module.id);
    errdefer s.drop(m.id);
    try m.state.plugin.load(m, id);
    try s.engine.publish(&s.patch);
    return m;
}
fn drop(s: *Session, id: u32) void {
    s.patch.remove(id);
    for (s.places.items, 0..) |p, i| if (p.id == id) {
        _ = s.places.orderedRemove(i);
        return;
    };
}
fn dropAll(s: *Session, owner: u32) void {
    var i = s.places.items.len;
    while (i > 0) {
        i -= 1;
        if (s.places.items[i].owner == owner) s.drop(s.places.items[i].id);
    }
}
/// Tracks go in the grid, and the output stays.
pub fn fixed(s: *const Session, id: u32) bool {
    if (id == s.out.id) return true;
    for (s.strips.items) |x| if (id == x.module.id or id == x.channel.id) return true;
    return false;
}
pub fn removeModule(s: *Session, id: u32) !void {
    if (s.fixed(id)) return;
    s.takeOut(id);
    try s.engine.publish(&s.patch);
}
/// Puts a module before another one, or at the end of a row.
pub fn moveModule(s: *Session, id: u32, row: u8, before: ?u32) void {
    if (before == id) return;
    const items = &s.places;
    const from = for (items.items, 0..) |p, i| {
        if (p.id == id) break i;
    } else return;
    var place = items.orderedRemove(from);
    place.row = row;
    var to = items.items.len;
    if (before) |b| for (items.items, 0..) |p, i| if (p.id == b) {
        to = i;
    };
    items.insertAssumeCapacity(to, place);
}
pub fn connect(s: *Session, cable: Patch.Cable) !void {
    const from = s.patch.find(cable.from) orelse return;
    const to = s.patch.find(cable.to) orelse return;
    try s.patch.connect(from, cable.output, to, cable.input);
    errdefer s.patch.disconnect(cable);
    try s.engine.publish(&s.patch);
}
pub fn disconnect(s: *Session, cable: Patch.Cable) !void {
    s.patch.disconnect(cable);
    try s.engine.publish(&s.patch);
}

pub fn strip(s: *const Session) *Strip {
    return &s.strips.items[s.open.strip];
}
/// Which track a module belongs to.
pub fn stripOf(s: *const Session, id: u32) ?usize {
    const owner = for (s.places.items) |p| {
        if (p.id == id) break p.owner;
    } else return null;
    for (s.strips.items, 0..) |x, i| if (x.module.id == owner) return i;
    return null;
}
/// A track with a synth or a drum rack of its own. Each synth starts with a
/// different oscillator.
pub fn addStrip(s: *Session, sort: Sort) !void {
    if (s.strips.items.len == max_strips) return error.TooManyTracks;
    try s.strips.ensureUnusedCapacity(s.engine.alloc, 1);
    var used: u32 = 0;
    for (s.strips.items) |x| used |= @as(u32, 1) << @intCast(x.module.state.track.number.load(.monotonic));
    const number = @ctz(~used);
    // Two empty rows, if there are any left.
    var busy_rows: u32 = 0;
    for (s.places.items) |p| busy_rows |= @as(u32, 1) << @intCast(p.row);
    const row: u8 = for (0..rows - 1) |r| {
        if (busy_rows >> @intCast(r) & 3 == 0) break @intCast(r);
    } else rows - 2;
    const track = try s.put(.track, row, 0);
    const me = track.id;
    s.places.items[s.places.items.len - 1].owner = me;
    errdefer s.dropAll(me);
    const channel = switch (sort) {
        .synth => blk: {
            const kinds = [_]Module.Kind{ .analog, .wavetable, .fm, .string, .space, .terrain, .granular };
            const voices = try s.put(.voices, row, me);
            const osc = try s.put(kinds[number % kinds.len], row, me);
            const adsr = try s.put(.adsr, row, me);
            const filter = try s.put(.filter, row + 1, me);
            const amp = try s.put(.amp, row + 1, me);
            const channel = try s.put(.channel, row + 1, me);
            try s.voice(track, Track.all, voices, osc, adsr, filter, amp);
            try s.patch.connect(amp, 0, channel, 0);
            // Whole chords go through it.
            amp.set(0, 45);
            break :blk channel;
        },
        .drums => blk: {
            const pads = try s.putKit(row + 1, me);
            const channel = try s.put(.channel, row, me);
            try s.patch.connect(track, Track.first_lane + Track.drum_lane, pads, 0);
            try s.patch.connect(pads, 0, channel, 0);
            channel.set(0, 40);
            break :blk channel;
        },
    };
    try s.patch.connect(channel, 0, s.out, 0);
    track.state.track.number.store(number, .monotonic);
    try s.engine.publish(&s.patch);
    s.strips.appendAssumeCapacity(.{ .module = track, .channel = channel });
    s.show(.{ .strip = s.strips.items.len - 1, .scene = s.open.scene });
    s.balance();
}
/// Takes its clips and its modules along. The last track stays.
pub fn removeStrip(s: *Session, i: usize) !void {
    if (s.strips.items.len == 1) return;
    const x = s.strips.orderedRemove(i);
    for (x.clips) |c| if (c) |y| s.engine.alloc.destroy(y);
    s.dropAll(x.module.id);
    if (s.open.strip > i or s.open.strip == s.strips.items.len) s.open.strip -= 1;
    s.arm();
    s.balance();
    try s.engine.publish(&s.patch);
}
/// Solo silences every track that has none.
pub fn balance(s: *Session) void {
    var any = false;
    for (s.strips.items) |x| any = any or x.channel.get(3) == 1;
    for (s.strips.items) |x| x.channel.set(4, @intFromBool(any and x.channel.get(3) == 0));
}

pub fn at(s: *const Session, spot: Spot) ?*Slot {
    return s.strips.items[spot.strip].clips[spot.scene];
}
/// The clip in the editor.
pub fn slot(s: *const Session) ?*Slot {
    return s.at(s.open);
}
fn play(s: *Session, i: usize, c: *const Clip) void {
    const t = s.strips.items[i].module.state.track;
    t.queued.store(c.id, .release);
    t.exchange.publish(c);
}
/// Playback hears an edit at once if the open clip is the one that plays.
pub fn commit(s: *Session) void {
    if (s.strip().launched == s.open.scene) s.play(s.open.strip, &(s.slot() orelse return).clip);
}
/// Opens a place in the grid. The keys follow to its track, and to a lane that
/// it plays.
pub fn show(s: *Session, spot: Spot) void {
    s.open = spot;
    const off = s.unheard(spot.strip);
    if (off >> @intCast(s.keys) & 1 != 0) s.keys = @ctz(~off);
    s.arm();
}
fn arm(s: *Session) void {
    for (s.strips.items, 0..) |x, i| {
        const t = x.module.state.track;
        const mine = i == s.open.strip;
        t.armed.store(if (mine) s.keys else Track.unarmed, .monotonic);
        t.recording.store(mine and s.capture, .release);
    }
}
/// An empty bar, for the keys or the sequencer to fill.
pub fn newClip(s: *Session, spot: Spot) !void {
    if (s.at(spot) != null) return s.show(spot);
    const c = try s.engine.alloc.create(Slot);
    s.last_clip += 1;
    const seed: u16 = @truncate(chrono.music.random(@truncate(s.last_clip), 91));
    const style: Style = if (s.slot()) |x| x.style else .techno;
    c.* = .{ .clip = .styled(style, seed), .style = style, .seed = seed };
    c.clip.steps = 16;
    c.clip.sequencer = false;
    c.clip.id = s.last_clip;
    c.clip.silent = s.unheard(spot.strip);
    s.strips.items[spot.strip].clips[spot.scene] = c;
    s.show(spot);
}
/// The lanes that a new clip leaves out. Drums need something that plays them,
/// and a track that leads nowhere else plays only them.
fn unheard(s: *const Session, i: usize) u4 {
    const lane_bit = @as(u4, 1) << Track.drum_lane;
    var pads = false;
    var rest = false;
    for (s.patch.cables.items) |c| if (c.from == s.strips.items[i].module.id) {
        const kind = s.patch.find(c.to).?.kind;
        if (kind == .drums or Module.synthOf(kind) != null) pads = true else {
            rest = true;
            if (kind == .grain) pads = true;
        }
    };
    if (!pads) return lane_bit;
    return if (rest) 0 else ~lane_bit;
}
/// Copies the open clip to the next empty place of its track.
pub fn copyClip(s: *Session) !void {
    const from = s.slot() orelse return;
    for (0..scenes) |k| {
        const scene = (s.open.scene + k) % scenes;
        if (s.strip().clips[scene] != null) continue;
        const c = try s.engine.alloc.create(Slot);
        c.* = from.*;
        s.last_clip += 1;
        c.clip.id = s.last_clip;
        s.strip().clips[scene] = c;
        return s.show(.{ .strip = s.open.strip, .scene = scene });
    }
    return error.TooManyClips;
}
pub fn removeClip(s: *Session) void {
    const c = s.slot() orelse return;
    if (s.strip().launched == s.open.scene) s.stop(s.open.strip);
    s.strip().clips[s.open.scene] = null;
    s.engine.alloc.destroy(c);
}
/// To an empty place. On its own track it keeps playing.
pub fn moveClip(s: *Session, from: Spot, to: Spot) void {
    const c = s.at(from) orelse return;
    if (s.at(to) != null) return;
    const plays = s.strips.items[from.strip].launched == from.scene;
    if (plays and from.strip != to.strip) s.stop(from.strip);
    s.strips.items[from.strip].clips[from.scene] = null;
    s.strips.items[to.strip].clips[to.scene] = c;
    if (plays and from.strip == to.strip) s.strip().launched = to.scene;
    s.show(to);
}
/// From the next bar on, or right away if the song stands still.
pub fn launch(s: *Session, spot: Spot) void {
    const c = s.at(spot) orelse return s.stop(spot.strip);
    s.strips.items[spot.strip].launched = spot.scene;
    s.play(spot.strip, &c.clip);
    s.engine.playing.store(true, .release);
}
pub fn stop(s: *Session, i: usize) void {
    s.strips.items[i].launched = null;
    s.play(i, &Track.nothing);
}
/// The whole row. A track without a clip there falls silent.
pub fn launchScene(s: *Session, scene: usize) void {
    for (0..s.strips.items.len) |i| s.launch(.{ .strip = i, .scene = scene });
}
/// Whether what a track should play still waits for its bar.
pub fn waits(s: *const Session, i: usize) bool {
    const x = &s.strips.items[i];
    const id = if (x.launched) |scene| x.clips[scene].?.clip.id else 0;
    return x.module.state.track.current.load(.acquire) != id;
}
pub fn dress(s: *Session) void {
    const c = s.slot() orelse return;
    c.clip.dress(c.style, c.seed);
    s.commit();
}
pub fn newSeed(s: *Session) void {
    const c = s.slot() orelse return;
    c.seed = @truncate(chrono.music.random(c.seed, 77));
    s.dress();
}
pub fn nextStyle(s: *Session, by: i32) void {
    const c = s.slot() orelse return;
    const n: i32 = @intCast(std.enums.values(Style).len);
    // The first entry means no style at all.
    const now: i32 = @backingInt(c.style);
    c.style = std.enums.values(Style)[@intCast(1 + @mod(now - 1 + by, n - 1))];
    s.dress();
}
/// In sixteenths. Notes past the end are kept for when the clip grows again.
pub fn setLength(s: *Session, steps: i32) void {
    const c = &(s.slot() orelse return).clip;
    const want: u16 = @intCast(std.math.clamp(steps, 1, Clip.max_steps));
    if (want == c.steps) return;
    c.steps = want;
    c.version +%= 1;
    s.commit();
}
pub fn toggleSequencer(s: *Session) void {
    const c = &(s.slot() orelse return).clip;
    c.sequencer = !c.sequencer;
    c.version +%= 1;
    s.commit();
}
/// Leaves a lane out of the sequence, or takes it back in.
pub fn toggleLane(s: *Session, i: usize) void {
    const c = &(s.slot() orelse return).clip;
    c.silent ^= @as(u4, 1) << @intCast(i);
    c.version +%= 1;
    s.commit();
}
pub fn clearPlayed(s: *Session) void {
    (s.slot() orelse return).clip.count = 0;
    s.commit();
}
pub fn lane(s: *const Session) usize {
    return s.keys;
}
pub fn nextLane(s: *Session) void {
    s.keys = (s.keys + 1) % Track.lanes;
    s.arm();
}
pub fn recording(s: *const Session) bool {
    return s.capture;
}
/// Records into the open clip, which starts if it does not play yet.
pub fn record(s: *Session) !void {
    if (!s.capture) {
        try s.newClip(s.open);
        if (s.strip().launched != s.open.scene) s.launch(s.open);
        s.engine.playing.store(true, .release);
    }
    s.capture = !s.capture;
    s.arm();
}
/// Files what was recorded since the last call. True if there was anything.
pub fn collect(s: *Session) bool {
    var changed = false;
    for (s.patch.modules.items) |m| if (m.kind == .plugin) {
        changed = m.state.plugin.watch(m) or changed;
    };
    for (s.strips.items, 0..) |*x, i| while (x.module.state.track.takes.pop()) |take| {
        for (s.strips.items) |*y| for (y.clips) |entry| {
            const c = entry orelse continue;
            if (c.clip.id != take.clip) continue;
            const step: f64 = Track.ticks_per_step;
            const length: f64 = @floatFromInt(c.clip.length());
            const start = if (s.snap) @round(take.start / step) * step else @round(take.start);
            changed = c.clip.add(.{
                .start = @intFromFloat(@mod(start, length)),
                .length = @intFromFloat(std.math.clamp(@round(take.end - take.start), 30, length)),
                .lane = take.lane,
                .pitch = take.pitch,
                .velocity = take.velocity,
            }) or changed;
            if (x == y and x.launched != null and x.clips[x.launched.?] == c) s.play(i, &c.clip);
        };
    };
    return changed;
}
/// Ticks since a clip began, or null while it does not play.
pub fn progress(s: *const Session, spot: Spot) ?f64 {
    const now = s.engine.where() orelse return null;
    const c = s.at(spot) orelse return null;
    const t = s.strips.items[spot.strip].module.state.track;
    if (t.current.load(.acquire) != c.clip.id) return null;
    return @max(0, now - @as(f64, @floatFromInt(t.began.load(.acquire))));
}
pub fn where(s: *const Session) ?f64 {
    return s.progress(s.open);
}
pub fn toggle(s: *Session) void {
    const on = !s.engine.playing.load(.monotonic);
    if (!on) s.capture = false;
    s.arm();
    s.engine.playing.store(on, .release);
}
/// Whether the picture changes by itself: the song plays or a tail still sounds.
/// Free oscillators always run, so only the ends of the chain count.
pub fn busy(s: *const Session) bool {
    if (s.engine.playing.load(.monotonic) or s.engine.where() != null) return true;
    const loud = struct {
        fn f(m: *const Module) bool {
            return @as(f32, @bitCast(m.level.load(.monotonic))) > 0.002;
        }
    }.f;
    for (s.strips.items) |x| if (loud(x.module) or loud(x.channel)) return true;
    return loud(s.out);
}
