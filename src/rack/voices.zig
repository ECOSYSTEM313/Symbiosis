//! Turns notes into pitch, gate and velocity cables, one voice per note.
const std = @import("std");
const sig = @import("signal.zig");
const Voices = @This();
const Voice = struct {
    note: ?Id = null,
    target: f32 = 0,
    pitch: f32 = 0,
    velocity: f32 = 0,
    /// The gate stays low for one frame, so that an envelope sees a new note.
    low: bool = false,
    /// When it last began or ended.
    since: u64 = 0,
};
const Id = struct { lane: u4, pitch: u7 };
const Key = struct { id: Id, velocity: f32 };

list: [sig.voices]Voice = @splat(.{}),
/// Keys that are down, oldest first, also those whose voice was taken.
down: [64]Key = undefined,
count: usize = 0,
now: u64 = 0,

pub fn clear(v: *Voices) void {
    v.count = 0;
    for (&v.list) |*x| x.note = null;
}
fn start(v: *Voices, x: *Voice, k: Key, fresh: bool) void {
    v.now += 1;
    x.low = x.note != null and fresh;
    x.note = k.id;
    x.target = (@as(f32, @floatFromInt(k.id.pitch)) - 60) / 12;
    x.velocity = k.velocity;
    x.since = v.now;
}
/// With `legato`, a key only slides from another one that is still down, and
/// then a single voice goes on without a new start.
fn on(v: *Voices, used: usize, legato: bool, k: Key) void {
    v.forget(k.id);
    const slides = v.count > 0;
    if (v.count < v.down.len) {
        v.down[v.count] = k;
        v.count += 1;
    }
    // The same note again, else the voice that has been free longest, else the oldest.
    var best = &v.list[0];
    for (v.list[0..used]) |*x| {
        if (x.note) |n| if (std.meta.eql(n, k.id)) return v.start(x, k, true);
        if ((x.note == null) != (best.note == null)) {
            if (x.note == null) best = x;
        } else if (x.since < best.since) best = x;
    }
    v.start(best, k, !(legato and slides and used == 1));
    if (legato and !slides) best.pitch = best.target;
}
fn off(v: *Voices, used: usize, id: Id) void {
    v.forget(id);
    for (v.list[0..used]) |*x| {
        if (x.note == null or !std.meta.eql(x.note.?, id)) continue;
        // A key that is still down and lost its voice gets this one.
        var i = v.count;
        find: while (i > 0) {
            i -= 1;
            for (v.list[0..used]) |*y| if (y.note) |n| if (std.meta.eql(n, v.down[i].id)) continue :find;
            return v.start(x, v.down[i], false);
        }
        v.now += 1;
        x.since = v.now;
        x.note = null;
    }
}
fn forget(v: *Voices, id: Id) void {
    for (v.down[0..v.count], 0..) |k, i| if (std.meta.eql(k.id, id)) {
        v.count -= 1;
        std.mem.copyForwards(Key, v.down[i..v.count], v.down[i + 1 .. v.count + 1]);
        return;
    };
}
/// `glide` is the share of the way to the new pitch that one frame covers.
pub fn process(v: *Voices, used: usize, glide: f32, legato: bool, inputs: []const *const sig.Notes, out: []sig.Signal, frames: usize) void {
    for (v.list[used..]) |*x| x.note = null;
    for (out[0..3]) |*o| o.cv.voices = used;
    for (0..frames) |i| {
        // Releases come before attacks when several cables deliver on one frame.
        for ([_]bool{ false, true }) |attack| for (inputs) |notes| for (notes.slice()) |n| {
            if (n.frame != i or n.on != attack or n.drum) continue;
            const id = Id{ .lane = n.lane, .pitch = n.pitch };
            if (attack) v.on(used, legato, .{ .id = id, .velocity = @as(f32, @floatFromInt(n.velocity)) / 127 }) else v.off(used, id);
        };
        for (v.list[0..used], 0..) |*x, k| {
            x.pitch += (x.target - x.pitch) * glide;
            out[0].cv.data[k][i] = x.pitch;
            out[1].cv.data[k][i] = if (x.note != null and !x.low) 1 else 0;
            out[2].cv.data[k][i] = x.velocity;
            x.low = false;
        }
    }
}
