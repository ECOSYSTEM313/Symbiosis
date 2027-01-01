//! Wave 16. All storage and factory tables are prepared before graph publication.
//! Audio reads immutable banks and keeps two spectral cycles per oscillator/voice.
const std = @import("std");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const Voices = @import("voices.zig");
const Axis = @import("midi").Mpe.Axis;
const User = @import("wave16_user.zig");
pub const P = @import("wave16_params.zig");
pub const Bank = @import("wave16_bank.zig");
pub const Table = @import("wave16_table.zig");
pub const Patches = @import("wave16_patches.zig");
const Self = @This();
const Pair = sig.Pair;
const both = sig.both;
const Atomic = std.atomic.Value;
const tau = std.math.tau;
const max_voices = 16;
const quantum = 64;
const full: f32 = 4294967296.0;

fn fl(i: anytype) f32 {
    return @floatFromInt(i);
}
fn clip(x: f32) f32 {
    return std.math.clamp(x, 0, 1);
}
fn signed(x: f32) f32 {
    return std.math.clamp(x, -1, 1);
}
fn bounded(x: f32) f32 {
    return if (std.math.isFinite(x)) signed(x) else 0;
}
fn sat(x: Pair) Pair {
    return x / (both(1) + @abs(x));
}
pub fn lfo(shape: usize, p: f32) f32 {
    return switch (shape) {
        0 => @sin(tau * p),
        1 => 1 - 4 * @abs(p - 0.5),
        2 => 2 * p - 1,
        else => if (p < 0.5) @as(f32, 1) else -1,
    };
}
// Reduce to the centered fractional cycle before the signed conversion.
// This also covers integral PM offsets and arbitrarily deep negative offsets.
pub fn offset(cycles: f32) u32 {
    const x = cycles - @floor(cycles);
    return @intFromFloat(@min(x, 0.99999994) * full);
}
pub fn advance(phase: u32, cycles: f32) u32 {
    const inc: i32 = @intFromFloat(@round(std.math.clamp(cycles, -0.49, 0.49) * full));
    return phase +% @as(u32, @bitCast(inc));
}

const Factory = struct {
    tables: [Bank.names.len - 1]*Table,
    // These immutable tables are shared by all sessions, including previews.
    var ready = Atomic(?*Factory).init(null);
    fn init() !*const Factory {
        if (ready.load(.acquire)) |bank| return bank;
        const a = std.heap.page_allocator;
        const b = try a.create(Factory);
        var made: usize = 0;
        defer if (made != Bank.names.len - 1) {
            for (b.tables[0..made]) |t| t.destroy();
            a.destroy(b);
        };
        const data = try a.alloc(f32, Bank.frames * Table.size);
        defer a.free(data);
        for (&b.tables, 0..) |*dst, i| {
            Bank.fill(i, data);
            dst.* = try Table.create(a, data, .peak);
            made += 1;
        }
        if (ready.cmpxchgStrong(null, b, .acq_rel, .acquire)) |winner| {
            for (b.tables) |t| t.destroy();
            a.destroy(b);
            return winner.?;
        }
        return b;
    }
};
const Env = struct {
    stage: enum { idle, attack, decay, release } = .idle,
    value: f32 = 0,
    const Coeff = struct {
        a: f32,
        d: f32,
        s: f32,
        r: f32,
        fn make(rate: f32, ms: f32, d: f32, s: f32, r: f32) Coeff {
            return .{ .a = 1000 / (ms * rate), .d = 1 - @exp(-6000 / (d * rate)), .s = s * 0.01, .r = 1 - @exp(-9200 / (r * rate)) };
        }
    };
    fn step(e: *Env, c: Coeff, held: bool) f32 {
        if (!held and e.stage != .idle) e.stage = .release;
        switch (e.stage) {
            .idle => {},
            .attack => {
                e.value = @min(e.value + c.a, 1);
                if (e.value >= 1) e.stage = .decay;
            },
            .decay => e.value += (c.s - e.value) * c.d,
            .release => {
                e.value -= e.value * c.r;
                if (e.value < 0.0001) e.* = .{};
            },
        }
        return e.value;
    }
};
const SVF = struct {
    ic1: Pair = both(0),
    ic2: Pair = both(0),
    fn tick(f: *SVF, input: Pair, g: f32, k: f32, kind: usize) Pair {
        const v1 = (f.ic1 + (input - f.ic2) * both(g)) * both(1 / (1 + g * (g + k)));
        const v2 = f.ic2 + v1 * both(g);
        f.ic1 = both(2) * v1 - f.ic1;
        f.ic2 = both(2) * v2 - f.ic2;
        return switch (kind) {
            0 => v2,
            1 => v1,
            2 => input - v1 * both(k) - v2,
            3 => input - v1 * both(k),
            else => input,
        };
    }
};
const Osc = struct {
    phase: [4]u32 = @splat(0),
    pos: f32 = 0,
    amount: f32 = 0,
    level: f32 = 0,
    hz: f32 = 0,
    target: f32 = 0,
    pitch_step: f32 = 0,
    pos_step: f32 = 0,
    warp: Table.Warp = .none,
    old_pos: f32 = -10,
    old_amount: f32 = 0,
    last_mip: f32 = -10,
    revision: u64 = 0,
    index: usize = 0,
    bits: [2]u4 = .{ 0, 0 },
    current: u1 = 0,
    fade: usize = 0,
    fn refresh(o: *Osc, c: *const Config, lane: usize, buf: *Cycles, scratch: *Table.Scratch, hz: f32, pos: f32, amount: f32, fresh: bool) void {
        const mode = c.warp[lane];
        const t = c.table[lane];
        const level = Table.mip(hz, c.rate);
        const changed = c.index[lane] != o.index or c.revision[lane] != o.revision;
        o.pos_step = (pos - o.pos) / quantum;
        if (fresh or changed) {
            o.pos = pos;
            o.pos_step = 0;
        }
        o.amount = amount;
        o.level = level;
        if (mode != o.warp or changed or (mode != .none and
            (@abs(pos - o.old_pos) > 0.0001 or @abs(amount - o.old_amount) > 0.0001 or @abs(level - o.last_mip) > 0.002)))
        {
            o.index = c.index[lane];
            o.revision = c.revision[lane];
            o.warp = mode;
            o.old_pos = pos;
            o.old_amount = amount;
            o.last_mip = level;
            o.current ^= 1;
            o.bits[o.current] = if (mode == .none) 0 else t.warpShort(&buf[o.current], scratch, pos, mode, amount, hz, c.rate);
            o.fade = if (fresh or (o.bits[0] == 0 and o.bits[1] == 0)) 0 else quantum;
        }
    }
    inline fn one(o: *const Osc, t: *const Table, b: *const Cycles, p: u32, which: u1) f32 {
        return if (o.bits[which] == 0) t.sample(o.pos, o.level, p) else Table.readShort(&b[which], o.bits[which], p);
    }
    inline fn read(o: *const Osc, t: *const Table, b: *const Cycles, p: u32) f32 {
        const v = o.one(t, b, p, o.current);
        if (o.fade == 0) return v;
        return v + (o.one(t, b, p, o.current ^ 1) - v) * (fl(o.fade) / quantum);
    }
    fn tick(o: *Osc) void {
        o.fade -|= 1;
        o.hz += o.pitch_step;
        o.pos = clip(o.pos + o.pos_step);
    }
};
const Cycles = [2]Table.Frame;
const Cache = [2]Cycles;
const Route = struct { from: usize, to: usize, amount: f32 };
const Config = struct {
    rate: f32,
    data: [P.base]f32,
    table: [2]*const Table,
    index: [2]usize,
    revision: [2]u64,
    warp: [2]Table.Warp,
    ratio: [2]f32,
    unison: usize,
    detune: [4]f32,
    pan: [4]Pair,
    cross: usize,
    filter: usize,
    env: [2]Env.Coeff,
    shapes: [2]usize,
    lfo_inc: [2]f32,
    routes: [P.slots]Route,
    n: usize,
    inline fn val(c: *const Config, id: P.Id) f32 {
        return c.data[P.ix(id)];
    }
    inline fn unit(c: *const Config, id: P.Id) f32 {
        return c.val(id) * 0.01;
    }
    fn update(c: *Config, self: *Self, m: *Module) void {
        c.rate = m.rate;
        for (&c.data, 0..) |*v, i| v.* = if (P.params[i].log) @exp2(m.smooth[i]) else m.smooth[i];
        for (0..2) |lane| {
            const j = 7 * lane;
            const index: usize = @intCast(m.nearest(j));
            const user = self.user.audio(lane);
            const revision = if (index < self.factory.tables.len) 0 else self.user.audioRevision(lane);
            // A dry reader switches at the block boundary, even when its
            // control quantum starts later. Cached spectral cycles already fade.
            if (self.used != 0 and (index != c.index[lane] or revision != c.revision[lane])) {
                for (self.voices[0..self.used]) |*v| {
                    const o = &v.osc[lane];
                    if (v.awake and (o.bits[o.current] == 0 or (o.fade != 0 and o.bits[o.current ^ 1] == 0))) v.tail.hold();
                }
            }
            c.table[lane] = if (index < self.factory.tables.len) self.factory.tables[index] else user orelse self.factory.tables[0];
            c.revision[lane] = revision;
            c.index[lane] = index;
            c.warp[lane] = @fromBackingInt(@intCast(m.nearest(j + 5)));
            c.ratio[lane] = @exp2((c.data[j + 2] + c.data[j + 3] * 0.01) / 12);
            const start = P.ix(.attack) + 4 * lane;
            c.env[lane] = .make(m.rate, c.data[start], c.data[start + 1], c.data[start + 2], c.data[start + 3]);
            const shape = P.ix(.shape1) + 2 * lane;
            c.shapes[lane] = @intCast(m.nearest(shape));
            c.lfo_inc[lane] = c.data[shape + 1] * 0.01 / m.rate;
        }
        c.unison = @intCast(m.nearest(P.ix(.unison)));
        const gain = 1 / @sqrt(fl(c.unison));
        for (0..c.unison) |j| {
            const x = if (c.unison == 1) 0 else 2 * fl(j) / fl(c.unison - 1) - 1;
            c.detune[j] = @exp2(x * c.val(.detune) / 1200);
            const ang = (1 + x * c.unit(.spread)) * tau / 8;
            c.pan[j] = Pair{ @cos(ang), @sin(ang) } * both(gain);
        }
        c.cross = @intCast(m.nearest(P.ix(.cross)));
        c.filter = @intCast(m.nearest(P.ix(.filter)));
        c.n = 0;
        for (0..P.slots) |i| {
            const j = P.route(i);
            const source = m.nearest(j);
            if (source == 0 or @abs(m.smooth[j + 2]) < 0.001) continue;
            c.routes[c.n] = .{ .from = @intCast(source), .to = @intCast(m.nearest(j + 1)), .amount = m.smooth[j + 2] * 0.01 };
            c.n += 1;
        }
    }
};
const Mods = std.enums.EnumArray(P.Dest, f32);
// Only hold a sample. The previous user table may already have been retired.
const Tail = struct {
    const length = 32;
    last: Pair = both(0),
    from: Pair = both(0),
    left: u8 = 0,

    fn hold(t: *Tail) void {
        t.from = t.last;
        t.left = length;
    }
    fn mix(t: *Tail, sample: Pair) Pair {
        t.last = sample;
        if (t.left > 0) {
            t.last += (t.from - sample) * both(fl(t.left) / length);
            t.left -= 1;
        }
        return t.last;
    }
};
const Voice = struct {
    since: u64 = 0,
    awake: bool = false,
    age: u32 = 0,
    amp: Env = .{},
    env: Env = .{},
    svf: SVF = .{},
    osc: [2]Osc = @splat(.{}),
    lfos: [2]f32 = @splat(0),
    noise: u32 = 1,
    sub_phase: u32 = 0,
    pitch: f32 = 0,
    velocity: f32 = 0,
    random: f32 = 0,
    sub_hz: f32 = 0,
    cutoff: f32 = 0,
    resonance: f32 = 0,
    drive: f32 = 0,
    depth: f32 = 0,
    levels: [2]f32 = .{ 0, 0 },
    balance: Pair = both(1),
    history: [5]Pair = @splat(both(0)),
    tail: Tail = .{},
    fn start(v: *Voice, since: u64, pitch: f32, velocity: f32, seed: u32) void {
        // Keep filter and amplitude continuous when stealing a sounding voice.
        const old = v.amp.value;
        const svf = v.svf;
        var tail = if (v.awake) v.tail else Tail{};
        if (v.awake) tail.hold();
        v.* = .{ .since = since, .awake = true, .pitch = pitch, .velocity = velocity, .noise = seed | 1, .svf = svf, .tail = tail };
        v.amp = .{ .stage = .attack, .value = old };
        v.env.stage = .attack;
        v.random = v.white();
        for (&v.osc) |*o| {
            for (1..4) |i| {
                _ = v.white();
                o.phase[i] = v.noise;
            }
        }
    }
    fn white(v: *Voice) f32 {
        var n = v.noise;
        n ^= n << 13;
        n ^= n >> 17;
        n ^= n << 5;
        v.noise = n;
        return fl(@as(i32, @bitCast(n))) / 2147483648;
    }
    fn controls(v: *Voice, self: *Self, cache: *Cache, key: anytype, cv: [4]f32) void {
        const c = &self.config;
        const fresh = v.age == 0;
        const sources = std.enums.EnumArray(P.Source, f32).init(.{
            .off = 0,
            .lfo1 = lfo(c.shapes[0], v.lfos[0]),
            .lfo2 = lfo(c.shapes[1], v.lfos[1]),
            .amp = v.amp.value,
            .env = v.env.value,
            .velocity = v.velocity,
            .key = signed((v.pitch - 60) / 60),
            .wheel = self.keys.modulation.target(key.lane),
            .pressure = @max(key.press, key.axes[@backingInt(Axis.pressure)], self.keys.pressure.target(key.lane)),
            .slide = key.axes[@backingInt(Axis.slide)],
            .timbre = key.axes[@backingInt(Axis.timbre)],
            .cv1 = cv[2],
            .cv2 = cv[3],
            .macro1 = c.unit(.macro1),
            .macro2 = c.unit(.macro2),
            .random = v.random,
        });
        comptime std.debug.assert(sources.values.len == P.sources.len);
        var mod = Mods.initFill(0);
        for (c.routes[0..c.n]) |r| mod.values[r.to] += sources.values[r.from] * r.amount;
        const pitch = v.pitch + cv[0] * 12 + self.keys.bend.target(key.lane) * c.val(.bend) + 12 * (key.axes[@backingInt(Axis.pitch)] + mod.get(.pitch));
        const hz = @min(0.48 * c.rate, 440 * @exp2((std.math.clamp(pitch, -96, 160) - 69) / 12));
        v.sub_hz = hz * 0.5;
        v.depth = clip(c.unit(.depth) + mod.get(.depth));
        const bias = switch (c.cross) {
            1 => 1 + v.depth * 4,
            2 => 1 + tau * v.depth * 2 * c.ratio[1] / c.ratio[0],
            else => 1,
        };
        for (&v.osc, 0..) |*o, lane| {
            const j = lane * 7;
            const pos = clip(c.data[j + 1] * 0.001 + mod.get(if (lane == 0) .pos_a else .pos_b));
            const amount = signed(c.data[j + 6] * 0.01 + mod.get(if (lane == 0) .amount_a else .amount_b));
            v.levels[lane] = clip(c.data[j + 4] * 0.01 + mod.get(if (lane == 0) .level_a else .level_b));
            const freq = @min(c.rate * 0.48, hz * c.ratio[lane]);
            o.target = freq;
            if (fresh) o.hz = freq;
            o.pitch_step = (freq - o.hz) / quantum;
            // During a downward glide the first sample still has the old pitch.
            const top = @min(0.485 * c.rate, @max(o.hz, freq) * c.detune[c.unison - 1] * (if (lane == 0) bias else 1));
            o.refresh(c, lane, &cache[lane], &self.scratch, top, pos, amount, fresh);
        }
        const f = c.val(.cutoff) * @exp2(std.math.clamp(cv[1] + 5 * (mod.get(.cutoff) + v.env.value * c.unit(.env_depth)), -12, 12));
        v.cutoff = @tan(std.math.pi * std.math.clamp(f / c.rate, 0.0001, 0.45));
        v.resonance = 2 - 1.94 * clip(c.unit(.resonance) + mod.get(.resonance));
        v.drive = 1 + 5 * clip(c.unit(.drive) + mod.get(.drive));
        const pan = signed(mod.get(.pan));
        const level = clip(c.unit(.volume) + mod.get(.volume)) * (1 - (1 - v.velocity) * c.unit(.velocity));
        v.balance = Pair{ @sqrt(1 - pan), @sqrt(1 + pan) } * both(level);
    }
    // B is read first even at zero mixer level. PM offsets only the read
    // position. TZFM can reverse the signed phase increment through zero.
    inline fn pair(v: *Voice, c: *const Config, cache: *const Cache) Pair {
        var sum = both(0);
        const a = &v.osc[0];
        const b = &v.osc[1];
        for (0..c.unison) |j| {
            const speed = c.detune[j] * 0.5 / c.rate;
            const mod = b.read(c.table[1], &cache[1], b.phase[j]);
            b.phase[j] = advance(b.phase[j], b.hz * speed);
            const pm = if (c.cross == 2) offset(2 * v.depth * mod) else 0;
            var sample = a.read(c.table[0], &cache[0], a.phase[j] +% pm);
            const fm = if (c.cross == 1) 1 + 4 * v.depth * mod else 1;
            a.phase[j] = advance(a.phase[j], a.hz * speed * fm);
            if (c.cross == 3) sample *= 1 + v.depth * (mod - 1);
            sum += both(sample * v.levels[0] + mod * v.levels[1]) * c.pan[j];
        }
        return sum;
    }
    fn render(v: *Voice, c: *const Config, cache: *const Cache) Pair {
        // 2x local oscillator oversampling and symmetric half-band decimation.
        const a = v.pair(c, cache);
        const b = v.pair(c, cache);
        const h = &v.history;
        const filtered = (a + h[2]) * both(-0.0456359) + (h[0] + h[1]) * both(0.2956359) + h[4] * both(0.5);
        h.* = .{ a, h[0], h[1], b, h[3] };
        const sub = @sin(tau * fl(v.sub_phase) / full) * c.unit(.sub);
        v.sub_phase = advance(v.sub_phase, v.sub_hz / c.rate);
        const input = filtered + both(sub + v.white() * c.unit(.noise) * 0.4);
        const out = v.svf.tick(sat(input * both(v.drive)), v.cutoff, v.resonance, c.filter);
        for (&v.osc) |*o| o.tick();
        for (&v.lfos, c.lfo_inc) |*phase, inc| {
            phase.* += inc;
            phase.* -= @floor(phase.*);
        }
        v.age +%= 1;
        return v.tail.mix(out * v.balance * both(v.amp.value));
    }
};

pub const Display = struct {
    count: Atomic(u32) = .init(0),
    held: [2]Atomic(u64) = @splat(.init(0)),
    pos: [2]Atomic(f32) = @splat(.init(0)),
    warp: [2]Atomic(f32) = @splat(.init(0)),
    env: Atomic(f32) = .init(0),
    freq: Atomic(f32) = .init(0),
    scope: [512]Atomic(f32) = @splat(.init(0)),
    cursor: Atomic(u32) = .init(0),
};
factory: *const Factory,
user: User,
keys: Voices,
used: usize,
voices: [max_voices]Voice,
cache: [max_voices]Cache,
scratch: Table.Scratch,
config: Config,
seed: u32,
dc: Pair,
display: Display,
// Main-thread panel state.
page: usize,
program: usize,
program_bank: usize,
matrix_page: usize,
rack_page: usize,
mod_env: bool,
norm: Table.Norm,
view: [2]usize,

pub fn create(a: std.mem.Allocator, id: u32) !*Self {
    const bank = try Factory.init();
    const self = try a.create(Self);
    self.factory = bank;
    self.user = .{};
    self.keys = .{};
    self.used = 0;
    for (&self.voices) |*v| v.* = .{};
    self.dc = both(0);
    self.seed = id *% 0x27d4eb2d;
    self.display = .{};
    self.page = 0;
    self.program = 0;
    self.program_bank = 0;
    self.matrix_page = 0;
    self.rack_page = 0;
    self.mod_env = false;
    self.norm = .peak;
    self.view = .{ 0, 0 };
    return self;
}
pub fn destroy(self: *Self, a: std.mem.Allocator) void {
    self.user.deinit(a);
    a.destroy(self);
}
pub fn preview(self: *const Self, lane: usize, which: usize) *const Table {
    return if (which < self.factory.tables.len) self.factory.tables[which] else self.user.table(lane) orelse self.factory.tables[0];
}

pub fn process(self: *Self, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    const c = &self.config;
    if (from == 0) {
        if (in.rewired) {
            self.keys.clear();
            for (&self.voices) |*v| v.* = .{};
            self.dc = both(0);
        }
        _ = m.follow(ctx.frames);
        c.update(self, m);
        if (self.keys.retune(ctx.tuning)) for (&self.voices, &self.keys.list) |*v, *key| {
            if (key.note) |n| v.pitch = self.keys.pitchOf(n.pitch);
        };
        const n: usize = @intCast(m.nearest(P.ix(.voices)));
        if (self.used != n) {
            if (self.used != 0) self.keys.recallLast(n);
            for (self.voices[@min(n, self.used)..]) |*v| v.* = .{};
            self.used = n;
        }
    }
    const lists = in.notes[0..in.note_count];
    const events = for (lists) |l| {
        if (l.count != 0 or l.turns != 0) break true;
    } else false;
    var cursor = self.display.cursor.load(.monotonic);
    var sounding: u32 = 0;
    var last: ?*Voice = null;
    for (from..to) |i| {
        if (events) self.keys.receive(lists, i, self.used, false);
        var sum = both(0);
        var max_env: f32 = 0;
        var mod: f32 = 0;
        sounding = 0;
        last = null;
        for (self.voices[0..self.used], self.keys.list[0..self.used], 0..) |*v, *key, k| {
            if (key.note) |note| {
                if (!v.awake or key.since != v.since) {
                    self.seed = self.seed *% 1664525 +% 1013904223;
                    v.start(key.since, self.keys.pitchOf(note.pitch), key.velocity, self.seed);
                }
            }
            if (!v.awake) continue;
            const amp = v.amp.step(c.env[0], key.note != null);
            _ = v.env.step(c.env[1], key.note != null);
            if (v.amp.stage == .idle) {
                v.awake = false;
                v.svf = .{};
                continue;
            }
            if (v.age % quantum == 0) {
                const cv = [4]f32{ std.math.clamp(in.cvAt(1, 0, i), -10, 10), std.math.clamp(in.cvAt(2, 0, i), -10, 10), bounded(in.cvAt(3, 0, i)), bounded(in.cvAt(4, 0, i)) };
                v.controls(self, &self.cache[k], key, cv);
            }
            sum += v.render(c, &self.cache[k]);
            if (last == null or last.?.since < v.since) last = v;
            max_env = @max(amp, max_env);
            sounding += 1;
        }
        if (last) |v| mod = lfo(c.shapes[0], v.lfos[0]);
        self.dc += (sum - self.dc) * both(32 / m.rate);
        if (sounding == 0) self.dc = both(0);
        const out = sat((sum - self.dc) * both(0.8));
        m.out[0].audio.data[0][i] = out;
        m.out[1].cv.data[0][i] = max_env;
        m.out[2].cv.data[0][i] = mod;
        self.display.scope[cursor % 512].store((out[0] + out[1]) * 0.5, .monotonic);
        cursor +%= 1;
    }
    self.display.cursor.store(cursor, .release);
    var held: [2]u64 = .{ 0, 0 };
    for (self.keys.list[0..self.used]) |key| {
        if (key.note) |n| held[n.pitch / 64] |= @as(u64, 1) << @truncate(n.pitch);
    }
    for (&self.display.held, held) |*mask, bits| mask.store(bits, .monotonic);
    self.display.count.store(sounding, .monotonic);
    if (last) |v| {
        self.display.env.store(v.amp.value, .monotonic);
        self.display.freq.store(v.osc[0].hz, .monotonic);
        for (&v.osc, 0..) |*o, lane| {
            self.display.pos[lane].store(o.pos, .monotonic);
            self.display.warp[lane].store(o.amount, .monotonic);
        }
    }
}
test "Wave 16 signed increments and phase modulation wrap" {
    try std.testing.expectEqual(@as(u32, 12), advance(advance(12, -0.125), 0.125));
    try std.testing.expectEqual(@as(u32, 0), offset(-4));
    try std.testing.expectEqual(offset(0.25), offset(-2.75));
    try std.testing.expectEqual(@as(u32, 0x80000000), offset(2.5));
}
test {
    _ = @import("wave16_tests.zig");
}
