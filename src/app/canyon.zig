//! Main-thread pad edits for Drum Station. Each gesture publishes once.
//! The caller marks history in the same way as for a single pad edit.
const std = @import("std");
const Wolf = @import("drums").Wolf16;
const Patch = @import("../rack/patch.zig");
const Module = @import("../rack/module.zig");
const Drum = @import("../rack/drum.zig");
const Session = @import("session.zig");

pub const Mode = enum { equal, attacks };

fn kit(s: *Session, rack: u32) !*Module {
    const m = s.patch.find(rack) orelse return error.Gone;
    if (m.kind != .drums) return error.Gone;
    return m;
}

/// Prepare a new list of modules. Existing sounds remain with the playing
/// plan and history, including the complete original sample. Any failure,
/// even a failed plan compilation, leaves the edited patch intact.
fn draft(p: *const Patch) !Patch {
    var next = Patch{ .alloc = p.alloc, .rate = p.rate, .offline = p.offline, .last_id = p.last_id };
    errdefer next.deinit();
    try next.modules.appendSlice(p.alloc, p.modules.items);
    for (next.modules.items) |m| m.refs += 1;
    try next.cables.appendSlice(p.alloc, p.cables.items);
    try next.reins.appendSlice(p.alloc, p.reins.items);
    return next;
}

fn place(p: *Patch, src: *const Module, dst: u8) !*Module {
    const m = blk: {
        if (p.onPad(src.parent, dst)) |old| {
            // Preserve automation, MIDI and macros when the knobs match.
            if (old.kind == src.kind) {
                const m = try Module.create(p.alloc, src.kind, old.id, p.rate);
                m.offline = p.offline;
                p.modules.items[p.indexOf(old.id).?] = m;
                old.release();
                break :blk m;
            }
            p.remove(old.id);
        }
        break :blk try p.add(src.kind);
    };
    m.parent = src.parent;
    m.pad = dst;
    for (0..src.params.len) |i| m.set(i, src.get(i));
    m.off.store(src.off.load(.monotonic), .monotonic);
    return m;
}

fn tapped(s: *const Session, id: u32, pad: usize) bool {
    for (s.patch.cables.items) |c| if (c.from == id and c.output == Drum.tap(pad)) return true;
    return false;
}

/// Copying a voice into a wired pad keeps its existing rack chain and
/// destination. Swapping two pads moves both paths with their voices.
fn mix(s: *const Session, rack: *Module, a: usize, b: usize, exchange: bool) void {
    const dest_bus = rack.get(Drum.bus(b));
    if (exchange or !tapped(s, rack.id, b)) rack.set(Drum.bus(b), rack.get(Drum.bus(a)));
    if (exchange) rack.set(Drum.bus(a), dest_bus);
    for (0..Drum.slots * 2) |i| {
        const src = Drum.insert(a, 0) + i;
        const dst = Drum.insert(b, 0) + i;
        const old = rack.get(dst);
        rack.set(dst, rack.get(src));
        if (exchange) rack.set(src, old);
    }
    for (Drum.controls) |base| {
        const src = Drum.control(base, a);
        const dst = Drum.control(base, b);
        const old = rack.get(dst);
        rack.set(dst, rack.get(src));
        if (exchange) rack.set(src, old);
    }
}

fn publish(s: *Session, next: Patch) !void {
    try s.engine.publish(&next);
    s.patch.deinit();
    s.patch = next;
    s.surface.prune(s);
}

fn pair(s: *Session, id: u32, src: u8, dst: u8) !struct { *Module, *Module } {
    const rack = try kit(s, id);
    if (src >= Drum.pads or dst >= Drum.pads) return error.NotEnoughPads;
    if (src == dst) return error.SamePad;
    return .{ rack, s.patch.onPad(id, src) orelse return error.EmptyPad };
}

/// A separate copy, including a Wolf sound even when SOUND is currently
/// set to one of the built-ins.
pub fn copy(s: *Session, id: u32, src: u8, dst: u8, replace: bool) !void {
    const rack, const from = try pair(s, id, src, dst);
    if (!replace and s.patch.onPad(id, dst) != null) return error.OccupiedPads;
    var next = try draft(&s.patch);
    errdefer next.deinit();
    const to = try place(&next, from, dst);
    if (Session.sampler(from)) |w| if (w.latest) |own| {
        const x = try own.copy(next.alloc);
        errdefer x.destroy();
        if (w.pack.raw) |p| {
            const pack = try Wolf.Pack.create(next.alloc, p.zones);
            Session.sampler(to).?.pack.store(pack, .release);
        }
        Session.sampler(to).?.load(x);
    };
    try publish(s, next);
    mix(s, rack, src, dst, false);
}

/// With an empty destination this is a move. Module identities and links
/// travel with the sound. A playing plan has its own pad map.
pub fn swap(s: *Session, id: u32, src: u8, dst: u8) !void {
    const rack, const from = try pair(s, id, src, dst);
    const to = s.patch.onPad(id, dst);
    from.pad = dst;
    if (to) |m| m.pad = src;
    errdefer {
        from.pad = src;
        if (to) |m| m.pad = dst;
    }
    var next = try draft(&s.patch);
    errdefer next.deinit();
    for (next.cables.items) |*c| {
        if (c.from != id) continue;
        if (c.output == Drum.tap(src)) c.output = Drum.tap(dst) else if (c.output == Drum.tap(dst)) c.output = Drum.tap(src);
    }
    try publish(s, next);
    mix(s, rack, src, dst, true);
}

/// Translate selected pads as one permutation. Visit the leading edge first
/// so overlapping moves carry displaced sounds into the vacated slots.
pub fn moveGroup(s: *Session, id: u32, mask: u128, anchor: u8, target: u8) !u128 {
    const rack = try kit(s, id);
    if (mask == 0 or anchor >= Drum.pads or target >= Drum.pads or mask & (@as(u128, 1) << @intCast(anchor)) == 0) return error.EmptyPad;
    if (anchor == target) return mask;
    const forward = target > anchor;
    var dest: [Drum.pads]u8 = undefined;
    for (&dest, 0..) |*slot, i| slot.* = @intCast(i);
    var swaps: [Drum.pads][2]u8 = undefined;
    var count: usize = 0;
    var moved: u128 = 0;
    var left = mask;
    while (left != 0) {
        const a: u7 = if (forward) @intCast(127 - @clz(left)) else @intCast(@ctz(left));
        left ^= @as(u128, 1) << a;
        const place_at = @as(i32, a) + target - anchor;
        if (place_at < 0 or place_at >= Drum.pads) return error.NotEnoughPads;
        if (s.patch.onPad(id, a) == null) return error.EmptyPad;
        const b: u7 = @intCast(place_at);
        moved |= @as(u128, 1) << b;
        swaps[count] = .{ a, b };
        count += 1;
    }
    // Map original positions to final positions in one pass.
    for (0..count) |i| {
        const a, const b = swaps[count - 1 - i];
        std.mem.swap(u8, &dest[a], &dest[b]);
    }
    var next = try draft(&s.patch);
    errdefer next.deinit();
    var original: [Drum.pads]?*Module = @splat(null);
    for (next.modules.items) |m| if (m.parent == id) {
        original[m.pad] = m;
        m.pad = dest[m.pad];
    };
    errdefer for (original, 0..) |entry, i| {
        if (entry) |m| m.pad = @intCast(i);
    };
    for (next.cables.items) |*c| if (c.from == id and c.output >= Drum.tap(0) and c.output <= Drum.tap(Drum.pads - 1)) {
        c.output = Drum.tap(dest[c.output - Drum.tap(0)]);
    };
    try publish(s, next);
    for (swaps[0..count]) |pairing| {
        const a, const b = pairing;
        mix(s, rack, a, b, true);
        std.mem.swap([Drum.slots]u8, &rack.state.drums.fx_memory[a], &rack.state.drums.fx_memory[b]);
    }
    return moved;
}

fn knob(comptime name: []const u8) usize {
    return comptime for (Wolf.controls, 0..) |c, i| {
        if (std.mem.eql(u8, c.field, name)) break i;
    } else @compileError("Unknown Wolf parameter");
}

fn power(x: i16) u64 {
    const v: u64 = @abs(x);
    return v * v;
}

/// Compare the next millisecond to the eight before it. The windows slide
/// once through a disjoint neighborhood of each grid line. A quiet or steady
/// signal stays on the grid. Allow for Wolf's six millisecond edge fade.
fn attack(x: []const i16, grid: usize, radius: usize, rate: usize) usize {
    const w = @min(radius / 8, rate / 1000);
    if (w == 0) return grid;
    const lo = grid - radius;
    const hi = grid + radius;
    var past: u64 = 0;
    var ahead: u64 = 0;
    for (x[lo - 8 * w .. lo]) |v| past += power(v);
    for (x[lo .. lo + w]) |v| ahead += power(v);
    var best: u64 = 128 * 128 * w;
    var cut = grid;
    for (lo..hi) |i| {
        const rise = ahead -| past * 3 / 8;
        if (rise > best) {
            best = rise;
            cut = @max(lo, i - 6 * w);
        }
        past = past - power(x[i - 8 * w]) + power(x[i]);
        ahead = ahead - power(x[i]) + power(x[i + w]);
    }
    return cut;
}

pub const slice_counts = [_]u8{ 2, 4, 8, 16, 32, 48, 64, 128 };

/// Absolute source frames for the waveform and the actual cut. Element zero
/// starts the trim and element count is its exclusive end. Always ascending.
pub fn boundaries(src: *const Module, count: usize, mode: Mode) ![Drum.pads + 1]usize {
    for (slice_counts) |size| {
        if (size == count) break;
    } else return error.NotEnoughPads;
    const w = Session.sampler(src) orelse return error.NoPadSample;
    const own = w.latest orelse return error.NoPadSample;
    if (src.get(knob("source")) != @backingInt(Wolf.Source.own)) return error.NoPadSample;

    // Match the inclusive playback bounds, including crossed START and END.
    const a: f32 = @floatFromInt(src.get(knob("start")));
    const b: f32 = @floatFromInt(src.get(knob("end")));
    const last: f32 = @floatFromInt(own.sample.clean.len - 1);
    const first: usize = @intFromFloat(@floor(@min(a, b) / 100 * last));
    const end = 1 + @as(usize, @intFromFloat(@ceil(@max(a, b) / 100 * last)));
    const x = own.sample.louder()[first..end];
    if (x.len < count * 8) return error.TrimTooShort;
    var cuts: [Drum.pads + 1]usize = @splat(0);
    cuts[0] = first;
    cuts[count] = end;
    const radius = (x.len / count - 8) / 2;
    for (1..count) |i| {
        const grid = x.len * i / count;
        cuts[i] = first + switch (mode) {
            .equal => grid,
            .attacks => attack(x, grid, radius, @intFromFloat(own.sample.rate)),
        };
    }

    return cuts;
}

/// The first piece takes the source pad. Additional pieces need free pads
/// unless the player explicitly agreed to replace them. The pieces together
/// store only the active region, independent of the number of slices.
pub fn slice(s: *Session, id: u32, source: u8, count: usize, mode: Mode, replace: bool) !void {
    const rack = try kit(s, id);
    if (count > Drum.pads or source + count > Drum.pads) return error.NotEnoughPads;
    const src = s.patch.onPad(id, source) orelse return error.NoPadSample;
    const cuts = try boundaries(src, count, mode);
    const own = Session.sampler(src).?.latest.?;
    if (!replace) for (1..count) |i| {
        if (s.patch.onPad(id, @intCast(source + i)) != null) return error.OccupiedPads;
    };

    var next = try draft(&s.patch);
    errdefer next.deinit();
    for (0..count) |i| {
        const j = if (src.get(knob("reverse")) != 0) count - i - 1 else i;
        const to = try place(&next, src, @intCast(source + i));
        var buf: [64]u8 = undefined;
        const title = try std.fmt.bufPrint(&buf, "{d:0>2} {s}", .{ i + 1, own.name() });
        Session.setSample(to, try own.region(next.alloc, title, cuts[j], cuts[j + 1]));
        to.set(knob("start"), 0);
        to.set(knob("end"), 100);
    }
    try publish(s, next);
    for (1..count) |i| mix(s, rack, source, source + i, false);
}

/// Samples for the pads of a rack, from the first one on, instead of all that it had. It
/// takes them over, even if it fails. They are heard as they are and as loud, if their
/// notes are, `tune` tenths of a half tone
/// higher, and each one ends the one before.
pub fn fill(s: *Session, id: u32, all: []const *Wolf.Own, tune: i32) !void {
    var taken: usize = 0;
    errdefer for (all[taken..]) |own| own.destroy();
    const rack = try kit(s, id);
    if (all.len > Drum.pads) return error.NotEnoughPads;
    var next = try draft(&s.patch);
    errdefer next.deinit();
    for (0..Drum.pads) |i| if (next.onPad(id, @intCast(i))) |m| next.remove(m.id);
    for (all, 0..) |own, i| {
        const m = try next.add(.wolf16);
        m.parent = id;
        m.pad = @intCast(i);
        Session.setSample(m, own);
        taken += 1;
        m.set(knob("model"), 1);
        m.set(knob("resonance"), 0);
        m.set(knob("output"), 100);
        m.set(knob("tune"), tune);
    }
    try publish(s, next);
    for (0..Drum.pads) |i| if (!tapped(s, rack.id, i)) {
        rack.set(Drum.bus(i), 0);
    };
    for (0..Drum.pads) |i| for (Drum.controls) |base| {
        const k = Drum.control(base, i);
        rack.set(k, if (i >= all.len) rack.about.params[k].initial else if (base == Drum.choke) 1 else if (base == Drum.level) 125 else rack.about.params[k].initial);
    };
}

test {
    _ = @import("canyon_tests.zig");
}
