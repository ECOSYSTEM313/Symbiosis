//! Tests that load every device through each format, with the code that loads plug-ins of
//! others.
const std = @import("std");
const sig = @import("../rack/signal.zig");
const common = @import("../rack/plugin/common.zig");
const Vst3 = @import("../rack/plugin/vst3.zig");
const Clap = @import("../rack/plugin/clap.zig");
const Unit = @import("../rack/plugin/unit.zig");
const Shelf = @import("shelf.zig");
const Core = @import("core.zig");
const vst3 = @import("vst3.zig");
const abi = @import("../rack/plugin/vst3_abi.zig");
const clap = @import("clap.zig");
const unit = @import("unit.zig");
const Label = @import("../rack/label.zig");
const expect = std.testing.expect;

const Ref = *anyopaque;
extern fn CFStringCreateWithCString(alloc: ?Ref, s: [*:0]const u8, encoding: u32) ?Ref;
extern fn CFRelease(r: Ref) void;
const Description = extern struct { type: u32, subtype: u32, maker: u32, flags: u32 = 0, mask: u32 = 0 };
extern fn AudioComponentRegister(d: *const Description, name: Ref, version: u32, make: *const anyopaque) ?Ref;

fn register(d: *const Shelf.Device) !Unit.Id {
    const id = Unit.Id{ .type = unit.sortOf(d), .subtype = std.mem.readInt(u32, &d.code(), .big), .maker = unit.maker };
    const name = CFStringCreateWithCString(null, d.name, 0x08000100).?;
    defer CFRelease(name);
    // Nothing comes back if it is there already.
    _ = AudioComponentRegister(&.{ .type = id.type, .subtype = id.subtype, .maker = id.maker }, name, unit.version, @ptrCast(&unit.factory));
    return id;
}
/// Fills the input with noise and plays so many blocks.
fn plays(x: anytype, desk: *common.Desk, r: std.Random, blocks: usize) !f32 {
    var peak: f32 = 0;
    for (0..blocks) |i| {
        for (&desk.input) |*c| for (c) |*v| {
            v.* = (r.float(f32) - 0.5) * 0.5;
        };
        desk.playing.store(true, .monotonic);
        desk.beat.store(@as(f64, @floatFromInt(i * sig.block)) / 48000 * 2, .monotonic);
        if (!x.run(sig.block)) return error.Stopped;
        for (desk.output) |c| for (c) |v| {
            try expect(std.math.isFinite(v));
            peak = @max(peak, @abs(v));
        };
    }
    return peak;
}
fn visit(d: *const Shelf.Device, comptime F: type, open: *const fn (std.mem.Allocator, *const Shelf.Device, *common.Desk) anyerror!*F) !void {
    // Lists of the host go with this. The plug-ins have a memory of their own.
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const alloc = arena.allocator();
    var desk = common.Desk{};
    const x: *F = try open(alloc, d, &desk);
    defer x.close();
    try std.testing.expectEqualStrings(d.name, x.name.text());
    const c = try Core.create(alloc, d, 48000);
    defer c.destroy();
    const all = try x.survey();
    defer alloc.free(all);
    // Each setting of the device is there.
    for (c.params) |*p| {
        const n = for (all) |*q| {
            if (q.id == p.id) break q;
        } else {
            std.debug.print("{s} is missing\n", .{p.name.text()});
            return error.Missing;
        };
        try std.testing.expectEqualStrings(p.name.text(), n.name.text());
    }
    var random = std.Random.DefaultPrng.init(8);
    const r = random.random();
    if (d.instrument()) for ([_]u7{ 36, 38, 42, 60 }) |k| x.note(true, k, 110, 5);
    if (try plays(x, &desk, r, 700) < 0.001) return error.Silent;
    // What is turned stays, and comes back in another one.
    for (all, 0..) |*q, i| if (q.id != Core.bypass_id) x.set(i, q.at(r.float(f32)));
    _ = try plays(x, &desk, r, 4);
    const text = try x.save(alloc);
    defer alloc.free(text);
    var other_desk = common.Desk{};
    const y: *F = try open(alloc, d, &other_desk);
    defer y.close();
    const same = try y.survey();
    defer alloc.free(same);
    try y.restore(text);
    _ = y.tick();
    const again = try y.save(alloc);
    defer alloc.free(again);
    // The Mac may write its lists in another order.
    if (F != Unit) try std.testing.expectEqualStrings(text, again);
    const back = try x.survey();
    defer alloc.free(back);
    const there = try y.survey();
    defer alloc.free(there);
    for (back, 0..) |*q, i| if (@abs(q.knob(x.value(i)) - q.knob(y.value(i))) > 1) {
        std.debug.print("{s}: {d} became {d}\n", .{ q.name.text(), x.value(i), y.value(i) });
        return error.Changed;
    };
    x.rest();
}
pub fn vst3Of(alloc: std.mem.Allocator, d: *const Shelf.Device, desk: *common.Desk) !*Vst3 {
    return Vst3.make(alloc, vst3.getFactory(), abi.native(d.class()), desk);
}
pub fn clapOf(alloc: std.mem.Allocator, d: *const Shelf.Device, desk: *common.Desk) !*Clap {
    var buf: [100]u8 = undefined;
    const id = Label.from(try std.fmt.bufPrint(&buf, "com.deastrobooking.symbiosis.{s}", .{d.word}));
    return Clap.make(alloc, @ptrCast(@alignCast(clap.entry.get_factory("clap.plugin-factory").?)), id, desk);
}
pub fn unitOf(alloc: std.mem.Allocator, d: *const Shelf.Device, desk: *common.Desk) !*Unit {
    return Unit.open(alloc, try register(d), desk);
}
const parts = 8;
fn tour(comptime share: usize) !void {
    for (Shelf.all, 0..) |*d, i| if (i % parts == share) {
        errdefer std.debug.print("{s}\n", .{d.word});
        inline for (.{ Vst3, Clap, Unit }, .{ "VST3", "CLAP", "Audio Unit" }, .{ &vst3Of, &clapOf, &unitOf }) |F, name, make| {
            errdefer std.debug.print("{s} ", .{name});
            try visit(d, F, make);
        }
    };
}
test "all three formats have the devices of share 0" {
    try tour(0);
}
test "all three formats have the devices of share 1" {
    try tour(1);
}
test "all three formats have the devices of share 2" {
    try tour(2);
}
test "all three formats have the devices of share 3" {
    try tour(3);
}
test "all three formats have the devices of share 4" {
    try tour(4);
}
test "all three formats have the devices of share 5" {
    try tour(5);
}
test "all three formats have the devices of share 6" {
    try tour(6);
}
test "all three formats have the devices of share 7" {
    try tour(7);
}
