const std = @import("std");
const chrono = @import("clip");
const Audio = @import("app/audio.zig");
const Midi = @import("app/midi.zig");
const Input = @import("app/input.zig");
const Session = @import("app/session.zig");
const Project = @import("app/project.zig");
const Greeting = @import("app/greeting.zig");
const Ui = @import("app/ui.zig");
const Plugins = @import("app/plugins.zig");
const Module = @import("rack/module.zig");
const Pair = @import("rack/signal.zig").Pair;

const usage =
    \\Symbiosis [PROJECT.symbiosis]      open the window
    \\Symbiosis render FILE.wav [BARS] [STYLE] [SEED]
    \\Symbiosis render FILE.wav [BARS] PROJECT.symbiosis
    \\Symbiosis picture FILE.bmp [BEAT] [grid|rack] [clip|notes|devices|midi] [WIDTHxHEIGHT] [PROJECT.symbiosis]
    \\                                   draw the window without opening it
    \\Symbiosis save PROJECT.symbiosis   write the song that the window opens with
    \\Symbiosis modules                  list all modules with their jacks and settings
    \\Symbiosis scan PLUG-IN             say what is in a CLAP or VST3 bundle
    \\Symbiosis device [SECONDS]         run the audio output without sound, and name the input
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
        try picture(init, alloc, args[2], args[3..]);
    } else if (is(args[1], "save") and args.len > 2) {
        const s = try Greeting.demo(alloc, 48000);
        defer s.destroy();
        const text = try Project.write(alloc, s);
        defer alloc.free(text);
        try Project.save(init.io, alloc, args[2], text);
    } else if (is(args[1], "modules")) {
        try modules(init);
    } else if (is(args[1], "scan") and args.len > 2) {
        try scan(init, alloc, args[2]);
    } else if (is(args[1], "device")) {
        try device(init, alloc, if (args.len > 2) try std.fmt.parseInt(u32, args[2], 10) else 3);
    } else std.debug.print("{s}", .{usage});
}
fn modules(init: std.process.Init) !void {
    var buf: [4096]u8 = undefined;
    var file = std.Io.File.stdout().writer(init.io, &buf);
    const w = &file.interface;
    for (std.enums.values(Module.Kind)) |k| {
        const d = Module.describe(k);
        try w.print("{s}{s}{s} ({t})\n", .{ d.name, if (d.what.len > 0) ", " else "", d.what, k });
        for ([_][]const u8{ "in", "out" }, [_][]const Module.Port{ d.in, d.out }) |name, ports| if (ports.len > 0) {
            try w.print("  {s}:", .{name});
            for (ports, 0..) |p, i| try w.print("{s} {s} ({t})", .{ if (i > 0) "," else "", p.name, p.type });
            try w.writeAll("\n");
        };
        for (d.params) |*p| if (!p.hidden) {
            try w.print("  {s}: ", .{p.name});
            if (p.labels) |all| {
                for (all, 0..) |x, i| try w.print("{s}{s}{s}", .{ if (i > 0) ", " else "", x, if (i == p.initial) "*" else "" });
            } else {
                const by: f64 = @floatFromInt(std.math.powi(i32, 10, p.digits) catch 1);
                try w.print("{d} to {d}, {d}", .{ @as(f64, @floatFromInt(p.min)) / by, @as(f64, @floatFromInt(p.max)) / by, @as(f64, @floatFromInt(p.initial)) / by });
            }
            try w.writeAll("\n");
        };
    }
    try w.flush();
}
extern fn _exit(code: c_int) noreturn;
fn scan(init: std.process.Init, alloc: std.mem.Allocator, path: []const u8) !void {
    const all = try Module.Plugin.look(alloc, path);
    var buf: [4096]u8 = undefined;
    var file = std.Io.File.stdout().writer(init.io, &buf);
    try Plugins.tell(alloc, all, &file.interface);
    try file.interface.flush();
    // Everything is said. What plug-ins do when a program ends is not worth waiting for.
    _exit(0);
}
fn isProject(name: []const u8) bool {
    return std.mem.endsWith(u8, name, "." ++ Project.extension);
}
fn window(init: std.process.Init, alloc: std.mem.Allocator, path: ?[]const u8) !void {
    // Without a device the editor still opens, and says what is wrong.
    var audio: ?*Audio = Audio.open(alloc) catch null;
    const s = try Greeting.demo(alloc, if (audio) |a| a.rate else 48000);
    defer s.destroy();
    // Without MIDI everything else still works. It outlives the audio device,
    // whose last notes it has to end.
    const midi: ?*Midi = Midi.open(alloc, &s.engine) catch null;
    defer if (midi) |m| m.close(alloc);
    // Playback reads what comes in until it has stopped.
    const input: ?*Input = if (audio) |a| try Input.create(alloc, a.rate) else null;
    defer if (input) |x| x.destroy(alloc);
    if (input) |x| s.engine.inlet = &x.inlet;
    defer if (audio) |a| a.close(alloc);
    if (audio) |a| a.start(&s.engine, midi) catch {
        a.close(alloc);
        audio = null;
    };
    try @import("app/window.zig").run(init.io, alloc, s, audio, if (audio != null) input else null, midi, path);
}
fn render(init: std.process.Init, alloc: std.mem.Allocator, s: *Session, path: []const u8, bars: u32) !void {
    const tempo: f64 = @floatFromInt(s.engine.tempo.load(.monotonic));
    const song: usize = @intFromFloat(@as(f64, @floatFromInt(bars)) * 240 / tempo * s.engine.rate);
    // Two more seconds let the echoes fade.
    const frames = song + 2 * @as(usize, @intFromFloat(s.engine.rate));
    // What looks ahead comes out late, but the file begins with the song.
    const late = s.engine.plans.getLast().late;
    const all = try alloc.alloc(Pair, late + frames);
    defer alloc.free(all);
    const pairs = all[late..];
    s.engine.playing.store(true, .release);
    const parts = [_][]Pair{ all[0..song], all[song..] };
    for (parts, [_]bool{ true, false }) |part, on| {
        s.engine.playing.store(on, .release);
        var i: usize = 0;
        while (i < part.len) : (i += 512) {
            s.engine.render(part[i..@min(part.len, i + 512)]);
            // Plug-ins may want something from the main thread.
            _ = s.collect();
        }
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
fn picture(init: std.process.Init, alloc: std.mem.Allocator, path: []const u8, how: []const []const u8) !void {
    const s = for (how) |x| {
        if (isProject(x)) break try Project.load(init.io, alloc, 48000, x);
    } else try Greeting.demo(alloc, 48000);
    defer s.destroy();
    // As if nothing were plugged in. This opens no MIDI device.
    const midi = try alloc.create(Midi);
    defer alloc.destroy(midi);
    midi.init(&s.engine);
    for (std.enums.values(Midi.Side)) |side| midi.slots.getPtr(side).items[Midi.own].endpoint = 1;
    const ui = try alloc.create(Ui);
    defer alloc.destroy(ui);
    ui.* = .{ .io = init.io, .midi = midi };
    defer ui.deinit(s);
    var beat: f64 = 0;
    for (how) |x| if (!isProject(x)) {
        if (std.mem.eql(u8, x, "notes")) ui.unroll(s, true) else if (std.meta.stringToEnum(Ui.View, x)) |v| ui.view = v else if (std.meta.stringToEnum(Ui.Tab, x)) |t| ui.tab = t else if (std.mem.findScalar(u8, x, 'x')) |k| {
            ui.screen.resize(try std.fmt.parseInt(i32, x[0..k], 10), try std.fmt.parseInt(i32, x[k + 1 ..], 10));
        } else beat = try std.fmt.parseFloat(f64, x);
    };
    if (ui.view == .rack) Ui.rack.home(ui, s);
    if (beat > 0) {
        s.engine.playing.store(true, .release);
        var buf: [256]Pair = undefined;
        while ((s.engine.where() orelse 0) < beat * 960) s.engine.render(&buf);
    }
    ui.draw(s);
    const pixels = std.mem.sliceAsBytes(ui.screen.pixels);
    const file = try alloc.alloc(u8, 54 + pixels.len);
    defer alloc.free(file);
    @memset(file[0..54], 0);
    @memcpy(file[0..2], "BM");
    for ([_][2]u32{ .{ 2, @intCast(file.len) }, .{ 10, 54 }, .{ 14, 40 }, .{ 18, @intCast(ui.screen.columns) }, .{ 22, @bitCast(-@as(i32, @intCast(ui.screen.rows))) }, .{ 26, 32 << 16 | 1 } }) |w| std.mem.writeInt(u32, file[w[0]..][0..4], w[1], .little);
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
    // Only its name is asked for. It is not opened.
    const x = Input.look(audio.rate) orelse return std.debug.print("There is no audio input\n", .{});
    var buf: [128]u8 = undefined;
    std.debug.print("The input would be {s}, {d} Hz, channels: {d}, {s} clock, converters take {d:.1} ms\n", .{ Input.nameOf(x.device, &buf), x.rate, x.count, if (x.same) "the same" else "another", @as(f64, @floatFromInt(x.converters)) / audio.rate * 1000 });
}
test {
    _ = Ui;
    _ = Session;
    _ = Greeting;
    _ = Project;
    _ = @import("app/window.zig");
    _ = Midi;
    _ = Input;
    _ = @import("app/sound.zig");
    _ = Plugins;
    _ = @import("app/session_tests.zig");
    _ = @import("app/recorder_tests.zig");
    _ = @import("app/ears_tests.zig");
    _ = @import("app/scribe_tests.zig");
    _ = @import("rack/exchange.zig");
    _ = @import("rack/ring.zig");
    _ = @import("rack/sync.zig");
    _ = @import("rack/sync_tests.zig");
    _ = @import("rack/tests.zig");
    _ = @import("rack/plugin_tests.zig");
    _ = @import("rack/plugin/tests.zig");
    _ = @import("rack/inlet.zig");
    _ = @import("rack/tape_tests.zig");
    _ = @import("rack/vintage_tests.zig");
    _ = @import("rack/late_tests.zig");
    _ = @import("rack/curves.zig");
    _ = @import("rack/wheel_tests.zig");
    _ = @import("rack/label.zig");
}
