//! Same order in the package builder, slot guide and DAW widget.
//! USER 1 belongs to Waves. Leave USER 16 available.
pub const Spec = @import("bank/dsp.zig").Spec;
pub const voices = .{
    @import("bank/glass.zig"),
    @import("bank/starlings.zig"),
    @import("bank/firefly.zig"),
    @import("bank/spider.zig"),
    @import("bank/basalt.zig"),
    @import("bank/swift.zig"),
    @import("bank/barrow.zig"),
    @import("bank/boulder.zig"),
    @import("bank/clay.zig"),
    @import("bank/aspen.zig"),
    @import("bank/lark.zig"),
    @import("bank/katydid.zig"),
    @import("bank/chip.zig"),
};
pub const all = blk: {
    var list: [1 + voices.len]Spec = undefined;
    list[0] = .{ .name = "Tide Pool", .shape = "Saw / pulse", .shift = "Pulse width", .params = .{ "Detune", "Solo", "Sub", "Ring", "Dark", "Swell" }, .defaults = .{ 23, 0, 0, 0, 0, 0 }, .what = "Twin detuned saws morph into pulse waves.", .source = "src/protein/library.zig" };
    for (voices, 1..) |m, i| list[i] = m.spec;
    break :blk list;
};
pub fn bySlot(slot: u4) ?*const Spec {
    if (slot == 0 or slot > all.len) return null;
    return &all[slot - 1];
}
pub fn main() !void {
    const std = @import("std");
    const json = try std.json.Stringify.valueAlloc(std.heap.page_allocator, all, .{});
    defer std.heap.page_allocator.free(json);
    std.debug.print("{s}\n", .{json});
}
