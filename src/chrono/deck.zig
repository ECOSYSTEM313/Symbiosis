//! The performance deck: eighteen pads that change what plays while they are
//! held, and a take that remembers when they were. A press belongs to whole
//! steps, so the audio thread, a recorded take and an export all apply it at
//! the same places. `stage.zig` says what each pad does to a lane.
const std = @import("std");
const Wide = @import("wide").Value;
const music = @import("chrono");
const controls = @import("controls.zig");
const Deck = @This();

pub fn bit(pad: Pad) u32 {
    return @as(u32, 1) << @backingInt(pad);
}
/// Saved and automated by number. Append only.
pub const Pad = enum(u5) { temp, fill, hats, roll, hold, drop, half, double, reverse, mirror, down, up, dense, thin, gate, accent, push, drift };
pub const count = @typeInfo(Pad).@"enum".field_names.len;
pub const Grid = enum(u2) {
    step,
    eighth,
    beat,
    bar,
    pub fn steps(self: Grid) i64 {
        return ([_]i64{ 1, 2, 4, 16 })[@backingInt(self)];
    }
};
pub const Scope = enum(u2) { all, lane, drums, synths };
pub const lengths = [5]u16{ 1, 2, 4, 8, 16 };
pub const everyone: u16 = 0xffff;

/// One press on the take. The start counts steps from the top of the take,
/// and a press can run over its end into the top again. Pad zero is Temp,
/// which has no press of its own. There it is a knob that rests on one value:
/// `lanes` holds the number of the control and `amount` the value.
pub const Gesture = packed struct(u64) {
    lanes: u16 = everyone,
    start: u8 = 0,
    len: u9 = 1,
    pad: u5 = 1,
    amount: u7 = 0,
    reserved: u19 = 0,

    fn valid(g: Gesture, total: i64) bool {
        if (g.reserved != 0 or g.start >= total or g.len == 0 or g.len > total) return false;
        if (g.pad == 0) return controls.recorded(g.lanes) and g.amount <= controls.specs[g.lanes].max;
        return g.pad < count and g.amount <= 100 and g.lanes != 0;
    }
    pub fn covers(g: Gesture, pos: i64, total: i64) bool {
        return @mod(pos - g.start, total) < g.len;
    }
};
pub const max_gestures = 240;

grid: Grid = .step,
scope: Scope = .all,
/// Bars of the take, as an index into `lengths`.
length: u3 = 2,
on: bool = false,
amounts: [count]u7 = defaults,
used: u8 = 0,
gestures: [max_gestures]Gesture = @splat(.{}),

/// Temp, Fill, Hats, Roll, Hold, Drop, then Half to Mirror, the octaves,
/// Dense, Thin, Gate, Accent, Push and Drift.
const defaults = [count]u7{ 0, 70, 0, 40, 40, 0, 0, 0, 0, 0, 0, 0, 40, 50, 80, 60, 60, 35 };

pub fn steps(self: *const Deck) i64 {
    return @as(i64, lengths[self.length]) * 16;
}
pub fn list(self: *const Deck) []const Gesture {
    return self.gestures[0..self.used];
}
pub fn plays(self: *const Deck) bool {
    return self.on and self.used > 0;
}
pub fn amountOf(self: *const Deck, pad: Pad) u7 {
    return self.amounts[@backingInt(pad)];
}

pub const Edit = union(enum) {
    grid: i8,
    scope: i8,
    length: i8,
    play,
    /// A press that has just ended. The first one of a pass opens an undo step.
    record: struct { gesture: Gesture, first: bool = false },
    erase: u8,
    clear: ?Pad,
    amount: struct { pad: Pad, value: u7 },
};
pub fn edit(self: *Deck, e: Edit) void {
    switch (e) {
        .grid => |d| self.grid = @fromBackingInt(@intCast(@mod(@as(i8, @backingInt(self.grid)) + d, 4))),
        .scope => |d| self.scope = @fromBackingInt(@intCast(@mod(@as(i8, @backingInt(self.scope)) + d, 4))),
        .length => |d| {
            self.length = @intCast(@mod(@as(i8, self.length) + d, @as(i8, lengths.len)));
            // What no longer fits is dropped, like tape that was cut off.
            var n: usize = 0;
            const total = self.steps();
            for (self.gestures[0..self.used]) |g| {
                if (g.start >= total) continue;
                self.gestures[n] = g;
                self.gestures[n].len = @intCast(@min(g.len, total));
                n += 1;
            }
            self.trim(n);
        },
        .play => self.on = !self.on and self.used > 0,
        .record => |r| self.add(r.gesture),
        .erase => |i| if (i < self.used) {
            std.mem.copyForwards(Gesture, self.gestures[i .. self.used - 1], self.gestures[i + 1 .. self.used]);
            self.trim(self.used - 1);
        },
        .clear => |pad| {
            var n: usize = 0;
            if (pad) |which| for (self.gestures[0..self.used]) |g| {
                if (g.pad == @backingInt(which)) continue;
                self.gestures[n] = g;
                n += 1;
            };
            self.trim(n);
        },
        .amount => |v| self.amounts[@backingInt(v.pad)] = @min(100, v.value),
    }
}
fn trim(self: *Deck, n: usize) void {
    @memset(self.gestures[n..self.used], .{});
    self.used = @intCast(n);
    if (n == 0) self.on = false;
}
/// A new press replaces older ones of the same pad that it touches. A full
/// take lets go of its oldest.
fn add(self: *Deck, raw: Gesture) void {
    const total = self.steps();
    var g = raw;
    g.reserved = 0;
    g.start = @intCast(@mod(@as(i64, g.start), total));
    g.len = @intCast(std.math.clamp(g.len, 1, total));
    if (!g.valid(total)) return;
    if (g.pad == 0) return self.trace(g);
    var n: usize = 0;
    for (self.gestures[0..self.used]) |old| {
        if (old.pad == g.pad and old.lanes & g.lanes != 0 and (old.covers(g.start, total) or g.covers(old.start, total))) continue;
        self.gestures[n] = old;
        n += 1;
    }
    if (n == max_gestures) {
        // A moment of a knob is easier to miss than a pad.
        const oldest = for (self.gestures[0..n], 0..) |old, i| {
            if (old.pad == 0) break i;
        } else 0;
        std.mem.copyForwards(Gesture, self.gestures[oldest .. n - 1], self.gestures[oldest + 1 .. n]);
        n -= 1;
    }
    self.gestures[n] = g;
    @memset(self.gestures[n + 1 .. @max(n + 1, self.used)], .{});
    self.used = @intCast(n + 1);
    self.on = true;
}

/// A knob covers what it did at the same steps before, and no more. Its
/// whole line is drawn again, so equal values always join up.
fn trace(self: *Deck, g: Gesture) void {
    const total: usize = @intCast(self.steps());
    var line: [256]?u7 = @splat(null);
    var n: usize = 0;
    for (self.gestures[0..self.used]) |old| {
        if (old.pad == 0 and old.lanes == g.lanes) {
            for (0..old.len) |i| line[(old.start + i) % total] = old.amount;
            continue;
        }
        self.gestures[n] = old;
        n += 1;
    }
    for (0..g.len) |i| line[(g.start + i) % total] = g.amount;
    // A sweep that needs more room than there is moves in larger steps.
    var grain: usize = 1;
    while (grain < total and pieces(line[0..total]) > max_gestures - n) {
        grain *= 2;
        var from: usize = 0;
        while (from < total) : (from += grain) {
            const window = line[from..@min(total, from + grain)];
            const value = for (window) |v| {
                if (v != null) break v;
            } else continue;
            for (window) |*v| if (v.* != null) {
                v.* = value;
            };
        }
    }
    const before = self.used;
    var at: usize = 0;
    while (at < total) {
        const value = line[at] orelse {
            at += 1;
            continue;
        };
        const start = at;
        while (at < total and line[at] == value) at += 1;
        if (n == max_gestures) {
            std.mem.copyForwards(Gesture, self.gestures[0 .. n - 1], self.gestures[1..n]);
            n -= 1;
        }
        self.gestures[n] = .{ .pad = 0, .lanes = g.lanes, .start = @intCast(start), .len = @intCast(at - start), .amount = value };
        n += 1;
    }
    @memset(self.gestures[n..@max(n, before)], .{});
    self.used = @intCast(n);
    self.on = true;
}
fn pieces(line: []const ?u7) usize {
    var n: usize = 0;
    for (line, 0..) |v, i| n += @intFromBool(v != null and (i == 0 or line[i - 1] != v));
    return n;
}
/// Whether the take moves any knob.
pub fn knobs(self: *const Deck) bool {
    for (self.list()) |g| if (g.pad == 0) return true;
    return false;
}
/// Set the controls the take moves at a step. Fingers win over it, so a
/// control that is being turned right now is left alone.
pub fn turn(self: *const Deck, s: *music.Settings, index: i64, hot: u128) void {
    const total = self.steps();
    const pos = @mod(index, total);
    for (self.list()) |g| {
        if (g.pad != 0 or hot >> @intCast(g.lanes) & 1 != 0 or !g.covers(pos, total)) continue;
        controls.assign(s, g.lanes, g.amount);
    }
}

pub const head = 3 + count;
pub const max_size = head + max_gestures * 8;
pub fn encode(self: *const Deck, bytes: []u8) usize {
    bytes[0] = @as(u8, @backingInt(self.grid)) | @as(u8, @backingInt(self.scope)) << 2 | @as(u8, @intFromBool(self.on)) << 4;
    bytes[1] = self.length;
    bytes[2] = self.used;
    for (self.amounts, bytes[3..head]) |a, *byte| byte.* = a;
    for (self.list(), 0..) |g, i| std.mem.writeInt(u64, bytes[head + i * 8 ..][0..8], @bitCast(g), .little);
    return head + @as(usize, self.used) * 8;
}
/// Reads one deck and says how long it was.
pub fn decode(self: *Deck, bytes: []const u8) ?usize {
    if (bytes.len < head or bytes[0] > 31 or bytes[1] >= lengths.len or bytes[2] > max_gestures) return null;
    self.* = .{ .grid = @fromBackingInt(@as(u2, @truncate(bytes[0]))), .scope = @fromBackingInt(@as(u2, @truncate(bytes[0] >> 2))), .on = bytes[0] & 16 != 0, .length = @intCast(bytes[1]), .used = bytes[2] };
    if (self.on and self.used == 0) return null;
    for (&self.amounts, bytes[3..head]) |*a, byte| {
        if (byte > 100) return null;
        a.* = @intCast(byte);
    }
    const len = head + @as(usize, self.used) * 8;
    if (bytes.len < len) return null;
    for (self.gestures[0..self.used], 0..) |*g, i| {
        g.* = @bitCast(std.mem.readInt(u64, bytes[head + i * 8 ..][0..8], .little));
        if (!g.valid(self.steps())) return null;
    }
    return len;
}

/// What the editor asks for. The count tells a quick tap from no tap at all,
/// even when both its ends fall between two steps.
pub const Press = packed struct(u32) { on: bool = false, serial: u7 = 0, lanes: u16 = everyone, reserved: u8 = 0 };
/// A pad that is down, as the audio thread and the editor see it.
pub const Held = packed struct(u64) { on: bool = false, lanes: u16 = 0, start: i47 = 0 };
/// One pad at work. `all` says that it was pressed for every lane at once.
pub const Cue = struct { start: i64, amount: u7, all: bool };
/// Every pad that acts on one lane at one step.
pub const Cues = struct {
    mask: u32 = 0,
    all: [count]Cue = undefined,

    pub fn get(self: *const Cues, pad: Pad) ?Cue {
        return if (self.mask & bit(pad) != 0) self.all[@backingInt(pad)] else null;
    }
    fn put(self: *Cues, i: usize, cue: Cue) void {
        self.mask |= @as(u32, 1) << @intCast(i);
        self.all[i] = cue;
    }
};

/// Everything that decides which pads act where. Steps count as the host
/// counts them. The shift leads from there to the place in the song.
pub const Running = struct {
    held: [count]Held = @splat(.{}),
    take: ?*const Deck = null,
    amounts: *const [count]u7 = &defaults,
    shift: i64 = 0,

    pub fn idle(self: *const Running) bool {
        if (self.take != null) return false;
        for (self.held) |h| if (h.on) return false;
        return true;
    }
    pub fn cues(self: *const Running, lane: usize, index: i64) Cues {
        var out = Cues{};
        const mine = @as(u16, 1) << @intCast(lane);
        if (self.take) |take| {
            const total = take.steps();
            const pos = @mod(index + self.shift, total);
            for (take.list()) |g| {
                if (g.pad == 0 or g.lanes & mine == 0 or !g.covers(pos, total)) continue;
                out.put(g.pad, .{ .start = index - @mod(pos - g.start, total), .amount = g.amount, .all = g.lanes == everyone });
            }
        }
        // Fingers win over the take.
        for (self.held, 0..) |h, i| {
            if (!h.on or h.lanes & mine == 0 or h.start > index) continue;
            out.put(i, .{ .start = h.start, .amount = self.amounts[i], .all = h.lanes == everyone });
        }
        // Half and Double are one switch. The later one counts.
        if (out.get(.half)) |half| if (out.get(.double)) |double| {
            out.mask &= ~bit(if (double.start >= half.start) .half else .double);
        };
        return out;
    }
};

/// Finished presses on their way from the audio thread to the editor.
pub const Tape = struct {
    const capacity = 512;
    items: [capacity]Wide(u64) = @splat(.init(0)),
    wrote: std.atomic.Value(u32) = .init(0),
    read: std.atomic.Value(u32) = .init(0),

    fn push(self: *Tape, g: Gesture) void {
        const at = self.wrote.load(.monotonic);
        if (at -% self.read.load(.acquire) >= capacity) return;
        self.items[at % capacity].store(@bitCast(g), .monotonic);
        self.wrote.store(at +% 1, .release);
    }
    pub fn pop(self: *Tape) ?Gesture {
        const at = self.read.load(.monotonic);
        if (at == self.wrote.load(.acquire)) return null;
        const g: Gesture = @bitCast(self.items[at % capacity].load(.monotonic));
        self.read.store(at +% 1, .release);
        return g;
    }
};

/// The audio thread's side of the pads.
pub const Hands = struct {
    held: [count]Held = @splat(.{}),
    serial: [count]u7 = @splat(0),
    host: u32 = 0,
    recording: bool = false,
    from: i64 = 0, // where this recording began
    last: i64 = 0,
    pub const Jump = enum { no, seek, loop };

    /// One step begins. Presses and releases wait for their grid here. The
    /// host's own switches act at once, since automation is already in time.
    pub fn step(self: *Hands, deck: *const Deck, wanted: *const [count]Press, host: u32, tape: *Tape, rec: bool, index: i64, shift: i64, jump: Jump) void {
        const next = self.last + 1;
        if (self.recording and !rec) self.flush(deck, tape, shift);
        switch (jump) {
            .no => {},
            // A host loop carries a held pad along.
            .loop => {
                self.from += index - next;
                for (&self.held) |*h| h.start = @intCast(h.start + if (h.on) index - next else 0);
            },
            // After a jump it begins again.
            .seek => {
                self.flush(deck, tape, shift);
                self.from = index;
                for (&self.held) |*h| h.start = @intCast(if (h.on) index else 0);
            },
        }
        if (rec and !self.recording) self.from = index;
        self.recording = rec;
        const due = jump == .seek or @mod(index, deck.grid.steps()) == 0;
        for (&self.held, wanted, 0..) |*h, want, i| {
            const automated = host >> @intCast(i) & 1 != 0;
            const fresh = want.serial != self.serial[i];
            if (due and fresh) {
                self.serial[i] = want.serial;
                self.write(deck, tape, i, index, shift);
                // A tap from before the music started has passed.
                if (want.on or jump != .seek) h.* = .{ .on = true, .lanes = want.lanes, .start = @intCast(index) };
            } else if (h.on and !want.on and !automated and !fresh and (due or self.host >> @intCast(i) & 1 != 0)) {
                self.write(deck, tape, i, index, shift);
                h.* = .{};
            }
            if (automated and !h.on) h.* = .{ .on = true, .lanes = everyone, .start = @intCast(index) };
        }
        self.host = host;
        self.last = index;
    }
    /// The transport stopped, jumped away, or recording ended.
    pub fn flush(self: *Hands, deck: *const Deck, tape: *Tape, shift: i64) void {
        for (0..count) |i| self.write(deck, tape, i, self.last + 1, shift);
    }
    /// Stopped, nothing is held until the next step says so.
    pub fn stop(self: *Hands, deck: *const Deck, tape: *Tape, shift: i64) void {
        self.flush(deck, tape, shift);
        self.recording = false;
        // Pads that are still down count as pressed when playing resumes.
        for (&self.held, &self.serial) |*h, *serial| {
            if (h.on) serial.* -%= 1;
            h.* = .{};
        }
        self.host = 0;
    }
    fn write(self: *Hands, deck: *const Deck, tape: *Tape, i: usize, end: i64, shift: i64) void {
        const h = self.held[i];
        const start = @max(h.start, self.from);
        if (!self.recording or !h.on or i == 0 or end <= start) return;
        const total = deck.steps();
        tape.push(.{
            .lanes = h.lanes,
            .start = @intCast(@mod(start + shift, total)),
            .len = @intCast(@min(end - start, total)),
            .pad = @intCast(i),
            .amount = deck.amounts[i],
        });
    }
};

/// Values that can be turned, as they are right now. Temp's are only there
/// while it is held.
pub const Values = struct { temp: ?*const [controls.specs.len]std.atomic.Value(u16) = null, macros: [8]u7 = @splat(0) };
/// The audio thread's side of the knobs. It follows what Temp borrows, and
/// the macros that move while recording.
pub const Dials = struct {
    turned: [controls.specs.len]struct { on: bool = false, value: u7 = 0, start: i64 = 0 } = @splat(.{}),
    rest: [8]u7 = @splat(0),
    recording: bool = false,
    last: i64 = 0,
    /// Controls that are turned by hand, one bit each.
    hot: u128 = 0,

    pub fn step(self: *Dials, deck: *const Deck, now: Values, tape: *Tape, rec: bool, index: i64, shift: i64, jumped: bool) void {
        if (jumped or self.recording and !rec) self.flush(deck, tape, shift);
        if (rec and !self.recording) {
            self.flush(deck, tape, shift);
            self.rest = now.macros;
        }
        self.recording = rec;
        for (&self.turned, 0..) |*t, id| {
            if (!controls.recorded(@intCast(id))) continue;
            const want: ?u7 = want: {
                if (now.temp) |temp| {
                    const v = temp[id].load(.acquire);
                    if (v <= controls.specs[id].max) break :want @intCast(v);
                }
                if (!rec or id < controls.macro or id >= controls.scene) break :want null;
                const v = now.macros[id - controls.macro];
                // From its first move on, a macro belongs to the take.
                if (v != self.rest[id - controls.macro]) self.rest[id - controls.macro] = 127;
                break :want if (self.rest[id - controls.macro] == 127) v else null;
            };
            if (t.on and (want == null or want.? != t.value)) {
                self.write(deck, tape, id, index, shift);
                t.on = false;
            }
            if (want) |v| if (!t.on) {
                t.* = .{ .on = true, .value = v, .start = index };
            };
            const mark = @as(u128, 1) << @intCast(id);
            if (t.on) self.hot |= mark else self.hot &= ~mark;
        }
        self.last = index;
    }
    fn flush(self: *Dials, deck: *const Deck, tape: *Tape, shift: i64) void {
        for (&self.turned, 0..) |*t, id| {
            if (t.on) self.write(deck, tape, id, self.last + 1, shift);
            t.on = false;
        }
        self.hot = 0;
    }
    pub fn stop(self: *Dials, deck: *const Deck, tape: *Tape, shift: i64) void {
        self.flush(deck, tape, shift);
        self.recording = false;
    }
    fn write(self: *Dials, deck: *const Deck, tape: *Tape, id: usize, end: i64, shift: i64) void {
        const t = self.turned[id];
        if (!self.recording or end <= t.start) return;
        const total = deck.steps();
        tape.push(.{
            .pad = 0,
            .lanes = @intCast(id),
            .start = @intCast(@mod(t.start + shift, total)),
            .len = @intCast(@min(end - t.start, total)),
            .amount = t.value,
        });
    }
};

fn gesture(pad: Pad, start: u8, len: u9) Gesture {
    return .{ .pad = @backingInt(pad), .start = start, .len = len, .amount = 50 };
}

test "a take replaces what it overlaps, wraps at its end and survives a round trip" {
    const equal = std.testing.expectEqual;
    var d = Deck{};
    d.edit(.{ .record = .{ .gesture = gesture(.drop, 0, 4) } });
    d.edit(.{ .record = .{ .gesture = gesture(.roll, 2, 4) } });
    try std.testing.expect(d.on);
    // Over the end and into the first drop.
    d.edit(.{ .record = .{ .gesture = gesture(.drop, 62, 4) } });
    try equal(2, d.used);
    var r = Running{ .take = &d };
    try std.testing.expect(r.cues(0, 1).get(.drop) != null and r.cues(0, 2).get(.drop) == null);
    try equal(62, r.cues(5, 64).get(.drop).?.start);
    try equal(130, r.cues(5, 131).get(.roll).?.start);
    r.shift = 16;
    try equal(46, r.cues(5, 47).get(.drop).?.start);
    var bytes: [max_size]u8 = undefined;
    const n = d.encode(&bytes);
    var e = Deck{};
    try equal(n, e.decode(bytes[0..n]).?);
    try std.testing.expect(std.meta.eql(d, e));
    try equal(null, e.decode(bytes[0 .. n - 1]));
    for ([_]usize{ 0, 1, 2, 5 }) |i| {
        const old = bytes[i];
        bytes[i] = 255;
        try equal(null, e.decode(bytes[0..n]));
        bytes[i] = old;
    }
    d.edit(.{ .length = -2 });
    try equal(16, d.steps());
    try equal(1, d.used);
    d.edit(.{ .clear = .roll });
    try std.testing.expect(!d.on and d.used == 0);
    try std.testing.expect(std.meta.eql(d.gestures, (Deck{}).gestures));
    for (0..max_gestures + 1) |i| d.edit(.{ .record = .{ .gesture = .{ .pad = @intCast(1 + i % 17), .lanes = @as(u16, 1) << @intCast(i % 16), .start = @intCast(i % 16), .amount = 1 } } });
    try equal(max_gestures, d.used);
    try equal(2, d.gestures[0].pad); // The oldest press was evicted.
}

test "presses wait for their grid, a quick tap still counts and the tape hears both ends" {
    const equal = std.testing.expectEqual;
    const d = Deck{ .grid = .beat };
    var tape = Tape{};
    var hands = Hands{};
    var want: [count]Press = @splat(.{});
    hands.step(&d, &want, 0, &tape, true, 0, 0, .seek);
    // Down and up again before the next beat.
    want[@backingInt(Pad.roll)] = .{ .serial = 1, .lanes = 8 };
    for (1..4) |i| {
        hands.step(&d, &want, 0, &tape, true, @intCast(i), 0, .no);
        try std.testing.expect(!hands.held[@backingInt(Pad.roll)].on);
    }
    for (4..8) |i| {
        hands.step(&d, &want, 0, &tape, true, @intCast(i), 0, .no);
        try equal(4, hands.held[@backingInt(Pad.roll)].start);
    }
    try equal(null, tape.pop());
    hands.step(&d, &want, 0, &tape, true, 8, 0, .no);
    const g = tape.pop().?;
    try equal(4, g.start);
    try equal(4, g.len);
    try equal(8, g.lanes);
    try equal(null, tape.pop());
    // The host's switch needs no grid. A loop carries it, a seek restarts it.
    const hold = bit(.hold);
    hands.step(&d, &want, hold, &tape, false, 9, 0, .no);
    hands.step(&d, &want, hold, &tape, false, 2, 0, .loop);
    try equal(1, hands.held[@backingInt(Pad.hold)].start);
    hands.step(&d, &want, hold, &tape, false, 40, 0, .seek);
    try equal(40, hands.held[@backingInt(Pad.hold)].start);
    hands.step(&d, &want, 0, &tape, false, 45, 0, .no);
    try std.testing.expect(!hands.held[@backingInt(Pad.hold)].on);
    try equal(null, tape.pop());
}

test "knob moves replace themselves step by step and lie over the settings" {
    const equal = std.testing.expectEqual;
    var d = Deck{};
    const move = struct {
        fn move(start: u8, len: u9, v: u7) Gesture {
            return .{ .pad = 0, .lanes = 6, .start = start, .len = len, .amount = v };
        }
    }.move;
    d.edit(.{ .record = .{ .gesture = move(0, 16, 20) } });
    d.edit(.{ .record = .{ .gesture = move(4, 4, 90) } });
    d.edit(.{ .record = .{ .gesture = move(62, 3, 20) } });
    try equal(4, d.used);
    try std.testing.expect(d.knobs() and d.on);
    for ([_]i64{ 0, 4, 8, 16, 62, 64 + 5 }, [_]u7{ 20, 90, 20, 65, 20, 90 }) |index, want| {
        var s = music.Settings{};
        d.turn(&s, index, 0);
        try equal(want, s.melody);
        s = .{};
        d.turn(&s, index, 1 << 6);
        try equal(65, s.melody);
    }
    var r = Running{ .take = &d };
    for (0..64) |i| try equal(0, r.cues(0, @intCast(i)).mask);
    var bytes: [max_size]u8 = undefined;
    var e = Deck{};
    try equal(d.encode(&bytes), e.decode(&bytes).?);
    try std.testing.expect(std.meta.eql(d, e));
    // The seed, the swing and the length are not for a take.
    for ([_]u16{ 2, 3, 5, controls.bypass, controls.pattern, controls.bank, controls.pads, controls.scene, 500 }) |id| {
        var g = move(0, 1, 1);
        g.lanes = id;
        d.edit(.{ .record = .{ .gesture = g } });
        try equal(4, d.used);
    }
    // Four sweeps are more than the take can hold. All of them stay, and
    // the last one moves in larger steps.
    for (0..10) |pass| for (0..64) |i| d.edit(.{ .record = .{ .gesture = .{ .pad = 0, .lanes = @intCast(6 + pass % 4), .start = @intCast(i), .amount = @intCast((i + pass) % 100) } } });
    try std.testing.expect(d.used > max_gestures - 32);
    for (6..10) |id| {
        var covered: usize = 0;
        for (d.list()) |g| covered += if (g.lanes == id) g.len else 0;
        try equal(64, covered);
    }
    d.edit(.{ .clear = .temp });
    try equal(0, d.used);
}

test "dials write what Temp and the macros did, and nothing that stayed still" {
    const equal = std.testing.expectEqual;
    const d = Deck{};
    var tape = Tape{};
    var dials = Dials{};
    var temp: [controls.specs.len]std.atomic.Value(u16) = @splat(.init(0xffff));
    var now = Values{ .temp = &temp };
    now.macros[2] = 40;
    for (0..4) |i| dials.step(&d, now, &tape, true, @intCast(i), 0, i == 0);
    try equal(0, dials.hot);
    temp[6].store(90, .release);
    for (4..6) |i| dials.step(&d, now, &tape, true, @intCast(i), 0, false);
    temp[6].store(95, .release);
    dials.step(&d, now, &tape, true, 6, 0, false);
    now.temp = null;
    now.macros[2] = 50;
    dials.step(&d, now, &tape, true, 7, 0, false);
    try equal(@as(u128, 1) << (controls.macro + 2), dials.hot);
    // Back where it began, the macro is still the player's.
    now.macros[2] = 40;
    dials.step(&d, now, &tape, true, 8, 0, false);
    dials.step(&d, now, &tape, false, 9, 0, false);
    for ([_]Gesture{
        .{ .pad = 0, .lanes = 6, .start = 4, .len = 2, .amount = 90 },
        .{ .pad = 0, .lanes = 6, .start = 6, .len = 1, .amount = 95 },
        .{ .pad = 0, .lanes = controls.macro + 2, .start = 7, .len = 1, .amount = 50 },
        .{ .pad = 0, .lanes = controls.macro + 2, .start = 8, .len = 1, .amount = 40 },
    }) |want| try equal(want, tape.pop().?);
    try equal(null, tape.pop());
    try equal(0, dials.hot);
}
