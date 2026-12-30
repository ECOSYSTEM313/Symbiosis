//! What a picture of the window consists of, for whoever paints it later. `Screen` writes
//! into one of these instead of painting by itself when the graphics processor does that.
const std = @import("std");
const Shapes = @This();

pub const Kind = enum(u32) { fill, tint, mask, disc, glow, stroke, knob, heat };
/// As the shader knows it, in device pixels. Everything lies inside of its area.
pub const Shape = extern struct {
    /// Left, top, right and bottom, without the last ones.
    area: [4]u16,
    kind: Kind,
    color: u32,
    /// The other color of a knob, from 0 to 256 how much a tint covers, or how wide a row
    /// of heat is.
    other: u32 = 0,
    /// Where its mask begins, and how wide that is. A row of heat has one of numbers.
    mask: u32 = 0,
    from: [2]i32 = @splat(0),
    wide: u32 = 0,
    alpha: f32 = 1,
    v: [5]f32 = @splat(0),
    /// Where the angles of a knob begin.
    angles: u32 = 0,
};
comptime {
    std.debug.assert(@sizeOf(Shape) == 64);
}
/// Masks take up so much at most. After that, all of them are gathered anew.
const plenty = 4 << 20;

alloc: std.mem.Allocator,
list: std.ArrayList(Shape) = .empty,
/// The masks of letters and signs that were used so far, one after the other.
masks: std.ArrayList(u8) = .empty,
places: std.AutoHashMapUnmanaged(u64, u32) = .empty,
/// Another one whenever the masks are not only longer, but other ones.
edition: u32 = 0,
/// There was no memory for a part of it.
torn: bool = false,

pub fn deinit(s: *Shapes) void {
    s.list.deinit(s.alloc);
    s.masks.deinit(s.alloc);
    s.places.deinit(s.alloc);
}
/// A new picture begins.
pub fn begin(s: *Shapes) void {
    s.list.clearRetainingCapacity();
    s.torn = false;
    if (s.masks.items.len < plenty) return;
    s.masks.clearRetainingCapacity();
    s.places.clearRetainingCapacity();
    s.edition +%= 1;
}
pub fn add(s: *Shapes, x: Shape) void {
    s.list.append(s.alloc, x) catch {
        s.torn = true;
    };
}
/// The place of a mask. Those with the same key are the same.
pub fn maskOf(s: *Shapes, key: u64, bits: []const u8) u32 {
    if (s.places.get(key)) |at| return at;
    const at: u32 = @intCast(s.masks.items.len);
    s.masks.appendSlice(s.alloc, bits) catch {
        s.torn = true;
        return 0;
    };
    s.places.put(s.alloc, key, at) catch {};
    return at;
}
