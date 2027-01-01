//! Studio Consoles, WING Audio setup. Draft selectors never move audio.
//! USB channel numbers are those exposed to the Mac, independent of the
//! desk's source routing and control protocols. WING series manual, p.47.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Interface = @import("../interface.zig");
const Console = @import("console.zig");
const Screen = @import("../screen.zig");
const Tracks = @import("../console_tracks.zig");
const no_cue = @import("../../rack/engine.zig").no_cue;
const style = @import("style.zig");
const fmt = style.print;
const Self = @This();

const Playback = struct {
    id: u32,
    pairs: u8,
    main: u8,
    cue: u8,

    fn get(a: *const Interface) ?Playback {
        const active = a.now orelse return null;
        if (a.state != .open or a.misses(.out) or !Console.matches(.wing, &active)) return null;
        const current = a.player() orelse return null;
        if (current.id != active.id or !current.uid.is(&active.uid) or current.outs != active.outs) return null;
        const n: u8 = @intCast(@min(active.outs / 2, 24));
        if (n == 0) return null;
        return .{ .id = active.id, .pairs = n, .main = a.wish.main, .cue = a.wish.cue };
    }

    fn actual(out: Playback, cue: bool) u8 {
        // Audio falls back to pair 1/2 for an out-of-range main. The cue
        // bus shares the main unless assigned an available dedicated pair.
        if (cue) return if (out.cue < out.pairs) out.cue else no_cue;
        return if (out.main < out.pairs) out.main else 0;
    }

    fn allowed(out: Playback, a: *const Interface, cue: bool, pair: u8) bool {
        return pair < out.pairs and pair != out.actual(!cue) and !a.reserved(pair) and
            !a.cv.confirmed and a.cv.probe == null and a.cv.tuning == null and !a.cv.receiving;
    }
};

pub const Action = union(enum) {
    stereo: bool,
    all: u8,
    endpoint: struct { end: bool, by: i8 },
    step: struct { cue: bool, by: i8 },
    assign: struct { out: Playback, cue: bool, pair: u8 },
};

stereo: bool = false,
first: u8 = 1,
last: u8 = 8,
draft: [2]?u8 = @splat(null),

fn range(p: *const Self, c: *const Console) Tracks.WingRange {
    const start = switch (c.layout) {
        2 => c.first,
        3 => p.first,
        else => 1,
    };
    const end: usize = switch (c.layout) {
        0 => 24,
        1 => 48,
        2 => start + 7,
        else => p.last,
    };
    return .{ .first = start, .last = end, .stereo = p.stereo };
}
pub fn amount(p: *const Self, c: *const Console) usize {
    return p.range(c).tracks();
}
pub fn required(p: *const Self, c: *const Console) usize {
    return p.range(c).last;
}
pub fn add(p: *const Self, c: *const Console, s: *Session) !usize {
    return p.range(c).add(s);
}

fn pairAt(p: *const Self, out: Playback, cue: bool) u8 {
    const highest = out.pairs - 1;
    const fallback = if (cue) highest -| 1 else highest;
    return @min(highest, p.draft[@intFromBool(cue)] orelse fallback);
}

pub fn press(p: *Self, c: *Console, ui: *Ui, s: *Session, act: Action) void {
    switch (act) {
        .stereo => |on| {
            p.stereo = on;
            if (on) {
                if (p.first % 2 == 0) p.first -= 1;
                if (p.last % 2 == 1) p.last += 1;
            }
        },
        .all => |n| {
            if (n == 0 or n > 48 or (p.stereo and n % 2 != 0)) return;
            c.layout = 3;
            p.first = 1;
            p.last = n;
        },
        .endpoint => |move| {
            if (c.layout != 3) return;
            const gap: u8 = @intFromBool(p.stereo);
            const delta: i16 = if (p.stereo and @abs(move.by) == 1) @as(i16, move.by) * 2 else move.by;
            if (move.end) {
                p.last = @intCast(std.math.clamp(@as(i16, p.last) + delta, p.first + gap, 48));
            } else {
                p.first = @intCast(std.math.clamp(@as(i16, p.first) + delta, 1, p.last - gap));
            }
        },
        .step => |move| {
            const out = Playback.get(ui.interface orelse return) orelse return;
            const pair = p.pairAt(out, move.cue);
            p.draft[@intFromBool(move.cue)] = @intCast(@mod(@as(i16, pair) + move.by, out.pairs));
        },
        .assign => |request| {
            if (!Console.canChange(ui, s)) return c.say("Stop playback and recording and unlock the project before changing outputs.", .{});
            const a = ui.interface orelse return;
            const out = Playback.get(a) orelse return c.say("Select the WING output again before changing playback.", .{});
            if (!std.meta.eql(request.out, out) or p.pairAt(out, request.cue) != request.pair or !out.allowed(a, request.cue, request.pair))
                return c.say("Check available WING outputs, CV reservations and the other playback pair.", .{});
            const old: i32 = if (!request.cue) out.main else if (out.cue == no_cue) -1 else out.cue;
            a.choosePair(request.cue, @as(i32, request.pair) - old);
            const n = 2 * request.pair + 1;
            c.say("DAW {s} now plays to USB {d}/{d}. Check the corresponding return on the WING.", .{ if (request.cue) @as([]const u8, "cue") else "main", n, n + 1 });
        },
    }
}

const ink = 0xe7eced;
const dim = 0x9caebc;
const edge = 0x344653;
const night = 0x11171e;
const surface = 0x19232d;
const teal = 0x66e1c9;
const sky = 0x81bdfb;
const gold = 0xf2bb75;

fn button(c: *Console, g: *Screen, x: i32, y: i32, w: i32, label: []const u8, color: u32, lit: bool, action: ?Action) void {
    c.button(g, x, y, w, label, color, lit, if (action) |a| .{ .usb_audio = a } else null);
}

fn playback(p: *const Self, c: *Console, g: *Screen, a: ?*Interface) void {
    g.rect(44, 318, 479, 1, edge);
    g.text(.small, 44, 331, dim, "DAW OUTPUTS");
    g.text(.small, 190, 331, dim, "CHOOSE USB PAIR");
    const active = if (a) |x| Playback.get(x) else null;
    if (active == null) {
        g.text(.body, 44, 369, ink, "Select the WING playback device above.");
        g.text(.body, 44, 399, dim, "Set USB AUDIO on the desk for up to 48 channels.");
    } else {
        const out = active.?;
        var b: [40]u8 = undefined;
        for ([_]bool{ false, true }, [_]i32{ 350, 392 }) |cue, y| {
            const current = out.actual(cue);
            const pair = p.pairAt(out, cue);
            const n = pair * 2 + 1;
            const active_color: u32 = if (cue) gold else sky;
            const in_use = pair == current;
            const busy = pair == out.actual(!cue);
            const role: []const u8 = if (cue) "CUE" else "MAIN";
            g.text(.body, 44, y + 9, active_color, if (current == no_cue) "CUE   Main" else fmt(&b, "{s}   {d}/{d}", .{ role, 2 * current + 1, 2 * current + 2 }));
            for ([_]i8{ -4, -1, 1, 4 }, [_]i32{ 171, 211, 321, 361 }, [_][]const u8{ "-4", "-", "+", "+4" }) |by, x, text| {
                const enabled = out.pairs > @abs(by);
                button(c, g, x, y, 36, text, active_color, false, if (enabled) .{ .step = .{ .cue = cue, .by = by } } else null);
            }
            g.center(.body, 284, y + 16, ink, fmt(&b, "{d}/{d}", .{ n, n + 1 }), 0);
            const allowed = out.allowed(a.?, cue, pair);
            const label = if (busy) @as([]const u8, "PAIR BUSY") else if (in_use) "SELECTED" else if (!allowed) "CHECK CV" else if (cue) "USE CUE" else "USE MAIN";
            button(c, g, 407, y, 116, label, active_color, false, if (!in_use and allowed) .{ .assign = .{ .out = out, .cue = cue, .pair = pair } } else null);
        }
    }
    g.text(.small, 44, 445, gold, "Lower the desk return first. Keep USB playback out of recording sends.");
}

fn endpoints(p: *const Self, c: *Console, g: *Screen) void {
    var b: [8]u8 = undefined;
    for ([_]bool{ false, true }, [_]i32{ 578, 833 }) |end, x| {
        const current = if (end) p.last else p.first;
        const delta: u8 = @intFromBool(p.stereo);
        const lo = if (end) p.first + delta else 1;
        const hi = if (end) 48 else p.last - delta;
        g.text(.small, x, 289, dim, if (end) "LAST USB INPUT" else "FIRST USB INPUT");
        g.center(.body, x + 121, 324, ink, fmt(&b, "{d}", .{current}), 0);
        for ([_]i8{ -8, -1, 1, 8 }, [_]i32{ 0, 47, 152, 199 }, [_][]const u8{ "-8", "-", "+", "+8" }) |by, dx, label| {
            const enabled = if (by < 0) current > lo else current < hi;
            button(c, g, x + dx, 308, 43, label, sky, false, if (enabled) .{ .endpoint = .{ .end = end, .by = by } } else null);
        }
    }
}
pub fn draw(p: *const Self, c: *Console, g: *Screen, ui: *Ui, s: *Session, selected: ?*const Interface.Device) void {
    p.playback(c, g, ui.interface);
    var b: [100]u8 = undefined;
    const have: u8 = if (selected) |d| @intCast(@min(48, s.inputs, d.ins)) else 0;
    const n = p.amount(c);
    const r = p.range(c);
    const ready = n > 0 and r.last <= have;
    g.rect(558, 147, 538, 327, surface);
    g.rect(578, 166, 28, 21, teal);
    g.center(.small, 592, 176, night, "02", 0);
    g.spaced(.body, 618, 169, ink, "CREATE INPUT TRACKS", 1);
    g.text(.small, 925, 171, if (ready) teal else gold, fmt(&b, "{d} USB INPUTS", .{have}));
    for ([_][]const u8{ "1-24", "1-48", "BANK OF 8", "RANGE" }, 0..) |label, i| {
        c.button(g, 578 + @as(i32, @intCast(i)) * 126, 201, 120, label, teal, c.layout == i, .{ .layout = @intCast(i) });
    }
    button(c, g, 578, 244, 120, "MONO", sky, !p.stereo, .{ .stereo = false });
    button(c, g, 704, 244, 120, "STEREO", sky, p.stereo, .{ .stereo = true });
    button(c, g, 830, 244, 246, "ALL AVAILABLE INPUTS", dim, false, if (have > 0 and (!p.stereo or have % 2 == 0)) .{ .all = have } else null);
    switch (c.layout) {
        2 => c.banks(g, 578, 306, 78, 6),
        3 => p.endpoints(c, g),
        else => {
            g.text(.body, 578, 299, ink, "USB numbers follow the WING output patch.");
            g.text(.small, 578, 323, dim, "Use RANGE for individual inputs or adjacent stereo pairs.");
        },
    }
    g.rect(578, 357, 498, 1, edge);
    const mode: []const u8 = if (p.stereo) "stereo" else "mono";
    g.text(.body, 578, 376, if (ready) teal else gold, if (selected == null) "Choose the WING as the recording input." else if (!ready) fmt(&b, "USB {d}-{d} needs {d} inputs. Only {d} available.", .{ r.first, r.last, r.last, have }) else fmt(&b, "USB {d}-{d}    /    {d} {s} track{s}", .{ r.first, r.last, n, mode, if (n == 1) @as([]const u8, "") else "s" }));
    g.text(.small, 578, 417, dim, "NEW TRACKS ARE UNARMED");
    g.text(.small, 578, 436, dim, "INPUT MONITORING OFF");
    c.button(g, 819, 414, 257, fmt(&b, "ADD {d} AUDIO TRACK{s}", .{ n, if (n == 1) @as([]const u8, "") else "S" }), teal, ready, if (ready) .{ .tracks = selected.?.id } else null);
}

const Test = @import("tests.zig").Test;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;

fn click(c: *Console, t: Test, target: @FieldType(@TypeOf(c.hits[0]), "action")) !void {
    c.draw(&t.ui.screen, t.ui, t.s, false);
    for (c.hits[0..c.count]) |hit| if (std.meta.eql(hit.action, target)) {
        c.down(t.ui, t.s, hit.at.x + @divTrunc(hit.at.w, 2), hit.at.y + @divTrunc(hit.at.h, 2), false);
        return;
    };
    return error.NoButton;
}

test "WING USB audio range, full-width pairs and playback apply only to a live matching interface" {
    const alloc = std.testing.allocator;
    const Fake = Interface.Fake;
    const t = try Test.init();
    defer t.deinit();
    t.ui.screen.resize(Console.width, Console.height);
    try expect(t.ui.screen.ensure());
    const audio = try @import("../audio.zig").create(alloc, 48000);
    defer audio.destroy(alloc);
    const mic = try @import("../input.zig").create(alloc, 48000);
    defer mic.destroy(alloc);
    Fake.reset();
    defer Fake.reset();
    Fake.there[2] = Fake.device(3, "WING", 48, 48);
    var a = Interface{ .audio = audio, .system = Fake.system, .input = mic };
    defer a.close();
    t.ui.interface = &a;
    t.ui.input = mic;
    defer {
        t.ui.interface = null;
        t.ui.input = null;
    }
    _ = a.look();
    var c = Console{};
    c.init(t.ui);
    defer c.close(t.ui);
    try click(&c, t, .{ .device = .{ .side = .in, .id = 3 } });
    try click(&c, t, .{ .device = .{ .side = .out, .id = 3 } });
    try std.testing.expectError(error.NoButton, click(&c, t, .{ .tracks = 3 }));
    mic.found = .{ .device = 3, .rate = 48000, .count = 48, .same = true, .converters = 0 };
    t.s.inputs = mic.channels();
    try click(&c, t, .{ .usb_audio = .{ .stereo = true } });
    try click(&c, t, .{ .usb_audio = .{ .all = 48 } });
    const p = &c.usb_audio;
    try equal(24, p.amount(&c));
    try equal(48, p.required(&c));
    try click(&c, t, .{ .usb_audio = .{ .endpoint = .{ .end = false, .by = 8 } } });
    try click(&c, t, .{ .usb_audio = .{ .endpoint = .{ .end = true, .by = -1 } } });
    try equal(19, p.amount(&c));
    try equal(46, p.required(&c));
    const before = t.s.strips.items.len;
    try click(&c, t, .{ .tracks = 3 });
    try equal(before + 19, t.s.strips.items.len);
    try std.testing.expectEqualStrings("WING USB 09/10", t.s.strips.items[t.s.open.strip].name.text());
    try std.testing.expectEqualStrings("WING USB 45/46", t.s.strips.items[t.s.open.strip + 18].name.text());

    const initial = Playback.get(&a).?;
    try equal(0, initial.main);
    try equal(no_cue, initial.cue);
    try click(&c, t, .{ .usb_audio = .{ .step = .{ .cue = true, .by = 1 } } });
    try equal(no_cue, a.wish.cue);
    const main = Action{ .assign = .{ .out = initial, .cue = false, .pair = 23 } };
    const stale = Action{ .assign = .{ .out = initial, .cue = true, .pair = 23 } };
    t.ui.view_locked = true;
    try click(&c, t, .{ .usb_audio = main });
    try equal(0, a.wish.main);
    t.ui.view_locked = false;
    audio.cv.reserved.store(@as(u64, 1) << 46, .release);
    try std.testing.expectError(error.NoButton, click(&c, t, .{ .usb_audio = main }));
    audio.cv.reserved.store(0, .release);
    try click(&c, t, .{ .usb_audio = main });
    try equal(23, a.wish.main);
    try equal(23, audio.main.load(.monotonic));
    p.press(&c, t.ui, t.s, stale);
    try equal(no_cue, a.wish.cue);
    try click(&c, t, .{ .usb_audio = .{ .step = .{ .cue = true, .by = -1 } } });
    const cue = Action{ .assign = .{ .out = Playback.get(&a).?, .cue = true, .pair = 22 } };
    try click(&c, t, .{ .usb_audio = cue });
    try equal(22, a.wish.cue);
    try equal(23, a.wish.main);

    // No WING-specific output control can reassign the fallback speakers.
    Fake.count = 2;
    _ = a.look();
    try expect(Playback.get(&a) == null);
    p.press(&c, t.ui, t.s, main);
    try equal(22, a.wish.cue);
    try equal(23, a.wish.main);
}

test "WING USB audio 2x2 selects one stereo pair and never invents another output" {
    const t = try Test.init();
    defer t.deinit();
    var c = Console{};
    const p = &c.usb_audio;
    p.press(&c, t.ui, t.s, .{ .all = 2 });
    try equal(2, p.amount(&c));
    p.press(&c, t.ui, t.s, .{ .stereo = true });
    try equal(1, p.amount(&c));
    try equal(2, p.required(&c));
    const out = Playback{ .id = 1, .pairs = 1, .main = 23, .cue = 22 };
    try equal(0, out.actual(false));
    try equal(no_cue, out.actual(true));
    try equal(0, p.pairAt(out, false));
    try equal(0, p.pairAt(out, true));
}
