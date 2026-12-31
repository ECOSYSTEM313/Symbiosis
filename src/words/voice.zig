//! A speaking voice of our own: the sounds of words become the movements of a mouth,
//! and those become sound. A pulse from the throat, or a hiss, goes through resonances
//! that move as a mouth does.
//!
//! The method is formant synthesis, as Dennis Klatt describes it in "Software for a
//! cascade/parallel formant synthesizer" (1980), with his rules for how long sounds
//! last (1976) and the idea of the locus, to which the resonances point at a consonant
//! (Delattre, Liberman and Cooper, 1955). The figures for the sounds begin from what
//! is published about American speech and are otherwise our own.
const std = @import("std");
const phones = @import("phone.zig");
const Sound = phones.Sound;
const Phone = phones.Phone;
const Voice = @This();

/// Samples in a second.
pub const rate = 24000;
/// Samples between two looks at the mouth: 5 ms.
const step = rate / 200;

/// What follows a word.
pub const Break = enum { none, comma, stop, question };
pub const Word = struct { sounds: []const Sound, after: Break = .none };

/// Where the three lowest resonances are, in hertz.
const Shape = [3]f32;
const Kind = enum { vowel, glide, nasal, fricative, closure, burst, breath, pause };
/// A resonance of a hiss: where, how wide, how strong.
const Hiss = struct { at: f32 = 1000, wide: f32 = 1000, much: f32 = 0 };
const Noise = struct { high: [2]Hiss = .{ .{}, .{} }, flat: f32 = 0 };

/// A stretch of speech in which the mouth does one thing.
const Segment = struct {
    kind: Kind,
    phone: ?Phone = null,
    ms: f32,
    from: Shape = .{ 500, 1500, 2500 },
    to: Shape = .{ 500, 1500, 2500 },
    wide: Shape = .{ 60, 90, 150 },
    voice: f32 = 0,
    breath: f32 = 0,
    noise: Noise = .{},
    /// How open the way through the nose is.
    nose: f32 = 0,
    stress: bool = false,
    /// The last of its phrase.
    last: Break = .none,
};

const Vowel = struct { from: Shape, to: Shape, wide: Shape, long: f32, least: f32 };
fn vowel(p: Phone) Vowel {
    return switch (p) {
        .iy => .{ .from = .{ 310, 2020, 2960 }, .to = .{ 290, 2150, 2980 }, .wide = .{ 50, 180, 300 }, .long = 155, .least = 55 },
        .ih => .{ .from = .{ 400, 1800, 2570 }, .to = .{ 460, 1650, 2600 }, .wide = .{ 50, 100, 140 }, .long = 135, .least = 45 },
        .ey => .{ .from = .{ 500, 1750, 2520 }, .to = .{ 340, 2080, 2620 }, .wide = .{ 70, 100, 200 }, .long = 190, .least = 100 },
        .eh => .{ .from = .{ 530, 1700, 2500 }, .to = .{ 610, 1550, 2530 }, .wide = .{ 60, 90, 200 }, .long = 150, .least = 70 },
        .ae => .{ .from = .{ 620, 1690, 2430 }, .to = .{ 660, 1500, 2470 }, .wide = .{ 70, 140, 300 }, .long = 230, .least = 80 },
        .aa => .{ .from = .{ 700, 1220, 2600 }, .to = .{ 700, 1180, 2600 }, .wide = .{ 120, 80, 160 }, .long = 230, .least = 100 },
        .ao => .{ .from = .{ 590, 930, 2570 }, .to = .{ 620, 1010, 2580 }, .wide = .{ 90, 90, 150 }, .long = 220, .least = 100 },
        .ah => .{ .from = .{ 620, 1230, 2550 }, .to = .{ 610, 1250, 2550 }, .wide = .{ 80, 70, 140 }, .long = 140, .least = 60 },
        .ow => .{ .from = .{ 530, 1100, 2400 }, .to = .{ 400, 880, 2350 }, .wide = .{ 80, 70, 100 }, .long = 220, .least = 80 },
        .uh => .{ .from = .{ 450, 1100, 2350 }, .to = .{ 500, 1180, 2390 }, .wide = .{ 80, 100, 130 }, .long = 160, .least = 60 },
        .uw => .{ .from = .{ 350, 1200, 2240 }, .to = .{ 310, 930, 2220 }, .wide = .{ 65, 110, 140 }, .long = 210, .least = 70 },
        .er => .{ .from = .{ 470, 1310, 1600 }, .to = .{ 440, 1330, 1540 }, .wide = .{ 90, 60, 110 }, .long = 180, .least = 80 },
        .ay => .{ .from = .{ 710, 1180, 2550 }, .to = .{ 400, 1920, 2520 }, .wide = .{ 90, 90, 180 }, .long = 250, .least = 150 },
        .aw => .{ .from = .{ 690, 1300, 2500 }, .to = .{ 420, 920, 2360 }, .wide = .{ 90, 90, 160 }, .long = 260, .least = 100 },
        .oy => .{ .from = .{ 560, 920, 2420 }, .to = .{ 370, 1850, 2480 }, .wide = .{ 80, 90, 160 }, .long = 280, .least = 150 },
        else => unreachable,
    };
}
/// Where the second and third resonance point at a consonant, and how much of the
/// vowel beside it they keep.
fn locus(p: Phone, beside: Shape) Shape {
    const at: [2]f32, const keep: [2]f32 = switch (p) {
        .p, .b, .m, .f, .v => .{ .{ 800, 2150 }, .{ 0.65, 0.6 } },
        .th, .dh => .{ .{ 1400, 2600 }, .{ 0.4, 0.3 } },
        .t, .d, .n, .s, .z => .{ .{ 1750, 2700 }, .{ 0.4, 0.3 } },
        .sh, .zh, .ch, .jh => .{ .{ 1900, 2500 }, .{ 0.25, 0.2 } },
        // The back of the tongue goes where the vowel is.
        .k, .g, .ng => .{ .{ if (beside[1] > 1500) 2500 else 1400, if (beside[1] > 1500) 2900 else 2300 }, .{ 0.45, 0.3 } },
        else => .{ .{ beside[1], beside[2] }, .{ 1, 1 } },
    };
    return .{ 250, at[0] + keep[0] * (beside[1] - at[0]), at[1] + keep[1] * (beside[2] - at[1]) };
}
fn hissOf(p: Phone, beside: Shape) Noise {
    return switch (p) {
        .s, .z => .{ .high = .{ .{ .at = 5600, .wide = 1300, .much = 0.85 }, .{ .at = 8200, .wide = 2200, .much = 0.6 } } },
        .sh, .zh, .ch, .jh => .{ .high = .{ .{ .at = 2500, .wide = 500, .much = 0.75 }, .{ .at = 4200, .wide = 1200, .much = 0.45 } } },
        .f, .v => .{ .high = .{ .{ .at = 7600, .wide = 5000, .much = 0.1 }, .{} }, .flat = 0.09 },
        .th, .dh => .{ .high = .{ .{ .at = 6500, .wide = 2600, .much = 0.12 }, .{} }, .flat = 0.05 },
        .p, .b => .{ .high = .{ .{ .at = 900, .wide = 1200, .much = 0.45 }, .{} }, .flat = 0.12 },
        .t, .d => .{ .high = .{ .{ .at = 4200, .wide = 1500, .much = 0.75 }, .{ .at = 6500, .wide = 2500, .much = 0.35 } } },
        .k, .g => .{ .high = .{ .{ .at = std.math.clamp(beside[1] * 1.15, 1300, 3000), .wide = 350, .much = 0.9 }, .{ .at = 4300, .wide = 1500, .much = 0.2 } } },
        else => .{},
    };
}
fn voiced(p: Phone) bool {
    return switch (p) {
        .p, .t, .k, .f, .th, .s, .sh, .ch, .hh => false,
        else => true,
    };
}
/// Words that are passed over in speech.
fn light(sounds: []const Sound) bool {
    const all = [_][]const Phone{
        &.{ .dh, .ah },    &.{ .dh, .iy },     &.{.ah},           &.{ .ah, .n }, &.{ .ae, .n },
        &.{ .ah, .v },     &.{ .t, .uw },      &.{ .t, .ah },     &.{ .ih, .n }, &.{ .ae, .n, .d },
        &.{ .ah, .n, .d }, &.{ .ih, .z },      &.{ .ih, .t },     &.{ .ae, .t }, &.{ .f, .er },
        &.{ .f, .ao, .r }, &.{ .dh, .ae, .t }, &.{ .w, .ah, .z },
    };
    return for (all) |x| {
        if (x.len != sounds.len) continue;
        for (x, sounds) |a, b| if (a != b.phone) break else {} else break true;
    } else false;
}

/// The stretches of a text, before anybody knows how the neighbours change them.
fn plan(alloc: std.mem.Allocator, text: []const Word) !std.ArrayList(Segment) {
    var out: std.ArrayList(Segment) = .empty;
    errdefer out.deinit(alloc);
    for (text, 0..) |word, w| {
        const ends: Break = if (word.after != .none) word.after else if (w + 1 == text.len) .stop else .none;
        const weak = text.len > 1 and ends == .none and light(word.sounds);
        var vowels: usize = 0;
        var marked = false;
        var final: usize = 0;
        for (word.sounds, 0..) |s, i| if (s.vowel()) {
            vowels += 1;
            marked = marked or s.stress == .first;
            final = i;
        };
        var first = true;
        for (word.sounds, 0..) |s, i| {
            const p = s.phone;
            const before: ?Phone = if (i > 0) word.sounds[i - 1].phone else null;
            const after: ?Phone = if (i + 1 < word.sounds.len) word.sounds[i + 1].phone else null;
            // The last syllable of a phrase is drawn out.
            const drawn: f32 = if (ends != .none and i >= final) 1.35 else 1;
            if (s.vowel()) {
                const v = vowel(p);
                const stress = !weak and (s.stress == .first or !marked and first);
                first = false;
                var share: f32 = if (stress) 0.75 else 0.35;
                var least = if (stress) v.least else v.least * 0.6;
                if (weak) least *= 0.7;
                if (vowels > 1) share *= 0.8;
                if (i != final or ends == .none) share *= 0.75;
                if (after) |a| if (!a.vowel()) {
                    share *= if (voiced(a)) 1.15 else 0.75;
                };
                try out.append(alloc, .{ .kind = .vowel, .phone = p, .ms = (least + (v.long - least) * share) * drawn, .from = v.from, .to = v.to, .wide = v.wide, .voice = if (stress) 1 else 0.7, .stress = stress });
                continue;
            }
            // Consonants in a row are each a little shorter.
            const crowd: f32 = if (before != null and !before.?.vowel() or after != null and !after.?.vowel()) 0.8 else 1;
            const long = crowd * drawn;
            switch (p) {
                .p, .t, .k, .b, .d, .g => {
                    const v = voiced(p);
                    try out.append(alloc, .{ .kind = .closure, .phone = p, .ms = (if (v) @as(f32, 55) else 65) * long, .voice = if (v) 0.13 else 0 });
                    try out.append(alloc, .{ .kind = .burst, .phone = p, .ms = if (p == .k or p == .g) 22 else 12, .voice = if (v) 0.2 else 0 });
                    // A breath follows a hard stop, but not one after a hiss.
                    if (!v and before != .s and after != null and (after.?.vowel() or after.? == .r or after.? == .l or after.? == .w)) {
                        const stressed = for (word.sounds[i..]) |x| {
                            if (x.vowel()) break x.stress == .first;
                        } else false;
                        try out.append(alloc, .{ .kind = .breath, .phone = p, .ms = if (stressed) 55 else 25, .breath = 0.7 });
                    }
                },
                .ch, .jh => {
                    const v = voiced(p);
                    try out.append(alloc, .{ .kind = .closure, .phone = p, .ms = 45 * long, .voice = if (v) 0.13 else 0 });
                    try out.append(alloc, .{ .kind = .fricative, .phone = p, .ms = (if (v) @as(f32, 55) else 80) * long, .voice = if (v) 0.25 else 0 });
                },
                .s, .z, .sh, .zh, .f, .v, .th, .dh => {
                    const ms: f32 = switch (p) {
                        .s, .sh => 115,
                        .z, .zh => 80,
                        .f, .th => 100,
                        .v => 60,
                        else => 40,
                    };
                    try out.append(alloc, .{ .kind = .fricative, .phone = p, .ms = ms * long, .voice = if (voiced(p)) 0.4 else 0 });
                },
                // It has the shape of what comes after it.
                .hh => try out.append(alloc, .{ .kind = .breath, .phone = p, .ms = 75 * long, .breath = 0.8 }),
                .m, .n, .ng => {
                    const shape: Shape = switch (p) {
                        .m => .{ 270, 1100, 2150 },
                        .n => .{ 270, 1550, 2550 },
                        else => .{ 280, 2000, 2800 },
                    };
                    try out.append(alloc, .{ .kind = .nasal, .phone = p, .ms = (if (p == .ng) @as(f32, 85) else 70) * long, .from = shape, .to = shape, .wide = .{ 80, 200, 300 }, .voice = 0.5, .nose = 1 });
                },
                .l, .r, .w, .y => {
                    const shape: Shape = switch (p) {
                        .l => .{ 360, 1050, 2800 },
                        .r => .{ 330, 1100, 1450 },
                        .w => .{ 300, 650, 2200 },
                        else => .{ 270, 2150, 3000 },
                    };
                    try out.append(alloc, .{ .kind = .glide, .phone = p, .ms = 70 * long, .from = shape, .to = shape, .wide = .{ 70, 120, 200 }, .voice = if (p == .l) 0.6 else 0.7 });
                },
                else => unreachable,
            }
        }
        if (ends != .none and out.items.len > 0) {
            out.items[out.items.len - 1].last = ends;
            if (w + 1 < text.len) try out.append(alloc, .{ .kind = .pause, .ms = if (ends == .comma) 170 else 320 });
        }
    }
    color(out.items);
    return out;
}
/// The shape of the vowel beside a consonant: what comes next counts most, then what
/// was before.
fn vowelBeside(all: []const Segment, i: usize) Shape {
    for (all[i + 1 ..]) |x| {
        if (x.kind == .pause) break;
        if (x.kind == .vowel or x.kind == .glide) return x.from;
    }
    var k = i;
    while (k > 0) {
        k -= 1;
        if (all[k].kind == .vowel or all[k].kind == .glide) return all[k].to;
    }
    return .{ 500, 1500, 2500 };
}
/// Gives each consonant the shape that it has beside its vowel.
fn color(all: []Segment) void {
    for (all, 0..) |*s, i| {
        const p = s.phone orelse continue;
        if (s.kind == .vowel or s.kind == .nasal and p != .ng or s.kind == .glide) continue;
        const beside = vowelBeside(all, i);
        if (p == .hh or s.kind == .breath) {
            s.from = beside;
            s.to = beside;
            s.wide = .{ 250, 180, 250 };
            continue;
        }
        s.from = locus(p, beside);
        s.to = s.from;
        if (s.kind == .nasal) continue;
        s.noise = if (s.kind == .closure) .{} else hissOf(p, beside);
    }
}

/// So long the resonances take from one stretch into the next.
fn glide(a: Segment, b: Segment) f32 {
    if (a.kind == .pause or b.kind == .pause) return 0;
    if (a.kind == .glide or b.kind == .glide) return 80;
    if (a.kind == .vowel and b.kind == .vowel) return 90;
    if (a.kind == .nasal or b.kind == .nasal) return 35;
    return 45;
}
const Moment = struct { shape: Shape, wide: Shape, voice: f32, breath: f32, noise: f32, nose: f32, pitch: f32, hiss: Noise };

/// What the mouth does at each 5 ms.
fn track(alloc: std.mem.Allocator, all: []const Segment) ![]Moment {
    var total: f32 = 0;
    for (all) |s| total += s.ms;
    const n: usize = @intFromFloat(total / 5 + 1);
    const out = try alloc.alloc(Moment, n);
    errdefer alloc.free(out);
    var at: f32 = 0;
    var i: usize = 0;
    // Where the phrase began, for the melody of the voice.
    var began: f32 = 0;
    var until: f32 = 0;
    var ending: Break = .stop;
    var nucleus: f32 = 0;
    for (out, 0..) |*m, k| {
        const t = @as(f32, @floatFromInt(k)) * 5;
        while (i + 1 < all.len and t >= at + all[i].ms) {
            at += all[i].ms;
            i += 1;
        }
        const s = all[i];
        if (t >= until) {
            began = t;
            until = at;
            var vowel_at = at;
            for (all[i..]) |x| {
                if (x.kind == .vowel) nucleus = vowel_at;
                vowel_at += x.ms;
                until += x.ms;
                ending = x.last;
                if (x.last != .none) break;
            }
        }
        const share = std.math.clamp((t - at) / s.ms, 0, 1);
        var form = blend(s.from, s.to, smooth(std.math.clamp((share - 0.2) / 0.7, 0, 1)));
        var wide = s.wide;
        // Toward the neighbours, half of the way on either side of the border.
        if (i > 0) {
            const g = glide(all[i - 1], s);
            const past = t - at;
            if (g > 0 and past < g / 2) form = blend(all[i - 1].to, form, smooth(0.5 + past / g));
        }
        if (i + 1 < all.len) {
            const g = glide(s, all[i + 1]);
            const left = at + s.ms - t;
            if (g > 0 and left < g / 2) form = blend(all[i + 1].from, form, smooth(0.5 + left / g));
        }
        if (s.kind == .breath) wide[0] = 300;
        // The voice falls through a phrase, rises on what is stressed and ends it.
        const phrase = std.math.clamp((t - began) / @max(1, until - began), 0, 1);
        var pitch: f32 = 122 - 24 * phrase;
        var near: f32 = 0;
        var from: f32 = 0;
        for (all) |x| {
            if (x.kind == .vowel and x.stress) near = @max(near, 1 - std.math.clamp(@abs(t - (from + x.ms * 0.45)) / 160, 0, 1));
            from += x.ms;
        }
        pitch *= 1 + 0.17 * smooth(near);
        if (t > nucleus) {
            const tail = std.math.clamp((t - nucleus) / @max(1, until - nucleus), 0, 1);
            pitch *= switch (ending) {
                .question => 1 + 0.55 * tail,
                .comma => 1 + 0.12 * tail,
                else => 1 - 0.18 * tail,
            };
        }
        m.* = .{ .shape = form, .wide = wide, .voice = s.voice, .breath = s.breath, .noise = 0, .nose = s.nose, .pitch = pitch, .hiss = s.noise };
        switch (s.kind) {
            // A hiss comes and goes softly, a burst does not.
            .fricative => m.noise = @min(1, @min((t - at + 5) / 30, (at + s.ms - t) / 30)),
            .burst => m.noise = 1,
            .vowel, .glide => if (ending != .none and at + s.ms >= until - 1) {
                m.voice *= @min(1, (at + s.ms - t) / 60);
            },
            else => {},
        }
    }
    return out;
}
fn blend(a: Shape, b: Shape, t: f32) Shape {
    var out: Shape = undefined;
    for (&out, a, b) |*y, x, z| y.* = x + (z - x) * t;
    return out;
}
fn smooth(t: f32) f32 {
    return t * t * (3 - 2 * t);
}

/// A resonance, with as much at 0 Hz as went in.
const Ring = struct {
    a: f32 = 1,
    b: f32 = 0,
    c: f32 = 0,
    one: f32 = 0,
    two: f32 = 0,
    fn set(r: *Ring, at: f32, wide: f32) void {
        const t = 1.0 / @as(f32, rate);
        r.c = -@exp(-2 * std.math.pi * wide * t);
        r.b = 2 * @exp(-std.math.pi * wide * t) * @cos(2 * std.math.pi * at * t);
        r.a = 1 - r.b - r.c;
    }
    fn tick(r: *Ring, x: f32) f32 {
        const y = r.a * x + r.b * r.one + r.c * r.two;
        r.two = r.one;
        r.one = y;
        return y;
    }
};
/// The opposite: a dip instead of a peak.
const Dip = struct {
    ring: Ring = .{},
    one: f32 = 0,
    two: f32 = 0,
    fn tick(d: *Dip, x: f32) f32 {
        const y = (x - d.ring.b * d.one - d.ring.c * d.two) / d.ring.a;
        d.two = d.one;
        d.one = x;
        return y;
    }
};
/// A band of a hiss, as loud in its middle as what went in.
const Band = struct {
    a: f32 = 0,
    b: f32 = 0,
    c: f32 = 0,
    in: [2]f32 = .{ 0, 0 },
    out: [2]f32 = .{ 0, 0 },
    fn set(x: *Band, h: Hiss) void {
        const w = 2 * std.math.pi * @min(h.at, rate * 0.45) / rate;
        const alpha = @sin(w) * h.wide / (2 * h.at);
        x.a = alpha / (1 + alpha);
        x.b = 2 * @cos(w) / (1 + alpha);
        x.c = -(1 - alpha) / (1 + alpha);
    }
    fn tick(x: *Band, v: f32) f32 {
        const y = x.a * (v - x.in[1]) + x.b * x.out[0] + x.c * x.out[1];
        x.in[1] = x.in[0];
        x.in[0] = v;
        x.out[1] = x.out[0];
        x.out[0] = y;
        return y;
    }
};

/// Says words and adds the samples to what is there. The same words sound the same.
pub fn say(alloc: std.mem.Allocator, text: []const Word, out: *std.ArrayList(i16)) !void {
    var all = try plan(alloc, text);
    defer all.deinit(alloc);
    if (all.items.len == 0) return;
    const moments = try track(alloc, all.items);
    defer alloc.free(moments);
    const made = try alloc.alloc(f32, moments.len * step);
    defer alloc.free(made);
    render(moments, made);
    var loudest: f32 = 1e-6;
    for (made) |x| loudest = @max(loudest, @abs(x));
    const gain = 24000 / loudest;
    try out.ensureUnusedCapacity(alloc, made.len);
    for (made) |x| out.appendAssumeCapacity(@intFromFloat(std.math.clamp(x * gain, -32767, 32767)));
}
fn render(moments: []const Moment, out: []f32) void {
    var random = std.Random.DefaultPrng.init(0x766f696365);
    const r = random.random();
    var formants: [6]Ring = @splat(.{});
    // Those that do not move much.
    formants[3].set(3400, 260);
    formants[4].set(4300, 350);
    formants[5].set(5400, 600);
    var nose = Ring{};
    nose.set(270, 100);
    var dip = Dip{};
    var bands: [2]Band = .{ .{}, .{} };
    var round: f32 = 1;
    var period: f32 = 200;
    var strength: f32 = 1;
    var tilt: f32 = 0;
    var voice: f32 = 0;
    var breath: f32 = 0;
    var noise: f32 = 0;
    var old: f32 = 0;
    for (moments, 0..) |m, k| {
        const next = moments[@min(moments.len - 1, k + 1)];
        dip.ring.set(270 + 180 * m.nose, 100);
        for (&bands, m.hiss.high) |*b, h| b.set(h);
        for (0..step) |n| {
            const t = @as(f32, @floatFromInt(n)) / step;
            for (formants[0..3], 0..) |*f, i| if (n % 24 == 0) f.set(m.shape[i] + (next.shape[i] - m.shape[i]) * t, m.wide[i]);
            voice += 0.02 * (m.voice - voice);
            breath += 0.02 * (m.breath - breath);
            noise += (if (m.noise > noise) @as(f32, 0.08) else 0.02) * (m.noise - noise);
            round += 1 / period;
            if (round >= 1) {
                round -= 1;
                // No two rounds of a throat are the same.
                period = rate / m.pitch * (1 + 0.008 * r.floatNorm(f32));
                strength = 1 + 0.04 * r.floatNorm(f32);
            }
            // The change of the air that comes through while the throat is open.
            const open: f32 = 0.6;
            const p = round / open;
            const pulse: f32 = if (round < open) (2 * p - 3 * p * p) * strength else 0;
            tilt += 0.45 * (pulse - tilt);
            const white = r.floatNorm(f32) * 0.3;
            const air = white * (if (round < open) @as(f32, 1) else 0.5) * (breath * 0.5 + voice * 0.012);
            var y = tilt * voice + air;
            // A closed mouth lets only the lowest through.
            y = dip.tick(nose.tick(y));
            for (&formants) |*f| y = f.tick(y);
            var h: f32 = m.hiss.flat * white;
            for (&bands, m.hiss.high) |*b, x| h += b.tick(white) * x.much;
            // A voiced hiss beats with the throat.
            if (m.voice > 0) h *= if (round < open) 1 else 0.45;
            // The lips let the high parts out more.
            const lips = y - 0.45 * old;
            old = y;
            out[k * step + n] = lips * 0.9 + h * noise * 0.42;
        }
    }
}

/// How the names of the letters and figures are said.
pub const letters = [36][]const Phone{
    &.{.ey},               &.{ .b, .iy },              &.{ .s, .iy },                       &.{ .d, .iy },
    &.{.iy},               &.{ .eh, .f },              &.{ .jh, .iy },                      &.{ .ey, .ch },
    &.{.ay},               &.{ .jh, .ey },             &.{ .k, .ey },                       &.{ .eh, .l },
    &.{ .eh, .m },         &.{ .eh, .n },              &.{.ow},                             &.{ .p, .iy },
    &.{ .k, .y, .uw },     &.{ .aa, .r },              &.{ .eh, .s },                       &.{ .t, .iy },
    &.{ .y, .uw },         &.{ .v, .iy },              &.{ .d, .ah, .b, .ah, .l, .y, .uw }, &.{ .eh, .k, .s },
    &.{ .w, .ay },         &.{ .z, .iy },              &.{ .z, .ih, .r, .ow },              &.{ .w, .ah, .n },
    &.{ .t, .uw },         &.{ .th, .r, .iy },         &.{ .f, .ao, .r },                   &.{ .f, .ay, .v },
    &.{ .s, .ih, .k, .s }, &.{ .s, .eh, .v, .ah, .n }, &.{ .ey, .t },                       &.{ .n, .ay, .n },
};
pub fn letter(alloc: std.mem.Allocator, which: usize, out: *std.ArrayList(i16)) !void {
    var sounds: [8]Sound = undefined;
    const name = letters[which];
    var marked = false;
    for (name, sounds[0..name.len]) |p, *s| {
        s.* = .{ .phone = p, .stress = if (p.vowel() and !marked) .first else .none };
        marked = marked or p.vowel();
    }
    try say(alloc, &.{.{ .sounds = sounds[0..name.len] }}, out);
}

const testing = std.testing;
/// How much of a sound is at a frequency.
fn power(x: []const i16, hz: f64) f64 {
    var re: f64 = 0;
    var im: f64 = 0;
    for (x, 0..) |v, i| {
        const a = 2 * std.math.pi * hz * @as(f64, @floatFromInt(i)) / rate;
        re += @as(f64, @floatFromInt(v)) * @cos(a);
        im += @as(f64, @floatFromInt(v)) * @sin(a);
    }
    return (re * re + im * im) / @as(f64, @floatFromInt(x.len));
}
fn band(x: []const i16, from: f64, to: f64) f64 {
    var sum: f64 = 0;
    var hz = from;
    while (hz <= to) : (hz += 25) sum += power(x, hz);
    return sum / ((to - from) / 25 + 1);
}
fn said(list: []const Phone, after: Break) !std.ArrayList(i16) {
    var sounds: [16]Sound = undefined;
    for (list, sounds[0..list.len]) |p, *s| s.* = .{ .phone = p, .stress = if (p.vowel()) .first else .none };
    var out: std.ArrayList(i16) = .empty;
    try say(testing.allocator, &.{.{ .sounds = sounds[0..list.len], .after = after }}, &out);
    return out;
}
test "each vowel has its resonances, and a hiss is high" {
    var iy = try said(&.{.iy}, .stop);
    defer iy.deinit(testing.allocator);
    var aa = try said(&.{.aa}, .stop);
    defer aa.deinit(testing.allocator);
    var s = try said(&.{.s}, .stop);
    defer s.deinit(testing.allocator);
    const mid = iy.items[iy.items.len / 4 ..][0 .. iy.items.len / 2];
    const open = aa.items[aa.items.len / 4 ..][0 .. aa.items.len / 2];
    try testing.expect(band(mid, 1900, 2300) / band(mid, 900, 1300) > 4 * band(open, 1900, 2300) / band(open, 900, 1300));
    try testing.expect(band(s.items, 5000, 6500) > 8 * band(s.items, 300, 1800));
}
test "every sound is said, and longer words take longer" {
    for (std.enums.values(Phone)) |p| {
        var out = try said(&.{ .aa, p, .iy }, .none);
        defer out.deinit(testing.allocator);
        var loudest: u32 = 0;
        for (out.items) |v| loudest = @max(loudest, @abs(@as(i32, v)));
        try testing.expect(out.items.len > rate / 5 and out.items.len < rate * 2 and loudest > 20000);
    }
    var short = try said(&.{ .b, .ih, .t }, .stop);
    defer short.deinit(testing.allocator);
    var long = try said(&.{ .b, .ih, .t, .s, .ah, .m, .t, .ay, .m }, .stop);
    defer long.deinit(testing.allocator);
    try testing.expect(long.items.len > short.items.len * 2);
    for (0..36) |i| {
        var out: std.ArrayList(i16) = .empty;
        defer out.deinit(testing.allocator);
        try letter(testing.allocator, i, &out);
        try testing.expect(out.items.len > rate / 10);
    }
}
test "a question goes up at its end, and a statement down" {
    var ways: [2]f64 = undefined;
    for ([_]Break{ .question, .stop }, &ways) |how, *y| {
        var out = try said(&.{ .m, .aa }, how);
        defer out.deinit(testing.allocator);
        // Rounds of the throat in a stretch near the end, by where it is most alike.
        const x = out.items[out.items.len * 2 / 3 ..][0..2400];
        var best: f64 = -std.math.inf(f64);
        for (80..400) |lag| {
            var like: f64 = 0;
            for (x[0 .. x.len - lag], x[lag..]) |a, b| like += @as(f64, @floatFromInt(a)) * @as(f64, @floatFromInt(b));
            like /= @floatFromInt(x.len - lag);
            if (like > best) {
                best = like;
                y.* = rate / @as(f64, @floatFromInt(lag));
            }
        }
    }
    try testing.expect(ways[0] > ways[1] * 1.3);
}
