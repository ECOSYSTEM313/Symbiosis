//! Writes what lies beside the plug-ins on an MPC into a directory.
const std = @import("std");
pub fn main(init: std.process.Init) !void {
    try @import("mpc/pages.zig").all(init);
}
