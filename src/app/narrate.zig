//! Makes the speech that the talking devices play: orator says the letters, the digits
//! and the lyrics ahead of time, on a thread of its own, and the engine gets the result.
//! orator is by others, under the MIT licence, and runs here as it is.
const std = @import("std");
/// Whether this program has orator in it.
const speaks = @import("options").speech;
const words = @import("words");
const Spoken = words.Spoken;
const Recital = words.Recital;
const Session = @import("session.zig");

/// orator's interface for C, which is how it is linked here.
const orator = struct {
    const Engine = opaque {};
    const Params = extern struct { rate: f32 = 1, pitch: f32 = 1, volume: f32 = 1 };
    extern fn orator_open(out: *?*Engine) c_int;
    extern fn orator_close(engine: *Engine) void;
    extern fn orator_synthesize(engine: *Engine, text: [*:0]const u8, params: *const Params, pcm: *?[*]i16, len: *usize) c_int;
    extern fn orator_free_pcm(pcm: [*]i16) void;

    fn open() !*Engine {
        var engine: ?*Engine = null;
        if (orator_open(&engine) != 0) return error.NoVoice;
        return engine.?;
    }
};

/// What is said when a song has no lyrics. The talking toy has the same words.
pub const own_words = "hello music signal tape\necho drum bass light\nspell sound night machine";

const alloc = std.heap.smp_allocator;
/// The newest bank, which several sessions can use: the one that plays and the copies
/// that are exported.
var cache: ?*Spoken = null;
var lock: std.atomic.Value(bool) = .init(false);
var thread: ?std.Thread = null;
var finished: std.atomic.Value(bool) = .init(false);

fn take() void {
    while (lock.swap(true, .acquire)) std.atomic.spinLoopHint();
}
fn give() void {
    lock.store(false, .release);
}
/// The sum of the text that a session wants to hear, or null if nothing in it talks.
fn wanted(s: *const Session) ?u64 {
    for (s.patch.modules.items) |m| {
        if (m.kind == .narrator or m.kind == .utterance) break;
    } else return null;
    return std.hash.Wyhash.hash(2, textOf(s));
}
fn textOf(s: *const Session) []const u8 {
    return if (s.lyrics.on()) s.lyrics.text.items else own_words;
}
/// Hands the cached bank to a session that waits for it.
fn hand(s: *Session, sum: u64) bool {
    if (s.engine.voiced == sum) return true;
    take();
    defer give();
    const bank = cache orelse return false;
    if (bank.sum != sum) return false;
    const h = alloc.create(Spoken.Handle) catch return false;
    h.* = .{ .bank = bank.hold() };
    s.engine.voiced = sum;
    s.engine.voice.give(h);
    return true;
}
fn keep(bank: *Spoken) void {
    take();
    defer give();
    if (cache) |old| old.release();
    cache = bank;
}
fn work(text: []u8, sum: u64) void {
    defer finished.store(true, .release);
    defer alloc.free(text);
    // Without memory, or if orator refuses, the devices stay as they were.
    keep(make(text, sum) catch return);
}
/// Main thread, several times a second. It does not wait.
pub fn tend(s: *Session) void {
    if (!speaks) return;
    if (thread) |t| if (finished.load(.acquire)) {
        t.join();
        thread = null;
    };
    const sum = wanted(s) orelse return;
    if (hand(s, sum) or thread != null) return;
    const text = alloc.dupe(u8, textOf(s)) catch return;
    finished.store(false, .monotonic);
    thread = std.Thread.spawn(.{}, work, .{ text, sum }) catch {
        alloc.free(text);
        return;
    };
}
/// Makes it here and now, for what renders without a window.
pub fn now(s: *Session) void {
    if (!speaks) return;
    const sum = wanted(s) orelse return;
    if (hand(s, sum)) return;
    keep(make(textOf(s), sum) catch return);
    _ = hand(s, sum);
}
/// When the program ends.
pub fn deinit() void {
    if (thread) |t| t.join();
    thread = null;
    take();
    defer give();
    if (cache) |old| old.release();
    cache = null;
}

const Builder = struct {
    engine: *orator.Engine,
    samples: std.ArrayList(i16) = .empty,
    low: std.ArrayList(i16) = .empty,

    fn say(b: *Builder, text: []const u8) !Spoken.Clip {
        var room: [1024]u8 = undefined;
        const n = @min(text.len, room.len - 1);
        @memcpy(room[0..n], text[0..n]);
        room[n] = 0;
        var made: ?[*]i16 = null;
        var count: usize = 0;
        if (orator.orator_synthesize(b.engine, room[0..n :0], &.{}, &made, &count) != 0) return error.NotSaid;
        defer if (made) |x| orator.orator_free_pcm(x);
        const pcm: []const i16 = if (made) |x| x[0..count] else &.{};
        // The silence before and after is cut off, so that it speaks on the beat.
        var first: usize = 0;
        var last: usize = pcm.len;
        while (first < last and @abs(@as(i32, pcm[first])) < 300) first += 1;
        while (last > first and @abs(@as(i32, pcm[last - 1])) < 300) last -= 1;
        first -|= rate_ms * 2;
        last = @min(pcm.len, last + rate_ms * 20);
        const from = b.samples.items.len;
        try b.samples.appendSlice(alloc, pcm[first..last]);
        try b.samples.appendNTimes(alloc, 0, (3 - b.samples.items.len % 3) % 3);
        // Three samples around each are weighed into one of the smaller copy.
        var i = from;
        while (i < b.samples.items.len) : (i += 3) {
            var sum: i32 = 0;
            for ([_]i32{ 1, 2, 3, 2, 1 }, 0..) |part, k| {
                const at = @as(isize, @intCast(i + k)) - 1;
                if (at >= @as(isize, @intCast(from)) and at < b.samples.items.len) sum += part * b.samples.items[@intCast(at)];
            }
            try b.low.append(alloc, @intCast(@divTrunc(sum, 9)));
        }
        return .{ .from = @intCast(from), .len = @intCast(last - first) };
    }
};
const rate_ms = Spoken.rate / 1000;

/// The bank of a text, which the caller holds.
pub fn make(text: []const u8, sum: u64) !*Spoken {
    const recital = try alloc.create(Recital);
    defer alloc.destroy(recital);
    recital.* = .{};
    recital.read(text);
    var b = Builder{ .engine = try orator.open() };
    defer orator.orator_close(b.engine);
    errdefer b.samples.deinit(alloc);
    errdefer b.low.deinit(alloc);
    var letters: [36]Spoken.Clip = undefined;
    for (&letters, "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789") |*clip, c| clip.* = try b.say(&.{c});
    const list = recital.list();
    const said = try alloc.alloc(Spoken.Clip, list.len);
    errdefer alloc.free(said);
    for (said, list) |*clip, w| clip.* = try b.say(text[w.from..w.to]);
    var lines: std.ArrayList(Spoken.Clip) = .empty;
    errdefer lines.deinit(alloc);
    var i: usize = 0;
    while (i < list.len) {
        var k = i;
        while (k + 1 < list.len and list[k + 1].line == list[i].line) k += 1;
        try lines.append(alloc, try b.say(text[list[i].from..list[k].to]));
        i = k + 1;
    }
    const bank = try alloc.create(Spoken);
    errdefer alloc.destroy(bank);
    const samples = try b.samples.toOwnedSlice(alloc);
    errdefer alloc.free(samples);
    const low = try b.low.toOwnedSlice(alloc);
    errdefer alloc.free(low);
    bank.* = .{ .alloc = alloc, .sum = sum, .samples = samples, .low = low, .letters = letters, .words = said, .lines = try lines.toOwnedSlice(alloc) };
    return bank;
}
