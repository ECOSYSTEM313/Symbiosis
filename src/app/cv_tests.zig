//! No hardware is opened. Exercise the same interleaved buffers, device
//! changes and callbacks used with an eight-channel interface.
const std = @import("std");
const Audio = @import("audio.zig");
const Input = @import("input.zig");
const Interface = @import("interface.zig");
const Cv = Interface.Cv;
const Fake = Interface.Fake;
const Session = @import("session.zig");
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const near = std.testing.expectApproxEqAbs;

const Rig = struct {
    s: *Session,
    x: *Interface,
    a: *Audio,
    const n = 8;
    const frames = 256;
    const Block = [frames * n]f32;

    fn init() !Rig {
        Fake.reset();
        Fake.there[2].outs = n;
        Fake.there[2].transport = Audio.code("usb ");
        Fake.there[2].permitted = 0xfc;
        const a = try Audio.create(alloc, 48000);
        errdefer a.destroy(alloc);
        const x = try alloc.create(Interface);
        errdefer alloc.destroy(x);
        x.* = .{ .audio = a, .system = Fake.system };
        const s = try Session.create(alloc, 48000);
        s.stopAll();
        a.feed(&s.engine, null);
        _ = x.look();
        x.choose(.out, -1);
        return .{ .x = x, .a = a, .s = s };
    }
    fn deinit(r: Rig) void {
        r.x.close();
        alloc.destroy(r.x);
        r.a.destroy(alloc);
        r.s.destroy();
    }
    fn send(r: Rig, action: Cv.Action) void {
        _ = r.x.cvAction(r.s, action);
    }
    fn set(r: Rig) void {
        r.send(.bind);
        r.send(.{ .channel = .{ .bus = 0, .by = 1 } });
        r.send(.{ .channel = .{ .bus = 1, .by = 1 } });
        r.send(.confirm);
    }
    fn arm(r: Rig) void {
        r.set();
        r.x.cv.calibration[2] = .{ .minus = -4990, .plus = 5010, .low = -3000, .high = 4000 };
        r.x.cv.calibration[3] = .{ .minus = -3000, .plus = 3000 };
        r.send(.{ .arm = 0 });
        r.send(.{ .arm = 1 });
    }
    fn render(r: Rig, out: *Block) void {
        r.a.cv.begin(&r.a.sides, r.a.rate);
        const master = r.a.scratch[0..frames];
        r.s.engine.render(master);
        _ = Audio.spread(&r.a.sides, master, 0, n, out);
        r.s.engine.room.listen(48000, 0, n, out);
        r.a.deliver(out);
    }
};

test "CV physical lines follow calibrated volts, stop at measured zero and never feed audio or the headphones" {
    const r = try Rig.init();
    defer r.deinit();
    const m = try r.s.load(0, .{ .kind = .cv_out }, null);
    m.set(1, 4); // Run at 5V. Channel 3 has a 4V ceiling and a 10mV bias.
    const b = try r.s.load(0, .{ .kind = .cv_out }, null);
    b.set(0, 1);
    b.set(1, 4);
    b.set(4, 30);
    r.s.engine.room.pairs[0].store(2, .release);
    r.x.choosePair(true, -1);
    r.arm();
    try equal(3, r.x.cv.armed);
    var out: Rig.Block = undefined;
    r.render(&out);
    try near(-0.001, out[2], 1e-6);
    r.s.engine.perform(true);
    for (0..5) |_| {
        r.render(&out);
        for (0..Rig.frames) |i| for ([_]f32{ 0, 0, 0.399, 0.5, 0, 0, 0, 0 }, 0..) |v, ch|
            try near(v, out[i * Rig.n + ch], 1e-6);
    }
    r.s.engine.perform(false);
    r.render(&out);
    try expect(out[2] < 0.399 and out[2] > 0.35);
    for (1..144) |i| try expect(out[i * Rig.n + 2] < out[(i - 1) * Rig.n + 2]);
    try near(-0.001, out[150 * Rig.n + 2], 1e-6);
    try equal(0, out[150 * Rig.n + 3]);
    r.send(.clear);
    r.render(&out);
    for (out) |sample| try equal(0, sample);
}

test "CV meter levels have a hard timeout even without UI ticks and stop on playback" {
    const r = try Rig.init();
    defer r.deinit();
    r.set();
    const probe = Cv.Action{ .probe = .{ .bus = 1, .positive = false } };
    r.send(probe);
    var out: Rig.Block = undefined;
    r.render(&out);
    try equal(0, out[3]);
    try equal(-0.5, out[200 * Rig.n + 3]);
    for (0..938) |_| {
        r.a.cv.begin(&r.a.sides, r.a.rate);
        r.a.sides.begin(Rig.frames);
        r.a.cv.insert(&r.s.engine, &r.a.sides, Rig.n, &out);
    }
    for (out) |v| try equal(0, v);
    try expect(r.x.tick() and r.x.cv.probe == null);
    r.send(.{ .probe = .{ .bus = 1, .positive = true } });
    r.render(&out);
    try equal(0.5, out[200 * Rig.n + 3]);
    r.s.engine.perform(true);
    r.render(&out);
    for (out) |v| try equal(0, v);
    _ = r.x.tick();
    try expect(r.x.cv.probe == null);
    r.send(probe);
    try expect(r.x.cv.probe == null);
}

test "CV checks device identity, system defaults, physical layout, calibration and occupied pairs before arming" {
    const r = try Rig.init();
    defer r.deinit();
    const x = r.x;
    Fake.out = 3;
    r.send(.bind);
    try equal(0, x.cv.uid.len);
    Fake.out = 1;
    Fake.alert = 3;
    r.send(.bind);
    try equal(0, x.cv.uid.len);
    Fake.alert = 1;
    r.set();
    try equal(3, x.cv.channels[0]);
    try equal(4, x.cv.channels[1]);
    try expect(x.cv.confirmed);
    r.send(.{ .arm = 0 });
    try equal(0, x.cv.armed);
    x.cv.calibration[2] = .{ .minus = -2500, .plus = 2500 };
    for (0..4) |reason| {
        switch (reason) {
            0 => Fake.mapped = false,
            1 => Fake.there[2].outs = 2,
            2 => Fake.there[2].uid = .from("Other"),
            3 => Fake.there[2].permitted = 0x30,
            else => unreachable,
        }
        r.send(.{ .arm = 0 });
        try expect(!x.cv.confirmed and x.cv.armed == 0);
        Fake.mapped = true;
        Fake.there[2] = x.now.?;
        r.send(.confirm);
        try expect(x.cv.confirmed);
    }
    // Reserved pairs do not appear as audio choices. Release them to
    // simulate a device that was already routing the master there.
    x.choosePair(false, 1);
    try equal(2, x.wish.main);
    x.choosePair(false, -1);
    try equal(0, x.wish.main);
    x.audio.cv.reserved.store(0, .release);
    x.choosePair(false, 1);
    r.send(.confirm);
    try expect(!x.cv.confirmed);
    x.choosePair(false, -1);
    x.choosePair(true, 2);
    r.send(.confirm);
    try expect(!x.cv.confirmed);
    x.choosePair(true, -2);
    const direct = try r.s.load(0, .{ .kind = .outward }, null);
    direct.set(0, 1);
    r.send(.confirm);
    try expect(!x.cv.confirmed);
}

test "CV drops on hot unplug and does not follow the fallback, a replacement or a project change" {
    const r = try Rig.init();
    defer r.deinit();
    r.arm();
    try equal(3, r.x.cv.armed);
    Fake.count = 2;
    _ = r.x.look();
    try equal(1, r.a.device);
    try expect(!r.x.cv.confirmed and r.x.cv.armed == 0);
    try equal(0, r.a.cv.routing.current().channels);
    Fake.count = 3;
    Fake.there[2].id = 40;
    _ = r.x.look();
    try equal(40, r.a.device);
    try equal(0, r.x.cv.armed);
    r.send(.confirm);
    r.send(.{ .arm = 0 });
    try equal(1, r.x.cv.armed);
    const song = try Session.create(alloc, 48000);
    try r.s.become(song);
    var out: Rig.Block = undefined;
    r.render(&out);
    for (out) |v| try equal(0, v);
    _ = r.x.tick();
    try expect(!r.x.cv.confirmed and r.x.cv.armed == 0);
}

test "CV callback fails closed on a device notification, a new cue destination or a direct pair" {
    const r = try Rig.init();
    defer r.deinit();
    r.arm();
    for (0..3) |k| {
        if (k > 0) {
            r.send(.confirm);
            r.send(.{ .arm = 0 });
        }
        const a = r.a;
        a.cv.begin(&a.sides, a.rate);
        a.sides.begin(4);
        a.cv.voltage.put(0, 0, 3);
        switch (k) {
            0 => a.cv.fault.store(true, .release),
            1 => r.s.engine.room.pairs[1].store(1, .release),
            2 => _ = a.sides.of(1),
            else => unreachable,
        }
        var out: [32]f32 = @splat(0);
        out[0] = 0.1;
        out[2] = 0.9;
        a.deliver(&out);
        try expect(out[0] > 0.09);
        for (0..4) |i| try equal(0, out[i * 8 + 2]);
        try expect(r.x.tick() and !r.x.cv.confirmed);
        r.s.engine.room.pairs[1].store(255, .release);
    }
}

test "CV device settings remember measured channels only, even when saved while armed" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const file = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}/prefs.json", .{tmp.sub_path});
    defer alloc.free(file);
    const r = try Rig.init();
    defer r.deinit();
    r.x.remember(std.testing.io, alloc, file);
    r.arm();
    r.x.cv.fits[2] = .{ .scale = 0.996, .offset = -0.003, .cents = 1.2 };
    r.x.cv.receiving = true;
    r.x.cv.result = .{ .offset = 0.01 };
    r.x.save();
    var restored = Interface{ .audio = r.a, .system = Fake.system };
    restored.remember(std.testing.io, alloc, file);
    try expect(restored.cv.uid.is(&r.x.cv.uid));
    try equal(r.x.cv.calibration[2], restored.cv.calibration[2]);
    try equal(4, restored.cv.channels[1]);
    try equal(r.x.cv.fits[2].?, restored.cv.fits[2].?);
    try expect(!restored.cv.receiving and restored.cv.tuning == null and restored.cv.result == null);
    try expect(!restored.cv.confirmed and restored.cv.armed == 0 and restored.cv.probe == null);
    var profile = restored.cv.profile().?;
    profile.channels = .{ 1, 2, 64, 64, 65, 255, 0, 30 };
    profile.calibration[2].minus = std.math.minInt(i32);
    profile.fits[3] = .{ .scale = 1.3 };
    const checked = Cv.restore(profile);
    try expect(checked.fits[2] == null and checked.fits[3] == null);
    try equal([_]u8{ 0, 0, 64, 0, 0, 0, 0, 30 }, checked.channels);
    try equal(0, checked.calibration[2].minus);
}

test "CV pitch fit affects only pitch samples on that socket, before limits, and never changes measured zero" {
    const r = try Rig.init();
    defer r.deinit();
    r.set();
    const c = &r.x.cv;
    c.calibration[2] = .{ .minus = -4990, .plus = 5010, .low = -2000, .high = 2000 };
    c.calibration[3] = .{ .minus = -5000, .plus = 5000 };
    c.fits[2] = .{ .scale = 1.02, .offset = -0.01 };
    r.send(.{ .arm = 0 });
    r.send(.{ .arm = 1 });
    const sides = &r.a.sides;
    r.a.cv.begin(sides, r.a.rate);
    sides.begin(Rig.frames);
    const v = sides.cv.?;
    for ([_]f32{ 0, 1, 1, 0, 2, -3 }, 0..) |volts, i| {
        v.put(0, i, volts);
        v.put(1, i, 1);
        v.pitch[i] = if (i == 2 or i == 3) 2 else 3;
    }
    var out: Rig.Block = @splat(0);
    r.a.deliver(&out);
    for ([_]f32{ -0.002, 0.1, 0.099, -0.001, 0.199, -0.201 }, 0..) |level, i| {
        try near(level, out[i * Rig.n + 2], 1e-6);
        try near(0.1, out[i * Rig.n + 3], 1e-6);
    }
    try near(-0.001, out[255 * Rig.n + 2], 1e-6);
    r.send(.{ .forget = 0 });
    try expect(c.fits[2] != null);
    r.send(.clear);
    r.send(.{ .adjust = .{ .bus = 0, .field = .high, .by = -1 } });
    try expect(c.fits[2] != null);
    r.send(.{ .adjust = .{ .bus = 0, .field = .plus, .by = -1 } });
    try expect(c.fits[2] == null);
}

test "CV validation rejects impossible limits, offsets and invalid readings without overflow" {
    for ([_]Cv.Calibration{
        .{},
        .{ .minus = std.math.minInt(i32), .plus = std.math.maxInt(i32) },
        .{ .minus = -5000, .plus = 5500 },
        .{ .minus = 5000, .plus = -5000 },
        .{ .minus = -2000, .plus = 2000 },
        .{ .minus = -4000, .plus = 4000, .low = 100 },
        .{ .minus = -4000, .plus = 4000, .high = -50 },
    }) |bad| try expect(!bad.valid());
    try expect((Cv.Calibration{ .minus = -2500, .plus = 2500, .low = 0 }).valid());
}

test "CV physical audio protection rejects steady DC and bounds transients on all channels" {
    const r = try Rig.init();
    defer r.deinit();
    var data: Rig.Block = undefined;
    for (0..100) |_| {
        @memset(&data, 0.8);
        r.a.deliver(&data);
    }
    for (data) |v| try expect(@abs(v) < 0.0001);
    @memset(&data, -2);
    data[2] = std.math.nan(f32);
    data[3] = std.math.inf(f32);
    r.a.deliver(&data);
    try equal(2, r.a.invalid.load(.acquire));
    for (data) |v| try expect(std.math.isFinite(v) and @abs(v) <= 1);
}

test "CV rapid disarm and reassignment cannot carry a live gate to a new outlet" {
    const r = try Rig.init();
    defer r.deinit();
    const m = try r.s.load(0, .{ .kind = .cv_out }, null);
    m.set(1, 4);
    r.arm();
    r.s.engine.perform(true);
    var out: Rig.Block = undefined;
    r.render(&out);
    try near(0.399, out[2], 1e-6);
    r.s.engine.perform(false);
    r.send(.clear);
    r.send(.{ .channel = .{ .bus = 0, .by = 1 } });
    try equal(5, r.x.cv.channels[0]);
    r.x.cv.calibration[4] = .{ .minus = -2000, .plus = 2000, .low = -1000, .high = 1000 };
    r.send(.confirm);
    r.send(.{ .arm = 0 });
    try equal(1, r.x.cv.armed);
    r.render(&out);
    for (0..Rig.frames) |i| try equal(0, out[i * 8 + 4]);
}

test "CV saves require a reader that cannot replay legacy control cables as audio" {
    const Project = @import("project.zig");
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const legacy = try s.load(0, .{ .kind = .outward }, null);
    const mod = try s.load(0, .{ .kind = .lfo }, null);
    try expect((try Project.gather(a, s, 0, null)).symbiosis < 21);
    try s.connect(.{ .from = mod.id, .output = 0, .to = legacy.id, .input = 1 });
    try equal(21, (try Project.gather(a, s, 0, null)).symbiosis);
}

test "CV all off is available while a performance is locked" {
    const Test = @import("ui/tests.zig").Test;
    const t = try Test.init();
    defer t.deinit();
    const r = try Rig.init();
    defer r.deinit();
    t.ui.interface = r.x;
    defer t.ui.interface = null;
    r.arm();
    t.ui.command(t.s, .set_list);
    try t.click(.view_lock);
    try expect(t.ui.view_locked and r.x.cv.armed == 3);
    try t.click(.{ .wire = .{ .cv = .clear } });
    try expect(t.ui.view_locked and r.x.cv.armed == 0 and !r.x.cv.confirmed);
}

/// The first input hears an oscillator driven by the previous buffer on
/// output 3. Both callbacks share the clock of the simulated USB interface.
const Loop = struct {
    r: Rig,
    input: *Input,
    out: Rig.Block = @splat(0),
    phase: f64 = 0,
    frame: u64 = 0,
    const inputs = 24;
    const scale = 1.025;
    const offset = 0.01;

    fn init() !Loop {
        const r = try Rig.init();
        errdefer r.deinit();
        // Keep the return independent of the instruments in the welcome rack.
        {
            const song = try Session.blank(alloc, 48000);
            errdefer song.destroy();
            song.out = try song.put(.out, 2, 0);
            _ = try song.addTrack(.audio);
            try r.s.become(song);
        }
        Input.Fake.reset();
        Input.Fake.there = .{ .device = 3, .rate = 48000, .count = inputs, .same = true, .converters = 0 };
        const i = try Input.create(alloc, 48000);
        errdefer {
            r.s.engine.inlet = null;
            r.x.input = null;
            i.destroy(alloc);
        }
        i.system = Input.Fake.system;
        r.x.input = i;
        r.s.engine.inlet = &i.inlet;
        r.x.choose(.in, -1);
        try equal(3, i.wish);
        r.send(.receive);
        try expect(r.x.cv.receiving);
        _ = i.tick(true);
        try equal(Input.State.starting, i.state);
        var loop = Loop{ .r = r, .input = i };
        loop.turn();
        i.rest = 0;
        _ = i.tick(true);
        _ = r.x.tick();
        try equal(Input.State.open, i.state);
        for (0..6) |_| loop.turn();
        try equal(i.device.run, i.inlet.cv_run.load(.acquire));
        r.set();
        try expect(r.x.cv.confirmed and r.x.cv.receiving);
        try equal(3, r.x.cv.channels[0]);
        r.x.cv.calibration[2] = .{ .minus = -5000, .plus = 5000 };
        r.send(.{ .tune = 0 });
        try equal(@as(?u3, 0), r.x.cv.tuning);
        return loop;
    }
    fn deinit(l: *Loop) void {
        l.r.x.input = null;
        l.r.s.engine.inlet = null;
        l.input.destroy(alloc);
        l.r.deinit();
    }
    fn turn(l: *Loop) void {
        const i = l.input;
        const tick = i.device.frame;
        const first: u64 = @intFromFloat(@round(@as(f64, @floatFromInt(l.frame)) * tick));
        l.frame += Rig.frames;
        const now: u64 = @intFromFloat(@round(@as(f64, @floatFromInt(l.frame)) * tick));
        if (i.running) {
            var data: [Rig.frames * inputs]f32 = @splat(0);
            for (0..Rig.frames) |n| {
                const volts = @as(f64, l.out[n * Rig.n + 2]) * 10;
                const hz = 261.625565 * @exp2((volts - offset) / scale);
                l.phase = @mod(l.phase + hz / 48000, 1);
                data[n * inputs] = @floatCast(0.3 * @sin(std.math.tau * l.phase));
                data[n * inputs + inputs - 1] = 0.125; // A separate steady CV.
            }
            i.inlet.write(&i.device, first, now, &data, inputs);
        }
        l.r.s.engine.time = .{ .now = now, .heard = now, .frame = tick };
        _ = l.r.a.calls.fetchAdd(1, .monotonic);
        l.r.render(&l.out);
        _ = i.tick(true);
        _ = l.r.x.tick();
    }
};

test "CV loop tunes a returning oscillator and saves only the correction the performer accepts" {
    var loop = try Loop.init();
    defer loop.deinit();
    const c = &loop.r.x.cv;
    // Even an open talkback from this same input must stay quiet during
    // the sweep. It should work again immediately afterwards.
    const room = &loop.r.s.engine.room;
    room.pairs[0].store(2, .release);
    room.talk.store(true, .release);
    var middle = false;
    var octave = false;
    var check = false;
    for (0..600) |_| {
        loop.turn();
        for (loop.out, 0..) |sample, k| {
            if (k % Rig.n != 2) {
                try equal(0, sample);
                continue;
            }
            const volts = 10 * sample;
            try expect(volts >= 0 and volts <= 1);
            if (@abs(volts - 0.5) < 0.001) middle = true;
            if (@abs(volts - 1) < 0.001) octave = true;
            if (@abs(volts - (Loop.scale * 0.25 + Loop.offset)) < 0.001) check = true;
        }
        if (c.tuning == null) break;
    }
    try equal(Cv.Oscillator.State.success, c.state);
    try expect(middle and octave and check);
    try expect(c.tuning == null and c.result != null and c.armed == 0);
    const fit = c.result.?;
    try near(Loop.scale, fit.scale, 0.001);
    try near(Loop.offset, fit.offset, 0.001);
    try expect(fit.cents < 1);
    loop.turn();
    var heard: f32 = 0;
    for (0..Rig.frames) |i| {
        try equal(0, loop.out[i * Rig.n + 2]);
        heard = @max(heard, @abs(loop.out[i * Rig.n + 4]));
    }
    try expect(heard > 0.1);
    const pending = Cv.restore(c.profile().?);
    try expect(c.fits[2] == null and pending.fits[2] == null);
    loop.r.send(.{ .apply = 0 });
    const accepted = Cv.restore(c.profile().?);
    try equal(fit, accepted.fits[2].?);
    try expect(c.result == null and c.armed == 0 and accepted.fits[3] == null);
}

test "CV loop stops the sweep on input loss, output unplug, all off or transport start" {
    for (0..4) |reason| {
        var loop = try Loop.init();
        defer loop.deinit();
        const r = loop.r;
        for (0..132) |_| loop.turn();
        try near(0.05, loop.out[2], 1e-6);
        switch (reason) {
            0 => {
                Input.Fake.there = null;
                loop.input.rest = 0;
                _ = loop.input.tick(true);
                _ = r.x.tick();
            },
            1 => {
                Fake.count = 2;
                _ = r.x.look();
                try equal(1, r.a.device);
                try equal(0, r.a.cv.routing.current().channels);
            },
            2 => r.send(.clear),
            3 => r.s.engine.perform(true),
            else => unreachable,
        }
        if (reason != 1) {
            loop.turn();
            for (loop.out) |sample| try equal(0, sample);
        }
        const c = &r.x.cv;
        try expect(c.tuning == null and c.result == null and c.fits[2] == null and c.armed == 0);
    }
}

test "CV live input drives a rack pitch cable until disabled, with no automatic permission on song changes" {
    var loop = try Loop.init();
    defer loop.deinit();
    const r = loop.r;
    r.send(.discard);
    const input = try r.s.load(0, .{ .kind = .cv_in }, null);
    input.set(0, Loop.inputs);
    input.set(1, 8000);
    input.set(2, -10);
    const output = try r.s.load(0, .{ .kind = .cv_out }, null);
    try r.s.connect(.{ .from = input.id, .output = 0, .to = output.id, .input = 0 });
    r.send(.{ .arm = 0 });
    r.s.engine.perform(true);
    for (0..5) |_| loop.turn();
    // The 24th input has +0.125 at an 8 V scale, trimmed by -10 mV.
    for (0..Rig.frames) |n| try near(0.099, loop.out[n * Rig.n + 2], 1e-6);
    r.send(.receive);
    try expect(!r.x.cv.receiving and loop.input.inlet.cv_run.load(.acquire) == 0);
    loop.turn();
    try near(0, loop.out[(Rig.frames - 1) * Rig.n + 2], 1e-6);
    r.s.engine.perform(false);
    r.send(.receive);
    _ = r.x.tick();
    try expect(r.x.cv.rx_run != 0);
    try r.s.become(try Session.create(alloc, 48000));
    try equal(0, loop.input.inlet.cv_run.load(.acquire));
    _ = r.x.tick();
    try expect(!r.x.cv.receiving and !r.x.cv.confirmed);
}

test "CV tune checks electrical limits, disarmed outputs, input continuity and sweep identity" {
    var loop = try Loop.init();
    defer loop.deinit();
    const r = loop.r;
    const c = &r.x.cv;
    const stale = c.serial;
    r.send(.discard);
    c.calibration[2].high = 999;
    r.send(.{ .tune = 0 });
    try expect(c.tuning == null);
    c.calibration[2].high = 1000;
    r.send(.{ .arm = 0 });
    r.send(.{ .tune = 0 });
    try expect(c.tuning == null and c.armed == 1);
    r.send(.{ .arm = 0 });
    r.send(.{ .tune = 0 });
    try equal(0, c.tuning.?);
    r.a.cv.progress.publish(&.{ .id = stale, .state = .success });
    _ = r.x.tick();
    try expect(c.result == null and c.tuning != null);
    // The audio clock jumps with no new input. The engine can supply a
    // fading audio tail, which must never count as a valid pitch return.
    var out: Rig.Block = undefined;
    r.s.engine.time.?.now += @intFromFloat(loop.input.device.frame * 48000);
    r.render(&out);
    for (out) |v| try equal(0, v);
    _ = r.x.tick();
    try expect(!c.confirmed and c.tuning == null and c.result == null);
}
