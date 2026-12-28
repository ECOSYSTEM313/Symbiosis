//! Keeps the last seconds of a sound in memory, and where the song was meanwhile, so
//! that something can be kept after it was played. An audio track that listens has one,
//! and so does the master. The audio thread writes, and the main thread takes a copy
//! whenever it wants to. Nothing here goes to a file.
const std = @import("std");
const sig = @import("signal.zig");
const Pair = sig.Pair;
const Atomic = std.atomic.Value;
const Retro = @This();
const epsilon = 0.000001;

pub const Kind = enum(u8) {
    /// The song comes to a bar line.
    bar,
    /// It begins, or goes on elsewhere.
    move,
    /// It stops.
    stop,
    /// Something is missing between the frames before and those from here on.
    gap,
};
pub const Mark = struct {
    /// Counted from the first frame that ever came in.
    frame: u64,
    kind: Kind,
    /// The place on the timeline from here on, and the one that it had come to by then.
    /// That is no number if the song stood still.
    tick: f64 = 0,
    was: f64 = std.math.nan(f64),
    /// The ticks of the bar that begins here, if one does.
    bar: u32 = 0,
};
/// Far more than there are bars in a minute. A loop may be shorter than one.
const room = 2048;

alloc: std.mem.Allocator,
rate: f64,
/// Each frame is one word, so that nobody reads half of one.
words: []u64,
/// So many of them are never handed out, for those are the next to be written.
spare: usize,
/// Up to where the audio thread has claimed frames, and up to where they are there.
claimed: Atomic(u64) = .init(0),
written: Atomic(u64) = .init(0),
/// What came before this frame is forgotten.
floor: Atomic(u64) = .init(0),
marks: [room][4]Atomic(u64) = @splat(@splat(.init(0))),
marks_claimed: Atomic(u64) = .init(0),
marked: Atomic(u64) = .init(0),
// Audio thread.
at: u64 = 0,
count: u64 = 0,
expected: ?f64 = null,
playing: bool = false,
/// Where the song has come to, and its next bar line, on the timeline.
place: f64 = 0,
line: i64 = 0,
/// The one that was written down last.
last: i64 = -1,

/// Main thread. All of it is written to once, so that the audio thread never waits for
/// memory.
pub fn init(alloc: std.mem.Allocator, rate: f64, seconds: f64) !*Retro {
    if (!(rate >= 1 and rate <= 384_000 and seconds > 0 and seconds <= 600)) return error.UnsupportedRate;
    const r = try alloc.create(Retro);
    errdefer alloc.destroy(r);
    const spare: usize = @max(sig.block * 4, @as(usize, @intFromFloat(rate / 2)));
    const words = try alloc.alloc(u64, @as(usize, @intFromFloat(@ceil(rate * seconds))) + spare);
    @memset(words, 0);
    r.* = .{ .alloc = alloc, .rate = rate, .words = words, .spare = spare };
    return r;
}
/// Main thread, once nobody writes any more.
pub fn deinit(r: *Retro) void {
    r.alloc.free(r.words);
    r.alloc.destroy(r);
}
pub fn bytesFor(rate: f64, seconds: f64) usize {
    return @intFromFloat(@max(0, rate) * (seconds + 0.5) * @sizeOf(Pair) + @sizeOf(Retro));
}
/// Any thread: from now on it knows nothing of what came in until now.
pub fn forget(r: *Retro) void {
    _ = r.floor.fetchMax(r.written.load(.acquire), .acq_rel);
}

fn mark(r: *Retro, m: Mark) void {
    r.marks_claimed.store(r.count + 1, .release);
    const to = &r.marks[r.count % room];
    to[0].store(m.frame, .release);
    to[1].store(@bitCast(m.tick), .release);
    to[2].store(@bitCast(m.was), .release);
    to[3].store(@as(u64, @backingInt(m.kind)) << 32 | m.bar, .release);
    r.count += 1;
    r.marked.store(r.count, .release);
}
/// Audio thread, once for every block. What comes in lies so many frames behind the song.
pub fn push(r: *Retro, ctx: *const sig.Context, in: []const Pair, late: usize) void {
    if (in.len == 0 or r.rate != ctx.rate) return;
    const now = ctx.performance;
    if (r.expected) |e| if (@abs(now - e) > @max(epsilon, @abs(e) * 1e-12)) {
        // The rack rested for a while, or this was not in it.
        r.mark(.{ .frame = r.at, .kind = .gap });
        r.playing = false;
    };
    r.expected = now + ctx.increment * fl(in.len);
    r.follow(ctx, in.len, late);

    const end = r.at + in.len;
    r.claimed.store(end, .release);
    var i: usize = @intCast(r.at % r.words.len);
    for (in) |x| {
        @atomicStore(u64, &r.words[i], @bitCast(x), .release);
        i += 1;
        if (i == r.words.len) i = 0;
    }
    r.at = end;
    r.written.store(end, .release);
}
/// Writes down where the song is.
fn follow(r: *Retro, ctx: *const sig.Context, frames: usize, late: usize) void {
    const from = r.at + late;
    if (!ctx.playing) {
        if (r.playing) r.mark(.{ .frame = from, .kind = .stop, .was = r.place });
        r.playing = false;
        return;
    }
    const here = ctx.place();
    const next = ctx.meters.ceil(@intFromFloat(@ceil(here - epsilon)));
    if (!r.playing or ctx.jump or ctx.leap) {
        // The first frame after a loop lies up to one frame behind its beginning.
        const bar = ctx.meters.at(@intFromFloat(@floor(here + epsilon)));
        const on = here - fl(bar.start) < ctx.increment + epsilon;
        r.mark(.{
            .frame = from,
            .kind = .move,
            .tick = if (on) fl(bar.start) else here,
            .was = if (r.playing) r.place else std.math.nan(f64),
            .bar = if (on) @intCast(bar.end - bar.start) else 0,
        });
        r.line = if (on) bar.end else next;
        r.last = if (on) bar.start else -1;
    } else if (r.line > next and next != r.last or fl(r.line) < here - 2 * ctx.increment) r.line = next; // Somebody has changed the signature.
    r.playing = true;
    r.place = here + ctx.increment * fl(frames);
    while (fl(r.line) <= r.place + epsilon) {
        const bar = ctx.meters.at(r.line);
        const frame = std.math.clamp(@ceil(ctx.frameOf(fl(r.line + ctx.shift)) - epsilon), 0, fl(frames));
        // Without that, it is only a line that was there when the bar began.
        if (bar.start == r.line) r.mark(.{ .frame = from + @as(u64, @intFromFloat(frame)), .kind = .bar, .tick = fl(r.line), .was = fl(r.line), .bar = @intCast(bar.end - bar.start) });
        r.last = r.line;
        r.line = bar.end;
    }
}

/// A copy of all that is there, which nobody writes to any more.
pub const Past = struct {
    alloc: std.mem.Allocator,
    rate: f64,
    /// The number of the first frame, as in the marks.
    first: u64,
    frames: []Pair,
    marks: []Mark,
    pub fn deinit(p: *Past) void {
        p.alloc.free(p.frames);
        p.alloc.free(p.marks);
    }
};
/// Main thread. The marks can lie a little behind the last frame.
pub fn read(r: *Retro, alloc: std.mem.Allocator) !Past {
    const total = r.marked.load(.acquire);
    const kept: usize = @intCast(@min(total, room - 64));
    const end = r.written.load(.acquire);
    const first = @max(r.floor.load(.acquire), end -| (r.words.len - r.spare));
    const frames = try alloc.alloc(Pair, @intCast(end - first));
    errdefer alloc.free(frames);
    var i: usize = @intCast(first % r.words.len);
    for (frames) |*x| {
        x.* = @bitCast(@atomicLoad(u64, &r.words[i], .acquire));
        i += 1;
        if (i == r.words.len) i = 0;
    }
    var marks: std.ArrayList(Mark) = .empty;
    errdefer marks.deinit(alloc);
    for (0..kept) |k| {
        const from = &r.marks[@intCast((total - kept + k) % room)];
        const word = from[3].load(.acquire);
        const m = Mark{ .frame = from[0].load(.acquire), .tick = @bitCast(from[1].load(.acquire)), .was = @bitCast(from[2].load(.acquire)), .kind = @fromBackingInt(@intCast(word >> 32)), .bar = @truncate(word) };
        if (m.frame >= first) try marks.append(alloc, m);
    }
    if (r.claimed.load(.acquire) - first > r.words.len or r.marks_claimed.load(.acquire) - (total - kept) > room) return error.HistoryOverrun;
    return .{ .alloc = alloc, .rate = r.rate, .first = first, .frames = frames, .marks = try marks.toOwnedSlice(alloc) };
}

/// Where the audio thread finds one, if there is one.
pub const Seat = struct {
    lent: Atomic(?*Retro) = .init(null),
    /// Main thread. Nothing may be there yet.
    pub fn lend(s: *Seat, r: *Retro) void {
        std.debug.assert(s.lent.load(.monotonic) == null);
        s.lent.store(r, .release);
    }
    /// Main thread. The audio thread has it to itself while it writes a block, and this
    /// waits for the rest of that.
    pub fn withdraw(s: *Seat, r: *Retro) void {
        while (s.lent.cmpxchgWeak(r, null, .acquire, .monotonic) != null) std.Thread.yield() catch {};
    }
    /// Audio thread.
    pub fn push(s: *Seat, ctx: *const sig.Context, in: []const Pair, late: usize) void {
        if (s.lent.load(.monotonic) == null) return;
        const r = s.lent.swap(null, .acquire) orelse return;
        r.push(ctx, in, late);
        s.lent.store(r, .release);
    }
    /// Audio thread: another song begins.
    pub fn forget(s: *Seat) void {
        const r = s.lent.swap(null, .acquire) orelse return;
        r.forget();
        s.lent.store(r, .release);
    }
};
fn fl(x: anytype) f64 {
    return @floatFromInt(x);
}

const testing = std.testing;
/// Plays blocks of a song at a rate where a tick is a frame, and counts the frames in
/// the left channel.
const Song = struct {
    r: *Retro,
    ctx: sig.Context = .{ .rate = 960, .tempo = 60, .playing = true, .jump = true, .position = 0, .increment = 1, .frames = 0 },
    n: f32 = 0,
    fn init(seconds: f64) !Song {
        return .{ .r = try Retro.init(testing.allocator, 960, seconds) };
    }
    fn play(s: *Song, frames: usize, late: usize) void {
        var left = frames;
        while (left > 0) {
            const n = @min(left, sig.block);
            var in: [sig.block]Pair = undefined;
            for (in[0..n]) |*x| {
                x.* = .{ s.n, -s.n };
                s.n += 1;
            }
            s.ctx.frames = n;
            s.r.push(&s.ctx, in[0..n], late);
            s.ctx.performance += fl(n) * s.ctx.increment;
            if (s.ctx.playing) s.ctx.position += fl(n) * s.ctx.increment;
            s.ctx.jump = false;
            s.ctx.leap = false;
            left -= n;
        }
    }
};
test "the last seconds stay, with every bar line at its frame" {
    var s = try Song.init(10);
    defer s.r.deinit();
    s.play(100, 0);
    s.play(12_000, 0);
    var p = try s.r.read(testing.allocator);
    defer p.deinit();
    try testing.expectEqual(9600, p.frames.len);
    try testing.expectEqual(2500, p.first);
    for (p.frames, 0..) |x, i| try testing.expectEqual(Pair{ @floatFromInt(2500 + i), -@as(f32, @floatFromInt(2500 + i)) }, x);
    try testing.expectEqual(3, p.marks.len);
    for (p.marks, 1..) |m, i| try testing.expectEqual(Mark{ .frame = i * 3840, .kind = .bar, .tick = fl(i * 3840), .was = fl(i * 3840), .bar = 3840 }, m);
}
test "loops, stops, gaps, lateness and signatures are written down where they are" {
    var s = try Song.init(60);
    defer s.r.deinit();
    var meters = @import("meter.zig"){};
    try meters.set(3840, 1);
    s.ctx.meters = &meters;
    s.play(3840 + 2880, 7);
    // The loop goes back to the first bar.
    s.ctx.leap = true;
    s.ctx.shift = 3840 + 2880;
    s.play(1000, 7);
    s.ctx.playing = false;
    s.play(500, 7);
    // The rack rests for a while.
    s.ctx.performance += 5000;
    s.play(500, 7);
    s.ctx.playing = true;
    s.ctx.jump = true;
    s.ctx.position = 100;
    s.ctx.shift = 0;
    s.play(64, 7);
    var p = try s.r.read(testing.allocator);
    defer p.deinit();
    const want = [_]Mark{
        .{ .frame = 7, .kind = .move, .tick = 0, .bar = 3840 },
        .{ .frame = 3847, .kind = .bar, .tick = 3840, .was = 3840, .bar = 2880 },
        .{ .frame = 6727, .kind = .bar, .tick = 6720, .was = 6720, .bar = 2880 },
        .{ .frame = 6727, .kind = .move, .tick = 0, .was = 6720, .bar = 3840 },
        .{ .frame = 7727, .kind = .stop, .was = 1000 },
        .{ .frame = 8220, .kind = .gap },
        .{ .frame = 8727, .kind = .move, .tick = 100 },
    };
    try testing.expectEqual(want.len, p.marks.len);
    for (want, p.marks) |a, b| {
        try testing.expect(a.frame == b.frame and a.kind == b.kind and a.tick == b.tick and a.bar == b.bar);
        try testing.expect(a.was == b.was or std.math.isNan(a.was) and std.math.isNan(b.was));
    }
}
test "what is forgotten does not come back, and what is new does" {
    var s = try Song.init(10);
    defer s.r.deinit();
    s.play(4000, 0);
    s.r.forget();
    s.play(100, 0);
    var p = try s.r.read(testing.allocator);
    defer p.deinit();
    try testing.expectEqual(100, p.frames.len);
    try testing.expectEqual(4000, p.first);
    try testing.expectEqual(0, p.marks.len);
}
test "bar lines come once each, whatever the tempo and the size of the blocks" {
    for ([_]f64{ 0.04, 0.333333, 0.71, 1.0001, 0.02 * 7 / 3.0 }) |speed| {
        var s = try Song.init(600);
        defer s.r.deinit();
        s.ctx.increment = speed;
        for (0..4000) |i| s.play(1 + i * 7 % 64, 0);
        var p = try s.r.read(testing.allocator);
        defer p.deinit();
        var bar: usize = 0;
        for (p.marks) |m| {
            defer bar += 1;
            try testing.expectEqual(fl(bar * 3840), m.tick);
            try testing.expect(@abs(fl(m.frame) - fl(bar * 3840) / speed) < 1.01);
        }
        try testing.expectEqual(@as(usize, @intFromFloat(s.ctx.position / 3840)) + 1, bar);
    }
}
test "one thread reads and takes it away while another one writes" {
    const alloc = testing.allocator;
    var seat = Seat{};
    var over = Atomic(bool).init(false);
    const t = try std.Thread.spawn(.{}, struct {
        fn run(to: *Seat, end: *Atomic(bool)) void {
            var ctx = sig.Context{ .rate = 4000, .tempo = 60, .playing = true, .jump = true, .position = 0, .increment = 1, .frames = 64 };
            var n: f32 = 0;
            while (!end.load(.monotonic)) {
                var in: [64]Pair = undefined;
                for (&in) |*x| {
                    x.* = .{ n, n };
                    n = if (n > 1_000_000) 0 else n + 1;
                }
                to.push(&ctx, &in, 0);
                ctx.performance += 64;
                ctx.position += 64;
                ctx.jump = false;
            }
        }
    }.run, .{ &seat, &over });
    defer t.join();
    defer over.store(true, .monotonic);
    for (0..20) |_| {
        const r = try Retro.init(alloc, 4000, 2);
        defer r.deinit();
        seat.lend(r);
        defer seat.withdraw(r);
        for (0..50) |_| {
            var p = r.read(alloc) catch |e| {
                try testing.expectEqual(error.HistoryOverrun, e);
                continue;
            };
            defer p.deinit();
            for (p.frames, 0..) |x, i| {
                try testing.expectEqual(x[0], x[1]);
                if (i > 0 and x[0] != 0) try testing.expectEqual(p.frames[i - 1][0] + 1, x[0]);
            }
        }
    }
}
