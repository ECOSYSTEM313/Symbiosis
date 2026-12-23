const std = @import("std");
const chrono = @import("clip");
const Audio = @import("app/audio.zig");
const Midi = @import("app/midi.zig");
const Session = @import("app/session.zig");
const Project = @import("app/project.zig");
const Screen = @import("app/screen.zig");
const Ui = @import("app/ui.zig");
const Pair = @import("rack/signal.zig").Pair;

const usage =
    \\Symbiosis [PROJECT.symbiosis]      open the window
    \\Symbiosis render FILE.wav [BARS] [STYLE] [SEED]
    \\Symbiosis render FILE.wav [BARS] PROJECT.symbiosis
    \\Symbiosis picture FILE.bmp [BEAT]  draw the window without opening it
    \\Symbiosis device [SECONDS]         run the audio device without sound
    \\
;
pub fn main(init: std.process.Init) !void {
    const alloc = std.heap.smp_allocator;
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    // Finder may add an argument of its own.
    if (args.len < 2 or args[1][0] == '-' and !std.mem.eql(u8, args[1], "--help")) return window(init, alloc, null);
    if (isProject(args[1])) return window(init, alloc, args[1]);
    const is = struct {
        fn f(a: []const u8, b: []const u8) bool {
            return std.mem.eql(u8, a, b);
        }
    }.f;
    if (is(args[1], "render") and args.len > 2) {
        const bars = if (args.len > 3) try std.fmt.parseInt(u32, args[3], 10) else 8;
        const project = args.len > 4 and isProject(args[4]);
        const s = if (project) try Project.load(init.io, alloc, 48000, args[4]) else try Session.create(alloc, 48000);
        defer s.destroy();
        if (!project) {
            const slot = s.slot().?;
            if (args.len > 4) slot.style = std.meta.stringToEnum(chrono.Flavor.Id, args[4]) orelse return error.UnknownStyle;
            if (args.len > 5) slot.seed = try std.fmt.parseInt(u16, args[5], 10);
            s.dress();
            s.setLength(slot.clip.settings.steps());
        }
        try render(init, alloc, s, args[2], bars);
    } else if (is(args[1], "picture") and args.len > 2) {
        const s = try Session.create(alloc, 48000);
        defer s.destroy();
        const beat = if (args.len > 3) try std.fmt.parseFloat(f64, args[3]) else 0;
        try picture(init, alloc, s, args[2], beat);
    } else if (is(args[1], "device")) {
        try device(init, alloc, if (args.len > 2) try std.fmt.parseInt(u32, args[2], 10) else 3);
    } else std.debug.print("{s}", .{usage});
}
fn isProject(name: []const u8) bool {
    return std.mem.endsWith(u8, name, "." ++ Project.extension);
}
fn window(init: std.process.Init, alloc: std.mem.Allocator, path: ?[]const u8) !void {
    // Without a device the editor still opens, and says what is wrong.
    var audio: ?*Audio = Audio.open(alloc) catch null;
    const s = try Session.create(alloc, if (audio) |a| a.rate else 48000);
    defer s.destroy();
    // Without MIDI everything else still works. It outlives the audio device,
    // whose last notes it has to end.
    const midi: ?*Midi = Midi.open(alloc, &s.engine) catch null;
    defer if (midi) |m| m.close(alloc);
    defer if (audio) |a| a.close(alloc);
    if (audio) |a| a.start(&s.engine, midi) catch {
        a.close(alloc);
        audio = null;
    };
    try @import("app/window.zig").run(init.io, alloc, s, audio, midi, path);
}
fn render(init: std.process.Init, alloc: std.mem.Allocator, s: *Session, path: []const u8, bars: u32) !void {
    const tempo: f64 = @floatFromInt(s.engine.tempo.load(.monotonic));
    const song: usize = @intFromFloat(@as(f64, @floatFromInt(bars)) * 240 / tempo * s.engine.rate);
    // Two more seconds let the echoes fade.
    const frames = song + 2 * @as(usize, @intFromFloat(s.engine.rate));
    const pairs = try alloc.alloc(Pair, frames);
    defer alloc.free(pairs);
    s.engine.playing.store(true, .release);
    const parts = [_][]Pair{ pairs[0..song], pairs[song..] };
    for (parts, [_]bool{ true, false }) |part, on| {
        s.engine.playing.store(on, .release);
        var i: usize = 0;
        while (i < part.len) : (i += 512) s.engine.render(part[i..@min(part.len, i + 512)]);
    }
    const file = try alloc.alloc(u8, 44 + frames * 4);
    defer alloc.free(file);
    @memcpy(file[0..4], "RIFF");
    @memcpy(file[8..16], "WAVEfmt ");
    @memcpy(file[36..40], "data");
    const rate: u32 = @intFromFloat(s.engine.rate);
    for ([_][2]u32{ .{ 4, @intCast(file.len - 8) }, .{ 16, 16 }, .{ 20, 2 << 16 | 1 }, .{ 24, rate }, .{ 28, rate * 4 }, .{ 32, 16 << 16 | 4 }, .{ 40, @intCast(frames * 4) } }) |w| std.mem.writeInt(u32, file[w[0]..][0..4], w[1], .little);
    for (pairs, 0..) |x, i| inline for (0..2) |ch| std.mem.writeInt(i16, file[44 + 4 * i + 2 * ch ..][0..2], @intFromFloat(@round(x[ch] * 32767)), .little);
    try std.Io.Dir.cwd().writeFile(init.io, .{ .sub_path = path, .data = file });
}
fn picture(init: std.process.Init, alloc: std.mem.Allocator, s: *Session, path: []const u8, beat: f64) !void {
    if (beat > 0) {
        s.engine.playing.store(true, .release);
        var buf: [256]Pair = undefined;
        while ((s.engine.where() orelse 0) < beat * 960) s.engine.render(&buf);
    }
    const ui = try alloc.create(Ui);
    defer alloc.destroy(ui);
    ui.* = .{};
    defer ui.screen.deinit();
    ui.draw(s);
    const pixels = std.mem.sliceAsBytes(ui.screen.pixels);
    const file = try alloc.alloc(u8, 54 + pixels.len);
    defer alloc.free(file);
    @memset(file[0..54], 0);
    @memcpy(file[0..2], "BM");
    for ([_][2]u32{ .{ 2, @intCast(file.len) }, .{ 10, 54 }, .{ 14, 40 }, .{ 18, Screen.columns }, .{ 22, @bitCast(@as(i32, -Screen.rows)) }, .{ 26, 32 << 16 | 1 } }) |w| std.mem.writeInt(u32, file[w[0]..][0..4], w[1], .little);
    @memcpy(file[54..], pixels);
    try std.Io.Dir.cwd().writeFile(init.io, .{ .sub_path = path, .data = file });
}
fn device(init: std.process.Init, alloc: std.mem.Allocator, seconds: u32) !void {
    const audio = try Audio.open(alloc);
    defer audio.close(alloc);
    audio.silent = true;
    const s = try Session.create(alloc, audio.rate);
    try audio.start(&s.engine, null);
    s.toggle();
    try init.io.sleep(.fromSeconds(seconds), .awake);
    std.debug.print("{d} Hz, {d} frames in {d} s, peak {d:.3}, longest callback used {d:.1}% of its time\n", .{ audio.rate, s.engine.frames.load(.monotonic), seconds, @as(f64, @floatFromInt(audio.peak.load(.monotonic))) / 1000, @as(f64, @floatFromInt(audio.load.load(.monotonic))) / 10 });
}
test {
    _ = Ui;
    _ = Session;
    _ = Project;
    _ = @import("app/window.zig");
    _ = Midi;
    _ = @import("rack/exchange.zig");
    _ = @import("rack/ring.zig");
    _ = @import("rack/tests.zig");
    _ = @import("rack/plugin_tests.zig");
}
