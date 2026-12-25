//! A Protein in the rack: what somebody has built, with its text. The main thread
//! translates the text, and the audio thread gets a program that is ready to run. If
//! that ever gives something that is no number, only this module falls silent, or lets
//! the sound through, until its text changes or somebody wakes it.
const std = @import("std");
const protein = @import("protein");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const Relay = @import("score.zig").Relay;
const Program = protein.Program;
const Run = protein.Run;
const Trial = protein.Trial;
const Protein = @This();
pub const Sort = protein.Sort;
pub const knobs = Program.most_knobs;
/// The way of a knob.
pub const full = 1000;

/// A text that never changes. The history and the versions share it.
pub const Text = struct {
    refs: usize = 1,
    alloc: std.mem.Allocator,
    bytes: []const u8,
    pub fn create(alloc: std.mem.Allocator, bytes: []const u8) !*Text {
        const t = try alloc.create(Text);
        errdefer alloc.destroy(t);
        t.* = .{ .alloc = alloc, .bytes = try alloc.dupe(u8, bytes) };
        return t;
    }
    pub fn hold(t: *Text) *Text {
        t.refs += 1;
        return t;
    }
    pub fn release(t: *Text) void {
        t.refs -= 1;
        if (t.refs > 0) return;
        t.alloc.free(t.bytes);
        t.alloc.destroy(t);
    }
};

alloc: std.mem.Allocator,
sort: Sort,
rate: f32,
seed: u32,
/// Main thread: the text that plays, what it is called, and its knobs.
text: *Text,
name: Program.Name,
turns: [knobs]Program.Knob = @splat(.{}),
count: u8 = 0,
/// Their numbers as they stand in the text.
order: [knobs]u8 = @splat(0),
many: u8 = 0,
/// How the last trial went. Null if there was none, for a song that is being opened.
trial: ?Trial = null,
relay: Relay(Run) = .{},
/// The number of the program that plays, so that nobody mistakes a box for another.
version: u32 = 0,
/// Audio thread to main thread: the box that broke, or that everything is fine.
broken: std.atomic.Value(u32) = .init(whole),
/// Main thread: wants everything to begin anew.
wake: std.atomic.Value(bool) = .init(false),
/// Somebody looks at it, so its boxes say how loud they are.
seen: std.atomic.Value(bool) = .init(false),
/// Those levels, which stay valid while the program plays that they belong to.
levels: [Program.most_boxes]std.atomic.Value(u32) = @splat(.init(0)),
/// The box whose sound is drawn, and the last of that, as float bits.
watched: std.atomic.Value(u32) = .init(whole),
scope: [span]std.atomic.Value(u32) = @splat(.init(0)),
/// How many frames were written in all.
written: std.atomic.Value(u32) = .init(0),
pub const span = 2048;
pub const whole = std.math.maxInt(u32);

pub fn sortOf(kind: Module.Kind) ?Sort {
    return switch (kind) {
        .protein_osc => .osc,
        .protein_filter => .filter,
        .protein_effect => .effect,
        .protein_control => .control,
        else => null,
    };
}
pub fn kindOf(sort: Sort) Module.Kind {
    return switch (sort) {
        .osc => .protein_osc,
        .filter => .protein_filter,
        .effect => .protein_effect,
        .control => .protein_control,
    };
}
/// It begins as the plain one of its sort.
pub fn create(alloc: std.mem.Allocator, sort: Sort, rate: f32, seed: u32) !*Protein {
    const p = try alloc.create(Protein);
    errdefer alloc.destroy(p);
    const text = try Text.create(alloc, protein.library.first(sort).text);
    errdefer text.release();
    p.* = .{ .alloc = alloc, .sort = sort, .rate = rate, .seed = seed, .text = text, .name = .{} };
    var fault = Program.Fault{};
    p.start(text, &fault) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        error.Fault, error.OtherSort => unreachable,
    };
    return p;
}
pub fn destroy(p: *Protein) void {
    p.relay.deinit();
    p.text.release();
    p.alloc.destroy(p);
}
/// Translates a text and gives it to the audio thread. The settings stay as they are.
fn start(p: *Protein, text: *Text, fault: *Program.Fault) !void {
    const program = try Program.compile(p.alloc, text.bytes, fault);
    if (program.sort != p.sort) {
        var q = program;
        q.deinit();
        return error.OtherSort;
    }
    p.name = program.title;
    p.turns = program.knobs;
    p.count = program.knob_count;
    p.order = program.order;
    p.many = program.many;
    const r = try Run.create(p.alloc, program, p.rate, p.seed);
    p.version +%= 1;
    p.broken.store(whole, .release);
    p.relay.give(r);
}
/// Main thread: the same text as in a song or at an earlier step, whose settings are
/// known. One that cannot be translated is kept all the same, and nothing plays.
pub fn restore(p: *Protein, text: *Text) !void {
    if (text == p.text) return;
    if (!sameProgram(text.bytes, p.text.bytes)) {
        var fault = Program.Fault{};
        try p.start(text, &fault);
        p.trial = null;
    }
    const old = p.text;
    p.text = text.hold();
    old.release();
}
/// Whether two texts differ at most in where their boxes are.
pub fn sameProgram(a: []const u8, b: []const u8) bool {
    // The numbers of knobs stand behind the text as well.
    var x = std.mem.splitScalar(u8, a[Program.body(a).len..], '\n');
    var y = std.mem.splitScalar(u8, b[Program.body(b).len..], '\n');
    while (true) {
        const one = numbered(&x);
        const two = numbered(&y);
        if (!std.mem.eql(u8, one orelse "", two orelse "")) return false;
        if (one == null) break;
    }
    return std.mem.eql(u8, std.mem.trimEnd(u8, Program.body(a), "\n"), std.mem.trimEnd(u8, Program.body(b), "\n"));
}
fn numbered(lines: *std.mem.SplitIterator(u8, .scalar)) ?[]const u8 {
    while (lines.next()) |line| if (std.mem.startsWith(u8, line, "knob ")) return line;
    return null;
}
/// Main thread: a text that somebody has changed. It only plays if it can be translated
/// and has survived its trial. Knobs that keep their names keep their numbers and their places on their ways.
/// `anew` makes another device of it, which has nothing to do with the last one.
pub fn change(p: *Protein, m: *Module, wanted: []const u8, anew: bool, fault: *Program.Fault, now: ?Trial.Clock) !void {
    {
        // Says what is wrong with it, if something is.
        var q = try Program.compile(p.alloc, wanted, fault);
        defer q.deinit();
        if (q.sort != p.sort) return error.OtherSort;
    }
    const next: protein.Sheet.Kept = if (anew) .{ .text = try p.alloc.dupe(u8, wanted) } else protein.Sheet.keep(p.alloc, p.text.bytes, wanted) catch |e| return if (e == error.OutOfMemory) error.OutOfMemory else error.Fault;
    const bytes = next.text;
    defer p.alloc.free(bytes);
    if (sameProgram(bytes, p.text.bytes)) {
        const text = try Text.create(p.alloc, bytes);
        p.text.release();
        p.text = text;
        return;
    }
    const trial = try Trial.hold(p.alloc, bytes, p.rate, now);
    if (trial.finding == .broken) {
        p.trial = trial;
        return error.Broken;
    }
    const text = try Text.create(p.alloc, bytes);
    errdefer text.release();
    const old = p.turns;
    var values: [knobs]f32 = undefined;
    for (&values, &old, 0..) |*v, *k, i| v.* = k.at(share(m, i));
    try p.start(text, fault);
    p.trial = trial;
    p.text.release();
    p.text = text;
    for (p.turns[0..p.count], next.kept[0..p.count], values[0..p.count], 0..) |*k, had, v, i| m.set(i, positionOf(k, if (had) v else k.start));
}
fn share(m: *const Module, i: usize) f32 {
    return @as(f32, @floatFromInt(m.get(i))) / full;
}
pub fn positionOf(k: *const Program.Knob, v: f32) i32 {
    return @intFromFloat(@round(k.shareOf(v) * full));
}
/// All knobs go to where the text says that they start.
pub fn reset(p: *const Protein, m: *Module) void {
    for (p.turns[0..p.count], 0..) |*k, i| m.set(i, positionOf(k, k.start));
}
/// What a knob is called, or null if there is none.
pub fn knobName(p: *const Protein, i: usize) ?[]const u8 {
    return if (i < p.count and p.turns[i].name.len > 0) p.turns[i].name.text() else null;
}
/// What it says at a place on its way.
pub fn shown(p: *const Protein, i: usize, position: i32, buf: *[16]u8) []const u8 {
    if (p.knobName(i) == null) return "";
    const v = p.turns[i].at(@as(f32, @floatFromInt(position)) / full);
    const size = @abs(v);
    const digits: usize = if (p.turns[i].way == .whole or size >= 1000) 0 else if (size >= 100) 1 else 2;
    return std.fmt.bufPrint(buf, "{d:.[1]}", .{ if (size < 0.005) 0 else v, digits }) catch "";
}
/// The box where the sound broke, if it did.
pub fn failed(p: *const Protein) ?u32 {
    const x = p.broken.load(.acquire);
    return if (x == whole) null else x;
}
/// Main thread: frees what playback is done with.
pub fn collect(p: *Protein) void {
    p.relay.collect();
}

/// Audio thread.
pub fn process(p: *Protein, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    if (from == 0 and p.relay.waiting()) {
        const old = p.relay.take();
        if (old) |o| p.relay.now.?.inherit(o);
        p.relay.release(old);
        for (&p.levels) |*x| x.store(0, .monotonic);
    }
    const r = p.relay.now orelse return p.through(m, in, from, to);
    if (p.broken.load(.monotonic) != whole) {
        if (from > 0 or !p.wake.swap(false, .monotonic)) return p.through(m, in, from, to);
        for (0..r.voices) |v| r.clear(v);
        p.broken.store(whole, .release);
    }
    if (from == 0) {
        var at: [knobs]f32 = @splat(0);
        for (at[0..r.program.knob_count], r.program.knobs[0..r.program.knob_count], 0..) |*v, *k, i| v.* = k.at(m.heard(i) / full);
        r.turn(&at, ctx.frames);
    }
    const song = Run.Song{ .playing = ctx.playing, .beats = ctx.position / 960, .each = ctx.increment / 960 };
    const voices = if (p.sort == .effect) 1 else in.voices;
    const jacks = p.sort.inputs().len;
    for (0..voices) |v| {
        const rests = switch (p.sort) {
            // The end of a note has to be heard before anybody goes to sleep.
            .osc => m.skips(in, v, from, to),
            .filter => in.asleep >> @intCast(v) & 1 != 0,
            .effect, .control => false,
        };
        if (p.sort == .osc) m.gates[v] = in.cvAt(1, v, to - 1) > 0.5;
        if (rests) {
            p.give(m, v, from, to, null);
            continue;
        }
        for (0..jacks) |k| {
            const to_there = r.input(k);
            if (p.sort == .effect) {
                for (from..to) |i| to_there[i] = Module.finite(in.sum(k, i));
            } else for (from..to) |i| {
                to_there[i] = Module.finite(in.get(k, v, i));
            }
        }
        if (!r.go(v, &song, from, to)) {
            p.broken.store(r.culprit(to) orelse 0, .release);
            for (v..voices) |u| p.give(m, u, from, to, null);
            return p.through(m, in, from, to);
        }
        p.give(m, v, from, to, r.output());
        if (v == 0 and to == ctx.frames and p.seen.load(.monotonic)) p.show(r, ctx.frames);
    }
}
fn give(p: *const Protein, m: *Module, v: usize, from: usize, to: usize, out: ?*const [sig.block]sig.Pair) void {
    if (p.sort == .control) {
        for (from..to) |i| m.out[0].cv.data[v][i] = if (out) |x| x[i][0] else 0;
    } else for (from..to) |i| {
        m.out[0].audio.data[v][i] = if (out) |x| x[i] else sig.both(0);
    }
}
/// What happens while nothing plays here: filters and effects let the sound through.
fn through(p: *const Protein, m: *Module, in: *const Module.Inputs, from: usize, to: usize) void {
    const voices = if (p.sort == .effect) 1 else in.voices;
    for (0..voices) |v| switch (p.sort) {
        .osc, .control => p.give(m, v, from, to, null),
        .filter => for (from..to) |i| {
            m.out[0].audio.data[v][i] = in.get(0, v, i);
        },
        .effect => for (from..to) |i| {
            m.out[0].audio.data[v][i] = in.sum(0, i);
        },
    };
}
fn show(p: *Protein, r: *Run, frames: usize) void {
    r.listen(frames);
    for (r.levels, p.levels[0..r.levels.len]) |*a, *b| b.store(a.load(.monotonic), .monotonic);
    const w = p.watched.load(.monotonic);
    const reg = if (w < r.program.boxes.len) r.program.boxes[w].reg else r.program.out;
    const at = p.written.load(.monotonic);
    for (r.registers[reg][0..frames], 0..) |x, i| p.scope[(at +% i) % span].store(@bitCast(x[0]), .monotonic);
    p.written.store(at +% @as(u32, @intCast(frames)), .release);
}
