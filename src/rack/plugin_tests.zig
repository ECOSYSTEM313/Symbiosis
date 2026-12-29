//! Tests with the units that come with every Mac.
const std = @import("std");
const sig = @import("signal.zig");
const Module = @import("module.zig");
const Plugin = @import("plugin.zig");
const Patch = @import("patch.zig");
const Engine = @import("engine.zig");
const Track = @import("track.zig");
const Session = @import("../app/session.zig");
const Project = @import("../app/project.zig");
const Pair = sig.Pair;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const near = std.testing.expectApproxEqAbs;
const code = Plugin.Unit.code;
fn unit(comptime kind: *const [4]u8, comptime name: *const [4]u8, comptime maker: *const [4]u8) Plugin.Entry {
    return .{ .id = .{ .unit = .{ .type = code(kind), .subtype = code(name), .maker = code(maker) } }, .sort = if (std.mem.eql(u8, kind, "aumu")) .instrument else .effect };
}
const lowpass = unit("aufx", "lpas", "appl");
const echo = unit("aufx", "dely", "appl");
const piano = unit("aumu", "dls ", "appl");
const nobody = unit("aufx", "none", "none");
const knob = Plugin.first_knob;

fn energy(buf: []const Pair) f32 {
    var sum: f32 = 0;
    for (buf) |x| sum += @reduce(.Add, x * x);
    return sum;
}
fn value(m: *const Module, k: usize) f32 {
    return m.state.plugin.shown(k, m.get(knob + k)).?;
}
/// Noise into a unit, and what comes out.
const Rig = struct {
    engine: Engine,
    patch: Patch,
    source: *Module = undefined,
    unit: *Module = undefined,
    out: *Module = undefined,
    fn init(r: *Rig, e: *const Plugin.Entry) !void {
        r.* = .{ .engine = .{ .alloc = alloc, .rate = 48000 }, .patch = .{ .alloc = alloc, .rate = 48000 } };
        errdefer r.deinit();
        r.source = try r.patch.add(.delay);
        r.unit = try r.patch.add(.plugin);
        r.out = try r.patch.add(.out);
        r.source.set(0, 1000);
        r.out.set(0, 100);
        try r.unit.state.plugin.load(r.unit, e);
        try r.patch.connect(r.source, 0, r.unit, 0);
        try r.patch.connect(r.unit, 0, r.out, 0);
        try r.engine.publish(&r.patch);
    }
    fn deinit(r: *Rig) void {
        r.engine.deinit();
        r.patch.deinit();
    }
    /// The delay module's line is a second of input.
    fn noise(r: *Rig) void {
        var random = std.Random.DefaultPrng.init(3);
        for (r.source.state.delay.line) |*x| x.* = sig.both(random.random().float(f32) * 0.5 - 0.25);
    }
};

test "the installed plugins are listed with maker and name, and can be searched" {
    var all: std.ArrayList(Plugin.Entry) = .empty;
    defer all.deinit(alloc);
    try Plugin.Unit.list(alloc, &all);
    var found: usize = 0;
    for (all.items) |*e| {
        try expect(e.name.len > 0);
        try expect(e.matches(""));
        if (!e.id.same(&lowpass.id)) continue;
        found += 1;
        try std.testing.expectEqualStrings("Apple", e.maker.text());
        try expect(e.matches("lowpass"));
        try expect(e.matches("APPLE low"));
        try expect(!e.matches("lowpass waves"));
    }
    try equal(1, found);
}
test "a plugin filters what runs through it, and its knob turns the filter" {
    var r: Rig = undefined;
    try r.init(&lowpass);
    defer r.deinit();
    const m = r.unit;
    try std.testing.expectEqualStrings("AULowpass", m.title());
    var buf: [4800]Pair = undefined;
    var loud: [2]f32 = undefined;
    for (&loud, [_]i32{ 1000, 300 }) |*l, position| {
        m.set(knob, position);
        r.noise();
        r.engine.render(&buf);
        r.engine.render(&buf);
        l.* = energy(&buf);
    }
    try expect(loud[0] > 100);
    try expect(loud[1] < loud[0] * 0.3);
    // Without any of the effect, the input comes out as it was.
    m.set(0, 0);
    for (0..10) |_| r.engine.render(&buf);
    r.noise();
    const head = r.source.state.delay.head;
    // Playback writes over the line behind itself.
    const line = try alloc.dupe(Pair, r.source.state.delay.line);
    defer alloc.free(line);
    r.engine.render(&buf);
    for (buf, 0..) |x, i| try near(line[(head + line.len - 48000 + i) % line.len][0], x[0], 0.0001);
}
test "a plugin in a loop adds one block, at any buffer size" {
    for ([_]usize{ 1, 7, 64, 100, 512 }) |size| {
        var r = Rig{ .engine = .{ .alloc = alloc, .rate = 48000 }, .patch = .{ .alloc = alloc, .rate = 48000 } };
        defer r.deinit();
        const source = try r.patch.add(.delay);
        const mix = try r.patch.add(.mix);
        const filter = try r.patch.add(.plugin);
        const out = try r.patch.add(.out);
        try filter.state.plugin.load(filter, &lowpass);
        filter.set(0, 0);
        source.set(0, 1);
        mix.set(3, 50);
        out.set(0, 100);
        try r.patch.connect(source, 0, mix, 0);
        try r.patch.connect(mix, 0, filter, 0);
        try r.patch.connect(filter, 0, mix, 3);
        try r.patch.connect(mix, 0, out, 0);
        try r.engine.publish(&r.patch);
        // It leaves the line with the first frame.
        const d = &source.state.delay;
        d.line[d.line.len - 48] = sig.both(1);
        var buf: [600]Pair = undefined;
        var i: usize = 0;
        while (i < buf.len) : (i += size) r.engine.render(buf[i..@min(buf.len, i + size)]);
        for (buf, 0..) |x, k| {
            const want: f32 = if (k % 65 == 0) std.math.pow(f32, 0.5, @floatFromInt(k / 65)) else 0;
            try near(want, x[0], 0.00001);
        }
    }
}
test "a cable moves a parameter, and pulling it out puts the parameter back" {
    var r: Rig = undefined;
    try r.init(&lowpass);
    defer r.deinit();
    const m = r.unit;
    const p = m.state.plugin;
    m.set(knob, 500);
    var buf: [512]Pair = undefined;
    r.engine.render(&buf);
    try equal(500, p.parameters[0].knob(try current(p, 0)));
    // The delay sends a steady one.
    for (r.source.state.delay.line) |*x| x.* = sig.both(1);
    m.set(2, 40);
    try r.patch.connect(r.source, 0, m, 2);
    try r.engine.publish(&r.patch);
    r.engine.render(&buf);
    try equal(900, p.parameters[0].knob(try current(p, 0)));
    // The knob stays where the player left it.
    _ = p.watch(m);
    try equal(500, m.get(knob));
    // Muting restores the base like an unplug, but keeps the same jack,
    // mapping and cable so the effect can be brought back during playback.
    const cv = &r.patch.cables.items[r.patch.cables.items.len - 1];
    cv.muted = true;
    try r.engine.publish(&r.patch);
    r.engine.render(&buf);
    try equal(500, p.parameters[0].knob(try current(p, 0)));
    try expect(p.shown_jacks.in.isSet(2));
    cv.muted = false;
    try r.engine.publish(&r.patch);
    r.engine.render(&buf);
    try equal(900, p.parameters[0].knob(try current(p, 0)));
    try equal(500, m.get(knob));
    r.patch.disconnect(r.patch.cables.items[r.patch.cables.items.len - 1]);
    try r.engine.publish(&r.patch);
    r.engine.render(&buf);
    try equal(500, p.parameters[0].knob(try current(p, 0)));
    try expect(!p.watch(m));
}
test "a clip moves a parameter, more finely than a knob, and its end puts the parameter back" {
    var r: Rig = undefined;
    try r.init(&lowpass);
    defer r.deinit();
    const m = r.unit;
    const p = m.state.plugin;
    const t = (try r.patch.add(.track)).state.track;
    try r.engine.publish(&r.patch);
    m.set(knob, 500);
    var buf: [1024]Pair = undefined;
    r.engine.render(&buf);
    const c = try alloc.create(Track.Clip);
    defer alloc.destroy(c);
    c.* = .{ .id = 1, .sequencer = false };
    const w = c.curves.place(.{ .id = m.id, .index = knob }, false).?;
    try expect(c.curves.draw(w, 0, c.length(), 0, 0, 3839, Track.Curves.full));
    t.queued.store(1, .release);
    t.exchange.publish(c);
    r.engine.playing.store(true, .release);
    // Somebody waits for a knob of the window. This is none.
    p.learn(5);
    var last: f32 = 0;
    for (0..20) |_| {
        r.engine.render(&buf);
        const there = try current(p, 0);
        try expect(there > last);
        try near(p.parameters[0].at(m.heard(knob) / Plugin.full), there, 0.001 * there);
        last = there;
        try expect(!p.watch(m) and m.get(knob) == 500 and p.learning != null);
    }
    p.learn(5);
    // The hand takes it, and lets go again.
    m.rides[knob].hand.store(.holds, .monotonic);
    r.engine.render(&buf);
    try equal(500, p.parameters[0].knob(try current(p, 0)));
    try expect(!p.watch(m));
    m.rides[knob].hand.store(.away, .monotonic);
    r.engine.render(&buf);
    try near(p.parameters[0].at(m.heard(knob) / Plugin.full), try current(p, 0), 1);
    r.engine.playing.store(false, .release);
    t.queued.store(0, .release);
    t.exchange.publish(&Track.nothing);
    r.engine.render(&buf);
    try equal(500, p.parameters[0].knob(try current(p, 0)));
    try expect(!p.watch(m) and m.get(knob) == 500);
}
extern fn AudioUnitGetParameter(u: Plugin.Unit.Handle, id: u32, scope: u32, element: u32, value: *f32) i32;
extern fn AudioUnitSetParameter(u: Plugin.Unit.Handle, id: u32, scope: u32, element: u32, value: f32, offset: u32) i32;
fn current(p: *const Plugin, i: usize) !f32 {
    var v: f32 = undefined;
    try equal(0, AudioUnitGetParameter(p.core.?.unit.handle, p.parameters[i].id, 0, 0, &v));
    return v;
}
/// As a mouse does in the unit's own window.
fn drag(p: *const Plugin, i: usize, v: f32) !void {
    try equal(0, AudioUnitSetParameter(p.core.?.unit.handle, p.parameters[i].id, 0, 0, v, 0));
}
test "knobs follow the plugin's window, and learn another parameter from it" {
    var r: Rig = undefined;
    try r.init(&echo);
    defer r.deinit();
    const m = r.unit;
    const p = m.state.plugin;
    try expect(p.parameters.len >= 3);
    var buf: [256]Pair = undefined;
    r.engine.render(&buf);
    const x = &p.parameters[1];
    const target = x.min + (x.max - x.min) * 0.12345;
    try drag(p, 1, target);
    try expect(p.watch(m));
    try equal(x.knob(target), m.get(knob + 1));
    // Hearing it back must not round what the window set.
    r.engine.render(&buf);
    try equal(target, try current(p, 1));
    try expect(!p.watch(m));
    p.learn(5);
    try expect(!p.watch(m));
    // A knob of the panel is not what it waits for.
    m.set(knob, 10);
    try expect(!p.watch(m));
    r.engine.render(&buf);
    p.learn(5);
    p.learn(5);
    try drag(p, 1, x.min);
    try expect(p.watch(m));
    try expect(p.learning == null);
    try equal(1, p.aims[5].load(.monotonic));
    try equal(0, m.get(knob + 5));
    r.engine.render(&buf);
    try equal(x.min, try current(p, 1));
}
test "an instrument plays the track, and a pulled cable ends its notes" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const m = try s.addPlugin(&piano, 2);
    while (true) {
        for (s.patch.cables.items) |c| {
            if (c.to != s.out.id) continue;
            try s.disconnect(c);
            break;
        } else break;
    }
    try s.connect(.{ .from = m.id, .output = 0, .to = s.out.id, .input = 0 });
    const notes = Patch.Cable{ .from = s.strip().module.id, .output = 0, .to = m.id, .input = 1 };
    try s.connect(notes);
    var buf: [512]Pair = undefined;
    s.engine.render(&buf);
    try equal(0, energy(&buf));
    s.toggle();
    var heard: f32 = 0;
    for (0..200) |_| {
        s.engine.render(&buf);
        heard += energy(&buf);
    }
    try expect(heard > 1);
    // Pull it out while something is held.
    var tries: usize = 0;
    while (std.mem.allEqual(u8, &m.state.plugin.held, 0)) : (tries += 1) {
        try expect(tries < 2000);
        s.engine.render(&buf);
    }
    try s.disconnect(notes);
    s.engine.render(&buf);
    try expect(std.mem.allEqual(u8, &m.state.plugin.held, 0));
    for (0..800) |_| s.engine.render(&buf);
    try expect(energy(&buf) < 0.0001);
}
test "a plugin comes back from a file with its state, its knobs and its sound" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const m = try s.addPlugin(&echo, 2);
    const p = m.state.plugin;
    // Something that no knob points at, so only the state knows it.
    p.point(m, 1, null);
    p.point(m, 7, 2);
    const x = &p.parameters[1];
    const target = x.min + (x.max - x.min) * 0.37;
    try drag(p, 1, target);
    m.set(knob, 250);
    m.set(1, 150);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const t = try Project.read(alloc, 48000, text);
    defer t.destroy();
    const n = for (t.patch.modules.items) |y| {
        if (y.kind == .plugin) break y;
    } else unreachable;
    const q = n.state.plugin;
    try equal(p.entry.?.id, q.entry.?.id);
    try near(target, try current(q, 1), 0.001);
    try equal(p.face(), q.face());
    for (0..n.params.len) |i| if (i != knob + 1) try equal(m.get(i), n.get(i));
    // The knob was never sent before the file was written, but is now.
    var buf: [256]Pair = undefined;
    t.toggle();
    t.engine.render(&buf);
    try equal(250, q.parameters[0].knob(try current(q, 0)));
}
test "a plugin that is missing keeps its place, its cables and its state" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    var full: [400]u8 = undefined;
    try expect(try @import("../app/collect.zig").absent(alloc, s, &full) == null);
    const before = s.patch.modules.items.len;
    try std.testing.expectError(error.PluginMissing, s.addPlugin(&nobody, 2));
    try equal(before, s.patch.modules.items.len);
    const m = try s.addModule(.plugin, 2);
    var face = Plugin.Face{};
    face.knobs[3] = 77;
    face.knobs[20] = 78;
    face.taps[1] = 79;
    face.jacks.in.set(Plugin.cvJack(20));
    face.jacks.out.set(Plugin.first_out + 4);
    face.jacks.out.set(Plugin.first_tap + 1);
    var gone = nobody;
    gone.name = .from("Gone \"Reverb\"");
    try m.state.plugin.restore(m, &gone, &face, "\x00\xffanything");
    m.set(knob + 3, 640);
    var says: [400]u8 = undefined;
    try std.testing.expectEqualStrings("Missing here: the plug-in Gone \"Reverb\". Its place stays in the song, and nothing is lost.", (try @import("../app/collect.zig").absent(alloc, s, &says)).?);
    const source = for (s.patch.modules.items) |x| {
        if (x.kind == .grain) break x;
    } else unreachable;
    try s.connect(.{ .from = source.id, .output = 0, .to = m.id, .input = 0 });
    // A clip moves one of its knobs.
    const c = s.at(s.open).?.curves();
    try expect(c.set(c.place(.{ .id = m.id, .index = knob + 3 }, false).?, 0, 480, 4000) != null);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const t = try Project.read(alloc, 48000, text);
    defer t.destroy();
    const again = try Project.write(alloc, t);
    defer alloc.free(again);
    const n = for (t.patch.modules.items) |x| {
        if (x.kind == .plugin) break x;
    } else unreachable;
    const q = n.state.plugin;
    try std.testing.expectEqualStrings("Gone \"Reverb\"", n.title());
    try std.testing.expectEqualStrings("\x00\xffanything", q.kept);
    try equal(face, q.face());
    // Its panel is still as it was.
    try expect(n.shows(false, Plugin.cvJack(20)) and !n.shows(false, Plugin.cvJack(21)) and n.shows(true, Plugin.first_out + 4));
    try expect(!n.hides(knob + 20) and n.hides(knob + 21) and !n.hides(Plugin.amountAt(20)));
    try equal(640, n.get(knob + 3));
    const kept = t.at(t.open).?.curves();
    try equal(4000, kept.of(kept.lookup(.{ .id = n.id, .index = knob + 3 }).?)[0].value);
    try equal(s.patch.cables.items.len, t.patch.cables.items.len);
    // An effect lets the sound through meanwhile.
    var buf: [4096]Pair = undefined;
    t.toggle();
    var loud: f32 = 0;
    for (0..24) |_| {
        t.engine.render(&buf);
        loud += energy(n.out[0].audio.data[0][0..64]);
    }
    try expect(loud > 0);
}
test "a damaged state or a strange file does not stop a plugin" {
    var random = std.Random.DefaultPrng.init(9);
    const r = random.random();
    var rig: Rig = undefined;
    try rig.init(&echo);
    defer rig.deinit();
    const good = try rig.unit.state.plugin.save(alloc);
    defer alloc.free(good);
    try expect(good.len > 50);
    var buf: [256]Pair = undefined;
    for (0..40) |_| {
        const bad = try alloc.dupe(u8, good);
        defer alloc.free(bad);
        for (0..4) |_| bad[r.uintLessThan(usize, bad.len)] = r.int(u8);
        const m = try rig.patch.add(.plugin);
        try m.state.plugin.restore(m, &echo, &.aimed(&.{ 0, null, 999 }), bad);
        try rig.patch.connect(rig.source, 0, m, 0);
        try rig.patch.connect(m, 0, rig.out, 0);
        try rig.engine.publish(&rig.patch);
        rig.engine.render(&buf);
        for (buf) |x| try expect(@reduce(.Max, @abs(x)) <= 1);
        rig.patch.remove(m.id);
    }
}

extern fn getenv(name: [*:0]const u8) ?[*:0]const u8;

// Supply the just-built app executable to test the real child protocol.
test "an isolated export matches local AU processing and detects a dead worker" {
    const exe = std.mem.span(getenv("SYMBIOSIS_TEST_WORKER") orelse return error.SkipZigTest);
    try compareWorker(exe, &lowpass);
}
fn compareWorker(exe: []const u8, entry: *const Plugin.Entry) !void {
    const local = try Module.create(alloc, .plugin, 1, 48000);
    defer local.release();
    local.offline = true;
    const source = local.state.plugin;
    try source.load(local, entry);
    const state = try source.save(alloc);
    defer alloc.free(state);
    const remote = try Module.create(alloc, .plugin, 2, 48000);
    defer remote.release();
    remote.offline = true;
    const p = remote.state.plugin;
    const previous = Plugin.Worker.setup;
    Plugin.Worker.setup = .{ .io = std.testing.io, .exe = exe };
    defer Plugin.Worker.setup = previous;
    try p.restore(remote, entry, &source.face(), state);
    const w = p.worker orelse return error.NoWorker;
    try source.take(local, &source.face(), state);
    for (local.params, 0..) |_, i| remote.set(i, local.get(i));
    try source.snap(0);
    const shot = try source.shotOf(alloc, 0);
    defer alloc.free(shot);
    try p.takeShot(0, shot, source.shot_states[0]);
    const in = try alloc.create(Module.Inputs);
    defer alloc.destroy(in);
    in.* = .{ .values = @splat(@splat(@splat(sig.both(0)))), .count = @splat(0), .voices = 1, .notes = undefined, .note_count = 0, .rewired = false };
    in.count[0] = 1;
    var random = std.Random.DefaultPrng.init(15);
    var ctx = sig.Context{ .rate = 48000, .tempo = 120, .playing = true, .jump = false, .position = 0, .increment = 0.04, .frames = 64 };
    var loud: f32 = 0;
    for (0..64) |k| {
        ctx.frames = 1 + (17 * k) % sig.block;
        for (&in.values[0][0]) |*frame| frame.* = sig.both(random.random().float(f32) / 8);
        for ([_]*Module{ local, remote }) |m| {
            if (k == 8) m.set(knob, 750);
            if (k == 35) m.ride(knob, 0.35, 1, 1);
            m.process(in, &ctx, 0, ctx.frames);
        }
        try expect(!w.failed.load(.acquire));
        try equal(source.behind(), p.behind());
        for (0..ctx.frames) |i| inline for (0..2) |c| {
            try near(local.out[0].audio.data[0][i][c], remote.out[0].audio.data[0][i][c], 0.00001);
        };
        loud += energy(remote.out[0].audio.data[0][0..ctx.frames]);
        ctx.position += @as(f64, @floatFromInt(ctx.frames)) * ctx.increment;
    }
    try expect(loud > 0);
    w.child.kill(w.io);
    remote.process(in, &ctx, 0, ctx.frames);
    try expect(w.failed.load(.acquire));
    try equal(0, energy(remote.out[0].audio.data[0][0..ctx.frames]));
}

test "isolated live audio is time aligned and restores the AU after a crash" {
    const exe = std.mem.span(getenv("SYMBIOSIS_TEST_WORKER") orelse return error.SkipZigTest);
    try compareLive(exe, &lowpass);
}
extern "c" fn usleep(u32) c_int;
fn drainLive(x: *Plugin.Live) !void {
    // Only the test waits. It drives the graph much faster than a device.
    for (0..5000) |_| {
        if (x.shared.done.load(.acquire) == x.shared.sent.load(.acquire)) return;
        _ = usleep(200);
    }
    return error.WorkerStalled;
}
fn compareLive(exe: []const u8, entry: *const Plugin.Entry) !void {
    const local = try Module.create(alloc, .plugin, 1, 48000);
    defer local.release();
    const source = local.state.plugin;
    try source.load(local, entry);
    const state = try source.save(alloc);
    defer alloc.free(state);
    const remote = try Module.create(alloc, .plugin, 2, 48000);
    defer remote.release();
    const p = remote.state.plugin;
    const previous = Plugin.Live.setup;
    Plugin.Live.setup = .{ .io = std.testing.io, .exe = exe };
    defer Plugin.Live.setup = previous;
    try p.load(remote, entry);
    try p.take(remote, &source.face(), state);
    try source.take(local, &source.face(), state);
    const x = p.core.?.live;
    const latency = Plugin.Live.delay;
    try equal(source.behind() + latency, p.behind());
    const in = try alloc.create(Module.Inputs);
    defer alloc.destroy(in);
    in.* = .{ .values = @splat(@splat(@splat(sig.both(0)))), .count = @splat(0), .voices = 1, .notes = undefined, .note_count = 0, .rewired = false };
    in.count[0] = 1;
    var random = std.Random.DefaultPrng.init(15);
    var ctx = sig.Context{ .rate = 48000, .tempo = 120, .playing = true, .jump = false, .position = 0, .increment = 0.04, .frames = 64 };
    var reference: [latency]Pair = @splat(sig.both(0));
    var cursor: usize = 0;
    var loud: f32 = 0;
    for (0..190) |k| {
        ctx.frames = if (k >= 50 and k < 130) 1 else 1 + (17 * k) % sig.block;
        for (&in.values[0][0]) |*frame| frame.* = sig.both(random.random().float(f32) / 8);
        for ([_]*Module{ local, remote }) |m| {
            if (k == 8) m.set(knob, 750);
            if (k == 35) m.set(knob, 350);
            m.process(in, &ctx, 0, ctx.frames);
        }
        try drainLive(x);
        for (0..ctx.frames) |i| {
            inline for (0..2) |j| try near(reference[cursor][j], remote.out[0].audio.data[0][i][j], 0.00001);
            reference[cursor] = local.out[0].audio.data[0][i];
            cursor = (cursor + 1) % latency;
        }
        loud += energy(remote.out[0].audio.data[0][0..ctx.frames]);
        ctx.position += @as(f64, @floatFromInt(ctx.frames)) * ctx.increment;
    }
    try expect(loud > 0);
    try equal(0, x.missed.load(.acquire));
    const programs = try p.programs(alloc);
    defer alloc.free(programs);
    try p.snap(0);
    remote.set(knob, 650);
    remote.process(in, &ctx, 0, ctx.frames);
    try drainLive(x);
    const position = p.shareOf(p.aim(0).?);
    x.connection.child.kill(std.testing.io);
    _ = p.watch(remote);
    try expect(x.failed.load(.acquire));
    remote.process(in, &ctx, 0, ctx.frames);
    try equal(0, energy(remote.out[0].audio.data[0][0..ctx.frames]));
    _ = p.watch(remote);
    try expect(!x.failed.load(.acquire));
    try equal(1, x.attempts);
    try near(position, p.shareOf(p.aim(0).?), 0.001);
    ctx.frames = sig.block;
    loud = 0;
    for (0..32) |_| {
        remote.process(in, &ctx, 0, ctx.frames);
        try drainLive(x);
        loud += energy(remote.out[0].audio.data[0][0..ctx.frames]);
    }
    try expect(loud > 0);
}

test "isolated live instrument recovers a held key, bounds retries and keeps the last saved state" {
    const exe = std.mem.span(getenv("SYMBIOSIS_TEST_WORKER") orelse return error.SkipZigTest);
    const previous = Plugin.Live.setup;
    Plugin.Live.setup = .{ .io = std.testing.io, .exe = exe };
    defer Plugin.Live.setup = previous;
    const m = try Module.create(alloc, .plugin, 1, 48000);
    defer m.release();
    const p = m.state.plugin;
    try p.load(m, &piano);
    const x = p.core.?.live;
    const saved = try p.save(alloc);
    defer alloc.free(saved);
    try expect(saved.len != 0);
    const in = try alloc.create(Module.Inputs);
    defer alloc.destroy(in);
    in.* = .{ .values = @splat(@splat(@splat(sig.both(0)))), .count = @splat(0), .voices = 1, .notes = undefined, .note_count = 1, .rewired = false };
    var notes = sig.Notes{};
    _ = notes.push(.{ .lane = 0, .pitch = 64, .velocity = 112, .frame = 15, .on = true, .drum = false });
    in.notes[0] = &notes;
    const ctx = sig.Context{ .rate = 48000, .tempo = 120, .playing = true, .jump = false, .position = 0, .increment = 0.04, .frames = sig.block };
    m.process(in, &ctx, 0, ctx.frames);
    try drainLive(x);
    notes.clear();
    // Stop the child without closing its socket. The callback must finish
    // even when the queue fills and playback cannot get a single response.
    try equal(0, std.c.kill(x.connection.child.id.?, .STOP));
    for (0..x.shared.blocks.len + 8) |_| m.process(in, &ctx, 0, ctx.frames);
    try expect(x.failed.load(.acquire));
    try equal(0, energy(m.out[0].audio.data[0][0..ctx.frames]));
    for (0..2) |step| {
        _ = p.watch(m);
        m.process(in, &ctx, 0, ctx.frames);
        _ = p.watch(m);
        try expect(!x.failed.load(.acquire));
        try equal(step + 1, x.attempts);
        var loud: f32 = 0;
        for (0..45) |_| {
            m.process(in, &ctx, 0, ctx.frames);
            try drainLive(x);
            loud += energy(m.out[0].audio.data[0][0..ctx.frames]);
        }
        try expect(loud > 0);
        x.connection.child.kill(std.testing.io);
    }
    _ = p.watch(m);
    m.process(in, &ctx, 0, ctx.frames);
    _ = p.watch(m);
    try expect(x.failed.load(.acquire));
    try equal(2, x.attempts);
    const fallback = try p.save(alloc);
    defer alloc.free(fallback);
    try std.testing.expectEqualSlices(u8, saved, fallback);
}

test "isolated live latency follows the hardware buffer at a render boundary" {
    const exe = std.mem.span(getenv("SYMBIOSIS_TEST_WORKER") orelse return error.SkipZigTest);
    const prev = Plugin.Live.setup;
    Plugin.Live.setup = .{ .io = std.testing.io, .exe = exe };
    defer Plugin.Live.setup = prev;
    Plugin.Live.buffer(128);
    defer Plugin.Live.buffer(0);
    const m = try Module.create(alloc, .plugin, 1, 48000);
    defer m.release();
    const p = m.state.plugin;
    try p.load(m, &lowpass);
    const intrinsic = p.behind() - 256;
    try equal(256, p.core.?.live.lookahead);
    Plugin.Live.buffer(512);
    _ = p.watch(m);
    try equal(intrinsic + 256, p.behind());
    try expect(p.leave());
    _ = p.watch(m);
    try equal(intrinsic + 1024, p.behind());
    Plugin.Live.buffer(64);
    _ = p.watch(m);
    try expect(p.leave());
    _ = p.watch(m);
    try equal(intrinsic + 256, p.behind());
}

test "isolated live audio outlasts a short stall and does not start the plug-in again" {
    const exe = std.mem.span(getenv("SYMBIOSIS_TEST_WORKER") orelse return error.SkipZigTest);
    const previous = Plugin.Live.setup;
    Plugin.Live.setup = .{ .io = std.testing.io, .exe = exe };
    defer Plugin.Live.setup = previous;
    const m = try Module.create(alloc, .plugin, 1, 48000);
    defer m.release();
    const p = m.state.plugin;
    try p.load(m, &piano);
    const x = p.core.?.live;
    const in = try alloc.create(Module.Inputs);
    defer alloc.destroy(in);
    in.* = .{ .values = @splat(@splat(@splat(sig.both(0)))), .count = @splat(0), .voices = 1, .notes = undefined, .note_count = 1, .rewired = false };
    var notes = sig.Notes{};
    _ = notes.push(.{ .lane = 0, .pitch = 64, .velocity = 112, .frame = 0, .on = true, .drum = false });
    in.notes[0] = &notes;
    const ctx = sig.Context{ .rate = 48000, .tempo = 120, .playing = true, .jump = false, .position = 0, .increment = 0.04, .frames = sig.block };
    m.process(in, &ctx, 0, ctx.frames);
    try drainLive(x);
    notes.clear();
    // A quarter of a second, as when it reads a sample from the disk.
    try equal(0, std.c.kill(x.connection.child.id.?, .STOP));
    for (0..190) |_| m.process(in, &ctx, 0, ctx.frames);
    try equal(0, std.c.kill(x.connection.child.id.?, .CONT));
    try drainLive(x);
    _ = p.watch(m);
    try expect(!x.failed.load(.acquire));
    try expect(x.missed.load(.acquire) > 0);
    try equal(0, x.attempts);
    // The note that is held sounds again, in its old place in time.
    var loud: f32 = 0;
    for (0..45) |_| {
        m.process(in, &ctx, 0, ctx.frames);
        try drainLive(x);
        loud += energy(m.out[0].audio.data[0][0..ctx.frames]);
    }
    try expect(loud > 0);
}
