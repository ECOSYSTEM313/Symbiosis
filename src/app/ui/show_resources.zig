//! Playback resources in the open song. Main thread only. The report borrows
//! names from the session and never opens a file or calls into a plug-in.
const std = @import("std");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const Tape = Module.Tape;

pub const Report = struct {
    /// Unavailable deck sources and takes, once per clip or timeline block.
    sounds: usize = 0,
    first_sound: []const u8 = "",
    /// Displayed track numbers. Zero means the master or no problem.
    sound_track: usize = 0,
    plugin_track: usize = 0,
    /// Enabled instances, including any that are unavailable.
    total_plugins: usize = 0,
    isolated: usize = 0,
    bypassed: usize = 0,
    /// Missing or failed instances. Failed workers are included here.
    plugins: usize = 0,
    first_plugin: []const u8 = "",
    workers_failed: usize = 0,
    /// Playing, but the last save had to fall back to an older state.
    state_warnings: usize = 0,
    first_warning: []const u8 = "",

    fn sound(r: *Report, track: usize, source: ?*const Tape.Sound) void {
        const y = source orelse return;
        if (y.frames.len != 0 or y.path.len == 0) return;
        if (r.sounds == 0) {
            r.first_sound = std.fs.path.basename(y.path);
            r.sound_track = track;
        }
        r.sounds += 1;
    }

    fn clip(r: *Report, track: usize, slot: *const Session.Slot, from: i64, long: i64) void {
        if (slot.body != .sound or slot.recording()) return;
        const c = &slot.body.sound;
        const length = c.length();
        if (length <= 0 or long <= 0) return;
        // A trimmed block may cross the loop boundary, even in reverse.
        const start = if (c.loop) @mod(from, length) else from;
        const end = start + long;
        const wrapped = if (c.loop) end - length else 0;
        var used = std.StaticBitSet(Tape.Comp.most).empty;
        for (0..c.sections()) |k| {
            const part = c.section(k);
            const overlap = part.to > start and part.from < end;
            if (!overlap and part.from >= wrapped) continue;
            const take = c.comp.parts[part.part].take;
            if (take >= c.comp.count or used.isSet(take)) continue;
            used.set(take);
            const t = &c.comp.takes[take];
            if (!t.muted) r.sound(track, t.sound);
        }
    }
};

fn pluginName(m: *const Module) []const u8 {
    const title = m.title();
    if (title.len != 0) return title;
    const e = m.state.plugin.entry orelse return "Plug-in";
    return if (e.path.len != 0) std.fs.path.basename(e.path) else std.meta.activeTag(e.id).name();
}

pub fn inspect(s: *const Session) Report {
    var r = Report{};
    var track: usize = 0;
    for (s.strips.items) |*x| {
        if (x.under != 0) continue;
        track += 1;
        if (x.module.state != .tape) continue;
        r.sound(track, x.module.state.tape.sourceOf());
        for (x.clips) |slot| if (slot) |c| r.clip(track, c, 0, c.length());
        for (x.line.items) |*b| r.clip(track, &b.leaf.slot, b.from, b.long);
    }
    for (s.patch.modules.items) |m| {
        if (m.state != .plugin) continue;
        const home = s.homeOf(m);
        if (home) |i| if (s.strips.items[i].under != 0) continue;
        if (m.off.load(.monotonic)) {
            r.bypassed += 1;
            continue;
        }
        r.total_plugins += 1;
        const p = m.state.plugin;
        var failed = false;
        if (p.core) |core| if (core == .live) {
            r.isolated += 1;
            failed = core.live.failed.load(.acquire);
            if (failed) r.workers_failed += 1;
        };
        if (p.core == null or p.rejected or failed) {
            if (r.plugins == 0) {
                r.first_plugin = pluginName(m);
                if (home) |i| r.plugin_track = s.nth(i);
            }
            r.plugins += 1;
        } else if (p.silent) {
            if (r.state_warnings == 0) r.first_warning = pluginName(m);
            r.state_warnings += 1;
        }
    }
    return r;
}

const testing = std.testing;
const alloc = testing.allocator;

test "set list preflight checks the takes actually used, once each, and skips frozen originals" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const i = try s.addTrack(.audio);
    try s.addSound(.{ .strip = i, .scene = 0 }, try .missing(alloc, "/show/Voice.wav"));
    const x = &s.strips.items[i];
    const c = &x.clips[0].?.body.sound;
    c.steps = 8;
    _ = try c.comp.add(.{ .sound = try .missing(alloc, "/show/Outtake.wav") });
    try c.comp.put(240, 480, Tape.Comp.silence);
    const r = inspect(s);
    try testing.expectEqual(1, r.sounds);
    try testing.expectEqual(i + 1, r.sound_track);
    try testing.expectEqualStrings("Voice.wav", r.first_sound);
    c.comp.takes[0].muted = true;
    try testing.expectEqual(0, inspect(s).sounds);
    try c.comp.put(240, 480, 1);
    try testing.expectEqualStrings("Outtake.wav", inspect(s).first_sound);
    x.under = s.strips.items[0].module.id;
    try testing.expectEqual(0, inspect(s).sounds);
}

test "set list preflight respects trimmed, reversed and looping timeline takes" {
    const Timeline = @import("../timeline.zig");
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const i = try s.addTrack(.audio);
    const slot = try s.wrap(try .missing(alloc, "/show/Solo.wav"));
    defer s.discard(slot);
    const c = &slot.body.sound;
    c.steps = 8;
    c.loop = true;
    c.reverse = true;
    const half = @divExact(c.length(), 2);
    try c.comp.put(0, @intCast(half), Tape.Comp.silence);
    _ = try Timeline.add(s, i, 0, slot, half);
    const b = &s.strips.items[i].line.items[0];
    try testing.expectEqual(1, inspect(s).sounds);
    b.from = half;
    try testing.expectEqual(0, inspect(s).sounds);
    b.long += 1;
    try testing.expectEqual(1, inspect(s).sounds);
    b.leaf.slot.body.sound.loop = false;
    try testing.expectEqual(0, inspect(s).sounds);
}

test "set list preflight reports an offline DJ deck and leaves playable stems alone" {
    const Pair = @import("../../rack/signal.zig").Pair;
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const i = try s.addTrack(.audio);
    const source = try Tape.Sound.missing(alloc, "/show/Mix.wav");
    defer source.release();
    const frames = try alloc.alloc(Pair, 256);
    @memset(frames, @splat(0));
    const stem = try Tape.Sound.part(alloc, "/show/Bass.wav", 48000, frames, .{ .sound = source, .stream = .bass });
    try s.addSound(.{ .strip = i, .scene = 0 }, stem);
    try testing.expectEqual(0, inspect(s).sounds);
    const t = s.strips.items[i].module.state.tape;
    t.deck_number = 0;
    t.offline = try .missing(alloc, "/show/Encore.wav");
    const r = inspect(s);
    try testing.expectEqual(1, r.sounds);
    try testing.expectEqualStrings("Encore.wav", r.first_sound);
}

test "set list preflight separates intentional bypass, last-save warnings and unavailable plug-ins" {
    const fake = @import("../../rack/plugin/fake.zig");
    try fake.reset();
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const i = try s.addTrack(.audio);
    const owner = s.strips.items[i].module.id;
    for ([_]Module.Plugin.Format{ .unit, .clap, .vst3 }) |format| {
        const m = try s.put(.plugin, 0, owner);
        try m.state.plugin.load(m, &fake.entry(format, .effect));
        m.state.plugin.silent = format == .unit;
        m.off.store(format == .clap, .monotonic);
    }
    const missing = try s.put(.plugin, 0, owner);
    const p = missing.state.plugin;
    p.entry = .{ .id = .{ .clap = .from("org.example.echo") }, .name = .from("Echo") };
    p.rejected = true;
    const r = inspect(s);
    try testing.expectEqual(3, r.total_plugins);
    try testing.expectEqual(1, r.bypassed);
    try testing.expectEqual(1, r.state_warnings);
    try testing.expect(r.first_warning.len > 0);
    try testing.expectEqual(1, r.plugins);
    try testing.expectEqualStrings("Echo", r.first_plugin);
    try testing.expectEqual(i + 1, r.plugin_track);
    p.rejected = false;
    p.entry.?.name = .{};
    try testing.expectEqualStrings("CLAP", inspect(s).first_plugin);
    missing.off.store(true, .monotonic);
    try testing.expectEqual(0, inspect(s).plugins);
    s.strips.items[i].under = s.strips.items[0].module.id;
    try testing.expectEqualDeep(Report{}, inspect(s));
}

test "set list preflight observes the worker failure flag without polling or restarting the worker" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const m = try s.put(.plugin, 0, 0);
    const p = m.state.plugin;
    p.entry = .{ .id = .{ .vst3 = @splat(0) }, .name = .from("Master limiter") };
    // Only the failure flag is valid. There is no process or IPC connection.
    var live: Module.Plugin.Live = undefined;
    live.failed = .init(true);
    p.core = .{ .live = &live };
    defer p.core = null;
    const r = inspect(s);
    try testing.expectEqual(1, r.total_plugins);
    try testing.expectEqual(1, r.isolated);
    try testing.expectEqual(1, r.plugins);
    try testing.expectEqual(1, r.workers_failed);
    try testing.expectEqual(0, r.plugin_track);
    try testing.expectEqualStrings("Master limiter", r.first_plugin);
    try testing.expect(live.failed.load(.acquire));
    live.failed.store(false, .release);
    try testing.expectEqual(0, inspect(s).plugins);
}
