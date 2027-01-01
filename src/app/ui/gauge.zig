//! What some devices have to show beside their knobs: how loud it is, how far the
//! channels of a console are driven, what a reverb is made of, what an
//! oscillator plays and what a module does to a voltage.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const Bench = @import("../../rack/bench.zig");
const fx = @import("fx");
const synth = @import("synth");
const style = @import("style.zig");
const panel = @import("panel.zig");
const notes = @import("tracker.zig");
const Loudness = fx.Loudness;

/// How much room it takes in front of the knobs.
pub fn width(kind: Module.Kind) i32 {
    return switch (kind) {
        .loudness => 290,
        .dual_scope => 214,
        .console => 152,
        .great_basin => 190,
        .frozen_lake => 100,
        .fossil, .wavetable, .granular, .grain => 178,
        .aspen_grove => 144,
        .katydid, .lyrebird, .opal, .ruby, .tumbleweed, .lark => 130,
        .sapphire => 136,
        .moonflower, .foothills => 124,
        .fiddlehead => 110,
        .dandelion => 140,
        .taproot => 108,
        .fuzz_pedals, .mockingbird => 124,
        .tube_amp, .mic_cabinet => 150,
        .echo_canyon => 136,
        .cricket => 170,
        .passive_eq => 150,
        .kiln, .vintage_comp, .driftwood, .gossamer, .bulrush, .chameleon => 124,
        .preamp, .dragonfly => 130,
        .switchback => 150,
        .twin_tied_filter, .quad_phase_lfo => 130,
        .burst_gate => 124,
        .tuner => 330,
        .starling => 136,
        .procyon, .sirius, .polaris, .regulus, .scorpius, .altair, .spica, .algol, .capella, .canopus, .deneb, .arcturus => 124,
        .perseids, .almanac => 136,
        .filter_cube => 178,
        .five_band_comp => 140,
        .whirlpool => 130,
        .vesta1_steps => 184,
        .trident, .geyser, .spillway, .headwaters, .twin_lag, .prism_cv => 118,
        else => 0,
    };
}
pub fn draw(ui: *Ui, m: *const Module, x: i32, y: i32, lines: i32) void {
    const w = width(m.kind) - 10;
    const h = lines * panel.line - 6;
    ui.screen.rect(x, y + 2, w, h, style.deep);
    ui.screen.frame(x, y + 2, w, h, style.edge);
    switch (m.state) {
        .fx => |f| switch (f.fx) {
            .loudness => |e| loudness(ui, m, &e.state, x, y + 2, w, h),
            .console => |e| console(ui, &e.state, x, y + 2, w, h),
            .great_basin => decay(ui, m, x, y + 2, w, h),
            .frozen_lake => sheet(ui, m, x, y + 2, w, h),
            .fossil => |e| response(ui, m, &e.state, x, y + 2, w, h),
            .fuzz_pedals => wave(ui, m, x, y + 2, w, h),
            .tube_amp => tone(ui, m, x, y + 2, w, h),
            .mic_cabinet => speaker(ui, m, x, y + 2, w, h),
            .echo_canyon => heads(ui, m, x, y + 2, w, h),
            .cricket => taps(ui, m, x, y + 2, w, h),
            .passive_eq => passive(ui, m, x, y + 2, w, h),
            inline .procyon, .sirius, .polaris, .regulus, .scorpius, .altair, .spica, .algol, .capella, .canopus, .deneb, .arcturus, .perseids, .almanac => |e, k| starred(ui, &e.state.press.shown, k == .perseids or k == .almanac, x, y + 2, w, h),
            .kiln => |e| fired(ui, m, &e.state, x, y + 2, w, h),
            .vintage_comp => squeeze(ui, m, x, y + 2, w, h),
            .five_band_comp => |e| lands(ui, m, &e.state, x, y + 2, w, h),
            .mockingbird => voices(ui, m, x, y + 2, w, h),
            .preamp => harmonics(ui, m, x, y + 2, w, h),
            .filter_cube => |e| cube(ui, m, &e.state, x, y + 2, w, h),
            .sapphire => |e| around(ui, m, &e.state, x, y + 2, w, h),
            else => {},
        },
        .wavetable => |b| cycle(ui, m, b.mine.raw, x, y + 2, w, h),
        .granular, .grain => taken(ui, m, Session.clipOf(m), x, y + 2, w, h),
        .aspen_grove => partials(ui, m, x, y + 2, w, h),
        .katydid => chirps(ui, m, x, y + 2, w, h),
        .opal => swinging(ui, m, x, y + 2, w, h),
        .ruby => wandering(ui, m, x, y + 2, w, h),
        .tumbleweed => orbit(ui, m, x, y + 2, w, h),
        .lark => throat(ui, m, x, y + 2, w, h),
        .lyrebird => folded(ui, m, x, y + 2, w, h),
        .taproot => undertones(ui, m, x, y + 2, w, h),
        .driftwood => rings(ui, m, x, y + 2, w, h),
        .gossamer, .bulrush, .chameleon => sounded(ui, m, x, y + 2, w, h),
        .works => whirl(ui, m, x, y + 2, w, h),
        .bench => |b| if (b.state == .dual_scope) screen(ui, m, b, x, y + 2, w, h),
        .cabinet => switch (Module.cabinetOf(m.kind).?) {
            .vesta1_steps => stages(ui, m, x, y + 2, w, h),
            .vesta1_relay => {},
            .trident => pitches(ui, m, x, y + 2, w, h),
            .geyser => contour(ui, m, x, y + 2, w, h),
            .spillway => saturation(ui, m, x, y + 2, w, h),
            .headwaters => gains(ui, m, x, y + 2, w, h),
            .twin_lag, .prism_cv => routing(ui, m, x, y + 2, w, h),
        },
        .wilds => |b| switch (b.state) {
            .dragonfly => wings(ui, m, x, y + 2, w, h),
            .switchback => stretches(ui, m, b.shown.load(.monotonic), x, y + 2, w, h),
            else => {},
        },
        .tuner => |b| tuner(ui, m, b.reading(), x, y + 2, w, h),
        .starling => |b| tuned(ui, m, b, x, y + 2, w, h),
        .marsh => |b| switch (b.state) {
            .burst_gate => hits(ui, m, b.shown.load(.monotonic), x, y + 2, w, h),
            .quad_phase_lfo => fourLegs(ui, m, x, y + 2, w, h),
            .twin_tied_filter => tied(ui, m, x, y + 2, w, h),
            .melody_walker => {},
        },
        .west => |b| switch (b.state) {
            .fiddlehead => transfer(ui, m, x, y + 2, w, h),
            .moonflower => dying(ui, m, x, y + 2, w, h),
            .foothills => slope(ui, m, x, y + 2, w, h),
            .dandelion => draws(ui, m, x, y + 2, w, h),
        },
        else => {},
    }
}
/// A setting by its name, as the panel shows it.
fn setting(m: *const Module, name: []const u8) f32 {
    for (m.about.params, 0..) |p, i| if (std.mem.eql(u8, p.name, name)) return @floatFromInt(m.nearest(i));
    unreachable;
}
fn share(m: *const Module, name: []const u8) f32 {
    return setting(m, name) * 0.01;
}
fn choice(comptime E: type, m: *const Module, name: []const u8) E {
    return @fromBackingInt(@intCast(@as(u32, @intFromFloat(setting(m, name)))));
}
/// Lines from column to column, around the middle.
fn trace(g: anytype, values: []const f32, x: i32, mid: i32, tall: i32) void {
    var before: ?i32 = null;
    for (values, 0..) |v, i| {
        const at = mid - @as(i32, @intFromFloat(std.math.clamp(v, -1.2, 1.2) * @as(f32, @floatFromInt(tall)) / 2.4));
        const from = before orelse at;
        g.rect(x + @as(i32, @intCast(i)), @min(at, from), 1, @as(i32, @intCast(@abs(at - from))) + 2, style.teal);
        before = at;
    }
}
/// One cycle of the Wavetable osc, as TABLE, POSITION and WARP make it.
fn cycle(ui: *Ui, m: *const Module, mine: ?*const synth.Table, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    // A file can be dropped anywhere on the picture.
    ui.hit(x, y, w, h, .{ .gauge = m.id });
    ui.button(x + 4, y + 4, 52, "LOAD", style.drums, false, .{ .sample = m.id });
    const table: usize = @intFromFloat(setting(m, "TABLE"));
    const own = table == synth.Wavetable.own;
    const name = if (!own) synth.Wavetable.names[table] else if (mine) |t| t.name() else "No file";
    g.text(.small, x + 62, y + 7, style.bright, style.fit(name, 16));
    var buf: [24]u8 = undefined;
    if (own) if (mine) |t| g.text(.small, x + 62, y + 19, style.dim, style.print(&buf, "{d} {s}", .{ t.data.len, if (t.data.len == 1) "cycle" else "cycles" }));
    const tall = h - 38;
    if (own and mine == null) {
        g.text(.small, x + 8, y + 34 + @divTrunc(tall, 2), style.dim, "Drop a sound file here");
        return;
    }
    const setup = synth.Wavetable.Setup.init(.{ .table = table, .position = share(m, "POSITION"), .warp = choice(synth.Wavetable.Warp, m, "WARP"), .amount = share(m, "AMOUNT"), .breakpoint = share(m, "BREAK"), .mine = mine });
    var values: [200]f32 = undefined;
    const many: usize = @intCast(std.math.clamp(w - 12, 1, values.len));
    synth.Wavetable.picture(&setup, values[0..many]);
    trace(g, values[0..many], x + 6, y + 33 + @divTrunc(tall, 2), tall - 4);
}
/// The sound that the Granular osc takes its grains from, and where.
fn taken(ui: *Ui, m: *const Module, mine: ?*const synth.Clip, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    ui.hit(x, y, w, h, .{ .gauge = m.id });
    ui.button(x + 4, y + 4, 52, "LOAD", style.drums, false, .{ .sample = m.id });
    const own = setting(m, "SOURCE") == @as(f32, if (m.kind == .grain) 6 else 1);
    const name = if (!own) "Built in" else if (mine) |c| c.name() else "No file";
    g.text(.small, x + 62, y + 7, style.bright, style.fit(name, 16));
    const tall = h - 38;
    const clip = (if (own) mine else null) orelse {
        g.text(.small, x + 8, y + 34 + @divTrunc(tall, 2), style.dim, "Drop a sound file here");
        return;
    };
    var buf: [24]u8 = undefined;
    g.text(.small, x + 62, y + 19, style.dim, style.print(&buf, "{d:.2} s", .{@as(f32, @floatFromInt(clip.data.len)) / @as(f32, @floatFromInt(clip.rate))}));
    const wide: usize = @intCast(@max(1, w - 12));
    const mid = y + 33 + @divTrunc(tall, 2);
    const step = @max(1, clip.data.len / wide);
    for (0..wide) |i| {
        const at = i * clip.data.len / wide;
        var top: u16 = 0;
        // Some of a long sound is enough for one column.
        var k = at;
        while (k < @min(clip.data.len, at + step)) : (k += @max(1, step / 64)) top = @max(top, @abs(clip.data[k]));
        const half: i32 = @divTrunc(@as(i32, top) * @divTrunc(tall - 4, 2), 32768);
        g.rect(x + 6 + @as(i32, @intCast(i)), mid - half, 1, half * 2 + 1, style.edge);
    }
    const place = x + 6 + @as(i32, @intFromFloat(share(m, "POSITION") * @as(f32, @floatFromInt(wide - 1))));
    g.rect(place, y + 32, 1, tall - 2, style.teal);
}
/// How loud each partial of Aspen Grove is, for a low C.
fn partials(ui: *Ui, m: *const Module, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    const p = synth.Additive.Params{ .from = choice(synth.Additive.Spectrum, m, "FROM"), .into = choice(synth.Additive.Spectrum, m, "INTO"), .morph = share(m, "MORPH"), .count = @intFromFloat(setting(m, "PARTIALS")), .tilt = share(m, "TILT"), .even = share(m, "EVEN"), .stretch = share(m, "STRETCH"), .shift = setting(m, "SHIFT HZ"), .comb = share(m, "COMB"), .teeth = setting(m, "TEETH"), .formant = setting(m, "FORMANT"), .peak = share(m, "PEAK") };
    var levels: [synth.Additive.partials]f32 = undefined;
    synth.Additive.amplitudes(&p, 130.8128, 0, 48000, &levels);
    var top: f32 = 1e-6;
    for (levels) |v| top = @max(top, v);
    const tall = h - 24;
    const wide = @divTrunc(w - 8, @as(i32, synth.Additive.partials));
    const left = x + @divTrunc(w - wide * synth.Additive.partials, 2);
    for (levels, 0..) |v, i| {
        // Down to 48 decibels below the loudest.
        const up = std.math.clamp(1 + 20 * std.math.log10(@max(v / top, 1e-6)) / 48, 0, 1);
        const bar: i32 = @intFromFloat(up * @as(f32, @floatFromInt(tall - 4)));
        if (bar > 0) g.rect(left + @as(i32, @intCast(i)) * wide, y + h - 6 - bar, @max(1, wide - 1), bar, if (i & 1 == 0) style.teal else style.dim);
    }
    g.text(.small, x + 6, y + 5, style.dim, "PARTIALS");
}
/// Two cycles of Katydid at a low C.
fn chirps(ui: *Ui, m: *const Module, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    const p = synth.Pulsar.Params{ .wave = choice(synth.Pulsar.Wave, m, "WAVE"), .window = choice(synth.Pulsar.Window, m, "WINDOW"), .formant = setting(m, "FORMANT"), .track = share(m, "TRACK"), .cycles = setting(m, "CYCLES"), .glide = setting(m, "GLIDE"), .second = setting(m, "SECOND"), .level = share(m, "LEVEL 2") };
    var voice = synth.Pulsar{};
    var values: [200]f32 = @splat(0);
    const many: usize = @intCast(std.math.clamp(w - 12, 1, values.len));
    const frames = 734;
    for (0..frames) |i| {
        const v = voice.tick(&p, 130.8128, 0, 48000);
        const at = i * many / frames;
        const mono = v[0] + v[1];
        // What swings furthest of the frames that share a column.
        if (@abs(mono) > @abs(values[at])) values[at] = mono;
    }
    const tall = h - 24;
    trace(g, values[0..many], x + 6, y + 18 + @divTrunc(tall, 2), tall - 6);
    g.text(.small, x + 6, y + 5, style.dim, "BURSTS");
}
/// The shape that Opal begins with, and behind it the one a moment later.
fn swinging(ui: *Ui, m: *const Module, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    const p = synth.Scan.Params{ .body = choice(synth.Scan.Body, m, "BODY"), .path = choice(synth.Scan.Path, m, "PATH"), .begin = choice(synth.Scan.Begin, m, "BEGIN"), .place = share(m, "PLACE"), .wide = share(m, "WIDE"), .pace = setting(m, "PACE HZ") * 0.01, .hold = share(m, "HOLD"), .ring = setting(m, "RING MS") / 1000, .dull = share(m, "DULL") };
    synth.Scan.prepare();
    var values: [2][160]f32 = undefined;
    const many: usize = @intCast(std.math.clamp(w - 12, 1, values[0].len));
    var body = synth.Scan{};
    body.strike(&p, 1, 100, 48000);
    // A hammer has only given it speed so far.
    if (p.begin == .hammer) body.wait(&p, 0.05 / p.pace);
    body.picture(values[0][0..many]);
    body.wait(&p, 0.12 / p.pace);
    body.picture(values[1][0..many]);
    const tall = h - 24;
    const mid = y + 18 + @divTrunc(tall, 2);
    // As large as there is room for, with nothing in the middle.
    var top: f32 = 0.05;
    for (values[0][0..many]) |v| top = @max(top, @abs(v));
    for (&values) |*row| for (row[0..many]) |*v| {
        v.* /= top;
    };
    for ([_]usize{ 1, 0 }, [_]u32{ style.off, style.teal }) |k, ink| thread(g, values[k][0..many], x + 6, mid, tall - 6, ink);
    g.text(.small, x + 6, y + 5, style.dim, "SHAPE");
}
/// Four cycles of Ruby, each a few steps after the one before.
fn wandering(ui: *Ui, m: *const Module, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    const p = synth.Walk.Params{ .points = @intFromFloat(setting(m, "POINTS")), .line = choice(synth.Walk.Line, m, "LINES"), .chance = choice(synth.Walk.Chance, m, "CHANCE"), .wild = share(m, "WILD"), .height = share(m, "HEIGHT"), .width = share(m, "WIDTH"), .room = share(m, "ROOM"), .loose = share(m, "LOOSE"), .twice = setting(m, "WALK") == 1, .seed = @intFromFloat(setting(m, "SEED")) };
    var values: [160]f32 = undefined;
    const many: usize = @intCast(std.math.clamp(w - 12, 1, values.len));
    var walk = synth.Walk{};
    walk.start(&p);
    // As many samples as there are columns, at whatever rate that takes.
    const rate: f32 = @floatFromInt(many);
    for (values[0..many]) |*v| v.* = walk.tick(&p, 4, 0, rate * 1.0001)[0];
    const tall = h - 24;
    thread(g, values[0..many], x + 6, y + 18 + @divTrunc(tall, 2), tall - 6, style.red);
    g.text(.small, x + 6, y + 5, style.dim, "WAVE");
}
/// What Dual Scope sees: A bright and B behind it, over a middle line.
fn screen(ui: *Ui, m: *const Module, b: *const Bench, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    const s = &b.state.dual_scope;
    const tall = Bench.ranges[@intCast(std.math.clamp(m.get(2), 0, 2))];
    const mid = y + @divTrunc(h, 2);
    g.rect(x + 2, mid, w - 4, 1, style.edge);
    for ([_]usize{ 1, 0 }) |c| {
        var values: [Bench.points]f32 = undefined;
        for (&values, &s.shown[c]) |*v, *at| v.* = @as(f32, @bitCast(at.load(.monotonic))) / tall;
        const wide: usize = @intCast(std.math.clamp(w - 4, 2, Bench.points));
        thread(g, values[0..wide], x + 2, mid, @divTrunc(h, 2) - 3, if (c == 0) style.teal else style.cv);
    }
    const hz: f32 = @bitCast(s.hz.load(.monotonic));
    const now: f32 = @bitCast(s.now.load(.monotonic));
    var buf: [48]u8 = undefined;
    g.text(.small, x + 6, y + 4, style.dim, if (hz > 0) style.print(&buf, "{d:.2} Hz", .{hz}) else "SCOPE");
    var other: [32]u8 = undefined;
    g.text(.small, x + 6, y + h - 16, style.dim, style.print(&other, "{d:.3}", .{now}));
}
/// The path of Tumbleweed through two of its three values, as a scope with two
/// inputs would draw it.
fn orbit(ui: *Ui, m: *const Module, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    const p = synth.Chaos.Params{ .body = choice(synth.Chaos.Body, m, "BODY"), .chaos = share(m, "CHAOS"), .lock = share(m, "LOCK"), .edge = share(m, "EDGE"), .spread = 1 };
    var v = synth.Chaos{};
    v.start(&p);
    // 64 frames a round, and the start is not shown.
    for (0..640) |_| _ = v.tick(&p, 750, 0, 48000);
    const cx: f32 = @floatFromInt(2 * x + w);
    const cy: f32 = @floatFromInt(2 * y + h + 8);
    const size: f32 = @floatFromInt(@min(w, h) - 16);
    var last = v.tick(&p, 750, 0, 48000);
    for (0..1024) |_| {
        const now = v.tick(&p, 750, 0, 48000);
        g.stroke(cx + last[0] * size, cy - last[1] * size, cx + now[0] * size, cy - now[1] * size, 1.5, style.teal, 0.6, false);
        last = now;
    }
    g.text(.small, x + 6, y + 5, style.dim, "ORBIT");
}
/// The four resonances of Lark over frequency, from 100 Hz to 5 kHz. With a path,
/// each vowel of it is drawn, the first one brightest.
fn throat(ui: *Ui, m: *const Module, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    var p = synth.Choir.Params{ .vowel = share(m, "VOWEL"), .voice = share(m, "VOICE"), .size = share(m, "HEAD"), .sharp = share(m, "SHARP"), .path = choice(synth.Choir.Path, m, "PATH") };
    for (&p.stages, [_][]const u8{ "ONE", "TWO", "THREE", "FOUR" }) |*s, name| s.* = choice(synth.Choir.Vowel, m, name);
    const wide: usize = @intCast(std.math.clamp(w - 12, 2, 200));
    const vowels: usize = if (p.path == .still) 1 else 4;
    var i = vowels;
    while (i > 0) {
        i -= 1;
        var q = p;
        if (p.path != .still) {
            q.path = .still;
            q.vowel = @as(f32, @floatFromInt(@backingInt(p.stages[i]))) / 4;
        }
        var values: [200]f32 = undefined;
        for (values[0..wide], 0..) |*value, k| {
            const hz = 100 * std.math.pow(f32, 50, @as(f32, @floatFromInt(k)) / @as(f32, @floatFromInt(wide - 1)));
            value.* = std.math.clamp(synth.Choir.response(&q, hz) / 45 + 0.85, -1, 1);
        }
        thread(g, values[0..wide], x + 6, y + @divTrunc(h, 2) + 6, @divTrunc(h, 2) - 10, if (i == 0) style.teal else style.dim);
    }
    g.text(.small, x + 6, y + 5, style.dim, "MOUTH");
}
fn thread(g: anytype, values: []const f32, x: i32, mid: i32, tall: i32, ink: u32) void {
    for (values[0 .. values.len - 1], values[1..], 0..) |a, b, i| {
        const left: f32 = @floatFromInt(2 * (x + @as(i32, @intCast(i))));
        const at = struct {
            fn f(v: f32, m: i32, t: i32) f32 {
                return @as(f32, @floatFromInt(2 * m)) - std.math.clamp(v, -1.1, 1.1) * @as(f32, @floatFromInt(t)) / 1.1;
            }
        }.f;
        g.line(left, at(a, mid, tall), left + 2, at(b, mid, tall), 1.5, ink);
    }
}
/// The head from above, and where Sapphire has the sound: ahead is up.
fn around(ui: *Ui, m: *const Module, s: *const fx.Sapphire, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    const cx: f32 = @floatFromInt(2 * x + w);
    const cy: f32 = @floatFromInt(2 * y + h);
    const size: f32 = @floatFromInt(h - 12);
    // Half of the way out is as far as three meters.
    const far = struct {
        fn f(meters: f32) f32 {
            return meters / (meters + 3);
        }
    }.f;
    for ([_]f32{ 1, 3, 10 }) |ring| circle(g, cx, cy, far(ring) * size, style.edge);
    circle(g, cx, cy, 9, style.dim);
    g.line(cx - 4, cy - 8, cx, cy - 14, 1.5, style.dim);
    g.line(cx + 4, cy - 8, cx, cy - 14, 1.5, style.dim);
    const angle = setting(m, "ANGLE") * std.math.rad_per_deg;
    const flat = setting(m, "AWAY M") * 0.1 * @cos(setting(m, "HEIGHT") * std.math.rad_per_deg);
    const still = choice(fx.Sapphire.Move, m, "MOVE") == .still;
    const at: [2]f32 = if (still) .{ @sin(angle) * flat, @cos(angle) * flat } else .{ s.shown[0].load(.monotonic), s.shown[1].load(.monotonic) };
    const half = setting(m, "WIDTH") * 0.5 * std.math.rad_per_deg;
    for ([_]f32{ -half, half }) |turn| {
        const p = [2]f32{ at[0] * @cos(turn) + at[1] * @sin(turn), at[1] * @cos(turn) - at[0] * @sin(turn) };
        const long = @max(0.01, @sqrt(p[0] * p[0] + p[1] * p[1]));
        const out = far(long) * size / long;
        const spot = [2]f32{ cx + p[0] * out, cy - p[1] * out };
        g.line(cx, cy, spot[0], spot[1], 1, style.off);
        g.rect(@as(i32, @intFromFloat(@floor(spot[0] / 2))) - 2, @as(i32, @intFromFloat(@floor(spot[1] / 2))) - 2, 5, 5, style.audio);
    }
}
fn circle(g: anytype, x: f32, y: f32, r: f32, ink: u32) void {
    const parts = 32;
    for (0..parts) |i| {
        const a = std.math.tau * @as(f32, @floatFromInt(i)) / parts;
        const b = a + std.math.tau / @as(f32, parts);
        g.line(x + @cos(a) * r, y + @sin(a) * r, x + @cos(b) * r, y + @sin(b) * r, 1, ink);
    }
}
/// Two cycles of Lyrebird at a low C, as they come out of the folder.
fn folded(ui: *Ui, m: *const Module, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    var p = synth.Complex.Params{ .mode = choice(synth.Complex.Mode, m, "MOD"), .ratio = setting(m, "RATIO"), .rate = setting(m, "RATE HZ") * 0.01, .wave = choice(synth.Complex.Wave, m, "WAVE"), .fm = share(m, "FM"), .am = share(m, "AM"), .stir = share(m, "STIR"), .shape = share(m, "SHAPE"), .model = choice(synth.fold.Model, m, "FOLDER"), .fold = share(m, "FOLD"), .symmetry = share(m, "SYMMETRY"), .sync = choice(synth.Complex.Sync, m, "SYNC"), .blend = share(m, "BLEND") };
    var bird = synth.Complex{};
    var values: [200]f32 = @splat(0);
    const many: usize = @intCast(std.math.clamp(w - 12, 1, values.len));
    const hz = 130.8128;
    // As many samples as there are columns, at whatever rate that takes.
    const rate: f32 = hz * @as(f32, @floatFromInt(many)) / 2;
    for (0..many) |_| _ = bird.tick(&p, hz, 0, rate);
    // The blocker of standing voltage would lean the picture.
    for (values[0..many]) |*v| v.* = bird.tick(&p, hz, 0, rate)[0];
    const tall = h - 24;
    trace(g, values[0..many], x + 6, y + 18 + @divTrunc(tall, 2), tall - 6);
    g.text(.small, x + 6, y + 5, style.dim, "WAVE");
}
/// The three pitch jacks for a middle C. Each scale runs from -50 to +50 cents.
fn pitches(ui: *Ui, m: *const Module, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    g.text(.small, x + 6, y + 5, style.dim, "C4 IN     DETUNE");
    const row = @divTrunc(h - 20, 3);
    const mid = x + @divTrunc(w, 2);
    const spread = m.nearest(2);
    const keys = [_]i32{ 60, 60 + m.nearest(0), 60 + m.nearest(1) };
    for (keys, [_]i32{ 0, -spread, spread }, 0..) |key, cents, i| {
        const top = y + 19 + @as(i32, @intCast(i)) * row;
        const ink: u32 = if (i == 0) style.dim else if (i == 1) style.teal else style.cv;
        var buf: [16]u8 = undefined;
        g.text(.small, x + 6, top, ink, "ABC"[i..][0..1]);
        g.text(.small, x + 21, top, style.bright, notes.pitchName(&buf, @intCast(key)));
        g.text(.small, x + w - 42, top, ink, style.print(&buf, "{s}{d} ct", .{ if (cents > 0) "+" else "", cents }));
        const axis = top + @divTrunc(row + 8, 2);
        const end = mid + @divTrunc(cents * (w - 16), 100);
        g.rect(x + 7, axis, w - 14, 1, style.edge);
        g.rect(mid, axis - 3, 1, 7, style.dim);
        g.rect(@min(mid, end), axis, @intCast(@abs(mid - end)), 1, ink);
        g.rect(end - 1, axis - 2, 3, 5, ink);
    }
}

/// Curves run from (0, 0) at bottom left to (1, 1) at top right.
/// Keep fractional positions for very short attacks and steep transfers.
fn segment(g: anytype, box: style.Area, a: [2]f32, b: [2]f32, ink: u32) void {
    const left: f32 = @floatFromInt(2 * box.x);
    const base: f32 = @floatFromInt(2 * (box.y + box.h));
    const wide: f32 = @floatFromInt(2 * box.w);
    const tall: f32 = @floatFromInt(2 * box.h);
    g.line(left + a[0] * wide, base - a[1] * tall, left + b[0] * wide, base - b[1] * tall, 3, ink);
}
fn contour(ui: *Ui, m: *const Module, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    const attack = m.heard(0);
    const period = attack + m.heard(1);
    const mode = m.nearest(2);
    const curve = m.heard(3) * 0.01;
    const box = style.Area{ .x = x + 7, .y = y + 22, .w = w - 14, .h = h - 44 };
    g.text(.small, x + 6, y + 5, style.dim, switch (mode) {
        0 => "GATE",
        1 => "ONE SHOT",
        else => "CYCLE",
    });
    g.rect(box.x, box.y + box.h, box.w, 1, style.edge);
    // A gate can hold for any length of time. Reserve a quarter for it.
    const hold: f32 = if (mode == 0) 0.25 else 0;
    const repeats: usize = if (mode == 2) 2 else 1;
    const width_of_cycle = 1 / @as(f32, @floatFromInt(repeats));
    const rise = (width_of_cycle - hold) * attack / period;
    for (0..repeats) |i| {
        const start = @as(f32, @floatFromInt(i)) * width_of_cycle;
        const peak = start + rise;
        const fall = peak + hold;
        const end = start + width_of_cycle;
        if (hold > 0) segment(g, box, .{ peak, 1 }, .{ fall, 1 }, style.cv);
        var up = [2]f32{ start, 0 };
        var down = [2]f32{ fall, 1 };
        for (1..17) |j| {
            const t = @as(f32, @floatFromInt(j)) / 16;
            const v = Module.Cabinet.shape(t, curve);
            const a = [2]f32{ start + rise * t, v };
            const b = [2]f32{ fall + (end - fall) * t, 1 - v };
            segment(g, box, up, a, style.teal);
            segment(g, box, down, b, style.teal);
            up = a;
            down = b;
        }
    }
    var buf: [24]u8 = undefined;
    const timing = if (mode == 2) style.print(&buf, "{d:.2} Hz", .{1000 / period}) else style.print(&buf, "{d} / {d} ms", .{ m.nearest(0), m.nearest(1) });
    g.text(.small, x + 6, y + h - 15, style.bright, timing);
}
/// The sum at Clean against the driven output, both from -1 to +1.
fn saturation(ui: *Ui, m: *const Module, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    const box = style.Area{ .x = x + 7, .y = y + 20, .w = w - 14, .h = h - 40 };
    const wet = Module.Cabinet.Wet.init(m.heard(5), m.heard(6));
    const gain = @exp2(m.heard(4) / 6.0206);
    g.text(.small, x + 6, y + 5, style.dim, "CLEAN");
    g.text(.small, x + w - 24, y + 5, style.teal, "OUT");
    g.rect(x + @divTrunc(w, 2), box.y, 1, box.h, style.edge);
    g.rect(box.x, y + @divTrunc(h, 2), box.w, 1, style.edge);
    segment(g, box, .{ 0, 0 }, .{ 1, 1 }, style.dim);
    var last = [2]f32{ 0, 0.5 + 0.5 * wet.apply(@splat(-1), gain)[0] };
    for (1..65) |i| {
        const t = @as(f32, @floatFromInt(i)) / 64;
        const v = wet.apply(@splat(2 * t - 1), gain)[0];
        const next = [2]f32{ t, 0.5 + 0.5 * v };
        segment(g, box, last, next, style.teal);
        last = next;
    }
    g.text(.small, x + 6, y + h - 15, style.dim, "-1     SUM    +1");
}
/// Pre-pan gains at full velocity. The rail below shows pan and its CV range.
fn gains(ui: *Ui, m: *const Module, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    const box = style.Area{ .x = x + 7, .y = y + 20, .w = w - 14, .h = h - 44 };
    g.text(.small, x + 6, y + 5, style.teal, "A LIN");
    g.text(.small, x + w - 36, y + 5, style.cv, "B EXP");
    g.rect(box.x, box.y + @divTrunc(box.h, 2), box.w, 1, style.edge);
    g.rect(box.x, box.y + box.h, box.w, 1, style.edge);
    segment(g, box, .{ 0, 0 }, .{ 1, m.heard(0) * 0.01 }, style.teal);
    const b = m.heard(1) * 0.01;
    var last = [2]f32{ 0, 0 };
    for (1..25) |i| {
        const t = @as(f32, @floatFromInt(i)) / 24;
        const next = [2]f32{ t, b * Module.Cabinet.exponential(t) };
        segment(g, box, last, next, style.cv);
        last = next;
    }
    const mid = x + @divTrunc(w, 2);
    const half = @divTrunc(w, 2) - 19;
    const axis = y + h - 11;
    const pan = mid + @divTrunc(m.nearest(3) * half, 100);
    const reach = @divTrunc(m.nearest(4) * half, 100);
    const left = @max(mid - half, pan - reach);
    const right = @min(mid + half, pan + reach);
    g.text(.small, x + 6, axis - 5, style.dim, "L");
    g.text(.small, x + w - 12, axis - 5, style.dim, "R");
    g.rect(mid - half, axis, 2 * half + 1, 1, style.edge);
    g.rect(left, axis, right - left + 1, 1, style.cv);
    g.rect(mid, axis - 3, 1, 7, style.dim);
    g.rect(pan - 1, axis - 4, 3, 9, style.bright);
}

/// What comes out of Fiddlehead for what goes in, from left to right.
fn transfer(ui: *Ui, m: *const Module, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    const model = choice(synth.fold.Model, m, "MODEL");
    var values: [200]f32 = undefined;
    const many: usize = @intCast(std.math.clamp(w - 12, 2, values.len));
    for (values[0..many], 0..) |*v, i| {
        const in = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(many - 1)) * 2 - 1;
        var f = synth.fold.Folder{};
        // Twice, so that it stands there.
        _ = f.tick(model, in, share(m, "FOLD"), share(m, "SYMMETRY"));
        v.* = f.tick(model, in, share(m, "FOLD"), share(m, "SYMMETRY"));
    }
    const tall = h - 24;
    const mid = y + 18 + @divTrunc(tall, 2);
    g.rect(x + 6, mid, @intCast(many), 1, style.back);
    g.rect(x + 6 + @as(i32, @intCast(many / 2)), y + 18, 1, tall, style.back);
    trace(g, values[0..many], x + 6, mid, tall - 6);
    g.text(.small, x + 6, y + 5, style.dim, "OUT BY IN");
}
/// How Moonflower falls shut after it has been struck.
fn dying(ui: *Ui, m: *const Module, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    const p = synth.Lpg.Params{ .cell = choice(synth.Lpg.Cell, m, "CELL"), .decay = setting(m, "DECAY MS") / 1000 };
    var cell = synth.Lpg{};
    cell.strike(share(m, "STRIKE"));
    const wide: usize = @intCast(@max(1, w - 12));
    // The width is twice the decay.
    const frames = 1000;
    const rate: f32 = 500 / @max(0.02, p.decay);
    const tall = h - 38;
    const base = y + h - 18;
    for (0..wide) |i| {
        for (0..frames / wide) |_| _ = cell.tick(&p, @splat(0), 1e-5, rate);
        const up: i32 = @intFromFloat(cell.open(&p) * @as(f32, @floatFromInt(tall)));
        if (up > 0) g.rect(x + 6 + @as(i32, @intCast(i)), base - up, 1, up, style.teal);
    }
    var buf: [24]u8 = undefined;
    g.text(.small, x + 6, y + 5, style.dim, "STRUCK");
    g.text(.small, x + 6, y + h - 13, style.off, style.print(&buf, "{d:.2} s across", .{p.decay * 2}));
}
/// One rise and fall of Foothills.
fn slope(ui: *Ui, m: *const Module, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    const rise = setting(m, "RISE MS") / 1000;
    const fall = setting(m, "FALL MS") / 1000;
    const wide: usize = @intCast(@max(2, w - 12));
    const rate = @as(f32, @floatFromInt(wide)) / (rise + fall);
    const p = synth.Slope.Params{ .rise = rise, .fall = fall, .curve = share(m, "CURVE") };
    var s = synth.Slope{};
    const tall = h - 38;
    const base = y + h - 18;
    var before: ?i32 = null;
    for (0..wide) |i| {
        const o = s.tick(&p, i == 0, 0, rate);
        const at = base - @as(i32, @intFromFloat(o.value * @as(f32, @floatFromInt(tall))));
        const from = before orelse base;
        g.rect(x + 6 + @as(i32, @intCast(i)), @min(at, from), 1, @as(i32, @intCast(@abs(at - from))) + 2, style.teal);
        before = at;
    }
    var buf: [32]u8 = undefined;
    g.text(.small, x + 6, y + 5, style.dim, "SHAPE");
    g.text(.small, x + 6, y + h - 13, style.off, style.print(&buf, "{d:.2} s", .{rise + fall}));
}
/// The first sixteen values that Dandelion draws from its seed, and which of
/// them let a gate through.
fn draws(ui: *Ui, m: *const Module, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    const p = synth.Uncertainty.Params{ .spread = share(m, "SPREAD"), .bias = share(m, "BIAS"), .scale = choice(synth.Uncertainty.Scale, m, "SCALE"), .range = setting(m, "OCTAVES"), .loop = @intFromFloat(setting(m, "LOOP")), .change = share(m, "CHANGE"), .chance = share(m, "CHANCE"), .seed = @intFromFloat(setting(m, "SEED")) };
    var source = synth.Uncertainty{};
    const step = @max(1, @divTrunc(w - 12, synth.Uncertainty.longest));
    const tall = h - 34;
    const base = y + h - 14;
    for (0..synth.Uncertainty.longest) |i| {
        const o = source.next(&p, true, 1000);
        const up = 1 + @as(i32, @intFromFloat(std.math.clamp(o.stepped / p.range, 0, 1) * @as(f32, @floatFromInt(tall - 1))));
        const at = x + 6 + @as(i32, @intCast(i)) * step;
        // What comes round again is paler.
        g.rect(at, base - up, @max(1, step - 1), up, if (p.loop >= 2 and i >= p.loop) style.dim else style.teal);
        if (source.through) g.rect(at, base + 3, @max(1, step - 1), 3, style.cv);
    }
    g.text(.small, x + 6, y + 5, style.dim, "STEPS AND GATES");
}
/// Which notes Taproot sounds for a middle C.
fn undertones(ui: *Ui, m: *const Module, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    g.text(.small, x + 6, y + 5, style.dim, "FOR A C4");
    const names = [_][]const u8{ "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B" };
    const parts = [_]struct { []const u8, []const u8 }{ .{ "", "NOTE" }, .{ "DIV 1", "LEVEL 1" }, .{ "DIV 2", "LEVEL 2" }, .{ "DIV 3", "LEVEL 3" }, .{ "DIV 4", "LEVEL 4" } };
    const step = @max(11, @divTrunc(h - 22, @as(i32, parts.len)));
    for (parts, 0..) |part_of, i| {
        const n: f32 = if (part_of[0].len == 0) 1 else setting(m, part_of[0]);
        const level = share(m, part_of[1]);
        const key = 60 - 12 * std.math.log2(n);
        const whole = @round(key);
        const off: i32 = @intFromFloat(@round((key - whole) * 100));
        const k: i32 = @intFromFloat(whole);
        var buf: [32]u8 = undefined;
        const at = y + 20 + @as(i32, @intCast(i)) * step;
        const ink: u32 = if (level > 0) style.bright else style.off;
        const note = names[@intCast(@mod(k, 12))];
        const words = if (off == 0) style.print(&buf, "/{d} {s}{d}", .{ @as(u32, @intFromFloat(n)), note, @divFloor(k, 12) - 1 }) else style.print(&buf, "/{d} {s}{d} {s}{d}", .{ @as(u32, @intFromFloat(n)), note, @divFloor(k, 12) - 1, if (off > 0) "+" else "-", @abs(off) });
        g.text(.small, x + 6, at, ink, words);
        const long: i32 = @intFromFloat(level * @as(f32, @floatFromInt(w - 74)));
        if (long > 0) g.rect(x + 68, at + 2, long, 5, style.teal);
    }
}
/// The last wave that was worked out. A frame is drawn far more often than a
/// knob is turned, and the germanium fuzz takes a while.
var waved: struct { settings: [4]f32 = @splat(-1), values: [114]f32 = undefined } = .{};
/// What Fuzz Pedals makes of one cycle of a tone.
fn wave(ui: *Ui, m: *const Module, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    const settings = [4]f32{ setting(m, "CIRCUIT"), share(m, "GAIN"), share(m, "TONE"), share(m, "PICKUP") };
    if (!std.mem.eql(f32, &settings, &waved.settings)) {
        waved.settings = settings;
        fx.Porcupine.picture(choice(fx.Porcupine.Circuit, m, "CIRCUIT"), settings[1], settings[2], settings[3], &waved.values);
    }
    const many: usize = @intCast(std.math.clamp(w - 12, 2, waved.values.len));
    const tall = h - 24;
    const mid = y + 18 + @divTrunc(tall, 2);
    g.rect(x + 6, mid, @intCast(many), 1, style.back);
    trace(g, waved.values[0..many], x + 6, mid, tall - 4);
    g.text(.small, x + 6, y + 5, style.dim, "A TONE, OUT");
}
/// How loud each frequency of a short answer to a click is, from 40 Hz to 12 kHz
/// on the way across, drawn against `zero`: `range` dB from the top to the
/// bottom.
fn spectrum(g: anytype, impulse: []const f32, rate: f32, x: i32, y: i32, w: i32, tall: i32, zero: f32, range: f32) void {
    var before: ?i32 = null;
    for (0..@intCast(@max(0, w))) |i| {
        const hz = 40 * std.math.pow(f64, 300, @as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(@max(1, w - 1))));
        // A turning arrow, so that no sine has to be worked out at every step.
        const turn = std.math.tau * hz / rate;
        const step = [2]f64{ @cos(turn), @sin(turn) };
        var arrow = [2]f64{ 1, 0 };
        var sum = [2]f64{ 0, 0 };
        for (impulse) |v| {
            sum[0] += v * arrow[0];
            sum[1] += v * arrow[1];
            // Put aside first, because the old one is read twice.
            const next = [2]f64{ arrow[0] * step[0] - arrow[1] * step[1], arrow[0] * step[1] + arrow[1] * step[0] };
            arrow = next;
        }
        const db: f32 = @floatCast(10 * std.math.log10(@max(1e-12, sum[0] * sum[0] + sum[1] * sum[1])));
        const at = y + @as(i32, @intFromFloat(std.math.clamp((zero - db) / range, 0, 1) * @as(f32, @floatFromInt(tall - 1))));
        const from = before orelse at;
        g.rect(x + @as(i32, @intCast(i)), @min(at, from), 1, @as(i32, @intCast(@abs(at - from))) + 1, style.teal);
        before = at;
    }
}
/// Lines at 100 Hz, 1 kHz and 10 kHz under a spectrum.
fn decades(g: anytype, x: i32, y: i32, w: i32, tall: i32) void {
    for ([_]f32{ 100, 1000, 10000 }) |hz| {
        const at: i32 = @intFromFloat(std.math.log(f32, 300, hz / 40) * @as(f32, @floatFromInt(w - 1)));
        g.rect(x + at, y, 1, tall, style.back);
    }
}
/// What the tone knobs of Tube Amp leave of each frequency.
fn tone(ui: *Ui, m: *const Module, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    var impulse: [3072]f32 = undefined;
    fx.Elk.network(choice(fx.Elk.Model, m, "MODEL"), share(m, "BASS"), share(m, "MID"), share(m, "TREBLE"), 48000, &impulse);
    const tall = h - 24;
    decades(g, x + 6, y + 18, w - 12, tall);
    spectrum(g, &impulse, 48000, x + 6, y + 18, w - 12, tall, 3, 33);
    g.text(.small, x + 6, y + 5, style.dim, "TONE CONTROLS");
}
/// What the knobs of Passive EQ do together, which is seldom what their names say.
fn passive(ui: *Ui, m: *const Module, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    var impulse: [4096]f32 = undefined;
    const p = fx.Sandstone;
    p.impulse(.{ .low = p.lows[@intFromFloat(setting(m, "LOW HZ"))], .low_lift = share(m, "LOW LIFT"), .low_cut = share(m, "LOW CUT"), .high = p.highs[@intFromFloat(setting(m, "HIGH HZ"))], .high_lift = share(m, "HI LIFT"), .width = share(m, "WIDTH"), .top = p.tops[@intFromFloat(setting(m, "TOP HZ"))], .top_cut = share(m, "TOP CUT") }, setting(m, "MID HZ"), setting(m, "MID DB") / 10, 48000, &impulse);
    const tall = h - 24;
    decades(g, x + 6, y + 18, w - 12, tall);
    spectrum(g, &impulse, 48000, x + 6, y + 18, w - 12, tall, 20, 40);
    g.rect(x + 6, y + 18 + @divTrunc(tall, 2), w - 12, 1, style.edge);
    g.text(.small, x + 6, y + 5, style.dim, "+20 TO -20 dB");
}
/// What Kiln makes of each height of a wave, and how far the sound goes along it now.
fn fired(ui: *Ui, m: *const Module, s: *const fx.Kiln, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    var buf: [40]u8 = undefined;
    const matched: f32 = @bitCast(s.shown[1].load(.monotonic));
    g.text(.small, x + 6, y + 5, style.dim, if (setting(m, "MATCH") == 1) style.print(&buf, "MATCH {d:.1} dB", .{fx.dsp.decibels(matched)}) else "IN AND OUT");
    const wide = w - 12;
    const tall = h - 24;
    const top = y + 18;
    const loud = @min(1, @as(f32, @bitCast(s.shown[0].load(.monotonic))));
    g.rect(x + 6 + @divTrunc(wide, 2), top, 1, tall, style.back);
    g.rect(x + 6, top + @divTrunc(tall, 2), wide, 1, style.back);
    var before: ?i32 = null;
    for (0..@intCast(@max(2, wide))) |i| {
        const in = 2 * @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(@max(1, wide - 1))) - 1;
        const place = struct {
            fn of(v: f32, room: i32) i32 {
                return @intFromFloat((0.5 - 0.5 * std.math.clamp(v, -1, 1)) * @as(f32, @floatFromInt(room - 2)));
            }
        }.of;
        const at = top + place(fx.Kiln.drawn(in, setting(m, "DRIVE DB") / 10, share(m, "BIAS"), share(m, "EDGE")), tall);
        const from = before orelse at;
        g.rect(x + 6 + @as(i32, @intCast(i)), @min(at, from), 1, @as(i32, @intCast(@abs(at - from))) + 2, if (loud > 0.001 and @abs(in) <= loud) style.cv else style.teal);
        before = at;
        // Without it, everything would come out as it went in.
        if (i % 4 == 0) g.rect(x + 6 + @as(i32, @intCast(i)), top + place(in, tall), 1, 1, style.dim);
    }
}
/// How loud Vintage Comp lets a sound out for how loud it comes in, and what its
/// two knobs for time mean for the cell that is chosen.
fn squeeze(ui: *Ui, m: *const Module, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    const cell = choice(fx.Badger.Cell, m, "CELL");
    const t = cell.times();
    var buf: [40]u8 = undefined;
    const attack = fx.Badger.Core.between(t[0], t[1], share(m, "ATTACK"));
    const release = fx.Badger.Core.between(t[2], t[3], share(m, "RELEASE"));
    g.text(.small, x + 6, y + 5, style.dim, if (attack < 1) style.print(&buf, "IN {d:.2} ms", .{attack}) else style.print(&buf, "IN {d:.1} ms", .{attack}));
    g.text(.small, x + 6, y + 17, style.dim, if (cell == .optical) "OUT BY ITSELF" else style.print(&buf, "OUT {d:.0} ms", .{release}));
    const wide = w - 12;
    const tall = h - 38;
    const top = y + 32;
    const all = cell == .transistor and setting(m, "ALL IN") == 1;
    const threshold = setting(m, "THRESH") / 10;
    const ratio = if (all) 20 else setting(m, "RATIO") / 10;
    const room: f32 = 60;
    var before: ?i32 = null;
    for (0..@intCast(@max(1, wide))) |i| {
        const in = -room + room * @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(wide - 1));
        const at = top + @as(i32, @intFromFloat(std.math.clamp(-(in - fx.Badger.Core.rests(cell, threshold, ratio, in)) / room, 0, 1) * @as(f32, @floatFromInt(tall - 2))));
        const from = before orelse at;
        g.rect(x + 6 + @as(i32, @intCast(i)), @min(at, from), 1, @as(i32, @intCast(@abs(at - from))) + 2, style.teal);
        before = at;
        // Without it, everything would come out as it went in.
        if (i % 4 == 0) g.rect(x + 6 + @as(i32, @intCast(i)), top + @as(i32, @intFromFloat(-in / room * @as(f32, @floatFromInt(tall - 2)))), 1, 1, style.dim);
    }
}
/// How a compressor named after a star turns down, how fast it is, and what it does now.
fn starred(ui: *Ui, s: *const fx.star.Shown, named: bool, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    var buf: [40]u8 = undefined;
    const attack = s.get(.attack);
    const release = s.get(.release);
    // Nothing is known before the first block has played.
    if (release <= 0) return;
    g.text(.small, x + 6, y + 5, style.dim, if (attack < 1) style.print(&buf, "IN {d:.2} ms", .{attack}) else style.print(&buf, "IN {d:.1} ms", .{attack}));
    g.text(.small, x + 6, y + 17, style.dim, style.print(&buf, "OUT {d:.0} ms", .{release}));
    var top = y + 32;
    if (named) {
        g.text(.small, x + 6, y + 29, style.teal, fx.star.Model.names[s.at()]);
        top += 12;
    }
    const wide = w - 20;
    const tall = y + h - 6 - top;
    const room: f32 = 60;
    var before: ?i32 = null;
    for (0..@intCast(@max(2, wide))) |i| {
        const in = -room + room * @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(@max(1, wide - 1)));
        const at = top + @as(i32, @intFromFloat(std.math.clamp(-(in - s.rests(in)) / room, 0, 1) * @as(f32, @floatFromInt(tall - 2))));
        const from = before orelse at;
        g.rect(x + 6 + @as(i32, @intCast(i)), @min(at, from), 1, @as(i32, @intCast(@abs(at - from))) + 2, style.teal);
        before = at;
        if (i % 4 == 0) g.rect(x + 6 + @as(i32, @intCast(i)), top + @as(i32, @intFromFloat(-in / room * @as(f32, @floatFromInt(tall - 2)))), 1, 1, style.dim);
    }
    // From the top down, a whole panel for 24 dB.
    g.rect(x + w - 10, top, 4, tall, style.back);
    const down: i32 = @intFromFloat(std.math.clamp(s.get(.cut) / 24, 0, 1) * @as(f32, @floatFromInt(tall)));
    if (down > 0) g.rect(x + w - 10, top, 4, down, style.cv);
}
/// The tones that Driftwood has for a middle C, how loud each of them is where it
/// is struck, and how long it rings.
fn rings(ui: *Ui, m: *const Module, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    var lines: [synth.Modal.most]synth.Modal.Line = undefined;
    const p = synth.Modal.Params{ .body = choice(synth.Modal.Body, m, "BODY"), .place = share(m, "PLACE"), .ring = setting(m, "RING MS") / 1000, .damp = share(m, "DAMP") };
    const many = synth.Modal.picture(&p, &lines);
    const tall: f32 = @floatFromInt(h - 26);
    const base = y + h - 6;
    for (lines[0..many]) |l| {
        const at = x + 8 + @as(i32, @intFromFloat(std.math.log2(l.hz / 100) / 6.7 * @as(f32, @floatFromInt(w - 24))));
        if (at < x + 6 or at > x + w - 8) continue;
        const up: i32 = @intFromFloat(@max(2, @sqrt(l.level) * tall));
        g.rect(at, base - up, 2, up, style.teal);
        // As wide as it is long in time.
        const long: i32 = @intFromFloat(std.math.clamp(6 + 5 * std.math.log2(l.time), 1, 24));
        g.rect(at, base - up, @min(long, x + w - 6 - at), 2, style.cv);
    }
    g.text(.small, x + 6, y + 5, style.dim, "ITS TONES");
}
/// Two turns of what a string or a pipe gives with these settings. It has to be
/// played for that, so what it gave is kept until a knob is turned.
var played: struct { key: u64 = 0, values: [200]f32 = @splat(0) } = .{};
var string: synth.Strand = .{};
var pipe: synth.Pipe = .{};
var macro: synth.Macro = .{};
fn sounded(ui: *Ui, m: *const Module, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    const many: usize = @intCast(std.math.clamp(w - 12, 2, played.values.len));
    var hash = std.hash.Wyhash.init(many);
    hash.update(@tagName(m.kind));
    for (m.about.params) |p| hash.update(std.mem.asBytes(&setting(m, p.name)));
    const key = hash.final();
    if (key != played.key) {
        played.key = key;
        // As many frames as there are columns.
        const hz: f32 = 48000 * 2 / @as(f32, @floatFromInt(many));
        // A note of that height would be a very short string, so it stands for a
        // lower one that is played slower.
        const rate: f32 = 48000 * 220 / hz;
        var top: f32 = 0;
        if (m.kind == .gossamer) {
            const p = synth.Strand.Params{ .with = choice(synth.Strand.With, m, "WITH"), .hard = share(m, "HARD"), .weight = share(m, "WEIGHT"), .place = share(m, "PLACE"), .strings = 1, .bridge = 0, .damp = share(m, "DAMP"), .stiff = share(m, "STIFF"), .pickup = choice(synth.Strand.Pickup, m, "PICKUP"), .at = share(m, "NEAR"), .body = choice(synth.Strand.Body, m, "BODY"), .wood = share(m, "WOOD"), .spread = 0 };
            string = .{};
            string.strike(&p, 220, 0.8, rate);
            for (0..if (p.with == .bow) many * 12 else many / 2) |_| _ = string.tick(&p, 220, 0, rate);
            for (played.values[0..many]) |*v| v.* = string.tick(&p, 220, 0, rate)[0];
        } else if (m.kind == .chameleon) {
            const p = synth.Macro.Params{ .engine = choice(synth.Macro.Engine, m, "ENGINE"), .harmonics = share(m, "HARMON"), .timbre = share(m, "TIMBRE"), .morph = share(m, "MORPH"), .spread = 0 };
            macro = .{};
            macro.strike(&p, 220, 0.8, rate);
            for (0..if (p.engine.struck()) many / 4 else many * 12) |_| _ = macro.tick(&p, 220, 0, rate);
            for (played.values[0..many]) |*v| v.* = macro.tick(&p, 220, 0, rate)[0];
        } else {
            const p = synth.Pipe.Params{ .blown = choice(synth.Pipe.Blown, m, "BLOWN"), .bore = choice(synth.Pipe.Bore, m, "BORE"), .breath = share(m, "BREATH"), .mouth = share(m, "MOUTH"), .air = 0, .bell = share(m, "BELL"), .blare = share(m, "BLARE"), .attack = 0.005, .sway = 0 };
            pipe = .{};
            pipe.start(0.8);
            for (0..many * 25) |_| _ = pipe.tick(&p, 220, 0, rate);
            for (played.values[0..many]) |*v| v.* = pipe.tick(&p, 220, 0, rate)[0];
        }
        for (played.values[0..many]) |v| top = @max(top, @abs(v));
        for (played.values[0..many]) |*v| v.* /= @max(0.001, top);
    }
    const tall = h - 24;
    const mid = y + 18 + @divTrunc(tall, 2);
    g.rect(x + 6, mid, @intCast(many), 1, style.back);
    trace(g, played.values[0..many], x + 6, mid, tall - 4);
    g.text(.small, x + 6, y + 5, style.dim, "ITS WAVE");
}
/// The five bands of Five-Band Comp between their edges: how high the threshold of each
/// stands, and how far it is turned down at the moment.
fn lands(ui: *Ui, m: *const Module, s: *const fx.Badlands, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    const wide = w - 12;
    const tall = h - 24;
    const top = y + 18;
    const across = struct {
        fn f(hz: f32, over: i32) i32 {
            return @intFromFloat(std.math.clamp(std.math.log2(hz / 20) / 10, 0, 1) * @as(f32, @floatFromInt(over)));
        }
    }.f;
    var from: i32 = 0;
    for (0..fx.Badlands.bands) |k| {
        const to = if (k + 1 < fx.Badlands.bands) @max(from + 2, across(m.heard(k), wide)) else wide;
        const room = @max(1, to - from - 2);
        const threshold = @as(f32, @floatFromInt(m.nearest(fx.Badlands.first + k * fx.Badlands.each + 1))) / 10;
        const at = top + @as(i32, @intFromFloat(std.math.clamp(-threshold / 60, 0, 1) * @as(f32, @floatFromInt(tall - 2))));
        g.rect(x + 6 + from, at, room, top + tall - at, style.back);
        g.rect(x + 6 + from, at, room, 2, style.teal);
        // From the top down, a whole panel for 24 dB.
        const less = @as(f32, @floatFromInt(s.shown[k].load(.monotonic))) / 240;
        const down: i32 = @intFromFloat(@min(1, less) * @as(f32, @floatFromInt(tall)));
        if (down > 0) g.rect(x + 6 + from, top, room, down, style.cv);
        from = to;
    }
    g.text(.small, x + 6, y + 5, style.dim, "BANDS");
}
/// The way of Whirlpool, seen from one side.
fn whirl(ui: *Ui, m: *const Module, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    var way: [700][2]f32 = undefined;
    Module.Works.Eddy.picture(@intFromFloat(setting(m, "SHAPE")), share(m, "CHAOS"), &way);
    const wide: f32 = @floatFromInt(2 * (w - 14));
    const tall: f32 = @floatFromInt(2 * (h - 14));
    var before: ?[2]f32 = null;
    for (way) |p| {
        const at = [2]f32{ @as(f32, @floatFromInt(2 * (x + 7))) + (p[0] + 1) / 2 * wide, @as(f32, @floatFromInt(2 * (y + 7))) + (1 - p[1]) / 2 * tall };
        if (before) |b| g.line(b[0], b[1], at[0], at[1], 1, style.teal);
        before = at;
    }
}
/// The note that Starling hears, and how far it is from its key.
fn tuned(ui: *Ui, m: *const Module, b: *const Module.Starling, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    ui.button(x + 4, y + 4, w - 8, "PLAY A TRACK", style.teal, false, .{ .bird = m.id });
    const mid = x + @divTrunc(w, 2);
    const base = y + h - 16;
    for (0..11) |i| {
        const k: i32 = @as(i32, @intCast(i)) - 5;
        const tall: i32 = if (k == 0) 12 else if (@mod(k, 5) == 0) 8 else 4;
        g.rect(mid + k * 11, base - tall, 1, tall, if (k == 0) style.bright else style.edge);
    }
    const beats = setting(m, "HEARS") == @as(f32, @floatFromInt(@backingInt(@TypeOf(b.live.set.ear).beats)));
    const p = b.hears() orelse return g.text(.small, x + 8, y + 32, style.dim, if (beats) "Kick, snare, hat" else "Listening");
    const key = @round(std.math.clamp(p, 0, 127));
    var buf: [16]u8 = undefined;
    g.text(.value, x + 8, y + 30, style.bright, notes.pitchName(&buf, @intFromFloat(key)));
    const cents: i32 = @intFromFloat(@round((p - key) * 100));
    g.text(.small, x + 56, y + 34, style.dim, style.print(&buf, "{s}{d} ct", .{ if (cents > 0) "+" else "", cents }));
    g.rect(mid + @divTrunc(cents * 11, 10) - 1, base - 18, 3, 18, if (@abs(cents) < 6) style.teal else style.cv);
}
/// The response of the speaker and microphone of Mic Cabinet.
fn speaker(ui: *Ui, m: *const Module, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    var impulse: [2048]f32 = undefined;
    fx.Hollow.impulse(choice(fx.Hollow.Cab, m, "CAB"), choice(fx.Hollow.Mic, m, "MIC"), share(m, "EDGE"), setting(m, "DIST CM"), 48000, &impulse);
    const tall = h - 24;
    decades(g, x + 6, y + 18, w - 12, tall);
    spectrum(g, &impulse, 48000, x + 6, y + 18, w - 12, tall, 12, 42);
    g.text(.small, x + 6, y + 5, style.dim, "RESPONSE");
}
/// Where the heads of Echo Canyon stand, the ones that play filled in.
fn heads(ui: *Ui, m: *const Module, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    const far = fx.Canyon.distances(choice(fx.Canyon.Model, m, "MODEL"));
    const on = fx.Canyon.playing[@intFromFloat(setting(m, "HEADS"))];
    const sync: usize = @intFromFloat(setting(m, "SYNC"));
    const tall = h - 42;
    const base = y + h - 24;
    g.rect(x + 6, base, w - 12, 1, style.edge);
    for (far, 0..) |distance, k| {
        const at = x + 6 + @as(i32, @intFromFloat(distance / far[3] * @as(f32, @floatFromInt(w - 20))));
        const plays = on >> @intCast(k) & 1 != 0;
        if (plays) g.rect(at, base - tall, 7, tall, style.teal) else g.frame(at, base - tall, 7, tall, style.off);
        var buf: [4]u8 = undefined;
        g.text(.small, at + 1, base + 4, if (plays) style.bright else style.off, style.print(&buf, "{d}", .{k + 1}));
    }
    var buf: [32]u8 = undefined;
    const words = if (setting(m, "STOP") == 1) "STOPPED" else if (sync == 0) style.print(&buf, "HEAD 1 AT {d} ms", .{@as(u32, @intFromFloat(setting(m, "TIME MS")))}) else style.print(&buf, "HEAD 1 AT {s}", .{fx.dsp.sync_names[sync]});
    g.text(.small, x + 6, y + 5, style.dim, words);
}
/// Where the taps of Cricket fall in their time, what goes left above the line
/// and what goes right below it.
fn taps(ui: *Ui, m: *const Module, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    var table = fx.Cricket.Table{};
    table.make(.{ .taps = @intFromFloat(setting(m, "TAPS")), .pattern = choice(fx.Cricket.Pattern, m, "PATTERN"), .shape = share(m, "SHAPE"), .pan = @intFromFloat(setting(m, "PAN")), .tilt = share(m, "TILT"), .drop = share(m, "DROP"), .seed = @intFromFloat(setting(m, "SEED")), .rate = 48000 });
    const tall = h - 24;
    const half = @divTrunc(tall, 2);
    const mid = y + 18 + half;
    const wide: f32 = @floatFromInt(w - 14);
    g.rect(x + 6, mid, w - 12, 1, style.edge);
    for (1..4) |k| g.rect(x + 6 + @as(i32, @intFromFloat(wide * @as(f32, @floatFromInt(k)) / 4)), y + 18, 1, tall, style.back);
    // The loudest one fills its half.
    var most: f32 = 1e-6;
    for (table.taps[0..table.count]) |tap| most = @max(most, @max(tap.gain[0], tap.gain[1]));
    for (table.taps[0..table.count]) |tap| {
        const at = x + 6 + @as(i32, @intFromFloat(tap.at * wide));
        const up: i32 = @intFromFloat(tap.gain[0] / most * @as(f32, @floatFromInt(half - 1)));
        const down: i32 = @intFromFloat(tap.gain[1] / most * @as(f32, @floatFromInt(half - 1)));
        if (up + down > 0) g.rect(at, mid - up, 2, up + down + 1, style.teal);
    }
    g.text(.small, x + 6, y + 5, style.dim, "TAPS  L OVER R");
}
/// What Mockingbird answers with: the half steps of each tap or repeat over what
/// was played.
fn voices(ui: *Ui, m: *const Module, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    const mode = choice(fx.Mockingbird.Mode, m, "MODE");
    const interval = setting(m, "INTERVAL");
    const chord = fx.Mockingbird.chords[@intFromFloat(setting(m, "CHORD"))];
    var steps: [4]f32 = undefined;
    for (&steps, 0..) |*s, k| s.* = switch (mode) {
        .climb => interval * @as(f32, @floatFromInt(k + 1)),
        .chord => @floatFromInt(chord[k]),
        .reverse => interval,
    };
    var most: f32 = 12;
    for (steps) |s| most = @max(most, @abs(s));
    const half = @divTrunc(h - 40, 2);
    const mid = y + 30 + half;
    g.rect(x + 6, mid, w - 12, 1, style.edge);
    const column = @divTrunc(w - 12, 4);
    for (steps, 0..) |s, k| {
        const at = x + 6 + @as(i32, @intCast(k)) * column;
        const up: i32 = @intFromFloat(s / most * @as(f32, @floatFromInt(half - 8)));
        g.rect(at + 4, @min(mid, mid - up), column - 8, @as(i32, @intCast(@abs(up))) + 2, style.teal);
        var buf: [8]u8 = undefined;
        const n: i32 = @intFromFloat(s);
        const words = if (n > 0) style.print(&buf, "+{d}", .{n}) else style.print(&buf, "{d}", .{n});
        g.text(.small, at + 4, if (up >= 0) mid - up - 11 else mid - up + 4, style.bright, words);
    }
    g.text(.small, x + 6, y + 5, style.dim, switch (mode) {
        .climb => "EACH REPEAT",
        .chord => "THE FOUR TAPS",
        .reverse => "BACKWARDS",
    });
}
/// How many seconds each frequency of Great Basin lasts.
fn decay(ui: *Ui, m: *const Module, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    var values: [64]f32 = undefined;
    for (values[0..m.params.len], 0..) |*v, i| v.* = @floatFromInt(m.nearest(i));
    const settings = values[0..m.params.len];
    const left = x + 6;
    const wide = w - 12;
    const top = y + 18;
    const tall = h - 30;
    // From 0.1 to 60 seconds, each step up as far for twice as long.
    const Way = struct {
        fn up(seconds: f32, room: i32) i32 {
            return @intFromFloat(std.math.clamp(@log(@max(0.1, seconds) / 0.1) / @log(600.0), 0, 1) * @as(f32, @floatFromInt(room - 1)));
        }
    };
    for ([_]f32{ 0.3, 1, 3, 10 }, [_][]const u8{ "", "1s", "", "10s" }) |line, words| {
        const at = top + tall - 1 - Way.up(line, tall);
        g.rect(left, at, wide, 1, style.back);
        if (words.len > 0) g.text(.small, left + 2, at - 11, style.off, words);
    }
    var i: i32 = 0;
    var before: ?i32 = null;
    while (i < wide) : (i += 1) {
        const hz = 30 * std.math.pow(f32, 600, @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(wide - 1)));
        const at = top + tall - 1 - Way.up(fx.Basin.lasts(settings, hz, 48000), tall);
        const from = before orelse at;
        g.rect(left + i, @min(at, from), 1, @as(i32, @intCast(@abs(at - from))) + 2, style.teal);
        before = at;
    }
    g.text(.small, left, y + 5, style.dim, "DECAY");
    g.text(.small, left, y + h - 13, style.off, "30");
    g.text(.small, left + @divTrunc(wide, 2) - 8, y + h - 13, style.off, "700");
    g.text(.small, left + wide - 24, y + h - 13, style.off, "18k");
}
/// The sheet of Frozen Lake, with the driver and the two pickups on it.
fn sheet(ui: *Ui, m: *const Module, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    var values: [64]f32 = undefined;
    for (values[0..m.params.len], 0..) |*v, i| v.* = @floatFromInt(m.nearest(i));
    const p = fx.dsp.Reader(fx.Lake.info.params){ .v = values[0..m.params.len] };
    const across = p.get("WIDE M");
    const along = p.get("LONG M");
    // As large as fits, in its own shape.
    const room_w: f32 = @floatFromInt(w - 16);
    const room_h: f32 = @floatFromInt(h - 24);
    const scale = @min(room_w / across, room_h / along);
    const sw: i32 = @intFromFloat(across * scale);
    const sh: i32 = @intFromFloat(along * scale);
    const sx = x + @divTrunc(w - sw, 2);
    const sy = y + 6 + @divTrunc(h - 24 - sh, 2);
    g.rect(sx, sy, sw, sh, style.back);
    g.frame(sx, sy, sw, sh, style.edge);
    const Spot = struct { f32, f32, u32 };
    const px = p.part("PICK X");
    const py = p.part("PICK Y");
    for ([_]Spot{ .{ p.part("DRIVE X"), p.part("DRIVE Y"), style.lanes[1] }, .{ px, py, style.teal }, .{ 1 - px * 0.93, py, style.teal } }) |spot| {
        const cx = sx + @as(i32, @intFromFloat((0.02 + 0.96 * spot[0]) * @as(f32, @floatFromInt(sw))));
        const cy = sy + @as(i32, @intFromFloat((0.02 + 0.96 * spot[1]) * @as(f32, @floatFromInt(sh))));
        g.disc(@floatFromInt(cx * 2), @floatFromInt(cy * 2), 6, spot[2], 1);
    }
    g.text(.small, x + 6, y + h - 13, style.dim, fx.lake.metals[p.pick("METAL")].name);
}
/// The response of Fossil as it is played, and a button to load another.
fn response(ui: *Ui, m: *const Module, t: *const fx.Fossil, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    var values: [64]f32 = undefined;
    for (values[0..m.params.len], 0..) |*v, i| v.* = @floatFromInt(m.nearest(i));
    const p = fx.dsp.Reader(fx.Fossil.info.params){ .v = values[0..m.params.len] };
    const shape = fx.Fossil.Shape{ .space = p.pick("SPACE"), .length = @round(p.get("LENGTH")), .fade = @round(p.get("FADE")), .stretch = @round(p.get("STRETCH")), .reverse = p.on("REVERSE") };
    // A file can be dropped anywhere on the picture.
    ui.hit(x, y, w, h, .{ .gauge = m.id });
    ui.button(x + 4, y + 4, 52, "LOAD", style.drums, false, .{ .sample = m.id });
    const own = shape.space == fx.Fossil.own;
    const name = if (!own) fx.Fossil.spaces[shape.space].name else if (t.latest) |one| one.name() else "No file";
    g.text(.small, x + 62, y + 7, style.bright, style.fit(name, 16));
    var buf: [24]u8 = undefined;
    const frames = shape.frames(t.latest, 48000);
    g.text(.small, x + 62, y + 19, style.dim, style.print(&buf, "{d:.2} s", .{@as(f32, @floatFromInt(frames[0])) / 48000}));
    var tops: [80]f32 = undefined;
    const many: usize = @intCast(@min(tops.len * 2, @max(0, w - 12)) / 2);
    const tall = h - 38;
    if (own and t.latest == null) {
        g.text(.small, x + 8, y + 34 + @divTrunc(tall, 2), style.dim, "Drop a sound file here");
        return;
    }
    fx.Fossil.outline(shape, t.latest, 48000, tops[0..many]);
    const mid = y + 32 + @divTrunc(tall, 2);
    for (tops[0..many], 0..) |v, i| {
        // By its root, so that the quiet end of a tail still shows.
        const half: i32 = @intFromFloat(@sqrt(v) * @as(f32, @floatFromInt(@divTrunc(tall, 2))));
        g.rect(x + 6 + @as(i32, @intCast(i)) * 2, mid - half, 1, half * 2 + 1, style.teal);
    }
}
/// It measures from the beginning again.
pub fn again(s: *Session, id: u32) void {
    const m = s.patch.find(id) orelse return;
    if (m.kind == .loudness) m.state.fx.fx.loudness.state.again.store(true, .release);
}
fn said(buf: []u8, what: Loudness.Said, v: f32) []const u8 {
    if (v <= Loudness.nothing + 1) return "-";
    // No minus in front of a zero.
    const n = if (@abs(v) < 0.05) 0 else v;
    return if (what == .width) style.print(buf, "{d:.2}", .{n}) else style.print(buf, "{d:.1}", .{n});
}
fn loudness(ui: *Ui, m: *const Module, t: *const Loudness, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    const target: f32 = @floatFromInt(m.nearest(0));
    const left = 122;
    const rows = [_]struct { Loudness.Said, []const u8 }{ .{ .integrated, "INTEGRATED" }, .{ .short, "3 SECONDS" }, .{ .momentary, "0.4 SECONDS" }, .{ .range, "RANGE" }, .{ .peak, "TRUE PEAK" }, .{ .width, "ALIKE" } };
    const many: i32 = @min(rows.len, @divTrunc(h, 15));
    const step = @divTrunc(h, many);
    for (rows[0..@intCast(many)], 0..) |r, i| {
        var buf: [16]u8 = undefined;
        const v = t.get(r[0]);
        const at = y + @as(i32, @intCast(i)) * step + @divTrunc(step, 2) - 4;
        const ink: u32 = switch (r[0]) {
            .integrated => if (v > target + 1) style.red else if (v > target - 1) style.teal else style.bright,
            .peak => if (v > -1) style.red else style.bright,
            // The sides cancel each other when they are added up.
            .width => if (v < 0 and v > Loudness.nothing) style.red else style.bright,
            else => style.bright,
        };
        g.text(.small, x + 6, at, style.dim, r[1]);
        const words = said(&buf, r[0], v);
        g.text(.small, x + left - 6 - 6 * @as(i32, @intCast(words.len)), at, ink, words);
    }
    // The last seconds, between -40 and 0.
    const Way = struct {
        fn of(v: f32, tall: i32) i32 {
            return @intFromFloat(std.math.clamp(-v / 40, 0, 1) * @as(f32, @floatFromInt(tall)));
        }
    };
    const right = w - left - 6;
    const tall = h - 8;
    const n: i32 = @min(right, Loudness.drawn);
    const turns = t.turns.load(.acquire);
    var i: i32 = 0;
    while (i < n) : (i += 1) {
        const back: u32 = @intCast(n - i);
        if (back > turns) continue;
        const v: f32 = @bitCast(t.curve[(turns - back) % Loudness.drawn].load(.monotonic));
        const at = Way.of(v, tall);
        if (at < tall) g.rect(x + left + right - n + i, y + 4 + at, 1, tall - at, if (v > target + 3) style.lanes[1] else style.teal);
    }
    g.rect(x + left, y + 4 + Way.of(target, tall), right, 1, style.cv);
    ui.hit(x, y, w, h, .{ .gauge = m.id });
}
fn console(ui: *Ui, t: *const fx.Console, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    const n: i32 = @intCast(t.shown.load(.acquire));
    var buf: [24]u8 = undefined;
    g.text(.small, x + 6, y + 5, style.dim, if (n == 1) "1 CHANNEL" else style.print(&buf, "{d} CHANNELS", .{n}));
    if (n == 0) return;
    if (n == 1) for ([_][]const u8{ "First on a group or", "the master, it has", "one for each track." }, 0..) |words, i| g.text(.small, x + 24, y + 22 + 14 * @as(i32, @intCast(i)), style.off, words);
    const step = @min(12, @divTrunc(w - 12, n));
    const tall = h - 26;
    for (0..@intCast(n)) |i| {
        const v: f32 = @bitCast(t.tops[i].load(.monotonic));
        // Where its amplifier gives way, it stands at three quarters.
        const part = std.math.clamp(v / 1.4 * 0.75, 0, 1);
        const lit: i32 = @intFromFloat(@sqrt(part) * @as(f32, @floatFromInt(tall)));
        const at = x + 6 + @as(i32, @intCast(i)) * step;
        g.rect(at, y + 20, @max(1, step - 2), tall, style.back);
        g.rect(at, y + 20 + tall - lit, @max(1, step - 2), lit, if (v > 1.4) style.red else if (v > 0.5) style.lanes[1] else style.teal);
    }
}
/// What Glowworm makes of a tone, and how loud the second to the ninth overtone are
/// beside it. Kept until a knob is turned.
var glow: struct { key: u64 = 0, picture: fx.Preamp.Picture = .{} } = .{};
fn harmonics(ui: *Ui, m: *const Module, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    const names = [_][]const u8{ "CIRCUIT", "DRIVE DB", "BIAS", "STAGES", "FEEDBACK", "HEAT C" };
    var hash = std.hash.Wyhash.init(1);
    for (names) |n| hash.update(std.mem.asBytes(&setting(m, n)));
    const key = hash.final();
    if (key != glow.key) glow = .{ .key = key, .picture = .of(@intFromFloat(setting(m, "CIRCUIT")), @exp2(setting(m, "DRIVE DB") / 60.206), share(m, "BIAS"), @intFromFloat(setting(m, "STAGES")), share(m, "FEEDBACK"), setting(m, "HEAT C")) };
    const p = &glow.picture;
    const tall = @divTrunc(h - 24, 2);
    const many: usize = @intCast(std.math.clamp(w - 12, 2, p.wave.len));
    var values: [p.wave.len]f32 = undefined;
    for (values[0..many], 0..) |*v, i| v.* = p.wave[i * p.wave.len / many];
    const mid = y + 18 + @divTrunc(tall, 2);
    g.rect(x + 6, mid, @intCast(many), 1, style.back);
    trace(g, values[0..many], x + 6, mid, tall - 2);
    g.text(.small, x + 6, y + 5, style.dim, "WAVE, OVERTONES");
    const base = y + h - 5;
    const step = @divTrunc(w - 12, @as(i32, p.overtones.len));
    for (p.overtones, 0..) |a, i| {
        // From 1 to a thousandth of the tone.
        const up: i32 = @intFromFloat(std.math.clamp(1 + std.math.log10(@max(1e-9, a)) / 3, 0, 1) * @as(f32, @floatFromInt(tall - 4)));
        const left = x + 6 + @as(i32, @intCast(i)) * step;
        g.rect(left, base, step - 3, 1, style.edge);
        // The even ones are what makes it warm.
        g.rect(left, base - up, step - 3, up, if (i % 2 == 0) style.cv else style.teal);
    }
}
/// Decibels from 40 Hz on, against a line in the middle.
fn curveOf(g: anytype, values: []const f32, room: f32, x: i32, y: i32, tall: i32) void {
    var before: ?i32 = null;
    for (values, 0..) |db, i| {
        const at = y + @as(i32, @intFromFloat(std.math.clamp(0.5 - db / (2 * room), 0, 1) * @as(f32, @floatFromInt(tall - 2))));
        const from = before orelse at;
        g.rect(x + @as(i32, @intCast(i)), @min(at, from), 1, @as(i32, @intCast(@abs(at - from))) + 2, style.teal);
        before = at;
    }
}
/// The response of Filter Cube where its point is now, and the point in its cube.
fn cube(ui: *Ui, m: *const Module, s: *const fx.Geode, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    var point: [3]f32 = undefined;
    for (&point, &s.shown) |*p, *v| p.* = std.math.clamp(@as(f32, @bitCast(v.load(.monotonic))), 0, 1);
    const wide = w - 62;
    var values: [160]f32 = undefined;
    const many: usize = @intCast(std.math.clamp(wide, 2, values.len));
    fx.Geode.picture(choice(fx.Geode.Cube, m, "CUBE"), point, setting(m, "FREQ"), share(m, "RESO"), values[0..many]);
    const tall = h - 24;
    g.rect(x + 6, y + 18 + @divTrunc(tall, 2), wide, 1, style.back);
    curveOf(g, values[0..many], 36, x + 6, y + 18, tall);
    g.text(.small, x + 6, y + 5, style.dim, "+36 TO -36 dB");
    // The cube from the front and a little from above.
    const size: f32 = 56;
    const left: f32 = @floatFromInt(2 * (x + w - 50));
    const base: f32 = @floatFromInt(2 * (y + 18 + @divTrunc(tall, 2)) + 40);
    const seen = struct {
        fn at(p: [3]f32, l: f32, b: f32, z: f32) [2]f32 {
            return .{ l + p[0] * z + p[2] * z * 0.45, b - p[1] * z - p[2] * z * 0.4 };
        }
    }.at;
    for (0..8) |a| for (0..3) |axis| {
        if (a >> @intCast(axis) & 1 != 0) continue;
        const b = a | @as(usize, 1) << @intCast(axis);
        var ends: [2][2]f32 = undefined;
        for (&ends, [_]usize{ a, b }) |*e, c| e.* = seen(.{ @floatFromInt(c & 1), @floatFromInt(c >> 1 & 1), @floatFromInt(c >> 2) }, left, base, size);
        g.line(ends[0][0], ends[0][1], ends[1][0], ends[1][1], 1, style.edge);
    };
    const dot = seen(point, left, base, size);
    g.rect(@as(i32, @intFromFloat(dot[0] / 2)) - 2, @as(i32, @intFromFloat(dot[1] / 2)) - 2, 5, 5, style.cv);
}
/// What comes out at the first jack of Dragonfly.
fn wings(ui: *Ui, m: *const Module, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    var values: [160]f32 = undefined;
    const many: usize = @intCast(std.math.clamp(w - 12, 2, values.len));
    for (values[0..many], 0..) |*v, i| {
        const hz = 40 * std.math.pow(f32, 300, @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(many - 1)));
        v.* = 20 * std.math.log10(@max(1e-6, Module.Wilds.Wing.response(share(m, "BLEND"), share(m, "RESO"), hz / setting(m, "CUTOFF"))));
    }
    const tall = h - 24;
    decades(g, x + 6, y + 18, w - 12, tall);
    g.rect(x + 6, y + 18 + @divTrunc(tall, 2), w - 12, 1, style.back);
    curveOf(g, values[0..many], 36, x + 6, y + 18, tall);
    g.text(.small, x + 6, y + 5, style.dim, "OUT");
}
/// What comes out at the first jack of Twin Tied Filter, and where its two filters stand.
fn tied(ui: *Ui, m: *const Module, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    const s = Module.Marsh.pairOf(m);
    const apart = @exp2(m.heard(1) / 24);
    const middle = setting(m, "CUTOFF");
    const cutoffs = [2]f32{ middle / apart, middle * apart };
    var values: [160]f32 = undefined;
    const many: usize = @intCast(std.math.clamp(w - 12, 2, values.len));
    for (values[0..many], 0..) |*v, i| {
        const hz = 40 * std.math.pow(f32, 300, @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(many - 1)));
        v.* = 20 * std.math.log10(@max(1e-6, Module.Marsh.Two.response(&s, .{ hz / cutoffs[0], hz / cutoffs[1] }, hz / m.rate)));
    }
    const tall = h - 24;
    decades(g, x + 6, y + 18, w - 12, tall);
    g.rect(x + 6, y + 18 + @divTrunc(tall, 2), w - 12, 1, style.back);
    for (cutoffs) |hz| {
        const at = std.math.log(f32, 300, hz / 40);
        if (at < 0 or at > 1) continue;
        g.rect(x + 6 + @as(i32, @intFromFloat(at * @as(f32, @floatFromInt(many - 1)))), y + 18, 1, tall, style.cv);
    }
    curveOf(g, values[0..many], 36, x + 6, y + 18, tall);
    g.text(.small, x + 6, y + 5, style.dim, "OUT");
}
/// Two rounds of Quad Phase LFO, and what each of its legs does in the meantime.
fn fourLegs(ui: *Ui, m: *const Module, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    const Leg = Module.Marsh.Leg;
    var values: [160]f32 = undefined;
    const many: usize = @intCast(std.math.clamp(w - 12, 2, values.len));
    const each = @divTrunc(h - 22, Module.Marsh.legs);
    for (0..Module.Marsh.legs) |k| {
        for (values[0..many], 0..) |*v, i| {
            const at = 2 * @as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(many)) * Leg.ratio(@intCast(m.nearest(3)), k) + @as(f64, @floatFromInt(k)) * m.heard(4) * 0.01;
            v.* = Leg.at(@intCast(m.nearest(5)), m.heard(6) * 0.01, @min(0.999999, @as(f32, @floatCast(at - @floor(at))))) * share(m, "AMOUNT");
        }
        const mid = y + 18 + @as(i32, @intCast(k)) * each + @divTrunc(each, 2);
        g.rect(x + 6, mid, @intCast(many), 1, style.back);
        trace(g, values[0..many], x + 6, mid, each - 4);
    }
    g.text(.small, x + 6, y + 5, style.dim, "A TO D");
}
/// The hits of Burst Gate, as far apart and as loud as they come. With SCATTER, each
/// row is another one, so this is the row without.
fn hits(ui: *Ui, m: *const Module, now: u32, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    const Burst = Module.Marsh.Burst;
    const plan = Module.Marsh.burstOf(m, 1);
    const tall = h - 26;
    const base = y + h - 5;
    g.rect(x + 6, base, w - 12, 1, style.edge);
    var sum: f32 = 0;
    for (0..plan.hits) |k| sum += Burst.pace(&plan, @intCast(k));
    var at: f32 = 0;
    for (0..plan.hits) |k| {
        const loud = std.math.clamp(Burst.loud(&plan, @intCast(k)), 0, 1);
        const up: i32 = @intFromFloat(@max(1, loud * @as(f32, @floatFromInt(tall))));
        g.rect(x + 6 + @as(i32, @intFromFloat(at / sum * @as(f32, @floatFromInt(w - 14)))), base - up, 2, up, if (now == k) style.bright else style.teal);
        at += Burst.pace(&plan, @intCast(k));
    }
    g.text(.small, x + 6, y + 5, style.dim, "ONE BURST");
}
/// The way of Switchback. Long stretches are drawn shorter than they are, so that
/// the quick ones can be seen.
fn stretches(ui: *Ui, m: *const Module, now: u32, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    const plan = Module.Wilds.planOf(m);
    const tall = h - 24;
    const top = y + 18;
    var sum: f32 = 0;
    for (plan.times[0..plan.many]) |t| sum += std.math.pow(f32, t, 0.35);
    const row = struct {
        fn f(v: f32, a: i32, b: i32) i32 {
            return a + @as(i32, @intFromFloat((1 - std.math.clamp(v, -1, 1)) / 2 * @as(f32, @floatFromInt(b - 2))));
        }
    }.f;
    g.rect(x + 6, row(0, top, tall), w - 12, 1, style.back);
    var left: f32 = @floatFromInt(x + 6);
    var level: f32 = 0;
    var before = row(0, top, tall);
    for (0..plan.many) |k| {
        const wide = std.math.pow(f32, plan.times[k], 0.35) / sum * @as(f32, @floatFromInt(w - 12));
        const many: usize = @intFromFloat(@max(1, @round(left + wide) - @round(left)));
        const start: i32 = @intFromFloat(@round(left));
        for (0..many) |i| {
            const t = @as(f32, @floatFromInt(i + 1)) / @as(f32, @floatFromInt(many));
            const at = row(level + (plan.levels[k] - level) * Module.Wilds.bend(plan.curves[k], t), top, tall);
            g.rect(start + @as(i32, @intCast(i)), @min(at, before), 1, @as(i32, @intCast(@abs(at - before))) + 2, if (now == k) style.bright else style.teal);
            before = at;
        }
        level = plan.levels[k];
        left += wide;
        // Here it waits for the key.
        if (k + 1 == plan.hold and plan.loop != .always) g.rect(@as(i32, @intFromFloat(@round(left))) - 1, top, 1, tall, style.cv);
    }
    g.text(.small, x + 6, y + 5, style.dim, if (plan.loop == .off) "ITS WAY" else "ROUND AND ROUND");
}

fn tuner(ui: *Ui, m: *const Module, r: Module.Tuner.Reading, x: i32, y: i32, w: i32, h: i32) void {
    const T = Module.Tuner;
    const g = &ui.screen;
    const set = T.Settings.of(m);
    const keys = T.presets[set.tuning].keys;
    const off = m.off.load(.monotonic);
    const heard = !off and r.hz > 0;
    const err = set.cents(r.hz);
    const near = @abs(err) <= 2;
    const ink: u32 = if (!heard) style.dim else if (near) style.teal else style.cv;
    const key = set.note(if (heard) r.hz else 0);
    const tall = h > 120;
    const mid = x + @divTrunc(w, 2);
    const top = y + @as(i32, if (tall) 29 else 20);
    var buf: [48]u8 = undefined;
    const label = if (key) |k| T.targets[k - T.offset] else "--";
    g.center(.stage, x + 43, top, if (heard) style.bright else style.dim, label, 0);
    if (tall) g.center(.small, x + 43, top + 22, style.dim, if (set.lock != 0) "LOCKED" else if (keys.len == 0) "NOTE" else "TARGET", 0);
    const status = if (off) "BYPASS" else if (!heard) if (r.level <= 0.00001) "LISTENING" else "NO LOCK" else if (near) "IN TUNE" else if (err < 0) "FLAT  →  UP" else "SHARP  →  DOWN";
    g.center(.body, mid, top - 8, ink, status, 0);
    const cents = @round(err * 10) / 10;
    g.center(.value, mid, top + 9, ink, if (!heard) "-- ct" else style.print(&buf, "{s}{d:.1} ct", .{ if (cents > 0) "+" else "", if (cents == 0) 0 else cents }), 0);
    const actual = (T.Settings{ .a4 = set.a4 }).note(r.hz);
    const measured = if (!heard) "-- Hz" else if (actual != key) style.print(&buf, "{s} {d:.2} Hz", .{ T.targets[actual.? - T.offset], r.hz }) else style.print(&buf, "{d:.2} Hz", .{r.hz});
    g.center(.value, x + w - 58, top - 8, style.bright, measured, 0);
    g.center(.small, x + w - 58, top + 9, style.dim, if (key) |k| style.print(&buf, "REF {d:.2}", .{set.frequency(k)}) else style.print(&buf, "A4 {d:.1}", .{set.a4}), 0);

    const axis = top + @as(i32, if (tall) 43 else 36);
    const half = 140;
    g.rect(mid - half, axis, half * 2 + 1, 1, style.edge);
    g.tint(mid - 6, axis - 10, 13, 21, style.teal, 44);
    for (0..21) |i| {
        const k = @as(i32, @intCast(i)) - 10;
        const tick: i32 = if (k == 0) 10 else if (@mod(k, 5) == 0) 7 else if (@mod(k, 2) == 0) 5 else 3;
        const at = mid + k * 14;
        g.rect(at, axis - tick, 1, 2 * tick + 1, if (k == 0) style.teal else style.dim);
        if (tall and @mod(k, 5) == 0) g.center(.small, at, axis + 18, style.dim, style.print(&buf, "{s}{d}", .{ if (k > 0) "+" else "", k * 5 }), 0);
    }
    if (heard) {
        const needle = mid + @as(i32, @intFromFloat(@round(std.math.clamp(err / 50, -1, 1) * half)));
        g.rect(needle - 1, axis - 11, 3, 23, ink);
        g.rect(needle - 3, axis - 12, 7, 4, ink);
    }
    if (tall) {
        const db = fx.dsp.decibels(r.level);
        const at = y + h - 46;
        g.text(.small, x + 9, at, style.dim, style.print(&buf, "A4 {d:.1} Hz", .{set.a4}));
        g.center(.small, mid, at + 6, style.dim, if (db < -90) "INPUT -- dB" else style.print(&buf, "INPUT {d:.0} dB", .{db}), 0);
        const muted = !off and m.nearest(5) == 1;
        g.center(.small, x + w - 41, at + 6, if (muted) style.red else style.dim, if (muted) "MUTED" else "THROUGH", 0);
    }
    // Buttons use the same discrete choice as TARGET, including undo,
    // MIDI mapping and automation. Auto releases any fixed target.
    const at = y + h - 27;
    const which = Ui.Setting{ .id = m.id, .index = T.target };
    ui.small(x + 8, at, 48, 21, "AUTO", style.audio, set.lock == 0, .{ .choice = .{ .setting = which, .by = -@as(i32, set.lock) } });
    if (keys.len == 0) {
        if (key) |k| {
            const goal = k - T.offset;
            ui.small(x + 61, at, w - 69, 21, style.print(&buf, "{s} {s}", .{ if (set.lock == 0) "LOCK TO" else "LOCKED TO", label }), style.audio, set.lock != 0, .{ .choice = .{ .setting = which, .by = @as(i32, goal) - set.lock } });
        } else g.center(.small, mid + 24, at + 10, style.dim, "PLAY A SINGLE NOTE", 0);
    } else {
        const stride = @divTrunc(w - 65, @as(i32, @intCast(keys.len)));
        for (keys, 0..) |k, i| {
            const goal = k - T.offset;
            ui.small(x + 61 + stride * @as(i32, @intCast(i)), at, stride - 3, 21, T.targets[goal], if (set.lock == goal) style.audio else if (key == k) ink else style.dim, key == k, .{ .choice = .{ .setting = which, .by = @as(i32, goal) - set.lock } });
        }
    }
}

fn routing(ui: *Ui, m: *const Module, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    const lag = m.kind == .twin_lag;
    const a = m.nearest(0);
    const b = m.nearest(1) + if (lag and m.nearest(2) == 1) a else 0;
    g.text(.small, x + 6, y + 5, style.dim, if (lag) "GATE ONSETS / MS" else "CV DEPTH / %");
    const n: usize = if (lag) 2 else 5;
    const row = @divTrunc(h - 20, @as(i32, @intCast(n)));
    for (0..n) |i| {
        const v = if (lag and i == 1) b else m.nearest(i);
        const top = y + 19 + @as(i32, @intCast(i)) * row;
        const left = x + 22;
        const span_px = w - 70;
        const zero = if (lag) left else left + @divTrunc(span_px, 2);
        const end = zero + @divTrunc(span_px * v, if (lag) @max(100, a, b) else @as(i32, 200));
        const ink: u32 = if (v < 0 or (lag and i == 1)) style.cv else style.teal;
        var buf: [16]u8 = undefined;
        g.text(.small, x + 6, top, ink, if (i == 4) "DC" else "ABCD"[i..][0..1]);
        g.text(.small, x + w - 41, top, ink, style.print(&buf, "{d}", .{v}));
        g.rect(left, top + 5, span_px, 1, style.edge);
        g.rect(@min(zero, end), top + 4, @intCast(@abs(end - zero)), 3, ink);
        g.rect(end, top + 2, 1, 7, style.bright);
    }
}

fn stages(ui: *Ui, m: *const Module, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    const stride = @divTrunc(w - 18, 8);
    const row_h = @divTrunc(h - 16, 3);
    for (0..3) |r| {
        const mid = y + 16 + row_h * @as(i32, @intCast(r)) + @divTrunc(row_h, 2);
        g.text(.small, x + 3, mid - 5, style.dim, "ABC"[r..][0..1]);
        g.rect(x + 14, mid, w - 18, 1, style.edge);
        for (0..8) |j| {
            const at = x + 15 + stride * @as(i32, @intCast(j));
            const mode = m.nearest(27 + j);
            const enabled = j < @as(usize, @intCast(m.nearest(1))) and mode != 1;
            const ink: u32 = if (!enabled) style.dim else if (r == 1) style.cv else style.teal;
            if (r == 0) g.text(.small, at, y + 2, ink, if (mode == 1) "-" else if (mode == 2) "S" else "12345678"[j..][0..1]);
            const dy = @divTrunc(m.nearest(3 + r * 8 + j) * (row_h - 4), 200);
            g.rect(at, @min(mid, mid - dy), stride - 4, @max(1, @as(i32, @intCast(@abs(dy)))), ink);
        }
    }
}
