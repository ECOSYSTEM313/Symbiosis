const std = @import("std");
const target_name = std.mem.trim(u8, @embedFile("platform.txt"), " \r\n");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const core = b.createModule(.{
        .root_source_file = b.path("bridge.zig"),
        .target = target,
        .optimize = .small,
    });
    const obj = b.addObject(.{ .name = "sym-device", .root_module = core });
    const native = b.step("native", "Build a linkable Zig object with the C header");
    native.dependOn(&b.addInstallFile(obj.getEmittedBin(), "lib/sym-device.o").step);
    native.dependOn(&b.addInstallFile(b.path("sym_zig.h"), "include/sym_zig.h").step);
    const tests = b.addTest(.{ .root_module = b.createModule(.{
        .root_source_file = b.path("bridge.zig"),
        .target = b.graph.host,
        .optimize = .debug,
    }) });
    b.step("test", "Test audio and MIDI locally").dependOn(&b.addRunArtifact(tests).step);
    if (b.option([]const u8, "daisysp", "DaisySP checkout for a native C++ insert test")) |sdk| {
        const effect = b.addSystemCommand(&.{ "python3", "daisysp.py", sdk });
        effect.addFileArg(obj.getEmittedBin());
        b.getInstallStep().dependOn(&effect.step);
    }

    if (std.mem.eql(u8, target_name, "daisy") or std.mem.eql(u8, target_name, "patch-init")) {
        const verify = b.addSystemCommand(&.{ "make", "verify" });
        verify.setEnvironmentVariable("ZIG", b.graph.zig_exe);
        if (b.option([]const u8, "libdaisy", "Built libDaisy directory")) |lib| verify.setEnvironmentVariable("LIBDAISY_DIR", lib);
        if (b.option(bool, "c", "Use the C header in place of the Zig object") orelse false)
            verify.setEnvironmentVariable("DSP", "c");
        b.getInstallStep().dependOn(&verify.step);
    } else if (std.mem.startsWith(u8, target_name, "esp32-")) {
        const component = b.addSystemCommand(&.{ "python3", "riscv.py" });
        component.setEnvironmentVariable("ZIG", b.graph.zig_exe);
        b.getInstallStep().dependOn(&component.step);
        const image = b.addSystemCommand(&.{ "python3", "riscv.py", "--firmware" });
        image.setEnvironmentVariable("ZIG", b.graph.zig_exe);
        b.step("firmware", "Link a diagnostic image using the active ESP-IDF").dependOn(&image.step);
    } else {
        b.getInstallStep().dependOn(native);
        if (std.mem.eql(u8, target_name, "esp32")) {
            const image = b.addSystemCommand(&.{ "python3", "esp32.py", "firmware" });
            image.setEnvironmentVariable("ZIG", b.graph.zig_exe);
            image.addPassthruArgs();
            b.step("firmware", "Use ESP-IDF. Pass -- --host CHECKOUT or -- --scalar CHECKOUT").dependOn(&image.step);
        }
    }
}
