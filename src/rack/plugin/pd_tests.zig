//! Patches for Pure Data: that they play, and above all that a bad one cannot hurt.
const std = @import("std");
const sig = @import("../signal.zig");
const Module = @import("../module.zig");
const Plugin = @import("../plugin.zig");
const common = @import("common.zig");
const Pd = @import("pd.zig");
const Machine = @import("pd/machine.zig");
const midi = @import("midi");
const Session = @import("../../app/session.zig");
const Project = @import("../../app/project.zig");
const alloc = std.testing.allocator;
const io = std.testing.io;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const same = std.testing.expectEqualStrings;
const near = std.testing.expectApproxEqAbs;
const knob = Plugin.first_knob;

test {
    _ = @import("pd/memory.zig");
    _ = @import("pd/package.zig");
    _ = @import("pd/drawing.zig");
}

/// A folder with patches in it.
const Desk = struct {
    tmp: std.testing.TmpDir,
    base: [:0]u8,
    fn init() !Desk {
        if (!Pd.possible) return error.SkipZigTest;
        var tmp = std.testing.tmpDir(.{});
        errdefer tmp.cleanup();
        return .{ .base = try tmp.dir.realPathFileAlloc(io, ".", alloc), .tmp = tmp };
    }
    fn deinit(d: *Desk) void {
        alloc.free(d.base);
        d.tmp.cleanup();
    }
    fn write(d: *Desk, name: []const u8, comptime lines: []const u8) !void {
        try d.tmp.dir.writeFile(io, .{ .sub_path = name, .data = "#N canvas 0 0 450 300 12;\n" ++ lines });
    }
    fn there(d: *Desk, name: []const u8) bool {
        _ = d.tmp.dir.statFile(io, name, .{}) catch return false;
        return true;
    }
    fn module(d: *Desk, name: []const u8) !Player {
        const path = try std.fs.path.join(alloc, &.{ d.base, name });
        defer alloc.free(path);
        return .init(&.{ .id = .{ .pd = .from(std.fs.path.stem(name)) }, .name = .from(std.fs.path.stem(name)), .path = path, .sort = .effect });
    }
};
/// A module that is fed by hand.
const Player = struct {
    m: *Module,
    in: *Module.Inputs,
    notes: sig.Notes = .{},
    frames: u64 = 0,
    playing: bool = true,
    jump: bool = false,

    fn init(e: *const Plugin.Entry) !Player {
        const m = try Module.create(alloc, .plugin, 1, 48000);
        errdefer m.release();
        try m.state.plugin.load(m, e);
        const in = try alloc.create(Module.Inputs);
        in.* = .{ .values = @splat(@splat(@splat(sig.both(0)))), .count = @splat(0), .voices = 1, .notes = undefined, .note_count = 0, .rewired = true };
        return .{ .m = m, .in = in };
    }
    fn deinit(r: *Player) void {
        alloc.destroy(r.in);
        r.m.release();
    }
    fn p(r: *const Player) *Plugin {
        return r.m.state.plugin;
    }
    fn pd(r: *const Player) *Pd {
        return r.p().core.?.pd;
    }
    /// One block.
    fn run(r: *Player, frames: usize) void {
        r.in.notes[0] = &r.notes;
        // In 960ths of a quarter.
        const each = 960 * 120.0 / 60.0 / 48000.0;
        const ctx = sig.Context{ .rate = 48000, .tempo = 120, .playing = r.playing, .jump = r.jump, .position = @as(f64, @floatFromInt(r.frames)) * each, .increment = each, .frames = frames };
        r.m.process(r.in, &ctx, 0, frames);
        r.frames += frames;
        r.jump = false;
        r.in.rewired = false;
        r.notes.clear();
    }
    /// What the main thread does several times a second.
    fn watch(r: *Player) void {
        for (0..4) |_| {
            _ = r.p().watch(r.m);
            r.run(64);
        }
    }
    fn key(r: *Player, on: bool, pitch: u7) void {
        r.in.note_count = 1;
        _ = r.notes.push(.{ .frame = 0, .on = on, .lane = 0, .pitch = pitch, .velocity = if (on) 100 else 0, .drum = false });
    }
    fn feed(r: *Player, v: f32) void {
        r.in.count[0] = 1;
        for (&r.in.values[0][0]) |*x| x.* = .{ v, -v };
    }
    fn sound(r: *const Player) *const [sig.block]sig.Pair {
        return &r.m.out[0].audio.data[0];
    }
    /// The loudest in so many blocks.
    fn peak(r: *Player, blocks: usize) f32 {
        var top: f32 = 0;
        for (0..blocks) |_| {
            r.run(64);
            for (r.sound()) |x| top = @max(top, @abs(x[0]), @abs(x[1]));
        }
        return top;
    }
    fn at(r: *const Player, name: []const u8) !usize {
        return for (r.p().parameters, 0..) |*x, i| {
            if (std.mem.eql(u8, x.name.text(), name)) break i;
        } else error.NoKnob;
    }
    fn wrote(r: *const Player, kind: Machine.Line.Kind, text: []const u8) bool {
        for (r.pd().lines.items) |*l| if (l.kind == kind and std.mem.find(u8, l.text(), text) != null) return true;
        return false;
    }
};
fn starter(name: []const u8, sort: Plugin.Entry.Sort) !Player {
    if (!Pd.possible) return error.SkipZigTest;
    var buf: [64]u8 = undefined;
    return .init(&.{ .id = .{ .pd = .from(name) }, .name = .from(name), .path = try std.fmt.bufPrint(&buf, "{s}{s}", .{ Pd.own, name }), .sort = sort });
}

test "our own patches play, echo and walk, and say nothing wrong" {
    if (!Pd.possible) return error.SkipZigTest;
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    var all: std.ArrayList(Plugin.Entry) = .empty;
    try Pd.list(arena.allocator(), &all);
    try equal(5, all.items.len);
    for (all.items, [_][]const u8{ "Sea Anemone", "Blowhole", "Fiddler Crab", "Empty Shell", "Rock Pool" }, [_]Plugin.Entry.Sort{ .instrument, .effect, .player, .instrument, .effect }) |*e, name, sort| {
        try same(name, e.name.text());
        try equal(sort, e.sort);
        var r = try Player.init(e);
        defer r.deinit();
        try same(name, r.m.title());
        try equal(sort != .effect, r.pd().hears or sort == .player);
        var top: f32 = 0;
        var played: usize = 0;
        var held: [128]i32 = @splat(0);
        if (sort == .instrument) r.key(true, 57);
        if (sort == .effect) r.feed(0.5);
        for (0..1500) |i| {
            if (i == 8) r.in.count[0] = 0;
            if (i == 700) r.key(false, 57);
            r.run(64);
            // The dry sound of an effect does not count, but where there is nothing else.
            if (i > @as(usize, if (std.mem.eql(u8, name, "Rock Pool")) 2 else 60)) for (r.sound()) |x| {
                try expect(std.math.isFinite(x[0]) and @abs(x[0]) < 2);
                top = @max(top, @abs(x[0]), @abs(x[1]));
            };
            for (r.m.out[1].notes.slice()) |n| {
                held[n.pitch] += if (n.on) 1 else -1;
                played += @intFromBool(n.on);
            }
            if (i % 100 == 0) _ = r.p().watch(r.m);
        }
        for (r.pd().lines.items) |*l| {
            std.debug.print("{s}: {s}\n", .{ name, l.text() });
            return error.Complains;
        }
        if (if (sort == .player) played < 8 else top < 0.03) {
            std.debug.print("{s}: {d} {d}\n", .{ name, played, top });
            return error.TooQuiet;
        }
        if (sort == .player) {
            r.playing = false;
            for (0..200) |_| {
                r.run(64);
                for (r.m.out[1].notes.slice()) |n| held[n.pitch] += if (n.on) 1 else -1;
            }
            for (held) |h| try equal(0, h);
        }
        if (sort != .player) try expect(r.peak(4000) >= 0 and r.peak(200) < 0.02);
    }
}

test "every kind of control in a patch is a knob, with its name, its ends and its place" {
    var d = try Desk.init();
    defer d.deinit();
    try d.write("all.pd",
        \\#X obj 20 20 hsl 128 15 0 10 0 1 one empty WIDE 4 -9 0 11 #fcfcfc #000000 #000000 6350 1;
        \\#X obj 20 60 vsl 15 128 20 20000 1 1 two empty cut_off 0 -9 0 11 #fcfcfc #000000 #000000 0 1;
        \\#X obj 20 200 nbx 5 14 -5 5 0 1 three empty empty 0 -8 0 10 #fcfcfc #000000 #000000 2 256;
        \\#X obj 20 230 tgl 15 0 four empty ON? 17 7 0 10 #fcfcfc #000000 #000000 0 1;
        \\#X obj 20 260 bng 15 250 50 1 five empty HIT 17 7 0 10 #fcfcfc #000000 #000000;
        \\#X obj 20 290 hradio 15 1 1 4 six empty KIND 0 -8 0 10 #fcfcfc #000000 #000000 2;
        \\#X floatatom 20 320 5 0 9 0 COUNT - seven;
        \\#X floatatom 20 350 5 0 0 0 - - -;
        \\#X obj 200 20 r one; #X obj 200 50 r two; #X obj 200 80 r three; #X obj 200 110 r four; #X obj 200 140 r five; #X obj 200 170 r six; #X obj 200 200 r seven;
        \\#X obj 200 225 f; #X obj 240 225 + 1;
        \\#X msg 320 50 0;
        \\#X obj 300 20 print one; #X obj 300 50 print two; #X obj 300 80 print three; #X obj 300 110 print four; #X obj 300 140 print five; #X obj 300 170 print six; #X obj 300 200 print seven;
        \\#X connect 8 0 18 0; #X connect 9 0 19 0; #X connect 10 0 20 0; #X connect 11 0 21 0; #X connect 12 0 22 0; #X connect 13 0 23 0; #X connect 14 0 24 0;
        \\
    );
    var r = try d.module("all.pd");
    defer r.deinit();
    const names = [_][]const u8{ "WIDE", "cut off", "three", "ON?", "HIT", "KIND", "COUNT" };
    const p = r.p();
    try equal(names.len, p.parameters.len);
    for (p.parameters, names) |*x, n| try same(n, x.name.text());
    r.run(64);
    const now = [_]f32{ 5, 20, 2, 0, 0, 2, 0 };
    const to = [_]f32{ 7.5, 2000, -3, 1, 1, 3, 6 };
    for (now, to, 0..) |v, w, i| {
        try near(v, r.pd().value(i), 0.05);
        r.pd().set(i, w);
    }
    r.run(64);
    for (to, 0..) |w, i| try near(w, r.pd().value(i), 0.05);
    r.watch();
    for ([_][]const u8{ "one: 7.5", "two: 2000", "three: -3", "four: 1", "five: bang", "six: 3", "seven: 6" }) |t| if (!r.wrote(.says, t)) {
        std.debug.print("{s}\n", .{t});
        return error.Unheard;
    };
    for (r.pd().lines.items) |*l| try equal(.says, l.kind);
    try expect(p.parameters[1].log and p.parameters[3].steps == 1 and p.parameters[5].steps == 3);
}

/// The time that this thread has had, whatever else goes on.
fn worked() u64 {
    var t: std.c.timespec = undefined;
    _ = std.c.clock_gettime(.THREAD_CPUTIME_ID, &t);
    return @as(u64, @intCast(t.sec)) * std.time.ns_per_s + @as(u64, @intCast(t.nsec));
}
test "a patch that never ends does not hold the sound up" {
    var d = try Desk.init();
    defer d.deinit();
    // While it opens, and then with every block, inside `until` and with messages that are due at once.
    try d.write("until.pd", "#X obj 20 20 loadbang;\n#X obj 20 40 until;\n#X connect 0 0 1 0;\n#X obj 20 60 osc~ 440;\n#X obj 20 80 dac~;\n#X connect 2 0 3 0;\n#X obj 90 20 r playhead;\n#X connect 4 0 1 0;\n");
    try d.write("again.pd", "#X obj 20 20 r playhead;\n#X obj 20 40 bang;\n#X obj 20 60 del 0;\n#X connect 0 0 1 0;\n#X connect 1 0 2 0;\n#X connect 2 0 2 0;\n#X obj 90 60 osc~ 440;\n#X obj 90 80 dac~;\n#X connect 3 0 4 0;\n");
    try d.write("round.pd", "#X obj 20 20 r playhead;\n#X obj 20 40 bang;\n#X obj 20 60 f;\n#X connect 0 0 1 0;\n#X connect 1 0 2 0;\n#X connect 2 0 1 0;\n#X obj 90 60 osc~ 440;\n#X obj 90 80 dac~;\n#X connect 3 0 4 0;\n");
    for ([_][]const u8{ "until.pd", "again.pd", "round.pd" }) |name| {
        var r = try d.module(name);
        defer r.deinit();
        try expect(r.peak(20) > 0.5);
        const began = worked();
        for (0..750) |_| r.run(64);
        const took = worked() - began;
        r.watch();
        // One second of sound.
        if (took > std.time.ns_per_s) {
            std.debug.print("{s}: {d} ms\n", .{ name, took / 1_000_000 });
            return error.TooSlow;
        }
        if (!std.mem.eql(u8, name, "round.pd")) try expect(r.wrote(.wrong, "without an end")) else try expect(r.wrote(.wrong, "stack overflow"));
        try expect(r.peak(20) > 0.5);
    }
}

test "a patch does not touch files or the network before somebody allows it" {
    var d = try Desk.init();
    defer d.deinit();
    try d.tmp.dir.createDirPath(io, "patch");
    try d.tmp.dir.writeFile(io, .{ .sub_path = "victim.txt", .data = "still here" });
    try d.tmp.dir.writeFile(io, .{ .sub_path = "patch/own.txt", .data = "1 2 3;\n" });
    try d.write("patch/bad.pd",
        \\#X obj 20 20 loadbang; #X obj 20 40 t b b b b b b;
        \\#X msg 20 80 symbol ../victim.txt; #X obj 20 100 file delete;
        \\#X msg 120 80 write made.txt; #X obj 120 100 text define words; #A set 1 2 3;
        \\#X msg 220 80 connect 127.0.0.1 9; #X obj 220 100 netsend;
        \\#X msg 320 80 read ../victim.txt; #X obj 320 100 text define others;
        \\#X msg 420 80 read own.txt; #X obj 420 100 text define third;
        \\#X msg 520 80 \; pd quit;
        \\#X connect 0 0 1 0; #X connect 1 0 2 0; #X connect 2 0 3 0; #X connect 1 1 4 0; #X connect 4 0 5 0; #X connect 1 2 6 0; #X connect 6 0 7 0; #X connect 1 3 8 0; #X connect 8 0 9 0; #X connect 1 4 10 0; #X connect 10 0 11 0; #X connect 1 5 12 0;
        \\
    );
    var r = try d.module("patch/bad.pd");
    defer r.deinit();
    r.watch();
    try expect(r.pd().asks());
    try expect(d.there("victim.txt") and !d.there("patch/made.txt"));
    for ([_][]const u8{ "/victim.txt", "It wants to write made.txt", "network" }) |w| try expect(r.wrote(.wants, w));
    try expect(!r.wrote(.wants, "own.txt"));
    // What it read there goes into the song, and nothing else.
    try expect(r.pd().package.find("own.txt") != null and r.pd().package.files.items.len == 2);
    r.pd().allow(true);
    r.watch();
    try expect(!r.pd().asks());
    try expect(!d.there("victim.txt"));
    try expect(d.there("patch/made.txt"));
    // A copy, as an export makes one, may do the same until it is forbidden. A saved song
    // knows nothing about that.
    const state = try r.p().save(alloc);
    defer alloc.free(state);
    for ([_]bool{ true, false }) |on| {
        if (!on) r.pd().allow(false);
        const x = try Pd.openState(alloc, state, "", &r.p().desk);
        defer x.close();
        try equal(on, x.free);
        try equal(!on, x.asks());
    }
}

test "notes, bends and controllers go in, and notes come out" {
    var d = try Desk.init();
    defer d.deinit();
    try d.write("up.pd",
        \\#X obj 20 20 notein; #X obj 20 50 + 12; #X obj 20 80 noteout; #X connect 0 0 1 0; #X connect 1 0 2 0; #X connect 0 1 2 1;
        \\#X obj 120 20 bendin; #X obj 120 50 print bend; #X connect 3 0 4 0;
        \\#X obj 220 20 ctlin 74; #X obj 220 50 print cc; #X connect 5 0 6 0;
        \\#X obj 320 20 touchin; #X obj 320 50 print touch; #X connect 7 0 8 0;
        \\
    );
    var r = try d.module("up.pd");
    defer r.deinit();
    try expect(r.pd().hears);
    r.key(true, 60);
    r.run(64);
    try equal(1, r.m.out[1].notes.count);
    try equal(72, r.m.out[1].notes.slice()[0].pitch);
    try expect(r.m.out[1].notes.slice()[0].on);
    _ = r.notes.turn(.{ .frame = 0, .lane = 0, .number = midi.bend, .value = 1, .pitch = null });
    _ = r.notes.turn(.{ .frame = 0, .lane = 0, .number = 74, .value = 1, .pitch = null });
    _ = r.notes.turn(.{ .frame = 0, .lane = 0, .number = midi.pressure, .value = 0.5, .pitch = null });
    r.run(64);
    r.key(false, 60);
    r.run(64);
    try expect(!r.m.out[1].notes.slice()[0].on);
    r.watch();
    for ([_][]const u8{ "bend: 16383", "cc: 127", "touch: 64" }) |t| try expect(r.wrote(.says, t));
}

test "a patch knows where the song is" {
    var d = try Desk.init();
    defer d.deinit();
    try d.write("time.pd",
        \\#X obj 20 20 r playhead; #X obj 20 50 route bpm playing position; #X obj 20 80 print bpm; #X obj 80 80 print playing; #X connect 0 0 1 0; #X connect 1 0 2 0; #X connect 1 1 3 0;
        \\#X obj 200 20 midirealtimein; #X obj 200 50 sel 248 250 251 252; #X obj 200 80 f; #X obj 240 80 + 1; #X connect 4 0 5 0; #X connect 5 0 6 0; #X connect 6 0 7 0; #X connect 7 0 6 1;
        \\#X obj 200 110 print clock; #X connect 7 0 8 0; #X obj 260 110 print start; #X obj 320 110 print stop; #X connect 5 1 9 0; #X connect 5 3 10 0;
        \\
    );
    var r = try d.module("time.pd");
    defer r.deinit();
    for (0..375) |i| {
        r.run(64);
        if (i % 50 == 0) _ = r.p().watch(r.m);
    }
    r.watch();
    // Half a second at 120 is one quarter.
    var clocks: usize = 0;
    for (r.pd().lines.items) |*l| clocks += @intFromBool(std.mem.startsWith(u8, l.text(), "clock"));
    if (clocks < 24 or clocks > 26) for (r.pd().lines.items) |*l| std.debug.print("{s}\n", .{l.text()});
    try expect(clocks >= 24 and clocks <= 26);
    try expect(r.wrote(.says, "bpm: 120") and r.wrote(.says, "playing: 1") and r.wrote(.says, "start: bang"));
    r.playing = false;
    r.watch();
    try expect(r.wrote(.says, "playing: 0") and r.wrote(.says, "stop: bang"));
}

test "a patch is saved in the song and plays without its files" {
    var d = try Desk.init();
    defer d.deinit();
    try d.write("part.pd", "#X obj 20 20 inlet~;\n#X obj 20 50 *~ 0.5;\n#X obj 20 80 outlet~;\n#X connect 0 0 1 0;\n#X connect 1 0 2 0;\n");
    try d.write("main.pd", "#X obj 20 20 adc~ 1;\n#X obj 20 50 part;\n#X obj 20 80 *~;\n#X obj 20 110 dac~ 1 2;\n#X obj 90 50 hsl 128 15 0 4 0 1 empty empty LOUD 4 -9 0 11 #fcfcfc #000000 #000000 0 1;\n#X connect 0 0 1 0;\n#X connect 1 0 2 0;\n#X connect 2 0 3 0;\n#X connect 2 0 3 1;\n#X connect 4 0 2 1;\n#X obj 200 50 not-there 1 2;\n");
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const m = blk: {
        const path = try std.fs.path.join(alloc, &.{ d.base, "main.pd" });
        defer alloc.free(path);
        break :blk try s.load(0, .{ .plugin = &.{ .id = .{ .pd = .from("main") }, .name = .from("main"), .path = path, .sort = .effect } }, null);
    };
    const p = m.state.plugin;
    p.core.?.pd.set(0, 3);
    const state = try p.save(alloc);
    defer alloc.free(state);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    // An older version says that it is too old, and nothing worse.
    try expect(std.mem.find(u8, text[0..60], "29") != null);
    try d.tmp.dir.deleteFile(io, "main.pd");
    try d.tmp.dir.deleteFile(io, "part.pd");
    const t = try Project.read(alloc, 48000, text);
    defer t.destroy();
    const q = for (t.patch.modules.items) |x| {
        if (x.kind == .plugin) break x.state.plugin;
    } else return error.Lost;
    const x = q.core.?.pd;
    try same("main", q.entry.?.name.text());
    try expect(!x.linked and !q.rejected);
    try near(3, x.value(0), 0.001);
    const again = try q.save(alloc);
    defer alloc.free(again);
    try std.testing.expectEqualSlices(u8, state, again);
    for (&x.desk.input) |*ch| @memset(ch, 0.25);
    for (0..3) |_| try expect(x.run(64));
    try near(0.375, x.desk.output[0][63], 0.0001);
    _ = x.tick();
    const gone = for (x.lines.items) |*l| {
        if (std.mem.eql(u8, l.text(), "There is no not-there 1 2 here. Externals of Pd cannot be loaded.")) break true;
    } else false;
    try expect(gone);
}

test "a patch plays anew as soon as its file is saved, and the knobs stay" {
    var d = try Desk.init();
    defer d.deinit();
    const one = "#X obj 20 20 hsl 128 15 0 1 0 1 a empty A 4 -9 0 11 #fcfcfc #000000 #000000 0 1;\n#X obj 20 60 hsl 128 15 0 1 0 1 b empty B 4 -9 0 11 #fcfcfc #000000 #000000 0 1;\n#X obj 200 20 r b;\n#X obj 200 50 sig~;\n#X obj 200 80 dac~;\n#X connect 2 0 3 0;\n#X connect 3 0 4 0;\n";
    try d.write("live.pd", one);
    var r = try d.module("live.pd");
    defer r.deinit();
    const p = r.p();
    r.run(64);
    p.ask(try r.at("B"), 0.5);
    _ = r.peak(4);
    try near(0.5, r.sound()[63][0], 0.01);
    // Another knob comes in front of the others.
    try d.write("live.pd", "#X obj 20 0 hsl 128 15 0 1 0 1 c empty C 4 -9 0 11 #fcfcfc #000000 #000000 0 1;\n#X obj 20 20 hsl 128 15 0 1 0 1 b empty B 4 -9 0 11 #fcfcfc #000000 #000000 0 1;\n#X obj 200 20 r b;\n#X obj 200 50 sig~;\n#X obj 200 65 *~ -1;\n#X obj 200 80 dac~;\n#X connect 2 0 3 0;\n#X connect 3 0 4 0;\n#X connect 4 0 5 0;\n");
    r.pd().checked = 0;
    r.watch();
    r.watch();
    try same("C", p.parameters[0].name.text());
    try near(0.5, r.pd().value(try r.at("B")), 0.01);
    try near(-0.5, r.sound()[63][0], 0.01);
    // For a moment there is only half a file.
    try d.tmp.dir.deleteFile(io, "live.pd");
    r.pd().checked = 0;
    r.watch();
    try near(-0.5, r.sound()[63][0], 0.01);
    // A snapshot of before the change belongs to another patch, and brings it back.
    const state = try p.save(alloc);
    defer alloc.free(state);
    try d.write("live.pd", one);
    r.pd().checked = 0;
    r.watch();
    r.watch();
    try equal(2, p.parameters.len);
    try same("A", p.parameters[0].name.text());
    // While the file is followed, it says what the patch is.
    r.pd().set(1, 0.25);
    try r.pd().restore(state);
    r.watch();
    try same("A", p.parameters[0].name.text());
    try near(0.5, r.pd().value(1), 0.01);
    r.pd().linked = false;
    try r.pd().restore(state);
    r.watch();
    try same("C", p.parameters[0].name.text());
    try near(0.5, r.pd().value(try r.at("B")), 0.01);
    try expect(!r.pd().linked);
    r.run(64);
    try near(-0.5, r.sound()[63][0], 0.01);
}

test "blocks of any length bring the same sound, one block later" {
    var d = try Desk.init();
    defer d.deinit();
    try d.write("tone.pd", "#X obj 20 20 osc~ 500;\n#X obj 20 50 dac~;\n#X connect 0 0 1 0;\n#X connect 0 0 1 1;\n");
    var a = try d.module("tone.pd");
    defer a.deinit();
    var b = try d.module("tone.pd");
    defer b.deinit();
    var one: [1280]f32 = undefined;
    var two: [1280]f32 = @splat(0);
    for (0..20) |i| {
        a.run(64);
        for (one[i * 64 ..][0..64], a.sound()) |*to, x| to.* = x[0];
    }
    var n: usize = 0;
    var k: usize = 0;
    while (n < two.len) : (k += 1) {
        const long = @min(two.len - n, ([_]usize{ 17, 64, 1, 40, 33 })[k % 5]);
        b.run(long);
        for (two[n..][0..long], b.sound()[0..long]) |*to, x| to.* = x[0];
        n += long;
    }
    try std.testing.expectEqualSlices(f32, one[0 .. 1280 - 64], two[64..]);
}

test "patches come and go in any order while others play, on several threads" {
    var d = try Desk.init();
    defer d.deinit();
    try d.tmp.dir.createDirPath(io, "x");
    try d.tmp.dir.createDirPath(io, "y");
    // The same name stands for something else in the other folder.
    try d.write("x/voice.pd", "#X obj 20 20 inlet~;\n#X obj 20 50 *~ 0.25;\n#X obj 20 80 outlet~;\n#X connect 0 0 1 0;\n#X connect 1 0 2 0;\n");
    try d.write("y/voice.pd", "#X obj 20 20 inlet~;\n#X obj 20 50 *~ -0.5;\n#X obj 20 80 outlet~;\n#X connect 0 0 1 0;\n#X connect 1 0 2 0;\n");
    const main = "#X obj 20 20 sig~ 1;\n#X obj 20 50 voice;\n#X obj 20 80 dac~;\n#X connect 0 0 1 0;\n#X connect 1 0 2 0;\n#X obj 90 20 r playhead;\n#X obj 90 50 list prepend a b c;\n#X obj 90 80 list trim;\n#X connect 3 0 4 0;\n#X connect 4 0 5 0;\n#X obj 200 20 rev3~ 100 80 3000 20;\n";
    try d.write("x/main.pd", main);
    try d.write("y/main.pd", main);
    const Worker = struct {
        d: *Desk,
        seed: u64,
        problem: ?anyerror = null,
        fn go(w: *@This()) void {
            w.all() catch |e| {
                w.problem = e;
            };
        }
        fn all(w: *@This()) !void {
            var random = std.Random.DefaultPrng.init(w.seed);
            var here: [4]?Player = @splat(null);
            defer for (&here) |*h| if (h.*) |*r| r.deinit();
            var side: [4]bool = undefined;
            for (0..120) |_| {
                const i = random.random().uintLessThan(usize, 4);
                if (here[i]) |*r| {
                    if (random.random().uintLessThan(u8, 3) == 0) {
                        r.deinit();
                        here[i] = null;
                        continue;
                    }
                } else {
                    side[i] = random.random().boolean();
                    here[i] = try w.d.module(if (side[i]) "x/main.pd" else "y/main.pd");
                }
                for (&here, side) |*h, s| if (h.*) |*r| {
                    for (0..10) |_| r.run(64);
                    try near(if (s) @as(f32, 0.25) else -0.5, r.sound()[63][0], 0.0001);
                };
            }
        }
    };
    var workers: [4]Worker = undefined;
    var threads: [4]std.Thread = undefined;
    for (&workers, &threads, 1..) |*w, *t, seed| {
        w.* = .{ .d = &d, .seed = seed };
        t.* = try std.Thread.spawn(.{}, Worker.go, .{w});
    }
    for (&threads) |t| t.join();
    for (&workers) |*w| if (w.problem) |e| return e;
}

test "a patch that plays asks the system for no memory, and gives all back when it goes" {
    const before = Machine.Pool.lost.load(.monotonic);
    {
        var r = try starter("Sea Anemone", .instrument);
        defer r.deinit();
        const pool = &r.pd().room.machine.pool;
        const large = pool.large.load(.monotonic);
        for (0..2000) |i| {
            if (i % 40 == 0) r.key(true, @intCast(40 + i / 40));
            if (i % 40 == 30) r.key(false, @intCast(40 + i / 40));
            if (i % 25 == 0) r.pd().set(i % r.p().parameters.len, r.p().parameters[i % r.p().parameters.len].at(0.4));
            r.run(64);
            if (i % 300 == 0) _ = r.p().watch(r.m);
        }
        try equal(0, pool.starved.load(.monotonic));
        try equal(large, pool.large.load(.monotonic));
    }
    // One that makes lists all the time, as patches for notes do.
    var d = try Desk.init();
    defer d.deinit();
    try d.write("lists.pd", "#X obj 20 20 r playhead;\n#X obj 20 50 list prepend 1 2 3 4 5 6 7 8 9 10 11 12;\n#X obj 20 80 list append a b c d e f g;\n#X obj 20 110 list store;\n#X connect 0 0 1 0;\n#X connect 1 0 2 0;\n#X connect 2 0 3 0;\n#X obj 200 20 table far 200000;\n");
    {
        var r = try d.module("lists.pd");
        defer r.deinit();
        const pool = &r.pd().room.machine.pool;
        for (0..100) |_| r.run(64);
        const pieces = pool.pieces.load(.monotonic);
        for (0..3000) |_| r.run(64);
        try equal(0, pool.starved.load(.monotonic));
        try equal(pieces, pool.pieces.load(.monotonic));
    }
    try equal(before, Machine.Pool.lost.load(.monotonic));
}

test "an object that nobody knows may come up again after its patch was closed" {
    var d = try Desk.init();
    defer d.deinit();
    try d.write("odd.pd", "#X obj 20 20 nobodyhasthisone;\n#X obj 20 50 dac~;\n");
    for (0..3) |_| {
        var r = try d.module("odd.pd");
        defer r.deinit();
        r.run(64);
    }
    // The list that Pd looks through belongs to all patches, so it goes with none of them.
    const list = Machine.sys_get_dllextensions();
    try expect(Machine.Pool.ownerOf(@ptrCast(list)) == null);
    var n: usize = 0;
    while (list[n]) |x| : (n += 1) try expect(x[0] == '.');
    try expect(n > 0);
}

test "an audio thread with a small stack is enough for a patch" {
    var r = try starter("Sea Anemone", .instrument);
    defer r.deinit();
    const t = try std.Thread.spawn(.{ .stack_size = 512 * 1024 }, struct {
        fn go(x: *Player) void {
            x.key(true, 60);
            for (0..500) |_| x.run(64);
        }
    }.go, .{&r});
    t.join();
    try expect(r.peak(10) > 0.02);
}

test "a patch that is edited has a file of its own, and no other one is written over" {
    var d = try Desk.init();
    defer d.deinit();
    var r = try starter("Sea Anemone", .instrument);
    defer r.deinit();
    const x = r.pd();
    try equal(.gone, x.origin());
    try d.tmp.dir.createDirPath(io, "Sea Anemone");
    try d.tmp.dir.writeFile(io, .{ .sub_path = "Sea Anemone/Sea Anemone.pd", .data = "#N canvas 0 0 450 300 12;\n#X text 20 20 mine;\n" });
    try x.settleIn(d.base);
    r.watch();
    try expect(x.linked and std.mem.endsWith(u8, x.path, "/Sea Anemone 2/Sea Anemone.pd"));
    try expect(d.there("Sea Anemone 2/anemone-voice.pd"));
    r.key(true, 60);
    try expect(r.peak(40) > 0.02);
    // From the song, it finds the file again as long as nothing else is in there.
    const state = try r.p().save(alloc);
    defer alloc.free(state);
    const y = try Pd.openState(alloc, state, x.path, &r.p().desk);
    defer y.close();
    try equal(.same, y.origin());
    try d.write("Sea Anemone 2/anemone-voice.pd", "#X text 20 20 nothing;\n");
    try equal(.other, y.origin());
    try y.settleIn(d.base);
    try expect(std.mem.endsWith(u8, y.path, "/Sea Anemone 3/Sea Anemone.pd"));
}

test "a patch tells what its boxes are, and shows what they show" {
    var d = try Desk.init();
    defer d.deinit();
    try d.write("voice.pd",
        \\#X obj 10 10 inlet;
        \\#X floatatom 10 40 5 0 0 0 - - - 0;
        \\#X obj 10 70 outlet~;
        \\#X obj 80 40 sig~ 0;
        \\#X connect 0 0 1 0;
        \\#X connect 0 0 3 0;
        \\#X connect 3 0 2 0;
        \\
    );
    try d.write("look.pd",
        \\#X obj 10 10 osc~ 440;
        \\#X obj 10 40 *~ 0.1;
        \\#X obj 10 80 dac~;
        \\#X obj 200 10 hsl 128 15 0 1 0 0 empty empty Loud 0 -9 0 11 #fff #000 #000 0 1;
        \\#X text 200 40 nothing;
        \\#X obj 200 60 crocodile 3;
        \\#X msg 200 90 0.25;
        \\#X symbolatom 200 110 10 0 0 0 - - - 0;
        \\#N canvas 0 0 450 300 in 0;
        \\#X obj 10 10 clone voice 2;
        \\#X obj 10 40 voice;
        \\#X restore 10 200 pd in;
        \\#X floatatom 300 110 5 0 0 0 - - - 0;
        \\#X obj 300 10 bng 15 250 50 0 empty empty Go 0 -9 0 11 #fff #000 #000;
        \\#X obj 300 140 hsl 128 15 0 1 0 0 empty empty More 0 -9 0 11 #fff #000 #000 0 1;
        \\#X connect 0 0 1 0;
        \\#X connect 3 0 1 1;
        \\#X connect 6 0 9 0;
        \\#X connect 5 1 9 0;
        \\
    );
    var r = try d.module("look.pd");
    defer r.deinit();
    const m = r.pd().room.machine;
    const all = try m.look(alloc, &.{});
    defer alloc.free(all);
    try equal(12, all.len);
    try equal(Machine.Seen{ .ins = 2, .outs = 1, .loud_ins = 1, .loud_outs = 1 }, all[0]);
    try equal(2, all[1].ins);
    try equal(3, all[2].loud_ins);
    try equal(m.knobs[all[3].knob.?].parameter.id, r.p().parameters[try r.at("Loud")].id);
    try equal(Machine.Seen{}, all[4]);
    // Pd gives one that it does not know the ends that its cords need.
    try expect(all[5].missing and all[5].outs == 2);
    try expect(!all[6].missing and !all[6].shows);
    try expect(all[9].shows and all[9].knob == null);
    // Nobody looks, so nothing is told.
    r.run(64);
    try expect(m.showing.empty());
    m.looked.store(true, .monotonic);
    const at = m.serial();
    try expect(m.deeds.push(.{ .serial = at, .box = 6, .what = .bang }));
    try expect(m.deeds.push(.{ .serial = at, .box = 7, .what = .{ .word = .{ .len = 4, .bytes = "frog".* ++ @as([36]u8, @splat(0)) } } }));
    try expect(m.deeds.push(.{ .serial = at +% 1, .box = 9, .what = .{ .value = 99 } }));
    for (0..12) |_| r.run(64);
    var number: f32 = 0;
    var word: Machine.Shown = undefined;
    while (m.showing.pop()) |x| {
        try equal(at, x.serial);
        if (x.box == 9) number = x.value;
        if (x.box == 7) word = x;
    }
    try equal(0.25, number);
    try same("frog", word.text());
    // Only what is new is told again.
    for (0..24) |_| r.run(64);
    try expect(m.showing.empty());
    // A cord comes and goes while it plays.
    try expect(r.peak(20) == 0);
    try expect(m.deeds.push(.{ .serial = at, .what = .{ .cord = .{ .on = true, .from = 1, .out = 0, .to = 2, .in = 1 } } }));
    try expect(m.deeds.push(.{ .serial = at, .box = 3, .what = .{ .value = 0.5 } }));
    try near(0.5, r.peak(20), 0.01);
    try expect(m.deeds.push(.{ .serial = at, .what = .{ .cord = .{ .on = false, .from = 1, .out = 0, .to = 2, .in = 1 } } }));
    r.run(64);
    try equal(0, r.peak(20));
    // The first of many stands for them, and so does a patch that is used once.
    for ([_][2]u16{ .{ 8, 0 }, .{ 8, 1 } }) |way| {
        const inner = try m.look(alloc, &way);
        defer alloc.free(inner);
        try equal(4, inner.len);
        try expect(inner[1].shows);
        try expect(m.deeds.push(.{ .serial = m.serial(), .box = 1, .what = .{ .value = 7 } }));
        for (0..12) |_| r.run(64);
        const x = while (m.showing.pop()) |x| {
            if (x.box == 1) break x;
        } else return error.NothingShown;
        try equal(7, x.value);
    }
    for ([_][]const u16{ &.{0}, &.{99}, &.{ 8, 5 }, &.{ 8, 0, 1 } }) |way| try std.testing.expectError(error.NotThere, m.look(alloc, way));
    m.away();
    for (0..12) |_| r.run(64);
    try expect(m.showing.empty());
}
test "a patch is written anew inside of the song, and never in its file" {
    var d = try Desk.init();
    defer d.deinit();
    try d.write("tone.pd", "#X obj 10 10 sig~ 0.25;\n#X obj 10 80 dac~;\n#X obj 200 10 hsl 128 15 0 1 0 0 empty empty Loud 0 -9 0 11 #fff #000 #000 0 1;\n#X connect 0 0 1 0;\n");
    var r = try d.module("tone.pd");
    defer r.deinit();
    try near(0.25, r.peak(20), 0.001);
    const x = r.pd();
    try expect(x.linked);
    x.set(try r.at("Loud"), 0.75);
    r.run(64);
    const before = x.version;
    const head = "#N canvas 0 0 450 300 12;\n";
    const other = head ++ "#X obj 10 10 sig~ 0.5;\n#X obj 10 80 dac~;\n#X obj 200 10 hsl 128 15 0 1 0 0 empty empty Loud 0 -9 0 11 #fff #000 #000 0 1;\n#X connect 0 0 1 0;\n#X connect 0 0 1 1;\n";
    try x.rewrite("tone.pd", other, true);
    try expect(x.version != before and !x.linked and x.latest() != x.room.machine);
    r.watch();
    try expect(x.latest() == x.room.machine);
    try near(0.5, r.peak(20), 0.001);
    try equal(0.75, x.value(try r.at("Loud")));
    // The file is as it was, and no longer matters.
    const text = try d.tmp.dir.readFileAlloc(io, "tone.pd", alloc, .limited(9999));
    defer alloc.free(text);
    try expect(std.mem.find(u8, text, "0.25") != null);
    try equal(.other, x.origin());
    // One that brings nothing down is refused, and the one before goes on.
    try std.testing.expectError(error.PluginMissing, x.rewrite("tone.pd", "", true));
    try near(0.5, r.peak(20), 0.001);
    // What only looks different does not begin anew.
    const m = x.room.machine;
    try x.rewrite("tone.pd", other ++ "#X text 5 5 hello;\n", false);
    r.watch();
    try expect(m == x.room.machine);
    // A song has it, and Undo brings the one before.
    const state = try r.p().save(alloc);
    defer alloc.free(state);
    try expect(std.mem.find(u8, state, "hello") != null);
    try x.rewrite("part.pd", head ++ "#X obj 1 1 outlet~;\n", true);
    r.watch();
    try equal(2, x.package.files.items.len);
    const now = x.version;
    try r.p().take(r.m, &r.p().face(), state);
    try expect(x.version != now);
    try equal(1, x.package.files.items.len);
    try near(0.5, r.peak(20), 0.001);
}
