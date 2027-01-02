//! The MIDI devices: what each of them is there for, and whose clock leads.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const SynQ = @import("../../rack/synq.zig");
const Midi = @import("../midi.zig");
const Remote = @import("../remote.zig");
const Screen = @import("../screen.zig");
const style = @import("style.zig");
const Area = style.Area;
const Ports = @This();

const top = 26;
const synq_h = 34;
const head = 26;
const line = 25;
/// A device, on the side where it speaks or where it listens.
pub const Port = struct { side: Midi.Side, index: u8 };

/// Each lamp is lit for a moment after a message.
lamps: std.enums.EnumArray(Midi.Side, [Midi.most]Lamp) = .initFill(@splat(.{})),
clock: Lamp = .{},
synq: SynqView = .{},
/// How far the list is scrolled.
under: i32 = 0,
const Lamp = struct {
    count: u32 = 0,
    left: u8 = 0,
    /// True if it has to be drawn again.
    fn see(x: *Lamp, count: u32) bool {
        const was = x.left > 0;
        if (count != x.count) x.left = 4 else x.left -|= 1;
        x.count = count;
        return was != (x.left > 0);
    }
};

pub const SynqPress = enum { enable, share, one, two, four, eight };

pub fn synqPress(ui: *Ui, s: *Session, what: SynqPress) void {
    if (!SynQ.available) return;
    const l = &s.engine.synq;
    switch (what) {
        .enable => {
            const on = !l.on();
            s.engine.enableSynq(on) catch {
                ui.status = "Could not switch SynQ. Check local network access in System Settings.";
                return;
            };
            ui.status = if (!on) "Left SynQ." else if (l.share.load(.acquire))
                "SynQ shares tempo, beat and start/stop with others on this network."
            else
                "SynQ shares tempo and beat. Play and stop stay local.";
        },
        .share => {
            const on = !l.share.load(.acquire);
            l.shareTransport(on);
            ui.status = if (on) "With SynQ, players can start and stop each other." else "Play and stop stay local.";
        },
        .one, .two, .four, .eight => {
            l.quantum.store(switch (what) {
                .one => 1,
                .two => 2,
                .four => 4,
                .eight => 8,
                else => unreachable,
            }, .release);
            ui.status = "With others in SynQ, playback lines up with this many beats.";
        },
    }
}

const SynqView = struct {
    on: bool = false,
    share: bool = false,
    beats: u8 = 4,
    peers: u32 = 0,
    waiting: bool = false,
    phase: u16 = 0,
    bpm: u32 = 0,

    fn read(s: *const Session) SynqView {
        const l = &s.engine.synq;
        var v = SynqView{ .on = l.on(), .share = l.share.load(.acquire), .beats = l.quantum.load(.acquire) };
        if (v.on) {
            v.peers = l.peers.load(.acquire);
            v.waiting = l.waiting.load(.acquire);
            v.phase = l.phase.load(.acquire);
            v.bpm = @intFromFloat(@round(s.engine.speed() * 100));
        }
        return v;
    }
};

/// SynQ keeps time while stopped. Outside the MIDI panel a change matters
/// only once it moves the 32-point phase strip under the transport button.
pub fn synqTick(ui: *Ui, s: *const Session) bool {
    if (!SynQ.available) return false;
    var view = SynqView.read(s);
    if ((if (ui.preferences.current) |page| page != .midi else !ui.low or ui.tab != .midi) or ui.maker.open) view.phase = view.phase * 32 / 1000;
    if (std.meta.eql(ui.ports.synq, view)) return false;
    ui.ports.synq = view;
    return true;
}

fn drawSynq(ui: *Ui, s: *const Session, a: Area) void {
    ui.within(a);
    defer ui.whole();
    const g = &ui.screen;
    const y = a.y + 6;
    g.rect(a.x, a.y, a.w, a.h, style.panel);
    g.rect(a.x, a.y + a.h - 1, a.w, 1, style.edge);
    if (!SynQ.available) {
        g.text(.small, a.x + 16, y + 5, style.dim, "This build has no SynQ.");
        return;
    }
    const v = SynqView.read(s);
    ui.small(a.x + 16, y, 106, 22, "SYNQ", style.teal, v.on, .{ .synq = .enable });
    ui.small(a.x + 130, y, 126, 22, "SYNC START/STOP", style.cv, v.share, .{ .synq = .share });
    g.text(.small, a.x + 278, y + 5, style.dim, "CYCLE");
    var buf: [64]u8 = undefined;
    for ([_]SynqPress{ .one, .two, .four, .eight }, [_]u8{ 1, 2, 4, 8 }, 0..) |what, beats, i| {
        ui.small(a.x + 322 + @as(i32, @intCast(i)) * 34, y, 30, 22, style.print(&buf, "{d}", .{beats}), style.audio, v.beats == beats, .{ .synq = what });
    }
    g.text(.small, a.x + 463, y + 5, style.dim, "BEATS");
    const left = a.x + 522;
    if (!v.on) {
        const hint = "Disabled. Turn on to share tempo and beat on your local network.";
        g.text(.small, left, y + 5, style.dim, style.fit(hint, style.small(a.w - 538)));
        return;
    }
    const peers = if (v.peers == 0) "NO PEERS" else if (v.peers == 1) "1 PEER" else style.print(&buf, "{d} PEERS", .{v.peers});
    g.text(.small, left, y + 5, style.teal, "Enabled");
    g.text(.small, left + 52, y + 5, if (v.peers == 0) style.dim else style.teal, peers);
    g.text(.small, left + 114, y + 5, style.bright, style.print(&buf, "{d:.2} BPM", .{@as(f64, @floatFromInt(v.bpm)) / 100}));
    if (v.waiting) g.text(.small, left + 201, y + 5, style.cv, "WAITING");
    const start = left + 262;
    const width = @min(320, a.x + a.w - 16 - start);
    if (width <= 3 * @as(i32, v.beats) or v.beats == 0) return;
    const step = @divTrunc(width, v.beats);
    const end = @divTrunc(@as(i32, v.phase) * v.beats * step, 1000);
    for (0..v.beats) |i| {
        const offset = @as(i32, @intCast(i)) * step;
        g.rect(start + offset, y + 7, step - 3, 8, style.edge);
        g.rect(start + offset, y + 7, std.math.clamp(end - offset, 0, step - 3), 8, if (v.waiting) style.cv else style.teal);
    }
}

pub fn tick(ui: *Ui, m: *const Midi) bool {
    var changed = ui.ports.clock.see(m.ticks.load(.monotonic));
    for (std.enums.values(Midi.Side)) |side| for (ui.ports.lamps.getPtr(side), 0..) |*x, i| {
        if (x.see(m.seen(side, i))) changed = true;
    };
    return changed;
}
/// Something comes in or goes out.
pub fn lit(ui: *const Ui, side: Midi.Side) bool {
    for (ui.ports.lamps.getPtrConst(side)) |*x| if (x.left > 0) return true;
    return false;
}
/// The device whose clock comes in, if there is one.
pub fn leader(ui: *const Ui) ?u8 {
    const m = ui.midi orelse return null;
    const i = m.lead.load(.monotonic);
    return if (i == Midi.nobody or ui.ports.clock.left == 0) null else i;
}
pub fn dot(g: *Screen, x: i32, y: i32, on: bool, color: u32) void {
    g.disc(@floatFromInt(x * 2), @floatFromInt(y * 2), 6, if (on) color else style.edge, 1);
}

/// What a device is there for, by the side it is on.
fn word(side: Midi.Side, what: Midi.What) []const u8 {
    return switch (what) {
        .notes => "NOTES",
        .sync => if (side == .in) "SYNC" else "CLOCK",
        .remote => if (side == .in) "MAP" else "LIGHTS",
        .code => "MTC",
    };
}
pub fn draw(ui: *Ui, session: *const Session) void {
    if (ui.discovery.open and ui.midi != null) return Ui.Discovery.draw(ui, session);
    if (ui.nearby.open) return Ui.Nearby.draw(ui);
    const g = &ui.screen;
    const d = ui.setupArea();
    drawSynq(ui, session, .{ .x = d.x, .y = d.y + top, .w = d.w, .h = synq_h });
    const a = Area{ .x = d.x, .y = d.y + top + synq_h, .w = d.w, .h = d.h - top - synq_h };
    g.rect(a.x, a.y, a.w, a.h, style.deep);
    const m = ui.midi orelse return g.center(.body, a.x + @divTrunc(a.w, 2), a.y + @divTrunc(a.h, 2), style.dim, "macOS gives no access to MIDI devices.", 0);
    const list = Area{ .x = a.x, .y = a.y + head, .w = a.w, .h = a.h - head };
    const w = @divTrunc(a.w - 48, 2);
    var tall: i32 = 0;
    for (std.enums.values(Midi.Side)) |side| {
        var n: i32 = 0;
        for (m.slots.getPtr(side).slice()) |*s| n += @intFromBool(s.endpoint != 0);
        tall = @max(tall, n * line);
    }
    ui.ports.under = std.math.clamp(ui.ports.under, 0, @max(0, tall - list.h + 4));
    for (std.enums.values(Midi.Side), 0..) |side, k| {
        const x = a.x + 16 + @as(i32, @intCast(k)) * (w + 16);
        g.text(.small, x + 22, a.y + 9, style.dim, if (side == .in) "FROM THESE DEVICES" else "TO THESE DEVICES");
        if (side == .in) ui.small(x + 150, a.y + 3, 92, 20, "MIDI LEARN", style.teal, false, .{ .discover = .{ .open = null } }) else ui.small(x + 150, a.y + 3, 92, 20, "NEARBY", style.audio, false, .{ .nearby = .open });
        g.text(.small, x + w - 52, a.y + 9, style.dim, "LATER BY");
        ui.within(list);
        defer ui.whole();
        var y = list.y - ui.ports.under;
        for (m.slots.getPtr(side).slice(), 0..) |*s, i| if (s.endpoint != 0) {
            row(ui, m, .{ .side = side, .index = @intCast(i) }, x, y, w);
            y += line;
        };
        if (y == list.y + line - ui.ports.under or y == list.y) g.text(.small, x + 22, y + 8, style.dim, if (side == .in) "Plug in a keyboard or a controller. It plays the open track at once." else "What is plugged in here can play along, follow the song and show its lamps.");
    }
    if (tall > list.h) {
        const long = @divTrunc(list.h * list.h, tall);
        g.rect(a.x + a.w - 5, list.y + @divTrunc((list.h - long) * ui.ports.under, tall - list.h + 4), 3, long, style.edge);
    }
}
fn row(ui: *Ui, m: *const Midi, p: Port, x: i32, y: i32, w: i32) void {
    const g = &ui.screen;
    const s = &m.slots.getPtrConst(p.side).items[p.index];
    g.rect(x, y, w, line - 3, style.panel);
    dot(g, x + 11, y + 11, ui.ports.lamps.getPtrConst(p.side)[p.index].left > 0, style.teal);
    var at = x + w - 58;
    var buf: [16]u8 = undefined;
    const held = ui.drag == .knob and ui.drag.knob.what == .offset and std.meta.eql(ui.drag.knob.what.offset, p);
    g.rect(at, y + 2, 56, line - 7, style.deep);
    g.center(.small, at + 28, y + 11, if (held) 0xffffff else if (s.offset == 0) style.dim else style.bright, style.print(&buf, "{d} ms", .{s.offset}), 0);
    ui.hit(at, y, 58, line - 3, .{ .offset = p });
    // Time code is sent by a switch of its own, and heard by the one for the clock.
    var i: usize = if (p.side == .out) 4 else 3;
    while (i > 0) {
        i -= 1;
        const what: Midi.What = @fromBackingInt(@intCast(i));
        const on, const color: u32 = switch (what) {
            .notes => .{ s.use.notes, style.teal },
            .sync => .{ s.use.sync, style.cv },
            .remote => .{ s.use.remote, style.audio },
            .code => .{ s.use.code, style.cv },
        };
        // The one who leads says so.
        const leads = what == .sync and p.side == .in and leader(ui) == p.index;
        // A Hardware Synth has it to itself.
        const taken = what == .notes and p.side == .out and m.takes(p.index);
        at -= 52;
        ui.small(at, y + 2, 48, line - 7, if (leads) "LEADS" else if (taken) "SYNTH" else word(p.side, what), if (taken) style.audio else if (on) color else style.dim, on or taken, .{ .use = .{ .port = p, .what = what } });
    }
    if (p.side == .in and p.index != Midi.own) {
        // Which control surface it is, if it is one.
        const e = Ui.Surfaces.entryOf(&ui.surfaces, s);
        at -= 126;
        if (Ui.Surfaces.xlTemplate(ui, p.index)) |t| {
            ui.small(at, y + 2, 26, line - 7, "XL", style.lanes[2], true, .{ .maker = .{ .open = p.index } });
            ui.small(at + 29, y + 2, 42, line - 7, "A MIX", style.teal, t == 8, .{ .maker = .{ .xl = .{ .port = p.index, .template = 8 } } });
            ui.small(at + 74, y + 2, 48, line - 7, "B DEV", style.audio, t == 0, .{ .maker = .{ .xl = .{ .port = p.index, .template = 0 } } });
        } else if (e == null and @import("../sh4d.zig").main(s.name.text())) {
            ui.small(at, y + 2, 77, line - 7, "SH-4d", style.teal, false, .{ .preferences = .{ .page = .sh4d } });
            ui.small(at + 81, y + 2, 41, line - 7, "EDIT", style.dim, false, .{ .maker = .{ .open = p.index } });
        } else ui.small(at, y + 2, 122, line - 7, if (e) |k| style.fit(k.model.name.text(), 19) else "SURFACE", if (e != null) style.lanes[2] else style.dim, e != null and s.use.remote, .{ .maker = .{ .open = p.index } });
    }
    const can_learn = p.side == .in and p.index != Midi.own;
    g.text(.body, x + 22, y + 4, if (can_learn) style.teal else style.bright, style.fit(s.name.text(), style.body(at - x - 28)));
    if (can_learn and at > x + 22) ui.hit(x, y, at - x, line - 3, .{ .discover = .{ .open = p.index } });
}
/// How a knob takes over what stands elsewhere, beside the title.
pub fn takeover(ui: *Ui) void {
    const m = ui.midi orelse return;
    const d = ui.setupArea();
    var x = d.x + d.w - @as(i32, if (ui.preferences.current != null) 40 else 168);
    if (ui.preferences.current == null and d.w < 1000) x += 16;
    const all = std.enums.values(Remote.Takeover);
    var i = all.len;
    while (i > 0) {
        i -= 1;
        x -= 58;
        ui.small(x, d.y + 4, 54, 18, switch (all[i]) {
            .jump => "JUMP",
            .pickup => "PICK UP",
            .scale => "SCALE",
        }, style.audio, m.takeover == all[i], .{ .takeover = all[i] });
    }
    ui.screen.text(.small, x - 62, d.y + 7, style.dim, "TAKEOVER");
    ui.small(x - 148, d.y + 4, 74, 18, "SURFACES", style.lanes[2], ui.maker.open, .{ .maker = if (ui.maker.open) .close else .{ .open = null } });
}
