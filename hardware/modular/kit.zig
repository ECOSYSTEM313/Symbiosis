//! Shared build steps for the app checkout and the standalone modular kit.
const std = @import("std");

pub fn build(b: *std.Build) void {
    const lab_board = b.addExecutable(.{ .name = "lab-board", .root_module = b.createModule(.{ .root_source_file = b.path("src/protein/board.zig"), .target = b.graph.host, .optimize = .debug }) });
    for ([_][3][]const u8{
        .{ "modular", "tools/modular.py", "Check or export a Lab instrument for hardware. Use -- list or -- export --help" },
        .{ "test-modular", "tools/test_modular.py", "Test board exports, Zig instruments and panel mappings without hardware" },
        .{ "test-genexpr", "tools/test_genexpr.py", "Compare GenExpr equations with portable Lab DSP without Max" },
        .{ "test-max", "tools/test_max.py", "Check Max signal adapters and help patches, optionally build with --sdk" },
    }) |entry| {
        const cmd = b.addSystemCommand(&.{"python3"});
        cmd.addFileArg(b.path(entry[1]));
        cmd.addArg("--compiler");
        cmd.addArtifactArg(lab_board);
        cmd.setEnvironmentVariable("ZIG", b.graph.zig_exe);
        cmd.addPassthruArgs();
        b.step(entry[0], entry[2]).dependOn(&cmd.step);
    }
}
