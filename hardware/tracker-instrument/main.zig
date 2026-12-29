// SPDX-License-Identifier: AGPL-3.0-or-later
//! Offline sample instrument exchange for Tracker+ Community Edition.
const std = @import("std");
const pti = @import("pti.zig");
const Io = std.Io;
const Alloc = std.mem.Allocator;
const Str = []const u8;
const eq = std.mem.eql;
const usage =
    \\sym-pti pack INPUT.wav NEW.pti [options]
    \\sym-pti bank NEW_FOLDER INPUT.wav [INPUT.wav ...]   (1 to 48, in slot order)
    \\sym-pti inspect INPUT.pti [INPUT.pti ...]
    \\sym-pti extract INPUT.pti NEW.wav
    \\
    \\Pack options
    \\  --name TITLE           instrument title, up to 31 printable ASCII bytes
    \\  --mono                 average left and right
    \\  --stream               request sample streaming
    \\  --volume 0..100        default 50
    \\  --pan 0..100           default 50, centered
    \\  --tune -24..24         semitones
    \\  --fine -100..100       cents
    \\
    \\Select a playback mode. The default is a one-shot.
    \\  --mode forward|backward|pingpong [--loop START END]
    \\                         loop in source frames, excluding END
    \\  --slices 2..48         equal slices
    \\  --beats 2..48          equal beat slices
    \\  --cues                 use cue markers in the WAV as slice starts
    \\
    \\Only new destinations are written. Use a copy of your project.
    \\
;

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    var buf: [4096]u8 = undefined;
    var output = Io.File.stdout().writerStreaming(init.io, &buf);
    run(init.io, std.heap.page_allocator, &output.interface, args[1..]) catch |e| {
        output.interface.flush() catch {};
        std.debug.print("sym-pti  {t}\n{s}\n", .{ e, reason(e) });
        std.process.exit(1);
    };
    try output.interface.flush();
}
fn reason(e: anyerror) Str {
    return switch (e) {
        error.PathAlreadyExists => "Choose a new file or folder. Existing destinations are protected.",
        error.UnsupportedPtiLayout => "Use a Tracker+ instrument with a full-size version 8 or 9 header.",
        error.BadPcmLength => "Expected a complete mono or planar stereo sample matching the instrument frame count.",
        error.MissingAudio => "No embedded sample data was found.",
        error.FileTooLarge, error.StreamTooLong => "Choose a shorter take. The converter limits each file to 256 MiB.",
        error.UnsupportedRate => "Use a sample rate between 8000 and 384000 Hz.",
        error.UnsupportedWaveEncoding, error.ExpectedRiffWave => "Use little-endian RIFF WAV, mono or stereo, PCM 8/16/24/32 or float 32/64.",
        error.InvalidLoopFrames, error.LoopModeRequired => "Choose a loop mode and two distinct positions in source frames.",
        error.MissingCuePoints => "No cue table found. Use --slices N for evenly spaced markers.",
        error.SliceCount, error.SlicesTooClose => "Use 2 to 48 distinct slices within the sound. Frame zero counts as a slice.",
        error.FileNotFound => "Check the input path and the destination parent directory.",
        else => usage,
    };
}

const Options = struct { name: ?Str = null, settings: pti.Settings = .{} };
fn number(comptime T: type, arg: Str) !T {
    return std.fmt.parseInt(T, arg, 10) catch error.InvalidNumber;
}
fn options(args: []const Str) !Options {
    var opt: Options = .{};
    const cfg = &opt.settings;
    var mode = false;
    var i: usize = 0;
    while (i < args.len) {
        const key = args[i];
        i += 1;
        if (eq(u8, key, "--mono")) {
            cfg.mono = true;
            continue;
        }
        if (eq(u8, key, "--stream")) {
            cfg.stream = true;
            continue;
        }
        if (eq(u8, key, "--cues")) {
            if (mode) return error.ConflictingModes;
            mode = true;
            cfg.mode = .slice;
            cfg.use_cues = true;
            continue;
        }
        if (i == args.len) return error.MissingOptionValue;
        const value = args[i];
        i += 1;
        if (eq(u8, key, "--name")) {
            opt.name = value;
        } else if (eq(u8, key, "--volume")) {
            cfg.volume = try number(u8, value);
        } else if (eq(u8, key, "--pan")) {
            cfg.pan = try number(u8, value);
        } else if (eq(u8, key, "--tune")) {
            cfg.tune = try number(i8, value);
        } else if (eq(u8, key, "--fine")) {
            cfg.fine = try number(i8, value);
        } else if (eq(u8, key, "--loop")) {
            if (i == args.len) return error.MissingOptionValue;
            cfg.loop = .{ try number(u32, value), try number(u32, args[i]) };
            i += 1;
        } else if (eq(u8, key, "--mode") or eq(u8, key, "--slices") or eq(u8, key, "--beats")) {
            if (mode) return error.ConflictingModes;
            mode = true;
            if (eq(u8, key, "--mode")) {
                cfg.mode = std.meta.stringToEnum(pti.Mode, value) orelse return error.UnknownPlaybackMode;
                switch (cfg.mode) {
                    .oneshot, .forward, .backward, .pingpong => {},
                    else => return error.UnknownPlaybackMode,
                }
            } else {
                cfg.mode = if (eq(u8, key, "--beats")) .beat else .slice;
                cfg.slices = try number(u8, value);
            }
        } else return error.UnknownOption;
    }
    return opt;
}

fn read(io: Io, a: Alloc, path: Str) ![]u8 {
    return Io.Dir.cwd().readFileAlloc(io, path, a, .limited(pti.Wave.limit + 1));
}

fn write(io: Io, dir: Io.Dir, path: Str, data: Str) !void {
    const file = try dir.createFile(io, path, .{ .exclusive = true });
    errdefer dir.deleteFile(io, path) catch {};
    defer file.close(io);
    try file.writeStreamingAll(io, data);
    try file.sync(io);
}

fn describe(out: *Io.Writer, path: Str, info: pti.Info) !void {
    try out.print("{s}  |  {s}  |  PTI v{d}  |  {s}  |  {d} frames at 44100 Hz ({d:.3} s)  |  {t}\n", .{
        path,        info.name.text(),                                     info.version,
        switch (info.channels) {
            1 => "mono",
            2 => "stereo",
            else => "metadata only",
        },
        info.frames, @as(f64, @floatFromInt(info.frames)) / pti.Wave.rate, info.mode,
    });
    try out.print("  Volume {d}  Pan {d}  Tune {d} st {d} cents  Loop {d}..{d} / 65535  Slices {d}  Stream {s}  CRC {t}\n", .{
        info.volume, info.pan, info.tune, info.fine, info.loop[0], info.loop[1], info.slices, if (info.stream) "preferred" else "off", info.crc,
    });
    if (info.crc == .mismatch) try out.writeAll("  Warning  Metadata checksum mismatch. Verify the original before use.\n");
}

fn convert(io: Io, a: Alloc, out: *Io.Writer, from: Str, dir: Io.Dir, path: Str, title: pti.Name, cfg: pti.Settings) !void {
    const src = try read(io, a, from);
    defer a.free(src);
    const converted = try pti.pack(a, src, title, cfg);
    defer a.free(converted.file);
    const result = try pti.inspect(converted.file);
    try write(io, dir, path, converted.file);
    try describe(out, path, result);
    if (converted.clipped != 0) try out.print("  Warning  {d} samples exceeded full scale. Reduce the source gain to avoid clipping.\n", .{converted.clipped});
}

fn run(io: Io, a: Alloc, out: *Io.Writer, args: []const Str) !void {
    if (args.len == 0 or eq(u8, args[0], "--help")) return out.writeAll(usage);
    const cwd = Io.Dir.cwd();
    if (eq(u8, args[0], "pack") and args.len >= 3) {
        if (!std.ascii.endsWithIgnoreCase(args[2], ".pti")) return error.ExpectedPtiDestination;
        const opt = try options(args[3..]);
        const name = pti.Name.from(opt.name orelse std.fs.path.stem(args[1]));
        try convert(io, a, out, args[1], cwd, args[2], name, opt.settings);
    } else if (eq(u8, args[0], "bank") and args.len >= 3 and args.len <= 50) {
        try cwd.createDir(io, args[1], .default_dir);
        var dir = try cwd.openDir(io, args[1], .{});
        defer dir.close(io);
        for (args[2..], 1..) |path, i| {
            const title = pti.Name.from(std.fs.path.stem(path));
            var name: [48]u8 = undefined;
            const dest = try std.fmt.bufPrint(&name, "{d} {s}.pti", .{ i, title.text() });
            convert(io, a, out, path, dir, dest, title, .{}) catch |e| {
                try out.print("Stopped at slot {d} ({s}). Earlier files remain in {s}.\n", .{ i, path, args[1] });
                return e;
            };
        }
    } else if (eq(u8, args[0], "inspect") and args.len >= 2) {
        for (args[1..]) |path| {
            const data = try read(io, a, path);
            defer a.free(data);
            try describe(out, path, try pti.inspect(data));
        }
    } else if (eq(u8, args[0], "extract") and args.len == 3) {
        if (!std.ascii.endsWithIgnoreCase(args[2], ".wav")) return error.ExpectedWavDestination;
        const data = try read(io, a, args[1]);
        defer a.free(data);
        const info = try pti.inspect(data);
        try describe(out, args[1], info);
        const wav = try info.extract(a);
        defer a.free(wav);
        try write(io, cwd, args[2], wav);
    } else return error.InvalidArguments;
}

test {
    _ = @import("tests.zig");
}

test "CLI protects existing files and validates mode selection" {
    const t = std.testing;
    var tmp = t.tmpDir(.{});
    defer tmp.cleanup();
    try write(t.io, tmp.dir, "take.pti", "original");
    try t.expectError(error.PathAlreadyExists, write(t.io, tmp.dir, "take.pti", "changed"));
    const old = try tmp.dir.readFileAlloc(t.io, "take.pti", t.allocator, .limited(50));
    defer t.allocator.free(old);
    try t.expectEqualStrings("original", old);
    try t.expectError(error.ConflictingModes, options(&.{ "--beats", "8", "--cues" }));
    const opt = try options(&.{ "--loop", "4", "20", "--mode", "forward", "--mono", "--pan", "37" });
    try t.expectEqual(pti.Mode.forward, opt.settings.mode);
    try t.expectEqual(37, opt.settings.pan);
    try t.expect(opt.settings.mono);
}
