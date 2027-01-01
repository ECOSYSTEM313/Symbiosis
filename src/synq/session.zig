//! A SynQ session: programs on one network share a tempo and a beat, and play and stop if they
//! like. Nobody leads. Whoever changes something last is right, and somebody who is new
//! takes what the others have. A thread of its own talks to the network. The audio
//! thread only passes whole values to it and takes whole values from it, without a lock.
//! There is no code to type and no secret: whoever is on the network can join.
//! The packets are described in README.md.
const std = @import("std");
const net = @import("net.zig");
const Clock = @import("clock.zig");
const Session = @This();
const c = std.c;
const Atomic = std.atomic.Value;
const ms = std.time.ns_per_ms;
const second = std.time.ns_per_s;

/// Where everybody calls out that they are there.
pub const port = 47814;
const magic = "SYNQ\x01";
pub const most_peers = 16;
/// So many of the list may come from one address.
const most_from_one = 4;
const gone = 3 * second;
/// Two who have joined within this time of each other are of one age.
const same_age = 50_000;
const slowest = 20.0;
const fastest = 999.0;
/// Beats and times beyond these are not from a computer that means well.
const far_beat = 1e12;
const far_time = 1 << 60;

/// The beat at a moment, in microseconds of our clock.
pub const Line = struct {
    bpm: f64 = 120,
    beat: f64 = 0,
    at: i64 = 0,
    pub fn beatAt(l: Line, time: i64) f64 {
        return l.beat + @as(f64, @floatFromInt(time - l.at)) * l.bpm / 60e6;
    }
};
pub const Transport = struct { playing: bool = false, at: i64 = 0 };
/// Who changed something last. `born` is by our clock, and only counts for those who
/// have changed nothing yet: of them the one who has been there longest is right.
pub const Stamp = struct {
    rev: u32 = 0,
    author: u64 = 0,
    born: i64 = 0,
    fn over(a: Stamp, b: Stamp) bool {
        if (a.rev != b.rev) return a.rev > b.rev;
        if (a.author == b.author) return false;
        if (a.rev == 0 and @abs(a.born - b.born) > same_age) return a.born < b.born;
        return a.author > b.author;
    }
    fn is(a: Stamp, b: Stamp) bool {
        return a.rev == b.rev and a.author == b.author;
    }
};
/// What the audio thread sees.
pub const State = struct {
    line: Line = .{},
    transport: Transport = .{},
    peers: u32 = 0,
    /// The last change of ours that is in it.
    applied: u32 = 0,
};
/// What the audio thread has changed. Each kind has its number, so that only what is
/// new is done.
const Edit = struct {
    last: u32 = 0,
    tempo: struct { n: u32 = 0, bpm: f64 = 120, at: i64 = 0 } = .{},
    play: struct { n: u32 = 0, transport: Transport = .{} } = .{},
    place: struct { n: u32 = 0, beat: f64 = 0, at: i64 = 0 } = .{},
};

/// One writes, one reads, and neither waits. The reader gets the newest.
fn Mailbox(comptime T: type) type {
    return struct {
        slots: [3]T = @splat(.{}),
        middle: Atomic(u8) = .init(1),
        in: u8 = 0,
        out: u8 = 2,
        const fresh = 4;
        fn put(m: *@This(), value: T) void {
            m.slots[m.in] = value;
            m.in = m.middle.swap(m.in | fresh, .acq_rel) & 3;
        }
        fn take(m: *@This()) ?T {
            if (m.middle.load(.monotonic) & fresh == 0) return null;
            m.out = m.middle.swap(m.out, .acq_rel) & 3;
            return m.slots[m.out];
        }
    };
}

const Peer = struct {
    id: u64,
    to: net.Address,
    clock: Clock = .{},
    heard: u64,
    asked: u64 = 0,
    /// We know its clock and have heard what it has.
    counts: bool = false,
    /// The questions that have no answer yet. An answer may take longer than the time
    /// until the next question.
    open: [32]u64 = @splat(0),
    turn: usize = 0,

    fn ask(p: *Peer, at: u64) void {
        p.asked = at;
        p.open[p.turn] = at;
        p.turn = (p.turn + 1) % p.open.len;
    }
    /// Whether this was asked. Each question has one answer.
    fn answers(p: *Peer, at: u64) bool {
        if (at == 0) return false;
        const i = std.mem.findScalar(u64, &p.open, at) orelse return false;
        p.open[i] = 0;
        return true;
    }
};
pub const Options = struct {
    /// Where to listen for those who call out. Tests take any free port.
    port: u16 = port,
    broadcast: bool = true,
    /// Another place to call, for networks that pass no broadcasts on.
    extra: ?net.Address = null,
};

// What the thread of the network owns. Before it starts and after it ends, the main thread.
id: u64 = 0,
how: Options = .{},
beacon: c.fd_t = -1,
data: c.fd_t = -1,
data_port: u16 = 0,
thread: ?std.Thread = null,
quit: Atomic(bool) = .init(false),
peers: [most_peers]Peer = undefined,
count: usize = 0,
line: Line = .{},
transport: Transport = .{},
tempo_stamp: Stamp = .{},
play_stamp: Stamp = .{},
since: i64 = 0,
done: Edit = .{},
called: u64 = 0,
told: u64 = 0,
/// Something has changed here, so the others hear of it at once.
news: bool = false,

states: Mailbox(State) = .{},
edits: Mailbox(Edit) = .{},

// What the audio thread owns.
mine: State = .{},
edit: Edit = .{},
dirty: bool = false,
/// How many changes the audio thread has made. The main thread reads it.
made: Atomic(u32) = .init(0),

pub fn create(alloc: std.mem.Allocator, bpm: f64) !*Session {
    const j = try alloc.create(Session);
    j.* = .{};
    j.line.bpm = std.math.clamp(bpm, slowest, fastest);
    return j;
}
pub fn destroy(j: *Session, alloc: std.mem.Allocator) void {
    j.stop();
    alloc.destroy(j);
}
fn micros() i64 {
    return @intCast(net.now() / 1000);
}

/// Main thread.
pub fn start(j: *Session, how: Options) !void {
    if (j.thread != null) return;
    j.how = how;
    net.random(std.mem.asBytes(&j.id));
    errdefer j.shut();
    j.beacon = try net.datagrams(how.port, true);
    j.data = try net.datagrams(0, false);
    j.data_port = try net.portOf(j.data);
    j.count = 0;
    j.since = micros();
    j.line.at = j.since;
    j.transport = .{ .at = j.since };
    j.alone();
    j.called = 0;
    j.told = 0;
    j.done = .{ .last = j.made.load(.acquire) };
    j.done.tempo.n = j.done.last;
    j.done.play.n = j.done.last;
    j.done.place.n = j.done.last;
    j.publish();
    j.quit.store(false, .release);
    j.thread = try std.Thread.spawn(.{}, run, .{j});
}
/// Main thread.
pub fn stop(j: *Session) void {
    const t = j.thread orelse return;
    j.quit.store(true, .release);
    t.join();
    j.thread = null;
    var buf: [64]u8 = undefined;
    var w = Writer.init(&buf, .bye, j.id);
    for (j.peers[0..j.count]) |*p| j.post(p.to, w.said());
    j.shut();
    j.count = 0;
}
fn shut(j: *Session) void {
    for ([_]*c.fd_t{ &j.beacon, &j.data }) |fd| {
        if (fd.* >= 0) _ = c.close(fd.*);
        fd.* = -1;
    }
}
/// Who is on their own has nothing to insist on, and takes what the next one has.
fn alone(j: *Session) void {
    j.tempo_stamp = .{ .author = j.id, .born = j.since };
    j.play_stamp = .{ .author = j.id, .born = j.since };
}

// ---- The audio thread.

/// Once at the start of a buffer, before anything is asked.
pub fn capture(j: *Session) void {
    const s = j.states.take() orelse return;
    // What we have just changed stays until the other thread has taken it over.
    if (@as(i32, @bitCast(s.applied -% j.edit.last)) >= 0) j.mine = s else j.mine.peers = s.peers;
}
/// And at the end, if anything was changed.
pub fn commit(j: *Session) void {
    if (!j.dirty) return;
    j.dirty = false;
    j.edits.put(j.edit);
}
fn change(j: *Session) u32 {
    j.edit.last = j.made.load(.monotonic) +% 1;
    j.made.store(j.edit.last, .release);
    j.dirty = true;
    return j.edit.last;
}
pub fn setTempo(j: *Session, bpm: f64, at: i64) void {
    const x = std.math.clamp(bpm, slowest, fastest);
    j.mine.line = .{ .bpm = x, .beat = j.mine.line.beatAt(at), .at = at };
    j.edit.tempo = .{ .n = j.change(), .bpm = x, .at = at };
}
pub fn setPlaying(j: *Session, playing: bool, at: i64) void {
    j.mine.transport = .{ .playing = playing, .at = at };
    j.edit.play = .{ .n = j.change(), .transport = j.mine.transport };
}
/// Puts a beat at a moment. Only somebody who is alone may move the beat.
pub fn place(j: *Session, beat: f64, at: i64) void {
    if (j.mine.peers > 0) return;
    j.mine.line = .{ .bpm = j.mine.line.bpm, .beat = beat, .at = at };
    j.edit.place = .{ .n = j.change(), .beat = beat, .at = at };
}

// ---- The thread of the network.

fn run(j: *Session) void {
    while (!j.quit.load(.acquire)) {
        var fds = [_]c.pollfd{ .{ .fd = j.beacon, .events = c.POLL.IN, .revents = 0 }, .{ .fd = j.data, .events = c.POLL.IN, .revents = 0 } };
        _ = c.poll(&fds, fds.len, 5);
        if (j.edits.take()) |e| j.apply(&e);
        for ([_]c.fd_t{ j.beacon, j.data }) |fd| j.listen(fd);
        j.tick(net.now());
        j.publish();
    }
}
fn newer(a: u32, b: u32) bool {
    return @as(i32, @bitCast(a -% b)) > 0;
}
fn apply(j: *Session, e: *const Edit) void {
    const company = j.peersThatCount() > 0;
    if (newer(e.place.n, j.done.place.n) and !company) j.line = .{ .bpm = j.line.bpm, .beat = e.place.beat, .at = e.place.at };
    if (newer(e.tempo.n, j.done.tempo.n)) {
        j.line = .{ .bpm = e.tempo.bpm, .beat = j.line.beatAt(e.tempo.at), .at = e.tempo.at };
        if (company) j.tempo_stamp = .{ .rev = j.tempo_stamp.rev +| 1, .author = j.id, .born = micros() };
        j.news = true;
    }
    if (newer(e.play.n, j.done.play.n)) {
        j.transport = e.play.transport;
        if (company) j.play_stamp = .{ .rev = j.play_stamp.rev +| 1, .author = j.id, .born = micros() };
        j.news = true;
    }
    j.done = e.*;
}
fn peersThatCount(j: *const Session) u32 {
    var n: u32 = 0;
    for (j.peers[0..j.count]) |*p| n += @intFromBool(p.counts);
    return n;
}
fn publish(j: *Session) void {
    j.states.put(.{ .line = j.line, .transport = j.transport, .peers = j.peersThatCount(), .applied = j.done.last });
}
fn tick(j: *Session, now: u64) void {
    var buf: [128]u8 = undefined;
    if (now -| j.called >= second) {
        j.called = now;
        var w = Writer.init(&buf, .hello, j.id);
        w.int(u16, j.data_port);
        if (j.how.extra) |to| j.post(to, w.said());
        if (j.how.broadcast) net.shout(j.data, j.how.port, w.said());
    }
    const counted = j.peersThatCount();
    var i: usize = 0;
    while (i < j.count) if (now -| j.peers[i].heard > gone) {
        j.drop(i);
    } else {
        i += 1;
    };
    if (counted > 0 and j.peersThatCount() == 0) j.alone();
    for (j.peers[0..j.count]) |*p| {
        // Many questions at first, so that somebody new soon belongs.
        const every: u64 = if (p.clock.ready()) 125 * ms else 20 * ms;
        if (now -| p.asked < every) continue;
        const at = net.now();
        p.ask(at);
        var w = Writer.init(&buf, .ping, j.id);
        w.int(u64, at);
        j.post(p.to, w.said());
    }
    if (j.news or now -| j.told >= 100 * ms) {
        j.news = false;
        j.told = now;
        j.tell(&buf);
    }
}
fn tell(j: *Session, buf: *[128]u8) void {
    var w = Writer.init(buf, .state, j.id);
    const now = micros();
    w.int(u32, j.tempo_stamp.rev);
    w.int(u64, j.tempo_stamp.author);
    w.int(i64, now - j.tempo_stamp.born);
    w.float(j.line.bpm);
    w.float(j.line.beat);
    w.int(i64, j.line.at);
    w.int(u32, j.play_stamp.rev);
    w.int(u64, j.play_stamp.author);
    w.int(i64, now - j.play_stamp.born);
    w.int(u8, @intFromBool(j.transport.playing));
    w.int(i64, j.transport.at);
    for (j.peers[0..j.count]) |*p| j.post(p.to, w.said());
}
fn post(j: *Session, to: net.Address, bytes: []const u8) void {
    net.post(j.data, to, bytes);
}
fn listen(j: *Session, fd: c.fd_t) void {
    // Somebody who shouts does not keep the rest waiting.
    for (0..64) |_| {
        var buf: [256]u8 = undefined;
        var a: c.sockaddr.in = undefined;
        var len: c.socklen_t = @sizeOf(c.sockaddr.in);
        const k = c.recvfrom(fd, &buf, buf.len, 0, @ptrCast(&a), &len);
        if (k < 0) return;
        j.hear(buf[0..@intCast(k)], .from(&a), net.now());
    }
}
fn find(j: *Session, id: u64) ?usize {
    for (j.peers[0..j.count], 0..) |*p, i| if (p.id == id) return i;
    return null;
}
/// Who is known stays at its address, so that a stranger cannot take its place.
fn meet(j: *Session, id: u64, to: net.Address, now: u64) ?*Peer {
    if (j.find(id)) |i| {
        const p = &j.peers[i];
        if (!p.to.at(to.ip)) return null;
        p.heard = now;
        return p;
    }
    if (j.count == j.peers.len) return null;
    var same: usize = 0;
    for (j.peers[0..j.count]) |*p| same += @intFromBool(p.to.at(to.ip));
    if (same >= most_from_one) return null;
    j.peers[j.count] = .{ .id = id, .to = to, .heard = now };
    j.count += 1;
    return &j.peers[j.count - 1];
}
fn drop(j: *Session, i: usize) void {
    j.count -= 1;
    j.peers[i] = j.peers[j.count];
}
fn hear(j: *Session, bytes: []const u8, from: net.Address, now: u64) void {
    var r = Reader{ .bytes = bytes };
    const kind = r.head() orelse return;
    const id = r.int(u64) orelse return;
    if (id == j.id) return;
    switch (kind) {
        .hello => {
            const at = r.int(u16) orelse return;
            if (at != 0) _ = j.meet(id, .{ .ip = from.ip, .port = at }, now);
        },
        .ping => {
            const t0 = r.int(u64) orelse return;
            _ = j.meet(id, from, now) orelse return;
            var buf: [64]u8 = undefined;
            var w = Writer.init(&buf, .pong, j.id);
            w.int(u64, t0);
            w.int(u64, now);
            w.int(u64, net.now());
            j.post(from, w.said());
        },
        .pong => {
            const p = j.meet(id, from, now) orelse return;
            const t0 = r.int(u64) orelse return;
            const t1 = r.int(u64) orelse return;
            const t2 = r.int(u64) orelse return;
            if (t0 > now or !p.answers(t0)) return;
            p.clock.add(t0, t1, t2, now);
        },
        .state => {
            const p = j.meet(id, from, now) orelse return;
            if (p.clock.ready()) j.take(p, &r);
        },
        .bye => if (j.find(id)) |i| if (j.peers[i].to.at(from.ip)) {
            const counted = j.peersThatCount();
            j.drop(i);
            if (counted > 0 and j.peersThatCount() == 0) j.alone();
        },
    }
}
/// What another has, in our time. Null if it cannot be.
fn moment(p: *const Peer, theirs: i64) ?i64 {
    if (theirs < 0 or theirs > far_time / 1000) return null;
    return @intCast(@divFloor(p.clock.signedTime(@intCast(theirs * 1000)), 1000));
}
fn take(j: *Session, p: *Peer, r: *Reader) void {
    const now = micros();
    var tempo: Stamp = .{ .rev = r.int(u32) orelse return, .author = r.int(u64) orelse return };
    const tempo_age = r.int(i64) orelse return;
    const bpm = r.float() orelse return;
    const beat = r.float() orelse return;
    const at = moment(p, r.int(i64) orelse return) orelse return;
    var play: Stamp = .{ .rev = r.int(u32) orelse return, .author = r.int(u64) orelse return };
    const play_age = r.int(i64) orelse return;
    const playing = r.int(u8) orelse return;
    const played = moment(p, r.int(i64) orelse return) orelse return;
    if (!(bpm >= slowest and bpm <= fastest) or !(@abs(beat) <= far_beat)) return;
    if (tempo_age < 0 or tempo_age > far_time or play_age < 0 or play_age > far_time) return;
    tempo.born = now - tempo_age;
    play.born = now - play_age;
    var line = Line{ .bpm = bpm, .beat = beat, .at = at };
    // If the beat was set before this computer booted, advance it to our
    // clock's zero. That preserves phase and gives us a time we can send on.
    if (at < 0) {
        line.beat = line.beatAt(0);
        if (@abs(line.beat) > far_beat) return;
        line.at = 0;
    }
    p.counts = true;
    if (tempo.over(j.tempo_stamp)) {
        j.tempo_stamp = tempo;
        j.line = line;
    } else if (tempo.is(j.tempo_stamp) and p.id < j.id and j.lowest(p.id)) {
        // All of us have the same, and crystals drift. The one with the lowest number
        // is the measure, so that everybody follows the same one.
        j.line = line;
    }
    if (play.over(j.play_stamp)) {
        j.play_stamp = play;
        j.transport = .{ .playing = playing != 0, .at = @max(0, played) };
    }
}
fn lowest(j: *const Session, id: u64) bool {
    for (j.peers[0..j.count]) |*p| if (p.counts and p.id < id) return false;
    return true;
}

// ---- What travels.

const Kind = enum(u8) { hello = 1, ping, pong, state, bye };
const Writer = struct {
    buf: []u8,
    len: usize,
    fn init(buf: []u8, kind: Kind, id: u64) Writer {
        buf[0..magic.len].* = magic.*;
        buf[magic.len] = @backingInt(kind);
        var w = Writer{ .buf = buf, .len = magic.len + 1 };
        w.int(u64, id);
        return w;
    }
    fn int(w: *Writer, comptime T: type, x: T) void {
        std.mem.writeInt(T, w.buf[w.len..][0..@sizeOf(T)], x, .little);
        w.len += @sizeOf(T);
    }
    fn float(w: *Writer, x: f64) void {
        w.int(u64, @bitCast(x));
    }
    fn said(w: *const Writer) []const u8 {
        return w.buf[0..w.len];
    }
};
const Reader = struct {
    bytes: []const u8,
    fn head(r: *Reader) ?Kind {
        if (r.bytes.len <= magic.len or !std.mem.startsWith(u8, r.bytes, magic)) return null;
        const kind = r.bytes[magic.len];
        r.bytes = r.bytes[magic.len + 1 ..];
        return if (kind >= 1 and kind <= 5) @fromBackingInt(kind) else null;
    }
    fn int(r: *Reader, comptime T: type) ?T {
        if (r.bytes.len < @sizeOf(T)) return null;
        const x = std.mem.readInt(T, r.bytes[0..@sizeOf(T)], .little);
        r.bytes = r.bytes[@sizeOf(T)..];
        return x;
    }
    fn float(r: *Reader) ?f64 {
        return @bitCast(r.int(u64) orelse return null);
    }
};

// ---- Tests. Real sockets over the loopback interface, and no broadcasts.

const testing = std.testing;
fn rest(n: u64) void {
    var x = c.timespec{ .sec = 0, .nsec = @intCast(n * ms) };
    _ = c.nanosleep(&x, null);
}
fn until(a: *Session, b: *Session, context: anytype, holds: fn (@TypeOf(context), *Session, *Session) bool) !void {
    for (0..1000) |_| {
        a.capture();
        b.capture();
        if (holds(context, a, b)) return;
        rest(5);
    }
    return error.NeverHappened;
}
fn together(_: void, a: *Session, b: *Session) bool {
    return a.mine.peers == 1 and b.mine.peers == 1;
}
fn both(bpm: f64, a: *Session, b: *Session) bool {
    const at = micros();
    return a.mine.line.bpm == bpm and b.mine.line.bpm == bpm and
        @abs(a.mine.line.beatAt(at) - b.mine.line.beatAt(at)) < 0.01;
}
test "somebody new takes the tempo and beat that are there, either may change them, and both play and stop" {
    const alloc = testing.allocator;
    const a = try Session.create(alloc, 100);
    defer a.destroy(alloc);
    const b = try Session.create(alloc, 150);
    defer b.destroy(alloc);
    try a.start(.{ .port = 0, .broadcast = false });
    rest(120);
    try b.start(.{ .port = 0, .broadcast = false, .extra = .{ .ip = .{ 127, 0, 0, 1 }, .port = try net.portOf(a.beacon) } });
    try until(a, b, {}, together);
    try until(a, b, @as(f64, 100), both);
    b.setTempo(128, micros());
    b.commit();
    try until(a, b, @as(f64, 128), both);
    a.setTempo(90, micros());
    a.commit();
    try until(a, b, @as(f64, 90), both);
    a.setPlaying(true, micros());
    a.commit();
    try until(a, b, {}, struct {
        fn f(_: void, _: *Session, y: *Session) bool {
            return y.mine.transport.playing;
        }
    }.f);
    b.setPlaying(false, micros());
    b.commit();
    try until(a, b, {}, struct {
        fn f(_: void, x: *Session, _: *Session) bool {
            return !x.mine.transport.playing;
        }
    }.f);
    // Who is left behind keeps going, and may move the beat again.
    b.stop();
    for (0..400) |_| {
        a.capture();
        if (a.mine.peers == 0) break;
        rest(5);
    }
    try testing.expectEqual(0, a.mine.peers);
    try testing.expectEqual(90, a.mine.line.bpm);
}
test "the newest change wins, and among those without one the oldest" {
    const old = Stamp{ .author = 1, .born = 0 };
    const young = Stamp{ .author = 2, .born = 1_000_000 };
    try testing.expect(old.over(young) and !young.over(old));
    const changed = Stamp{ .rev = 1, .author = 1, .born = 1_000_000 };
    try testing.expect(changed.over(old) and !old.over(changed));
    const also = Stamp{ .rev = 1, .author = 3, .born = 1_000_000 };
    try testing.expect(also.over(changed) and !changed.over(also));
}
test "the beat keeps its phase when the other computer started playing before ours booted" {
    var j = Session{ .id = 5 };
    const from = net.Address{ .ip = .{ 127, 0, 0, 1 }, .port = 9 };
    const p = j.meet(9, from, second).?;
    // Their clock began 10.125 seconds before ours. Their beat zero was
    // when their clock read 5 seconds, so it predates our own clock.
    const offset = 10 * second + 125 * ms;
    for (0..4) |i| {
        const t = second + i * 20 * ms;
        p.clock.add(t, t + offset, t + offset, t);
    }
    try testing.expect(p.clock.ready());
    var buf: [128]u8 = undefined;
    var w = Writer.init(&buf, .state, 9);
    w.int(u32, 1);
    w.int(u64, 9);
    w.int(i64, 0);
    w.float(120);
    w.float(0);
    w.int(i64, 5_000_000);
    w.int(u32, 1);
    w.int(u64, 9);
    w.int(i64, 0);
    w.int(u8, 1);
    w.int(i64, 5_000_000);
    j.hear(w.said(), from, 2 * second);
    try testing.expect(p.counts and j.transport.playing);
    try testing.expectApproxEqAbs(14.25, j.line.beatAt(2_000_000), 0.00001);
    // Our copy also needs to be a valid reference for the next peer.
    try testing.expect(j.line.at >= 0 and j.transport.at >= 0);
}
test "answers that take longer than the time between two questions still count, once each" {
    var j = Session{ .id = 5 };
    const from = net.Address{ .ip = .{ 127, 0, 0, 1 }, .port = 9 };
    const now = net.now();
    const p = j.meet(9, from, now).?;
    // As on a slow Wi-Fi: a question every 20 ms, and each answer takes 60.
    var asked: [10]u64 = undefined;
    for (&asked, 0..) |*t, i| {
        t.* = now + i * 20 * ms;
        p.ask(t.*);
    }
    const answer = struct {
        fn f(x: *Session, to: net.Address, t0: u64, at: u64) void {
            var buf: [64]u8 = undefined;
            var w = Writer.init(&buf, .pong, 9);
            for ([_]u64{ t0, t0 + 7 * second, t0 + 7 * second }) |v| w.int(u64, v);
            x.hear(w.said(), to, at);
        }
    }.f;
    for (asked[0..3]) |t| answer(&j, from, t, t + 60 * ms);
    // The same one again, one that nobody asked for, and one from the future.
    answer(&j, from, asked[2], asked[2] + 61 * ms);
    answer(&j, from, asked[2] + 1, asked[2] + 62 * ms);
    answer(&j, from, asked[9] + 20 * ms, asked[9]);
    try testing.expectEqual(3, p.clock.count);
    try testing.expect(!p.clock.ready());
    answer(&j, from, asked[3], asked[3] + 60 * ms);
    try testing.expect(p.clock.ready());
    // On average half of the way there and back is what it cannot know.
    try testing.expect(@abs(p.clock.offset - 7 * second + 30 * ms) < ms);
}
test "what is cut short or nonsense changes nothing" {
    var j = Session{ .id = 5 };
    const from = net.Address{ .ip = .{ 127, 0, 0, 1 }, .port = 9 };
    var buf: [128]u8 = undefined;
    for (0..buf.len) |n| {
        net.random(&buf);
        j.hear(buf[0..n], from, 1);
        buf[0..magic.len].* = magic.*;
        if (n > magic.len) buf[magic.len] = @intCast(n % 7);
        j.hear(buf[0..n], from, 1);
    }
    try testing.expectEqual(120, j.line.bpm);
    try testing.expect(j.count <= most_from_one);
}
