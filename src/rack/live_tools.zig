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
pub const Events = struct {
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
