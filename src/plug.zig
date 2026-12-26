//! The devices of Symbiosis as plug-ins for other programs. One file has them all, in all
//! formats: each host asks for the names that it knows. See `plug/core.zig`.
const std = @import("std");
const os = @import("builtin").os.tag;
pub const Shelf = @import("plug/shelf.zig");
pub const Core = @import("plug/core.zig");
pub const Face = @import("plug/face.zig");
pub const vst3 = @import("plug/vst3.zig");
pub const clap = @import("plug/clap.zig");
pub const unit = if (os == .macos) @import("plug/unit.zig") else struct {};

comptime {
    @export(&vst3.getFactory, .{ .name = "GetPluginFactory" });
    @export(&clap.entry, .{ .name = "clap_entry" });
    switch (os) {
        .macos => {
            @export(&unit.factory, .{ .name = "SymbiosisUnit" });
            @export(&begin, .{ .name = "bundleEntry" });
            @export(&end, .{ .name = "bundleExit" });
        },
        .windows => {
            @export(&end, .{ .name = "InitDll" });
            @export(&end, .{ .name = "ExitDll" });
        },
        else => {
            @export(&begin, .{ .name = "ModuleEntry" });
            @export(&end, .{ .name = "ModuleExit" });
        },
    }
}
fn begin(_: ?*anyopaque) callconv(.c) bool {
    return true;
}
fn end() callconv(.c) bool {
    return true;
}
test {
    _ = Shelf;
    _ = Core;
    _ = Face;
    _ = @import("plug/tests.zig");
    if (os == .macos) {
        _ = @import("plug/class.zig");
        _ = @import("plug/visit.zig");
        _ = @import("plug/glass.zig");
    }
}
