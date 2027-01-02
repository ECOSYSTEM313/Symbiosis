//! A pad chain is an ordinary run of stereo patches. The first cable
//! starts at the pad's dedicated output, the last goes to the same inputs
//! as the chosen bus. The original bus carries all other pads as before.
//! No second copy of the chain, controls or DSP is saved on the kit.
const std = @import("std");
const Session = @import("session.zig");
const Chain = @import("chain.zig");
const Project = @import("project.zig");
const Module = @import("../rack/module.zig");
const Drum = @import("../rack/drum.zig");
const Cable = @import("../rack/patch.zig").Cable;
const Bundle = Session.Bundle;
pub const max = 32;

const End = struct {
    id: u32,
    jack: u8 = 0,
    fn feeds(e: End, c: Cable) bool {
        return c.from == e.id and c.output == e.jack;
    }
    fn takes(e: End, c: Cable) bool {
        return c.to == e.id and c.input == e.jack;
    }
};

const Unit = struct { in: End, out: End };

fn place(s: *const Session, id: u32) ?Session.Place {
    for (s.places.items) |p| if (p.id == id) return p;
    return null;
}
fn station(s: *const Session, id: u32, pad: u8) !*Module {
    const kit = s.patch.find(id) orelse return error.Gone;
    if (kit.kind != .drums or pad >= Drum.pads) return error.NoPad;
    return kit;
}

// A managed insert must not open a second output around the strip fader.
fn bypassesStrip(k: Module.Kind) bool {
    return k == .outward or k == .cv_out or k == .send_return or k == .out;
}

pub fn supports(item: Session.Item) bool {
    return switch (item) {
        .plugin => |e| e.sort == .effect,
        .kind => |k| blk: {
            if (k == .plugin or k == .board_split or k == .board_return or bypassesStrip(k)) break :blk false;
            const d = Module.describe(k);
            if (d.in.len == 0 or d.out.len == 0 or d.in[0].type != .audio or d.out[0].type != .audio) break :blk false;
            if (Module.inserts(k)) break :blk true;
            // An ordinary rack processor such as a filter also works.
            // Exclude sources, channel strips and ambiguous multi-way parts.
            if (item.role() != .part or k == .channel or k == .tape) break :blk false;
            for (d.in[1..]) |p| if (p.type == .audio and !std.mem.eql(u8, p.name, "Side")) break :blk false;
            for (d.out[1..]) |p| if (p.type == .audio) break :blk false;
            break :blk true;
        },
        else => false,
    };
}

/// Prefer explicitly exposed audio ports. A serial box can also be
/// recognized by its sole free audio inlet and outlet.
fn boundary(s: *const Session, members: []const u32, output: bool) !End {
    var given: ?End = null;
    var free: ?End = null;
    var many = false;
    for (members) |id| {
        const m = s.patch.find(id) orelse return error.Gone;
        const b = Bundle.of(s, id) orelse return error.Gone;
        for (if (output) m.about.out else m.about.in, 0..) |port, i| {
            if (port.type != .audio or !m.shows(output, i)) continue;
            const end = End{ .id = id, .jack = @intCast(i) };
            const busy = for (s.patch.cables.items) |c| {
                if (output and end.feeds(c) and std.mem.findScalar(u32, members, c.to) != null) break true;
                if (!output and end.takes(c) and std.mem.findScalar(u32, members, c.from) != null) break true;
            } else false;
            if (b.hasJack(output, i)) {
                if (given != null or busy) return error.AmbiguousPadPorts;
                given = end;
            }
            if (!busy) {
                many = free != null;
                free = end;
            }
        }
    }
    return given orelse if (many) error.AmbiguousPadPorts else free orelse error.NoPadProcessor;
}

fn unit(s: *const Session, kit: u32, id: u32, loose: bool) !Unit {
    const home = place(s, kit) orelse return error.Gone;
    const p = place(s, id) orelse return error.Gone;
    const m = s.patch.find(id) orelse return error.Gone;
    if (m.parent != 0 or s.fixed(id) or p.owner != home.owner or kit == id) return error.NoPadProcessor;
    if (p.bundle.on() and p.bundle.number != home.bundle.number) {
        var buf: [Bundle.most]u32 = undefined;
        const members = Bundle.members(s, p.bundle.number, &buf);
        for (members) |member| {
            const part = s.patch.find(member) orelse return error.Gone;
            if (s.fixed(member) or (place(s, member) orelse return error.Gone).owner != home.owner or part.kind == .drums or bypassesStrip(part.kind)) return error.NoPadProcessor;
        }
        const a = try boundary(s, members, false);
        const b = try boundary(s, members, true);
        // The inlet must actually feed the outlet. Internal CV routing and
        // parallel paths are fine. Do not steal any existing external wire.
        var reachable: [Bundle.most]bool = @splat(false);
        reachable[std.mem.findScalar(u32, members, a.id).?] = true;
        var changed = true;
        while (changed) {
            changed = false;
            for (s.patch.cables.items) |c| {
                const from = std.mem.findScalar(u32, members, c.from);
                const to = std.mem.findScalar(u32, members, c.to);
                if (loose and ((from == null) != (to == null))) return error.PadAlreadyWired;
                if (from == null or to == null or !reachable[from.?] or reachable[to.?] or c.muted) continue;
                if (s.patch.find(c.from).?.about.out[c.output].type != .audio or s.patch.find(c.to).?.inputType(c.input) != .audio) continue;
                reachable[to.?] = true;
                changed = true;
            }
        }
        if (!reachable[std.mem.findScalar(u32, members, b.id).?]) return error.NoPadProcessor;
        return .{ .in = a, .out = b };
    }
    if (if (m.kind == .plugin) !m.effect() else !supports(.{ .kind = m.kind })) return error.NoPadProcessor;
    if (loose) for (s.patch.cables.items) |c| {
        if (c.from == id or c.to == id) return error.PadAlreadyWired;
    };
    return .{ .in = .{ .id = id }, .out = .{ .id = id } };
}

pub fn available(s: *const Session, kit: u32, id: u32) bool {
    const u = unit(s, kit, id, true) catch return false;
    return u.in.id == id;
}

fn destination(s: *const Session, kit: u32, c: Cable) bool {
    for (s.patch.cables.items) |public| {
        if (public.from == kit and public.output < Drum.outputs.len and c.to == public.to and c.input == public.input) return true;
    }
    return false;
}

const Path = struct {
    units: [max]Unit = undefined,
    n: usize = 0,
    end: End,
    fn next(p: *Path, s: *const Session, kit: u32) !bool {
        var outgoing: ?Cable = null;
        var count: usize = 0;
        var returned: usize = 0;
        for (s.patch.cables.items) |c| if (p.end.feeds(c)) {
            outgoing = c;
            count += 1;
            if (destination(s, kit, c)) returned += 1;
        };
        // Disconnecting the last public bus cable can leave a valid
        // chain with its final output waiting to be patched again.
        if (count == 0) return false;
        if (returned == count and count > 0 and p.n != 0) return false;
        if (count != 1 or returned != 0) return error.PadChainRepatched;
        if (p.n >= max) return error.PadChainFull;
        const edge = outgoing.?;
        const u = try unit(s, kit, edge.to, false);
        if (!u.in.takes(edge)) return error.PadChainRepatched;
        for (s.patch.cables.items) |c| if (u.in.takes(c) and !p.end.feeds(c)) return error.PadChainRepatched;
        for (p.units[0..p.n]) |old| if (old.in.id == u.in.id) return error.PadChainRepatched;
        p.units[p.n] = u;
        p.n += 1;
        p.end = u.out;
        return true;
    }
};

fn trace(s: *const Session, kit: u32, pad: u8) !Path {
    _ = try station(s, kit, pad);
    var path = Path{ .end = .{ .id = kit, .jack = Drum.tap(pad) } };
    while (try path.next(s, kit)) {}
    return path;
}

pub fn list(s: *const Session, kit: u32, pad: u8, out: *[max]u32) []const u32 {
    const path = trace(s, kit, pad) catch return out[0..0];
    for (out[0..path.n], path.units[0..path.n]) |*id, u| id.* = u.in.id;
    return out[0..path.n];
}

fn returns(s: *Session, kit: u32, selected: u3, source: End, saved: []const Cable) !void {
    const port = for (saved) |c| {
        if (c.from == kit and c.output == selected and !c.muted) break selected;
    } else 0;
    var linked = false;
    for (saved) |c| {
        if (c.from != kit or c.output != port) continue;
        var dest = c;
        dest.from = source.id;
        dest.output = source.jack;
        try s.patch.connectCable(dest);
        linked = true;
    }
    if (!linked) return error.UnpatchedKit;
}

fn publish(s: *Session) !void {
    try s.engine.publish(&s.patch);
    s.balance();
    s.attend();
}

pub fn attach(s: *Session, kit: u32, pad: u8, id: u32) !void {
    const path = try trace(s, kit, pad);
    if (s.patch.onPad(kit, pad) == null) return error.EmptyPad;
    if (path.n == max) return error.PadChainFull;
    const u = try unit(s, kit, id, true);
    const saved = try s.patch.alloc.dupe(Cable, s.patch.cables.items);
    defer s.patch.alloc.free(saved);
    errdefer Chain.restore(s, saved);
    if (path.n == 0) {
        const port: u3 = @intCast(s.patch.find(kit).?.get(Drum.bus(pad)));
        try returns(s, kit, port, u.out, saved);
    } else for (s.patch.cables.items) |*c| {
        if (!path.end.feeds(c.*)) continue;
        c.from = u.out.id;
        c.output = u.out.jack;
    }
    try s.patch.connectCable(.{ .from = path.end.id, .output = path.end.jack, .to = u.in.id, .input = u.in.jack });
    try publish(s);
}

pub fn load(s: *Session, kit: u32, pad: u8, item: Session.Item) !*Module {
    if (!supports(item)) return error.NoPadProcessor;
    const loc = place(s, kit) orelse return error.Gone;
    const m = try Chain.make(s, item, loc.row, loc.owner);
    errdefer s.drop(m.id);
    try attach(s, kit, pad, m.id);
    return m;
}

pub fn kept(s: *Session, kit: u32, pad: u8, text: []const u8, name: []const u8) !*Module {
    const loc = place(s, kit) orelse return error.Gone;
    const start = s.places.items.len;
    const m = try Project.takePremade(s.engine.alloc, s, text, name, loc.row, loc.owner);
    errdefer while (s.places.items.len > start) s.drop(s.places.items[s.places.items.len - 1].id);
    const u = try unit(s, kit, m.id, true);
    try attach(s, kit, pad, m.id);
    return s.patch.find(u.in.id).?;
}

/// Disconnect one insert. A custom processor or a user's entire box of
/// modules remains available on the rack, with its internals untouched.
pub fn remove(s: *Session, kit: u32, pad: u8, id: u32) !void {
    const path = try trace(s, kit, pad);
    const at = for (path.units[0..path.n], 0..) |u, i| {
        if (u.in.id == id) break i;
    } else return error.Gone;
    const saved = try s.patch.alloc.dupe(Cable, s.patch.cables.items);
    defer s.patch.alloc.free(saved);
    errdefer Chain.restore(s, saved);
    splice(s, kit, pad, &path, at);
    try publish(s);
}

// The rack X also needs to join the two sides of a non-switchable part.
// Only touch a recognized, individual insert. Custom boxes own their wiring.
pub fn detachPart(s: *Session, m: *const Module) void {
    if (m.parent != 0 or !supports(.{ .kind = m.kind })) return;
    const loc = place(s, m.id) orelse return;
    for (s.patch.cables.items) |c| {
        if (c.output < Drum.outputs.len) continue;
        const kit = s.patch.find(c.from) orelse continue;
        if (kit.kind != .drums) continue;
        const home = place(s, kit.id) orelse continue;
        if (home.owner != loc.owner or (loc.bundle.on() and loc.bundle.number != home.bundle.number)) continue;
        const pad: u8 = @intCast(c.output - Drum.outputs.len);
        const path = trace(s, kit.id, pad) catch continue;
        for (path.units[0..path.n], 0..) |u, i| {
            if (u.in.id != m.id or u.out.id != m.id) continue;
            splice(s, kit.id, pad, &path, i);
            return;
        }
    }
}

// Compact in place. The caller publishes after the entire edit.
fn splice(s: *Session, kit: u32, pad: u8, path: *const Path, at: usize) void {
    const u = path.units[at];
    const prev = if (at == 0) End{ .id = kit, .jack = Drum.tap(pad) } else path.units[at - 1].out;
    const muted = for (s.patch.cables.items) |c| {
        if (u.in.takes(c)) break c.muted;
    } else false;
    var n: usize = 0;
    for (s.patch.cables.items) |orig| {
        if (u.in.takes(orig)) continue;
        var c = orig;
        if (u.out.feeds(c)) {
            if (path.n == 1) continue;
            c.from = prev.id;
            c.output = prev.jack;
            c.muted = c.muted or muted;
        }
        s.patch.cables.items[n] = c;
        n += 1;
    }
    s.patch.cables.shrinkRetainingCapacity(n);
}

pub fn route(s: *Session, kit: u32, pad: u8, port: u3) !void {
    if (port >= Drum.outputs.len) return error.NoSuchPort;
    const m = try station(s, kit, pad);
    const path = try trace(s, kit, pad);
    if (path.n != 0) {
        const saved = try s.patch.alloc.dupe(Cable, s.patch.cables.items);
        defer s.patch.alloc.free(saved);
        errdefer Chain.restore(s, saved);
        for (saved) |c| if (path.end.feeds(c)) s.patch.disconnect(c);
        try returns(s, kit, port, path.end, saved);
        try publish(s);
    }
    Session.Hands.pick(s, .{ .id = m.id, .index = @intCast(Drum.bus(pad)) }, port);
}

/// Repatching a shared bus moves the associated insert returns in the
/// same publication. Leave any hand-rewired branches alone.
pub fn busEdit(s: *Session, wire: Cable, op: enum { add, change, cut }) !bool {
    if (wire.output >= Drum.outputs.len) return false;
    const kit = s.patch.find(wire.from) orelse return false;
    if (kit.kind != .drums) return false;
    var targets: [Drum.pads]?End = @splat(null);
    var affected = false;
    for (s.patch.cables.items) |c| {
        if (c.from != kit.id or c.output < Drum.outputs.len) continue;
        const pad: u8 = @intCast(c.output - Drum.outputs.len);
        const selected = kit.get(Drum.bus(pad));
        if (wire.output != selected) {
            if (wire.output != 0) continue;
            const fed = for (s.patch.cables.items) |side| {
                if (side.from == kit.id and side.output == selected and !side.muted) break true;
            } else false;
            if (fed) continue;
        }
        const path = trace(s, kit.id, pad) catch continue;
        if (path.n == 0) continue;
        for (path.units[0..path.n]) |u| if (u.in.takes(wire)) return error.PadAlreadyWired;
        targets[pad] = path.end;
        affected = true;
    }
    if (!affected) return false;
    const before = try s.patch.alloc.dupe(Cable, s.patch.cables.items);
    defer s.patch.alloc.free(before);
    errdefer Chain.restore(s, before);
    switch (op) {
        .add => try s.patch.connectCable(wire),
        .cut => s.patch.disconnect(wire),
        .change => for (s.patch.cables.items) |*c| {
            if (c.same(wire)) {
                c.* = wire;
                break;
            }
        } else return error.NoSuchPort,
    }
    const patched = try s.patch.alloc.dupe(Cable, s.patch.cables.items);
    defer s.patch.alloc.free(patched);
    for (targets, 0..) |target, pad| {
        const end = target orelse continue;
        for (before) |c| if (end.feeds(c)) s.patch.disconnect(c);
        returns(s, kit.id, @intCast(kit.get(Drum.bus(pad))), end, patched) catch |err| {
            if (err != error.UnpatchedKit) return err;
        };
    }
    try publish(s);
    return true;
}

/// Generic rack deletion normally bridges the incoming port to every
/// outgoing one. The final insert needs no bridge as the pad rejoins
/// the public bus automatically when its tap goes away.
pub fn finalReturn(s: *const Session, from: *const Module, output: u8, dest: Cable) bool {
    return from.kind == .drums and output >= Drum.outputs.len and destination(s, from.id, dest);
}

const expect = std.testing.expect;
const alloc = std.testing.allocator;
const sig = @import("../rack/signal.zig");

fn testKit(s: *Session) !*Module {
    for (s.patch.modules.items) |m| if (m.kind == .drums) return m;
    return error.NoKit;
}

test "pad chain routes six independent processors through the compiled graph, remembers a Protein and restores the bus" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const kit = try testKit(s);
    const id = kit.id;
    var buffer: [max]u32 = undefined;
    try s.setPad(id, 127, .monster_hat);
    const fx = try load(s, id, 127, .{ .kind = .protein_effect });
    var fault: @import("protein").Program.Fault = .{};
    try fx.state.protein.change(fx, "protein effect Half\nout = in * 0.5", true, &fault, null);
    for (0..5) |i| _ = try load(s, id, @intCast(i), .{ .kind = .utility });
    const last = try load(s, id, 127, .{ .kind = .utility });
    const fx_id = fx.id;
    const last_id = last.id;
    try std.testing.expectEqualSlices(u32, &.{ fx_id, last_id }, list(s, id, 127, &buffer));
    var frame: [sig.block]sig.Pair = undefined;
    var peak: f32 = 0;
    Drum.audition(kit, 127);
    for (0..24) |_| {
        s.engine.render(&frame);
        for (kit.out[Drum.tap(127)].audio.data[0], kit.out[0].audio.data[0], fx.out[0].audio.data[0]) |input, main, y| {
            peak = @max(peak, @abs(y[0]));
            try std.testing.expectEqual(sig.both(0), main);
            try std.testing.expectApproxEqAbs(input[0] * 0.5, y[0], 0.0001);
        }
    }
    try expect(peak > 0.0001);
    try expect(@popCount(kit.state.drums.taps) == 6);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const opened = try Project.read(alloc, 48000, text);
    defer opened.destroy();
    const other = try testKit(opened);
    const ids = list(opened, other.id, 127, &buffer);
    try expect(ids.len == 2 and opened.patch.find(ids[0]).?.kind == .protein_effect);
    try std.testing.expectEqualStrings(fx.state.protein.text.bytes, opened.patch.find(ids[0]).?.state.protein.text.bytes);
    try s.history.mark(s);
    try remove(s, id, 127, fx_id);
    try std.testing.expectEqualSlices(u32, &.{last_id}, list(s, id, 127, &buffer));
    try expect(available(s, id, fx_id));
    try remove(s, id, 127, last_id);
    s.engine.render(&frame);
    try expect(kit.state.drums.taps >> 127 == 0);
    try expect(list(s, id, 127, &buffer).len == 0);
    try expect(try s.history.undo(s));
    try std.testing.expectEqualSlices(u32, &.{ fx_id, last_id }, list(s, id, 127, &buffer));
}

test "pad chain follows main and A, accepts a kept stereo box, rejects a shared input without rewiring it" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const id = (try testKit(s)).id;
    const loose = try s.loose(0, .{ .kind = .utility }, 2);
    const second = try s.loose(0, .{ .kind = .color }, 2);
    try s.connect(.{ .from = loose.id, .output = 0, .to = second.id, .input = 0 });
    const how = try Bundle.gather(s, &.{ loose.id, second.id }, "Stereo pair");
    Bundle.of(s, loose.id).?.ins = 1;
    Bundle.of(s, second.id).?.outs = 1;
    const text = try Project.writePremade(alloc, s, how);
    defer alloc.free(text);
    const insert = try kept(s, id, 1, text, "Stereo pair");
    const dest = try s.loose(0, .{ .kind = .utility }, 2);
    try s.connect(.{ .from = id, .output = 1, .to = dest.id, .input = 0 });
    try route(s, id, 1, 1);
    var room: [max]u32 = undefined;
    try std.testing.expectEqualSlices(u32, &.{insert.id}, list(s, id, 1, &room));
    var sends: usize = 0;
    for (s.patch.cables.items) |c| if (c.to == dest.id) {
        sends += 1;
    };
    try expect(sends == 2);
    const bus = Cable{ .from = id, .output = 1, .to = dest.id, .input = 0 };
    try s.setCable(bus, true, bus.depth);
    for (s.patch.cables.items) |c| if (c.to == dest.id) try expect(c.from == id and c.muted);
    try s.disconnect(bus);
    for (s.patch.cables.items) |c| try expect(c.to != dest.id);
    try s.connect(bus);
    sends = 0;
    for (s.patch.cables.items) |c| if (c.to == dest.id) {
        sends += 1;
    };
    try expect(sends == 2);
    try route(s, id, 1, 2); // unpatched B falls back to Main
    for (s.patch.cables.items) |c| if (c.to == dest.id) try expect(c.from == id);
    const before = try alloc.dupe(Cable, s.patch.cables.items);
    defer alloc.free(before);
    try std.testing.expectError(error.PadAlreadyWired, attach(s, id, 0, dest.id));
    try std.testing.expectError(error.NoPadProcessor, load(s, id, 0, .{ .kind = .analog }));
    try std.testing.expectEqualSlices(Cable, before, s.patch.cables.items);
    try remove(s, id, 1, insert.id);
    try expect(available(s, id, insert.id));
    try attach(s, id, 3, insert.id);
    try std.testing.expectEqualSlices(u32, &.{insert.id}, list(s, id, 3, &room));
}

test "Review probe Audio out cannot enter a pad chain directly or inside a stereo group" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const id = (try testKit(s)).id;
    const output = try s.loose(0, .{ .kind = .outward }, 2);
    const browser = supports(.{ .kind = .outward });
    const direct = available(s, id, output.id);
    const gain = try s.loose(0, .{ .kind = .utility }, 2);
    try s.connect(.{ .from = gain.id, .output = 0, .to = output.id, .input = 0 });
    _ = try Bundle.gather(s, &.{ gain.id, output.id }, "Hardware through");
    Bundle.of(s, gain.id).?.ins = 1;
    Bundle.of(s, output.id).?.outs = 1;
    const boxed = available(s, id, gain.id);
    errdefer std.debug.print("Audio out advertised={}, standalone={}, grouped={}\n", .{ browser, direct, boxed });
    try expect(!browser and !direct and !boxed);
}

test "Review probe replacing the drum preset keeps the BUS display and insert return in agreement" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const id = (try testKit(s)).id;
    const clean = try Project.writePreset(alloc, s, id);
    defer alloc.free(clean);
    const a = try s.loose(0, .{ .kind = .utility }, 2);
    try s.connect(.{ .from = id, .output = 1, .to = a.id, .input = 0 });
    try route(s, id, 0, 1);
    const fx = try load(s, id, 0, .{ .kind = .utility });
    const new_id = try Project.takePreset(alloc, s, id, clean);
    const selected = s.patch.find(new_id).?.get(Drum.bus(0));
    var inserts: [max]u32 = undefined;
    try std.testing.expectEqualSlices(u32, &.{fx.id}, list(s, new_id, 0, &inserts));
    // Either keep the wired bus or rebuild the returns for the new choice.
    // Every return here must have an identical destination on the displayed bus.
    var count: usize = 0;
    for (s.patch.cables.items) |edge| {
        if (edge.from != fx.id or edge.output != 0 or edge.muted) continue;
        count += 1;
        const matches = for (s.patch.cables.items) |bus| {
            if (bus.from == new_id and bus.output == selected and !bus.muted and
                bus.to == edge.to and bus.input == edge.input) break true;
        } else false;
        errdefer std.debug.print("displayed BUS={d}, processor still feeds bus A={}\n", .{ selected, edge.to == a.id });
        try expect(matches);
    }
    try std.testing.expectEqual(@as(usize, 1), count);
}

test "Review probe removing a non-switchable filter from Rack leaves the earlier pad processor audible" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const kit = try testKit(s);
    const id = kit.id;
    try s.setPad(id, 127, .monster_hat);
    const receiver = try s.loose(0, .{ .kind = .utility }, 2);
    try s.connect(.{ .from = id, .output = 1, .to = receiver.id, .input = 0 });
    try route(s, id, 127, 1);
    const first = try load(s, id, 127, .{ .kind = .utility });
    const filter = try load(s, id, 127, .{ .kind = .resin });
    // This is the main rack's X command, not the chain editor's DETACH.
    try s.removeModule(filter.id);
    var inserts: [max]u32 = undefined;
    try std.testing.expectEqualSlices(u32, &.{first.id}, list(s, id, 127, &inserts));
    Drum.audition(kit, 127);
    var frame: [sig.block]sig.Pair = undefined;
    var source_peak: f32 = 0;
    var bus_peak: f32 = 0;
    for (0..24) |_| {
        s.engine.render(&frame);
        for (first.out[0].audio.data[0], receiver.out[0].audio.data[0]) |src, dest| {
            source_peak = @max(source_peak, @reduce(.Max, @abs(src)));
            bus_peak = @max(bus_peak, @reduce(.Max, @abs(dest)));
        }
    }
    errdefer std.debug.print("insert peak={d}, receiver peak={d}\n", .{ source_peak, bus_peak });
    try expect(source_peak > 0.0001);
    try expect(bus_peak > 0.0001);
}

test "Review probe a muted drum channel cannot send a second signal via a pad processor" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const kit = try testKit(s);
    const id = kit.id;
    try s.setPad(id, 127, .monster_hat);
    const sides = try alloc.create(sig.Sides);
    defer alloc.destroy(sides);
    sides.* = .{ .count = 1 };
    s.engine.sides = sides;
    defer s.engine.sides = null;
    const fx = load(s, id, 127, .{ .kind = .outward }) catch |err| switch (err) {
        error.NoPadProcessor => return,
        else => return err,
    };
    try expect(fx.get(0) == 0);
    s.strip().channel.set(0, 0);
    var frame: [sig.block]sig.Pair = undefined;
    for (0..48) |_| s.engine.render(&frame);
    Drum.audition(kit, 127);
    var main_peak: f32 = 0;
    var side_peak: f32 = 0;
    for (0..24) |_| {
        s.engine.render(&frame);
        for (frame, sides.of(0).?) |a, b| {
            main_peak = @max(main_peak, @reduce(.Max, @abs(a)));
            side_peak = @max(side_peak, @reduce(.Max, @abs(b)));
        }
    }
    std.debug.print("fader down main peak={d}, interface pair 1/2 side peak={d}\n", .{ main_peak, side_peak });
    try expect(main_peak < 0.00001);
    try expect(side_peak < 0.00001);
}

test "Review probe removing a sole non-switchable insert restores the public bus" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const kit = try testKit(s);
    const id = kit.id;
    try s.setPad(id, 127, .monster_hat);
    const receiver = try s.loose(0, .{ .kind = .utility }, 2);
    try s.connect(.{ .from = id, .output = 1, .to = receiver.id, .input = 0 });
    try route(s, id, 127, 1);
    const last = try load(s, id, 127, .{ .kind = .resin });
    var frame: [sig.block]sig.Pair = undefined;
    s.engine.render(&frame);
    try expect(kit.state.drums.taps >> 127 != 0);
    try s.removeModule(last.id);
    for (s.patch.cables.items) |c| try expect(c.from != id or c.output != Drum.tap(127));
    Drum.audition(kit, 127);
    var peak: f32 = 0;
    for (0..24) |_| {
        s.engine.render(&frame);
        for (receiver.out[0].audio.data[0]) |y| peak = @max(peak, @reduce(.Max, @abs(y)));
    }
    try expect(kit.state.drums.taps >> 127 == 0 and peak > 0.0001);
}
