//! MIDI time code: hours, minutes, seconds and frames, as tape machines and video
//! programs send them. Symbiosis counts in beats, so time becomes a place in the
//! song by the tempos that the song has, also where they change. The hour is not looked at: tapes usually
//! begin at one o'clock, and that is the start of the song.

const std = @import("std");
const Follower = @import("../rack/sync.zig");
const Tempo = @import("../rack/tempo.zig");

const Pulse = Follower.Pulse;

/// Frames in a second, by the two bits that say which. 29.97 is the third.
const rates = [4]f64{ 24, 25, 30000.0 / 1001.0, 30 };
/// Seconds without a quarter frame after which the other side stands.
const patience = 0.1;
/// Ticks of the song.
const sixteenth = Follower.unit * Follower.step;

/// The seconds of a time, without its hour.
fn seconds(kind: u2, minute: u32, second: u32, frame: u32) f64 {
    if (kind != 2) return @as(f64, @floatFromInt(minute * 60 + second)) + @as(f64, @floatFromInt(frame)) / rates[kind];
    // Two numbers are left out in every minute but each tenth one.
    const count = (minute * 60 + second) * 30 + frame -| 2 * (minute - minute / 10);
    return @as(f64, @floatFromInt(count)) / rates[2];
}

/// Makes of time code what a MIDI clock would have said: where to go on, and then
/// 24 ticks in every beat of the song.
pub const Reader = struct {
    pieces: [8]u4 = @splat(0),
    next: u3 = 0,
    /// How many pieces in a row have come in their order.
    run: u32 = 0,
    kind: u2 = 3,
    /// The time of the last quarter frame, and when it came. Known after a whole
    /// set of eight.
    time: ?f64 = null,
    came: u64 = 0,
    rolling: bool = false,
    /// The tempo that the song begins with, fixed while it rolls. Whoever calls keeps the
    /// changes after that fixed as well.
    base: f64 = 120,
    /// The tick of the clock that comes next, counted from the start of the song.
    tick: u64 = 0,

    /// Pulses that came of one message.
    pub const Said = struct {
        items: [6]Pulse = undefined,
        count: usize = 0,
        fn add(s: *Said, p: Pulse) void {
            if (s.count == s.items.len) return;
            s.items[s.count] = p;
            s.count += 1;
        }
        pub fn slice(s: *const Said) []const Pulse {
            return s.items[0..s.count];
        }
    };

    /// The second byte of a quarter-frame message. `second` is how much of the
    /// computer's clock makes a second.
    pub fn quarter(r: *Reader, byte: u7, at: u64, course: Tempo.Course, second: f64) Said {
        var said = Said{};
        const piece: u3 = @intCast(byte >> 4);
        if (piece != r.next) {
            // Something was lost, or it runs backwards, which is not followed.
            r.stop(at, &said);
            r.run = 0;
        }
        r.next = piece +% 1;
        r.pieces[piece] = @truncate(byte);
        r.run +|= 1;
        r.came = at;
        if (r.time) |*t| t.* += 1 / (4 * rates[r.kind]);
        if (piece == 7 and r.run >= 8) {
            r.kind = @intCast(r.pieces[7] >> 1 & 3);
            const p = &r.pieces;
            const minute = @as(u32, p[4]) | @as(u32, p[5] & 3) << 4;
            const sec = @as(u32, p[2]) | @as(u32, p[3] & 3) << 4;
            const frame = @as(u32, p[0]) | @as(u32, p[1] & 1) << 4;
            // The set speaks of the moment of its first piece.
            const now = seconds(r.kind, minute, sec, frame) + 7 / (4 * rates[r.kind]);
            // A jump starts it all over.
            if (r.time) |t| if (@abs(now - t) > 2 / rates[r.kind]) r.stop(at, &said);
            r.time = now;
        }
        const t = r.time orelse return said;
        if (!r.rolling) {
            r.base = course.base;
            // It goes on with the next sixteenth.
            const place: u64 = @intFromFloat(@ceil(course.later(0, t) / sixteenth - 1e-6));
            if (place > std.math.maxInt(u14)) return said;
            r.tick = place * Follower.unit;
            r.rolling = true;
            said.add(.{ .time = at, .what = .place, .place = @intCast(place) });
            said.add(.{ .time = at, .what = .go_on });
        }
        const now_course = Tempo.Course{ .base = r.base, .steps = course.steps };
        while (said.count < said.items.len) {
            const due = now_course.seconds(0, @floatFromInt(r.tick * Follower.step));
            if (due > t + 1e-9) break;
            said.add(.{ .time = at -| @as(u64, @intFromFloat(@max(0, t - due) * second)), .what = .tick });
            r.tick += 1;
        }
        return said;
    }
    fn stop(r: *Reader, at: u64, said: *Said) void {
        r.time = null;
        if (!r.rolling) return;
        r.rolling = false;
        said.add(.{ .time = at, .what = .halt });
    }
    /// Whether no more quarter frames come, so that the other side has stopped.
    pub fn quiet(r: *Reader, at: u64, second: f64) Said {
        var said = Said{};
        if (r.rolling and @as(f64, @floatFromInt(at -| r.came)) > patience * second) {
            r.stop(at, &said);
            r.run = 0;
        }
        return said;
    }
    /// A whole time in one message, which is sent after winding. It says where to
    /// go on from, without going.
    pub fn whole(r: *Reader, message: []const u8, at: u64, course: Tempo.Course) Said {
        var said = Said{};
        if (message.len != 10 or message[1] != 0x7f or message[3] != 1 or message[4] != 1) return said;
        r.stop(at, &said);
        r.run = 0;
        r.next = 0;
        const t = seconds(@intCast(message[5] >> 5 & 3), message[6], message[7], message[8]);
        const place: u64 = @intFromFloat(@round(course.later(0, t) / sixteenth));
        if (place <= std.math.maxInt(u14)) said.add(.{ .time = at, .what = .place, .place = @intCast(place) });
        return said;
    }
};

/// Makes time code of the clock of the song, in 30 frames a second.
pub const Writer = struct {
    /// The quarter frame that comes next, while it rolls.
    next: ?u64 = null,

    pub const kind = 3;
    const fps = 30;

    pub const Quarter = struct { time: u64, byte: u7 };

    /// At a tick of the clock, with the seconds of the song by then and those until the next
    /// one. The quarter frames between the two go into `room`, each with when it is due.
    /// Without seconds the song stands, and so does the time.
    pub fn tick(w: *Writer, seconds_now: ?f64, long: f64, at: u64, second: f64, room: []Quarter) []const Quarter {
        const from = seconds_now orelse {
            w.next = null;
            return room[0..0];
        };
        const to = from + long;
        // It begins with the first piece of a set, and again after a jump.
        const first: u64 = @intFromFloat(@ceil(@max(0, from) * fps * 4 - 1e-6));
        var q = w.next orelse (first + 7) / 8 * 8;
        if (q + 16 < first or q > first + 16) q = (first + 7) / 8 * 8;
        var count: usize = 0;
        while (count < room.len) : (q += 1) {
            const t = @as(f64, @floatFromInt(q)) / (fps * 4);
            if (t >= to - 1e-9) break;
            const piece: u3 = @intCast(q % 8);
            room[count] = .{ .time = at + @as(u64, @intFromFloat(@max(0, t - from) * second)), .byte = byteOf((q - piece) / 4, piece) };
            count += 1;
        }
        w.next = q;
        return room[0..count];
    }
    /// One of the eight pieces of the time of a frame.
    fn byteOf(frame: u64, piece: u3) u7 {
        const f: u32 = @intCast(frame % fps);
        const s: u32 = @intCast(frame / fps % 60);
        const m: u32 = @intCast(frame / fps / 60 % 60);
        const h: u32 = @intCast(frame / fps / 3600 % 24);
        const nibble: u32 = switch (piece) {
            0 => f & 15,
            1 => f >> 4,
            2 => s & 15,
            3 => s >> 4,
            4 => m & 15,
            5 => m >> 4,
            6 => h & 15,
            7 => h >> 4 | kind << 1,
        };
        return @intCast(@as(u32, piece) << 4 | nibble);
    }
};

test "time code that is written is read back as the same beats, also where the tempo changes" {
    const second: f64 = 1_000_000;
    for ([_]Tempo.Course{
        .{ .base = 120 },
        .{ .base = 90, .steps = &.{ .{ .at = 1920, .bpm = 160 }, .{ .at = 5760, .bpm = 70, .ramp = true } } },
    }) |course| {
        var w = Writer{};
        var r = Reader{};
        var room: [16]Writer.Quarter = undefined;
        var ticks: u32 = 0;
        var place: ?u14 = null;
        var first_tick: u64 = 0;
        // Eight beats.
        for (0..192) |k| {
            const from = course.seconds(0, @floatFromInt(k * Follower.step));
            const long = course.seconds(0, @floatFromInt((k + 1) * Follower.step)) - from;
            for (w.tick(from, long, @intFromFloat(1000 + from * second), second, &room)) |q| {
                for (r.quarter(q.byte, q.time, course, second).slice()) |p| switch (p.what) {
                    .place => place = p.place,
                    .tick => {
                        if (ticks == 0) first_tick = r.tick - 1;
                        // Each comes when it would have come from a clock.
                        const due = 1000 + course.seconds(0, @floatFromInt((first_tick + ticks) * Follower.step)) * second;
                        try std.testing.expectApproxEqAbs(due, @as(f64, @floatFromInt(p.time)), 100);
                        ticks += 1;
                    },
                    .go_on => {},
                    else => return error.TestUnexpectedResult,
                };
            }
        }
        // The first set of eight takes two frames, and then it starts on a sixteenth.
        try std.testing.expectEqual(1, place.?);
        try std.testing.expectEqual(6, first_tick);
        try std.testing.expect(ticks > 180);
        // Without more of it, the song stops.
        try std.testing.expectEqual(0, r.quiet(r.came + 1000, second).count);
        try std.testing.expectEqual(.halt, r.quiet(r.came + 200_000, second).slice()[0].what);
        // A whole time says where to go on. The hour does not count.
        const said = r.whole(&.{ 0xf0, 0x7f, 0x7f, 1, 1, 3 << 5 | 1, 0, 2, 0, 0xf7 }, 0, course);
        try std.testing.expectEqual(@as(u14, @intFromFloat(@round(course.later(0, 2) / sixteenth))), said.slice()[0].place);
        // While the song stands no time passes, although the clock may tick.
        try std.testing.expectEqual(0, w.tick(null, 0.02, 0, second, &room).len);
    }
}

test "time code that leaves out numbers counts them" {
    try std.testing.expectApproxEqAbs(600.0, seconds(2, 10, 0, 0), 0.01);
    try std.testing.expectApproxEqAbs(60.06, seconds(2, 1, 0, 2), 0.001);
}
