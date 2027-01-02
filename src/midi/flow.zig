//! What every MIDI device is made of: notes, a clock, and a queue for the
//! notes that are still to come.
const std = @import("std");
const Member = @import("expression.zig").Member;

/// The four parts of a track. The last one is for drums.
pub const lanes = 4;
/// No key ends on the frame on which it begins.
/// Pack the MIDI fields so every rack signal need not grow by a kilobyte.
/// Member and delay remain word-aligned, even when sent to a worker.
pub const Note = packed struct {
    member: Member = .{},
    /// So many frames ago it was really played.
    late: u32 = 0,
    frame: u16,
    on: bool,
    lane: u4,
    pitch: u7,
    velocity: u7,
    drum: bool,
    /// Where in its sound a sampler begins, in percent. Zero leaves it to the knob.
    offset: u8 = 0,
    /// A sampler runs the other way round.
    backwards: bool = false,
    locks: u32 = 0,
};
/// A wheel, a lever or a knob of a keyboard that moved. It is meant for the
/// notes of one lane. Up to 127 the numbers are those of MIDI's controllers.
pub const Turn = struct {
    member: Member = .{},
    frame: u16,
    lane: u4,
    number: u8,
    /// From 0 to 1, and for the pitch bend from -1 to 1.
    value: f32,
    /// Only this key, on keyboards that feel how hard each one is held.
    pitch: ?u7 = null,
    /// As a device sends it. The last byte of a pressure does not count.
    pub fn message(t: *const Turn, fallback: u4) [3]u8 {
        const channel = if (t.member.id == 0) fallback else t.member.channel;
        const v = std.math.clamp(t.value, -1, 1);
        const seven: u8 = @intFromFloat(@round(@max(0, v) * 127));
        return switch (t.number) {
            pressure => if (if (t.member.id == 0) t.pitch else null) |k| .{ 0xa0 | @as(u8, channel), k, seven } else .{ 0xd0 | @as(u8, channel), seven, 0 },
            bend => blk: {
                // From 0 to 16383, with 8192 in the middle.
                const wide: u14 = @intFromFloat(@round(8192 + v * @as(f32, if (v < 0) 8192 else 8191)));
                break :blk .{ 0xe0 | @as(u8, channel), @truncate(wide & 127), @truncate(wide >> 7) };
            },
            else => .{ 0xb0 | @as(u8, channel), t.number, seven },
        };
    }
};
pub const modulation = 1;
pub const pedal = 64;
pub const pressure = 128;
pub const bend = 129;
/// How many numbers there are.
pub const numbers = 130;
/// One block of notes in the order they happen, and of what bends them.
pub const Notes = struct {
    items: [256]Note = undefined,
    count: usize = 0,
    turned: [64]Turn = undefined,
    turns: usize = 0,
    pub fn clear(n: *Notes) void {
        n.count = 0;
        n.turns = 0;
    }
    pub fn push(n: *Notes, note: Note) bool {
        if (n.count == n.items.len) return false;
        n.items[n.count] = note;
        n.count += 1;
        return true;
    }
    pub fn slice(n: *const Notes) []const Note {
        return n.items[0..n.count];
    }
    /// Without room, what is on its way already takes the new value, for the
    /// place where a wheel comes to rest matters most. False if nobody learns it.
    pub fn turn(n: *Notes, t: Turn) bool {
        // The gestures of single notes leave room for the pedal. They are told again
        // when they find none.
        const room = n.turned.len - @as(usize, if (t.member.id != 0) 8 else 0);
        if (n.turns < room) {
            n.turned[n.turns] = t;
            n.turns += 1;
            return true;
        }
        var i = n.turns;
        while (i > 0) {
            i -= 1;
            const old = &n.turned[i];
            if (old.lane != t.lane or old.number != t.number or old.pitch != t.pitch or old.member != t.member) continue;
            old.value = t.value;
            return true;
        }
        return false;
    }
    /// Puts the wheels in the order of time.
    pub fn order(n: *Notes) void {
        std.sort.insertion(Turn, n.turned[0..n.turns], {}, struct {
            fn before(_: void, a: Turn, b: Turn) bool {
                return a.frame < b.frame;
            }
        }.before);
    }
    pub fn moves(n: *const Notes) []const Turn {
        return n.turned[0..n.turns];
    }
};
pub const Param = struct {
    name: []const u8,
    min: i32 = 0,
    max: i32 = 100,
    initial: i32,
    labels: ?[]const []const u8 = null,
    log: bool = false,
};
pub fn knob(name: []const u8, min: i32, max: i32, initial: i32) Param {
    return .{ .name = name, .min = min, .max = max, .initial = initial };
}
pub fn curved(name: []const u8, min: i32, max: i32, initial: i32) Param {
    return .{ .name = name, .min = min, .max = max, .initial = initial, .log = true };
}
pub fn choice(name: []const u8, comptime labels: []const []const u8, initial: i32) Param {
    return .{ .name = name, .max = labels.len - 1, .initial = initial, .labels = labels };
}
/// Settings by name.
pub fn Reader(comptime params: []const Param) type {
    return struct {
        v: []const i32,
        pub fn get(r: @This(), comptime name: []const u8) i32 {
            const i = comptime blk: {
                @setEvalBranchQuota(10000);
                for (params, 0..) |p, i| if (std.mem.eql(u8, p.name, name)) break :blk i;
                @compileError("no setting is called " ++ name);
            };
            return r.v[i];
        }
        pub fn part(r: @This(), comptime name: []const u8) f64 {
            return @as(f64, @floatFromInt(r.get(name))) * 0.01;
        }
        /// Frames of a length that is either a note value or a time.
        pub fn frames(r: @This(), clock: *const Clock, comptime sync: []const u8, comptime ms: []const u8) f64 {
            const k = r.get(sync);
            return if (k == 0) @as(f64, @floatFromInt(r.get(ms))) * clock.rate / 1000 else ticks[@intCast(k - 1)] / clock.step;
        }
    };
}
/// Note values, in ticks of 960 per beat. Append longer values after 1/64
/// to retain the saved indices of RATE, SPAN and SYNC.
pub const ticks = [_]f64{ 3840, 1920, 1440, 1280, 960, 720, 640, 480, 360, 320, 240, 160, 120, 80, 60, 7680, 15360, 30720 };
pub const values = [ticks.len][]const u8{ "1/1", "1/2", "1/4.", "1/2T", "1/4", "1/8.", "1/4T", "1/8", "1/16.", "1/8T", "1/16", "1/16T", "1/32", "1/32T", "1/64", "2/1", "4/1", "8/1" };
/// The same after a word for a time in milliseconds.
pub const or_values = [_][]const u8{"Time"} ++ values;

/// Where the song is as a block begins. Ticks go by even while it stands still.
pub const Clock = struct {
    rate: f64,
    playing: bool = false,
    jump: bool = false,
    /// In ticks, and ticks per frame.
    position: f64 = 0,
    step: f64,
    frames: usize,
    /// Where on the timeline that is, and the chords of the song.
    place: f64 = 0,
    chords: ?*const @import("theory").Harmony = null,
};
pub const Key = struct { lane: u4, pitch: u7, drum: bool = false };
/// A pitch that is moved, or null if there is no such key.
pub fn shift(pitch: u7, by: i32) ?u7 {
    return std.math.cast(u7, @as(i32, pitch) + by);
}
pub const Random = struct {
    state: u32 = 0x2f6e2b1,
    pub fn next(r: *Random) u32 {
        r.state ^= r.state << 13;
        r.state ^= r.state >> 17;
        r.state ^= r.state << 5;
        return r.state;
    }
    pub fn below(r: *Random, n: u32) u32 {
        return @intCast(@as(u64, r.next()) * n >> 32);
    }
    /// With this chance out of a hundred.
    pub fn yes(r: *Random, percent: i32) bool {
        return r.below(100) < percent;
    }
};

/// Sends notes on, now or later, and makes sure that each of them ends.
pub const Flow = struct {
    const Event = struct { at: u64, serial: u32, on: bool, key: Key, velocity: u7, source: u7 = 0 };
    /// Frames since the start, at the beginning of the block.
    now: u64 = 0,
    /// The frame that is being worked on.
    frame: u16 = 0,
    out: *const [1 + lanes]*Notes = undefined,
    /// A heap, the next event first.
    queue: [1024]Event = undefined,
    count: usize = 0,
    serial: u32 = 0,
    /// An end found no place in the queue, so everything ends on the next frame.
    full: bool = false,
    /// How many sources hold each note. Only the last one lets go.
    sounding: [lanes][128]u8 = @splat(@splat(0)),
    since: [lanes][128]u64 = @splat(@splat(0)),
    total: usize = 0,
    /// The key that comes in and makes the notes that go out now, and the one that made
    /// each note that sounds. How hard it is held counts for all of them.
    source: u7 = 0,
    origin: [lanes][128]u7 = @splat(@splat(0)),
    weight: [lanes][128]f32 = @splat(@splat(0)),
    members: [64]Note = undefined,
    member_count: usize = 0,
    pub fn memberIndex(f: *const Flow, lane: u4, member: Member) ?usize {
        for (f.members[0..f.member_count], 0..) |*n, i| if (n.lane == lane and n.member == member) return i;
        return null;
    }
    pub fn memberKey(f: *Flow, event: Note) void {
        var n = event;
        if (n.on) {
            if (f.member_count == f.members.len or f.out[0].count + f.total + 3 > f.out[0].items.len) return;
            f.members[f.member_count] = n;
            f.member_count += 1;
            f.total += 1;
        } else {
            const index = f.memberIndex(n.lane, n.member) orelse return;
            n.pitch = f.members[index].pitch;
            f.member_count -= 1;
            f.members[index] = f.members[f.member_count];
            f.total -= 1;
        }
        _ = f.out[0].push(n);
        _ = f.out[1 + @as(usize, n.lane)].push(n);
    }

    pub fn time(f: *const Flow) u64 {
        return f.now + f.frame;
    }
    fn earlier(a: *const Event, b: *const Event) bool {
        if (a.at != b.at) return a.at < b.at;
        if (a.on != b.on) return !a.on;
        return a.serial < b.serial;
    }
    fn later(f: *Flow, at: u64, on: bool, key: Key, velocity: u7) void {
        var i = f.count;
        if (i == f.queue.len) {
            f.full = f.full or !on;
            return;
        }
        f.queue[i] = .{ .at = at, .serial = f.serial, .on = on, .key = key, .velocity = velocity, .source = f.source };
        f.serial +%= 1;
        f.count += 1;
        while (i > 0) {
            const up = (i - 1) / 2;
            if (!earlier(&f.queue[i], &f.queue[up])) break;
            std.mem.swap(Event, &f.queue[i], &f.queue[up]);
            i = up;
        }
    }
    fn pop(f: *Flow) Event {
        const first = f.queue[0];
        f.count -= 1;
        f.queue[0] = f.queue[f.count];
        var i: usize = 0;
        while (true) {
            var least = i;
            for ([_]usize{ 2 * i + 1, 2 * i + 2 }) |k| if (k < f.count and earlier(&f.queue[k], &f.queue[least])) {
                least = k;
            };
            if (least == i) return first;
            std.mem.swap(Event, &f.queue[i], &f.queue[least]);
            i = least;
        }
    }
    /// Sends what is due on this frame.
    pub fn due(f: *Flow) void {
        if (f.full) f.silence();
        while (f.count > 0 and f.queue[0].at <= f.time()) {
            const e = f.pop();
            f.source = e.source;
            if (e.on) f.press(e.key, e.velocity) else f.lift(e.key);
        }
    }
    /// Whether nothing happens by itself in the next so many frames.
    pub fn quiet(f: *const Flow, frames: usize) bool {
        return !f.full and (f.count == 0 or f.queue[0].at >= f.now + frames);
    }
    fn send(f: *Flow, key: Key, velocity: u7) void {
        const n = Note{ .frame = f.frame, .on = velocity > 0, .lane = key.lane, .pitch = key.pitch, .velocity = velocity, .drum = key.drum };
        _ = f.out[0].push(n);
        _ = f.out[1 + @as(usize, key.lane)].push(n);
    }
    pub fn press(f: *Flow, key: Key, velocity: u7) void {
        const n = &f.sounding[key.lane][key.pitch];
        // There is always room left to end every note that sounds.
        if (f.out[0].count + f.total + 3 > f.out[0].items.len or n.* == 255) return;
        const since = &f.since[key.lane][key.pitch];
        // One beginning on a frame is enough.
        if (n.* > 0 and since.* == f.time()) {
            n.* += 1;
            return;
        }
        if (n.* > 0) f.send(key, 0) else f.total += 1;
        n.* += 1;
        since.* = f.time();
        f.origin[key.lane][key.pitch] = f.source;
        f.send(key, @max(1, velocity));
        const held = f.weight[key.lane][f.source];
        if (held > 0) f.lean(key.lane, key.pitch, held);
    }
    fn lean(f: *Flow, lane: u4, pitch: u7, value: f32) void {
        const t = Turn{ .frame = f.frame, .lane = lane, .number = pressure, .value = value, .pitch = pitch };
        _ = f.out[0].turn(t);
        _ = f.out[1 + @as(usize, lane)].turn(t);
    }
    /// Somebody presses a key that is down. Every note that it made feels that.
    pub fn squeeze(f: *Flow, lane: u4, key: u7, value: f32) void {
        f.weight[lane][key] = value;
        for (&f.sounding[lane], &f.origin[lane], 0..) |n, from, pitch| {
            if (n > 0 and from == key) f.lean(lane, @intCast(pitch), value);
        }
    }
    pub fn lift(f: *Flow, key: Key) void {
        const n = &f.sounding[key.lane][key.pitch];
        if (n.* == 0) return;
        // Whoever listens takes the ends on a frame before the beginnings.
        if (n.* == 1 and f.since[key.lane][key.pitch] == f.time()) return f.later(f.time() + 1, false, key, 0);
        n.* -= 1;
        if (n.* > 0) return;
        f.total -= 1;
        f.send(key, 0);
    }
    /// A whole note, from so many frames from now on.
    pub fn play(f: *Flow, wait: f64, frames: f64, key: Key, velocity: u7) void {
        if (f.count > f.queue.len / 2) return;
        const at = f.time() + whole(wait);
        if (at == f.time()) f.press(key, velocity) else f.later(at, true, key, velocity);
        f.later(at + @max(1, whole(frames)), false, key, 0);
    }
    pub fn start(f: *Flow, wait: f64, key: Key, velocity: u7) void {
        const at = whole(wait);
        // Half the queue stays free for the ends.
        if (at == 0) f.press(key, velocity) else if (f.count <= f.queue.len / 2) f.later(f.time() + at, true, key, velocity);
    }
    pub fn end(f: *Flow, wait: f64, key: Key) void {
        const at = whole(wait);
        if (at == 0) f.lift(key) else f.later(f.time() + at, false, key, 0);
    }
    fn whole(x: f64) u64 {
        return @intFromFloat(@round(std.math.clamp(x, 0, 1e9)));
    }
    /// Ends everything and forgets what was still to come.
    pub fn silence(f: *Flow) void {
        while (f.member_count > 0) {
            var release = f.members[f.member_count - 1];
            release.on = false;
            release.velocity = 0;
            release.frame = f.frame;
            f.memberKey(release);
        }
        f.count = 0;
        f.full = false;
        for (&f.sounding, 0..) |*lane, i| for (lane, 0..) |*n, pitch| if (n.* > 0) {
            n.* = 0;
            f.send(.{ .lane = @intCast(i), .pitch = @intCast(pitch), .drum = i == lanes - 1 }, 0);
        };
        f.total = 0;
    }
};

/// Steps of equal length, on the grid of the song, or from the first key on
/// while the song stands still.
pub const Steps = struct {
    own: f64 = 0,
    last: i64 = 0,
    ran: bool = false,
    length: f64 = 0,
    /// Starts its own clock over.
    pub fn restart(s: *Steps) void {
        s.own = 0;
        s.last = -1;
    }
    /// The number of the step that begins on this frame. Every second one is
    /// late by a share of its length.
    pub fn next(s: *Steps, clock: *const Clock, frame: usize, length: f64, swing: f64) ?i64 {
        const slack = 0.000001;
        const moved = clock.jump and frame == 0 or clock.playing != s.ran or length != s.length;
        s.ran = clock.playing;
        s.length = length;
        const at = if (clock.playing) clock.position + @as(f64, @floatFromInt(frame)) * clock.step else s.own;
        s.own += clock.step;
        var k: i64 = @intFromFloat(@floor((at + slack) / length));
        if (@mod(k, 2) == 1 and at + slack < start(k, length, swing)) k -= 1;
        // After a jump, only a step that begins right here counts.
        if (moved) s.last = if (start(k, length, swing) + slack < at) k else k - 1;
        if (k <= s.last) return null;
        s.last = k;
        return k;
    }
    fn start(k: i64, length: f64, swing: f64) f64 {
        return (@as(f64, @floatFromInt(k)) + if (@mod(k, 2) == 1) swing else 0) * length;
    }
};
