const std = @import("std");
const Session = @import("session.zig");
const Recorder = @import("recorder.zig");
const Project = @import("project.zig");
const Greeting = @import("greeting.zig");
const Files = @import("sound.zig");
const Module = @import("../rack/module.zig");
const Inlet = @import("../rack/inlet.zig");
const Tape = Module.Tape;
const Sound = Tape.Sound;
const Pair = @import("../rack/signal.zig").Pair;
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;

pub const bar = 96000;
/// Two audio tracks. The first one plays noise, and the second one is to record it.
pub const Rig = struct {
    s: *Session,
    tmp: std.testing.TmpDir,
    folder: []u8,
    noise: []Pair,
    pub const player = 2;
    pub const track = 3;
    pub fn init() !Rig {
        const s = try Greeting.empty(alloc, 48000);
        errdefer s.destroy();
        s.engine.tempo.store(120, .monotonic);
        var tmp = std.testing.tmpDir(.{});
        errdefer tmp.cleanup();
        const folder = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}/New/Recordings", .{tmp.sub_path});
        errdefer alloc.free(folder);
        s.recorder.io = std.testing.io;
        s.recorder.folder = folder;
        const noise = try alloc.alloc(Pair, 8 * bar);
        var random = std.Random.DefaultPrng.init(3);
        for (noise) |*y| y.* = .{ random.random().float(f32) - 0.5, random.random().float(f32) - 0.5 };
        try s.addSound(.{ .strip = player, .scene = 0 }, try .init(alloc, "noise", 48000, noise));
        s.launch(.{ .strip = player, .scene = 0 });
        const c = &s.at(.{ .strip = player, .scene = 0 }).?.body.sound;
        c.warp = .off;
        c.steps = 128;
        s.commit();
        s.engine.playing.store(false, .release);
        try Recorder.setSource(s, track, .{ .track = player });
        s.strips.items[track].armed = true;
        s.arm();
        try s.history.mark(s);
        return .{ .s = s, .tmp = tmp, .folder = folder, .noise = noise };
    }
    pub fn deinit(r: *Rig) void {
        r.s.destroy();
        r.tmp.cleanup();
        alloc.free(r.folder);
    }
    /// Plays as the window would, which looks after it every few hundredths.
    pub fn render(r: *Rig, frames: usize) !void {
        var buf: [512]Pair = undefined;
        var left = frames;
        while (left > 0) {
            const n = @min(left, buf.len);
            r.s.engine.render(buf[0..n]);
            left -= n;
            r.s.engine.collect();
            _ = r.s.collect();
            // What is recorded along the timeline is one step once all of it is there.
            if (Recorder.follow(r.s) and !r.s.trail.on()) try r.s.history.mark(r.s);
            try equal(null, r.s.recorder.trouble);
        }
    }
    pub fn at(r: *const Rig, scene: usize) ?*Session.Slot {
        return r.s.at(.{ .strip = track, .scene = scene });
    }
    pub fn files(r: *const Rig) !usize {
        var dir = std.Io.Dir.cwd().openDir(std.testing.io, r.folder, .{ .iterate = true }) catch return 0;
        defer dir.close(std.testing.io);
        var it = dir.iterate();
        var n: usize = 0;
        while (try it.next(std.testing.io)) |_| n += 1;
        return n;
    }
};
pub fn same(a: []const Pair, b: []const Pair) !void {
    try equal(a.len, b.len);
    for (a, b, 0..) |x, y, i| if (@reduce(.Max, @abs(x - y)) > 0.00001) {
        std.debug.print("frame {d}: {any} instead of {any}\n", .{ i, y, x });
        return error.Different;
    };
}

test "an armed track records what another one plays, and plays on with it" {
    var r = try Rig.init();
    defer r.deinit();
    const s = r.s;
    const spot = Session.Spot{ .strip = Rig.track, .scene = 1 };
    // The song stands still, so it begins with it.
    try s.press(spot);
    try expect(s.engine.playing.load(.monotonic) and r.at(1).?.recording());
    try r.render(50000);
    try equal(16, r.at(1).?.steps());
    try r.render(bar);
    // Nothing can be done to it yet. Undo leaves it alone, and so does saving.
    try equal(32, r.at(1).?.steps());
    try expect(s.sound() == null and s.recording());
    s.setLength(5);
    try std.testing.expectError(error.Recording, s.copyClip());
    try std.testing.expectError(error.Recording, s.moveClip(spot, .{ .strip = Rig.player, .scene = 5 }));
    s.strips.items[0].channel.set(0, 33);
    try expect(try s.history.undo(s));
    try expect(s.strips.items[0].channel.get(0) != 33 and r.at(1).?.recording());
    try equal(1, s.strips.items[Rig.track].launched.?);
    {
        const text = try Project.write(alloc, s);
        defer alloc.free(text);
        const again = try Project.read(alloc, 48000, text);
        defer again.destroy();
        for (again.strips.items[Rig.track].clips) |c| try expect(c == null);
    }
    s.strips.items[0].channel.set(0, 44);
    try s.history.mark(s);
    // The same click ends it with the bar.
    try s.press(spot);
    try r.render(20000);
    try expect(r.at(1).?.recording());
    try r.render(bar);
    const c = &r.at(1).?.body.sound;
    try expect(!c.record and c.loop and c.steps == 32 and c.comp.open().tempo == 12000 and c.warp == .beats);
    try same(r.noise[0 .. 2 * bar], c.comp.first().?.frames);
    try expect(c.comp.first().?.onsets.len >= 1 and c.comp.first().?.outline.len == (2 * bar + 127) / 128);
    try equal(0, s.recorder.reels.items.len);
    try expect(!s.recording());
    try equal(1, s.strips.items[Rig.track].launched.?);
    // The file has the same in it.
    try expect(std.mem.endsWith(u8, c.comp.first().?.path, "New/Recordings/4 Audio take 1.wav"));
    const file = try Files.open(alloc, c.comp.first().?.path);
    defer file.release();
    try equal(48000, file.rate);
    try same(c.comp.first().?.frames, file.frames);
    // One step back it is gone, and then here again. It is in the project, too.
    try expect(try s.history.undo(s));
    try expect(r.at(1) == null);
    // None of the steps before has half of it.
    while (try s.history.undo(s)) try expect(r.at(1) == null);
    while (try s.history.redo(s)) {}
    try expect(!r.at(1).?.recording());
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const again = try Project.read(alloc, 48000, text);
    defer again.destroy();
    try same(file.frames, again.at(spot).?.body.sound.comp.first().?.frames);
    // The next one gets a file of its own.
    try s.press(.{ .strip = Rig.track, .scene = 2 });
    try r.render(2 * bar);
    try equal(2, try r.files());
}
test "bars are counted before a sound and before more takes of it" {
    var r = try Rig.init();
    defer r.deinit();
    const s = r.s;
    const spot = Session.Spot{ .strip = Rig.track, .scene = 1 };
    s.time.click = .{ .on = true, .bars = 1 };
    Session.Timeline.tell(s);
    try s.press(spot);
    try r.render(bar - 64);
    try expect(s.engine.where() == null and r.at(1).?.recording());
    try equal(0, r.at(1).?.body.sound.comp.first().?.live.heard.load(.monotonic));
    try r.render(bar + 20000);
    try s.press(spot);
    try r.render(bar);
    // The other track has waited with it, and there are no knocks in it.
    const c = &r.at(1).?.body.sound;
    try expect(!c.record and c.steps == 32);
    try same(r.noise[0 .. 2 * bar], c.comp.first().?.frames);
    s.toggle();
    try r.render(4096);
    try s.recordTakes();
    try r.render(bar - 64);
    try expect(s.engine.where() == null and s.recording());
    try r.render(2 * bar + 20000);
    try s.recordTakes();
    try r.render(4096);
    try equal(2, c.comp.count);
    try same(r.noise[0 .. 2 * bar], c.comp.takes[1].sound.?.frames[0 .. 2 * bar]);
}
test "a recording can end in many ways, and nothing is left behind" {
    const Way = enum { song, track, other, early, twice, erase, erase_track, undo, project, leave, nothing };
    for (std.enums.values(Way)) |way| {
        errdefer std.debug.print("when it ends with {t}\n", .{way});
        var r = try Rig.init();
        defer r.deinit();
        const s = r.s;
        const first = Session.Spot{ .strip = Rig.track, .scene = 0 };
        s.engine.playing.store(true, .release);
        try r.render(1000);
        s.show(first);
        // The red button does the same as a click on the place.
        try s.record();
        try expect(r.at(0).?.recording());
        try equal(1, try r.files());
        try r.render(20000);
        try expect(r.at(0).?.body.sound.comp.first().?.live.heard.load(.monotonic) == 0);
        if (way != .early and way != .twice) try r.render(bar);
        const from = 96000;
        switch (way) {
            .song => s.toggle(),
            .track => s.stop(Rig.track),
            .other => try s.press(.{ .strip = Rig.track, .scene = 1 }),
            // Before it has begun: the song stops, or somebody clicks again.
            .early => s.toggle(),
            .twice => try s.record(),
            .erase => s.removeClip(),
            .erase_track => try s.removeStrip(Rig.track),
            .undo => {
                // Back to before there was a track.
                while (try s.history.undo(s)) {}
                try s.removeStrip(Rig.track);
            },
            .project => try s.become(try Greeting.empty(alloc, 48000)),
            .leave => Recorder.settle(s),
            .nothing => continue,
        }
        try s.history.mark(s);
        try r.render(bar + 4096);
        switch (way) {
            .song => {
                const c = &r.at(0).?.body.sound;
                try expect(!c.record and c.steps == 4);
                try same(r.noise[from..][0..c.comp.first().?.frames.len], c.comp.first().?.frames);
                try equal(21000, c.comp.first().?.frames.len);
                try equal(0, s.recorder.reels.items.len);
            },
            .track, .other => {
                const c = &r.at(0).?.body.sound;
                try expect(!c.record and c.steps == 16);
                try same(r.noise[from..][0..bar], c.comp.first().?.frames);
                try equal(@as(?usize, if (way == .other) 1 else null), s.strips.items[Rig.track].launched);
                try equal(@as(usize, if (way == .other) 1 else 0), s.recorder.reels.items.len);
                if (way == .other) try expect(r.at(1).?.recording());
            },
            .early, .twice => {
                try expect(r.at(0) == null);
                try equal(0, try r.files());
                try equal(0, s.recorder.reels.items.len);
            },
            .erase, .erase_track, .undo, .project => {
                try equal(0, s.recorder.reels.items.len);
                // What was recorded until then stays in its file.
                try equal(1, try r.files());
            },
            .leave => {
                const c = &r.at(0).?.body.sound;
                try expect(!c.record and c.steps == 16);
                try same(r.noise[from..][0..c.comp.first().?.frames.len], c.comp.first().?.frames);
                try expect(s.strips.items[Rig.track].launched == null);
                // It plays like any other.
                s.launch(first);
                try r.render(2 * bar);
                try expect(s.progress(first) != null);
            },
            .nothing => unreachable,
        }
    }
}
test "what a track records goes round all that it can hear" {
    var r = try Rig.init();
    defer r.deinit();
    const s = r.s;
    const n = s.strips.items.len;
    try Recorder.setSource(s, Rig.track, .none);
    try std.testing.expectError(error.NoSource, s.press(.{ .strip = Rig.track, .scene = 0 }));
    var seen: usize = 0;
    var jacks: usize = 0;
    const count = s.patch.modules.items.len;
    // A device with two channels: both, and each for itself.
    s.inputs = 2;
    for ([_]i32{ 1, -1 }) |by| {
        for (0..n + 4) |_| {
            try Recorder.nextSource(s, Rig.track, by);
            const in = Recorder.source(s, Rig.track) == .input;
            try equal(count + @intFromBool(in), s.patch.modules.items.len);
            try equal(in, s.listens());
            switch (Recorder.source(s, Rig.track)) {
                .none => {},
                .input => |jack| jacks |= @as(usize, 1) << @intCast(jack),
                .master => try expect(for (s.patch.cables.items) |c| {
                    if (c.from == s.out.id and c.to == s.strips.items[Rig.track].module.id) break true;
                } else false),
                .track => |k| {
                    try expect(k != Rig.track);
                    seen |= @as(usize, 1) << @intCast(k);
                },
                else => return error.Wrong,
            }
            // Even the ones that lead back leave the rack without a loop.
            const plan = s.engine.plans.items[s.engine.plans.items.len - 1];
            for (plan.groups) |g| try expect(!g.loop);
            s.engine.collect();
            var out: [64]Pair = undefined;
            s.engine.render(&out);
        }
        try equal(Recorder.Source.none, Recorder.source(s, Rig.track));
    }
    try equal((@as(usize, 1) << @intCast(n)) - 1 - (1 << Rig.track), seen);
    try equal(0b111, jacks);
    // With one channel, and with three.
    for ([_]usize{ 0, 1, 3, 9 }, [_]usize{ 0, 0b10, 0b10111, 0b10_1111_1111_1111 }) |channels, want| {
        s.inputs = channels;
        jacks = 0;
        for (0..24) |_| {
            try Recorder.nextSource(s, Rig.track, 1);
            if (Recorder.source(s, Rig.track) == .input) jacks |= @as(usize, 1) << @intCast(Recorder.source(s, Rig.track).input);
        }
        try equal(want, jacks);
        try Recorder.setSource(s, Rig.track, .none);
    }
    // It keeps its settings from jack to jack, stands before its track, and goes
    // unless somebody else listens to it.
    try Recorder.setSource(s, Rig.track, .{ .input = 1 });
    const input = for (s.patch.modules.items) |m| {
        if (m.kind == .input) break m;
    } else unreachable;
    for (s.places.items, 0..) |p, i| if (p.id == input.id) {
        const next = for (s.places.items[i + 1 ..]) |q| {
            if (q.row == p.row) break q.id;
        } else 0;
        try equal(s.strips.items[Rig.track].module.id, next);
    };
    input.set(0, 12);
    s.strips.items[Rig.track].module.set(0, @backingInt(Tape.Monitor.auto));
    try Recorder.setSource(s, Rig.track, .{ .input = 0 });
    try equal(12, s.patch.find(input.id).?.get(0));
    // Nobody hears it by surprise.
    try equal(@backingInt(Tape.Monitor.off), s.strips.items[Rig.track].module.get(0));
    var buf: [@import("../rack/label.zig").room + 8]u8 = undefined;
    try std.testing.expectEqualStrings("Input 1/2", Recorder.sourceName(s, Rig.track, &buf));
    try s.connect(.{ .from = input.id, .output = 2, .to = s.strips.items[Rig.player].module.id, .input = 0 });
    try Recorder.setSource(s, Rig.track, .master);
    try expect(s.patch.find(input.id) != null);
    try equal(Recorder.Source{ .input = 2 }, Recorder.source(s, Rig.player));
    try Recorder.setSource(s, Rig.player, .none);
    try expect(s.patch.find(input.id) != null and !s.listens());
    try Recorder.setSource(s, Rig.track, .none);
    // Cables that somebody pulled in the rack.
    try s.patch.connect(s.strips.items[Rig.player].module, 0, s.strips.items[Rig.track].module, 0);
    try equal(s.strips.items[Rig.player].module.id, Recorder.source(s, Rig.track).other);
    try s.patch.connect(s.out, 0, s.strips.items[Rig.track].module, 0);
    try equal(Recorder.Source.several, Recorder.source(s, Rig.track));
}
test "the master is recorded in time, although its limiter looks ahead" {
    var r = try Rig.init();
    defer r.deinit();
    const s = r.s;
    try Recorder.setSource(s, Rig.track, .master);
    // From the first frame of the song on, and once more further on.
    for (0..2) |scene| {
        try s.press(.{ .strip = Rig.track, .scene = scene });
        try r.render(bar / 2);
        try s.press(.{ .strip = Rig.track, .scene = scene });
        try r.render(bar);
        const c = &r.at(scene).?.body.sound;
        try expect(!c.record);
        try equal(bar, c.comp.first().?.frames.len);
        const level: Pair = @splat(@as(f32, @floatFromInt(s.out.get(0))) / 100);
        const from: usize = if (scene == 0) 0 else 2 * bar;
        for (c.comp.first().?.frames, r.noise[from..][0..bar], 0..) |x, y, i| if (@reduce(.Max, @abs(x - y * level)) > 0.00001) {
            std.debug.print("scene {d}, frame {d}: {any} instead of {any}\n", .{ scene, i, x, y * level });
            return error.Different;
        };
        s.stop(Rig.track);
        try r.render(bar / 2);
    }
}
test "a tempo that moves while something is recorded gives the clip the one in the middle" {
    var r = try Rig.init();
    defer r.deinit();
    const spot = Session.Spot{ .strip = Rig.track, .scene = 0 };
    try r.s.press(spot);
    try r.render(bar / 2);
    r.s.engine.tempo.store(240, .monotonic);
    try r.render(1000);
    try r.s.press(spot);
    try r.render(bar);
    // Half a bar took a second, and the other half took half of one.
    const c = &r.at(0).?.body.sound;
    try expect(!c.record and c.steps == 16);
    try std.testing.expectApproxEqAbs(16000, @as(f32, @floatFromInt(c.comp.open().tempo)), 20);
    try std.testing.expectApproxEqAbs(1.5, c.comp.first().?.time(), 0.001);
}

/// A loudspeaker that plays what the rack does, and a microphone in front of it.
const Air = struct {
    const second = 24_000_000.0;
    r: *Rig,
    inlet: Inlet = .{},
    device: Inlet.Device,
    /// Its real rate, which is not quite what it says.
    rate: f64,
    block: usize,
    /// Frames of the rack from the one device through the air to the other.
    way: f64,
    /// All that was heard.
    out: std.ArrayList(Pair) = .empty,
    written: usize = 0,
    silent: bool = false,
    const lead = 700;

    fn deinit(a: *Air) void {
        a.out.deinit(alloc);
    }
    fn heard(a: *const Air, frame: f64) Pair {
        if (frame < 0 or a.silent) return @splat(0);
        const i: usize = @intFromFloat(frame);
        const part: f32 = @floatCast(frame - @floor(frame));
        const x = a.out.items[i];
        return if (part == 0) x else x + (a.out.items[i + 1] - x) * @as(Pair, @splat(part));
    }
    fn render(a: *Air, frames: usize) !void {
        var buf: [512]Pair = undefined;
        for (0..frames / buf.len) |_| {
            const at: f64 = @floatFromInt(a.out.items.len);
            while (true) {
                const first: f64 = @floatFromInt(a.written);
                const n: f64 = @floatFromInt(a.block);
                const here = (first + n) / a.rate + 0.0005;
                if (here > (at - lead) / 48000) break;
                var data: [2 * 512]f32 = undefined;
                for (0..a.block) |i| data[2 * i ..][0..2].* = a.heard((first + @as(f64, @floatFromInt(i))) / a.rate * 48000 - a.way);
                a.inlet.write(&a.device, @intFromFloat(@round((100 + first / a.rate) * second)), @intFromFloat((100 + here) * second), data[0 .. 2 * a.block], 2);
                a.written += a.block;
            }
            a.r.s.engine.time = .{ .now = @intFromFloat((100 + (at - lead) / 48000) * second), .heard = @intFromFloat(@round((100 + at / 48000) * second)), .frame = second / 48000 };
            a.r.s.engine.render(&buf);
            try a.out.appendSlice(alloc, &buf);
            _ = a.r.s.collect();
            _ = Recorder.follow(a.r.s);
            a.r.s.engine.collect();
        }
    }
};
test "what comes from outside is recorded where it was heard" {
    Inlet.prepare();
    // The same clock, where everything comes back as it was, and another one.
    for ([_]f64{ 48000, 44100 }, [_]f64{ 1, 1.0001 }, [_]f64{ 100, 333.4 }) |rate, pace, way| {
        var r = try Rig.init();
        defer r.deinit();
        const s = r.s;
        // Without the highest pitches, for this air is a simple one.
        if (pace != 1) for (0..4) |_| {
            var last: Pair = @splat(0);
            for (r.noise) |*y| {
                last += (y.* - last) * @as(Pair, @splat(0.35));
                y.* = last;
            }
        };
        const a = try alloc.create(Air);
        defer alloc.destroy(a);
        a.* = .{ .r = &r, .device = .{ .run = 1, .frame = Air.second / rate, .count = 2 }, .rate = rate * pace, .block = 256, .way = way };
        defer a.deinit();
        a.inlet.converters.store(@intFromFloat(@round(way)), .monotonic);
        s.engine.inlet = &a.inlet;
        defer s.engine.inlet = null;
        s.inputs = 2;
        const spot = Session.Spot{ .strip = Rig.track, .scene = 0 };
        try Recorder.setSource(s, Rig.track, .{ .input = 0 });
        // Nothing is there before the device runs.
        try std.testing.expectError(error.NoInput, s.press(spot));
        try expect(r.at(0) == null and !s.engine.playing.load(.monotonic));
        // It takes a while to learn how far the two clocks are apart.
        s.launch(.{ .strip = Rig.player, .scene = 0 });
        const first: usize = if (pace == 1) 1 else 10;
        try a.render(first * bar - 4096);
        try s.press(spot);
        try a.render(bar);
        try s.press(spot);
        try a.render(bar + 8192);
        const c = &r.at(0).?.body.sound;
        try expect(!c.record and c.steps == 16);
        const have = c.comp.first().?.frames;
        try equal(bar, have.len);
        // The bar at which it began to record, and the level of the master.
        const from = first % 8 * bar;
        const level: Pair = @splat(@as(f32, @floatFromInt(s.out.get(0))) / 100);
        if (pace == 1) {
            for (have, r.noise[from..][0..bar], 0..) |x, y, i| if (@reduce(.Max, @abs(x - y * level)) > 0.00001) {
                std.debug.print("frame {d}: {any} instead of {any}\n", .{ i, x, y * level });
                return error.Different;
            };
        } else {
            // How alike the two are if one of them is moved by some frames.
            var alike: [81]f64 = undefined;
            for (&alike, 0..) |*v, lag| {
                var both: f64 = 0;
                var one: f64 = 0;
                var two: f64 = 0;
                for (1000..bar - 1000) |i| {
                    const x = have[i][0];
                    const y = r.noise[from + i + lag - 40][0];
                    both += x * y;
                    one += x * x;
                    two += y * y;
                }
                v.* = both / @sqrt(one * two);
            }
            const best = std.mem.findMax(f64, &alike);
            try expect(best > 0 and best < 80);
            // The top of the curve through the three best.
            const l, const m, const h = alike[best - 1 ..][0..3].*;
            const off = @as(f64, @floatFromInt(best)) - 40 + (l - h) / (2 * (l - 2 * m + h));
            // The converters are said to take a whole number of frames.
            if (@abs(off + way - @round(way)) > 0.02 or m < 0.995) {
                std.debug.print("off by {d:.3} frames, and alike by {d:.5}\n", .{ off, m });
                return error.Different;
            }
        }
        try equal(0, a.inlet.gaps.load(.monotonic));
        // Through effects it is still the same, but not together with a synth.
        const late = a.inlet.delay.load(.monotonic) + a.inlet.converters.load(.monotonic) + s.engine.plans.getLast().late;
        // The limiter of the master looks ahead, and that is heard in the room.
        try equal(71, s.engine.plans.getLast().late);
        const behind = &s.strips.items[Rig.track].module.state.tape.behind;
        try equal(late, behind.load(.monotonic));
        const me = s.strips.items[Rig.track].module.id;
        const input = s.patch.cables.items[
            for (s.patch.cables.items, 0..) |x, i| {
                if (x.to == me) break i;
            } else unreachable
        ];
        s.patch.disconnect(input);
        const effect = try s.put(.compressor, 0, me);
        const synth = try s.put(.analog, 0, me);
        try s.patch.connect(s.patch.find(input.from).?, 0, effect, 0);
        try s.patch.connect(synth, 0, effect, 1);
        try s.connect(.{ .from = effect.id, .output = 0, .to = me, .input = 0 });
        _ = Recorder.follow(s);
        try equal(late, behind.load(.monotonic));
        try s.connect(.{ .from = synth.id, .output = 0, .to = me, .input = 0 });
        _ = Recorder.follow(s);
        try equal(0, behind.load(.monotonic));
        try Recorder.setSource(s, Rig.track, .{ .track = Rig.player });
        _ = Recorder.follow(s);
        try equal(0, behind.load(.monotonic));
    }
}
