//! What some devices have to show beside their knobs: how loud it is, how far the
//! channels of a console are driven, what a reverb is made of, and what an
//! oscillator plays.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const fx = @import("fx");
const synth = @import("synth");
const style = @import("style.zig");
const panel = @import("panel.zig");
const Loudness = fx.Loudness;

/// How much room it takes in front of the knobs.
pub fn width(kind: Module.Kind) i32 {
    return switch (kind) {
        .loudness => 290,
        .console => 152,
        .great_basin => 190,
        .frozen_lake => 100,
        .fossil, .wavetable, .granular => 178,
        .aspen_grove => 144,
        .katydid => 130,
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
            else => {},
        },
        .wavetable => |b| cycle(ui, m, b.mine.raw, x, y + 2, w, h),
        .granular => |b| taken(ui, m, b.mine.raw, x, y + 2, w, h),
        .aspen_grove => partials(ui, m, x, y + 2, w, h),
        .katydid => chirps(ui, m, x, y + 2, w, h),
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
    const own = setting(m, "SOURCE") == 1;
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
