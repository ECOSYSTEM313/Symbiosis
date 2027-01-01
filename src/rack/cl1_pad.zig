//! S5.4 native vector layers. All oscillators and delay memory belong to the rack.
const std = @import("std");
const synth = @import("synth");
const Divider = @import("analog").Divider;
const Pair = @import("signal.zig").Pair;
const Param = @import("module.zig").Param;
const pad = @import("cl1/pads.zig");
const unit = pad.unit;
const Self = @This();
fn choice(name: []const u8, labels: []const []const u8, start: i32) Param {
    return .{ .name = name, .labels = labels, .max = @intCast(labels.len - 1), .initial = start };
}
pub const params = [_]Param{
    .{ .name = "PAD MIX", .initial = 0, .min = 0 },
    .{ .name = "VECTOR X", .initial = 50, .min = 0 },
    .{ .name = "VECTOR Y", .initial = 50, .min = 0 },
    .{ .name = "VECTOR AMT", .initial = 100, .min = 0 },
    .{ .name = "DIVIDER", .initial = 75, .min = 0 },
    .{ .name = "SCAN WAVE", .initial = 64, .min = 0 },
    .{ .name = "CHOIR", .initial = 68, .min = 0 },
    .{ .name = "PHYSICAL", .initial = 65, .min = 0 },
    .{ .name = "TERRAIN", .initial = 0, .min = 0 },
    .{ .name = "PCM 16", .initial = 25, .min = 0 },
    .{ .name = "PAD TONE", .initial = 72, .min = 0 },
    .{ .name = "PAD WIDTH", .initial = 64, .min = 0 },
    choice("DIV WAVE", &.{ "Saw", "Square", "Pulse", "Triangle" }, 0),
    .{ .name = "DIV DRIFT", .initial = 28, .min = 0 },
    .{ .name = "DIV PEAKS", .initial = 35, .min = 0 },
    .{ .name = "DIV PWM", .initial = 18, .min = 0 },
    choice("TABLE ID", &synth.Wavetable.names, 8),
    .{ .name = "SCAN", .initial = 30, .min = 0 },
    choice("WARP TYPE", &.{ "Off", "Bend +", "Bend -", "Bend both", "Mirror", "Sync", "Window", "Quantize", "Fold", "Formant", "PD saw", "PD square", "PD pulse", "PD reso", "PD voice" }, 10),
    .{ .name = "WARP", .initial = 25, .min = 0 },
    .{ .name = "WT DETUNE", .initial = 20, .min = 0 },
    .{ .name = "WT SPREAD", .initial = 80, .min = 0 },
    choice("LAND PATH", &.{ "Circle", "Ellipse", "Lissajous", "Spiral", "Line", "Drift" }, 2),
    .{ .name = "LAND MORPH", .initial = 35, .min = 0 },
    .{ .name = "VOWEL", .initial = 30, .min = 0 },
    .{ .name = "REGISTER", .initial = 65, .min = 0 },
    .{ .name = "BREATH", .initial = 17, .min = 0 },
    .{ .name = "HALO", .initial = 36, .min = 0 },
    .{ .name = "VIBRATO", .initial = 27, .min = 0 },
    choice("VOWEL PATH", &.{ "Still", "Round", "Return", "Once" }, 0),
    .{ .name = "VOWEL HOLD", .initial = 35, .min = 0 },
    .{ .name = "VOWEL GLIDE", .initial = 46, .min = 0 },
    choice("MATERIAL", &synth.Modal.body_names, 6),
    choice("EXCITER", &.{ "Mallet", "Bow" }, 1),
    .{ .name = "HARDNESS", .initial = 46, .min = 0 },
    .{ .name = "WEIGHT", .initial = 45, .min = 0 },
    .{ .name = "STRIKE POS", .initial = 34, .min = 0 },
    .{ .name = "RING", .initial = 60, .min = 0 },
    .{ .name = "DAMP", .initial = 35, .min = 0 },
    .{ .name = "SPLIT", .initial = 14, .min = 0 },
    .{ .name = "PIPE MIX", .initial = 25, .min = 0 },
    choice("WIND TYPE", &synth.Pipe.blown_names, 0),
    .{ .name = "AIR", .initial = 17, .min = 0 },
    .{ .name = "MOUTH", .initial = 42, .min = 0 },
    .{ .name = "BELL", .initial = 58, .min = 0 },
    .{ .name = "BLARE", .initial = 9, .min = 0 },
    .{ .name = "WIND SWAY", .initial = 34, .min = 0 },
    .{ .name = "WIND POWER", .initial = 50, .min = 0 },
    choice("X SHAPE", &synth.lfo.names, 0),
    choice("X CYCLE", &synth.lfo.division_names, 9),
    .{ .name = "X DEPTH", .initial = 28, .min = -100 },
    choice("Y SHAPE", &synth.lfo.names, 1),
    choice("Y CYCLE", &synth.lfo.division_names, 8),
    .{ .name = "Y DEPTH", .initial = 25, .min = -100 },
    choice("STEP TIME", &synth.lfo.division_names, 5),
    .{ .name = "CHANCE", .initial = 72, .min = 0 },
    .{ .name = "STEP 1", .initial = -36, .min = -100 },
    .{ .name = "STEP 2", .initial = 18, .min = -100 },
    .{ .name = "STEP 3", .initial = 62, .min = -100 },
    .{ .name = "STEP 4", .initial = 27, .min = -100 },
    .{ .name = "STEP 5", .initial = -52, .min = -100 },
    .{ .name = "STEP 6", .initial = 35, .min = -100 },
    .{ .name = "STEP 7", .initial = -21, .min = -100 },
    .{ .name = "STEP 8", .initial = 6, .min = -100 },
    .{ .name = "PAD DELAY", .initial = 0, .min = 0 },
    .{ .name = "PAD ATTACK", .initial = 30, .min = 0 },
    .{ .name = "PAD HOLD", .initial = 12, .min = 0 },
    .{ .name = "PAD DECAY", .initial = 39, .min = 0 },
    .{ .name = "PAD SUSTAIN", .initial = 66, .min = 0 },
    .{ .name = "SECOND RISE", .initial = 51, .min = 0 },
    .{ .name = "LATE LEVEL", .initial = 82, .min = 0 },
    .{ .name = "PAD RELEASE", .initial = 44, .min = 0 },
    .{ .name = "PAD CURVE", .initial = 20, .min = -100 },
    .{ .name = "STEP GLIDE", .initial = 40, .min = 0 },
    .{ .name = "STEP TO X", .initial = 18, .min = -100 },
    .{ .name = "STEP TO Y", .initial = -22, .min = -100 },
    .{ .name = "LFO SCAN", .initial = 32, .min = -100 },
    .{ .name = "LFO VOWEL", .initial = 28, .min = -100 },
    .{ .name = "SLIDE SCAN", .initial = 26, .min = -100 },
    .{ .name = "PATTERN SEED", .initial = 42, .min = 0 },
};
const Voice = struct {
    order: u64 = 0,
    down: bool = false,
    key: u7 = 0,
    env: pad.Envelope = .{},
    wave: synth.Wavetable = .{},
    land: synth.Terrain = .{},
    choir: synth.Choir = .{},
    modal: synth.Modal = .{},
    pipe: synth.Pipe = .{},
};
voices: [6]Voice = undefined,
divider: Divider = undefined,
rate: f32,
cursor: std.atomic.Value(u32) = .init(0),
tune: [6]f32 = @splat(1),
active: bool = false,
phase: [2]f64 = @splat(0),
lfo: [2]f32 = @splat(0),
pattern: pad.Pattern = .{},
seed: u32 = 0,
tone: Pair = @splat(0),
pcm: Pair = @splat(0),
prev: Pair = @splat(0),
clock: f32 = 0,
pub fn init(rate: f32) Self {
    synth.Wavetable.prepare();
    synth.Terrain.prepare();
    return .{ .rate = rate };
}
pub fn clear(s: *Self) void {
    if (s.active) s.cursor.store(0, .monotonic);
    s.active = false;
}
fn both(v: f32) Pair {
    return @splat(v);
}
fn sq(x: f32) f32 {
    return x * x;
}
fn id(v: f32) usize {
    return @intFromFloat(@round(v));
}
fn select(comptime E: type, x: f32) E {
    return @fromBackingInt(@intCast(id(x)));
}
pub fn render(s: *Self, raw: []const f32, rack: *const @import("cl1/poly.zig").Rack, left: []f32, right: []f32, bpm: f64) void {
    if (raw[0] <= 0) {
        s.clear();
        return;
    }
    const rate = s.rate;
    var p: [80]f32 = undefined;
    for (&p, raw) |*v, x| v.* = 0.01 * x;
    if (!s.active) {
        s.divider = Divider.init(rate, 517);
        for (&s.voices) |*v| {
            v.order = 0;
            v.down = false;
            v.env = .{};
        }
        s.phase = .{ 0, 0.25 };
        s.lfo = @splat(0);
        s.seed = 999;
        s.tone = @splat(0);
        s.pcm = @splat(0);
        s.prev = @splat(0);
        s.clock = 0;
        s.active = true;
    }
    const seed: u32 = @intCast(id(raw[79]));
    if (seed != s.seed) {
        s.seed = seed;
        s.pattern = .{ .seed = seed *% 0x9e3779b9 };
    }
    const n = left.len;
    const frames: f32 = @floatFromInt(n);
    const beats = std.math.clamp(bpm, 1, 999) * frames / (60 * rate);
    for (&s.phase, &s.lfo, [_]usize{ 48, 51 }) |*ph, *z, j| {
        const value = synth.lfo.value(id(raw[j]), @min(0.99999994, @as(f32, @floatCast(ph.*))));
        z.* += (value - z.*) * (1 - @exp(-frames / (rate * 0.025)));
        ph.* += beats / synth.lfo.divisions[id(raw[j + 1])];
        ph.* -= @floor(ph.*);
    }
    const step = s.pattern.advance(beats / synth.lfo.divisions[id(raw[54])], p[56..64].*, p[55], 1 - @exp(-frames / (rate * (0.004 + 2 * sq(p[73])))));
    const a = s.lfo[0];
    const b = s.lfo[1];
    const xPos = unit(p[1] + 0.5 * a * p[50] + step * p[74]);
    const yPos = unit(p[2] + 0.5 * b * p[53] + step * p[75]);
    const w = pad.weights(xPos, yPos, p[3]);
    s.cursor.store(@as(u32, @intFromFloat(1000 * xPos)) | (@as(u32, @intFromFloat(1000 * yPos)) << 10) | ((@as(u32, s.pattern.index) + 1) << 20), .monotonic);
    const t = pad.Times{ .delay = 4 * sq(p[64]), .attack = 0.004 + 12 * sq(p[65]), .hold = 6 * sq(p[66]), .decay = 0.01 + 10 * sq(p[67]), .sustain = p[68], .rise = 0.01 + 16 * sq(p[69]), .late = p[70], .release = 0.02 + 14 * sq(p[71]), .curve = p[72] };
    const wt = synth.Wavetable.Setup.init(.{ .table = id(raw[16]), .position = p[17], .warp = select(synth.Wavetable.Warp, raw[18]), .amount = p[19], .copies = 2, .detune = 0.24 * p[20], .spread = p[21], .scatter = 0.12 * p[21] });
    const land = synth.Terrain.Params{ .path = select(synth.Terrain.Path, raw[22]), .morph = p[23], .x = unit(0.5 + 0.31 * a), .y = unit(0.5 + 0.32 * b) };
    const choir = synth.Choir.Params{ .vowel = p[24], .voice = p[25], .breath = p[26], .halo = p[27], .vibrato = p[28], .path = select(synth.Choir.Path, raw[29]), .hold = 0.04 + 5 * sq(p[30]), .glide = 0.02 + 5 * sq(p[31]), .spread = p[11] };
    const modal = synth.Modal.Params{ .body = select(synth.Modal.Body, raw[32]), .with = select(synth.Modal.With, raw[33]), .hard = p[34], .weight = p[35], .place = p[36], .ring = 0.15 + 9 * p[37], .damp = p[38], .split = p[39], .release = t.release, .spread = p[11] };
    const pipe = synth.Pipe.Params{ .blown = select(synth.Pipe.Blown, raw[41]), .air = p[42], .mouth = p[43], .bell = p[44], .blare = p[45], .sway = p[46], .breath = p[47], .release = t.release, .spread = p[11] };
    var sum: [64]Pair = @splat(@splat(0));
    for (&s.voices, &rack.slots, 0..) |*v, *slot, i| {
        const src = &slot.voice;
        const hz = std.math.clamp(if (src.base_hz > 0) src.base_hz else src.hz, 10, 0.45 * rate);
        if (v.down and (!src.gate or v.order != slot.order)) {
            s.divider.up(v.key);
            v.env.off();
            v.down = false;
            v.modal.release();
            v.pipe.release();
        }
        if (v.down and v.key != slot.note) {
            s.divider.up(v.key);
            v.key = @intCast(slot.note);
            s.divider.down(v.key, src.velocity);
        }
        if (src.gate and !v.down) {
            v.order = slot.order;
            v.key = @intCast(slot.note);
            v.down = true;
            s.divider.down(v.key, src.velocity);
            v.env.start();
            v.wave = .{};
            v.wave.restart(&wt);
            v.land = .{};
            v.land.restart();
            v.choir.start(&choir, i);
            v.modal = .{};
            v.modal.strike(&modal, hz * s.tune[4], src.velocity, rate);
            v.pipe = .{};
            v.pipe.start(src.velocity);
        }
        if (v.env.stage == .idle) continue;
        for (sum[0..n]) |*out| {
            const env = v.env.tick(t, 1 / rate);
            var y: Pair = @splat(0);
            if (p[5] > 0) y += v.wave.tick(&wt, hz * s.tune[1], a * p[76] + slot.expr.slide * p[78], rate) * both(0.19 * p[5] * w[1]);
            if (p[8] > 0) y += both(v.land.tick(&land, hz * s.tune[2], b * p[76], rate) * 0.22 * p[8] * w[1]);
            if (p[6] > 0) y += v.choir.tick(&choir, hz * s.tune[3], b * p[77], rate) * both(0.55 * p[6] * w[2]);
            y *= both(src.velocity);
            if (p[7] > 0 and p[40] < 1) y += v.modal.tick(&modal, hz * s.tune[4], src.pressure, rate) * both(0.45 * p[7] * (1 - p[40]) * w[3]);
            if (p[7] > 0 and p[40] > 0) y += v.pipe.tick(&pipe, hz * s.tune[5], src.pressure, rate) * both(0.37 * p[7] * p[40] * w[3]);
            if (rack.stack_count != 0) y *= Pair{ 1 + slot.pan, 1 - slot.pan } * both(rack.stack_gain);
            out.* += y * both(env);
        }
    }
    var div: [64]Pair = undefined;
    s.divider.render(&.{ .wave = select(Divider.Wave, raw[12]), .pwm = p[15], .drift = p[13], .cutoff = 400 + 9500 * sq(p[10]), .peaks = p[14], .peak = 250 + 650 * p[10], .sweep = 0.6, .spread = p[11], .attack = t.attack, .decay = t.decay, .sustain = t.sustain, .release = t.release, .bend = rack.channels[0].bend / 12 + @log2(s.tune[0]) }, div[0..n]);
    const tone = 1 - @exp(-std.math.tau * 500 * @exp2(5 * p[10]) / rate);
    for (left, right, sum[0..n], div[0..n]) |*l, *r, group, d| {
        const x = group + d * both(1.45 * p[4] * w[0]);
        s.tone += (x - s.tone) * both(tone);
        s.clock += @min(1, 24000 / rate);
        if (s.clock >= 1) {
            s.clock -= 1;
            s.prev = s.pcm;
            s.pcm = @round(@min(both(1), @max(both(-1), s.tone)) * both(32767)) / both(32767);
        }
        const vintage = s.prev + (s.pcm - s.prev) * both(s.clock);
        const mix = s.tone + (vintage - s.tone) * both(p[9]);
        const side = (mix[0] - mix[1]) * (p[11] - 0.5);
        const pair = Pair{ l.*, r.* } * both(1 - p[0]) + (mix + Pair{ side, -side }) * both(p[0]);
        l.* = std.math.clamp(pair[0], -0.98, 0.98);
        r.* = std.math.clamp(pair[1], -0.98, 0.98);
    }
}

test "S5.4 native pad engines sound independently and release on key up" {
    const T = std.testing;
    const s = try T.allocator.create(Self);
    defer T.allocator.destroy(s);
    s.* = init(48000);
    const Rack = @import("cl1/poly.zig").Rack;
    const model = @import("cl1/morph.zig").Model{ .data = @splat(0) };
    var rack = try Rack.init(&model, null, 48000);
    var p: [80]f32 = undefined;
    for (params, &p) |spec, *v| v.* = @floatFromInt(spec.initial);
    p[0] = 100;
    p[3] = 0;
    p[65] = 0;
    p[71] = 0;
    for ([_]usize{ 4, 5, 6, 7, 8, 40 }) |source| {
        s.clear();
        rack.panic();
        @memset(p[4..9], 0);
        p[40] = 0;
        p[source] = 100;
        if (source == 40) p[7] = 100;
        rack.hostNote(0, 1, 57, 0.92);
        for (&rack.slots) |*slot| if (slot.voice.gate) {
            slot.voice.hz = 220;
        };
        var energy: f32 = 0;
        for (0..220) |i| {
            if (i == 180) rack.hostNote(0, 1, 57, 0);
            var l: [64]f32 = @splat(0);
            var r: [64]f32 = @splat(0);
            s.render(&p, &rack, &l, &r, 120);
            for (l, r) |x, y| {
                try T.expect(std.math.isFinite(x) and std.math.isFinite(y));
                energy += @abs(x) + @abs(y);
            }
        }
        if (energy < 0.05) std.debug.print("Silent source {d}\n", .{source});
        try T.expect(energy > 0.05);
        for (&s.voices) |*v| try T.expect(!v.down and v.env.stage == .idle);
    }
}
