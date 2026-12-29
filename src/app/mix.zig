//! Mix memories live with the song. Preview is a temporary layer over both
//! automation and the controls, so cancel never needs to reconstruct a lane.
const std = @import("std");
const Session = @import("session.zig");
const Module = @import("../rack/module.zig");
const Curves = @import("../rack/curves.zig");
const Hands = Session.Hands;
const Mix = @This();

pub const Value = struct {
    id: u32,
    index: u16,
    value: i32,
    fn key(v: Value) u64 {
        return @as(u64, v.id) << 16 | v.index;
    }
    fn before(_: void, a: Value, b: Value) bool {
        return a.key() < b.key();
    }
};
pub const Snapshot = [3][]const Value;
scenes: [3]std.ArrayList(Value) = @splat(.empty),
preview: bool = false,

pub fn deinit(bank: *Mix, a: std.mem.Allocator) void {
    for (&bank.scenes) |*scene| scene.deinit(a);
}
pub fn save(bank: *const Mix, a: std.mem.Allocator) !Snapshot {
    var out: Snapshot = undefined;
    for (&out, bank.scenes) |*to, from| to.* = try a.dupe(Value, from.items);
    return out;
}
pub fn same(bank: *const Mix, saved: Snapshot) bool {
    for (bank.scenes, saved) |scene, list| {
        if (scene.items.len != list.len) return false;
        for (scene.items, list) |a, b| if (!std.meta.eql(a, b)) return false;
    }
    return true;
}
pub fn renew(bank: *Mix, old: *Module, new: *Module) void {
    for (&bank.scenes) |*scene| {
        for (scene.items) |*v| {
            if (v.id == old.id) v.id = new.id;
        }
        std.mem.sort(Value, scene.items, {}, Value.before);
    }
    if (bank.preview) for (old.rides, new.rides) |*from, *to| {
        to.preview.store(from.preview.swap(Module.Ride.none, .acq_rel), .release);
    };
}
pub fn forget(bank: *Mix, id: u32) void {
    for (&bank.scenes) |*scene| {
        var n: usize = 0;
        for (scene.items) |v| if (v.id != id) {
            scene.items[n] = v;
            n += 1;
        };
        scene.shrinkRetainingCapacity(n);
    }
}
pub fn eligible(m: *const Module, i: usize) bool {
    // Solo stays local and CUT is derived. Plug-in slots
    // may be reassigned, so only stable native controls go into scenes.
    return m.moves(i) and (m.kind == .channel or m.kind == .out or (m.effect() and m.kind != .plugin and m.kind != .protein_effect));
}
pub fn order(values: []Value) !void {
    std.mem.sort(Value, values, {}, Value.before);
    for (values, 0..) |v, i| if (i > 0 and values[i - 1].key() == v.key()) return error.NotAProject;
}
pub fn capture(s: *Session, slot: usize) !void {
    const a = s.engine.alloc;
    var list: std.ArrayList(Value) = .empty;
    errdefer list.deinit(a);
    for (s.patch.modules.items) |m| for (0..m.params.len) |i| if (eligible(m, i)) {
        try list.append(a, .{ .id = m.id, .index = @intCast(i), .value = m.baseNearest(i) });
    };
    try order(list.items);
    s.mix.scenes[slot].deinit(a);
    s.mix.scenes[slot] = list;
}
pub fn begin(s: *Session) void {
    Hands.end(s);
    s.mix.preview = true;
}
pub fn finish(s: *Session, keep: bool) void {
    if (!s.mix.preview) return;
    for (s.patch.modules.items) |m| for (m.rides, 0..) |*ride, i| {
        const v = ride.preview.load(.monotonic);
        if (v == Module.Ride.none) continue;
        if (keep and m.moves(i)) {
            m.set(i, v);
            ride.hand.store(if (m.wanted(i)) .was else .away, .release);
        }
        ride.preview.store(Module.Ride.none, .release);
    };
    s.mix.preview = false;
    s.balance();
}
fn interpolate(m: *const Module, i: usize, a: i32, b: i32, t: f32) i32 {
    if (t <= 0 or a == b) return a;
    if (t >= 1) return b;
    const p = m.about.params[i];
    if (p.labels != null) return if (t < 0.5) a else b;
    const x: f32 = @floatFromInt(a);
    const y: f32 = @floatFromInt(b);
    // Fader values are linear gains. Morph in dB, preserving silence at
    // the endpoints. Logarithmic controls follow ratios, not differences.
    const v = if (m.fades(i) or p.log) @exp2((1 - t) * @log2(@max(0.01, x)) + t * @log2(@max(0.01, y))) else x + (y - x) * t;
    return std.math.clamp(@as(i32, @intFromFloat(@round(v))), p.min, p.max);
}
fn find(list: []const Value, id: u32, i: usize) ?i32 {
    const k = Value{ .id = id, .index = @intCast(i), .value = 0 };
    var lo: usize = 0;
    var hi = list.len;
    while (lo < hi) {
        const mid = lo + (hi - lo) / 2;
        const v = list[mid];
        if (v.key() == k.key()) return v.value;
        if (v.key() < k.key()) lo = mid + 1 else hi = mid;
    }
    return null;
}
/// Only interpolate addresses present in both memories. Unrelated channels
/// added since capture keep their own settings.
pub fn audition(s: *Session, from: usize, to: usize, t: f32) !void {
    const a = s.mix.scenes[from].items;
    const b = s.mix.scenes[to].items;
    if (a.len == 0 or b.len == 0) return error.EmptyScene;
    if (!s.mix.preview) begin(s);
    // One store per control. An audio block arriving mid-drag should never
    // hear a control revert to its underlying automation between positions.
    for (s.patch.modules.items) |m| for (m.rides, 0..) |*ride, i| {
        var value: i32 = Module.Ride.none;
        if (eligible(m, i)) {
            if (find(a, m.id, i)) |left| {
                if (find(b, m.id, i)) |right| value = interpolate(m, i, left, right, t);
            }
        }
        ride.preview.store(value, .release);
    };
    s.balance();
}
/// Write the open channel's preview and its devices over [first,end).
/// Build the edit on a copy. If one lane will not fit, none are committed.
pub fn punch(s: *Session, first: u32, end: u32) !void {
    const clip = s.opened() orelse return error.NoClip;
    if (!s.mix.preview or clip.recording() or first >= end or end > clip.length()) return error.NoClip;
    var draft = clip.curves().*;
    var changed: [Curves.room]Curves.Knob = undefined;
    var count: usize = 0;
    for (s.patch.modules.items) |m| {
        if (s.homeOf(m) != s.open.strip) continue;
        for (m.rides, 0..) |*ride, i| {
            const v = ride.preview.load(.monotonic);
            if (v == Module.Ride.none or !m.moves(i)) continue;
            const k = Curves.Knob{ .id = m.id, .index = @intCast(i) };
            if (v == m.get(i) and draft.lookup(k) == null) continue;
            const lane = draft.place(k, m.about.params[i].labels != null) orelse return error.Full;
            const rest = Curves.valueOf(m.shareAt(i, @floatFromInt(m.get(i))));
            const value = Curves.valueOf(m.shareAt(i, @floatFromInt(v)));
            if (!draft.draw(lane, rest, clip.length(), first, value, end - 1, value)) return error.Full;
            changed[count] = k;
            count += 1;
        }
    }
    if (count == 0) return error.NoChanges;
    clip.curves().* = draft;
    for (changed[0..count]) |k| s.patch.find(k.id).?.yield(k.index);
    s.commit();
    finish(s, false);
}
