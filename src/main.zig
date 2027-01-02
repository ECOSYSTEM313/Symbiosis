const std = @import("std");
const chrono = @import("clip");
const Audio = @import("app/audio.zig");
const Midi = @import("app/midi.zig");
const Input = @import("app/input.zig");
const Interface = @import("app/interface.zig");
const Window = @import("app/window.zig");
const Locations = @import("app/locations.zig");
const Session = @import("app/session.zig");
const Project = @import("app/project.zig");
const Daw = @import("app/dawproject.zig");
const Groovebox = @import("app/groovebox.zig");
const Sound = @import("app/sound.zig");
const Reader = @import("app/reader.zig");
const Hearing = @import("app/hearing.zig");
const Balance = @import("app/balance.zig");
const starling = @import("starling");
const Greeting = @import("app/greeting.zig");
const Ui = @import("app/ui.zig");
const Plugins = @import("app/plugins.zig");
const Bounce = @import("app/bounce.zig");
const Mts = @import("rack/mts.zig");
const Writer = @import("app/writer.zig");
const Module = @import("rack/module.zig");
const Pair = @import("rack/signal.zig").Pair;

const Fm1 = @import("fm1/exchange.zig");
const usage = Fm1.help ++
    \\Symbiosis dawproject export SONG.symbiosis [COPY.dawproject]
    \\Symbiosis dawproject import SONG.dawproject [COPY.symbiosis]
    \\                                   omit COPY to preview only
    \\Symbiosis groovebox SONG.symbiosis FOLDER
    \\                                   write its drum tracks as a project for the
    \\                                   Behringer KICK, into a new folder in FOLDER
    \\Symbiosis [PROJECT.symbiosis]      open the window
    \\Symbiosis render FILE [BARS] [STYLE] [SEED] [OPTION=VALUE ...]
    \\Symbiosis render FILE [BARS] PROJECT.symbiosis [saved] [OPTION=VALUE ...]
    \\                                   write a WAV, AIFF, FLAC or M4A by the name of the
    \\                                   file. Without bars or options these are 8 bars, 2
    \\                                   seconds more, and 16 bits. "saved" takes the
    \\                                   options that the project was exported with.
    \\Symbiosis picture FILE.bmp [BEAT] [grid|timeline|rack|rack-3u|rack-kit|rack-steps|rack-rows|drum-modules|drum-xox|drum-faces|drum-chrono|circuit-bench|circuit-test|rack-core|rack-strips|rack-zoom=PERCENT|patch-bay|cables|lab|studio|clip-view|session|dj|controls|controls-mixer|controls-steps|set-list|preflight|reference=SONG|touch-grid|quick-mix|touch-size=0..4|clip-style=NAME|mixer-window|stage-display|fm1-panel|slice-x4|slice-x4-rack|s5|s5-matrix|s5-color|s5-vector|s5-stack|poly-editor|poly-card=KIND|ion-p8|ion-p8-circuit|ion-p8-env|ion-p8-matrix|ion-p8-motion|ion-p8-presets|ion-p8-cards|ion-p8-rack|wave16|wave16-matrix|wave16-presets|wave16-rack|wing-setup|wing-remote|wing-patch|model24] [locked] [clip|notes|chord-pads|chrono|chrono-tracks|players|canyon|canyon-pads|groovebox|tracker|score|automation|chords|chord-sheet|tuning|tuning=NAME|lyrics|devices|mix|hardware-stack|midi|audio|cv|cv-in|cv-tune|settings-audio|settings-midi|settings-sh4d|settings-xd|settings-pro800|pro800-widget|pro8000-widget|pro8000-capture|pro800-library|pro800-morph|analog-setup|analog-kobol|analog-cat|analog-k2|analog-model-d|analog-widget|analog-library|analog-settings|wing-daw|deepmind-setup|deepmind-editor|deepmind-widget|opsix-editor|opsix-widget|opsix-motion|synth-sounds|pro800-motion|pro800-voices|mappings|xd-widget|settings-dj|settings-plugins|settings-drums|settings-look|skin=NAME|export|versions] [WIDTHxHEIGHT] [PROJECT.symbiosis]
    \\                                   draw the window without opening it
    \\Symbiosis save PROJECT.symbiosis   write the song that the window opens with
    \\Symbiosis circuit-lab measure JOB_JSON
    \\Symbiosis circuit-lab trace rc|rc-pulse|stack|diode RATE SAMPLES HZ PEAK_VOLTS
    \\Symbiosis modules                  list all modules with their jacks and settings
    \\Symbiosis readers FOLDER           read every sound in it with our own readers and with
    \\                                   the ones of the Mac, and say where they differ
    \\Symbiosis hearing [melody|bass|chords|hits]
    \\                                   have the instruments play known notes, and say how
    \\                                   many of them the note detector gets right
    \\Symbiosis voice IN OUT [SEMITONES] [TONE_DB] [AIR_DB]
    \\                                   take one voice apart into its tone and its air,
    \\                                   change them, and write it as a new WAV
    \\Symbiosis room RESPONSE            listen to the recorded response of a room, and say
    \\                                   how to set Great Basin so that it sounds like it
    \\Symbiosis fit-rev RESPONSE NEW.symbiosis-preset WIDTH DEPTH HEIGHT
    \\                                   calibrate Rev offline using room dimensions in metres
    \\Symbiosis balance PROJECT.symbiosis [LUFS]
    \\                                   say how loud each track is, and where its fader
    \\                                   would make all of them as loud as each other
    \\Symbiosis scan PLUG-IN             say what is in a CLAP or VST3 bundle
    \\Symbiosis device [SECONDS] [decks|locked]
    \\Symbiosis device SECONDS tracks COUNT [MIDI]
    \\                                   silent callback test with the starter song, six decks
    \\                                   or COUNT audio tracks including MIDI synth replacements
    \\
;
pub fn main(init: std.process.Init) !void {
    const alloc = std.heap.smp_allocator;
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len >= 2 and std.mem.eql(u8, args[1], "circuit-lab")) {
        var buf: [8192]u8 = undefined;
        var stream = std.Io.File.stdout().writerStreaming(init.io, &buf);
        try @import("analog").Lab.command(alloc, args[2..], &stream.interface);
        return stream.interface.flush();
    }
    // Restore locally approved plug-in roots before a song or an isolated
    // worker can try to load a bundle. No search paths come from projects.
    if (init.environ_map.get("HOME")) |home| {
        const file = try std.fs.path.join(alloc, &.{ home, Window.support ++ Locations.filename });
        defer alloc.free(file);
        var roots: Locations = .{};
        defer roots.deinit(alloc);
        roots.load(init.io, alloc, file) catch {};
        Module.Plugin.approveFolders(roots.paths(.plugins)) catch {};
    }
    if (args.len >= 2 and std.mem.eql(u8, args[1], "live-worker")) {
        try Module.Plugin.Live.serve(alloc, init.io, args[2..], @import("app/editor.zig"));
        _exit(0);
    }
    if (args.len >= 2 and std.mem.eql(u8, args[1], "export-worker")) {
        try Module.Plugin.Worker.serve(alloc, args[2..]);
        _exit(0);
    }
    if (init.environ_map.get("SYMBIOSIS_ISOLATE_EXPORT")) |enabled| {
        if (std.mem.eql(u8, enabled, "1")) Module.Plugin.Worker.setup = .{
            .io = init.io,
            .exe = try std.process.executablePathAlloc(init.io, init.arena.allocator()),
        };
    }
    // Finder may add an argument of its own.
    if (args.len < 2 or args[1][0] == '-' and !std.mem.eql(u8, args[1], "--help")) return window(init, alloc, null);
    if (isProject(args[1]) or Daw.matches(args[1]) or Fm1.recognizes(args[1])) return window(init, alloc, args[1]);
    const is = struct {
        fn f(a: []const u8, b: []const u8) bool {
            return std.mem.eql(u8, a, b);
        }
    }.f;
    if (is(args[1], "fm1")) {
        if (args.len == 2) return help(init);
        Fm1.run(init.io, alloc, args[2..]) catch |err| {
            std.debug.print("{s}\n{s}", .{ Fm1.explain(err), Fm1.help });
            return err;
        };
    } else if (is(args[1], "dawproject") and (args.len == 4 or args.len == 5)) {
        try exchange(init, alloc, args[2], args[3], if (args.len == 5) args[4] else null);
    } else if (is(args[1], "groovebox") and args.len == 4) {
        if (!isProject(args[2])) return error.WrongProjectExtension;
        const song = try Project.load(init.io, alloc, 48000, args[2]);
        defer song.destroy();
        const report = Groovebox.write(init.io, alloc, song, args[3], std.fs.path.stem(args[2])) catch |e| {
            std.debug.print("{s}\n", .{Groovebox.explain(e)});
            return e;
        };
        var told: [512]u8 = undefined;
        var buf: [1024]u8 = undefined;
        var file = say(init, &buf);
        try file.interface.print("{s}\n{s}\n", .{ report.tell(&told), report.path() });
        try file.interface.flush();
    } else if (is(args[1], "render") and args.len > 2) {
        try render(init, alloc, args[2], args[3..]);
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
    } else if (is(args[1], "hearing")) {
        var buf: [4096]u8 = undefined;
        var file = say(init, &buf);
        try Hearing.tell(alloc, &file.interface, if (args.len > 2) std.meta.stringToEnum(@import("app/starling.zig").Way, args[2]) orelse return error.UnknownOption else null);
        try file.interface.flush();
    } else if (is(args[1], "readers") and args.len == 3) {
        try readers(init, alloc, args[2]);
    } else if (is(args[1], "voice") and args.len >= 4 and args.len <= 7) {
        var n: [3]f32 = @splat(0);
        for (args[4..], n[0 .. args.len - 4]) |a, *x| x.* = try std.fmt.parseFloat(f32, a);
        for (n) |x| if (!(@abs(x) <= 60)) return error.InvalidArgument;
        try voice(init, alloc, args[2], args[3], n);
    } else if (is(args[1], "fit-rev") and args.len == 7) {
        if (!std.mem.endsWith(u8, args[3], ".symbiosis-preset")) return error.InvalidArgument;
        var metres: [3]f32 = undefined;
        for (&metres, args[4..7]) |*v, arg| v.* = try std.fmt.parseFloat(f32, arg);
        const sound = try Sound.open(alloc, args[2]);
        defer sound.release();
        const fit = try @import("fx").RevFit.fit(alloc, sound.frames, sound.rate, metres);
        var data = std.Io.Writer.Allocating.init(alloc);
        defer data.deinit();
        try fit.preset(&data.writer);
        try std.Io.Dir.cwd().writeFile(init.io, .{ .sub_path = args[3], .data = data.written(), .flags = .{ .exclusive = true } });
        var buf: [1024]u8 = undefined;
        var file = say(init, &buf);
        try fit.tell(&file.interface);
        try file.interface.flush();
    } else if (is(args[1], "room") and args.len == 3) {
        const sound = try Sound.open(alloc, args[2]);
        defer sound.release();
        const fit = try @import("fx").BasinFit.fit(alloc, sound.frames, sound.rate);
        var buf: [1024]u8 = undefined;
        var file = say(init, &buf);
        try fit.tell(&file.interface);
        try file.interface.flush();
    } else if (is(args[1], "balance") and (args.len == 3 or args.len == 4)) {
        const goal: ?f32 = if (args.len == 4) try std.fmt.parseFloat(f32, args[3]) else null;
        if (goal) |x| if (!(x >= -60 and x <= 0)) return error.InvalidArgument;
        const s = try Project.load(init.io, alloc, 48000, args[2]);
        defer s.destroy();
        // A folder that nobody else can have.
        const folder = try std.fmt.allocPrint(init.arena.allocator(), "{s}/symbiosis-balance-{x}", .{ std.mem.trimEnd(u8, init.environ_map.get("TMPDIR") orelse "/tmp", "/"), std.Io.Timestamp.now(init.io, .real).nanoseconds });
        var b = try Balance.of(init.io, alloc, s, folder);
        b.aim(s, goal, 6);
        var buf: [1024]u8 = undefined;
        var file = say(init, &buf);
        try b.tell(s, &file.interface);
        try file.interface.flush();
    } else if (is(args[1], "scan") and args.len > 2) {
        try scan(init, alloc, args[2]);
    } else if (is(args[1], "device")) {
        const workload: Workload = if (args.len <= 3) .song else std.meta.stringToEnum(Workload, args[3]) orelse return error.InvalidWorkload;
        if (workload == .tracks) {
            if (args.len < 5 or args.len > 6) return error.InvalidArgument;
        } else if (args.len > 4) return error.InvalidArgument;
        const tracks = if (args.len > 4) try std.fmt.parseInt(usize, args[4], 10) else 0;
        const midi_tracks = if (args.len > 5) try std.fmt.parseInt(usize, args[5], 10) else 0;
        try device(init, alloc, if (args.len > 2) try std.fmt.parseInt(u32, args[2], 10) else 3, workload, tracks, midi_tracks);
    } else try help(init);
}
/// What follows goes behind what somebody else has written into the same file.
fn say(init: std.process.Init, buf: []u8) std.Io.File.Writer {
    return std.Io.File.stdout().writerStreaming(init.io, buf);
}
fn help(init: std.process.Init) !void {
    var buf: [4096]u8 = undefined;
    var file = say(init, &buf);
    try file.interface.print("{s}\nOptions of render:\n", .{usage});
    try Bounce.Options.tell(&file.interface);
    try file.interface.flush();
}
fn modules(init: std.process.Init) !void {
    var buf: [4096]u8 = undefined;
    var file = say(init, &buf);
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
fn readers(init: std.process.Init, alloc: std.mem.Allocator, folder: []const u8) !void {
    var buf: [4096]u8 = undefined;
    var file = say(init, &buf);
    const w = &file.interface;
    var dir = try std.Io.Dir.cwd().openDir(init.io, folder, .{ .iterate = true });
    defer dir.close(init.io);
    var walk = try dir.walk(alloc);
    defer walk.deinit();
    var same: u32 = 0;
    var unread: u32 = 0;
    var wrong: u32 = 0;
    while (try walk.next(init.io)) |e| {
        if (e.kind != .file or !Sound.isSound(e.path)) continue;
        const path = try std.fs.path.joinZ(alloc, &.{ folder, e.path });
        defer alloc.free(path);
        const kind = if (Reader.look(alloc, init.io, path)) |k| k.word() else "unknown";
        const verdict = try Sound.compare(path);
        switch (verdict) {
            .same => same += 1,
            .ours_not, .neither => unread += 1,
            else => wrong += 1,
        }
        switch (verdict) {
            .same => |x| try w.print("same     {s}  {d} frames, off by {e:.1} at most", .{ kind, x.frames, x.off }),
            .differs => |at| try w.print("DIFFERS  {s}  from frame {d}", .{ kind, at }),
            .length => |n| try w.print("LENGTH   {s}  {d} frames, ours {d}", .{ kind, n[0], n[1] }),
            .shape => try w.print("SHAPE    {s}  another rate or number of channels", .{kind}),
            .ours_not => try w.print("unread   {s}  only the Mac reads it", .{kind}),
            .neither => try w.print("unread   {s}  nobody reads it", .{kind}),
        }
        try w.print("  {s}\n", .{e.path});
        try w.flush();
    }
    try w.print("{d} the same, {d} not read, {d} wrong\n", .{ same, unread, wrong });
    try w.flush();
    if (wrong > 0) return error.ReadersDiffer;
}
fn voice(init: std.process.Init, alloc: std.mem.Allocator, from: []const u8, to: []const u8, by: [3]f32) !void {
    if (std.Io.Dir.cwd().access(init.io, to, .{})) |_| return error.PathAlreadyExists else |e| if (e != error.FileNotFound) return e;
    const sound = try Sound.open(alloc, from);
    defer sound.release();
    var watch = starling.Watch{};
    var p = try starling.Partials.of(alloc, sound.frames, sound.rate, &watch);
    defer p.deinit();
    const out = try p.rebuild(sound.frames, .{ .semitones = by[0], .tone = std.math.pow(f32, 10, by[1] / 20), .air = std.math.pow(f32, 10, by[2] / 20) });
    defer alloc.free(out);
    const w = try Writer.create(init.io, alloc, to, .{ .format = .wav, .rate = @intFromFloat(@round(sound.rate)), .bits = 32, .frames = out.len });
    w.put(out) catch |e| {
        w.abandon();
        return e;
    };
    try w.finish();
    var buf: [256]u8 = undefined;
    var file = say(init, &buf);
    try file.interface.print("There is a voice for {d:.0} % of the time, with up to {d} partials.\n", .{ p.voiced() * 100, p.many });
    try file.interface.flush();
}
extern fn _exit(code: c_int) noreturn;
fn scan(init: std.process.Init, alloc: std.mem.Allocator, path: []const u8) !void {
    const all = try Module.Plugin.look(alloc, path);
    var buf: [4096]u8 = undefined;
    var file = say(init, &buf);
    try Plugins.tell(alloc, all, &file.interface);
    try file.interface.flush();
    // Everything is said. What plug-ins do when a program ends is not worth waiting for.
    _exit(0);
}
fn exchange(init: std.process.Init, alloc: std.mem.Allocator, action: []const u8, from: []const u8, to: ?[]const u8) !void {
    const exporting = std.mem.eql(u8, action, "export");
    if (!exporting and !std.mem.eql(u8, action, "import")) return error.UnknownOption;
    if (if (exporting) !isProject(from) else !Daw.matches(from)) return error.WrongProjectExtension;
    if (to) |dest| {
        if (if (exporting) !Daw.matches(dest) else !isProject(dest)) return error.WrongProjectExtension;
        if (std.Io.Dir.cwd().access(init.io, dest, .{})) |_| return error.PathAlreadyExists else |err| if (err != error.FileNotFound) return err;
    }
    var buf: [4096]u8 = undefined;
    var file = say(init, &buf);
    if (exporting) {
        const song = try Project.load(init.io, alloc, 48000, from);
        defer song.destroy();
        var job = try Daw.prepare(song);
        defer job.deinit();
        try file.interface.print("{s}\n", .{job.report()});
        try file.interface.flush();
        if (to) |dest| try job.write(init.io, dest);
    } else {
        var job = try Daw.read(init.io, alloc, 48000, from, null);
        defer job.deinit();
        try file.interface.print("{s}\n", .{job.report()});
        try file.interface.flush();
        if (to) |dest| {
            const song = try job.take();
            defer song.destroy();
            const data = try Project.write(alloc, song);
            defer alloc.free(data);
            try Project.save(init.io, alloc, dest, data);
        }
    }
}
fn isProject(name: []const u8) bool {
    return std.mem.endsWith(u8, name, "." ++ Project.extension);
}
fn window(init: std.process.Init, alloc: std.mem.Allocator, path: ?[]const u8) !void {
    // Without a device the editor still opens, and says what is wrong.
    const audio = try Audio.create(alloc, 48000);
    var interface = Interface{ .audio = audio };
    var folders = std.heap.ArenaAllocator.init(alloc);
    defer folders.deinit();
    interface.remember(init.io, alloc, try Window.beside(folders.allocator(), Window.support ++ "audio.json"));
    interface.exe = std.process.executablePathAlloc(init.io, folders.allocator()) catch "";
    if (interface.wish.apart) interface.part(true);
    // For one start, whatever the AUDIO tab says.
    if (init.environ_map.get("SYMBIOSIS_ISOLATE_LIVE")) |enabled| if (std.mem.eql(u8, enabled, "1")) {
        Module.Plugin.Live.setup = .{ .io = init.io, .exe = interface.exe };
    };
    // The song begins at the rate of the device, or the one that it is about to have.
    if (interface.begins()) |rate| audio.pace(rate);
    const s = try Greeting.demo(alloc, audio.rate);
    defer s.destroy();
    // Without MIDI everything else still works. It outlives the audio device,
    // whose last notes it has to end.
    const midi: ?*Midi = Midi.open(alloc, &s.engine) catch null;
    defer if (midi) |m| m.close(alloc);
    // Playback reads what comes in until it has stopped.
    const input = try Input.create(alloc, audio.rate);
    defer input.destroy(alloc);
    s.engine.inlet = &input.inlet;
    interface.input = input;
    defer {
        interface.close();
        interface.stopGroup();
        audio.destroy(alloc);
    }
    audio.feed(&s.engine, midi);
    _ = interface.look();
    try Window.run(init.io, alloc, s, &interface, midi, path);
}
fn render(init: std.process.Init, alloc: std.mem.Allocator, path: []const u8, words: []const [:0]const u8) !void {
    const project = for (words) |w| {
        if (isProject(w)) break try Project.load(init.io, alloc, 48000, w);
    } else null;
    const s = project orelse try Session.create(alloc, 48000);
    defer s.destroy();
    var saved = false;
    for (words) |w| saved = saved or project != null and std.mem.eql(u8, w, "saved");
    if (!saved) {
        s.bounce = .{};
        for ([_][]const u8{ "bits=16", "tail=2", "dither=off", "tags=off" }) |w| std.debug.assert(s.bounce.read(w));
    }
    if (Writer.Format.of(path)) |f| std.debug.assert(s.bounce.set(.format, @backingInt(f)));
    // Whoever says what is played does not mean the usual eight bars.
    var bars: ?u32 = if (saved) null else 8;
    var numbers: usize = 0;
    for (words) |w| {
        if (isProject(w) or saved and std.mem.eql(u8, w, "saved")) continue;
        if (std.mem.findScalar(u8, w, '=') != null) {
            if (!s.bounce.read(w)) {
                try help(init);
                std.debug.print("There is no {s}\n", .{w});
                return error.UnknownOption;
            }
            if (numbers == 0 and (std.ascii.startsWithIgnoreCase(w, "bars=") or std.ascii.startsWithIgnoreCase(w, "what="))) bars = null;
        } else if (std.fmt.parseInt(u16, w, 10)) |n| {
            if (numbers == 0) bars = n else if (s.slot()) |x| x.seed = n;
            numbers += 1;
        } else |_| if (project == null) {
            s.slot().?.style = std.meta.stringToEnum(chrono.Flavor.Id, w) orelse return error.UnknownStyle;
        } else {
            std.debug.print("Nobody knows what {s} means\n", .{w});
            return error.UnknownOption;
        }
    }
    if (s.bounce.what() == .live) {
        std.debug.print("Live records what is played in the window. Here it is what=plays, timeline, loop, scenes or clip.\n", .{});
        return error.UnknownOption;
    }
    if (project == null) {
        s.dress();
        s.setLength(s.slot().?.clip.settings.steps());
    }
    // The plug-ins play in programs of their own, and go by the tuning of the song as well.
    if (@import("builtin").os.tag == .macos) if (init.environ_map.get("HOME")) |home| {
        const folder = try std.fs.path.join(alloc, &.{ home, Window.support });
        defer alloc.free(folder);
        if (std.Io.Dir.cwd().access(init.io, folder, .{})) |_| Mts.memo = .{ .io = init.io, .path = try std.fs.path.join(alloc, &.{ folder, Mts.memo_name }) } else |_| {}
    };
    defer if (Mts.memo) |m| alloc.free(m.path);
    _ = s.attune(false);
    defer Mts.quit();
    const end = std.fs.path.extension(path);
    const j = try Bounce.create(init.io, alloc, s, .{ .folder = std.fs.path.dirname(path) orelse "", .name = std.fs.path.stem(path), .end = if (end.len > 1) end[1..] else "", .over = true, .bars = bars });
    defer j.destroy();
    j.run();
    if (j.trouble) |e| return e;
    var buf: [1024]u8 = undefined;
    var file = say(init, &buf);
    for (j.made.items) |m| {
        try file.interface.print("{s}, {d:.1} s, ", .{ m.path, m.seconds });
        if (m.loudness > -70) try file.interface.print("{d:.1} LUFS, ", .{m.loudness});
        try file.interface.print("true peak {d:.1} dB{s}\n", .{ m.above, if (m.held) ", quieter than asked because of its peaks" else "" });
    }
    try file.interface.flush();
}
fn referenceReady(io: std.Io, ui: *Ui) !void {
    const r = &(ui.versus.it orelse return error.NoReference);
    while (true) {
        _ = r.tick();
        if (r.stage() == .ready or r.stage() == .empty) break;
        try io.sleep(.fromMilliseconds(5), .awake);
    }
    if (r.trouble) |e| return e;
}
fn picture(init: std.process.Init, alloc: std.mem.Allocator, path: []const u8, how: []const []const u8) !void {
    const project = for (how) |x| {
        if (isProject(x)) break x;
    } else "";
    const s = if (project.len > 0) try Project.load(init.io, alloc, 48000, project) else try Greeting.demo(alloc, 48000);
    defer s.destroy();
    // As if nothing were plugged in. This opens no MIDI device.
    const midi = try alloc.create(Midi);
    defer alloc.destroy(midi);
    midi.init(&s.engine);
    for (std.enums.values(Midi.Side)) |side| midi.slots.getPtr(side).items[Midi.own].endpoint = 1;
    midi.outs(&s.goals);
    const ui = try alloc.create(Ui);
    defer alloc.destroy(ui);
    ui.* = .{ .io = init.io, .midi = midi };
    if (project.len > 0) ui.exports.song = std.fs.path.stem(project);
    defer ui.deinit(s);
    // A picture shows a simulated interface without opening a device.
    var desk: Interface = undefined;
    var audio: ?*Audio = null;
    defer if (audio) |a| a.destroy(alloc);
    var beat: f64 = 0;
    const Console = @import("app/ui/console.zig");
    var preview_card: ?Module.Kind = null;
    var companion: enum { none, rack, mixer, stage, fm1, consoles, emerald, touch_grid, quick_mix } = .none;
    var emerald: Ui.EmeraldWindow = .{};
    defer emerald.close(s);
    var console: Console = .{};
    var simulated_input: ?*Input = null;
    defer if (simulated_input) |mic| {
        mic.running = false;
        mic.destroy(alloc);
    };
    const touch_window = for (how) |arg| {
        if (std.mem.eql(u8, arg, "touch-grid") or std.mem.eql(u8, arg, "quick-mix")) break true;
    } else false;
    for (how) |x| if (!isProject(x)) {
        if (std.mem.eql(u8, x, "circuit-test")) {
            // This picture command has no DAW audio interface or session callback.
            ui.visit(s, .lab);
            ui.lab.bench.visible = true;
            const meter = &ui.lab.bench.meter;
            meter.visible = true;
            meter.fixture = .diodes;
            meter.result = try @import("analog").Lab.measure(.{ .fixture = .diodes });
            ui.low = false;
            continue;
        }
        if (std.mem.eql(u8, x, "circuit-bench")) {
            ui.visit(s, .lab);
            ui.lab.bench.visible = true;
            ui.low = false;
            continue;
        }
        if (std.mem.eql(u8, x, "drum-xox") or std.mem.eql(u8, x, "drum-faces") or std.mem.eql(u8, x, "drum-modules") or std.mem.eql(u8, x, "drum-chrono")) {
            ui.visit(s, .grid);
            ui.low = true;
            ui.tab = .canyon;
            ui.canyon.modules = true;
            ui.canyon.xox = std.mem.eql(u8, x, "drum-xox");
            ui.canyon.rack_faces = std.mem.eql(u8, x, "drum-faces");
            ui.canyon.key_style = if (std.mem.eql(u8, x, "drum-chrono")) .chrono else .retro;
            ui.sizePane(s, .maximum);
            continue;
        }
        if (std.mem.eql(u8, x, "rack-kit") or std.mem.eql(u8, x, "rack-rows") or std.mem.eql(u8, x, "rack-steps")) {
            companion = .rack;
            ui.rack_window.detached = true;
            ui.low = false;
            ui.side = false;
            ui.visit(s, .rack);
            const kit = for (s.patch.modules.items) |m| {
                if (m.kind == .drums) break m;
            } else return error.MissingKit;
            @import("app/ui/drum_rack.zig").focus(ui, s, kit.id);
            if (std.mem.eql(u8, x, "rack-rows")) ui.drum_rack.mode = .rows;
            if (std.mem.eql(u8, x, "rack-steps")) {
                ui.drum_rack.mode = .steps;
                ui.canyon.key_style = .chrono;
            }
            continue;
        }
        if (std.mem.eql(u8, x, "rack-3u") or std.mem.eql(u8, x, "rack-core") or std.mem.eql(u8, x, "rack-strips")) {
            ui.visit(s, .rack);
            Ui.rack.mode(ui, s, if (std.mem.eql(u8, x, "rack-core")) .core else if (std.mem.eql(u8, x, "rack-strips")) .strips else .panels, std.mem.eql(u8, x, "rack-3u"));
            continue;
        }
        if (std.mem.startsWith(u8, x, "rack-zoom=")) {
            ui.visit(s, .rack);
            Ui.rack.zoomAt(ui, s, 0, 0, try std.fmt.parseFloat(f64, x["rack-zoom=".len..]));
            continue;
        }
        if (std.mem.eql(u8, x, "patch-bay")) {
            for (s.patch.modules.items) |m| if (m.state == .plugin and m.state.plugin.core != null) {
                _ = m.state.plugin.watch(m);
                ui.bay = .{ .of = m.id };
                break;
            };
            continue;
        }
        if (std.mem.eql(u8, x, "cables")) {
            ui.visit(s, .rack);
            ui.cables.open = true;
            ui.low = false;
            continue;
        }
        if (std.mem.eql(u8, x, "controls-mixer") or std.mem.eql(u8, x, "controls-steps")) {
            ui.visit(s, .controls);
            ui.controls_page.page = if (std.mem.eql(u8, x, "controls-mixer")) .mixer else .steps;
            continue;
        }
        if (std.mem.eql(u8, x, "interfaces") or std.mem.eql(u8, x, "input-alignment")) {
            companion = .consoles;
            if (audio == null) audio = try Audio.create(alloc, 48000);
            if (simulated_input == null) simulated_input = try Input.create(alloc, 48000);
            const mic = simulated_input.?;
            desk = .{ .audio = audio.?, .input = mic, .system = Interface.Fake.system };
            var group = Interface.Group{ .name = .from("Studio A (simulated)") };
            const devices = [_]Interface.Device{
                Interface.Fake.device(7, "WING Rack", 48, 48),
                Interface.Fake.device(29, "TASCAM Model 24", 24, 22),
                Interface.Fake.device(36, "Scarlett 18i16 4th Gen", 20, 18),
                Interface.Fake.device(12, "RME Fireface UCX II", 20, 20),
            };
            desk.count = devices.len;
            @memcpy(desk.devices[0..desk.count], &devices);
            desk.wish.uid[1] = devices[0].uid;
            for (desk.devices[0..3], 0..) |*dev, i| {
                try group.append(dev);
                dev.late_in = ([_]u32{ 122, 170, 106 })[i];
            }
            for (group.members[0..3], 0..) |*m, i| {
                m.delay = ([_]u16{ 48, 0, 64 })[i];
                m.reference = ([_]u16{ 1, 3, 5 })[i];
                ui.wires.loud[group.offset(i) + m.reference - 1] = ([_]f32{ 0.25, 0.35, 0.21 })[i];
            }
            desk.group = group;
            desk.merged = Interface.Fake.device(99, group.name.text(), group.width(), 0);
            mic.wish = 99;
            mic.setup = .{ .device = 99, .count = group.width(), .rate = 48000, .same = false, .converters = 0 };
            mic.found = mic.setup;
            mic.running = true;
            ui.input = mic;
            ui.interface = &desk;
            console.init(ui);
            console.inputs.timing = std.mem.eql(u8, x, "input-alignment");
            if (console.inputs.timing) ui.console_input = 99;
            console.inputs.selected = 2;
            console.inputs.book.saved[0] = group;
            continue;
        }
        if (std.mem.eql(u8, x, "slice-x4") or std.mem.eql(u8, x, "slice-x4-rack")) {
            const m = for (s.patch.modules.items) |module| {
                if (module.kind == .slice_x4) break module;
            } else try s.load(0, .{ .kind = .slice_x4 }, null);
            if (std.mem.eql(u8, x, "slice-x4-rack")) {
                ui.view = .rack;
                ui.side = false;
                ui.low = false;
                ui.show(s, m.id);
            } else ui.slice_x4 = m.id;
            continue;
        }
        if (std.mem.eql(u8, x, "s5") or std.mem.eql(u8, x, "s5-stack") or std.mem.eql(u8, x, "s5-vector") or std.mem.eql(u8, x, "s5-color") or std.mem.eql(u8, x, "s5-matrix")) {
            const synth = for (s.patch.modules.items) |module| {
                if (module.kind == .cl1_morph) break module;
            } else try s.load(0, .{ .kind = .cl1_morph }, null);
            ui.spectral = synth.id;
            ui.spectral_page = if (std.mem.eql(u8, x, "s5-matrix")) 4 else if (std.mem.eql(u8, x, "s5-color")) 5 else if (std.mem.eql(u8, x, "s5-vector")) 6 else if (std.mem.eql(u8, x, "s5-stack")) 11 else 0;
            continue;
        }
        if (std.mem.startsWith(u8, x, "poly-card=")) {
            const k = Module.kindNamed(x["poly-card=".len..]) orelse return error.UnknownInstrument;
            if (Ui.Browser.shelfOf(k) != .poly) return error.UnknownInstrument;
            preview_card = k;
            ui.side = true;
            const name = Module.describe(k).name;
            ui.browser.search_len = @min(name.len, ui.browser.search.len);
            @memcpy(ui.browser.search[0..ui.browser.search_len], name[0..ui.browser.search_len]);
            continue;
        }
        if (std.mem.eql(u8, x, "poly-editor")) {
            const m = for (s.patch.modules.items) |m| {
                if (Ui.PolyVintage.supports(m.kind) and (m.kind != .voices or project.len != 0)) break m;
            } else try s.load(0, .{ .kind = .traveler }, null);
            ui.poly_editor = m.id;
            continue;
        }
        const ion_pages = [_][]const u8{ "ion-p8", "ion-p8-circuit", "ion-p8-env", "ion-p8-matrix", "ion-p8-motion", "ion-p8-presets", "ion-p8-cards", "ion-p8-rack" };
        if (for (ion_pages, 0..) |name, j| {
            if (std.mem.eql(u8, x, name)) break @as(?usize, j);
        } else null) |page| {
            const m = for (s.patch.modules.items) |module| {
                if (module.kind == .ion_p8) break module;
            } else try s.load(0, .{ .kind = .ion_p8 }, null);
            if (page == ion_pages.len - 1) {
                ui.view = .rack;
                ui.side = false;
                ui.low = false;
                ui.show(s, m.id);
            } else {
                m.state.ion_p8.page = page;
                ui.ion_p8 = m.id;
            }
            continue;
        }
        if (std.mem.eql(u8, x, "wave16") or std.mem.eql(u8, x, "wave16-matrix") or std.mem.eql(u8, x, "wave16-presets") or std.mem.eql(u8, x, "wave16-rack")) {
            const m = for (s.patch.modules.items) |module| {
                if (module.kind == .wave16) break module;
            } else try s.load(0, .{ .kind = .wave16 }, null);
            if (std.mem.eql(u8, x, "wave16-rack")) {
                ui.view = .rack;
                ui.side = false;
                ui.low = false;
                ui.show(s, m.id);
            } else {
                m.state.wave16.page = if (std.mem.eql(u8, x, "wave16-presets")) 2 else @intFromBool(std.mem.eql(u8, x, "wave16-matrix"));
                ui.wave16 = m.id;
            }
            continue;
        }
        if (std.mem.eql(u8, x, "wing-daw")) {
            companion = .consoles;
            console.profile = .wing;
            console.page = .usb;
            midi.settle(.in, &.{ .{ .endpoint = 2, .unique = 2, .name = .from("WING-Rack Port 1") }, .{ .endpoint = 3, .unique = 3, .name = .from("WING-Rack Port 2") } });
            midi.settle(.out, &.{ .{ .endpoint = 4, .unique = 4, .name = .from("WING-Rack Port 1") }, .{ .endpoint = 5, .unique = 5, .name = .from("WING-Rack Port 2") } });
            midi.outs(&s.goals);
            console.say("Simulated WING Rack. No physical MIDI or audio connection.", .{});
            continue;
        }
        if (std.mem.eql(u8, x, "wing-setup") or std.mem.eql(u8, x, "wing-remote") or std.mem.eql(u8, x, "wing-patch") or std.mem.eql(u8, x, "model24")) {
            companion = .consoles;
            console.profile = if (std.mem.eql(u8, x, "model24")) .model else .wing;
            console.page = if (std.mem.eql(u8, x, "wing-remote")) .remote else if (std.mem.eql(u8, x, "wing-patch")) .patch else .setup;
            continue;
        }
        if (std.mem.eql(u8, x, "fm1-panel")) {
            companion = .fm1;
            continue;
        }
        // Apply the same face as the desktop Clip Style switch, without
        // writing a picture command's choices into the user's preferences.
        if (std.mem.startsWith(u8, x, "clip-style=")) {
            const name = x["clip-style=".len..];
            var skin = ui.look.skin().*;
            for (Ui.Theme.faces.Face.names, 0..) |label, k| {
                if (!std.ascii.eqlIgnoreCase(name, label)) continue;
                skin.parts.face = @fromBackingInt(@intCast(k));
                ui.look.wear(&skin);
                break;
            } else return error.UnknownOption;
            continue;
        }
        // A skin by its name, and one for the open track or its first effect.
        if (std.mem.startsWith(u8, x, "skin=") or std.mem.startsWith(u8, x, "track-skin=") or std.mem.startsWith(u8, x, "device-skin=")) {
            const eq = std.mem.findScalar(u8, x, '=').?;
            if (ui.look.wardrobe == null) ui.look.wardrobe = try .create(alloc);
            const w = ui.look.wardrobe.?;
            const skin = w.at(w.find(x[eq + 1 ..]) orelse return error.UnknownOption);
            var room: [Session.longest]u32 = undefined;
            if (x[0] == 's') ui.look.wear(skin) else if (x[0] == 't') s.goal(s.open.strip).skin = skin.name else for (s.instrument(s.open.strip, &room)) |id| {
                s.patch.find(id).?.skin = skin.name;
            }
            continue;
        }
        // The mix compared with a reference song, as after COMPARE.
        if (std.mem.startsWith(u8, x, "reference=")) {
            ui.versus.open = true;
            ui.tab = .mix;
            ui.low = true;
            ui.versus.folder = init.environ_map.get("TMPDIR") orelse "/tmp";
            Ui.Versus.take(ui, s, x["reference=".len..]);
            try referenceReady(init.io, ui);
            Ui.Versus.press(ui, s, .compare, 0);
            try referenceReady(init.io, ui);
            ui.status = "";
            continue;
        }
        if (std.mem.eql(u8, x, "touch-grid") or std.mem.eql(u8, x, "quick-mix")) {
            companion = if (std.mem.eql(u8, x, "touch-grid")) .touch_grid else .quick_mix;
            continue;
        }
        if (std.mem.startsWith(u8, x, "touch-size=")) {
            ui.touch.size = @min(4, try std.fmt.parseInt(u8, x["touch-size=".len..], 10));
            continue;
        }
        if (std.mem.eql(u8, x, "mixer-window")) {
            companion = .mixer;
            ui.tab = .mix;
            continue;
        }
        if (std.mem.eql(u8, x, "preflight")) {
            if (audio == null) audio = try Audio.create(alloc, 48000);
            desk = .{ .audio = audio.?, .system = Interface.Fake.system, .state = .open };
            desk.now = Interface.Fake.device(3, "Studio (simulated)", 8, 8);
            desk.devices[0] = desk.now.?;
            desk.count = 1;
            desk.wish.cue = 1;
            ui.interface = &desk;
            Ui.Show.open(ui, s);
            ui.set_list.report = Ui.Show.Preflight.inspect(ui, s, .ac);
            continue;
        }
        if (std.mem.eql(u8, x, "emerald")) {
            companion = .emerald;
            try emerald.open(s);
            _ = emerald.tick(s);
            continue;
        }
        if (std.mem.eql(u8, x, "stage-display")) {
            companion = .stage;
            continue;
        }
        if (std.mem.eql(u8, x, "mappings")) {
            ui.side = true;
            ui.browser.open.insert(.mappings);
            ui.browser.companies.insert(.korg);
            ui.browser.companies.insert(.roland);
            ui.low = false;
            continue;
        }
        if (std.mem.startsWith(u8, x, "analog-")) {
            const Analog = @import("app/analog_synth.zig");
            const model: Analog.Model = if (std.mem.eql(u8, x, "analog-kobol")) .kobol else if (std.mem.eql(u8, x, "analog-cat")) .cat else if (std.mem.eql(u8, x, "analog-k2")) .k2 else .model_d;
            var outputs: [4]Midi.Found = undefined;
            for (&outputs, [_][]const u8{ "KOBOL EXPANDER", "K-2", "MODEL D", "CAT" }, 0..) |*o, title, n| o.* = .{ .name = .from(title), .endpoint = @intCast(n + 2), .unique = @intCast(n + 2) };
            midi.settle(.out, &outputs);
            midi.outs(&s.goals);
            if (std.mem.eql(u8, x, "analog-widget")) {
                const d = try Analog.panel(midi, model, 0);
                try @import("app/ui/widget.zig").install(ui, s, &d, null);
            } else {
                ui.preferences.current = .synth;
                ui.preferences.synth.show_analog = true;
                const st = &ui.preferences.synth.analog;
                st.model = model;
                st.tab = if (std.mem.eql(u8, x, "analog-settings")) .settings else if (std.mem.eql(u8, x, "analog-setup")) .setup else if (std.mem.eql(u8, x, "analog-library")) .library else .sheet;
                if (st.tab == .library) {
                    st.sheet().cables[0] = .from("LFO triangle to filter cutoff");
                    try st.library.names.append(s.engine.alloc, .from("Slow drift"));
                }
                ui.status = "";
            }
            continue;
        }
        const motion_preview = std.mem.eql(u8, x, "pro800-motion");
        const library_preview = std.mem.eql(u8, x, "pro800-library");
        const morph_preview = std.mem.eql(u8, x, "pro800-morph");
        const voices_preview = std.mem.eql(u8, x, "pro800-voices");
        const capture_preview = std.mem.eql(u8, x, "pro8000-capture") or library_preview or morph_preview or voices_preview;
        if (std.mem.eql(u8, x, "deepmind-setup") or std.mem.eql(u8, x, "deepmind-editor") or std.mem.eql(u8, x, "deepmind-widget") or std.mem.eql(u8, x, "opsix-editor") or std.mem.eql(u8, x, "opsix-widget") or std.mem.eql(u8, x, "opsix-motion") or std.mem.eql(u8, x, "synth-sounds")) {
            const Synth = @import("app/synth_editor.zig");
            const model: Synth.Model = if (std.mem.startsWith(u8, x, "opsix")) .opsix else .deepmind_nrpn;
            const name: []const u8 = if (model == .opsix) "opsix module" else "DeepMind12D(4)";
            midi.settle(.in, &.{.{ .endpoint = 2, .unique = 2, .name = .from(name) }});
            midi.settle(.out, &.{.{ .endpoint = 3, .unique = 3, .name = .from(name) }});
            midi.outs(&s.goals);
            if (!std.mem.endsWith(u8, x, "-setup")) {
                const panel = try Synth.panel(alloc, midi, 0, model);
                try @import("app/ui/widget.zig").install(ui, s, &panel, null);
            }
            if (!std.mem.endsWith(u8, x, "-widget")) {
                ui.preferences.current = .synth;
                const state = &ui.preferences.synth;
                state.model = model;
                if (std.mem.endsWith(u8, x, "-editor")) state.tab = .editor;
                if (std.mem.endsWith(u8, x, "-motion")) state.tab = .motion;
                if (std.mem.eql(u8, x, "synth-sounds")) {
                    state.tab = .sounds;
                    const a = try Synth.Sound.track(s, Synth.existing(s, 0, model).?, model);
                    var b = a;
                    b.values[39] = 16383;
                    state.bank = .{ a, b };
                    state.names = .{ .from("Brass"), .from("Sunlight") };
                    state.amount = 50;
                    for ([_][]const u8{ "Brass", "Evening", "Sunlight" }) |title| try state.library.names.append(s.engine.alloc, .from(title));
                }
                ui.status = "";
            }
            continue;
        } else if (motion_preview or capture_preview or std.mem.eql(u8, x, "pro800-widget") or std.mem.eql(u8, x, "pro8000-widget") or std.mem.eql(u8, x, "settings-pro800")) {
            const pro = @import("app/pro800.zig");
            midi.settle(.in, &.{.{ .endpoint = 2, .unique = 2, .name = .from("PRO 800") }});
            midi.settle(.out, &.{.{ .endpoint = 3, .unique = 3, .name = .from("PRO 800") }});
            midi.outs(&s.goals);
            if (capture_preview or std.mem.eql(u8, x, "settings-pro800")) {
                ui.preferences.current = .pro800;
                if (capture_preview) {
                    const state = &ui.preferences.pro;
                    state.choose(.klaine);
                    state.ports = pro.Ports.find(midi);
                    const a = pro.Snapshot.read(@embedFile("app/ui/pro800_snapshot.bin"), 42).?;
                    var b = a;
                    for (&b.knobs) |*layer| layer[24] = 4095;
                    state.store(0, .{ .klaine = a }, "USB capture");
                    state.store(1, .{ .klaine = b }, "USB capture");
                    state.blend = 50;
                    if (library_preview or morph_preview) {
                        // A synthetic library for screenshots. Never scan the user's saved sounds.
                        state.names = .{ .from("Ember"), .from("Glasshouse") };
                        for ([_][]const u8{ "Blue hour", "Ember", "Glasshouse", "Lake effect", "North end", "Slow bloom", "Transit" }) |title| try state.library.names.append(s.engine.alloc, .from(title));
                        state.tab = if (library_preview) .library else .morph;
                        if (morph_preview) {
                            state.mask.layers[0] = 0;
                            state.mask.shared = false;
                        }
                    }
                    if (voices_preview) {
                        state.tab = .voices;
                        state.voices.verified = true;
                        state.voices.amount = .{ 35, 30 };
                    }
                }
            } else {
                const pro_panel = try pro.panel(alloc, midi, 0, if (std.mem.eql(u8, x, "pro8000-widget")) .klaine else .factory);
                try @import("app/ui/widget.zig").install(ui, s, &pro_panel, null);
                if (motion_preview) {
                    ui.preferences.current = .pro800;
                    ui.preferences.pro.tab = .motion;
                }
            }
            ui.status = "Simulated PRO 800. No hardware is connected to this preview.";
            continue;
        }
        if (std.mem.eql(u8, x, "xd-widget")) {
            const xd = @import("app/minilogue.zig");
            midi.settle(.in, &.{.{ .endpoint = 2, .unique = 2, .name = .from(xd.input) }});
            midi.settle(.out, &.{.{ .endpoint = 3, .unique = 3, .name = .from(xd.output) }});
            midi.outs(&s.goals);
            const xd_panel = try xd.panel(midi, ui.preferences.xd_channel);
            try @import("app/ui/widget.zig").install(ui, s, &xd_panel, null);
            ui.status = "Simulated minilogue xd. No hardware is connected to this preview.";
            continue;
        }
        if (std.mem.eql(u8, x, "midi-learn") or std.mem.eql(u8, x, "midi-learn-tab")) {
            if (std.mem.eql(u8, x, "midi-learn")) ui.preferences.current = .midi else {
                ui.tab = .midi;
                ui.low = true;
            }
            for (std.enums.values(Midi.Side)) |side| {
                const list = midi.slots.getPtr(side);
                list.items[1] = .{ .name = .from("minilogue xd (simulated)"), .endpoint = 2, .use = .{ .remote = side == .in } };
                list.count = 2;
            }
            midi.tell();
            Ui.Discovery.press(ui, s, .{ .open = 1 });
            Ui.Discovery.press(ui, s, .listen);
            for ([_]u8{ 43, 44, 22, 21, 16, 19, 24, 26, 11, 17, 18, 20 }, [_]u8{ 85, 45, 110, 52, 32, 70, 41, 113, 92, 80, 77, 55 }) |cc, value| {
                midi.parse(1, Midi.now(), &.{ 0xb0, cc, 2, 0xb0, cc, 127, 0xb0, cc, value });
            }
            _ = Ui.Discovery.tick(ui, midi);
            continue;
        }
        const cv_in = std.mem.eql(u8, x, "cv-in");
        const tune = std.mem.eql(u8, x, "cv-tune");
        if (std.mem.startsWith(u8, x, "settings-")) {
            const page = std.meta.stringToEnum(Ui.Preferences.Page, x["settings-".len..]) orelse return error.UnknownOption;
            ui.preferences.current = page;
            if (page == .look and ui.look.wardrobe == null) ui.look.wardrobe = try .create(alloc);
            if (page == .audio) {
                if (audio == null) audio = try Audio.create(alloc, 48000);
                Interface.Fake.reset();
                desk = .{ .audio = audio.?, .system = Interface.Fake.system };
                _ = desk.look();
                desk.choose(.out, -1);
                desk.choose(.in, -1);
                ui.interface = &desk;
            } else if (page == .midi) {
                for (std.enums.values(Midi.Side)) |side| {
                    const list = midi.slots.getPtr(side);
                    list.items[1] = .{ .name = .from("Studio keyboard"), .endpoint = 2, .use = .{ .notes = true } };
                    list.items[2] = .{ .name = .from("Performance controller"), .endpoint = 3, .use = .{ .remote = true } };
                    list.count = 3;
                }
            }
        } else if (std.mem.eql(u8, x, "cv") or cv_in or tune) {
            if (audio == null) audio = try Audio.create(alloc, 48000);
            desk = .{ .audio = audio.?, .system = Interface.Fake.system };
            const example = Interface.Fake.device(3, "Studio (simulated)", 8, 8);
            desk.now = example;
            desk.devices[0] = example;
            desk.count = 1;
            desk.state = .open;
            desk.wish.uid[1] = example.uid;
            desk.wish.name[1] = example.name;
            desk.cv.uid = example.uid;
            desk.cv.channels = .{ 3, 4, 5, 6, 7, 8, 0, 0 };
            desk.cv.calibration[2] = .{ .minus = -4975, .plus = 4980, .low = -3000, .high = 5000 };
            ui.interface = &desk;
            ui.wires.cv_panel = true;
            ui.wires.cv_tune = cv_in or tune;
            if (ui.wires.cv_tune) {
                desk.wish.uid[0] = example.uid;
                desk.wish.name[0] = example.name;
                desk.cv.receiving = true;
                desk.cv.rx_run = 1;
                ui.wires.loud[0] = 0.2;
            }
            if (cv_in) {
                desk.cv.uid = .{};
                for (s.patch.modules.items) |m| {
                    if (m.kind != .cv_in) continue;
                    const input: u8 = @intCast(m.get(0));
                    if (input > example.ins) continue;
                    const display = @import("rack/cv_input.zig").Reading{
                        .input = input,
                        .mv = if (input == 2) 5000 else 0,
                        .gate = input == 2,
                    };
                    m.state.cv_in.meter.store(@bitCast(display), .monotonic);
                }
                ui.wires.loud[0] = 0;
            } else if (tune) {
                desk.cv.confirmed = true;
                desk.cv.state = .success;
                desk.cv.result = .{ .scale = 1.02, .offset = -0.009, .cents = 0.4 };
            }
            ui.tab = .audio;
            ui.low = true;
        } else if (std.mem.eql(u8, x, "hardware-stack")) {
            // A picture can illustrate the stack without opening a hardware port.
            const stack = @import("app/hardware_stack.zig");
            const i = s.open.strip;
            if (s.strip().sort() != .midi) return error.NeedsMidi;
            const layers = stack.layers(s, i);
            if (std.meta.eql(layers, @as(stack.Layers, @splat(null)))) {
                s.inputs = 8;
                for ([_][]const u8{ "Studio MIDI A", "Studio MIDI B" }, 0..) |name, k| {
                    const layer = try stack.add(s, i, k);
                    s.goals[k] = .from(name);
                    layer.state.pigeon.name = s.goals[k];
                    layer.set(0, if (k == 0) 0 else 3);
                    layer.set(1, if (k == 0) 2 else 4);
                    layer.set(2, if (k == 0) -4 else -6);
                    layer.set(3, if (k == 0) 32 else 48);
                    layer.set(6, if (k == 0) -12 else 12);
                }
            }
            ui.mix.page = .stack;
            ui.mix.selected = s.strip().channel.id;
            ui.tab = .mix;
            ui.low = true;
        } else if (std.mem.eql(u8, x, "players")) {
            Ui.Row.open(ui, s, s.open.scene);
            Ui.Players.press(ui, s, .toggle);
        } else if (std.mem.eql(u8, x, "row-roll") or std.mem.eql(u8, x, "row-notes")) {
            Ui.Row.press(ui, s, .{ .open = s.open.scene }, 0, 0, false);
            Ui.Row.press(ui, s, .{ .lens = if (x[4] == 'r') .roll else .notes }, 0, 0, false);
        } else if (std.mem.eql(u8, x, "chrono-tracks")) {
            Ui.Row.press(ui, s, .{ .open = s.open.scene }, 0, 0, false);
        } else if (std.mem.startsWith(u8, x, "tuning=")) {
            ui.tab = .tuning;
            s.tuning.choose(std.meta.stringToEnum(@TypeOf(s.tuning).Known, x[7..]) orelse return error.UnknownOption);
        } else if (std.mem.eql(u8, x, "chord-sheet")) {
            ui.command(s, .chords);
            Ui.Score.showHarmony(ui, s);
        } else if (std.mem.eql(u8, x, "chord-pads")) {
            ui.unroll(s, true);
            Ui.Favorites.press(ui, s, .toggle);
        } else if (std.mem.eql(u8, x, "chrono")) {
            Ui.Row.open(ui, s, s.open.scene);
        } else if (std.mem.eql(u8, x, "canyon") or std.mem.eql(u8, x, "canyon-pads") or std.mem.eql(u8, x, "groovebox")) {
            ui.canyon.pads = std.mem.eql(u8, x, "canyon-pads");
            if (Ui.notes.kitOf(s) == null) {
                var room: [Session.longest]u32 = undefined;
                tracks: for (s.strips.items, 0..) |_, i| {
                    for (s.instrument(i, &room)) |id| if (s.patch.find(id).?.kind == .drums) {
                        s.pick(i);
                        break :tracks;
                    };
                }
            }
            Ui.Canyon.open(ui, s, null);
            if (std.mem.eql(u8, x, "groovebox")) Ui.Canyon.press(ui, s, .{ .box = .view }, 0, false);
        } else if (std.mem.eql(u8, x, "notes")) ui.unroll(s, true) else if (std.mem.eql(u8, x, "automation")) ui.automate(s, true) else if (std.mem.eql(u8, x, "score")) ui.showScore(s) else if (std.mem.eql(u8, x, "tracker")) ui.showTracker(s, true) else if (std.mem.eql(u8, x, "export")) ui.tab = .bounce else if (std.mem.eql(u8, x, "set-list")) ui.command(s, .set_list) else if (std.mem.eql(u8, x, "clip-view")) ui.command(s, .clip_view) else if (std.mem.eql(u8, x, "session")) ui.command(s, .session_view) else if (std.mem.eql(u8, x, "studio")) ui.command(s, .studio_view) else if (std.mem.eql(u8, x, "steps")) ui.command(s, .steps) else if (std.mem.eql(u8, x, "return")) {
            _ = ui.key(s, '\r', .{});
        } else if (std.mem.startsWith(u8, x, "find-")) {
            // The words come with dashes between them.
            ui.command(s, .finder);
            for (x["find-".len..]) |c| _ = ui.key(s, if (c == '-') ' ' else c, .{ .text = if (c == '-') " " else &.{c} });
        } else if (std.mem.eql(u8, x, "recall-audio")) {} else if (std.mem.eql(u8, x, "locked")) ui.view_locked = true else if (std.meta.stringToEnum(Ui.View, x)) |v| ui.visit(s, v) else if (std.meta.stringToEnum(Ui.Tab, x)) |t| ui.tab = t else if (std.mem.findScalar(u8, x, 'x')) |k| {
            const width = try std.fmt.parseInt(i32, x[0..k], 10);
            const height = try std.fmt.parseInt(i32, x[k + 1 ..], 10);
            if (touch_window) ui.screen.resizeTouch(width, height) else ui.screen.resize(width, height);
        } else beat = try std.fmt.parseFloat(f64, x);
    };
    if (ui.view == .rack) {
        Ui.rack.home(ui, s);
        if (ui.focus == .device) if (s.patch.find(ui.focus.device)) |m| {
            if (m.kind == .wave16 or m.kind == .slice_x4) Ui.rack.reveal(ui, s, m.id);
        };
    }
    const recalls = for (how) |x| {
        if (std.mem.eql(u8, x, "recall-audio")) break true;
    } else false;
    if (recalls) {
        // A new track hears the drums, as if somebody had armed it.
        const from = for (s.strips.items, 0..) |*x, i| {
            if (std.mem.find(u8, x.name.text(), "Drum") != null) break i;
        } else 0;
        const i = try s.addTrack(.audio);
        s.strips.items[i].armed = true;
        try @import("app/recorder.zig").setSource(s, i, .{ .track = from });
        s.recorder.keeps = 60;
        @import("app/retrace.zig").tend(s);
    }
    const lined = ui.view == .timeline;
    if (ui.tab == .mix) _ = Ui.Mix.tick(ui, s);
    if (beat > 0) {
        // As a click on PLAY would do it there, but from the first bar on.
        if (lined) Session.Timeline.begin(s, 0);
        if (ui.set_list.on and s.time.set.all().len > 0) {
            Ui.Show.control(ui, s, .launch);
        } else ui.playOrStop(s);
        var buf: [256]Pair = undefined;
        while (s.engine.playing.load(.acquire) and (s.engine.where() orelse 0) < beat * 960) {
            s.engine.render(&buf);
            _ = emerald.tick(s);
        }
    }
    if (recalls) Ui.Recall.press(ui, s, .open);
    // What plays there on the open track is open below.
    if (lined) if (Session.Timeline.under(s, s.open.strip, Session.Timeline.place(s))) |b| Session.Timeline.show(s, b.id) catch {};
    if (ui.tab == .versions) {
        // Those beside the project.
        ui.versions.setup(init.io, alloc, "", "");
        try ui.versions.begin(s, project);
        Ui.Past.wait(ui, s);
    }
    if (ui.tab == .mix) _ = Ui.Mix.tick(ui, s);
    switch (companion) {
        .rack => Ui.RackWindow.draw(ui, s),
        .none => {
            ui.draw(s);
            if (preview_card) |kind| {
                for (ui.hits[0..ui.count]) |h| {
                    if (h.action != .pick or h.action.pick != .item or h.action.pick.item != .kind or h.action.pick.item.kind != kind) continue;
                    _ = ui.hover(h.at.x + @divTrunc(h.at.w, 2), h.at.y + @divTrunc(h.at.h, 2));
                    ui.poly_hover.visible = true;
                    ui.draw(s);
                    break;
                } else return error.UnknownInstrument;
            }
        },
        .mixer => Ui.MixerWindow.draw(ui, s),
        .touch_grid => Ui.Touch.draw(ui, s, ui, .touch_grid),
        .quick_mix => Ui.Touch.draw(ui, s, ui, .quick_mix),
        .emerald => {
            if (!ui.screen.ensure()) return error.OutOfMemory;
            ui.look.begin(&ui.screen);
            emerald.draw(&ui.screen, s, false);
        },
        .consoles => {
            ui.screen.resize(Console.width, Console.height);
            if (!ui.screen.ensure()) return error.OutOfMemory;
            console.draw(&ui.screen, ui, s, ui.view_locked);
        },
        .fm1 => {
            ui.screen.resize(Ui.FmPanel.width, Ui.FmPanel.height);
            if (Ui.FmPanel.first(s) == null) _ = try s.load(0, .{ .kind = .fm1_pocket }, null);
            Ui.FmPanel.draw(ui, s, false);
        },
        .stage => {
            Ui.StageWindow.open(ui, s);
            Ui.StageWindow.draw(ui, s);
        },
    }
    const pixels = std.mem.sliceAsBytes(ui.screen.pixels);
    const file = try alloc.alloc(u8, 54 + pixels.len);
    defer alloc.free(file);
    @memset(file[0..54], 0);
    @memcpy(file[0..2], "BM");
    for ([_][2]u32{ .{ 2, @intCast(file.len) }, .{ 10, 54 }, .{ 14, 40 }, .{ 18, @intCast(ui.screen.columns) }, .{ 22, @bitCast(-@as(i32, @intCast(ui.screen.rows))) }, .{ 26, 32 << 16 | 1 } }) |w| std.mem.writeInt(u32, file[w[0]..][0..4], w[1], .little);
    @memcpy(file[54..], pixels);
    try std.Io.Dir.cwd().writeFile(init.io, .{ .sub_path = path, .data = file });
}
const DeckBenchmark = @import("app/deck_benchmark.zig");
const TrackBenchmark = @import("app/track_benchmark.zig");
const Workload = enum { song, decks, locked, tracks };

fn device(init: std.process.Init, alloc: std.mem.Allocator, seconds: u32, workload: Workload, tracks: usize, midi_tracks: usize) !void {
    // Audio.destroy detaches its sides from the engine. The session must
    // outlive both the callback and that final detach, including on error.
    var owner: ?*Session = null;
    defer if (owner) |s| s.destroy();
    const audio = try Audio.create(alloc, 48000);
    defer audio.destroy(alloc);
    audio.silent = true;
    var interface = Interface{ .audio = audio };
    defer interface.close();
    if (interface.begins()) |rate| audio.pace(rate);
    const s = switch (workload) {
        .song => try Session.create(alloc, audio.rate),
        .tracks => try TrackBenchmark.create(alloc, audio.rate, tracks, midi_tracks),
        .decks, .locked => try DeckBenchmark.create(alloc, audio.rate, workload == .locked),
    };
    owner = s;
    audio.feed(&s.engine, null);
    _ = interface.look();
    for (interface.devices[0..interface.count]) |*d| std.debug.print("{s}{s}: {d} in, {d} out, {d} Hz, {d} frames\n", .{ if (interface.now != null and interface.now.?.id == d.id) "* " else "  ", d.name.text(), d.ins, d.outs, d.rate, d.frames });
    if (workload == .song) s.toggle();
    try init.io.sleep(.fromSeconds(seconds), .awake);
    interface.close();
    const d = audio.deadlines();
    std.debug.print("{s}, {d} timed callbacks, max {d} us, {d} over budget, worst excess {d} us, longest late run {d}, {d} driver overloads, {d} invalid samples\n", .{
        @tagName(workload), d.timed, d.worst_us, d.overruns, d.worst_late_us, d.longest_streak, audio.drops.load(.monotonic), audio.invalid.load(.monotonic),
    });
    if (seconds > 0 and d.timed == 0) return error.NoAudioCallbacks;
    std.debug.print("{d} Hz, {d} frames in {d} s, peak {d:.3}, longest callback used {d:.1}% of its time\n", .{ audio.rate, s.engine.frames.load(.monotonic), seconds, @as(f64, @floatFromInt(audio.peak.load(.monotonic))) / 1000, @as(f64, @floatFromInt(audio.load.load(.monotonic))) / 10 });
    if (workload != .song and seconds != 0) {
        if (audio.peak.load(.monotonic) == 0) return error.SilentRender;
        if (workload == .tracks) {
            try TrackBenchmark.verify(s);
            const load = @as(f64, @floatFromInt(d.work.spent_ns)) / @as(f64, @floatFromInt(@max(1, d.work.budget_ns)));
            std.debug.print("{d} audio, {d} MIDI synths, mean audio load {d:.1}%\n", .{ tracks - midi_tracks, midi_tracks, 100 * load });
        } else try DeckBenchmark.verify(s, workload == .locked);
    }
    // Only its name is asked for. It is not opened.
    const listens = try Input.create(alloc, audio.rate);
    defer listens.destroy(alloc);
    const x = Input.look(listens) orelse return std.debug.print("There is no audio input\n", .{});
    var buf: [128]u8 = undefined;
    std.debug.print("The input would be {s}, {d} Hz, channels: {d}, {s} clock, converters take {d:.1} ms\n", .{ Input.nameOf(x.device, &buf), x.rate, x.count, if (x.same) "the same" else "another", @as(f64, @floatFromInt(x.converters)) / audio.rate * 1000 });
}
test {
    _ = @import("app/listening_tests.zig");
    _ = Fm1;
    _ = Fm1.work;
    _ = Ui;
    _ = Session;
    _ = Greeting;
    _ = Project;
    _ = Window;
    _ = Interface;
    _ = @import("app/hardware.zig");
    _ = Audio;
    _ = Midi;
    _ = Input;
    _ = @import("app/sound.zig");
    _ = @import("app/pack.zig");
    _ = Writer;
    _ = Bounce.Options;
    _ = @import("app/bounce_tests.zig");
    _ = @import("app/archive.zig");
    _ = @import("app/marker.zig");
    _ = @import("app/versions_tests.zig");
    _ = Plugins;
    _ = @import("app/session_tests.zig");
    _ = @import("app/groups_tests.zig");
    _ = @import("app/timeline_tests.zig");
    _ = @import("app/pins_tests.zig");
    _ = @import("app/trail_tests.zig");
    _ = @import("app/recorder_tests.zig");
    _ = @import("app/takes_tests.zig");
    _ = @import("app/apart_tests.zig");
    _ = @import("app/freeze_tests.zig");
    _ = @import("app/luggage_tests.zig");
    _ = @import("app/lost.zig");
    _ = @import("app/ears_tests.zig");
    _ = @import("app/scribe_tests.zig");
    _ = @import("app/hands_tests.zig");
    _ = @import("rack/exchange.zig");
    _ = @import("rack/section_tests.zig");
    _ = @import("rack/score.zig");
    _ = @import("rack/tempo.zig");
    _ = Daw;
    _ = @import("rack/pins.zig");
    _ = @import("rack/pins_tests.zig");
    _ = @import("rack/diary.zig");
    _ = @import("rack/click.zig");
    _ = @import("rack/click_tests.zig");
    _ = @import("rack/ring.zig");
    _ = @import("rack/sync.zig");
    _ = @import("rack/sync_tests.zig");
    _ = @import("rack/synq_tests.zig");
    _ = @import("rack/tests.zig");
    _ = @import("rack/touch_tests.zig");
    _ = @import("rack/plugin_tests.zig");
    _ = @import("rack/plugin/tests.zig");
    _ = @import("rack/plugin/pd_tests.zig");
    _ = @import("rack/inlet.zig");
    _ = @import("rack/tape_tests.zig");
    _ = @import("rack/retro.zig");
    _ = @import("rack/vintage_tests.zig");
    _ = @import("rack/celestial_tests.zig");
    _ = @import("rack/devices/pluto1/preset_tests.zig");
    _ = @import("rack/devices/cabinet_tests.zig");
    _ = @import("performance/control.zig");
    _ = @import("performance/outgoing.zig");
    _ = @import("performance/panel.zig");
    _ = @import("performance/layout_tests.zig");
    _ = @import("performance/steps.zig");
    _ = @import("performance/tests.zig");
    _ = @import("app/ui/board_tests.zig");
    _ = @import("motion/tests.zig");
    _ = @import("app/recall_tests.zig");
    _ = @import("app/retrace_tests.zig");
    _ = @import("rack/prophet_tests.zig");
    _ = @import("rack/devices/vesta1/circuits_tests.zig");
    _ = @import("rack/late_tests.zig");
    _ = @import("rack/timeline_tests.zig");
    _ = @import("rack/tempo_tests.zig");
    _ = @import("rack/trail_tests.zig");
    _ = @import("rack/ride_tests.zig");
    _ = @import("rack/macros_tests.zig");
    _ = @import("rack/zones_tests.zig");
    _ = @import("rack/curves.zig");
    _ = @import("rack/wheel_tests.zig");
    _ = @import("rack/label.zig");
}
