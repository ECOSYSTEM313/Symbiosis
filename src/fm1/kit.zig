//! Native source generator, usable without the desktop or any SDK.
const std = @import("std");
const Export = @import("export.zig");
const engines = @import("felucca/engines.zig");

pub fn main(init: std.process.Init) !void {
    const a = init.arena.allocator();
    const args = try init.minimal.args.toSlice(a);
    if (args.len != 2) return error.ExpectedDestination;
    const root = args[1];
    try std.Io.Dir.cwd().createDir(init.io, root, .default_dir);
    try Export.stage(init.io, a, try std.fs.path.join(a, &.{ root, "pocket" }), 0, .{ 64, 64, 64, 64, 64, 0, 0, 21 }, 1);
    for (engines.all, 1..) |engine, i| {
        try Export.stage(init.io, a, try std.fs.path.join(a, &.{ root, engine.id }), i, engine.defaults, 8);
    }
}
