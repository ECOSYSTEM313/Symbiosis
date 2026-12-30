//! Perseids and Almanac: compressors that are dialed in by saying what goes through
//! them. A harness is the whole setting for one instrument: how much, how fast, what of
//! the sound the compressor minds, how much of the front of a note stands out, what
//! becomes of its tail, and how much of the sound goes past it. All knobs but a few turn
//! away from what the harness says, so in the middle they are what suits it. Which
//! compressor does the work, and so how it sounds, is a choice of its own: any of the
//! twelve of star.zig can be put into any harness.
//!
//! It finds out by itself how loud the instrument is, and holds the threshold that far
//! below it. So the same harness does the same to a soft and to a loud track.
const std = @import("std");
const d = @import("dsp.zig");
const star = @import("star.zig");
const Pair = d.Pair;
const both = d.both;
const Clock = d.Clock;
const Reader = d.Reader;

pub const Harness = struct {
    name: []const u8,
    model: star.Model,
    /// How many dB the loud ones should lose.
    squeeze: f32,
    ratio: f32,
    /// In milliseconds.
    attack: f32,
    release: f32,
    hold: f32 = 0,
    /// What it listens to.
    low: f32 = 20,
    high: f32 = 20000,
    bell: f32 = 1000,
    bell_db: f32 = 0,
    /// In dB: how much the front of a note stands out, what comes after it is lifted, and
    /// what lies far below the notes is turned down.
    punch: f32 = 0,
    body: f32 = 0,
    tight: f32 = 0,
    /// How much of the sound goes past the compressor, from 0 to 1.
    past: f32 = 0,
    color: f32 = 0.3,
};
pub const drums = [_]Harness{
    .{ .name = "Kick", .model = .altair, .squeeze = 6, .ratio = 6, .attack = 20, .release = 60, .low = 70, .punch = 3, .body = 1, .tight = 6, .past = 0.3, .color = 0.35 },
    .{ .name = "Long kick", .model = .canopus, .squeeze = 5, .ratio = 4, .attack = 30, .release = 160, .hold = 15, .low = 35, .punch = 2, .body = 3, .past = 0.3, .color = 0.5 },
    .{ .name = "Snare", .model = .sirius, .squeeze = 7, .ratio = 8, .attack = 12, .release = 75, .low = 110, .bell = 200, .bell_db = 3, .punch = 3, .body = 3, .tight = 4, .past = 0.35, .color = 0.4 },
    .{ .name = "Clap and rim", .model = .procyon, .squeeze = 6, .ratio = 6, .attack = 6, .release = 60, .low = 200, .punch = 2, .body = 3, .tight = 4, .past = 0.3, .color = 0.35 },
    .{ .name = "Toms", .model = .regulus, .squeeze = 6, .ratio = 4, .attack = 18, .release = 140, .hold = 10, .low = 60, .punch = 3, .body = 2, .tight = 12, .past = 0.2, .color = 0.35 },
    .{ .name = "Hats", .model = .spica, .squeeze = 3, .ratio = 3.5, .attack = 1.5, .release = 40, .low = 280, .bell = 7000, .bell_db = 3, .punch = -1, .body = 1, .past = 0.4, .color = 0.15 },
    .{ .name = "Overheads", .model = .algol, .squeeze = 3, .ratio = 3, .attack = 3, .release = 200, .low = 250, .body = 1, .past = 0.2, .color = 0.25 },
    .{ .name = "Room", .model = .arcturus, .squeeze = 12, .ratio = 20, .attack = 0.8, .release = 90, .low = 120, .body = 4, .past = 0.2, .color = 0.5 },
    .{ .name = "Hand drums", .model = .capella, .squeeze = 5, .ratio = 4, .attack = 8, .release = 110, .low = 90, .punch = 2, .body = 2, .past = 0.2, .color = 0.3 },
    .{ .name = "Loop", .model = .procyon, .squeeze = 6, .ratio = 6, .attack = 5, .release = 90, .low = 90, .punch = 2, .body = 2, .past = 0.3, .color = 0.35 },
    .{ .name = "Drum bus", .model = .polaris, .squeeze = 4, .ratio = 4, .attack = 10, .release = 100, .low = 100, .punch = 1.5, .body = 1, .past = 0.2, .color = 0.3 },
    .{ .name = "Crush bus", .model = .sirius, .squeeze = 15, .ratio = 12, .attack = 2, .release = 85, .low = 100, .body = 3, .past = 0.6, .color = 0.6 },
};
pub const others = [_]Harness{
    .{ .name = "Voice", .model = .scorpius, .squeeze = 5, .ratio = 3.5, .attack = 8, .release = 80, .low = 110, .bell = 3000, .bell_db = 2, .body = 1 },
    .{ .name = "Voice up front", .model = .sirius, .squeeze = 9, .ratio = 6, .attack = 0.6, .release = 90, .low = 120, .bell = 3000, .bell_db = 3, .body = 2, .past = 0.15, .color = 0.4 },
    .{ .name = "Speech", .model = .spica, .squeeze = 7, .ratio = 4, .attack = 4, .release = 140, .hold = 20, .low = 120, .high = 9000, .body = 1, .tight = 6, .color = 0.1 },
    .{ .name = "Electric bass", .model = .altair, .squeeze = 6, .ratio = 4, .attack = 18, .release = 110, .low = 45, .bell = 700, .bell_db = 3, .punch = 1.5, .body = 1, .color = 0.4 },
    .{ .name = "Slap bass", .model = .sirius, .squeeze = 8, .ratio = 6, .attack = 0.5, .release = 80, .low = 60, .bell = 2000, .bell_db = 4, .body = 2, .past = 0.2, .color = 0.35 },
    .{ .name = "Synth bass", .model = .canopus, .squeeze = 4, .ratio = 4, .attack = 12, .release = 120, .hold = 15, .low = 40, .punch = 1, .body = 1, .color = 0.5 },
    .{ .name = "Upright bass", .model = .scorpius, .squeeze = 5, .ratio = 3, .attack = 15, .release = 90, .hold = 20, .low = 50, .punch = 1, .body = 2, .color = 0.3 },
    .{ .name = "Clean guitar", .model = .scorpius, .squeeze = 5, .ratio = 3.5, .attack = 12, .release = 90, .low = 90, .punch = 1.5, .body = 2, .past = 0.1 },
    .{ .name = "Funk guitar", .model = .altair, .squeeze = 7, .ratio = 6, .attack = 14, .release = 60, .low = 150, .punch = 3, .body = 1, .color = 0.3 },
    .{ .name = "Driven guitar", .model = .deneb, .squeeze = 3, .ratio = 3, .attack = 12, .release = 150, .low = 140, .high = 7000, .punch = 1, .color = 0.35 },
    .{ .name = "Lead guitar", .model = .procyon, .squeeze = 8, .ratio = 10, .attack = 6, .release = 250, .low = 120, .body = 3, .color = 0.35 },
    .{ .name = "Steel strings", .model = .regulus, .squeeze = 4, .ratio = 3, .attack = 15, .release = 120, .low = 130, .bell = 4000, .bell_db = 2, .punch = 1.5, .body = 1, .color = 0.25 },
    .{ .name = "Piano", .model = .algol, .squeeze = 3, .ratio = 3, .attack = 20, .release = 350, .low = 80, .body = 1, .past = 0.2, .color = 0.2 },
    .{ .name = "Pop piano", .model = .procyon, .squeeze = 7, .ratio = 4, .attack = 8, .release = 150, .low = 110, .punch = 1.5, .body = 2, .past = 0.2, .color = 0.3 },
    .{ .name = "Electric piano", .model = .capella, .squeeze = 4, .ratio = 3, .attack = 10, .release = 200, .low = 90, .punch = 1, .body = 1, .color = 0.4 },
    .{ .name = "Organ", .model = .algol, .squeeze = 3, .ratio = 3, .attack = 10, .release = 400, .low = 60, .color = 0.45 },
    .{ .name = "Trumpet", .model = .scorpius, .squeeze = 5, .ratio = 4, .attack = 6, .release = 80, .low = 150, .bell = 2500, .bell_db = 4, .body = 1 },
    .{ .name = "Low horns", .model = .capella, .squeeze = 5, .ratio = 4, .attack = 12, .release = 180, .low = 70, .punch = 1, .body = 1, .color = 0.35 },
    .{ .name = "Saxophone", .model = .sirius, .squeeze = 6, .ratio = 4, .attack = 0.7, .release = 120, .low = 110, .bell = 1800, .bell_db = 3, .body = 1, .color = 0.35 },
    .{ .name = "Horn section", .model = .polaris, .squeeze = 4, .ratio = 4, .attack = 10, .release = 150, .low = 120, .punch = 1.5, .color = 0.3 },
    .{ .name = "Strings", .model = .algol, .squeeze = 2.5, .ratio = 2, .attack = 25, .release = 600, .low = 80, .past = 0.2, .color = 0.2 },
    .{ .name = "Pad", .model = .algol, .squeeze = 3, .ratio = 2.5, .attack = 30, .release = 500, .low = 120, .color = 0.3 },
    .{ .name = "Synth lead", .model = .procyon, .squeeze = 5, .ratio = 4, .attack = 5, .release = 120, .low = 100, .body = 1, .color = 0.4 },
    .{ .name = "Whole mix", .model = .polaris, .squeeze = 2, .ratio = 2, .attack = 30, .release = 100, .low = 90, .color = 0.15 },
};

const swing = d.range;
const roles = [_][]const u8{ "The key", "Both keys", "Ducks it" };

fn Of(comptime list: []const Harness, comptime about: struct { name: []const u8, what: []const u8, words: []const u8 }) type {
    return struct {
        press: star.Press,
        past: d.Line,
        look: usize = 0,
        side: enum { none, key, two, duck } = .none,
        /// How loud the loud ones are, in dB, and for how long it has listened.
        usual: f32 = -12,
        peak: f32 = -90,
        heard: f32 = 0,
        frame_ms: f32 = 0,
        rate: f32 = 48000,
        fixed: bool = false,
        depth: f32 = 0,
        thresh: f32 = -20,
        /// Two followers in dB. While the first is above the second, a note begins.
        first: f32 = -90,
        second: f32 = -90,
        rises: f32 = 1,
        front: f32 = 0,
        quick: f32 = 1,
        open: f32 = 1,
        shuts: f32 = 1,
        punch: f32 = 0,
        body: f32 = 0,
        tight: f32 = 0,
        duck: f32 = 0,
        duck_db: f32 = 0,
        duck_in: f32 = 1,
        duck_out: f32 = 1,
        straight: f32 = 0,
        gain: f32 = 1,
        hear_key: bool = false,
        env: f32 = 0,
        const S = @This();
        pub const harnesses = list;
        const labels = blk: {
            var a: [list.len][]const u8 = undefined;
            for (&a, list) |*v, h| v.* = h.name;
            break :blk a;
        };
        const model_names = [_][]const u8{"Its own"} ++ star.Model.names;
        pub const info = d.Info{ .name = about.name, .what = about.what, .words = "compressor harness preset dynamics sidechain ducking parallel punch " ++ about.words, .side = "Side", .cv = "Thresh", .env = "Reduce", .mix = 100, .params = &.{
            d.choice("HARNESS", &labels, 0),                                              d.choice("MODEL", &model_names, 0),
            d.range("SQUEEZE", 0, 200, 100),                                              swing("SPEED", -100, 100, 0),
            swing("PUNCH", -100, 100, 0),                                                 swing("BODY", -100, 100, 0),
            swing("TIGHT", -100, 100, 0),                                                 swing("COLOR", -100, 100, 0),
            d.choice("CIRCUIT", &star.circuit_names, 0),                                  d.choice("IRON", &star.iron_names, 0),
            swing("KEY CUT", -100, 100, 0),                                               d.choice("LEVEL", &.{ "Follows", "Fixed" }, 0),
            d.tenths("THRESH", -600, 0, -200),                                            d.choice("SIDE IS", &roles, 0),
            d.tenths("DUCK DB", 0, 400, 80),                                              d.curved("DUCK MS", 20, 1000, 150),
            d.choice("HEAR", &.{ "Sound", "Key" }, 0),                                    d.knob("CLIP", 0),
            swing("DRY", -100, 100, 0),                                                   d.knob("LINK", 100),
            .{ .name = "LOOK MS", .max = 100, .initial = 0, .digits = 1, .fixed = true }, d.tenths("GAIN DB", -240, 240, 0),
        } };
        const P = Reader(info.params);

        pub fn init(alloc: std.mem.Allocator, rate: f32) !S {
            var s = S{ .press = .init(), .past = try .init(alloc, d.Twice.delay + 8 + rate * 0.01) };
            // So that the panel has a curve to draw before anything plays.
            var first: [info.params.len]f32 = undefined;
            for (&first, info.params) |*v, p| v.* = @floatFromInt(p.initial);
            s.begin(.{ .v = &first }, &.{ .rate = rate });
            return s;
        }
        pub fn deinit(s: *S, alloc: std.mem.Allocator) void {
            s.past.deinit(alloc);
        }
        fn ahead(p: P, rate: f32) usize {
            return @intFromFloat(p.get("LOOK MS") * 0.001 * rate);
        }
        pub fn begin(s: *S, p: P, c: *const Clock) void {
            const h = &list[p.pick("HARNESS")];
            const chosen = p.pick("MODEL");
            const model: star.Model = if (chosen == 0) h.model else @fromBackingInt(@intCast(chosen - 1));
            const speed = @exp2(-2 * p.part("SPEED"));
            const squeeze = h.squeeze * p.part("SQUEEZE");
            var set = star.Set{
                .model = model,
                // Its curve is stood on 0 dB, and the sound is held against that.
                .threshold = 0,
                .ratio = h.ratio,
                .attack = h.attack * speed,
                .release = h.release * speed,
                .hold = h.hold * speed,
                .low = std.math.clamp(h.low * @exp2(2 * p.part("KEY CUT")), 20, 2000),
                .high = h.high,
                .bell = h.bell,
                .bell_db = h.bell_db,
                .link = p.part("LINK"),
                .color = std.math.clamp(h.color + p.part("COLOR"), 0, 1),
                .circuit = p.pick("CIRCUIT"),
                .iron = p.pick("IRON"),
                .automatic = model == .polaris,
            };
            s.gain = d.linear(p.get("GAIN DB") + 0.6 * squeeze);
            set.clip = p.part("CLIP");
            set.clip_gain = s.gain;
            s.press.begin(set, c.rate);
            // How far over its threshold a sound must be to lose that much.
            var low: f32 = 0;
            var high: f32 = 60;
            for (0..12) |_| {
                const mid = (low + high) * 0.5;
                if (s.press.rests(mid) < squeeze) low = mid else high = mid;
            }
            s.depth = if (squeeze <= 0) -60 else high;
            s.fixed = p.pick("LEVEL") == 1;
            s.thresh = p.get("THRESH");
            // The panel draws the curve where the threshold is now.
            s.press.shown.put(.threshold, if (s.fixed) s.thresh else s.usual - s.depth);
            s.side = if (!c.sided) .none else @fromBackingInt(@intCast(p.pick("SIDE IS") + 1));
            s.punch = h.punch + 12 * p.part("PUNCH");
            s.body = h.body + 12 * p.part("BODY");
            s.tight = @max(0, h.tight + 24 * p.part("TIGHT"));
            s.straight = std.math.clamp(h.past + p.part("DRY"), 0, 1);
            s.duck_db = p.get("DUCK DB");
            s.duck_in = d.reach(3, c.rate);
            s.duck_out = d.reach(p.get("DUCK MS"), c.rate);
            s.hear_key = p.pick("HEAR") == 1;
            s.frame_ms = 1000 / c.rate;
            s.rate = c.rate;
            s.rises = d.reach(25, c.rate);
            s.quick = d.reach(0.4, c.rate);
            s.shuts = d.reach(25, c.rate);
            s.look = ahead(p, c.rate);
        }
        pub fn tick(s: *S, in: Pair, side: Pair, cv: f32) Pair {
            s.past.push(in);
            const from = switch (s.side) {
                .none, .duck => in,
                .key => side,
                // The louder of the two on each side.
                .two => @select(f32, @abs(side) > @abs(in), side, in),
            };
            const key = s.press.listen(from);
            const level = s.press.level(key);
            const loud = @max(level[0], level[1]);
            s.learn(loud);
            const threshold = (if (s.fixed) s.thresh else s.usual - s.depth) + cv * 24;
            s.press.follow(level - both(threshold), s.side == .key);
            s.env = @min(1, @max(s.press.cut[0], s.press.cut[1]) / 24);

            var change = s.shape(loud);
            if (s.side == .duck) {
                const over = d.decibels(d.loudest(side));
                const want = s.duck_db * std.math.clamp((over + 36) / 12, 0, 1);
                s.duck += (want - s.duck) * if (want > s.duck) s.duck_in else s.duck_out;
            } else s.duck += (0 - s.duck) * s.duck_out;
            const wet = s.press.turn(s.past.tap(s.look), both(change)) * both(s.gain * (1 - s.straight));
            change = d.linear(-s.duck);
            const y = (wet + s.dry(in) * both(s.straight)) * both(change);
            return if (s.hear_key) key else y;
        }
        /// How loud the loud ones are. It is quick at first, and then takes its time. What
        /// is far softer is not one of them, and silence is nothing to learn from.
        fn learn(s: *S, loud: f32) void {
            s.peak = @max(loud, s.peak - 0.06 * s.frame_ms);
            if (s.peak < -60 or s.peak < s.usual - 30 and s.heard > 2000) return;
            // It begins with what it hears first.
            if (s.heard == 0) s.usual = s.peak;
            s.heard = @min(1e6, s.heard + s.frame_ms);
            const over = @min(1500, @max(5, s.heard * 0.5));
            const share = @min(1, s.frame_ms / over);
            // Between the hits it falls a tenth as fast as it rises.
            s.usual += (s.peak - s.usual) * share * @as(f32, if (s.peak > s.usual) 1 else 0.1);
        }
        /// What the front, the body and the tail of a note get, in dB.
        fn shape(s: *S, loud: f32) f32 {
            const floor = s.usual - 40;
            s.first = @max(floor, @max(loud, s.first - 0.15 * s.frame_ms));
            s.second = @max(floor, s.second);
            if (s.first > s.second) s.second += (s.first - s.second) * s.rises else s.second = s.first;
            const begins = std.math.clamp((s.first - s.second) / 12, 0, 1);
            s.front += (begins - s.front) * s.quick;
            const here = std.math.clamp((s.first - floor - 10) / 10, 0, 1);
            const under = std.math.clamp((s.usual - 14 - s.first) / 20, 0, 1);
            s.open += (under - s.open) * if (under < s.open) s.quick else s.shuts;
            return s.punch * s.front + s.body * (1 - s.front) * here - s.tight * s.open;
        }
        pub fn dry(s: *const S, _: Pair) Pair {
            return s.past.tap(s.look + d.Twice.delay);
        }
        pub fn behind(p: P, rate: f32) u32 {
            return @intCast(ahead(p, rate) + d.Twice.delay);
        }
    };
}
pub const Perseids = Of(&drums, .{ .name = "X_13 Perseids", .what = "Drum compressor", .words = "drum kick snare hat tom overhead room bus percussion transient new york" });
pub const Almanac = Of(&others, .{ .name = "X_14 Almanac", .what = "Instrument comp", .words = "voice vocal guitar bass piano keys organ horn brass sax strings synth mix channel" });
