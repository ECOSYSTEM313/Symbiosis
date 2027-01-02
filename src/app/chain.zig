//! What stands on a track: MIDI devices behind its clips, then an instrument,
//! then effects before its channel. They are modules and cables like all the
//! others, so the rack shows the same thing. `Session` offers these functions
//! as its own. A track is a number here, and the number after the last one
//! means the master.
const std = @import("std");
const Session = @import("session.zig");
const Outlets = @import("outlets.zig");
const Patch = @import("../rack/patch.zig");
const Module = @import("../rack/module.zig");
const Track = @import("../rack/track.zig");
const voice = @import("voice.zig");
const premade = @import("premade.zig");
const Plugin = Module.Plugin;
const Board = @import("pedalboard.zig");
pub const longest = 64;

/// What can be put on a track.
pub const Item = union(enum) {
    kind: Module.Kind,
    /// A patch of single parts around this oscillator.
    voice: Module.Kind,
    /// A whole synthesizer, which is a patch as well.
    ready: voice.Ready,
    /// A module that is made of others, only for the rack.
    premade: premade.Id,
    plugin: *const Plugin.Entry,
    /// Where it goes. Parts only stand in the rack until somebody wires them.
    pub const Role = enum { device, instrument, effect, part };
    pub fn role(x: Item) Role {
        return switch (x) {
            .voice, .ready => .instrument,
            .premade => .part,
            .plugin => |e| switch (e.sort) {
                .instrument => .instrument,
                .effect => .effect,
                .player => .device,
            },
            .kind => |k| if (Module.device(k) or k == .zones) .device else if (Module.inserts(k)) .effect else if (Module.instrument(k)) .instrument else .part,
        };
    }
    /// What it is made of, if that is more than one module.
    pub fn patch(x: Item) ?*const voice.Patch {
        return switch (x) {
            .voice => |k| voice.of(k),
            .ready => |k| &voice.about(k).patch,
            .premade => |k| &premade.about(k).patch,
            .kind, .plugin => null,
        };
    }
    /// How a project calls what has parts, and what it means by that.
    pub fn word(x: Item) ?[]const u8 {
        return switch (x) {
            inline .voice, .ready => |k| @tagName(k),
            .premade, .kind, .plugin => null,
        };
    }
    pub fn from(text: []const u8) ?Item {
        if (std.meta.stringToEnum(voice.Ready, text)) |k| return .{ .ready = k };
        const k = Module.kindNamed(text) orelse return null;
        return if (Module.oscillates(k)) .{ .voice = k } else null;
    }
};
fn roleOf(m: *const Module) Item.Role {
    if (m.kind == .plugin) return if (m.state.plugin.entry) |*e| (Item{ .plugin = e }).role() else .part;
    return (Item{ .kind = m.kind }).role();
}

/// Where the effects of a track lead.
pub fn goal(s: *const Session, i: usize) *Module {
    return if (i == s.strips.items.len) s.out else s.strips.items[i].channel;
}
/// The effects of a track in the order of the sound: those that stand one after
/// the other right before its channel.
pub fn chain(s: *const Session, i: usize, out: *[longest]u32) []const u32 {
    var n: usize = 0;
    var next = s.goal(i).id;
    while (n < longest) {
        // Where several sounds meet, the chain begins.
        var from: ?Patch.Cable = null;
        var many: usize = 0;
        for (s.patch.cables.items) |c| if (c.to == next and c.input == 0) {
            from = c;
            many += 1;
        };
        const c = from orelse break;
        if (many > 1 or c.output != 0 or !s.patch.find(c.from).?.effect()) break;
        if (std.mem.findScalar(u32, out[0..n], c.from) != null) break;
        out[n] = c.from;
        n += 1;
        next = c.from;
    }
    std.mem.reverse(u32, out[0..n]);
    return out[0..n];
}
/// Where sound enters a track: its first effect, or what the effects lead to.
pub fn head(s: *const Session, i: usize) *Module {
    var room: [longest]u32 = undefined;
    const all = s.chain(i, &room);
    return if (all.len > 0) s.patch.find(all[0]).? else s.goal(i);
}
/// The tracks that the sound of one gets to next, one bit for each, and the one
/// after the last for the master. What it only sends to a return, what records it
/// and what it ducks do not count.
pub fn leads(s: *const Session, i: usize) Bits {
    return destinations(s, i).tracks;
}
const Destinations = struct {
    tracks: Bits = 0,
    external: bool = false,
    muted: bool = false,
};
/// Chain editing follows every cable. Playback and solo follow only open paths.
fn destinations(s: *const Session, i: usize) Destinations {
    var seen = Set.empty;
    var queue: [Patch.max_modules]*const Module = undefined;
    queue[0] = s.strips.items[i].channel;
    var n: usize = 1;
    var k: usize = 0;
    var out = Destinations{};
    while (k < n) : (k += 1) for (s.patch.cables.items) |c| {
        if (c.from != queue[k].id or k == 0 and c.output != 0) continue;
        const at = s.patch.indexOf(c.to).?;
        const to = s.patch.modules.items[at];
        if (!carries(to, c.input) or seen.isSet(at)) continue;
        if (c.muted) {
            out.muted = true;
            continue;
        }
        if (to.kind == .outward or to.kind == .send_return and to.get(0) != 0) out.external = true;
        seen.set(at);
        const t = for (s.strips.items, 0..) |*x, t| {
            if (x.channel == to) break t;
        } else if (to == s.out) s.strips.items.len else {
            queue[n] = to;
            n += 1;
            continue;
        };
        out.tracks |= bit(t);
    };
    return out;
}
/// One for each track, and one more for the master.
pub const Bits = @Int(.unsigned, Session.max_strips + 1);
pub fn bit(i: usize) Bits {
    return @as(Bits, 1) << @intCast(i);
}
/// What comes in at this jack goes on from there.
pub fn carries(m: *const Module, input: u8) bool {
    return m.kind != .tape and m.inputType(input) == .audio and (input == 0 or m.kind == .board_return or !m.effect());
}
/// A track and all that its sound goes through, in the same bits.
pub fn path(s: *const Session, i: usize) Bits {
    const master = bit(s.strips.items.len);
    var all = bit(i);
    var done = master;
    while (all & ~done != 0) {
        const k = @ctz(all & ~done);
        done |= bit(k);
        all |= s.leads(k);
    }
    return all;
}
/// All of its sound goes through other tracks, and none to the master by itself.
pub fn within(s: *const Session, i: usize) bool {
    const to = s.leads(i);
    return to != 0 and to & bit(s.strips.items.len) == 0;
}
/// Nobody hears a track because those that it goes through are mute. What it sends
/// to a return is heard all the same.
pub fn drowned(s: *const Session, i: usize) bool {
    if (!s.stifled(i)) return false;
    const me = s.strips.items[i].channel;
    for (s.patch.cables.items) |c| {
        if (c.muted or c.from != me.id or c.output == 0 or c.output > Module.sends) continue;
        if (me.get(Module.Strip.sendIndex(c.output - 1)) > 0 and carries(s.patch.find(c.to).?, c.input)) return false;
    }
    return true;
}
/// The same, whatever it sends.
pub fn stifled(s: *const Session, i: usize) bool {
    const master = bit(s.strips.items.len);
    const start = destinations(s, i);
    if (start.external) return false;
    var all = start.tracks;
    // An unpatched channel may still be exported on its own. A muted route
    // must not turn into an unpatched channel and reappear in a stem.
    if (all == 0) return start.muted;
    var done: Bits = 0;
    while (all & ~done != 0) {
        const k = @ctz(all & ~done);
        if (bit(k) == master) return false;
        done |= bit(k);
        if (s.strips.items[k].channel.get(2) == 0) {
            const next = destinations(s, k);
            if (next.external) return false;
            all |= next.tracks;
        }
    }
    return true;
}
/// The channel of another track that gives its sound to this one.
pub fn feeds(s: *const Session, c: Patch.Cable, i: usize) bool {
    var room: [longest]u32 = undefined;
    if (c.output != 0 or c.input != 0 or c.from == s.strips.items[i].channel.id) return false;
    if (c.to != s.strips.items[i].channel.id and std.mem.findScalar(u32, s.chain(i, &room), c.to) == null) return false;
    return for (s.strips.items) |*x| {
        if (x.channel.id == c.from) break true;
    } else false;
}
/// When editing collapses parallel routes, keep an audible one if there was one.
pub fn reroute(s: *Session, cable: Patch.Cable) !void {
    s.patch.connectCable(cable) catch |e| {
        if (e != error.AlreadyConnected) return e;
        if (!cable.muted) for (s.patch.cables.items) |*c| {
            if (c.muted and c.same(cable)) c.* = cable;
        };
    };
}
/// Lets the tracks that give their sound to this one give it to whatever comes
/// after it, because this one goes. The caller publishes.
pub fn release(s: *Session, i: usize) !void {
    const me = s.strips.items[i].channel;
    const all = try s.patch.alloc.dupe(Patch.Cable, s.patch.cables.items);
    defer s.patch.alloc.free(all);
    errdefer restore(s, all);
    for (all) |a| if (feeds(s, a, i)) for (all) |b| if (b.from == me.id and b.output == 0 and b.to != a.from) {
        const k = for (s.strips.items, 0..) |*x, k| {
            if (x.channel.id == a.from) break k;
        } else unreachable;
        var joined = b;
        joined.from = a.from;
        joined.to = (try Outlets.like(s, k, s.patch.find(b.to).?)).id;
        joined.muted = a.muted or b.muted;
        try reroute(s, joined);
    };
}
/// The sound of a track goes to the head of another one, and nowhere else.
pub fn pour(s: *Session, i: usize, into: usize) !void {
    const me = s.strips.items[i].channel;
    const all = try s.patch.alloc.dupe(Patch.Cable, s.patch.cables.items);
    defer s.patch.alloc.free(all);
    errdefer restore(s, all);
    for (all) |c| if (c.from == me.id and c.output == 0) s.patch.disconnect(c);
    try s.patch.connect(me, 0, s.head(into), 0);
    try s.engine.publish(&s.patch);
}
/// The MIDI devices of a track, in the order in which notes pass them.
pub fn devices(s: *const Session, i: usize, out: *[longest]u32) []const u32 {
    if (i >= s.strips.items.len or s.strips.items[i].sort() != .midi) return out[0..0];
    var n: usize = 0;
    var from = s.strips.items[i].module;
    while (n < longest) {
        // Whatever takes its notes past a device ends the chain.
        var next: ?*Module = null;
        var many: usize = 0;
        for (s.patch.cables.items) |c| if (c.from == from.id and from.speaks(c.output)) {
            many += 1;
            const to = s.patch.find(c.to).?;
            if (c.output == from.mouth() and to.player()) next = to;
        };
        if (many != 1 or next == null) break;
        out[n] = next.?.id;
        n += 1;
        from = next.?;
    }
    return out[0..n];
}
/// The last thing before the instrument that gives notes.
pub fn source(s: *const Session, i: usize) *Module {
    var room: [longest]u32 = undefined;
    const all = s.devices(i, &room);
    return if (all.len > 0) s.patch.find(all[all.len - 1]).? else s.strips.items[i].module;
}
const Set = std.StaticBitSet(Patch.max_modules);
/// The modules of a track that make its sound, up to its effects.
fn makers(s: *const Session, i: usize) Set {
    var set = Set.empty;
    if (i >= s.strips.items.len or s.strips.items[i].sort() != .midi) return set;
    var a: [longest]u32 = undefined;
    var b: [longest]u32 = undefined;
    const above = s.devices(i, &a);
    const below = s.chain(i, &b);
    const first = s.head(i).id;
    var has_blend = false;
    var has_zones = false;
    var grows = true;
    while (grows) {
        grows = false;
        for (s.patch.cables.items) |c| {
            if (c.to != first or c.input != 0) {
                if (!set.isSet(s.patch.indexOf(c.to).?)) continue;
            }
            const k = s.patch.indexOf(c.from).?;
            if (set.isSet(k) or s.fixed(c.from) or s.stripOf(c.from) != i) continue;
            // Hardware layers stay with the channel across changes of the
            // local instrument, including wrapping that instrument in Zones.
            const m = s.patch.modules.items[k];
            if (m.kind == .pigeon and m.state.pigeon.layer != 0) continue;
            if (std.mem.findScalar(u32, above, c.from) != null or std.mem.findScalar(u32, below, c.from) != null) continue;
            set.set(k);
            const kind = s.patch.modules.items[k].kind;
            if (kind == .blend) has_blend = true;
            if (kind == .zones) has_zones = true;
            grows = true;
        }
    }
    // With no layers left there is no audio path back from Blend to Zones.
    // Keep the splitter reached by this track's MIDI chain in the instrument
    // so the first layer can be added and replacing the rack clears both ends.
    if (has_blend and !has_zones) {
        const from = if (above.len > 0) above[above.len - 1] else s.strips.items[i].module.id;
        for (s.patch.cables.items) |c| {
            if (c.from != from or c.input != 0) continue;
            const k = s.patch.indexOf(c.to).?;
            if (s.patch.modules.items[k].kind != .zones or s.stripOf(c.to) != i) continue;
            set.set(k);
            break;
        }
    }
    return set;
}
/// The same as numbers, in the order of the rack.
pub fn instrument(s: *const Session, i: usize, out: *[longest]u32) []const u32 {
    const set = makers(s, i);
    var n: usize = 0;
    for (s.places.items) |p| if (n < longest and set.isSet(s.patch.indexOf(p.id).?)) {
        out[n] = p.id;
        n += 1;
    };
    return out[0..n];
}

/// The module that splits a track's notes among its layers.
pub fn zonesOf(s: *const Session, i: usize) ?*Module {
    var room: [longest]u32 = undefined;
    return for (s.instrument(i, &room)) |id| {
        const m = s.patch.find(id).?;
        if (m.kind == .zones) break m;
    } else null;
}
/// Where the sounds of the layers meet.
fn blendOf(s: *const Session, i: usize) ?*Module {
    var room: [longest]u32 = undefined;
    return for (s.instrument(i, &room)) |id| {
        const m = s.patch.find(id).?;
        if (m.kind == .blend) break m;
    } else null;
}
/// What makes the sound of one layer and of no other.
fn layerSet(s: *const Session, i: usize, k: u8) Set {
    var set = Set.empty;
    const zones = s.zonesOf(i) orelse return set;
    const blend = blendOf(s, i) orelse return set;
    const all = makers(s, i);
    var grows = true;
    while (grows) {
        grows = false;
        for (s.patch.cables.items) |c| {
            if (c.from == zones.id or c.from == blend.id) continue;
            if ((c.to != blend.id or c.input != k) and !set.isSet(s.patch.indexOf(c.to).?)) continue;
            const from = s.patch.indexOf(c.from).?;
            if (set.isSet(from) or !all.isSet(from)) continue;
            set.set(from);
            grows = true;
        }
    }
    keepShared(s, &set, blend.id, k);
    return set;
}
/// Takes those out of a set that something outside of it hears as well, apart from one
/// jack.
fn keepShared(s: *const Session, set: *Set, to: u32, input: u8) void {
    var shrinks = true;
    while (shrinks) {
        shrinks = false;
        for (s.patch.cables.items) |c| {
            const from = s.patch.indexOf(c.from).?;
            if (!set.isSet(from) or c.to == to and c.input == input or set.isSet(s.patch.indexOf(c.to).?)) continue;
            set.unset(from);
            shrinks = true;
        }
    }
}
fn dropAll(s: *Session, set: *const Set) void {
    // Numbers move when a module goes, so the last one goes first.
    var k = s.patch.modules.items.len;
    while (k > 0) {
        k -= 1;
        if (set.isSet(k)) s.drop(s.patch.modules.items[k].id);
    }
}
/// What a zone plays: the module that somebody would call it by.
pub fn heardBy(s: *const Session, zones: u32, k: u8) ?*Module {
    var first: ?*Module = null;
    for (s.patch.cables.items) |c| if (c.from == zones and c.output == k) {
        const m = s.patch.find(c.to).?;
        if (m.kind != .voices) return m;
        first = first orelse m;
    };
    // The voices of a patch are called after the oscillator that they play.
    const voices = first orelse return null;
    for (s.patch.cables.items) |c| if (c.from == voices.id) {
        const m = s.patch.find(c.to).?;
        if (Module.oscillates(m.kind)) return m;
        // The first rank can take its pitch from a shared controller.
        if (m.kind == .trident) for (s.patch.cables.items) |r| {
            if (r.from != m.id or r.output != 0) continue;
            const osc = s.patch.find(r.to).?;
            if (Module.oscillates(osc.kind)) return osc;
        };
    };
    return voices;
}
/// Puts zones between the notes of a track and its instrument, which becomes the first
/// layer. If there are some already, it tells which.
pub fn divide(s: *Session, i: usize) !*Module {
    if (i >= s.strips.items.len or s.strips.items[i].sort() != .midi) return error.NeedsMidi;
    if (s.zonesOf(i)) |m| return m;
    const silent = s.unheard(i);
    const me = s.strips.items[i].module.id;
    const from = source(s, i);
    const to = s.head(i);
    const row = rowOf(s, from.id);
    const set = makers(s, i);
    const count = s.places.items.len;
    const old = try s.patch.alloc.dupe(Patch.Cable, s.patch.cables.items);
    defer s.patch.alloc.free(old);
    errdefer {
        restore(s, old);
        while (s.places.items.len > count) s.drop(s.places.items[s.places.items.len - 1].id);
    }
    const zones = try s.put(.zones, row, me);
    const blend = try s.put(.blend, row, me);
    // Drums go on hearing nothing but drums.
    var ear_of: ?u8 = null;
    for (s.patch.cables.items) |*c| {
        if (c.from == from.id and from.speaks(c.output) and set.isSet(s.patch.indexOf(c.to).?)) {
            ear_of = if (ear_of == null or ear_of == c.output) c.output else from.mouth();
            c.from = zones.id;
            c.output = 0;
        } else if (c.to == to.id and c.input == 0 and set.isSet(s.patch.indexOf(c.from).?)) {
            c.to = blend.id;
            c.input = 0;
        }
    }
    // An instrument may have heard two outputs of the track.
    s.patch.untwin();
    try s.patch.connect(from, ear_of orelse from.mouth(), zones, 0);
    try s.patch.connect(blend, 0, to, 0);
    try s.engine.publish(&s.patch);
    // They stand on both sides of what they hold together.
    const next = after(s, from.id, zones.id);
    s.moveModule(zones.id, row, next);
    var room: [longest]u32 = undefined;
    var last = zones.id;
    for (s.instrument(i, &room)) |id| if (id != blend.id and rowOf(s, id) == row) {
        last = id;
    };
    s.moveModule(blend.id, row, after(s, last, blend.id));
    settle(s, i, silent);
    try s.engine.publish(&s.patch);
    return zones;
}
/// Puts an instrument behind one of the zones, instead of what was there.
pub fn layer(s: *Session, i: usize, k: u8, item: Item) !*Module {
    if (item.role() != .instrument) return error.NeedsInstrument;
    const zones = s.zonesOf(i) orelse return error.Gone;
    const blend = blendOf(s, i) orelse return error.Gone;
    const silent = s.unheard(i);
    const row = rowOf(s, zones.id);
    const count = s.places.items.len;
    const first, const last = try build(s, item, row, s.strips.items[i].module.id);
    {
        errdefer while (s.places.items.len > count) s.drop(s.places.items[s.places.items.len - 1].id);
        try s.patch.cables.ensureUnusedCapacity(s.patch.alloc, 2);
    }
    const added = s.places.items.len - count;
    empty(s, i, k);
    s.patch.connect(zones, k, first, ear(first)) catch unreachable;
    s.patch.connect(last, 0, blend, k) catch unreachable;
    // It goes in front of where the sounds meet, in the order in which it was built.
    var new: [longest]u32 = undefined;
    for (new[0..added], s.places.items[s.places.items.len - added ..]) |*id, *p| id.* = p.id;
    for (new[0..added]) |id| s.moveModule(id, rowOf(s, id), if (rowOf(s, id) == row) blend.id else null);
    settle(s, i, silent);
    try s.engine.publish(&s.patch);
    return first;
}
fn empty(s: *Session, i: usize, k: u8) void {
    const set = layerSet(s, i, k);
    dropAll(s, &set);
    const zones = s.zonesOf(i) orelse return;
    // What is shared stays, but not for this zone.
    var n = s.patch.cables.items.len;
    while (n > 0) {
        n -= 1;
        const c = s.patch.cables.items[n];
        if (c.from == zones.id and c.output == k) _ = s.patch.cables.orderedRemove(n);
    }
}
/// Removes what a zone plays.
pub fn unlayer(s: *Session, i: usize, k: u8) !void {
    const silent = s.unheard(i);
    empty(s, i, k);
    settle(s, i, silent);
    try s.engine.publish(&s.patch);
}

/// Puts something on a track: an effect before another one or at the end, a
/// MIDI device likewise, and an instrument instead of the one that was there.
pub fn load(s: *Session, i: usize, item: Item, before: ?u32) !*Module {
    if (item == .kind and item.kind == .board_split) return Board.build(s, i, before);
    return loadSingle(s, i, item, before);
}

/// The single-module API can insert an individual splitter without implicitly
/// creating five other devices. The browser uses load to assemble a board.
pub fn loadSingle(s: *Session, i: usize, item: Item, before: ?u32) !*Module {
    const role = item.role();
    const midi = i < s.strips.items.len and s.strips.items[i].sort() == .midi;
    if ((role == .device or role == .instrument) and !midi) return error.NeedsMidi;
    if (role == .instrument) return replace(s, i, item);
    if (item == .kind and item.kind == .zones) return divide(s, i);
    const m = try make(s, item, rowOf(s, s.goal(i).id), if (i < s.strips.items.len) s.strips.items[i].module.id else 0);
    errdefer s.drop(m.id);
    if (role != .part) {
        const old = try s.patch.alloc.dupe(Patch.Cable, s.patch.cables.items);
        defer s.patch.alloc.free(old);
        errdefer restore(s, old);
        if (before != null or !try Board.insert(s, i, m)) try link(s, m, i, before);
        try s.engine.publish(&s.patch);
    } else try s.engine.publish(&s.patch);
    return m;
}
/// Puts back the cables that were there before, when something has failed.
pub fn restore(s: *Session, old: []const Patch.Cable) void {
    s.patch.cables.shrinkRetainingCapacity(0);
    s.patch.cables.appendSliceAssumeCapacity(old);
}
pub fn make(s: *Session, item: Item, row: u16, owner: u32) !*Module {
    switch (item) {
        .kind => |k| return if (k == .drums) s.putKit(row, owner) else s.put(k, row, owner),
        .voice, .ready, .premade => unreachable,
        .plugin => |e| {
            const m = try s.put(.plugin, row, owner);
            errdefer s.drop(m.id);
            try m.state.plugin.load(m, e);
            return m;
        },
    }
}
fn rowOf(s: *const Session, id: u32) u16 {
    for (s.places.items) |p| if (p.id == id) return p.row;
    return 0;
}
/// The jack that takes notes.
fn ear(m: *const Module) u8 {
    for (Module.describe(m.kind).in, 0..) |port, k| if (port.type == .notes) return @intCast(k);
    unreachable;
}
/// The jack of a device that stands for this one of another. Plug-ins give all
/// their notes at the same one.
fn alike(m: *const Module, from: *const Module, output: u8) u8 {
    return if (m.kind == .plugin or from.kind == .plugin) m.mouth() else output;
}
/// A drum rack hears the drums of a track, and everything else hears all of it.
fn jackFor(m: *const Module) u8 {
    return if (m.kind == .drums or Module.synthOf(m.kind) != null and m.kind != .wolf16) Track.first_lane + Track.drum_lane else Track.all;
}
/// New modules on a row, not joined to anything else. A patch comes with its own
/// cables. Tells which one takes the notes, and which one gives the sound.
fn build(s: *Session, item: Item, row: u16, owner: u32) !struct { *Module, *Module } {
    const count = s.places.items.len;
    errdefer while (s.places.items.len > count) s.drop(s.places.items[s.places.items.len - 1].id);
    const patch = item.patch() orelse {
        const m = try make(s, item, row, owner);
        return .{ m, m };
    };
    var made: [longest]*Module = undefined;
    const number = Session.Bundle.top(s) + 1;
    for (patch.parts, made[0..patch.parts.len]) |part, *m| {
        const offset = part.row_offset orelse @as(u16, @intFromBool(part.under));
        m.* = try s.put(part.kind, @min(row +| offset, Session.rows - 1), owner);
        for (part.set) |set| std.debug.assert(m.*.setNamed(set[0], set[1]));
    }
    for (patch.cables) |c| {
        const from = made[c[0]];
        const to = made[c[2]];
        try s.patch.connect(from, jack(Module.describe(from.kind).out, c[1]), to, jack(Module.describe(to.kind).in, c[3]));
    }
    if (item == .premade) for (s.places.items[count..], 0..) |*p, i| {
        p.bundle = premade.faceOf(item.premade, i);
        p.bundle.number = number;
    };
    return .{ made[0], made[patch.parts.len - 1] };
}
fn jack(list: []const Module.Port, word: []const u8) u8 {
    for (list, 0..) |port, i| if (std.mem.eql(u8, port.name, word)) return @intCast(i);
    unreachable;
}
/// Something for the rack of a track, or of the master, without cables.
pub fn loose(s: *Session, i: usize, item: Item, row: u16) !*Module {
    const count = s.places.items.len;
    const m = (try build(s, item, row, if (i < s.strips.items.len) s.strips.items[i].module.id else 0))[0];
    errdefer while (s.places.items.len > count) s.drop(s.places.items[s.places.items.len - 1].id);
    try s.engine.publish(&s.patch);
    return m;
}
/// Removes what makes the sound of a track. What something else listens to as
/// well stays.
fn clear(s: *Session, i: usize) void {
    s.strips.items[i].made = null;
    const to = s.head(i);
    var set = makers(s, i);
    keepShared(s, &set, to.id, 0);
    dropAll(s, &set);
}
/// Leaves a track without an instrument.
pub fn unload(s: *Session, i: usize) !void {
    clear(s, i);
    try s.engine.publish(&s.patch);
}
fn replace(s: *Session, i: usize, item: Item) !*Module {
    const me = s.strips.items[i].module.id;
    const silent = s.unheard(i);
    // The new one first, so that nothing is lost if there is no room for it.
    const count = s.places.items.len;
    const first, const last = try build(s, item, rowOf(s, me), me);
    {
        errdefer while (s.places.items.len > count) s.drop(s.places.items[s.places.items.len - 1].id);
        try s.patch.cables.ensureUnusedCapacity(s.patch.alloc, 2);
    }
    const to = s.head(i);
    const from = source(s, i);
    clear(s, i);
    if (item.patch() != null) s.strips.items[i].made = item;
    s.patch.connect(from, if (from.kind == .plugin) from.mouth() else jackFor(last), first, ear(first)) catch unreachable;
    s.patch.connect(last, 0, to, 0) catch unreachable;
    if (item.patch() == null) {
        s.moveModule(first.id, rowOf(s, from.id), after(s, from.id, first.id));
    }
    settle(s, i, silent);
    try s.engine.publish(&s.patch);
    return first;
}
/// Clips that left out what nobody heard follow a new instrument.
fn settle(s: *Session, i: usize, silent: u4) void {
    const now = s.unheard(i);
    for (s.strips.items[i].clips) |entry| if (entry) |x| {
        const c = &x.body.notes.clip;
        if (c.silent != silent or now == silent) continue;
        c.silent = now;
        c.version +%= 1;
    };
    const Off = struct { i: usize, was: u4, now: u4 };
    if (now != silent) Session.Timeline.remake(s, Off{ .i = i, .was = silent, .now = now }, struct {
        fn concerns(x: Off, c: *const Session.Slot, k: usize) bool {
            return k == x.i and c.body.notes.clip.silent == x.was;
        }
    }.concerns, struct {
        fn f(x: Off, c: *Session.Slot, _: usize) bool {
            c.body.notes.clip.silent = x.now;
            c.body.notes.clip.version +%= 1;
            return true;
        }
    }.f) catch {};
    if (s.strips.items[i].launched) |scene| s.hand(i, s.strips.items[i].clips[scene]);
    if (s.open.strip == i) s.attend();
}
/// Zones or a blend goes, and whatever was behind it hears what was in front of it.
fn pass(s: *Session, m: *const Module) void {
    const cables = &s.patch.cables;
    const all = cables.items.len;
    for (0..all) |a| for (0..all) |b| {
        const in = cables.items[a];
        const out = cables.items[b];
        if (in.to != m.id or out.from != m.id or in.from == m.id or in.from == out.to) continue;
        if (m.inputType(in.input) == .cv) continue;
        var joined = out;
        joined.from = in.from;
        joined.output = in.output;
        joined.muted = in.muted or out.muted;
        reroute(s, joined) catch {};
    };
}
/// The module that stands behind another one on its row.
fn after(s: *const Session, id: u32, but: u32) ?u32 {
    for (s.places.items, 0..) |p, k| if (p.id == id) {
        for (s.places.items[k + 1 ..]) |q| if (q.row == p.row and q.id != but) return q.id;
    };
    return null;
}
/// Joins an effect or a MIDI device to a chain, and stands it beside its neighbour.
fn link(s: *Session, m: *Module, i: usize, before: ?u32) !void {
    var room: [longest]u32 = undefined;
    if (roleOf(m) == .effect) {
        const all = s.chain(i, &room);
        const to = if (before != null and std.mem.findScalar(u32, all, before.?) != null) s.patch.find(before.?).? else s.goal(i);
        for (s.patch.cables.items) |*c| if (c.to == to.id and c.input == 0) {
            c.to = m.id;
        };
        try s.patch.connect(m, 0, to, 0);
        s.moveModule(m.id, rowOf(s, to.id), to.id);
        return;
    }
    const all = s.devices(i, &room);
    const at = if (before) |b| std.mem.findScalar(u32, all, b) orelse all.len else all.len;
    const from = if (at == 0) s.strips.items[i].module else s.patch.find(all[at - 1]).?;
    for (s.patch.cables.items) |*c| {
        if (c.from != from.id or !from.speaks(c.output)) continue;
        c.from = m.id;
        c.output = alike(m, from, c.output);
    }
    s.patch.untwin();
    try s.patch.connect(from, from.mouth(), m, ear(m));
    s.moveModule(m.id, rowOf(s, from.id), after(s, from.id, m.id));
}
/// Joins the cables on both sides of an effect or a MIDI device, so that
/// everything goes on without it.
fn bridge(s: *Session, m: *const Module) void {
    const cables = &s.patch.cables;
    const all = cables.items.len;
    const role = roleOf(m);
    for (0..all) |i| for (0..all) |k| {
        const a = cables.items[i];
        const b = cables.items[k];
        if (a.to != m.id or a.input != (if (role == .effect) 0 else ear(m)) or b.from != m.id) continue;
        const from = s.patch.find(a.from).?;
        const to = s.patch.find(b.to).?;
        // Every jack of a device hands on what came in, sorted like before.
        const output = if (role == .effect) (if (b.output == 0) a.output else continue) else if (!m.speaks(b.output)) continue else if (b.output == m.mouth()) a.output else if (a.output == from.mouth()) alike(from, m, b.output) else if (a.output == b.output) b.output else continue;
        if (output >= Module.describe(from.kind).out.len or Session.PadChain.finalReturn(s, from, output, b)) continue;
        // In a loop of two, nothing would be left to slow it down.
        if (from == to or from.id == m.id) continue;
        var joined = b;
        joined.from = from.id;
        joined.output = output;
        joined.muted = a.muted or b.muted;
        reroute(s, joined) catch {};
    };
}
/// Removes a module.
pub fn takeOut(s: *Session, id: u32) void {
    const m = s.patch.find(id) orelse return;
    if (m.switches()) {
        bridge(s, m);
    } else if (m.kind == .zones or m.kind == .blend) {
        pass(s, m);
    } else {
        Session.PadChain.detachPart(s, m);
    }
    s.drop(id);
}
/// Which track's chain an effect or a MIDI device stands in.
pub fn chainOf(s: *const Session, id: u32) ?usize {
    var room: [longest]u32 = undefined;
    for (0..s.strips.items.len + 1) |i| {
        if (std.mem.findScalar(u32, s.chain(i, &room), id) != null) return i;
        if (std.mem.findScalar(u32, s.devices(i, &room), id) != null) return i;
    }
    return null;
}
/// Puts an effect or a MIDI device before another one, or at the end of a
/// track. Its other cables stay as they are.
pub fn moveEffect(s: *Session, id: u32, to: usize, before: ?u32) !void {
    if (before == id) return;
    const m = s.patch.find(id) orelse return;
    if (m.kind == .board_split or m.kind == .board_return) return error.CheckBoardWiring;
    const now = s.chainOf(id) orelse return;
    var room: [longest]u32 = undefined;
    const effect = roleOf(m) == .effect;
    if (!effect and (to >= s.strips.items.len or s.strips.items[to].sort() != .midi)) return error.NeedsMidi;
    if (before) |b| if (std.mem.findScalar(u32, if (effect) s.chain(to, &room) else s.devices(to, &room), b) == null) return;
    const all = if (effect) s.chain(now, &room) else s.devices(now, &room);
    const place = std.mem.findScalar(u32, all, id).?;
    if (now == to and before == if (place + 1 < all.len) all[place + 1] else null) return;
    const next = if (place + 1 < all.len) all[place + 1] else s.goal(now).id;
    const old = try s.patch.alloc.dupe(Patch.Cable, s.patch.cables.items);
    defer s.patch.alloc.free(old);
    errdefer restore(s, old);
    if (effect) {
        // One cable leads on from it. It goes, and what came in goes there.
        const out = Patch.Cable{ .from = id, .output = 0, .to = next, .input = 0 };
        const muted = for (old) |c| {
            if (c.same(out)) break c.muted;
        } else false;
        s.patch.disconnect(out);
        for (s.patch.cables.items) |*c| if (c.to == id and c.input == 0) {
            c.to = next;
            c.muted = c.muted or muted;
        };
    } else {
        bridge(s, m);
        var k: usize = 0;
        while (k < s.patch.cables.items.len) {
            const c = s.patch.cables.items[k];
            if (c.from == id and m.speaks(c.output) or c.to == id and c.input == ear(m)) _ = s.patch.cables.orderedRemove(k) else k += 1;
        }
    }
    try link(s, m, to, before);
    try s.engine.publish(&s.patch);
    for (s.places.items) |*p| if (p.id == id) {
        p.owner = if (to < s.strips.items.len) s.strips.items[to].module.id else 0;
    };
}

test "routing cable mute survives audio and MIDI insertion, movement and removal" {
    const expect = std.testing.expect;
    const s = try Session.create(std.testing.allocator, 48000);
    defer s.destroy();
    const i = try s.addTrack(.audio);
    const audio = &s.strips.items[i];
    const a = Patch.Cable{ .from = audio.module.id, .output = 0, .to = audio.channel.id, .input = 0 };
    try s.setCable(a, true, 100);
    const fx = try s.load(i, .{ .kind = .crusher }, null);
    try expect(s.chainOf(fx.id) == i);
    try s.removeModule(fx.id);
    for (s.patch.cables.items) |c| {
        if (c.same(a)) {
            try expect(c.muted);
            break;
        }
    } else return error.LostAudio;
    try s.setCable(a, false, 100);
    const moved = try s.load(i, .{ .kind = .crusher }, null);
    try s.setCable(.{ .from = moved.id, .output = 0, .to = audio.channel.id, .input = 0 }, true, 100);
    try s.moveEffect(moved.id, 0, null);
    for (s.patch.cables.items) |c| {
        if (c.same(a)) {
            try expect(c.muted);
            break;
        }
    } else return error.LostAudio;

    const track = s.strips.items[0].module;
    const midi = for (s.patch.cables.items) |c| {
        if (c.from == track.id and track.speaks(c.output)) break c;
    } else return error.MissingNotes;
    try s.setCable(midi, true, 100);
    const arp = try s.load(0, .{ .kind = .arpeggiator }, null);
    try expect(s.chainOf(arp.id) == 0);
    try s.removeModule(arp.id);
    for (s.patch.cables.items) |c| {
        if (c.same(midi)) {
            try expect(c.muted);
            break;
        }
    } else return error.LostNotes;
}

test "routing cable mute keeps a channel silent through grouping and release" {
    const expect = std.testing.expect;
    const s = try Session.create(std.testing.allocator, 48000);
    defer s.destroy();
    const i = try s.addTrack(.audio);
    const channel = s.strips.items[i].channel;
    const way = Patch.Cable{ .from = channel.id, .output = 0, .to = s.head(s.strips.items.len).id, .input = 0 };
    try s.setCable(way, true, 100);
    try expect(s.leads(i) == 0 and s.stifled(i) and Outlets.goal(s, i) == .none);
    try expect(!carries(channel, channel.cvInput(0).?) and !carries(channel, 255));
    const g = try Session.Groups.gather(s, bit(i));
    try expect(s.stifled(g + 1) and s.leads(g + 1) == 0);
    try s.erase(g);
    try expect(s.stifled(i));
    try s.setCable(way, false, 100);
    try expect(!s.stifled(i) and s.leads(i) == bit(s.strips.items.len));
}
