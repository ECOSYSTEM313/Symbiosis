//! A standalone, editable source tree for fm1-base. Only known engine IDs and
//! bounded numbers enter the generated code. No user strings or commands.
const std = @import("std");
const imported = @import("felucca/engines.zig");
const Alloc = std.mem.Allocator;
const Dir = std.Io.Dir;
const welcome =
    \\Symbiosis FM-1 source project
    \\
    \\This folder is a source application for fm1-base. It contains one
    \\instrument with the eight saved knob positions from Symbiosis.
    \\No music, cables, automation or audio effects are bundled.
    \\
    \\Use https://github.com/tidelands/fm1-base at commit
    \\7bc43d485ee4bc3e2735f05beab88d5e897e4940 with its matching submodules.
    \\Follow its setup instructions for the host tools and SDK.
    \\From this folder, preview with the host target first
    \\
    \\  X0X_FONTSET=terminus python3 /path/to/fm1-base/tools/build.py "$PWD" --host
    \\
    \\Edit sym_patch.h for the startup settings. app.c owns MIDI, the screen,
    \\buttons and the transfer of controls to the audio interrupt. Inspect
    \\fm1.toml and choose a unique name and prefix before sharing a fork.
    \\Keep the licenses and credits with your code. Hardware builds use the
    \\board SDK and its terms. Back up all device data before changing firmware.
    \\No device connection or firmware update is performed by this export.
    \\
;

fn write(dir: Dir, io: std.Io, file: []const u8, data: []const u8) !void {
    const f = try dir.createFile(io, file, .{ .exclusive = true });
    defer f.close(io);
    try f.writeStreamingAll(io, data);
}

pub fn stage(io: std.Io, a: Alloc, folder: []const u8, index: usize, params: [8]u8, voices: u8) !void {
    if (voices == 0 or voices > 8) return error.InvalidFm1Control;
    if (index > imported.all.len) return error.UnknownFm1Engine;
    for (params) |v| if (v > 127) return error.InvalidFm1Control;
    const parent = Dir.cwd();
    try parent.createDir(io, folder, .default_dir);
    errdefer parent.deleteTree(io, folder) catch {};
    var dir = try parent.openDir(io, folder, .{});
    defer dir.close(io);
    inline for (.{ "app.c", "words.tsv" }) |file| try write(dir, io, file, @embedFile("board_" ++ file));
    const app_name = if (index == 0) "Pulsar 8" else imported.all[index - 1].name;
    const app_header = try std.mem.replaceOwned(u8, a, @embedFile("board_app.h"), "SYMBIOSIS", app_name);
    defer a.free(app_header);
    try write(dir, io, "app.h", app_header);
    try write(dir, io, "LICENSE", @embedFile("board_license"));
    try write(dir, io, "README.txt", welcome);
    var buf: [512]u8 = undefined;
    const patch = try std.fmt.bufPrint(&buf, "#define SYM_FM1_PATCH {{{d},{d},{d},{d},{d},{d},{d},{d}}}\n#define SYM_FM1_VOICES {d}\n", .{ params[0], params[1], params[2], params[3], params[4], params[5], params[6], params[7], voices });
    const config = @embedFile("board_fm1.toml");
    const header = @embedFile("sym_fm1.h");
    if (index == 0) {
        try write(dir, io, "fm1.toml", config);
        try write(dir, io, "sym_fm1.h", header);
        try write(dir, io, "sym_patch.h", patch);
        try write(dir, io, "sym_fm1.c", @embedFile("sym_fm1.c"));
    } else {
        const model = imported.all[index - 1];
        const title = try std.mem.replaceOwned(u8, a, header, "Pulsar 8", model.name);
        defer a.free(title);
        try write(dir, io, "sym_fm1.h", title);
        // Other firmwares must never acquire the Pulsar CC labels by name.
        var name: [64]u8 = undefined;
        const usb = try std.mem.replaceOwned(u8, a, config, "Symbiosis FM-1", try std.fmt.bufPrint(&name, "{s} FM-1", .{model.name}));
        defer a.free(usb);
        const named = try std.mem.replaceOwned(u8, a, usb, "name = \"symbiosis\"", try std.fmt.bufPrint(&name, "name = \"sym_{s}\"", .{model.id}));
        defer a.free(named);
        const variant = try std.mem.replaceOwned(u8, a, named, "FM-1_3138", try std.fmt.bufPrint(&name, "FM-1_{d}", .{3138 + index}));
        defer a.free(variant);
        try write(dir, io, "fm1.toml", variant);
        var defs = std.Io.Writer.Allocating.init(a);
        defer defs.deinit();
        try defs.writer.print("{s}#define SYM_FM1_ENGINE {d}\n#define SYM_FM1_LABELS {{", .{ patch, index - 1 });
        for (model.labels, 0..) |label, i| try defs.writer.print("{s}\"{s}\"", .{ if (i == 0) "" else ",", label });
        try defs.writer.writeAll("}\n");
        try write(dir, io, "sym_patch.h", defs.written());
        try write(dir, io, "sym_fm1.c", "#define SYM_FM1_BOARD 1\n" ++ @embedFile("felucca/sym_guest.c") ++ "\n" ++ @embedFile("board_guest.c"));
        try write(dir, io, "FELUCCA-LICENSE.txt", @embedFile("felucca/LICENSE"));
    }
}
