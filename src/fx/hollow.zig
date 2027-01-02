//! Mic Cabinet: a speaker in a box with a microphone in front of it. The speaker
//! has its resonance, the few places above where its cone breaks up, and the
//! fall of its treble. The box is open at the back or closed, the microphone
//! is one of three kinds, and it stands somewhere between the middle and the
//! edge of the cone, near or far. All of it is voiced by ear and by what is
//! generally known of such cabinets, not measured from one. Fossil plays the
//! measured response of a real one.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const both = d.both;
const Info = d.Info;
const Clock = d.Clock;
const Reader = d.Reader;
const Hollow = @This();

pub const Cab = enum {
    one_open,
    two_open,
    four_closed,
    one_bass,
    eight_bass,
    radio,
    pub const names = [_][]const u8{ "1x12 open", "2x12 open", "4x12 closed", "1x15 bass", "8x10 bass", "Radio" };
};
pub const Mic = enum {
    dynamic,
    ribbon,
    condenser,
    pub const names = [_][]const u8{ "Dynamic", "Ribbon", "Condenser" };
};

pub const info = Info{ .name = "Mic Cabinet", .what = "Speaker cabinet", .words = "cab speaker cabinet microphone guitar bass impulse dynamic ribbon condenser", .mix = 100, .params = &.{
    d.choice("CAB", &Cab.names, 2),
    d.choice("MIC", &Mic.names, 0),
    d.knob("EDGE", 30),
    d.range("DIST CM", 1, 100, 8),
    d.knob("ROOM", 10),
    d.knob("PUSH", 20),
    d.knob("SPREAD", 0),
    d.tenths("OUT DB", -240, 240, 0),
} };

const Band = struct { hz: f32, q: f32, db: f32 };
const Box = struct {
    /// Below the resonance nothing is moved. An open back also lets the front
    /// and the back of the cone cancel.
    low: f32,
    low_q: f32,
    cancel: f32,
    bands: [5]Band,
    high: f32,
};
fn box(c: Cab) Box {
    return switch (c) {
        .one_open => .{ .low = 95, .low_q = 0.9, .cancel = 120, .high = 5200, .bands = .{ .{ .hz = 115, .q = 1.5, .db = 3 }, .{ .hz = 900, .q = 1.2, .db = -3 }, .{ .hz = 2200, .q = 2, .db = 4 }, .{ .hz = 3800, .q = 3, .db = -4 }, .{ .hz = 4500, .q = 4, .db = 3 } } },
        .two_open => .{ .low = 85, .low_q = 0.9, .cancel = 90, .high = 5500, .bands = .{ .{ .hz = 105, .q = 1.5, .db = 3 }, .{ .hz = 500, .q = 1, .db = -3 }, .{ .hz = 2500, .q = 2, .db = 3 }, .{ .hz = 3600, .q = 3, .db = 4 }, .{ .hz = 4300, .q = 4, .db = -5 } } },
        .four_closed => .{ .low = 75, .low_q = 1.1, .cancel = 0, .high = 4800, .bands = .{ .{ .hz = 120, .q = 1.4, .db = 2 }, .{ .hz = 420, .q = 1, .db = -3 }, .{ .hz = 1400, .q = 1.5, .db = 3 }, .{ .hz = 2800, .q = 2, .db = 5 }, .{ .hz = 3600, .q = 4, .db = -6 } } },
        .one_bass => .{ .low = 45, .low_q = 0.9, .cancel = 0, .high = 3200, .bands = .{ .{ .hz = 80, .q = 1.2, .db = 4 }, .{ .hz = 300, .q = 1, .db = -2 }, .{ .hz = 900, .q = 1.5, .db = 3 }, .{ .hz = 2000, .q = 2, .db = -4 }, .{ .hz = 2600, .q = 3, .db = 2 } } },
        .eight_bass => .{ .low = 50, .low_q = 1.0, .cancel = 0, .high = 4500, .bands = .{ .{ .hz = 90, .q = 1.2, .db = 3 }, .{ .hz = 500, .q = 1, .db = -3 }, .{ .hz = 1800, .q = 1.5, .db = 3 }, .{ .hz = 3000, .q = 2, .db = 2 }, .{ .hz = 4000, .q = 3, .db = -2 } } },
        .radio => .{ .low = 350, .low_q = 1.2, .cancel = 250, .high = 3500, .bands = .{ .{ .hz = 420, .q = 2, .db = 3 }, .{ .hz = 700, .q = 1.5, .db = -6 }, .{ .hz = 1200, .q = 2, .db = 6 }, .{ .hz = 2500, .q = 3, .db = 4 }, .{ .hz = 3000, .q = 4, .db = -3 } } },
    };
}

const filters = 12;
/// One microphone in front of the speaker.
const Way = struct {
    setups: [filters]d.Svf.Setup = @splat(.{}),
    used: usize = 0,
    fn add(w: *Way, s: d.Svf.Setup) void {
        w.setups[w.used] = s;
        w.used += 1;
    }
    fn set(w: *Way, b: Box, mic: Mic, edge: f32, cm: f32, rate: f32) void {
        w.used = 0;
        w.add(.init(.high, b.low, b.low_q, 0, rate));
        if (b.cancel > 0) w.add(.init(.high, b.cancel, 0.5, 0, rate));
        // Towards the edge of the cone the treble and its peaks give way.
        for (b.bands) |band| w.add(.init(.bell, band.hz, band.q, if (band.hz > 1800) band.db * (1 - 0.6 * edge) else band.db, rate));
        const top = b.high * (1 - 0.45 * edge);
        w.add(.init(.low, top, 0.9, 0, rate));
        w.add(.init(.low, top * 1.15, 0.6, 0, rate));
        // Close up, a microphone that has a side to it lifts the bass.
        const near = std.math.clamp(1 - cm / 30, 0, 1);
        const lift: f32 = switch (mic) {
            .dynamic => 6 * near,
            .ribbon => 8 * near + 1,
            .condenser => 3 * near,
        };
        w.add(.init(.low_shelf, 160, 0.7, lift - 2, rate));
        w.add(switch (mic) {
            .dynamic => .init(.bell, 5500, 1, 4 - 0.02 * cm, rate),
            .ribbon => .init(.high_shelf, 3500, 0.6, -5 - 0.02 * cm, rate),
            .condenser => .init(.high_shelf, 8000, 0.7, 2.5 - 0.03 * cm, rate),
        });
    }
};

/// What the speaker and the first microphone do to a click, without the room,
/// for the picture on the panel.
pub fn impulse(cab: Cab, mic: Mic, edge: f32, cm: f32, rate: f32, out: []f32) void {
    var way = Way{};
    way.set(box(cab), mic, edge, cm, rate);
    var states: [filters]d.Svf = @splat(.{});
    for (out, 0..) |*y, i| {
        var v = both(if (i == 0) 1 else 0);
        for (states[0..way.used], way.setups[0..way.used]) |*state, *setup| v = state.tick(setup, v);
        y.* = v[0];
    }
}

/// The first walls that a microphone hears after the speaker itself.
const walls = [5][2]f32{ .{ 3.1, 0.5 }, .{ 7.9, -0.38 }, .{ 12.7, 0.3 }, .{ 19.3, -0.22 }, .{ 27.1, 0.17 } };

line: d.Line,
/// What the microphones hear of the speaker, for the walls to give back.
heard: d.Line,
ways: [2]Way = @splat(.{}),
states: [2][filters]d.Svf = @splat(@splat(.{})),
air: d.Svf = .{},
air_setup: d.Svf.Setup = .{},
bass: d.Svf = .{},
bass_setup: d.Svf.Setup = .{},
rate: f32,
room: f32 = 0,
push: f32 = 0,
spread: f32 = 0,
/// How far the second microphone stands behind the first, in frames.
apart: f32 = 0,
heat: Pair = both(0),
warm: f32 = 0,
out: f32 = 1,

pub fn init(alloc: std.mem.Allocator, rate: f32) !Hollow {
    var line = try d.Line.init(alloc, rate * 0.05);
    errdefer line.deinit(alloc);
    return .{ .line = line, .heard = try .init(alloc, rate * 0.05), .rate = rate };
}
pub fn deinit(s: *Hollow, alloc: std.mem.Allocator) void {
    s.line.deinit(alloc);
    s.heard.deinit(alloc);
}
pub fn begin(s: *Hollow, p: Reader(info.params), c: *const Clock) void {
    const cab: Cab = @fromBackingInt(@intCast(p.pick("CAB")));
    const mic: Mic = @fromBackingInt(@intCast(p.pick("MIC")));
    const b = box(cab);
    const edge = p.part("EDGE");
    const cm = p.get("DIST CM");
    s.spread = p.part("SPREAD");
    s.ways[0].set(b, mic, edge, cm, c.rate);
    // The second stands further out and further back.
    s.ways[1].set(b, mic, @min(1, edge + 0.4 * s.spread), cm + 20 * s.spread, c.rate);
    s.apart = 0.00035 * s.spread * c.rate;
    s.room = p.part("ROOM") * (0.3 + 0.7 * @min(1, cm / 40));
    s.push = p.part("PUSH");
    s.air_setup = .init(.low, 3200, 0.6, 0, c.rate);
    s.bass_setup = .init(.low, 180, 0.7, 0, c.rate);
    s.warm = d.reach(60, c.rate);
    s.out = p.gain("OUT DB") * 0.85;
}

pub fn tick(s: *Hollow, x: Pair, _: Pair, _: f32) Pair {
    var v = x;
    if (s.push > 0) {
        // A cone that travels far bends the lows, and a voice coil that gets
        // hot takes less.
        const low = s.bass.tick(&s.bass_setup, v);
        const k = both(1 + 5 * s.push);
        v += (d.tanh(low * k) / k - low) * both(s.push * 1.5);
        s.heat += (v * v - s.heat) * both(s.warm * 0.1);
        v *= both(1) / (both(1) + s.heat * both(s.push * 1.5));
        v = d.tanh(v * both(1 + s.push)) / both(1 + s.push * 0.5);
    }
    s.line.push(v);
    var y = v;
    const later = if (s.apart > 0) s.line.read(s.apart) else v;
    y = .{ v[0], later[1] };
    for (0..s.ways[0].used) |i| {
        // The same kind of filter on both sides, set up for each microphone.
        const left = s.states[0][i].tick(&s.ways[0].setups[i], both(y[0]))[0];
        const right = s.states[1][i].tick(&s.ways[1].setups[i], both(y[1]))[0];
        y = .{ left, right };
    }
    // The walls give back what came out of the speaker, not what went into it.
    s.heard.push(y);
    if (s.room > 0) {
        var back = both(0);
        for (walls, 0..) |w, i| {
            const at = w[0] * s.rate / 1000;
            const late = s.heard.read(at);
            back += (if (i % 2 == 0) late else d.swap(late)) * both(w[1]);
        }
        y += s.air.tick(&s.air_setup, back) * both(s.room * 0.6);
    }
    return y * both(s.out);
}
