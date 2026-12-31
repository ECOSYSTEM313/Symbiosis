//! SynQ on its own: `zig build test` here, or as a dependency of another program,
//! `b.dependency("synq", .{ .target = target, .optimize = optimize }).module("synq")`.
const std = @import("std");
pub fn build(b: *std.Build) void {
    const synq = b.addModule("synq", .{
        .root_source_file = b.path("root.zig"),
        .target = b.standardTargetOptions(.{}),
        .optimize = b.standardOptimizeOption(.{}),
        .link_libc = true,
    });
    const tests = b.addRunArtifact(b.addTest(.{ .root_module = synq }));
    b.step("test", "Run two sessions against each other over the loopback interface").dependOn(&tests.step);
}
