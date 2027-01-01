//! S4.2 six-voice rack. The host splits at event timestamps. All controls
//! are applied immediately before the first affected sample.
const std = @import("std");
const m = @import("morph.zig");
const motion = @import("motion.zig");
const Channel = struct { bend: f32 = 0, pressure: f32 = 0, slide: f32 = 0 };
const Slot = struct {
    voice: m.Voice,
    channel: u8 = 0,
    member: u32 = 0,
    detune: f32 = 0,
    pan: f32 = 0,
    note: u8 = 0,
    held: bool = false,
    order: u64 = 0,
    expr: Channel = .{},
    tr: motion.Transport = .{},
};
pub const Rack = struct {
    pub const capacity = 6;
    slots: [capacity]Slot,
    limit: usize = capacity,
    character: ?*@import("character.zig").Bank = null,
    rate: u32,
    master: m.Patch = .{},
    path: motion.Path = .{},
    tr: motion.Transport = .{},
    moving: bool = false,
    done: bool = false,
    independent: bool = true,
    spread: f32 = 0.65,
    channels: [16]Channel = @splat(.{}),
    pedal: bool = false,
    host_lanes: bool = false,
    serial: u64 = 0,
    priority_keys: @import("stack.zig").Priority = .{},
    stack_count: usize = 0,
    stack_gain: f32 = 1,
    legato: bool = false,

    pub fn init(model: *const m.Model, cache: ?*const m.Cache, rate: u32) !Rack {
        var v = try m.Voice.init(model, rate, 0);
        v.cache = cache;
        return .{ .slots = @splat(.{ .voice = v }), .rate = rate };
    }
    /// Stop motion at the shared cursor. Retain each voice's shape until
    /// the next patch edit or expression event.
    pub fn stopMotion(r: *Rack) void {
        const p = r.position();
        r.master.analog = p[0];
        r.master.table = p[1];
        r.master.fm = p[2];
        r.moving = false;
    }
    fn silence(s: *Slot) void {
        const p = s.voice.layer.patch;
        s.voice.reset(s.voice.clock);
        s.voice.layer.patch = p;
        s.held = false;
    }
    pub fn panic(r: *Rack) void {
        for (&r.slots) |*s| silence(s);
        r.priority_keys.len = 0;
        r.channels = @splat(.{});
        r.pedal = false;
    }
    pub fn layer(r: *Rack, settings: m.duo.Patch) void {
        const clean = settings.clean();
        for (&r.slots) |*s| {
            s.voice.layer.patch = clean;
            s.voice.dirty = true;
        }
    }
    pub fn patch(r: *Rack, p: m.Patch) void {
        r.master = p.clean();
        r.refresh();
    }
    pub fn expression(r: *Rack, independent: bool, spread: f32) void {
        if (independent != r.independent) for (&r.slots) |*s| {
            s.tr = r.tr;
        };
        r.independent = independent;
        r.spread = if (std.math.isFinite(spread)) std.math.clamp(spread, 0, 1) else 0;
        r.refresh();
    }
    pub fn play(r: *Rack, mode: motion.Mode, reverse: bool, bpm: f64, beats: f64, restart: bool) !void {
        if (r.path.count < 2) return error.ShortPath;
        try r.tr.tempo(bpm, beats);
        r.tr.mode = mode;
        if (restart) {
            r.tr.seek(0);
            r.tr.reverse = reverse;
        } else r.tr.setReverse(reverse);
        for (&r.slots) |*s| {
            if (restart) s.tr = r.tr else {
                try s.tr.tempo(bpm, beats);
                s.tr.mode = mode;
                s.tr.setReverse(reverse);
            }
        }
        r.done = false;
        r.moving = true;
        r.refresh();
    }
    pub fn seek(r: *Rack, beats: f64) void {
        r.tr.seek(beats);
        for (&r.slots) |*s| s.tr = r.tr;
        r.done = false;
        r.refresh();
    }
    pub fn position(r: *const Rack) motion.Point {
        if (r.moving) return r.path.at(r.tr.cycles, r.tr.mode, r.tr.reverse);
        return .{ r.master.analog, r.master.table, r.master.fm };
    }
    fn update(r: *Rack, s: *Slot) void {
        if (!s.voice.gate) return;
        var p = r.master;
        const v = &s.voice;
        const bend = s.expr.bend + if (!r.host_lanes and s.channel > 0 and s.channel < 16) r.channels[0].bend else 0;
        const pressure = @min(1, s.expr.pressure + if (!r.host_lanes and s.channel > 0 and s.channel < 16) r.channels[0].pressure else 0);
        const slide = s.expr.slide;
        const offset = r.spread * ((v.pitch - 60) / 48 + (v.velocity - 0.5) * 0.35 + bend / 96 + pressure * 0.15 + slide * 0.3);
        if (r.moving) {
            const t = if (r.independent) s.tr else r.tr;
            const phase = t.cycles + if (r.independent and t.mode != .once) offset else 0;
            const x = r.path.at(phase, t.mode, t.reverse);
            p.analog = x[0];
            p.table = x[1];
            p.fm = x[2];
        }
        // Slide sweeps toward the analog or FM vertex even on a static patch.
        const w = 0.65 * @abs(slide);
        p.analog = p.analog * (1 - w) + if (slide < 0) w else 0;
        p.fm = p.fm * (1 - w) + if (slide > 0) w else 0;
        p.table *= 1 - w;
        if (r.independent) p.color += r.spread * (v.velocity - 0.5) * 0.4;
        v.patch = p.clean();
        v.pressure = pressure;
        v.bend = if (s.detune == 0) bend else bend + s.detune;
        v.dirty = true;
    }
    fn refresh(r: *Rack) void {
        for (&r.slots) |*s| r.update(s);
    }
    fn find(r: *Rack, ch: u8, k: u8) ?*Slot {
        for (&r.slots) |*s| if (s.voice.gate and s.channel == ch and s.note == k) return s;
        return null;
    }
    fn priority(s: *const Slot) u8 {
        if (!s.voice.gate) return if (s.voice.env == 0) 0 else 1;
        return if (s.held) 3 else 2;
    }
    /// Restrict polyphonic note allocation at a host block boundary.
    /// Mono/legato keeps its own stack setting and note priority.
    pub fn setLimit(r: *Rack, requested: usize) void {
        const n = std.math.clamp(requested, 1, capacity);
        if (r.stack_count == 0 and n < r.limit) {
            for (r.slots[n..r.limit]) |*s| silence(s);
        }
        r.limit = n;
    }
    fn allocate(r: *Rack) *Slot {
        var best = &r.slots[0];
        for (r.slots[1..r.limit]) |*s| {
            if (priority(s) < priority(best) or (priority(s) == priority(best) and s.order < best.order)) best = s;
        }
        return best;
    }
    fn release(s: *Slot) void {
        s.held = false;
        s.voice.apply(.{ .at = s.voice.clock, .kind = .off });
    }
    // Channel 16 (zero-based) is reserved for local pointer/keyboard input.
    fn note(r: *Rack, ch: u8, k: u8, velocity: f32) void {
        r.hostNote(ch, 0, k, velocity);
    }
    /// Native note identifiers distinguish two voices playing the same key.
    pub fn setStack(r: *Rack, mode: usize, voices: usize, cents: f32, pan: f32) bool {
        const count = if (mode == 0) 0 else std.math.clamp(voices, 1, 6);
        const reset = count != r.stack_count or (mode == 2) != r.legato;
        if (reset) r.panic();
        r.stack_count = count;
        r.legato = mode == 2;
        for (&r.slots, 0..) |*s, i| {
            const pos = if (count < 2 or i >= count) 0 else 2 * @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(count - 1)) - 1;
            const tune = pos * cents * 0.01;
            s.pan = pan * pos;
            if (s.detune != tune) {
                s.detune = tune;
                r.update(s);
            }
        }
        r.stack_gain = if (count < 2) 1 else 1 / @sqrt(@as(f32, @floatFromInt(count)));
        return reset;
    }
    fn monoNote(r: *Rack, ch: u8, member: u32, k: u8, velocity: f32) void {
        const c = if (ch == 16) Channel{} else r.channels[ch];
        if (!r.priority_keys.change(.{ .lane = ch, .member = member, .note = k, .velocity = velocity, .bend = c.bend, .pressure = c.pressure, .slide = c.slide })) return;
        for (r.slots[0..r.stack_count]) |*s| {
            if (r.priority_keys.len == 0) {
                s.held = false;
                if (!r.pedal or ch == 16) release(s);
                continue;
            }
            const played = r.priority_keys.keys[r.priority_keys.len - 1];
            const tied = r.legato and s.voice.gate and s.held;
            s.channel = played.lane;
            s.member = played.member;
            s.note = played.note;
            s.held = true;
            s.expr = .{ .bend = played.bend, .pressure = played.pressure, .slide = played.slide };
            if (tied) {
                s.voice.pitch = @floatFromInt(played.note);
                s.voice.velocity = played.velocity;
            } else {
                r.serial +%= 1;
                s.order = r.serial;
                s.voice.drift = 1;
                s.tr = r.tr;
                s.tr.seek(0);
                s.voice.apply(.{ .at = s.voice.clock, .kind = .{ .on = .{ .pitch = @floatFromInt(played.note), .velocity = played.velocity } } });
            }
            r.update(s);
        }
    }
    pub fn hostNote(r: *Rack, ch: u8, member: u32, k: u8, velocity: f32) void {
        if (ch > 16 or k > 127 or !(velocity >= 0 and velocity <= 1)) return;
        if (r.stack_count > 0) return r.monoNote(ch, member, k, velocity);
        const old: ?*Slot = for (&r.slots) |*s| {
            if (s.voice.gate and s.channel == ch and s.member == member and s.note == k) break s;
        } else null;
        if (!(velocity > 0)) {
            if (old) |s| {
                s.held = false;
                if (ch == 16 or !r.pedal) release(s);
            }
            return;
        }
        const s = old orelse r.allocate();
        r.serial +%= 1;
        s.order = r.serial;
        s.voice.drift = 1;
        s.channel = ch;
        s.member = member;
        s.note = k;
        s.held = true;
        s.expr = if (ch == 16) .{} else r.channels[ch];
        s.tr = r.tr;
        s.tr.seek(0);
        s.voice.apply(.{ .at = s.voice.clock, .kind = .{ .on = .{ .pitch = @floatFromInt(k), .velocity = velocity } } });
        r.update(s);
    }
    pub const Axis = enum { bend, pressure, slide };
    pub fn express(r: *Rack, lane: u8, member: u32, pitch: ?u7, axis: Axis, value: f32) void {
        if (lane >= 16 or !std.math.isFinite(value)) return;
        for (r.priority_keys.keys[0..r.priority_keys.len]) |*played| {
            if (played.lane != lane or (member != 0 and played.member != member) or (pitch != null and pitch.? != played.note)) continue;
            var c = Channel{ .bend = played.bend, .pressure = played.pressure, .slide = played.slide };
            setAxis(&c, axis, value);
            played.bend = c.bend;
            played.pressure = c.pressure;
            played.slide = c.slide;
        }
        if (member == 0 and pitch == null) setAxis(&r.channels[lane], axis, value);
        for (&r.slots) |*s| {
            if (!s.voice.gate or s.channel != lane or (member != 0 and s.member != member)) continue;
            if (pitch) |key_number| if (key_number != s.note) continue;
            setAxis(&s.expr, axis, value);
            r.update(s);
        }
    }
    fn setAxis(c: *Channel, axis: Axis, value: f32) void {
        switch (axis) {
            .bend => c.bend = std.math.clamp(value, -48, 48),
            .pressure => c.pressure = std.math.clamp(value, 0, 1),
            .slide => c.slide = std.math.clamp(value, -1, 1),
        }
    }
    pub fn key(r: *Rack, k: u8, velocity: f32) void {
        if (k <= 127) r.note(16, k, velocity);
    }
    pub fn touch(r: *Rack, k: u8, bend: f32, pressure: f32, slide: f32) void {
        if (!std.math.isFinite(bend) or !std.math.isFinite(pressure) or !std.math.isFinite(slide)) return;
        if (r.find(16, k)) |s| {
            s.expr = .{ .bend = std.math.clamp(bend, -48, 48), .pressure = std.math.clamp(pressure, 0, 1), .slide = std.math.clamp(slide, -1, 1) };
            r.update(s);
        }
    }
    /// Complete MIDI 1 channel messages. Fixed lower zone, manager 1.
    pub fn midi(r: *Rack, status: u8, a: u8, b: u8) void {
        if (status < 128 or status >= 240 or a >= 128 or b >= 128) return;
        const ch = status & 15;
        const c = &r.channels[ch];
        switch (status >> 4) {
            8, 9 => {
                r.note(ch, a, if (status >> 4 == 8) 0 else @as(f32, @floatFromInt(b)) / 127);
                return;
            },
            13 => c.pressure = @as(f32, @floatFromInt(a)) / 127,
            14 => {
                const x = @as(i32, b) * 128 + a - 8192;
                const range: f32 = if (ch == 0) 2 else 48;
                c.bend = range * @as(f32, @floatFromInt(x)) / @as(f32, if (x < 0) 8192 else 8191);
            },
            11 => switch (a) {
                74 => c.slide = (@as(f32, @floatFromInt(b)) - 64) / @as(f32, if (b < 64) 64 else 63),
                64 => {
                    if (ch != 0) return;
                    r.pedal = b >= 64;
                    if (!r.pedal) for (&r.slots) |*s| {
                        if (!s.held and s.voice.gate) release(s);
                    };
                    return;
                },
                120, 123 => {
                    if (ch == 0) {
                        r.panic();
                        return;
                    }
                    for (&r.slots) |*s| if (s.channel == ch) {
                        release(s);
                        if (a == 120) silence(s);
                    };
                    c.* = .{};
                    return;
                },
                121 => {
                    c.* = .{};
                    if (ch == 0) r.midi(0xb0, 64, 0);
                },
                else => return,
            },
            else => return,
        }
        for (&r.slots) |*s| {
            if (s.channel == 16 or !s.held) continue;
            if (s.channel == ch) s.expr = c.*;
            if (ch == 0 or s.channel == ch) r.update(s);
        }
    }
    pub fn render(r: *Rack, out: []f32) void {
        r.bus(out, null);
    }
    pub fn bus(r: *Rack, out: []f32, side: ?[]f32) void {
        if (side) |x| @memset(x, 0);
        @memset(out, 0);
        var scratch: [64]f32 = undefined;
        var none: []const m.Event = &.{};
        var at: usize = 0;
        while (at < out.len) {
            var n = @min(out.len - at, r.tr.available());
            if (r.moving and r.independent) for (&r.slots) |*s| {
                if (s.voice.gate) n = @min(n, s.tr.available());
            };
            if (r.moving and r.tr.remaining == 0) {
                r.done = r.tr.mode == .once and r.tr.cycles >= 1;
                if (!r.independent) r.refresh();
            }
            for (&r.slots, 0..) |*s, idx| {
                if (r.moving and r.independent and s.voice.gate) {
                    if (s.tr.remaining == 0) r.update(s);
                    _ = s.tr.tick(n, r.rate);
                }
                const v = &s.voice;
                if (!v.gate and v.env == 0) {
                    v.clock +%= n;
                    continue;
                }
                if (r.character) |bank| {
                    for (scratch[0..n], 0..) |*o, j| {
                        const dry = v.sample();
                        v.clock +%= 1;
                        if (!v.gate and v.env == 0) {
                            o.* = 0;
                            continue;
                        }
                        const pair = bank.process(idx, s.order, v, dry);
                        if (r.stack_count != 0) {
                            o.* = pair[0] * r.stack_gain;
                            if (side) |x| x[at + j] += 0.45 * r.stack_gain * (pair[1] + pair[0] * s.pan);
                            continue;
                        }
                        o.* = pair[0];
                        if (side) |x| x[at + j] += 0.45 * pair[1];
                    }
                } else s.voice.render(scratch[0..n], &none);
                for (out[at..][0..n], scratch[0..n]) |*o, x| o.* += 0.45 * x;
            }
            if (r.moving) _ = r.tr.tick(n, r.rate);
            at += n;
        }
        for (out) |*v| v.* = std.math.clamp(v.*, -0.98, 0.98);
    }
};

const T = std.testing;
const testModel = m.Model{ .data = @splat(0) };
test "MPE unisons have independent pressure, pitch bend and slide, including pre-note expression" {
    var r = try Rack.init(&testModel, null, 48000);
    r.midi(0xe1, 0, 96);
    r.midi(0x91, 60, 90);
    r.midi(0x92, 60, 90);
    r.midi(0xd1, 127, 0);
    r.midi(0xb1, 74, 127);
    const a = r.find(1, 60).?;
    const b = r.find(2, 60).?;
    try T.expect(a.voice.bend > 24 and a.voice.pressure == 1 and a.voice.patch.fm > 0.6);
    try T.expect(b.voice.bend == 0 and b.voice.pressure == 0 and b.voice.patch.fm == 0);
    r.midi(0xe0, 0, 0);
    try T.expectEqual(@as(f32, -2), b.voice.bend);
    r.midi(0xb0, 64, 127);
    r.midi(0x91, 60, 0);
    r.midi(0xd1, 0, 0);
    try T.expect(a.voice.gate and a.voice.pressure == 1);
    r.midi(0xb0, 64, 0);
    try T.expect(!a.voice.gate and b.voice.gate);
    r.midi(0xb0, 123, 0);
    try T.expect(!b.voice.gate);
}
test "Morph polyphony limit retires excess notes without reviving them" {
    var r = try Rack.init(&testModel, null, 48000);
    for (0..Rack.capacity) |n| r.key(@intCast(60 + n), 1);
    r.setLimit(2);
    try T.expect(r.find(16, 60) != null and r.find(16, 61) != null);
    for (r.slots[2..]) |s| try T.expect(!s.voice.gate and !s.held);
    r.key(72, 1);
    try T.expect(r.find(16, 60) == null and r.find(16, 72) != null);
    r.setLimit(Rack.capacity);
    try T.expect(r.find(16, 62) == null);
    r.key(74, 1);
    try T.expect(r.find(16, 74) != null and r.find(16, 61) != null);
}
test "stealing the oldest held note leaves its replacement immune to stale note off" {
    var r = try Rack.init(&testModel, null, 48000);
    for (1..8) |i| r.midi(@intCast(144 + i), 60, 100);
    r.midi(0x81, 60, 0);
    try T.expect(r.find(1, 60) == null and r.find(7, 60) != null);
    r.midi(0x83, 60, 0);
    r.key(67, 1);
    try T.expect(r.find(2, 60) != null and r.find(16, 67) != null);
}
test "polyphonic motion and staggered notes are independent of block size" {
    var model = testModel;
    for (0..m.N) |j| model.data[m.count - m.O + j * m.H + j] = 1;
    var ref: [4096]f32 = undefined;
    for ([_]usize{ 64, 1, 37, 257 }) |block| {
        var r = try Rack.init(&model, null, 44100);
        try r.path.append(.{ 1, 0, 0 });
        try r.path.append(.{ 0, 1, 0 });
        try r.path.append(.{ 0, 0, 1 });
        try r.play(.loop, false, 123, 1, true);
        var audio: [ref.len]f32 = undefined;
        r.key(50, 0.5);
        r.render(audio[0..113]);
        r.key(67, 1);
        var i: usize = 113;
        while (i < audio.len) : (i += block) r.render(audio[i..@min(audio.len, i + block)]);
        try T.expect(r.slots[0].tr.elapsed == 4096 and r.slots[1].tr.elapsed == 3983);
        try T.expect(r.slots[0].voice.patch.analog != r.slots[1].voice.patch.analog);
        if (block == 64) ref = audio else try T.expectEqualSlices(f32, &ref, &audio);
    }
}

test "expression changes leave the other unison member sample-identical and pedal reset drains tails" {
    var model = testModel;
    for (0..m.N) |i| model.data[m.count - m.O + i * m.H + i] = 1;
    var r = try Rack.init(&model, null, 48000);
    r.midi(0x91, 58, 80);
    r.midi(0x92, 58, 80);
    var x: [512]f32 = undefined;
    r.render(&x);
    var ref = r.find(2, 58).?.voice;
    r.midi(0xe1, 0, 80);
    r.midi(0xb1, 74, 10);
    r.midi(0xd1, 100, 0);
    var y: [512]f32 = undefined;
    var none: []const m.Event = &.{};
    ref.render(&x, &none);
    var check = r.find(2, 58).?.voice;
    check.render(&y, &none);
    try T.expectEqualSlices(f32, &x, &y);
    r.midi(0xb0, 64, 127);
    r.midi(0x81, 58, 0);
    r.midi(0x82, 58, 0);
    r.midi(0xb0, 121, 0);
    for (0..19) |_| r.render(&x);
    for (x) |sample| try T.expectEqual(@as(f32, 0), sample);
}

test "MPE all sound off and panic clear tails without losing dual oscillator settings" {
    var r = try Rack.init(&testModel, null, 48000);
    r.layer(.{ .balance = 0.7, .tune = 7.4 });
    r.midi(0x91, 60, 120);
    r.midi(0xb1, 120, 0);
    try T.expectEqual(@as(f32, 0.7), r.slots[0].voice.layer.patch.balance);
    r.panic();
    for (&r.slots) |*s| try T.expectEqual(@as(f32, 7.4), s.voice.layer.patch.tune);
}

test "S5.5 legato stack returns to held notes with expression and respects the pedal" {
    var r = try Rack.init(&testModel, null, 48000);
    try T.expect(r.setStack(2, 6, 12, 0.8));
    r.hostNote(0, 3, 57, 1);
    r.express(0, 3, 57, .pressure, 0.6);
    const age = r.slots[0].order;
    r.hostNote(0, 4, 62, 0.75);
    try T.expectEqual(age, r.slots[0].order);
    for (&r.slots) |*s| try T.expect(s.voice.gate and s.note == 62);
    try T.expectApproxEqAbs(@as(f32, -0.12), r.slots[0].voice.bend, 0.00001);
    try T.expectApproxEqAbs(@as(f32, 0.12), r.slots[5].voice.bend, 0.00001);
    r.hostNote(0, 4, 62, 0);
    for (&r.slots) |*s| try T.expect(s.note == 57 and s.voice.pressure == 0.6);
    r.midi(0xb0, 64, 127);
    r.hostNote(0, 3, 57, 0);
    try T.expect(r.slots[0].voice.gate);
    r.midi(0xb0, 64, 0);
    for (&r.slots) |*s| try T.expect(!s.voice.gate);
    _ = r.setStack(1, 3, 8, 1);
    r.key(55, 1);
    const before = r.serial;
    r.key(60, 1);
    try T.expectEqual(before + 3, r.serial);
    r.key(55, 0);
    try T.expectEqual(60, r.slots[0].note);
    r.key(60, 0);
    try T.expect(!r.slots[0].voice.gate);
}
