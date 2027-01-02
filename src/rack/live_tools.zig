//! Native hardware insert, performance event inspector, expression curves and pulse follower.
//! All histories and delay storage are allocated before rendering starts.
const std = @import("std");
const Mod = @import("module.zig");
const sig = @import("signal.zig");
const midi = @import("midi");
const Atomic = std.atomic.Value;
const both = sig.both;

pub const Insert = struct {
    dry: []sig.Pair,
    head: usize = 0,
    history: usize = 0,
    trip: Atomic(u32) = .init(0),
    send: Mod.Glide = .{},
    ret: Mod.Glide = .{},
    mix: Mod.Glide = .{},

    pub fn init(a: std.mem.Allocator, rate: f32) !Insert {
        return .{ .dry = try a.alloc(sig.Pair, @as(usize, @intFromFloat(rate * 2)) + 1) };
    }
    pub fn late(self: *const Insert, m: *const Mod) u32 {
        if (m.get(0) == 0 or m.off.load(.monotonic)) return 0;
        const measured = if (m.get(0) == 1) self.trip.load(.monotonic) else 0;
        const total = @as(i64, measured) + m.get(5);
        return @intCast(std.math.clamp(total, 0, @as(i64, @intCast(self.dry.len - 1))));
    }
    pub fn process(self: *Insert, m: *Mod, in: *const Mod.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
        const port: usize = @intCast(m.get(1));
        const way: usize = @intCast(m.get(2) * 2);
        const mode = m.get(0);
        const late_by = self.late(m);
        const gain = @exp2(m.heard(3) / 6.0206);
        const back = @exp2(m.heard(4) / 6.0206);
        const mix = m.heard(6) * 0.01;
        const sides = ctx.sides;
        // Hardware destinations never inherit a missing port's fallback to master.
        const active = mode != 0 and !m.off.load(.monotonic) and sides != null and
            port != sides.?.main and port < sides.?.count and sides.?.at + to <= sides.?.frames and
            ctx.input != null and way < ctx.input.?.count and !ctx.input.?.bare;
        const dest = if (active) sides.?.of(port) else null;
        if (mode == 0 or m.off.load(.monotonic)) self.history = 0;
        for (from..to) |i| {
            const x = Mod.finite(in.sum(0, i));
            self.dry[self.head] = x;
            const dry = if (self.history >= late_by) self.dry[(self.head + self.dry.len - late_by) % self.dry.len] else both(0);
            self.head = (self.head + 1) % self.dry.len;
            self.history = @min(self.history + 1, self.dry.len);
            var y = dry;
            if (dest) |d| {
                const send = x * both(self.send.next(gain, m.rate));
                d[sides.?.at + i] += @max(both(-1), @min(both(1), send));
                const wet = Mod.finite(Mod.channelsOf(&ctx.input.?, .{ @intCast(way), @intCast(way + 1) }, i)) * both(self.ret.next(back, m.rate));
                y = dry + (wet - dry) * both(self.mix.next(mix, m.rate));
            }
            m.out[0].audio.data[0][i] = Mod.finite(y);
        }
    }
};

pub const Entry = packed struct(u64) {
    frame: u16 = 0,
    lane: u4 = 0,
    channel: u4 = 0,
    note: u8 = 0,
    control: u8 = 0,
    value: i16 = 0,
    kind: enum(u2) { empty, on, off, turn } = .empty,
    per_note: bool = false,
    reserved: u5 = 0,
};
// Cache successful sends only. The highest assigned slot wins a duplicate
// controller, so automating an earlier slot cannot fight the effective one.
const Line = struct {
    last: [120]u8 = @splat(0),
    sent: u128 = 0,
    lane: u4 = 0,
    sustain: ?u4 = null,

    fn send(m: *Mod, lane: u4, number: u8, value: u8, released: bool) bool {
        const all = &m.out[0].notes;
        const part = &m.out[1 + @as(usize, lane)].notes;
        // The input has already been copied. Do not let Notes.turn's
        // overflow coalescing replace an incoming move or a pedal release.
        if (all.turns == all.turned.len or part.turns == part.turned.len) return false;
        const t = sig.Turn{ .frame = 0, .lane = lane, .number = number, .value = @as(f32, @floatFromInt(value)) / 127 };
        for ([_]*sig.Notes{ all, part }) |out| {
            // Across lanes, restore the old pedal before any new pedal-down.
            const i: usize = @intFromBool(released and out == all);
            std.mem.copyBackwards(sig.Turn, out.turned[i + 1 .. out.turns + 1], out.moves()[i..]);
            out.turned[i] = t;
            out.turns += 1;
        }
        return true;
    }

    fn inject(self: *Line, m: *Mod, active: bool, rewired: bool) void {
        const lane: u4 = @intCast(m.nearest(0));
        if (rewired or self.lane != lane or !active) self.sent = 0;
        self.lane = lane;
        var assigned: u128 = 0;
        var numbers: [8]i32 = @splat(-1);
        if (active) for (&numbers, 0..) |*num, i| {
            num.* = m.nearest(i * 2 + 1);
            if (num.* >= 0) assigned |= @as(u128, 1) << @intCast(num.*);
        };
        self.sent &= assigned;
        var released = false;
        var budget: u8 = 8;
        if (self.sustain) |held| {
            if (held != lane or assigned & (@as(u128, 1) << midi.pedal) == 0) {
                if (!send(m, held, midi.pedal, 0, false)) return;
                released = true;
                self.sustain = null;
                budget -= 1;
            }
        }
        // Prepend in reverse slot order. Existing frame-zero gestures retain
        // the last word, and all other events stay in chronological order.
        for (0..8) |offset| {
            if (budget == 0) break;
            const index = 7 - offset;
            if (numbers[index] < 0) continue;
            const number: u8 = @intCast(numbers[index]);
            const bit = @as(u128, 1) << @intCast(number);
            if (assigned & bit == 0) continue;
            assigned &= ~bit;
            const value: u8 = @intCast(m.nearest(2 + index * 2));
            if (self.sent & bit != 0 and self.last[number] == value) continue;
            if (!send(m, lane, number, value, released)) break;
            budget -= 1;
            self.sent |= bit;
            self.last[number] = value;
            if (number == midi.pedal) self.sustain = if (value >= 64) lane else null;
        }
    }
};

pub const Events = struct {
    line: Line = .{},
    slots: [8]Atomic(u64) = @splat(.init(0)),
    written: Atomic(u32) = .init(0),
    seen: u32 = 0,
    fn push(self: *Events, entry: Entry) void {
        const at = self.written.load(.monotonic);
        self.slots[at % self.slots.len].store(@bitCast(entry), .release);
        self.written.store(at +% 1, .release);
    }
    pub fn read(self: *const Events, at: u32) Entry {
        return @bitCast(self.slots[at % self.slots.len].load(.acquire));
    }
    pub fn changed(self: *Events) bool {
        const at = self.written.load(.acquire);
        defer self.seen = at;
        return self.seen != at;
    }
    fn shape(value: f32, depth: f32, curve: f32, signed: bool) f32 {
        const v = std.math.clamp(value, if (signed) @as(f32, -1) else 0, 1);
        const t = @abs(v);
        const bent = if (curve >= 0) t + curve * (t * t - t) else t - curve * t * (1 - t);
        return std.math.clamp((if (v < 0) -bent else bent) * depth, if (signed) @as(f32, -1) else 0, 1);
    }
    pub fn process(self: *Events, m: *Mod, in: *const Mod.Inputs, frames: usize) void {
        for (m.out) |*jack| jack.notes.clear();
        const active = !m.off.load(.monotonic);
        const meter = m.kind == .midi_scope and active and m.nearest(0) == 0;
        const map = m.kind == .mpe_bend and active;
        // Keep chord releases ahead of attacks. Preserve the identity, lane
        // and in-block timestamp of every per-note movement.
        for (0..frames) |i| {
            for ([_]bool{ false, true }) |on| for (in.notes[0..in.note_count]) |list| for (list.slice()) |n| {
                if (n.frame != i or n.on != on) continue;
                _ = m.out[0].notes.push(n);
                _ = m.out[1 + @as(usize, @min(n.lane, 3))].notes.push(n);
                if (meter and m.nearest(1) != 2) self.push(.{ .frame = n.frame, .lane = n.lane, .channel = n.member.channel, .per_note = n.member.id != 0, .note = n.pitch, .value = n.velocity, .kind = if (on) .on else .off });
            };
            for (in.notes[0..in.note_count]) |list| for (list.moves()) |t| {
                if (t.frame != i) continue;
                var move = t;
                if (map and (t.member.id != 0 or t.pitch != null)) {
                    const k: ?usize = switch (t.number) {
                        midi.pressure => 0,
                        73 => 2,
                        74 => 6,
                        midi.bend => 4,
                        else => null,
                    };
                    if (k) |j| move.value = shape(t.value, m.heard(j) * 0.01, m.heard(j + 1) * 0.01, j == 4);
                }
                _ = m.out[0].notes.turn(move);
                _ = m.out[1 + @as(usize, @min(t.lane, 3))].notes.turn(move);
                if (meter and m.nearest(1) != 1) self.push(.{ .frame = t.frame, .lane = t.lane, .channel = t.member.channel, .per_note = t.member.id != 0, .note = if (t.pitch) |p| p else 255, .control = t.number, .value = @intFromFloat(@round(std.math.clamp(if (std.math.isFinite(t.value)) t.value else 0, -1, 1) * 8191)), .kind = .turn });
            };
        }
        if (m.kind == .cc_line and frames > 0) self.line.inject(m, active, in.rewired);
    }
};

pub const Pulse = struct {
    high: bool = false,
    armed: bool = false,
    samples: usize = 0,
    period: f64 = 0,
    pulses: u32 = 0,
    last: i32 = -1,
    bpm: Atomic(u32) = .init(0),
    seen: u32 = 0,
    pub const divisions = [_]u32{ 1, 2, 4, 8, 12, 24, 48 };
    pub fn changed(self: *Pulse) bool {
        const at = self.bpm.load(.acquire);
        defer self.seen = at;
        return self.seen != at;
    }
    fn reset(self: *Pulse) void {
        self.armed = false;
        self.high = false;
        self.samples = 0;
        self.period = 0;
        self.pulses = 0;
    }
    pub fn process(self: *Pulse, m: *Mod, in: *const Mod.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
        const division = m.get(1);
        if (self.last != division or (from == 0 and in.rewired)) self.reset();
        self.last = division;
        const ppqn: f64 = @floatFromInt(divisions[@intCast(division)]);
        const scale = ctx.rate * 60 / ppqn;
        const high = m.heard(2) * 0.01;
        const slew = 1.0 - @as(f64, m.heard(3)) * 0.0098;
        var tempo: f64 = 0;
        for (from..to) |i| {
            const v = in.cvAt(0, 0, i);
            self.samples +|= 1;
            var edge = false;
            if (!self.high and v >= high) {
                self.high = true;
                const age: f64 = @floatFromInt(self.samples);
                if (!self.armed or age >= scale / 300) {
                    if (self.armed and age <= scale / 20) {
                        self.period = if (self.period == 0) age else self.period + slew * (age - self.period);
                        self.pulses +|= 1;
                    } else self.period = 0;
                    self.samples = 0;
                    self.armed = true;
                    edge = true;
                }
            } else if (v < high * 0.45) self.high = false;
            if (self.period > 0 and @as(f64, @floatFromInt(self.samples)) > self.period * 3.5) self.reset();
            tempo = if (self.period > 0) scale / self.period else 0;
            m.out[0].cv.data[0][i] = @floatFromInt(@intFromBool(edge));
            m.out[1].cv.data[0][i] = @floatCast(tempo / 300);
        }
        self.bpm.store(@intFromFloat(@round(tempo * 100)), .release);
        if (ctx.external_tempo) |bpm| if (m.get(0) != 0 and tempo > 0 and bpm.* == 0) {
            bpm.* = tempo;
        };
    }
};

const T = std.testing;
const testing_context = sig.Context{ .playing = false, .jump = false, .rate = 48000, .tempo = 120, .increment = 0.04, .position = 0, .frames = sig.block };
fn inputBlock() !*Mod.Inputs {
    const in = try T.allocator.create(Mod.Inputs);
    in.count = @splat(0);
    in.count[0] = 1;
    in.voices = 1;
    in.values[0][0] = @splat(both(0));
    in.note_count = 0;
    in.part_count = 0;
    in.rewired = false;
    in.loop = false;
    in.asleep = 0;
    in.pads = &@splat(null);
    return in;
}

test "live tools hardware insert pairs, host offset, latency and master protection" {
    const a = T.allocator;
    const m = try Mod.create(a, .send_return, 1, 48000);
    defer m.release();
    const in = try inputBlock();
    defer a.destroy(in);
    const sides = try a.create(sig.Sides);
    defer a.destroy(sides);
    sides.* = .{ .count = 4, .main = 0 };
    sides.begin(128);
    sides.at = 64;
    var raw: [sig.inputs][sig.block]f32 = @splat(@splat(0));
    raw[2][17] = 0.75;
    raw[3][17] = -0.75;
    var ctx = testing_context;
    ctx.sides = sides;
    ctx.input = .{ .count = 4, .data = &raw };
    in.values[0][0][0] = both(0.25);
    m.process(in, &ctx, 0, 64);
    try T.expectEqual(@as(u128, 0), sides.used);
    try T.expectEqual(both(0.25), m.out[0].audio.data[0][0]);
    m.set(0, 1);
    m.set(3, 0);
    m.set(5, 2);
    m.set(6, 50);
    m.state.send_return.trip.store(15, .monotonic);
    try T.expectEqual(17, m.late());
    m.process(in, &ctx, 0, 12);
    m.process(in, &ctx, 12, 64);
    try T.expectEqual(@as(u128, 2), sides.used);
    try T.expectEqual(both(0.25), sides.data[1][64]);
    try T.expectEqual(both(0), sides.data[1][0]);
    try T.expectEqual(sig.Pair{ 0.5, -0.25 }, m.out[0].audio.data[0][17]);
    m.set(1, 0);
    sides.begin(64);
    m.process(in, &ctx, 0, 64);
    try T.expectEqual(@as(u128, 0), sides.used);
    m.set(0, 2);
    try T.expectEqual(2, m.late());
    m.off.store(true, .monotonic);
    try T.expectEqual(0, m.late());
}

test "live tools MIDI monitor and four expression curves retain member, global controls and releases" {
    const a = T.allocator;
    const scope = try Mod.create(a, .midi_scope, 1, 48000);
    defer scope.release();
    const map = try Mod.create(a, .mpe_bend, 2, 48000);
    defer map.release();
    const in = try inputBlock();
    defer a.destroy(in);
    var source: sig.Notes = .{};
    const key = midi.Mpe.Member{ .id = 818, .channel = 5 };
    for ([_]bool{ true, false }, [_]u16{ 0, 40 }) |on, at| try T.expect(source.push(.{ .on = on, .pitch = 64, .lane = 1, .drum = false, .frame = at, .velocity = 84, .member = key }));
    for ([_]u8{ 128, 73, 129, 74 }, 0..) |number, i| {
        try T.expect(source.turn(.{ .lane = 1, .frame = @intCast(i + 1), .member = key, .number = number, .value = 0.5 }));
        map.set(i * 2 + 1, 100);
    }
    try T.expect(source.turn(.{ .lane = 1, .frame = 9, .number = 74, .value = 0.5 }));
    in.note_count = 1;
    in.notes[0] = &source;
    map.process(in, &testing_context, 0, 64);
    const mapped = &map.out[0].notes;
    try T.expectEqual(5, mapped.turns);
    for (mapped.moves()[0..4]) |mt| {
        try T.expectEqual(key.id, mt.member.id);
        try T.expectEqual(@as(f32, 0.25), mt.value);
    }
    try T.expectEqual(@as(f32, 0.5), mapped.moves()[4].value);
    in.notes[0] = mapped;
    scope.process(in, &testing_context, 0, 64);
    try T.expectEqual(2, scope.out[2].notes.count);
    try T.expectEqual(40, scope.state.events.read(6).frame);
    try T.expectEqual(5, scope.state.events.read(6).channel);
    scope.set(0, 1);
    scope.process(in, &testing_context, 0, 64);
    try T.expectEqual(7, scope.state.events.written.load(.monotonic));
    try T.expectEqual(5, scope.out[0].notes.turns);
}

test "live tools pulse follower measures 4 PPQN across odd blocks and releases on loss" {
    const m = try Mod.create(T.allocator, .pulse_follow, 1, 48000);
    defer m.release();
    const in = try inputBlock();
    defer T.allocator.destroy(in);
    m.set(0, 1);
    var tempo: f64 = 0;
    var ctx = testing_context;
    ctx.external_tempo = &tempo;
    ctx.frames = 31;
    var edges: usize = 0;
    for (0..1200) |n| {
        tempo = 0;
        for (in.values[0][0][0..31], 0..) |*v, i| {
            const frame = n * 31 + i;
            v.* = both(if (frame <= 12002 and frame % 6000 < 3) 0.85 else 0.01);
        }
        m.process(in, &ctx, 0, 31);
        for (m.out[0].cv.data[0][0..31]) |v| if (v != 0) {
            edges += 1;
        };
        if (n == 450) try T.expectApproxEqAbs(@as(f64, 120), tempo, 0.001);
    }
    try T.expectEqual(3, edges);
    try T.expectEqual(@as(f64, 0), tempo);
}

test "live tools delay offsets in frames and centimetres and neutral three band reconstruction" {
    const a = T.allocator;
    const in = try inputBlock();
    defer a.destroy(in);
    in.values[0][0][0] = both(0.375);
    for ([_]u8{ 1, 2 }) |unit| {
        const m = try Mod.create(a, .delay, 1, 48000);
        defer m.release();
        m.set(1, unit);
        m.set(2, 48);
        m.set(3, 34);
        m.process(in, &testing_context, 0, 64);
        const out = m.out[0].audio.data[0];
        try T.expectEqual(both(0), out[0]);
        try T.expectApproxEqAbs(@as(f32, 0.375), out[47][0] + out[48][0], 0.0001);
        if (unit == 1) try T.expectEqual(both(0.375), out[48]);
    }
    const t = try Mod.create(a, .transient, 1, 48000);
    defer t.release();
    t.set(2, 1);
    t.set(0, 0);
    for (0..100) |_| t.process(in, &testing_context, 0, 64);
    for (t.out[0].audio.data[0], in.values[0][0]) |out, x| try T.expectApproxEqAbs(x[0], out[0], 0.00001);
}

test "CC Line inserts once, splits by lane, resolves duplicate knobs and preserves the original performance" {
    const m = try Mod.create(T.allocator, .cc_line, 1, 48000);
    defer m.release();
    const in = try inputBlock();
    defer T.allocator.destroy(in);
    var notes: sig.Notes = .{};
    try T.expect(notes.push(.{ .frame = 17, .on = true, .drum = false, .pitch = 62, .velocity = 91, .lane = 2 }));
    try T.expect(notes.turn(.{ .frame = 16, .number = 74, .value = 0.3, .lane = 2, .member = .{ .id = 9, .channel = 3 } }));
    in.note_count = 1;
    in.notes[0] = &notes;
    const all = &m.out[0].notes;
    m.process(in, &testing_context, 0, 64);
    try T.expectEqual(1, all.turns);
    m.set(0, 1);
    m.set(1, 74);
    m.set(2, 33);
    m.set(3, 74);
    m.set(4, 91);
    m.process(in, &testing_context, 0, 64);
    try T.expectEqual(2, all.turns);
    try T.expectEqual(1, m.out[2].notes.turns);
    try T.expectEqual(0, all.moves()[0].frame);
    try T.expectEqual([3]u8{ 0xb0, 74, 91 }, all.moves()[0].message(0));
    try T.expectEqualDeep(notes.moves()[0], all.moves()[1]);
    try T.expectEqualDeep(notes.slice()[0], all.slice()[0]);
    m.process(in, &testing_context, 0, 64);
    try T.expectEqual(1, all.turns);
    m.set(3, -1);
    m.process(in, &testing_context, 0, 64);
    try T.expectEqual(33, all.moves()[0].message(0)[2]);
    in.rewired = true;
    m.process(in, &testing_context, 0, 64);
    try T.expectEqual(2, all.turns);
}

test "CC Line retries a full block without displacing incoming controllers and releases its pedal on bypass" {
    const m = try Mod.create(T.allocator, .cc_line, 1, 48000);
    defer m.release();
    const in = try inputBlock();
    defer T.allocator.destroy(in);
    var source: sig.Notes = .{};
    in.note_count = 1;
    in.notes[0] = &source;
    for (0..8) |i| {
        m.set(1 + i * 2, @intCast(64 + i));
        m.set(2 + i * 2, 127);
    }
    const all = &m.out[0].notes;
    m.process(in, &testing_context, 0, 64);
    try T.expectEqual(8, all.turns);
    for (0..source.turned.len) |i| try T.expect(source.turn(.{ .frame = @intCast(i), .lane = 0, .number = @intCast(i + 1), .value = 0 }));
    m.off.store(true, .monotonic);
    m.process(in, &testing_context, 0, 64);
    try T.expectEqualDeep(source.moves(), all.moves());
    source.clear();
    m.process(in, &testing_context, 0, 64);
    try T.expectEqual(1, all.turns);
    try T.expectEqual([3]u8{ 0xb0, 64, 0 }, all.moves()[0].message(0));
    m.process(in, &testing_context, 0, 64);
    try T.expectEqual(0, all.turns);
    m.off.store(false, .monotonic);
    m.process(in, &testing_context, 0, 64);
    try T.expectEqual(8, all.turns);
    m.set(0, 3);
    m.process(in, &testing_context, 0, 64);
    try T.expectEqual(1, m.out[1].notes.turns);
    try T.expectEqual(7, m.out[4].notes.turns);
    try T.expectEqual([3]u8{ 0xb0, 64, 0 }, all.moves()[0].message(0));
    m.process(in, &testing_context, 0, 64);
    try T.expectEqual(1, m.out[4].notes.turns);
}
