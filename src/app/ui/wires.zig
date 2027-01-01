//! The audio interface: which one plays and listens, how fast, and which track has which
//! of its channels. Every row is a track and every column a pair of jacks.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Layers = @import("../layers.zig");
const Interface = @import("../interface.zig");
const Recorder = @import("../recorder.zig");
const Outlets = @import("../outlets.zig");
const Module = @import("../../rack/module.zig");
const Live = Module.Plugin.Live;
const Engine = @import("../../rack/engine.zig");
const Screen = @import("../screen.zig");
const sig = @import("../../rack/signal.zig");
const panel = @import("panel.zig");
const voltage = @import("cv_panel.zig");
const grid = @import("grid.zig");
const style = @import("style.zig");
const Area = style.Area;
const Wires = @This();
extern fn clock_gettime_nsec_np(clock: c_int) u64;
const Stats = struct {
    worst: u32 = 0,
    late: u64 = 0,
    excess: u32 = 0,
    streak: u32 = 0,
    midi: u32 = 0,
    bad: u32 = 0,
    tiny: u32 = 0,
};

const top = 26;
const left = 404;
const names_w = 116;
const cell = 46;
const line = 22;
const head = 28;

pub const Press = union(enum) {
    device: struct { side: Interface.Side, by: i32 },
    rate: i32,
    frames: i32,
    main: i32,
    cue: i32,
    /// The song takes on the rate of the device.
    pace,
    /// Nothing is missing so far.
    calm,
    /// Plug-ins in processes of their own, or in this one.
    part,
    side: Interface.Side,
    cv_panel,
    cv_tune: bool,
    cv_bus: u3,
    cv: Interface.Cv.Action,
    /// From the mixer to here.
    show,
    /// A track goes to a pair, or to where it belongs.
    out: struct { strip: usize, pair: ?u8 },
    /// A channel for an audio track, or none any more.
    in: struct { strip: usize, channel: u8 },
};
pub fn hint(ui: *const Ui) []const u8 {
    if (ui.wires.cv_panel and ui.wires.cv_tune) return "Use a named line input for CV In. To tune, send the bus to a 1 V/oct oscillator and return its steady tone at line level.";
    if (ui.wires.cv_panel) return "Match a CV Out bus to a spare line output. Enter meter readings in mV and set limits before arming. ALL OFF stops every bus.";
    return "Click where a track and a pair of outputs meet, and it goes there instead of the master. IN selects recording inputs. CV opens voltage setup.";
}

side: Interface.Side = .out,
cv_panel: bool = false,
cv_tune: bool = false,
cv_bus: u3 = 0,
/// How far the table is scrolled.
under: i32 = 0,
beside: i32 = 0,
drops: u32 = 0,
stats: Stats = .{},
/// What the channels that come in were at last, for the lamps.
loud: [sig.inputs]f32 = @splat(0),
said: [200]u8 = undefined,

pub fn inSight(ui: *const Ui) bool {
    if (ui.preferences.current) |page| return page == .audio;
    // Settings covers the underlying workspace. Only the inline audio tab
    // disappears behind a Stage or Set List view.
    return ui.low and ui.tab == .audio and !ui.stage.on and !ui.set_list.on;
}
pub fn tick(ui: *Ui, s: *Session) bool {
    const x = ui.interface orelse {
        const full = s.headroom.full;
        s.headroom = .{};
        if (full and std.mem.eql(u8, ui.status, Ui.busy_message)) ui.status = "";
        return full;
    };
    const w = &ui.wires;
    var changed = false;
    if (x.cv.probe != null or x.cv.tuning != null) {
        const hidden = !inSight(ui) or !w.cv_panel;
        const moved = if (x.cv.tuning) |bus| !w.cv_tune or bus != w.cv_bus else w.cv_tune;
        if (hidden or moved or s.engine.playing.load(.acquire) or s.recording()) {
            _ = x.cvAction(s, .clear);
            ui.status = "CV calibration stopped. All CV outputs off.";
            changed = true;
        }
    }
    const was = .{ x.misses(.out), x.state };
    const testing = x.cv.probe != null;
    const tuning = x.cv.tuning != null;
    const verified = x.cv.confirmed;
    if (x.tick()) {
        changed = true;
        if (!std.meta.eql(was, .{ x.misses(.out), x.state })) {
            tell(ui, x);
        } else if (verified and !x.cv.confirmed) {
            ui.status = "CV off. Check the interface, routing and sample rate, then verify the outputs again.";
        } else if (testing and x.cv.probe == null) {
            ui.status = "CV test ended. Enter the signed meter reading in mV.";
        } else if (tuning and x.cv.tuning == null) {
            ui.status = if (x.cv.result != null) "Sweep complete. Review the pitch correction before applying it." else "Sweep ended. Check IN + TUNE before trying again.";
        }
    }
    const drops = x.audio.drops.load(.monotonic);
    if (drops != w.drops) changed = changed or inSight(ui);
    w.drops = drops;
    // Keep the per-callback total out of the repaint check.
    const timing = x.audio.deadlines();
    const work = if (x.state == .open) timing.work else null;
    const seconds = if (Layers.glass) |*gpu| gpu.gpu_seconds else null;
    const blocked = s.headroom.full;
    if (s.headroom.sample(clock_gettime_nsec_np(8), work, seconds)) {
        if (blocked != s.headroom.full or inSight(ui)) changed = true;
        if (blocked and !s.headroom.full and std.mem.eql(u8, ui.status, Ui.busy_message)) ui.status = "Load recovered. Tracks can be added again.";
    }
    const next_stats = Stats{
        .worst = timing.worst_us,
        .late = timing.overruns,
        .excess = timing.worst_late_us,
        .streak = timing.longest_streak,
        .midi = s.engine.midiDrops(),
        .bad = x.audio.invalid.load(.monotonic),
        .tiny = x.audio.subnormal.load(.monotonic),
    };
    if (!std.meta.eql(w.stats, next_stats)) changed = changed or inSight(ui);
    w.stats = next_stats;
    if (s.engine.inlet) |i| for (&w.loud, &i.levels, 1..) |*to, *level, ch| {
        const now: f32 = @bitCast(level.swap(0, .monotonic));
        const next = @max(now, to.* * 0.85);
        if (ui.preferences.current == .sh4d and ch <= 12 and @abs(next - to.*) > 0.001) changed = true;
        if (inSight(ui)) {
            if (!w.cv_panel and w.side == .in and (next > 0.01) != (to.* > 0.01)) changed = true;
            if (w.cv_panel and w.cv_tune and x.cv.receiving and ch == x.cv.input and voltage.signal(next) != voltage.signal(to.*)) changed = true;
        }
        to.* = next;
    };
    return changed;
}
/// What has become of the device that plays.
fn tell(ui: *Ui, x: *const Interface) void {
    const buf = &ui.wires.said;
    ui.status = switch (x.state) {
        .missing => "There is no audio output. Connect one, or choose one in the AUDIO tab.",
        .broken => "The audio output does not work. Another program may have it to itself. It is tried again in a moment.",
        .turning => "",
        .open => if (x.misses(.out)) std.fmt.bufPrint(buf, "{s} is not there. {s} plays until it is back.", .{ x.wish.name[1].text(), x.now.?.name.text() }) catch "" else "",
    };
}
pub fn press(ui: *Ui, s: *Session, what: Press, twice: bool) void {
    const w = &ui.wires;
    if (what != .cv) if (ui.interface) |x| {
        if (x.cv.probe != null or x.cv.tuning != null) _ = x.cvAction(s, .clear);
    };
    switch (what) {
        .cv_panel => w.cv_panel = true,
        .cv_tune => |on| w.cv_tune = on,
        .cv_bus => |bus| w.cv_bus = bus,
        .cv => |action| {
            const x = ui.interface orelse return;
            // A double click on DISARM must not arm the output again.
            if (twice and (action == .arm or action == .tune or action == .receive or action == .forget or (action == .probe and x.cv.probe == null))) return;
            if (x.cv.tuning != null and action != .clear) {
                ui.status = x.cvAction(s, .clear) orelse "";
                return;
            }
            ui.status = x.cvAction(s, action) orelse "";
            if (action == .confirm and x.cv.confirmed and w.cv_tune)
                ui.status = "Verified for this session. Check the oscillator's 1 V/oct input and line-level return before starting.";
        },
        .side => |side| {
            w.cv_panel = false;
            w.side = side;
            w.under = 0;
            w.beside = 0;
        },
        .show => {
            ui.low = true;
            ui.tab = .audio;
            w.cv_panel = false;
            w.side = .out;
        },
        .out => |o| ui.say(Outlets.send(s, o.strip, if (o.pair != null and std.meta.eql(Outlets.goal(s, o.strip), .{ .pair = o.pair.? })) null else o.pair)),
        .in => |c| {
            ui.say(Recorder.setSource(s, c.strip, turned(Recorder.source(s, c.strip), c.channel)));
            if (Recorder.source(s, c.strip) == .input) ui.status = "MONITOR lets you hear it. Auto does so while the track is armed. Without headphones it may howl.";
        },
        else => {
            const x = ui.interface orelse return;
            switch (what) {
                .device => |d| {
                    // A take would end in the middle, or go on with another sound.
                    if (s.recording()) return ui.say(error.Recording);
                    x.choose(d.side, d.by);
                    if (d.side == .out) tell(ui, x);
                },
                .rate => |by| if (s.recording()) ui.say(error.Recording) else x.chooseRate(by),
                .frames => |by| if (s.recording()) ui.say(error.Recording) else x.chooseFrames(by),
                .main => |by| x.choosePair(false, by),
                .cue => |by| x.choosePair(true, by),
                .calm => {
                    x.audio.clearStats();
                    s.engine.clearMidiDrops();
                    ui.wires.drops = 0;
                    ui.wires.stats = .{};
                    ui.status = "Cleared audio and MIDI performance counters.";
                },
                .part => {
                    x.choosePart();
                    ui.status = if (Live.setup != null) "Plug-ins that are loaded from now on run in a process of their own, a little later. Open the song again to move those that are here." else "Plug-ins that are loaded from now on run inside Symbiosis. Open the song again to move those that are here.";
                },
                .pace => if (s.recording()) ui.say(error.Recording) else {
                    ui.wants = .pace;
                },
                else => unreachable,
            }
        },
    }
}
/// What a track records after a click on a channel. Two that belong together become a
/// pair, and a click on one of a pair leaves the other.
pub fn turned(now: Recorder.Source, channel: u8) Recorder.Source {
    const mate = channel ^ 1;
    if (now == .input) {
        const a, const b = Module.wayOf(now.input);
        if (a == b and a == channel) return .none;
        if (a == b and a == mate) return .{ .input = Module.wayFor(@min(channel, mate), @max(channel, mate)) };
        if (a != b and (channel == a or channel == b)) return .{ .input = Module.wayFor(mate, mate) };
    }
    return .{ .input = Module.wayFor(channel, channel) };
}
pub fn wheel(ui: *Ui, dx: i32, dy: i32) void {
    if (ui.wires.cv_panel) return;
    ui.wires.beside += dx;
    ui.wires.under += dy;
}

pub fn draw(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    const d = ui.setupArea();
    const a = Area{ .x = d.x, .y = d.y + top, .w = d.w, .h = d.h - top };
    g.rect(a.x, a.y, a.w, a.h, style.deep);
    const right = Area{ .x = a.x + left, .y = a.y, .w = a.w - left, .h = a.h };
    g.rect(a.x + left - 6, a.y, 1, a.h, style.edge);
    for ([_]Interface.Side{ .out, .in }, [_][]const u8{ "OUT", "IN" }, 0..) |side, name, k| ui.small(right.x + 4 + @as(i32, @intCast(k)) * 36, a.y + 5, 32, 18, name, style.audio, !ui.wires.cv_panel and ui.wires.side == side, .{ .wire = .{ .side = side } });
    const active = if (ui.interface) |x| x.cv.armed != 0 or x.cv.probe != null or x.cv.tuning != null else false;
    ui.small(right.x + 76, a.y + 5, 32, 18, "CV", if (active) style.red else style.cv, ui.wires.cv_panel or active, .{ .wire = .cv_panel });
    if (ui.wires.cv_panel) {
        if (ui.interface) |x| output(ui, x, a.x + 8, a.y + 4, 234);
        return voltage.draw(ui, s, a, right);
    }
    ui.within(.{ .x = a.x, .y = a.y, .w = left - 8, .h = a.h });
    if (ui.interface) |x| choices(ui, x, a.x + 8, a.y + 4) else g.text(.body, a.x + 16, a.y + 14, style.dim, "No audio interface is open.");
    ui.whole();
    performance(ui, s, right);
    table(ui, s, .{ .x = right.x, .y = right.y + 25, .w = right.w, .h = right.h - 25 });
}

fn performance(ui: *Ui, s: *const Session, a: Area) void {
    const room = &s.headroom;
    const g = &ui.screen;
    const start = a.x + names_w;
    const right = a.x + a.w - 8;
    const stride = @min(123, @divTrunc(right - start - 131, 3));
    const y = a.y + 7;
    var buf: [48]u8 = undefined;
    for ([_]?u16{ room.rt, room.cpu, room.gpu }, [_][]const u8{ "AUDIO", "CPU", "APP GPU" }, 0..) |value, title, index| {
        const x = start + stride * @as(i32, @intCast(index));
        const n = value orelse 0;
        const ink: u32 = if (value == null) style.dim else if (index == 2 and n >= 750) style.cv else if (n >= 950) style.red else if (n >= 800) style.cv else style.teal;
        const label = if (value == null) style.print(&buf, "{s} —", .{title}) else style.print(&buf, "{s} {d}.{d}%", .{ title, n / 10, n % 10 });
        g.text(.small, x, y, ink, label);
        g.rect(x, y + 15, stride - 10, 2, style.edge);
        g.rect(x, y + 15, @divTrunc((stride - 10) * @as(i32, @min(1000, n)), 1000), 2, ink);
    }
    const label = if (room.full) "NEW TRACKS PAUSED" else style.print(&buf, "TRACKS {d}/{d}", .{ s.strips.items.len, Session.max_strips });
    g.text(.small, start + 3 * stride, y, if (room.full) style.red else style.bright, label);
}
fn option(ui: *Ui, x: i32, y: i32, w: i32, name: []const u8, word: []const u8, ink: u32, comptime make: fn (i32) Press) void {
    panel.pick(ui, x, y, w, name, word, ink);
    const half = @divTrunc(w, 2);
    ui.hit(x, y, half, 42, .{ .wire = make(-1) });
    ui.hit(x + half, y, w - half, 42, .{ .wire = make(1) });
}
fn output(ui: *Ui, x: *const Interface, x0: i32, y0: i32, width: i32) void {
    var buf: [160]u8 = undefined;
    option(ui, x0, y0, width, "PLAYS THROUGH", chosen(x, .out, &buf), if (x.misses(.out) or x.state == .broken or x.state == .missing) style.red else style.bright, struct {
        fn out(by: i32) Press {
            return .{ .device = .{ .side = .out, .by = by } };
        }
    }.out);
}
pub fn listen(ui: *Ui, x: *const Interface, x0: i32, y0: i32, width: i32) void {
    var buf: [160]u8 = undefined;
    option(ui, x0, y0, width, "LISTENS TO", chosen(x, .in, &buf), if (x.misses(.in)) style.red else style.bright, struct {
        fn in(by: i32) Press {
            return .{ .device = .{ .side = .in, .by = by } };
        }
    }.in);
}
fn choices(ui: *Ui, x: *const Interface, x0: i32, y0: i32) void {
    const g = &ui.screen;
    const half = @divTrunc(left - 24, 2);
    var buf: [160]u8 = undefined;
    const make = struct {
        fn rate(by: i32) Press {
            return .{ .rate = by };
        }
        fn frames(by: i32) Press {
            return .{ .frames = by };
        }
        fn main(by: i32) Press {
            return .{ .main = by };
        }
        fn cue(by: i32) Press {
            return .{ .cue = by };
        }
    };
    const w = &x.wish;
    // One that is not there is still remembered.
    output(ui, x, x0, y0, half);
    listen(ui, x, x0 + half, y0, half);
    const now = x.now;
    const rate: f64 = if (now) |d| d.rate else 0;
    option(ui, x0, y0 + 42, half, "RATE", if (w.rate == 0) style.print(&buf, "{d} kHz, as it is", .{rate / 1000}) else style.print(&buf, "{d} kHz", .{@as(f64, @floatFromInt(w.rate)) / 1000}), if (w.rate != 0 and now != null and rate != @as(f64, @floatFromInt(w.rate))) style.red else style.bright, make.rate);
    const frames = if (x.player()) |d| d.frames else 0;
    option(ui, x0 + half, y0 + 42, half, "BUFFER", if (w.frames == 0) style.print(&buf, "{d} frames, as it is", .{frames}) else style.print(&buf, "{d} frames", .{w.frames}), style.bright, make.frames);
    const pairs = x.pairs();
    option(ui, x0, y0 + 84, half, "MASTER ON", Module.pair_names[w.main], if (w.main < pairs) style.bright else style.red, make.main);
    option(ui, x0 + half, y0 + 84, half, "CLICK AND BROWSER ON", if (w.cue == Engine.no_cue) "The master" else Module.pair_names[w.cue], if (w.cue == Engine.no_cue or w.cue < pairs) style.bright else style.red, make.cue);
    const y = y0 + 132;
    const late = if (x.input) |i| i.inlet.delay.load(.monotonic) else 0;
    const all = if (late > 0) late + x.input.?.inlet.converters.load(.monotonic) else 0;
    const ways = if (all > 0) style.print(&buf, "{d:.1} ms to the jacks, {d:.1} ms from in to out", .{ x.delay(), @as(f64, @floatFromInt(all)) / x.audio.rate * 1000 }) else style.print(&buf, "{d:.1} ms to the jacks", .{x.delay()});
    g.text(.small, x0 + 4, y, style.dim, switch (x.state) {
        .missing => "There is no audio output.",
        .broken => "The device does not work. It is tried again in a moment.",
        .turning => "The device takes on another rate.",
        .open => ways,
    });
    if (ui.wires.drops > 0) ui.small(x0 + left - 146, y - 5, 122, 18, style.print(&buf, "{d} DROPOUTS", .{ui.wires.drops}), style.red, false, .{ .wire = .calm });
    const stats = ui.wires.stats;
    const status = style.print(&buf, "MAX {d} us   LATE {d}   MIDI LOST {d}", .{ stats.worst, stats.late, stats.midi });
    ui.small(x0 + 4, y + 37, left - 30, 19, status, if (stats.late > 0 or stats.midi > 0) style.red else style.dim, false, .{ .wire = .calm });
    const wide: i32 = if (x.exe.len > 0) left - 162 else left - 30;
    ui.small(x0 + 4, y + 58, wide, 18, style.print(&buf, "INVALID {d}   TINY {d}     RESET", .{ stats.bad, stats.tiny }), if (stats.bad != 0) style.red else style.dim, false, .{ .wire = .calm });
    if (x.exe.len > 0) ui.small(x0 + 8 + wide, y + 58, left - 34 - wide, 18, if (Live.setup != null) "PLUG-INS APART" else "PLUG-INS INSIDE", style.teal, Live.setup != null, .{ .wire = .part });
    if (now != null and rate != x.audio.rate) {
        g.text(.small, x0 + 4, y + 22, style.cv, style.print(&buf, "The song plays at {d} kHz and is converted.", .{x.audio.rate / 1000}));
        ui.small(x0 + left - 146, y + 17, 122, 18, style.print(&buf, "PLAY IT AT {d}", .{rate / 1000}), style.teal, false, .{ .wire = .pace });
    } else if (stats.late != 0) {
        g.text(.small, x0 + 4, y + 22, style.red, style.print(&buf, "WORST +{d} us    MOST LATE IN A ROW {d}", .{ stats.excess, stats.streak }));
    }
}
fn chosen(x: *const Interface, side: Interface.Side, buf: []u8) []const u8 {
    if (side == .in and x.group != null) return if (x.merged) |*d| d.name.text() else "Reconnect in Studio Consoles";
    const k = @backingInt(side);
    if (x.wish.uid[k].len > 0) return x.wish.name[k].text();
    const d = (if (side == .out) x.player() else x.listener()) orelse return "Nothing";
    return std.fmt.bufPrint(buf, "Mac: {s}", .{d.name.text()}) catch "Mac";
}

/// The rows: every track, or only those that record sounds.
/// The tracks in the table. What sleeps below a frozen track has no sound of its own.
fn rows(s: *const Session, side: Interface.Side, to: *[Session.max_strips]usize) []usize {
    var n: usize = 0;
    for (s.strips.items, 0..) |*x, i| if (x.under == 0 and (side == .out or x.sort() == .audio)) {
        to[n] = i;
        n += 1;
    };
    return to[0..n];
}
/// How many pairs the table shows: those of the device, and whatever is in use beyond.
fn columns(ui: *const Ui, s: *const Session, side: Interface.Side) struct { usize, usize } {
    const there = if (side == .in) (s.inputs + 1) / 2 else if (ui.interface) |x| x.pairs() else 0;
    var most: usize = @min(there, sig.pairs);
    for (0..s.strips.items.len) |i| switch (side) {
        .out => switch (Outlets.goal(s, i)) {
            .pair => |p| most = @max(most, @as(usize, p) + 1),
            else => {},
        },
        .in => switch (Recorder.source(s, i)) {
            .input => |n| most = @max(most, @as(usize, Module.wayOf(n)[0]) / 2 + 1),
            else => {},
        },
    };
    return .{ @min(there, sig.pairs), most };
}
fn table(ui: *Ui, s: *const Session, a: Area) void {
    const g = &ui.screen;
    const w = &ui.wires;
    var room: [Session.max_strips]usize = undefined;
    const all = rows(s, w.side, &room);
    const there, const many = columns(ui, s, w.side);
    // Tracks may also go where they belong. That has a column of its own.
    const first: i32 = if (w.side == .out) cell + 14 else 0;
    const body = Area{ .x = a.x + names_w + first, .y = a.y + head, .w = a.w - names_w - first - 6, .h = a.h - head };
    const long = @as(i32, @intCast(all.len)) * line + 4;
    const wide = @as(i32, @intCast(many)) * cell;
    w.under = std.math.clamp(w.under, 0, @max(0, long - body.h));
    w.beside = std.math.clamp(w.beside, 0, @max(0, wide - body.w));
    if (w.side == .out) g.center(.small, a.x + names_w + @divTrunc(first - 6, 2), a.y + 11, style.dim, "INSIDE", 0);
    var buf: [@import("../../rack/label.zig").room + 8]u8 = undefined;
    ui.within(.{ .x = body.x, .y = a.y, .w = body.w, .h = a.h });
    for (0..many) |p| {
        const x = body.x + @as(i32, @intCast(p)) * cell - w.beside;
        if (x + cell <= body.x or x >= body.x + body.w) continue;
        const cv = w.side == .out and ui.interface != null and ui.interface.?.reserved(p);
        g.center(.small, x + cell / 2, a.y + 11, if (cv) style.cv else if (p < there) style.bright else style.red, Module.pair_names[p], 0);
        if (w.side == .in) for (0..2) |c| {
            const loud = w.loud[2 * p + c];
            g.rect(x + 3 + @as(i32, @intCast(c)) * 21, a.y + 20, 18, 3, if (loud > 0.98) style.red else if (loud > 0.01) style.teal else style.edge);
        };
    }
    ui.whole();
    if (all.len == 0) return g.text(.body, a.x + 12, body.y + 12, style.dim, "Only audio tracks record. + AUDIO in the grid makes one.");
    if (w.side == .in and many == 0) g.text(.body, body.x + 8, body.y + 8, style.dim, "The interface that Symbiosis listens to has no inputs.");
    for (all, 0..) |i, r| {
        const y = body.y + @as(i32, @intCast(r)) * line - w.under;
        if (y + line <= body.y or y >= body.y + body.h) continue;
        const ink = grid.colorAt(s, i);
        ui.within(.{ .x = a.x, .y = body.y, .w = a.w, .h = body.h });
        g.rect(a.x + 4, y, names_w - 8, line - 2, if (i == s.open.strip) style.raised else style.panel);
        g.rect(a.x + 4, y, 3, line - 2, ink);
        g.text(.small, a.x + 12, y + 5, style.bright, style.fit(s.title(i, &buf), style.small(names_w - 22)));
        ui.hit(a.x + 4, y, names_w - 8, line - 2, .{ .header = i });
        const goal: Outlets.Goal = if (w.side == .out) Outlets.goal(s, i) else .none;
        if (w.side == .out) {
            const on = goal == .inside or goal == .several;
            ui.small(a.x + names_w, y, first - 6, line - 2, if (Session.Groups.over(s, i) != null) "GROUP" else "MASTER", if (on) ink else style.dim, on, .{ .wire = .{ .out = .{ .strip = i, .pair = null } } });
        }
        ui.within(.{ .x = body.x, .y = body.y, .w = body.w, .h = body.h });
        const from = if (w.side == .in) Recorder.source(s, i) else .none;
        for (0..many) |p| {
            const x = body.x + @as(i32, @intCast(p)) * cell - w.beside;
            if (x + cell <= body.x or x >= body.x + body.w) continue;
            const good = p < there;
            if (w.side == .out) {
                const on = switch (goal) {
                    .pair => |pair| pair == p,
                    .several => goes(s, i, @intCast(p)),
                    else => false,
                };
                if (ui.interface != null and ui.interface.?.reserved(p) and !on) {
                    g.center(.small, x + cell / 2, y + 9, style.cv, "CV", 0);
                    continue;
                }
                square(g, x + 2, y, cell - 4, on, if (good) ink else style.red);
                ui.hit(x, y, cell, line, .{ .wire = .{ .out = .{ .strip = i, .pair = @intCast(p) } } });
                continue;
            }
            for (0..2) |c| {
                const n: u8 = @intCast(2 * p + c);
                const on = from == .input and blk: {
                    const l, const rr = Module.wayOf(from.input);
                    break :blk n == l or n == rr;
                };
                const at = x + 2 + @as(i32, @intCast(c)) * 21;
                square(g, at, y, 20, on, if (n < s.inputs) ink else style.red);
                if (n < s.inputs or on) ui.hit(at, y, 21, line, .{ .wire = .{ .in = .{ .strip = i, .channel = n } } });
            }
        }
        ui.whole();
    }
    if (wide > body.w) {
        const size = @divTrunc(body.w * body.w, wide);
        g.rect(body.x + @divTrunc((body.w - size) * w.beside, wide - body.w), a.y + a.h - 3, size, 3, style.edge);
    }
    if (long > body.h) {
        const size = @divTrunc(body.h * body.h, long);
        g.rect(a.x + a.w - 5, body.y + @divTrunc((body.h - size) * w.under, long - body.h), 3, size, style.edge);
    }
}
/// One of the pairs that a track goes to, if there are several.
fn goes(s: *const Session, i: usize, pair: u8) bool {
    const from = s.strips.items[i].channel.id;
    return for (s.patch.cables.items) |c| {
        if (c.from != from or c.output != 0) continue;
        const m = s.patch.find(c.to).?;
        if (m.kind == .outward and m.get(0) == pair) break true;
    } else false;
}
fn square(g: *Screen, x: i32, y: i32, w: i32, on: bool, ink: u32) void {
    g.rect(x, y, w, line - 2, if (on) ink else style.panel);
    if (!on) g.rect(x + @divTrunc(w, 2) - 1, y + line / 2 - 2, 3, 3, style.edge);
}
