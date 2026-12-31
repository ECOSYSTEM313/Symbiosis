//! Makes the speech that the talking devices play: our own voice (src/words/voice.zig)
//! says the letters, the digits and the lyrics ahead of time, on a thread of its own,
//! and the engine gets the result.
const std = @import("std");
const words = @import("words");
const Spoken = words.Spoken;
const Recital = words.Recital;
const Voice = words.Voice;
const Session = @import("session.zig");

comptime {
    std.debug.assert(Voice.rate == Spoken.rate);
}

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
    // Without memory the devices stay as they were.
    keep(make(text, sum) catch return);
}
/// Main thread, several times a second. It does not wait.
pub fn tend(s: *Session) void {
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
    samples: std.ArrayList(i16) = .empty,
    low: std.ArrayList(i16) = .empty,

    /// Takes what was said from here on as one clip, and makes its smaller copy.
    fn close(b: *Builder, from: usize) !Spoken.Clip {
        const long = b.samples.items.len - from;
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
        return .{ .from = @intCast(from), .len = @intCast(long) };
    }
    fn say(b: *Builder, all: []const Voice.Word) !Spoken.Clip {
        const from = b.samples.items.len;
        try Voice.say(alloc, all, &b.samples);
        return b.close(from);
    }
};
/// What the text has between a word and the next one.
fn breakAfter(text: []const u8, from: usize, to: usize) Voice.Break {
    var out: Voice.Break = .none;
    for (text[from..to]) |c| switch (c) {
        '?' => return .question,
        '.', '!', ';', ':' => out = .stop,
        ',' => if (out == .none) {
            out = .comma;
        },
        else => {},
    };
    return out;
}

/// The bank of a text, which the caller holds.
pub fn make(text: []const u8, sum: u64) !*Spoken {
    const recital = try alloc.create(Recital);
    defer alloc.destroy(recital);
    recital.* = .{};
    recital.read(text);
    var b = Builder{};
    errdefer b.samples.deinit(alloc);
    errdefer b.low.deinit(alloc);
    var letters: [36]Spoken.Clip = undefined;
    for (&letters, 0..) |*clip, i| {
        const from = b.samples.items.len;
        try Voice.letter(alloc, i, &b.samples);
        clip.* = try b.close(from);
    }
    const list = recital.list();
    const said = try alloc.alloc(Spoken.Clip, list.len);
    errdefer alloc.free(said);
    const marked = try alloc.alloc(Voice.Word, list.len);
    defer alloc.free(marked);
    for (said, marked, list, 0..) |*clip, *m, w, i| {
        const end = if (i + 1 < list.len and list[i + 1].line == w.line) list[i + 1].from else std.mem.findScalarPos(u8, text, w.to, '\n') orelse text.len;
        m.* = .{ .sounds = recital.soundsOf(w), .after = breakAfter(text, w.to, end) };
        clip.* = try b.say(&.{.{ .sounds = m.sounds, .after = if (m.after == .question) .question else .stop }});
    }
    var lines: std.ArrayList(Spoken.Clip) = .empty;
    errdefer lines.deinit(alloc);
    var i: usize = 0;
    while (i < list.len) {
        var k = i;
        while (k + 1 < list.len and list[k + 1].line == list[i].line) k += 1;
        try lines.append(alloc, try b.say(marked[i .. k + 1]));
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
