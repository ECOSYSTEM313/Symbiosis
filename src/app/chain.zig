//! What stands on a track: MIDI devices behind its clips, then an instrument,
//! then effects before its channel. They are modules and cables like all the
//! others, so the rack shows the same thing. `Session` offers these functions
//! as its own. A track is a number here, and the number after the last one
//! means the master.
const std = @import("std");
const Session = @import("session.zig");
const Patch = @import("../rack/patch.zig");
const Module = @import("../rack/module.zig");
const Track = @import("../rack/track.zig");
const voice = @import("voice.zig");
const Plugin = Module.Plugin;
pub const longest = 64;

/// What can be put on a track.
pub const Item = union(enum) {
    kind: Module.Kind,
    /// A patch of single parts around this oscillator.
    voice: Module.Kind,
    plugin: *const Plugin.Entry,
    /// Where it goes. Parts only stand in the rack until somebody wires them.
    pub const Role = enum { device, instrument, effect, part };
    pub fn role(x: Item) Role {
        return switch (x) {
            .voice => .instrument,
            .plugin => |e| switch (e.sort) {
                .instrument => .instrument,
                .effect => .effect,
                .player => .device,
            },
            .kind => |k| if (Module.device(k)) .device else if (Module.inserts(k)) .effect else if (Module.instrument(k)) .instrument else .part,
        };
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
fn source(s: *const Session, i: usize) *Module {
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
    var grows = true;
    while (grows) {
        grows = false;
        for (s.patch.cables.items) |c| {
            if (c.to != first or c.input != 0) {
                if (!set.isSet(s.patch.indexOf(c.to).?)) continue;
            }
            const k = s.patch.indexOf(c.from).?;
            if (set.isSet(k) or s.fixed(c.from) or s.stripOf(c.from) != i) continue;
            if (std.mem.findScalar(u32, above, c.from) != null or std.mem.findScalar(u32, below, c.from) != null) continue;
            set.set(k);
            grows = true;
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

/// Puts something on a track: an effect before another one or at the end, a
/// MIDI device likewise, and an instrument instead of the one that was there.
pub fn load(s: *Session, i: usize, item: Item, before: ?u32) !*Module {
    const role = item.role();
    const midi = i < s.strips.items.len and s.strips.items[i].sort() == .midi;
    if ((role == .device or role == .instrument) and !midi) return error.NeedsMidi;
    if (role == .instrument) return replace(s, i, item);
    const m = try make(s, item, rowOf(s, s.goal(i).id), if (i < s.strips.items.len) s.strips.items[i].module.id else 0);
    errdefer s.drop(m.id);
    if (role != .part) {
        const old = try s.patch.alloc.dupe(Patch.Cable, s.patch.cables.items);
        defer s.patch.alloc.free(old);
        errdefer restore(s, old);
        try link(s, m, i, before);
        try s.engine.publish(&s.patch);
    } else try s.engine.publish(&s.patch);
    return m;
}
fn restore(s: *Session, old: []const Patch.Cable) void {
    s.patch.cables.shrinkRetainingCapacity(0);
    s.patch.cables.appendSliceAssumeCapacity(old);
}
fn make(s: *Session, item: Item, row: u8, owner: u32) !*Module {
    switch (item) {
        .kind => |k| return if (k == .drums) s.putKit(row, owner) else s.put(k, row, owner),
        .voice => unreachable,
        .plugin => |e| {
            const m = try s.put(.plugin, row, owner);
            errdefer s.drop(m.id);
            try m.state.plugin.load(m, e);
            return m;
        },
    }
}
fn rowOf(s: *const Session, id: u32) u8 {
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
fn build(s: *Session, item: Item, row: u8, owner: u32) !struct { *Module, *Module } {
    const count = s.places.items.len;
    errdefer while (s.places.items.len > count) s.drop(s.places.items[s.places.items.len - 1].id);
    if (item != .voice) {
        const m = try make(s, item, row, owner);
        return .{ m, m };
    }
    const recipe = voice.of(item.voice);
    const at = Place{ .s = s, .owner = owner };
    const voices = try at.put(.{ .kind = .voices, .set = recipe.voices }, row);
    const lfo = if (recipe.lfo) |x| try at.put(x, row) else null;
    const osc = try at.put(.{ .kind = item.voice, .set = recipe.osc }, row);
    const envelope = try at.put(recipe.envelope, row);
    const second = if (recipe.second) |x| try at.put(x, row) else envelope;
    try at.wire(voices, "Pitch", osc, "Pitch");
    try at.wire(voices, "Gate", osc, "Gate");
    if (lfo) |x| try at.wire(x, "Out", osc, "PWM");
    for ([_]*Module{ envelope, second }, 0..) |e, i| if (i == 0 or e != envelope) {
        try at.wire(voices, "Gate", e, "Gate");
        try at.wire(voices, "Velo", e, "Velo");
    };
    const under = @min(row + 1, Session.rows - 1);
    var last = osc;
    for (recipe.filters, 1..) |x, i| {
        const f = try at.put(x, under);
        try at.wire(last, "Out", f, "In");
        if (i == recipe.filters.len) {
            try at.wire(envelope, "Env", f, "Cutoff");
            // The wheel of a keyboard opens it.
            try at.wire(voices, "Mod", f, "Cutoff");
        }
        try at.wire(voices, "Pitch", f, "Pitch");
        last = f;
    }
    const amp = try at.put(recipe.amp, under);
    try at.wire(last, "Out", amp, "In");
    try at.wire(second, "Env", amp, "CV");
    try at.wire(voices, "Velo", amp, "Velo");
    return .{ voices, amp };
}
/// Puts the parts of a voice into the rack, and cables between them by the
/// names of their jacks. Parts without such a jack go without.
const Place = struct {
    s: *Session,
    owner: u32,
    fn put(x: Place, part: voice.Part, row: u8) !*Module {
        const m = try x.s.put(part.kind, row, x.owner);
        for (part.set) |set| std.debug.assert(m.setNamed(set[0], set[1]));
        return m;
    }
    fn jack(list: []const Module.Port, word: []const u8) ?u8 {
        for (list, 0..) |port, i| if (std.mem.eql(u8, port.name, word)) return @intCast(i);
        return null;
    }
    fn wire(x: Place, from: *const Module, out: []const u8, to: *const Module, in: []const u8) !void {
        const a = jack(Module.describe(from.kind).out, out) orelse return;
        try x.s.patch.connect(from, a, to, jack(Module.describe(to.kind).in, in) orelse return);
    }
};
/// Something for the rack of a track, or of the master, without cables.
pub fn loose(s: *Session, i: usize, item: Item, row: u8) !*Module {
    const count = s.places.items.len;
    const m = (try build(s, item, row, if (i < s.strips.items.len) s.strips.items[i].module.id else 0))[0];
    errdefer while (s.places.items.len > count) s.drop(s.places.items[s.places.items.len - 1].id);
    try s.engine.publish(&s.patch);
    return m;
}
/// Removes what makes the sound of a track. What something else listens to as
/// well stays.
fn clear(s: *Session, i: usize) void {
    const to = s.head(i);
    var set = makers(s, i);
    var shrinks = true;
    while (shrinks) {
        shrinks = false;
        for (s.patch.cables.items) |c| {
            const from = s.patch.indexOf(c.from).?;
            if (!set.isSet(from) or c.to == to.id and c.input == 0 or set.isSet(s.patch.indexOf(c.to).?)) continue;
            set.unset(from);
            shrinks = true;
        }
    }
    // Numbers move when a module goes, so the last one goes first.
    var k = s.patch.modules.items.len;
    while (k > 0) {
        k -= 1;
        if (set.isSet(k)) s.drop(s.patch.modules.items[k].id);
    }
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
    s.patch.connect(from, if (from.kind == .plugin) from.mouth() else jackFor(last), first, ear(first)) catch unreachable;
    s.patch.connect(last, 0, to, 0) catch unreachable;
    if (item != .voice) {
        s.moveModule(first.id, rowOf(s, from.id), after(s, from.id, first.id));
    }
    // Clips that left out what nobody heard follow the new instrument.
    const now = s.unheard(i);
    for (s.strips.items[i].clips) |entry| if (entry) |x| {
        const c = &x.body.notes.clip;
        if (c.silent != silent or now == silent) continue;
        c.silent = now;
        c.version +%= 1;
    };
    if (s.strips.items[i].launched) |scene| s.hand(i, s.strips.items[i].clips[scene]);
    if (s.open.strip == i) s.show(s.open);
    try s.engine.publish(&s.patch);
    return first;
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
    const cables = &s.patch.cables;
    var k: usize = 0;
    while (k < cables.items.len) {
        const c = cables.items[k];
        k += 1;
        if (c.from != from.id or !from.speaks(c.output)) continue;
        const moved = Patch.Cable{ .from = m.id, .output = alike(m, from, c.output), .to = c.to, .input = c.input };
        // Two of them may have become the same.
        for (cables.items) |other| {
            if (std.meta.eql(other, moved)) break;
        } else {
            cables.items[k - 1] = moved;
            continue;
        }
        k -= 1;
        _ = cables.orderedRemove(k);
    }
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
        if (output >= Module.describe(from.kind).out.len) continue;
        // In a loop of two, nothing would be left to slow it down.
        if (from == to or from.id == m.id) continue;
        // They may already be joined.
        s.patch.connect(from, output, to, b.input) catch {};
    };
}
/// Removes a module.
pub fn takeOut(s: *Session, id: u32) void {
    const m = s.patch.find(id) orelse return;
    if (m.switches()) bridge(s, m);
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
        s.patch.disconnect(.{ .from = id, .output = 0, .to = next, .input = 0 });
        for (s.patch.cables.items) |*c| if (c.to == id and c.input == 0) {
            c.to = next;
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
