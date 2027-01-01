//! Grids of pads, mixers and other control surfaces that are plugged in. Each of them
//! sees some of the tracks and scenes, and shows with its lamps what is there. Its pads
//! have four pages:
//!
//! | | |
//! |---|---|
//! | Session | One pad for each clip |
//! | Keys | The open track is played, in the key of the open clip, or the pads of its drum rack |
//! | Steps | The notes of the open clip, one column for each step |
//! | Mixer | Levels, sides, sends and switches of the tracks |
//!
//! What a device has and where is in a `Model`. This is what all of them do.
const std = @import("std");
const chrono = @import("clip");
const midi = @import("midi");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Midi = @import("../midi.zig");
const Recorder = @import("../recorder.zig");
const Label = @import("../../rack/label.zig");
const Module = @import("../../rack/module.zig");
const Track = @import("../../rack/track.zig");
const Apc = @import("apc64.zig");
const XL = @import("../surface/xl.zig");
const WingDaw = @import("../wing_daw.zig");
const xl_device = &@import("../surface/makers.zig").xl_device;
const Actions = @import("push_actions.zig");
const PushDrums = @import("push_drums.zig");
const Drum = @import("../../rack/drum.zig");
const Screen = @import("../screen.zig");
const Model = @import("../surface/model.zig");
const Shelf = @import("../surface/shelf.zig");
const style = @import("style.zig");
const panel = @import("panel.zig");
const grid = @import("grid.zig");
const notes = @import("notes.zig");
const clip = @import("clip.zig");
const Tracker = @import("tracker.zig");
const Timeline = @import("timeline.zig");
const Remote = Session.Remote;
const Target = Remote.Target;
const Groups = Session.Groups;
const Hands = Session.Hands;
const Phrase = midi.Phrase;
const Job = Model.Job;
const Decks = @import("../decks.zig");
const Surfaces = @This();

pub const Page = enum { session, keys, steps, mixer };
/// What the mixer page is about.
pub const Board = enum(u3) { level, pan, send_a, send_b, stop, mute, solo, arm };
/// What the knobs above the columns turn.
pub const Dials = enum(u3) { pan, send_a, send_b, device, level };

/// A color and what it means, for lamps that have few colors.
const Role = enum { dark, dim, idle, on, plays, waits, records };
const Beat = enum { still, pulse, blink };
const Lamp = struct { color: u24 = 0, role: Role = .dark, beat: Beat = .still, level: u14 = 0 };
/// The pads that are held on the steps page, and what they did.
const Hold = struct { pad: [2]u8, clip: u32, tick: u32, pitch: u7, old: bool, stretched: bool = false };

/// One that is plugged in.
pub const Live = struct {
    entry: *Shelf.Entry,
    out: ?u8 = null,
    page: Page = .session,
    /// Push 1 Note can show a scale by time, or 32 steps over a playing area.
    melodic: bool = false,
    split: bool = false,
    degree: u8 = 0,
    overview: bool = false,
    board: Board = .level,
    dials: Dials = .pan,
    swing: u8 = 0,
    accent: bool = false,
    drum_id: u32 = 0,

    /// The first track and the first scene in sight.
    x: i32 = 0,
    y: i32 = 0,
    /// Device page. XL uses three rows per page, other surfaces use one.
    bank: usize = 0,
    octave: i32 = 3,
    /// Where the steps in sight begin, in ticks, and the drum pad that they are about.
    at: u32 = 0,
    pad: u6 = 0,
    /// The lowest pad of the drum rack on the steps page.
    kit: i32 = 0,
    hold: ?Hold = null,
    down: std.StaticBitSet(Model.most) = .empty,
    /// Who else has it: a link of the song.
    others: std.StaticBitSet(Model.most) = .empty,
    links: [Model.most]Remote.Link = undefined,
    keys: [Model.most]Midi.Pad = @splat(.{}),
    shown: [Model.most]?Lamp = @splat(null),
    said: [2][128]u8 = @splat(@splat(0)),
    lcd: @import("push_lcd.zig") = .{},
    apc: Apc = .{},
    /// A WING has a single MCU with up to two extenders. Feedback is
    /// opt-in and each port remains bound to its original USB endpoint.
    wing: ?struct { index: u8, destination: u32, since: u64 } = null,
    xl: ?struct {
        template: u4 = XL.mix,
        confirmed: bool = false,
        input: u32,
        output: u32 = 0,
        painted: [2]bool = .{ false, false },
    } = null,
    /// Before this it is still busy with its greeting.
    ready: u64 = 0,
    /// When it was told last that somebody is there, and when a fader was moved.
    alive: u64 = 0,
    moved: ?u64 = null,
    words: [64]u8 = undefined,
    word_count: usize = 0,

    /// The color that a lamp has now, as far as it is known. Those that only know on and
    /// off are white or dark.
    pub fn colorOf(live: *const Live, i: usize) ?u32 {
        const l = live.shown[i] orelse return null;
        return switch (live.model().controls[i].paint) {
            .none, .value => null,
            .onoff => if (@backingInt(l.role) >= @backingInt(Role.idle)) 0xffffff else 0,
            .red_green, .traffic => switch (l.role) {
                .dark, .dim => 0,
                .idle, .on => amber,
                .plays, .waits => green,
                .records => red,
            },
            else => l.color,
        };
    }
    /// The lamps are left alone for so long, and then all of them are lit again.
    pub fn pause(live: *Live, seconds: f64) void {
        live.forget();
        live.ready = after(seconds);
    }
    fn keyMode(live: *const Live) Midi.PadMode {
        if (live.melodic) return .melody;
        if (live.page != .keys) return .silent;
        return if (live.split) .split else .play;
    }
    pub fn apc64(live: *const Live) bool {
        return !live.entry.own and std.mem.eql(u8, live.model().name.text(), "APC64");
    }
    pub fn push1(live: *const Live) bool {
        return !live.entry.own and std.mem.eql(u8, live.model().name.text(), "Push");
    }
    fn xlDevice(live: *const Live) bool {
        return live.xl != null and live.xl.?.template == XL.device;
    }
    pub fn model(live: *const Live) *const Model {
        if (live.xlDevice()) return xl_device;
        return &live.entry.model;
    }
    pub fn holds(live: *const Live, tag: Job.Tag) bool {
        for (live.model().all(), 0..) |*c, i| if (c.job == tag and live.down.isSet(i)) return true;
        return false;
    }
    fn touches(live: *const Live, column: u8) bool {
        for (live.model().all(), 0..) |*c, i| if (c.job == .touch and c.job.touch == column and live.down.isSet(i)) return true;
        return false;
    }
    /// Everything is lit again.
    fn forget(live: *Live) void {
        live.shown = @splat(null);
        live.said = @splat(@splat(0));
        live.lcd = .{};
    }
    fn say(live: *Live, comptime format: []const u8, args: anytype) void {
        live.word_count = style.print(&live.words, format, args).len;
    }
};

shelf: Shelf = .{},
wing: WingDaw = .{},
live: [Midi.most]?*Live = @splat(null),
/// The state of the devices when these were chosen.
turns: u32 = 0,
/// Something about a model has changed.
stale: bool = false,

/// All of them say goodbye. Afterwards nobody has a device.
pub fn leave(ui: *Ui, alloc: std.mem.Allocator) void {
    for (&ui.surfaces.live, 0..) |*x, port| if (x.*) |live| {
        if (ui.midi) |m| release(m, port, live);
        alloc.destroy(live);
        x.* = null;
    };
    if (ui.midi) |m| ui.surfaces.wing.release(m);
    ui.surfaces.turns = 0;
}
pub fn deinit(ui: *Ui, alloc: std.mem.Allocator) void {
    leave(ui, alloc);
    ui.surfaces.shelf.deinit(alloc);
}
/// The song has changed, so nothing is known of what its knobs are like.
pub fn reset(x: *Surfaces) void {
    for (&x.live) |live| if (live) |l| {
        l.x = 0;
        l.y = 0;
        l.bank = 0;
        l.drum_id = 0;
        l.at = 0;
        l.hold = null;
        for (l.links[0..l.model().count]) |*k| k.* = .{ .from = .{}, .to = .yield };
    };
}
/// The model of a port, if it is a surface.
pub fn entryOf(x: *const Surfaces, slot: *const Midi.Slot) ?*Shelf.Entry {
    if (x.wing.member(slot)) |index| return x.shelf.find(if (index == 0) "Mackie Control" else "Mackie Extender");
    const name = slot.surface.text();
    if (std.mem.eql(u8, name, "-")) return null;
    if (name.len > 0) {
        const entry = x.shelf.find(name) orelse return null;
        // A stale manual assignment must not swallow instrument or Custom data.
        if (!entry.own and std.mem.eql(u8, entry.model.name.text(), "APC64") and
            !Model.fits(entry.model.hears.text(), slot.name.text())) return null;
        return entry;
    }
    return x.shelf.known_by(slot.name.text());
}
/// Release gestures before discovery takes over an input, or the device goes
/// away. A missing pad-up must neither erase a step nor keep previewing it.
pub fn pauseInput(ui: *Ui, s: *Session, port: usize) void {
    if (port >= Midi.most) return;
    const live = ui.surfaces.live[port] orelse return;
    if (live.hold) |h| {
        if (ui.tracker.held == h.pitch) Tracker.letGo(ui, s);
        live.hold = null;
    }
    for (live.model().all(), 0..) |control, i| {
        if (control.job == .dj and live.down.isSet(i)) {
            if (Decks.Target.surface(ui.dj.pair, control.job.dj)) |key| Ui.DJ.letGo(s, key);
        }
        // A fader may have moved during the scan. Require pickup again.
        live.links[i] = live.links[i].fresh();
    }
    if (ui.midi) |m| m.padRepeat(port, 0);
    live.down = .empty;
    live.moved = null;
}
/// Gives every device that is plugged in its model, and takes it from those that left.
fn settle(ui: *Ui, s: *Session, m: *Midi) !void {
    const alloc = s.engine.alloc;
    const x = &ui.surfaces;
    try x.shelf.read(alloc, ui.io);
    var used = std.StaticBitSet(Midi.most).empty;
    for (m.slots.getPtr(.in).slice(), 0..) |*slot, port| {
        const want = if (slot.endpoint != 0 and slot.use.remote) entryOf(x, slot) else null;
        const wing = x.wing.member(slot);
        if (x.live[port]) |live| if (live.entry != want or (live.wing != null) != (wing != null) or (live.wing != null and live.wing.?.since != x.wing.since)) {
            pauseInput(ui, s, port);
            release(m, port, live);
            alloc.destroy(live);
            x.live[port] = null;
        };
        const entry = want orelse continue;
        const live = x.live[port] orelse blk: {
            const new = try alloc.create(Live);
            new.* = .{ .entry = entry };
            if (new.push1() or new.apc64()) new.dials = .level;
            if (new.apc64()) new.board = .arm;
            for (&new.links) |*l| l.* = .{ .from = .{}, .to = .yield };
            x.live[port] = new;
            break :blk new;
        };
        if (wing) |index| {
            const pair = x.wing.pairs[index];
            live.wing = .{ .index = index, .destination = pair.destination, .since = x.wing.since };
            if (x.wing.feedback) {
                live.out = pair.output;
                used.set(pair.output);
            }
            // The desk is already in MCU mode. Do not send mode changes,
            // enable Lights automatically or persist this transient group.
            continue;
        }
        if (!entry.own and std.mem.eql(u8, entry.model.name.text(), "Launch Control XL") and
            (live.xl == null or live.xl.?.input != slot.endpoint))
        {
            if (live.xl != null) {
                pauseInput(ui, s, port);
                goodbye(m, live);
                live.out = null;
            }
            live.xl = .{ .input = slot.endpoint };
        }
        // Do not acquire a Notes, MIDI or Custom cable even if a saved
        // assignment points at it. Only pair the exact DAW endpoints.
        const out = partner(m, slot, &entry.model, &used);
        if (out) |o| {
            used.set(o);
            const to = &m.slots.getPtr(.out).items[o];
            // Taking DAW mode changes what the unit sends to every host.
            // On APC64, require an explicit LIGHTS choice on the DAW port.
            if (!to.met and !live.apc64()) {
                // Somebody who plugs in such a device wants to see its lamps. Whoever
                // switches them off later is left alone.
                to.met = true;
                to.use.remote = true;
                m.tell();
                m.save();
            }
        }
        const lit: ?u8 = if (out) |o| (if (m.slots.getPtr(.out).items[o].use.remote) o else null) else null;
        if (lit == live.out and (live.xl == null or lit == null or live.xl.?.output == m.endpoint(lit.?)) and
            (!live.apc64() or lit == null or
                (live.apc.input == slot.endpoint and live.apc.output == m.endpoint(lit.?)))) continue;
        if (live.out != null) {
            if (live.apc64()) pauseInput(ui, s, port);
            goodbye(m, live);
        }
        live.out = lit;
        if (lit) |o| {
            if (live.apc64()) {
                live.apc = .{ .input = slot.endpoint, .output = m.endpoint(o) };
                live.dials = .level;
                live.page = .session;
                live.apc.request(m, o);
                live.forget();
            } else if (live.xl) |*xl| {
                xl.output = m.endpoint(o);
                live.forget();
            } else greet(m, live);
        }
    }
}
fn apcBase(name: []const u8) []const u8 {
    for ([_][]const u8{ " In", " Out" }) |suffix| {
        if (name.len > suffix.len and std.ascii.eqlIgnoreCase(name[name.len - suffix.len ..], suffix))
            return name[0 .. name.len - suffix.len];
    }
    return name;
}

/// The port that lights the lamps of a device.
fn partner(m: *Midi, slot: *const Midi.Slot, model: *const Model, used: *const std.StaticBitSet(Midi.most)) ?u8 {
    const all = m.slots.getPtr(.out).slice();
    // Its twin by name is better than one of another device of the same kind.
    for (all, 0..) |*o, i| if (o.endpoint != 0 and !used.isSet(i) and std.mem.eql(u8, o.name.text(), slot.name.text())) return @intCast(i);
    if (model.tells.len == 0 or std.mem.eql(u8, model.name.text(), "Launch Control XL")) return null;
    if (std.mem.eql(u8, model.name.text(), "APC64")) {
        // Some drivers add In and Out to otherwise identical DAW names.
        // Never use the first arbitrary DAW port on a multi-controller rig.
        const name = slot.name.text();
        const base = apcBase(name);
        for (all, 0..) |*o, i| {
            if (o.endpoint == 0 or used.isSet(i) or !Model.fits(model.tells.text(), o.name.text())) continue;
            if (std.ascii.eqlIgnoreCase(base, apcBase(o.name.text()))) return @intCast(i);
        }
        return null;
    }
    for (all, 0..) |*o, i| if (o.endpoint != 0 and !used.isSet(i) and Model.fits(model.tells.text(), o.name.text())) return @intCast(i);
    return null;
}

/// Sends every message of a text by itself, as the system wants it.
pub fn tell(m: *Midi, out: u8, text: []const u8, fill: *const Phrase.Fill, firm: bool) bool {
    return tellTo(m, out, text, fill, firm, null);
}
fn sendTo(m: *Midi, out: u8, bytes: []const u8, firm: bool, wing: ?u32) bool {
    if (wing) |dest| return m.wingMessage(out, dest, bytes);
    return m.send(out, bytes, firm);
}
fn tellTo(m: *Midi, out: u8, text: []const u8, fill: *const Phrase.Fill, firm: bool, wing: ?u32) bool {
    if (text.len == 0) return true;
    const p = Phrase.read(text) catch return true;
    var room: [512]u8 = undefined;
    const bytes = p.write(fill, &room);
    var from: usize = 0;
    while (from < bytes.len) {
        var to = from + 1;
        if (bytes[from] == 0xf0) {
            while (to < bytes.len and bytes[to - 1] != 0xf7) to += 1;
        } else while (to < bytes.len and bytes[to] < 0x80) to += 1;
        if (!sendTo(m, out, bytes[from..to], firm, wing)) return false;
        from = to;
    }
    return true;
}
fn after(seconds: f64) u64 {
    return Midi.now() + @as(u64, @intFromFloat(seconds * Midi.second()));
}
fn since(then: u64) f64 {
    return @as(f64, @floatFromInt(Midi.now() -| then)) / Midi.second();
}
fn greet(m: *Midi, live: *Live) void {
    live.forget();
    _ = tell(m, live.out.?, live.model().greeting.text(), &.{}, false);
    // Some need a moment until they are in their other mode.
    live.ready = after(0.15);
}
fn goodbye(m: *Midi, live: *Live) void {
    if (live.wing != null) return; // Never drive desk faders to zero on release.
    const out = live.out orelse return;
    if (live.xl) |*xl| {
        if (xl.output != 0 and xl.output == m.endpoint(out)) {
            for (xl.painted, [_]u4{ XL.mix, XL.device }) |painted, t| if (painted) {
                var lights = XL.Lights.init(t);
                for (0..48) |index| lights.put(@intCast(index), 12);
                _ = m.finishSurface(out, xl.output, lights.message());
            };
        }
        xl.output = 0;
        xl.painted = .{ false, false };
        live.forget();
        return;
    }
    if (live.apc64()) {
        live.apc.close(m, out);
        live.forget();
        return;
    }
    const model = live.model();
    for (model.all(), 0..) |*c, i| if (live.shown[i]) |old| {
        if (old.role != .dark or old.level != 0) _ = light(m, out, model, c, .{}, true);
    };
    if (live.push1()) {
        @import("push_lcd.zig").clear(m, out);
    } else {
        for ([_][]const u8{ model.lines.names.text(), model.lines.values.text() }) |text| if (text.len > 0) {
            var empty: [128]u8 = @splat(' ');
            _ = line(m, out, model, text, &empty, true, null);
        };
    }
    _ = tell(m, out, model.farewell.text(), &.{}, true);
    live.forget();
}
fn release(m: *Midi, port: usize, live: *Live) void {
    goodbye(m, live);
    live.out = null;
    m.pad_modifiers[port].store(0, .monotonic);
    m.pad_pages[port].store(0, .release);
    m.pad_notes[port].store(.silent, .release);
    m.padRepeat(port, 0);
    for (live.model().all(), live.keys[0..live.model().count]) |*c, *k| if (k.on) {
        k.* = .{};
        m.pads[port][c.at.channel][c.at.number].store(0, .monotonic);
    };
}
pub fn xlTemplate(ui: *const Ui, port: usize) ?u4 {
    const live = ui.surfaces.live[port] orelse return null;
    const xl = live.xl orelse return null;
    return xl.template;
}

/// Hardware reports share the ordered MIDI call queue with the next knob.
/// Never echo a received template change back to the unit.
pub fn xlChanged(ui: *Ui, s: *Session, m: *Midi, port: u8, template: u4) void {
    const live = ui.surfaces.live[port] orelse return;
    const xl = if (live.xl) |*x| x else return;
    if (xl.input != m.slots.getPtr(.in).items[port].endpoint) return;
    if (xl.template != template) {
        Ui.Map.resetInput(ui, s, m, port);
        pauseInput(ui, s, port);
        live.others = .empty;
    }
    xl.template = template;
    xl.confirmed = true;
    live.forget();
    ui.status = switch (template) {
        XL.mix => "Launch Control XL  A MIX   •   Sends A/B, pan, level, select and mute",
        XL.device => "Launch Control XL  B DEVICE   •   24 parameters, channel faders, select and solo",
        else => "Launch Control XL  •  Choose Factory 1 for A Mix or User 1 for B Device.",
    };
}

/// The unit need not announce the current template on USB connection.
/// Our measured User 1 sends BF, the stock User 1 sends B0. A real report
/// takes priority, even when User 1 is programmed to transmit on channel 9.
pub fn xlBefore(ui: *Ui, s: *Session, m: *Midi, c: *const Remote.Call) void {
    const live = ui.surfaces.live[c.port] orelse return;
    const xl = live.xl orelse return;
    if (xl.confirmed or (c.kind != .control and c.kind != .note)) return;
    if (c.channel == 0 or c.channel == 15) xlChanged(ui, s, m, c.port, XL.device) else if (c.channel == 8) live.xl.?.confirmed = true;
}

/// LISTEN already paused and released the ordinary links on this input.
pub fn xlObserved(ui: *Ui, port: u8, template: u4) void {
    const live = ui.surfaces.live[port] orelse return;
    const xl = if (live.xl) |*state| state else return;
    if (xl.confirmed or !XL.layer(template)) return;
    xl.template = template;
    xl.confirmed = true;
    live.forget();
}

pub fn xlSelect(ui: *Ui, s: *Session, port: u8, template: u4) void {
    const m = ui.midi orelse return;
    if (port >= Midi.most or !XL.layer(template)) return;
    const live = ui.surfaces.live[port] orelse return;
    const xl = live.xl orelse return;
    const out = live.out orelse {
        ui.status = "Turn on LIGHTS to switch the XL here, or use the hardware template buttons.";
        return;
    };
    if (xl.input != m.slots.getPtr(.in).items[port].endpoint or !m.surfaceMessage(out, xl.output, &XL.select(template))) {
        ui.status = "XL output unavailable. Check MIDI and try again.";
        return;
    }
    xlChanged(ui, s, m, port, template);
}

/// The MIDI parser passes us only complete frames. No model, serial number or
/// session state from one connection may authenticate a replacement port.
pub fn apcReport(ui: *Ui, s: *Session, m: *Midi, port: u8, report: Apc.Event, time: u64) void {
    const live = ui.surfaces.live[port] orelse return;
    if (!live.apc64() or live.out == null or live.apc.input != m.slots.getPtr(.in).items[port].endpoint or
        live.apc.output != m.endpoint(live.out.?)) return;
    switch (live.apc.receive(report, time)) {
        .ignore => {},
        .verified => ui.status = "APC64 connected. Session launches clips. Fixed opens steps.",
        .unfamiliar => ui.status = "APC64 identified. This firmware differs from the measured 1.2.1.6.",
        .view => {
            pauseInput(ui, s, port);
            live.page = .session;
            live.forget();
        },
    }
}
/// Whoever edits a model has to call this before, and then `settle` finds it again.
pub fn drop(ui: *Ui, alloc: std.mem.Allocator, entry: *const Shelf.Entry) void {
    for (&ui.surfaces.live, 0..) |*x, port| if (x.*) |live| if (live.entry == entry) {
        if (ui.midi) |m| release(m, port, live);
        alloc.destroy(live);
        x.* = null;
    };
    ui.surfaces.turns = 0;
}

// What is in sight.

/// How many columns a device has, for the tracks.
fn width(model: *const Model) i32 {
    var n: i32 = 0;
    for (model.all()) |*c| switch (c.job) {
        .pad => |p| n = @max(n, p[0] + 1),
        .send => |p| n = @max(n, p[0] + 1),
        .stop, .select, .mute, .solo, .arm, .level, .pan, .dial => |i| n = @max(n, i + 1),
        else => {},
    };
    return @max(1, n);
}
fn height(model: *const Model) i32 {
    var n: i32 = model.grid()[1];
    if (n == 0) for (model.all()) |*c| if (c.job == .scene) {
        n = @max(n, c.job.scene + 1);
    };
    return @max(1, n);
}
/// Tracks that show, with the returns behind them.
fn tracksIn(s: *const Session) i32 {
    var n: i32 = 0;
    for (0..s.strips.items.len) |i| n += @intFromBool(!Groups.hidden(s, i));
    return n;
}
fn stripAt(s: *const Session, live: *const Live, column: u8) ?usize {
    var left = live.x + column;
    for (0..s.strips.items.len) |i| {
        if (Groups.hidden(s, i)) continue;
        if (left == 0) return i;
        left -= 1;
    }
    return null;
}
fn spotAt(s: *const Session, live: *const Live, column: u8, row: u8) ?Session.Spot {
    const scene = live.y + row;
    if (scene < 0 or scene >= Session.scenes) return null;
    return .{ .strip = stripAt(s, live, column) orelse return null, .scene = @intCast(scene) };
}
fn scroll(s: *const Session, live: *Live, across: i32, down: i32) void {
    const model = live.model();
    live.x = std.math.clamp(live.x + across, 0, @max(0, tracksIn(s) - width(model)));
    live.y = std.math.clamp(live.y + down, 0, @max(0, Session.scenes - height(model)));
}
/// Keep the bank in view without moving the selection. When the window is
/// smaller than the bank, reveal the leading edge in the direction of travel.
fn followFrame(ui: *Ui, s: *const Session, live: *const Live, across: i32, below: i32) void {
    if (ui.view != .grid or ui.expandedClip()) return;
    const p = grid.shape(ui);
    const first = stripAt(s, live, 0) orelse return;
    const size = live.model().grid();
    var last = first;
    for (1..size[0]) |col| last = stripAt(s, live, @intCast(col)) orelse break;
    const left = grid.left(ui, s, first) - (p.area.x + 8);
    const right = grid.left(ui, s, last) + grid.step - (p.area.x + p.area.w);
    const top = live.y - ui.scene;
    const bottom = top + size[1] - p.rows;
    grid.scroll(ui, s, revealEdge(left, right, across), revealEdge(top, bottom, below));
}
fn revealEdge(start: i32, end: i32, direction: i32) i32 {
    if (start >= end) return std.math.clamp(0, end, start);
    if (direction == 0) return std.math.clamp(0, start, end);
    return if (direction < 0) start else end;
}
/// Whether a device can go to other tracks by itself. One that cannot stands to the
/// right of the one before it, as the extension of a mixer does.
fn walks(model: *const Model) bool {
    for ([_]Job.Tag{ .left, .right, .bank_left, .bank_right }) |t| if (model.has(t)) return true;
    return false;
}
/// MIDI port order is unrelated to the physical order of WING strips.
/// Re-align immediately on a button press so an extender event in the
/// same batch sees the new bank, even when a second MCU is also attached.
fn lineUpWing(ui: *Ui, s: *const Session) void {
    const x = &ui.surfaces;
    const wing = &x.wing;
    if (wing.count == 0) return;
    const main = x.live[wing.pairs[0].input] orelse return;
    main.x = std.math.clamp(main.x, 0, @max(0, tracksIn(s) - 8 * @as(i32, wing.count)));
    for (wing.pairs[1..wing.count], 1..) |pair, i| {
        const ext = x.live[pair.input] orelse continue;
        ext.x = main.x + 8 * @as(i32, @intCast(i));
        ext.dials = main.dials;
        ext.bank = main.bank;
    }
}
fn line_up(ui: *Ui, s: *const Session) void {
    lineUpWing(ui, s);
    var behind: ?i32 = null;
    for (ui.surfaces.live) |x| if (x) |live| {
        if (live.wing != null) continue;
        const model = live.model();
        if (live.xl != null or (!live.entry.own and (std.mem.startsWith(u8, model.name.text(), "monome ") or
            std.mem.startsWith(u8, model.name.text(), "nanoPAD"))))
        {
            scroll(s, live, 0, 0);
        } else if (walks(model)) {
            scroll(s, live, 0, 0);
            behind = live.x + width(model);
        } else if (behind) |b| {
            live.x = b;
            behind = b + width(model);
        } else scroll(s, live, 0, 0);
    };
}
/// The device whose knobs are in hand: the one that is open, or else the instrument, or
/// the first effect.
fn device(ui: *const Ui, s: *Session, live: *const Live) ?*Module {
    if (ui.focus == .device) if (s.patch.find(ui.focus.device)) |m| {
        // Track Focus can change while the old panel is still visible.
        if (!live.xlDevice() or s.homeOf(m) == s.open.strip) return m;
    };
    var room: [Session.longest]u32 = undefined;
    const i = s.open.strip;
    for (s.instrument(i, &room)) |id| if (s.patch.find(id)) |m| if (knobsOf(m, null) > 0) return m;
    for (s.chain(i, &room)) |id| if (s.patch.find(id)) |m| return m;
    return null;
}
/// The settings of a device that can be turned, in their order.
fn knobsOf(m: *const Module, out: ?*[Drum.rack_params.len]u16) usize {
    var n: usize = 0;
    for (0..m.params.len) |i| if (panel.nameOf(m, i) != null) {
        if (n == Drum.rack_params.len) break;
        if (out) |o| o[n] = @intCast(i);
        n += 1;
    };
    return n;
}
fn knobAt(ui: *const Ui, s: *Session, live: *const Live, k: u8) ?Hands.Knob {
    if (live.push1() and live.page == .keys) {
        if (drumKit(s)) |kit| return PushDrums.knob(s, kit, live.pad, live.bank, k);
    }
    const m = device(ui, s, live) orelse return null;
    var all: [Drum.rack_params.len]u16 = undefined;
    const n = knobsOf(m, &all);
    const size: usize = if (live.xlDevice()) 24 else if (live.wing != null) 8 * @as(usize, ui.surfaces.wing.count) else 8;
    const offset: usize = if (live.wing) |wing| 8 * @as(usize, wing.index) else 0;
    const i = @min(live.bank, (n -| 1) / size) * size + offset + k;
    return if (i < n) .{ .id = m.id, .index = all[i] } else null;
}
/// What a control turns.
fn targetOf(ui: *const Ui, s: *Session, live: *const Live, job: Job) ?Target {
    const channel = struct {
        fn f(x: *const Session, l: *const Live, column: u8, index: usize) ?Target {
            const strip = &x.strips.items[stripAt(x, l, column) orelse return null];
            if (Module.Strip.sendSlot(index)) |slot| {
                const there = for (x.strips.items) |*r| {
                    if (r.sort() == .back and r.send == slot) break true;
                } else false;
                if (!there) return null;
            }
            return .{ .setting = .{ .id = strip.channel.id, .index = @intCast(index) } };
        }
    }.f;
    if ((live.apc64() or live.xlDevice()) and job == .dial) {
        const col = job.dial;
        const mode: Apc.Strips = if (live.xlDevice()) .channel else live.apc.strips;
        switch (mode) {
            .off => return null,
            .channel => {
                const index = if (col < 2) @as(usize, col) else Module.Strip.sendIndex(col - 2);
                if (col >= 2) {
                    const present = for (s.strips.items) |*track| {
                        if (track.sort() == .back and track.send == col - 2) break true;
                    } else false;
                    if (!present) return null;
                }
                return .{ .setting = .{ .id = s.strip().channel.id, .index = @intCast(index) } };
            },
            .sends => return channel(s, live, col, Module.Strip.sendIndex(live.apc.send_index)),
            else => {},
        }
    }
    return switch (job) {
        .dj_dial => |data| .{ .dj = Decks.Target.dial(ui.dj.pair, data) orelse return null },
        .level => |c| channel(s, live, c, 0),
        .pan => |c| channel(s, live, c, 1),
        .send => |x| if (x[1] < Module.sends) channel(s, live, x[0], Module.Strip.sendIndex(x[1])) else null,
        .dial => |c| switch (live.dials) {
            .level => channel(s, live, c, 0),
            .pan => channel(s, live, c, 1),
            .send_a => channel(s, live, c, Module.first_send),
            .send_b => channel(s, live, c, Module.first_send + 1),
            .device => if (c < 8) targetOf(ui, s, live, .{ .knob = c }) else null,
        },
        .knob => |k| blk: {
            const knob = knobAt(ui, s, live, k) orelse return null;
            break :blk .{ .setting = .{ .id = knob.id, .index = @intCast(knob.index) } };
        },
        .master => .{ .setting = .{ .id = s.out.id, .index = 0 } },
        .tempo => .tempo,
        else => null,
    };
}
/// How large the switch of a track is, by its number in the channel: mute or solo.
fn switched(s: *const Session, i: usize, index: usize) bool {
    return s.strips.items[i].channel.nearest(index) != 0;
}

// The pads as keys.

const Key = union(enum) {
    none,
    alias,
    /// A key, and how hard it is, unless that is up to the pad.
    note: struct { pitch: u7, velocity: u7 = 0, root: bool = false, drum: ?u6 = null },
    /// One of the velocities of the chosen drum.
    hard: struct { pitch: u7, velocity: u7 },
    /// A step of the chosen drum.
    step: u32,
};
fn drumKit(s: *const Session) ?*const Module {
    return s.drumPads();
}
/// Drum cells and lamps represent the receiving pad. Stored MIDI pitches
/// remain unchanged, including GM aliases from older projects.
fn gridPitch(kit: ?*const Module, pitch: u7) u7 {
    const m = kit orelse return pitch;
    return if (m.kind == .drums) @intCast(Drum.first_key + Drum.padFor(m, pitch)) else pitch;
}
/// The key of a clip: its root, and its scale by its number.
fn scaleOf(s: *const Session) struct { i32, chrono.music.PitchSet } {
    const st = if (s.slot()) |n| n.clip.settings else chrono.music.Settings{ .root = 0, .scale = 0 };
    return .{ st.root, chrono.music.catalog[st.scale].notes };
}
fn pitchOf(s: *const Session, octave: i32, degree: i32) ?u7 {
    const root, const scale = scaleOf(s);
    if (degree < 0 or degree > 200) return null;
    const pitch = 12 * (octave + 1) + root + scale.interval(@intCast(degree));
    return if (pitch >= 0 and pitch <= 127) @intCast(pitch) else null;
}
fn keyAt(s: *const Session, kit: ?*const Module, live: *const Live, column: u8, row: u8) Key {
    if (s.strip().sort() != .midi) return .none;
    const size = live.model().grid();
    const up = size[1] - 1 - row;
    if (kit == null) {
        // The next row begins three notes higher, so that chords lie under one hand.
        const degree: i32 = @as(i32, column) + @as(i32, up) * (if (size[0] > 4) @as(i32, 3) else size[0]);
        const pitch = pitchOf(s, live.octave, degree) orelse return .none;
        return .{ .note = .{ .pitch = pitch, .root = @mod(pitch - scaleOf(s)[0], 12) == 0 } };
    }
    const local: usize = if (size[1] < 4) @as(usize, column / 4) * size[1] * 4 + @as(usize, up) * 4 + column % 4 else if (up < 4 and column < 4) @as(usize, up) * 4 + column else {
        if (live.pad >= Session.padCount(kit.?)) return .none;
        const chosen: u7 = @intCast(Drum.first_key + @as(usize, live.pad));
        if (gridPitch(kit, chosen) != chosen) return .alias;
        if (up < 4 and column < 8) return .{ .hard = .{ .pitch = chosen, .velocity = @intCast((@as(u32, up) * 4 + column - 3) * 127 / 16) } };
        if (size[0] >= 16) return if (column >= 8) .{ .step = @as(u32, row) * (size[0] - 8) + column - 8 } else .none;
        return if (up >= 4) .{ .step = @as(u32, row) * size[0] + column } else .none;
    };
    const pad = @as(usize, live.pad / Drum.bank) * Drum.bank + local;
    if (pad >= Session.padCount(kit.?)) return .none;
    const pitch: u7 = @intCast(Drum.first_key + pad);
    if (gridPitch(kit, pitch) != pitch) return .alias;
    return .{ .note = .{ .pitch = pitch, .drum = @intCast(pad) } };
}
/// The input thread always has the complete playing map. The UI overlays
/// steps on its top half only while in the split layout.
fn layoutKey(s: *const Session, kit: ?*const Module, live: *const Live, p: [2]u8) Key {
    if (live.split and kit == null and p[1] < 4 and s.strip().sort() == .midi)
        return .{ .step = @as(u32, p[1]) * 8 + p[0] };
    return keyAt(s, kit, live, p[0], p[1]);
}
pub fn selectedPitch(s: *const Session, kit: ?*const Module, live: *const Live) ?u7 {
    if (kit) |m| return if (live.pad < Session.padCount(m)) @intCast(Drum.first_key + @as(usize, live.pad)) else null;
    return pitchOf(s, live.octave, live.degree);
}
/// How many steps of the chosen drum are in sight beside its pads.
fn stepsBeside(live: *const Live) u32 {
    const size = live.model().grid();
    if (size[1] < 4) return 0;
    return if (size[0] >= 16) @as(u32, size[1]) * (size[0] - 8) else @as(u32, size[1] - 4) * size[0];
}

// The steps.

/// The key of a row on the steps page.
fn rowPitch(s: *const Session, kit: ?*const Module, live: *const Live, row: u8) ?u7 {
    const up = @as(i32, live.model().grid()[1]) - 1 - row;
    if (kit == null) return pitchOf(s, live.octave, up);
    const pad = live.kit + up;
    return if (pad >= 0 and pad < Session.padCount(kit.?)) @intCast(Drum.first_key + pad) else null;
}
/// How long everything is that is in sight.
fn sight(ui: *const Ui, live: *const Live) u32 {
    const step = notes.stepOf(ui);
    return step * if (live.page == .keys) @max(1, stepsBeside(live)) else live.model().grid()[0];
}
/// Other steps come into sight, a page at a time.
fn turnPage(ui: *const Ui, s: *const Session, live: *Live, by: i32) void {
    const n = s.slot() orelse {
        live.at = 0;
        return;
    };
    const long: u32 = @intCast(n.clip.length());
    const page = sight(ui, live);
    const last = (long -| 1) / page;
    live.at = page * @as(u32, @intCast(std.math.clamp(@as(i32, @intCast(live.at / page)) + by, 0, @as(i32, @intCast(last)))));
}
/// A note that begins in a step, or one that goes on there.
fn noteIn(c: *const Track.Clip, kit: ?*const Module, lane: usize, pitch: u7, when: u32, step: u32) ?struct { usize, bool } {
    var found: ?usize = null;
    for (c.notes(), 0..) |n, i| {
        if (n.lane != lane or n.start >= when + step or gridPitch(kit, n.pitch) != pitch) continue;
        if (n.start >= when) return .{ i, true };
        if (n.start + n.length > when) found = i;
    }
    return if (found) |i| .{ i, false } else null;
}
fn pressStep(ui: *Ui, s: *Session, kit: ?*const Module, live: *Live, pad: [2]u8, pitch: u7, when: u32, hard: u7) void {
    if (gridPitch(kit, pitch) != pitch) {
        ui.status = Tracker.alias_warning;
        return;
    }
    if (s.slot() == null and s.strip().sort() == .midi and s.opened() == null) ui.command(s, .new_clip);
    const n = s.slot() orelse return;
    if (when >= n.clip.length()) return;
    const step = notes.stepOf(ui);
    // A second pad to the right of one that is held: the note goes on until there.
    if (live.hold) |*h| if (h.clip == n.clip.id and h.pitch == pitch and when > h.tick) {
        const at = noteIn(&n.clip, kit, s.lane(), pitch, h.tick, step) orelse return;
        const c = &n.clip;
        notes.none(s);
        c.played[at[0]].length = when + step - c.played[at[0]].start;
        c.played[at[0]].marked = true;
        notes.settle(s);
        notes.none(s);
        s.commit();
        h.stretched = true;
        return;
    };
    ui.roll.at = when;
    ui.roll.whole = false;
    const there = noteIn(&n.clip, kit, s.lane(), pitch, when, step);
    const old = there != null and there.?[1];
    if (!old) {
        // Keep the original grid cell as the edit/erase target even when
        // swing delays the hit. The next downbeat stays in place.
        const delay = if ((when / step) % 2 == 1) step * live.swing / 100 else 0;
        ui.roll.at = @min(when + delay, @as(u32, @intCast(n.clip.length())) - 1);
        _ = notes.addLength(ui, s, pitch, hard, step - delay) orelse return;
    }
    live.hold = .{ .pad = pad, .clip = n.clip.id, .tick = when, .pitch = pitch, .old = old };
    Tracker.hear(ui, s, pitch, if (old) n.clip.played[there.?[0]].velocity else hard);
}
fn letGoStep(ui: *Ui, s: *Session, live: *Live, pad: [2]u8) void {
    const h = live.hold orelse return;
    if (!std.meta.eql(h.pad, pad)) return;
    live.hold = null;
    Tracker.letGo(ui, s);
    if (!h.old or h.stretched) return;
    const n = s.slot() orelse return;
    if (n.clip.id != h.clip) return;
    if (noteIn(&n.clip, drumKit(s), s.lane(), h.pitch, h.tick, notes.stepOf(ui))) |x| notes.remove(s, x[0]);
}

// The mixer page.

fn boardTarget(ui: *const Ui, s: *Session, live: *const Live, column: u8) ?Target {
    return targetOf(ui, s, live, switch (live.board) {
        .level => .{ .level = column },
        .pan => .{ .pan = column },
        .send_a => .{ .send = .{ column, 0 } },
        .send_b => .{ .send = .{ column, 1 } },
        else => return null,
    });
}
/// The value of a pad of a column, from the lowest one up.
fn boardValue(board: Board, up: i32, rows: i32) i32 {
    if (rows < 2) return if (board == .pan) 0 else 100;
    if (board != .pan) return @divTrunc(up * 100 + @divTrunc(rows - 1, 2), rows - 1);
    // With an even number of rows, the middle is two pads.
    const half = @divTrunc(rows, 2);
    const odd = @mod(rows, 2);
    const from = if (up < half) up - half + 1 - odd else up - half;
    return @divTrunc(from * 100, @max(1, half - 1 + odd));
}

// What comes in.

/// Whether a message was for one of them.
pub fn hear(ui: *Ui, s: *Session, m: *Midi, c: *const Remote.Call) bool {
    const live = ui.surfaces.live[c.port] orelse return false;
    if (live.wing) |wing| {
        if (c.time < wing.since or !ui.surfaces.wing.valid(m)) return true;
    }
    if (live.xl) |xl| if (!XL.layer(xl.template)) return false;
    const model = live.model();
    const at = Model.Address{ .kind = switch (c.kind) {
        .note => .note,
        .control => .control,
        .bend => .bend,
        .pressure => .pressure,
        else => return false,
    }, .channel = c.channel, .number = @intCast(c.number & 127) };
    const i = model.seek(at) orelse return false;
    const x = &model.controls[i];
    if (live.apc64()) {
        if (live.apc.phase != .active) return true;
        if (live.apc.view != 0 and (x.job == .pad or x.job == .steps)) return true;
        // Only these global controls are shared with the Custom project.
        if (live.apc.view == 9) switch (x.job) {
            .shift, .tap, .play, .halt, .walk_across => {},
            else => return true,
        };
    }
    if (x.job == .dj or x.job == .dj_dial) {
        const key = (if (x.job == .dj) Decks.Target.surface(ui.dj.pair, x.job.dj) else Decks.Target.dial(ui.dj.pair, x.job.dj_dial)) orelse return false;
        if (key.op == .browse) {
            Ui.DJ.browse(ui, if (c.value > 64) -1 else if (c.value > 0) 1 else 0);
        } else if (key.op.continuous()) {
            turn(ui, s, m, live, i, c);
        } else {
            const on = c.value > 0;
            if (on == live.down.isSet(i)) return true;
            live.down.setValue(i, on);
            if (on) Ui.DJ.perform(ui, s, key, false) else Ui.DJ.letGo(s, key);
        }
        return true;
    }
    if (Job.turns(x.job)) {
        turn(ui, s, m, live, i, c);
        return true;
    }
    const on = c.value > 0;
    const was = live.down.isSet(i);
    live.down.setValue(i, on);
    if (on == was) return true;
    if (on) press(ui, s, live, x, @intCast(@min(127, if (c.kind == .bend) c.value >> 7 else c.value)), c.time) else if (x.job == .pad) letGoStep(ui, s, live, x.job.pad);
    if (on and live.wing != null and live.wing.?.index == 0) lineUpWing(ui, s);
    return true;
}
fn turn(ui: *Ui, s: *Session, m: *Midi, live: *Live, i: usize, c: *const Remote.Call) void {
    const x = &live.model().controls[i];
    const l = &live.links[i];
    const from = Remote.Source{ .channel = c.channel, .kind = c.kind, .number = c.number };
    const code: Remote.Code = switch (x.way) {
        .absolute => .unknown,
        .two => .two,
        .sign => .sign,
        .offset => .offset,
    };
    if (x.job == .swing) {
        l.code = code;
        l.sure = true;
        live.swing = @intCast(std.math.clamp(@as(i32, live.swing) + l.steps(c.value), 0, 50));
        live.say("Step swing {d}%", .{live.swing});
        return;
    }
    if (x.job == .drum_strip) {
        if (live.page != .keys or !live.touches(11)) return;
        const kit = drumKit(s) orelse return;
        const bank = @as(usize, c.value) * padBanks(kit) / 16384;
        if (live.pad / Drum.bank != bank) choosePad(ui, s, live, kit, @intCast(bank * Drum.bank + live.pad % Drum.bank));
        return;
    }
    if (live.apc64() and x.job == .walk_across) {
        if (c.value == 0 or c.value == 64) return;
        const by: i32 = if (c.value > 64) -1 else 1;
        if (live.apc.strips == .device) {
            if (live.holds(.shift)) nextDevice(ui, s, live, by) else bankKnobs(ui, s, live, by > 0);
        } else if (live.apc.strips == .sends) {
            live.apc.send_index = @intCast(@mod(@as(i32, live.apc.send_index) + by, Module.sends));
        } else move(ui, s, live, by, 0, live.holds(.shift));
        return;
    }
    if (x.job == .walk_across or x.job == .walk_down) {
        l.from = from;
        l.code = code;
        l.sure = true;
        const n = if (x.way != .absolute) std.math.clamp(l.steps(c.value), -1, 1) else blk: {
            const share = c.share();
            defer l.last = share;
            const all: f32 = if (x.job == .walk_down) Session.scenes else @floatFromInt(@max(1, Groups.tracks(s)));
            const old = l.last orelse break :blk 0;
            break :blk @as(i32, @intFromFloat(share * (all - 1))) - @as(i32, @intFromFloat(old * (all - 1)));
        };
        if (n != 0) if (x.job == .walk_down) ui.step(s, 0, n) else ui.step(s, n, 0);
        return;
    }
    const to = targetOf(ui, s, live, x.job) orelse return;
    const sort = Remote.sortOf(s, to) orelse return;
    if (!std.meta.eql(l.to, to) or !l.from.same(&from)) {
        l.* = .{ .from = from, .to = to, .way = if (x.way == .absolute) .absolute else .relative, .code = code, .sure = true };
        l.bound();
    }
    l.turned = c.time;
    // A motor or a ring is where the value is, so nothing has to be caught.
    const deed = Remote.read(l, c, if (sort == .onoff and l.way != .relative) .knob else sort, Remote.current(s, to), if (x.paint == .value and (live.wing == null or live.out != null)) .jump else m.takeover);
    switch (deed) {
        .nothing, .press => {},
        .on => |on| Remote.put(s, to, @floatFromInt(@intFromBool(on)), c.time),
        .set => |v| Remote.place(s, l, v),
        .by => |n| Remote.turn(s, l, n),
    }
    if (deed != .nothing and to == .setting) Ui.Automation.touch(ui, s, .{ .id = to.setting.id, .index = to.setting.index });
    ui.map.moved = Midi.now();
    if (x.job == .level) live.moved = Midi.now() else if (x.job != .master) live.moved = null;
    var buf: [16]u8 = undefined;
    switch (to) {
        .setting => |k| if (s.patch.find(k.id)) |module| live.say("{s} {s}", .{ panel.nameOf(module, k.index) orelse "", panel.valueOf(module, k.index, &buf) }),
        .tempo => live.say("TEMPO {d:.1}", .{s.engine.speed()}),
        else => {},
    }
}
// Push labels the right-hand buttons in descending order, with 1/4 at the bottom.
const divisions = [_]u32{ 80, 120, 160, 240, 320, 480, 640, 960 };
fn padBanks(kit: *const Module) u6 {
    return (Session.padCount(kit) - 1) / Drum.bank + 1;
}
fn choosePad(ui: *Ui, s: *Session, live: *Live, kit: *const Module, requested: u6) void {
    // A hardware kit may have a partial last bank.
    const pad = @min(requested, Session.padCount(kit) - 1);
    if (live.pad != pad or live.drum_id != kit.id) live.bank = 0;
    live.pad = pad;
    live.kit = (pad / Drum.bank) * Drum.bank;
    live.drum_id = kit.id;
    PushDrums.choose(ui, s, s.patch.find(kit.id) orelse return, pad);
}
fn followPad(s: *Session, live: *Live) void {
    if (!live.push1()) return;
    // When the selected track changes, Note follows its instrument. Keep
    // the melodic layout for the return trip. The input gate uses the same
    // distinction through PadPages.melodic.
    const kit = drumKit(s);
    if (live.melodic) live.page = if (kit != null) .keys else .steps;
    if (kit) |rack| {
        const pad: u6 = @intCast(@min(Session.padCount(rack) - 1, rack.chosen));
        if (rack.id != live.drum_id or live.pad != pad) {
            live.drum_id = rack.id;
            live.pad = pad;
            live.kit = (pad / Drum.bank) * Drum.bank;
            live.bank = 0;
        }
        if (live.page == .keys) live.bank = @min(live.bank, PushDrums.banks(s, rack, pad) -| 1);
    } else if (live.drum_id != 0) {
        live.drum_id = 0;
        live.bank = 0;
    }
}
fn bankKnobs(ui: *Ui, s: *Session, live: *Live, next: bool) void {
    const kit = if (live.push1() and live.page == .keys) drumKit(s) else null;
    const size: usize = if (live.xlDevice()) 24 else if (live.wing != null) 8 * @as(usize, ui.surfaces.wing.count) else 8;
    const last = if (kit) |rack| PushDrums.banks(s, rack, live.pad) -| 1 else if (device(ui, s, live)) |m| (knobsOf(m, null) -| 1) / size else 0;
    live.bank = if (next) @min(last, live.bank + 1) else @min(last, live.bank) -| 1;
}
fn trackGesture(s: *Session, live: *const Live, i: usize) bool {
    if (live.holds(.stop_held)) {
        Groups.stop(s, i);
    } else if (live.holds(.mute_held)) {
        flip(s, i, 2);
    } else if (live.holds(.solo_held)) {
        flip(s, i, 3);
    } else return false;
    return true;
}
fn noteGrid(s: *const Session, live: *const Live) bool {
    return live.push1() and (live.page == .keys or live.melodic) and s.strip().sort() == .midi;
}

fn scalePad(p: [2]u8) ?struct { root: bool, index: u8 } {
    if (p[1] < 5) {
        const index = p[1] * 8 + p[0];
        if (index < chrono.music.catalog.len) return .{ .root = false, .index = index };
    } else if (p[1] >= 6) {
        const index = (7 - p[1]) * 8 + p[0];
        if (index < 12) return .{ .root = true, .index = index };
    }
    return null;
}

fn chooseScale(ui: *Ui, s: *Session, p: [2]u8) void {
    const choice = scalePad(p) orelse return;
    const n = s.slot() orelse {
        ui.status = "Select or create a MIDI clip to choose its scale.";
        return;
    };
    const c = &n.clip;
    if (s.recording() or c.native_key != null) {
        ui.status = "Choose a MIDI clip outside recording with its own key.";
        return;
    }
    if (choice.root) {
        if (choice.index == c.settings.root) return;
        c.settings.root = @intCast(choice.index);
    } else {
        if (choice.index == c.settings.scale) return;
        c.settings.scale = @intCast(choice.index);
    }
    c.version +%= 1;
    s.commit();
}

fn bankAt(s: *const Session, p: [2]u8) ?[2]i32 {
    const col = @as(i32, p[0]) * 8;
    const row = @as(i32, p[1]) * 8;
    if (col >= tracksIn(s) or row >= Session.scenes) return null;
    return .{ @min(col, @max(0, tracksIn(s) - 8)), @min(row, Session.scenes - 8) };
}

fn press(ui: *Ui, s: *Session, live: *Live, c: *const Model.Control, hard: u7, time: u64) void {
    ui.status = "";
    const model = live.model();
    const shift = live.holds(.shift);
    const kit = if (c.job == .pad and (live.page == .keys or live.page == .steps)) drumKit(s) else null;
    ui.map.moved = Midi.now();
    if (live.apc64()) switch (c.job) {
        .dials => |index| {
            const mode = std.enums.fromInt(Apc.Strips, index) orelse return;
            if (mode == .sends and live.apc.strips == .sends)
                live.apc.send_index = @intCast(@mod(@as(i32, live.apc.send_index) + (if (shift) @as(i32, -1) else 1), Module.sends));
            live.apc.strips = mode;
            live.dials = switch (mode) {
                .device => .device,
                .pan => .pan,
                .sends => .send_a,
                else => .level,
            };
            if (mode == .device) live.bank = 0;
            live.apc.invalidate();
            live.forget();
            return;
        },
        .board => |b| {
            live.board = @fromBackingInt(@intCast(b));
            return;
        },
        .arm => |column| {
            const i = stripAt(s, live, column) orelse return;
            switch (live.board) {
                .mute => flip(s, i, 2),
                .solo => flip(s, i, 3),
                .stop => Groups.stop(s, i),
                else => armOrOpen(ui, s, i),
            }
            return;
        },
        .steps => {
            if (live.hold != null) Tracker.letGo(ui, s);
            live.hold = null;
            live.page = if (live.page == .steps) .session else .steps;
            turnPage(ui, s, live, 0);
            return;
        },
        .scene => |row| if (live.page == .steps and shift) {
            if (live.hold != null) Tracker.letGo(ui, s);
            live.hold = null;
            notes.setGrid(ui, divisions[row]);
            turnPage(ui, s, live, 0);
            return;
        },
        .halt => if (shift) return s.stopAll(),
        .tap => if (shift) return ui.toggleClick(s),
        else => {},
    };
    if (live.push1()) {
        if (c.job == .pad and live.overview) {
            const bank = bankAt(s, c.job.pad) orelse return;
            const dx = bank[0] - live.x;
            const dy = bank[1] - live.y;
            scroll(s, live, dx, dy);
            followFrame(ui, s, live, dx, dy);
            live.overview = false;
            return;
        }
        if (c.job == .scene and (live.overview or (live.page == .keys and s.strip().sort() != .midi))) return;
        if (c.job == .pad and live.holds(.scales) and kit == null and (live.page == .keys or live.page == .steps) and s.strip().sort() == .midi)
            return chooseScale(ui, s, c.job.pad);
        if (c.job == .scene and noteGrid(s, live) and !(live.page == .steps and shift)) {
            if (live.hold != null) Tracker.letGo(ui, s);
            live.hold = null;
            notes.setGrid(ui, divisions[c.job.scene]);
            turnPage(ui, s, live, 0);
            return;
        }
        if (c.job == .keys or c.job == .session or c.job == .mixer or c.job == .steps or c.job == .scales) {
            if (live.hold != null) Tracker.letGo(ui, s);
            live.hold = null;
            if (c.job != .scales) {
                live.overview = c.job == .session and shift;
                if (c.job != .keys) {
                    live.split = false;
                    live.melodic = false;
                }
            }
        }
    }
    switch (c.job) {
        .dj_dial, .dj, .none, .select_only, .mute_held, .solo_held, .swing, .drum_strip, .shift, .delete, .double, .touch, .level, .pan, .send, .master, .tempo, .knob, .dial, .walk_across, .walk_down => {},
        .repeat_held, .scales => {},
        .show_clip => Actions.clip(ui, s, shift),
        .double_loop => Actions.double(ui, s),
        .master_view => Actions.master(ui, s),
        .page_up, .page_down => move(ui, s, live, 0, if (c.job == .page_up) -1 else 1, true),
        .accent => live.accent = !live.accent,
        .stop_held => if (shift) s.stopAll(),
        .launch_timing => ui.nextLaunchTiming(s),
        .pad => |p| switch (live.page) {
            .session => pressClip(ui, s, live, p),
            .keys => switch (layoutKey(s, kit, live, p)) {
                .none, .hard => {},
                .alias => ui.status = Tracker.alias_warning,
                .note => |k| if (k.drum) |d| {
                    if (live.holds(.mute_held) or live.holds(.solo_held)) {
                        if (kit.?.kind == .pigeon) {
                            ui.status = "Set individual drum mutes on your MIDI instrument.";
                        } else PushDrums.toggle(s, s.patch.find(kit.?.id) orelse return, d, live.holds(.solo_held));
                    } else if (live.push1()) choosePad(ui, s, live, kit.?, d) else live.pad = d;
                } else if (live.split) {
                    live.degree = p[0] + (7 - p[1]) * 3;
                },
                .step => |k| pressStep(ui, s, kit, live, p, selectedPitch(s, kit, live) orelse return, live.at + k * notes.stepOf(ui), if (live.accent) 127 else 100),
            },
            .steps => if (rowPitch(s, kit, live, p[1])) |pitch| pressStep(ui, s, kit, live, p, pitch, live.at + p[0] * notes.stepOf(ui), if (live.accent) 127 else if (model.flat) 100 else hard),
            .mixer => pressBoard(ui, s, live, p),
        },
        .scene => |r| switch (live.page) {
            .session, .keys => {
                if (live.y + r < Session.scenes) {
                    const scene: usize = @intCast(live.y + r);
                    if (live.holds(.select_only)) s.show(.{ .strip = s.open.strip, .scene = scene }) else ui.fire(s, scene);
                }
            },
            .steps => {
                live.at = 0;
                turnPage(ui, s, live, r);
            },
            .mixer => if (r < 8) {
                live.board = @fromBackingInt(@intCast(r));
            },
        },
        .stop => |x| if (stripAt(s, live, x)) |i| Groups.stop(s, i),
        .select => |x| if (stripAt(s, live, x)) |i| {
            if (trackGesture(s, live, i)) return;
            if (live.xl != null and i != s.open.strip) live.bank = 0;
            if (i == s.open.strip and !ui.master and s.strips.items[i].group) ui.foldTrack(s, i) else ui.select(s, i);
        },
        .mute, .solo => |x| if (stripAt(s, live, x)) |i| {
            if (!trackGesture(s, live, i)) flip(s, i, if (c.job == .solo or (live.push1() and shift)) 3 else 2);
        },
        .arm => |x| if (stripAt(s, live, x)) |i| armOrOpen(ui, s, i),
        .dials => |d| if (d <= 4) {
            if (live.push1() and shift and d == 3) {
                const selected = if (live.page == .keys and drumKit(s) != null) drumKit(s) else device(ui, s, live);
                if (selected) |m| if (Ui.Lab.Starters.onPanel(s, m)) |id| {
                    Ui.Lab.press(ui, s, .{ .derive = id }, 0, 0, false);
                    return;
                };
                ui.status = "Select a device or drum pad with LAB+ to open its Protein.";
                return;
            }
            live.dials = if (live.push1() and d == 0 and shift) .send_b else @fromBackingInt(@intCast(d));
            live.moved = null;
        },
        .next_knobs, .last_knobs => bankKnobs(ui, s, live, c.job == .next_knobs),
        .next_device, .last_device => nextDevice(ui, s, live, if (c.job == .next_device) 1 else -1),
        .left, .right => move(ui, s, live, if (c.job == .left) -1 else 1, 0, shift),
        .up, .down => move(ui, s, live, 0, if (c.job == .up) -1 else 1, shift),
        .bank_left, .bank_right => if (live.push1() and live.dials == .device)
            bankKnobs(ui, s, live, c.job == .bank_right)
        else
            move(ui, s, live, if (c.job == .bank_left) -1 else 1, 0, true),
        .go_left => ui.step(s, -1, 0),
        .go_right => ui.step(s, 1, 0),
        .go_up => ui.step(s, 0, -1),
        .go_down => ui.step(s, 0, 1),
        .session => {
            live.page = if (live.page == .session and !model.has(.mixer)) .mixer else .session;
            if (live.push1()) live.dials = .level;
        },
        .keys => {
            const mode = live.keyMode().note(live.push1() and s.strip().sort() == .midi and drumKit(s) == null, shift);
            live.melodic = mode == .melody;
            live.split = mode == .split;
            live.page = if (live.melodic) .steps else .keys;
            if (live.push1()) if (drumKit(s)) |rack| {
                live.dials = if (rack.kind == .drums) .device else .level;
            };
        },
        .steps => live.page = .steps,
        .mixer => live.page = .mixer,
        .next_page => live.page = @fromBackingInt(@backingInt(live.page) +% 1),
        .board => |b| if (b < 8) {
            // Once more, and the clips are back.
            const same = live.page == .mixer and @backingInt(live.board) == b;
            live.page = if (same) .session else .mixer;
            live.board = @fromBackingInt(@intCast(b));
        },
        .play => if (shift and s.engine.playing.load(.monotonic)) s.backAll() else ui.playOrStop(s),
        .halt => if (s.engine.playing.load(.monotonic)) ui.playOrStop(s),
        .record => ui.say(s.record()),
        .launch => ui.start(s),
        .stop_all => s.stopAll(),
        .new_clip => if (shift and live.push1()) Actions.capture(ui, s) else ui.command(s, .new_clip),
        .undo => ui.command(s, if (shift) .redo else .undo),
        .redo => ui.command(s, .redo),
        .tap => s.tap(@as(f64, @floatFromInt(time)) / Midi.second()),
        .click => ui.toggleClick(s),
        .loop => Session.Timeline.toggleLoop(s),
        .before => Timeline.walk(ui, s, -1),
        .after => Timeline.walk(ui, s, 1),
        .write => Timeline.write(ui, s),
        .back => s.backAll(),
        .automation => Hands.yield(s),
        .seed => s.newSeed(),
        .next_lane => s.nextLane(),
    }
    followPad(s, live);
    // Another page has nothing in hand.
    if (live.page != .steps and live.page != .keys and live.hold != null) {
        live.hold = null;
        Tracker.letGo(ui, s);
    }
}
fn move(ui: *Ui, s: *Session, live: *Live, across: i32, below: i32, far: bool) void {
    const model = live.model();
    if (model.grid()[0] > 0) switch (live.page) {
        .keys, .steps => {
            if (across != 0) return turnPage(ui, s, live, if (far) 4 * across else across);
            if (drumKit(s)) |rack| {
                if (live.page == .keys) {
                    const bank = std.math.clamp(@as(i32, live.pad / Drum.bank) - below, 0, @as(i32, padBanks(rack)) - 1);
                    const pad: u6 = @intCast(@min(bank * Drum.bank + live.pad % Drum.bank, Session.padCount(rack) - 1));
                    if (live.push1()) {
                        choosePad(ui, s, live, rack, pad);
                    } else {
                        live.pad = pad;
                        live.kit = bank * Drum.bank;
                    }
                } else live.kit = std.math.clamp(live.kit - 4 * below, 0, @max(0, @as(i32, Session.padCount(rack)) - model.grid()[1]));
            } else live.octave = std.math.clamp(live.octave - below, -1, 8);
            return;
        },
        .session, .mixer => {},
    };
    scroll(s, live, across * (if (far) width(model) else 1), below * (if (far) height(model) else 1));
    if (live.push1() or live.apc64()) followFrame(ui, s, live, across, below);
}
fn flip(s: *Session, i: usize, index: u16) void {
    Hands.pick(s, .{ .id = s.strips.items[i].channel.id, .index = index }, @intFromBool(!switched(s, i, index)));
    s.balance();
}
/// Keys always go to the open track, so a MIDI track is armed by opening it.
fn armOrOpen(ui: *Ui, s: *Session, i: usize) void {
    if (s.strips.items[i].sort() == .audio) ui.arm(s, i) else ui.select(s, i);
}
fn nextDevice(ui: *Ui, s: *Session, live: *Live, by: i32) void {
    if (ui.view_locked) return;
    live.bank = 0;
    var all: [3 * Session.longest]u32 = undefined;
    var n: usize = 0;
    var room: [Session.longest]u32 = undefined;
    const i = s.open.strip;
    for ([_][]const u32{ s.devices(i, &room), &.{}, &.{} }) |some| for (some) |id| {
        all[n] = id;
        n += 1;
    };
    for (s.instrument(i, &room)) |id| {
        all[n] = id;
        n += 1;
    }
    for (s.chain(i, &room)) |id| {
        all[n] = id;
        n += 1;
    }
    if (n == 0) return;
    const now = if (device(ui, s, live)) |m| std.mem.findScalar(u32, all[0..n], m.id) else null;
    const to: i32 = if (now) |k| std.math.clamp(@as(i32, @intCast(k)) + by, 0, @as(i32, @intCast(n - 1))) else 0;
    ui.low = true;
    ui.show(s, all[@intCast(to)]);
}
fn pressClip(ui: *Ui, s: *Session, live: *Live, p: [2]u8) void {
    const spot = spotAt(s, live, p[0], p[1]) orelse return;
    const strip = &s.strips.items[spot.strip];
    if (strip.sort() == .back) return ui.select(s, spot.strip);
    if (trackGesture(s, live, spot.strip)) return;
    if (live.holds(.delete)) {
        if (s.at(spot)) |c| if (!c.recording() and Recorder.runOf(s, c.id()) == null) s.remove(spot);
        return;
    }
    if (live.holds(.double)) {
        const from = s.at(spot) orelse return;
        for (1..Session.scenes) |k| {
            const to = Session.Spot{ .strip = spot.strip, .scene = (spot.scene + k) % Session.scenes };
            if (s.at(to) == null) return ui.say(s.putClip(to, from));
        }
        return ui.say(error.TooManyClips);
    }
    // The other pages are about what was touched last.
    const select_only = live.holds(.shift) or live.holds(.select_only);
    if (ui.view == .grid or ((live.push1() or live.apc64()) and (select_only or !s.time.front))) {
        ui.master = false;
        s.show(spot);
        if (ui.view == .grid) {
            if (ui.focus != .clip and ui.focus != .track and ui.focus != .device) ui.focus = .clip;
            grid.reveal(ui, s);
        }
    } else if (spot.strip != s.open.strip) ui.select(s, spot.strip);
    if (!select_only) ui.say(s.press(spot));
}
fn pressBoard(ui: *Ui, s: *Session, live: *Live, p: [2]u8) void {
    const i = stripAt(s, live, p[0]) orelse return;
    switch (live.board) {
        .stop => return Groups.stop(s, i),
        .mute => return flip(s, i, 2),
        .solo => return flip(s, i, 3),
        .arm => return armOrOpen(ui, s, i),
        else => {},
    }
    const to = boardTarget(ui, s, live, p[0]) orelse return;
    const m = s.patch.find(to.setting.id) orelse return;
    const rows: i32 = live.model().grid()[1];
    const v = boardValue(live.board, rows - 1 - p[1], rows);
    Remote.put(s, to, m.shareAt(to.setting.index, @floatFromInt(v)), Midi.now());
    Ui.Automation.touch(ui, s, .{ .id = to.setting.id, .index = to.setting.index });
}

// What goes out.

const green = 0x00ff30;
const red = 0xff1010;
const white = 0xffffff;
const amber = 0xff9000;
const faint = 0x181818;
/// The colors on the screen are pale. A lamp needs more of them.
fn vivid(color: u32) u24 {
    const c = Model.parts(@truncate(color));
    const least = @min(c[0], c[1], c[2]);
    const top = @max(c[0], c[1], c[2]);
    if (top == 0) return 0;
    var out: u24 = 0;
    for (c) |x| {
        const v = @max(0, x * 4 - least * 3);
        out = out << 8 | @as(u24, @intCast(@divTrunc(v * 255, @max(1, top * 4 - least * 3))));
    }
    return out;
}
fn darker(color: u24, by: u32) u24 {
    const c = Model.parts(color);
    var out: u24 = 0;
    for (c) |x| out = out << 8 | @as(u24, @intCast(@divTrunc(@as(u32, @intCast(x)), by)));
    return out;
}
fn lampOf(color: u24, on: bool) Lamp {
    return if (on) .{ .color = color, .role = .on } else .{ .color = darker(color, 8), .role = .dim };
}
/// A row launches every track, including children of folded groups and tracks
/// outside the current bank. A pad covers one track or its folded family.
fn pushLaunchLamp(s: *const Session, scene: usize, track: ?usize) Lamp {
    const first = track orelse 0;
    const last = if (track) |i| (if (s.strips.items[i].group or Groups.folded(s, i)) Groups.end(s, i) else i + 1) else s.strips.items.len;
    const playing = s.engine.playing.load(.monotonic);
    var role = Role.dark;
    for (s.strips.items[first..last], first..) |*x, i| {
        if (x.under != 0) continue;
        const c = x.clips[scene] orelse continue;
        if (c.recording() or Recorder.runOf(s, c.id()) != null) return .{ .color = red, .role = .records, .beat = .pulse };
        if (role == .dark) role = .idle;
        // The audio thread may still be playing the previous launch until
        // the queued clip or stop reaches its quantization boundary.
        const current = x.current()[0] == c.id();
        if (x.launched == scene and !current) role = .waits;
        if (role != .waits and current and playing and !s.done(.{ .strip = i, .scene = scene })) role = .plays;
    }
    switch (role) {
        .plays => return .{ .color = green, .role = .plays, .beat = .pulse },
        .waits => return .{ .color = green, .role = .waits, .beat = .blink },
        .idle => {
            if (track) |i| return .{ .color = vivid(grid.colorAt(s, i)), .role = .idle };
            return .{ .color = if (scene == s.open.scene) 0xffff00 else 0x502000, .role = .idle };
        },
        else => return if (track != null and s.strips.items[first].armed) .{ .color = 0x400000, .role = .dim } else .{},
    }
}
fn clipLamp(s: *const Session, spot: Session.Spot) Lamp {
    const x = &s.strips.items[spot.strip];
    if (x.sort() == .back) return .{};
    if (s.at(spot)) |c| if (c.recording() or Recorder.runOf(s, c.id()) != null) return .{ .color = red, .role = .records, .beat = .pulse };
    return switch (grid.look(s, spot)) {
        .empty => if (x.armed) .{ .color = 0x400000, .role = .dim } else .{},
        .idle => .{ .color = vivid(grid.colorAt(s, spot.strip)), .role = .idle },
        .plays => .{ .color = green, .role = .plays, .beat = .pulse },
        .waits => .{ .color = green, .role = .waits, .beat = .blink },
    };
}
/// Everything about the open clip that the lamps of a page need, once and not for every
/// pad.
const Steps = struct {
    /// For each row and each step: nothing, a note that the sequencer plays, one that
    /// goes on, or one that begins.
    at: [Model.wide][Model.wide * 2]u2 = @splat(@splat(0)),
    long: u32 = 0,
    step: u32 = 1,
    /// The step that plays.
    head: ?u32 = null,

    fn see(ui: *Ui, s: *const Session, kit: ?*const Module, live: *const Live) Steps {
        var x = Steps{ .step = notes.stepOf(ui) };
        const n = s.slot() orelse return x;
        const c = &n.clip;
        x.long = @intCast(c.length());
        if (s.passed(c.id)) |t| {
            const when: u32 = @intFromFloat(@mod(t, @as(f64, @floatFromInt(x.long))));
            if (when >= live.at) x.head = (when - live.at) / x.step;
        }
        var rows: [Model.wide]?u7 = @splat(null);
        if (live.page == .keys) rows[0] = selectedPitch(s, kit, live) else for (rows[0..live.model().grid()[1]], 0..) |*r, i| r.* = rowPitch(s, kit, live, @intCast(i));
        if (c.sequencer) {
            const pass = clip.passOf(s, c);
            for (ui.work.sequenceAt(c, pass, clip.songOrigin(s))) |m| if (m.lane == s.lane()) x.put(live, &rows, gridPitch(kit, m.pitch), m.tick - pass * x.long, m.end - pass * x.long, 1);
        }
        for (c.notes()) |m| if (m.lane == s.lane()) x.put(live, &rows, gridPitch(kit, m.pitch), m.start, @as(i64, m.start) + m.length, 3);
        return x;
    }
    fn put(x: *Steps, live: *const Live, rows: *const [Model.wide]?u7, pitch: u7, start: i64, end: i64, what: u2) void {
        for (rows, &x.at) |r, *line_| if (r == pitch) {
            const from = @divFloor(start - live.at, x.step);
            const to = @divFloor(end - 1 - live.at, x.step);
            var k = @max(0, from);
            while (k <= to and k < line_.len) : (k += 1) line_[@intCast(k)] = @max(line_[@intCast(k)], if (k == from or what == 1) what else 2);
        };
    }
    fn lamp(x: *const Steps, row: usize, k: u32, when: u32, color: u24) Lamp {
        if (when >= x.long or k >= x.at[0].len) return .{};
        const here = x.head == k;
        return switch (x.at[row][k]) {
            0 => if (here) .{ .color = 0x505050, .role = .idle } else if ((when / x.step) % 4 == 0) .{ .color = faint, .role = .dim } else .{},
            1 => if (here) .{ .color = white, .role = .plays } else .{ .color = darker(color, 6), .role = .dim },
            2 => if (here) .{ .color = white, .role = .plays } else .{ .color = darker(color, 3), .role = .dim },
            3 => if (here) .{ .color = white, .role = .plays } else .{ .color = color, .role = .on },
        };
    }
};
fn padLamp(ui: *const Ui, s: *Session, kit: ?*const Module, live: *const Live, steps: *const Steps, p: [2]u8, pressed: bool) Lamp {
    const color = vivid(grid.colorAt(s, s.open.strip));
    if (live.overview) {
        const bank = bankAt(s, p) orelse return .{};
        return if (live.x == bank[0] and live.y == bank[1]) .{ .color = white, .role = .on } else .{ .color = 0x3080ff, .role = .idle };
    }
    if ((live.page == .keys or live.page == .steps) and kit == null and live.holds(.scales) and s.strip().sort() == .midi) {
        const choice = scalePad(p) orelse return .{};
        const c = &(s.slot() orelse return .{}).clip;
        const selected = choice.index == if (choice.root) @as(u8, c.settings.root) else @as(u8, c.settings.scale);
        return if (selected) .{ .color = white, .role = .on } else .{ .color = if (choice.root) amber else color, .role = .idle };
    }
    switch (live.page) {
        .session => {
            const spot = spotAt(s, live, p[0], p[1]) orelse return .{};
            if (live.push1() or live.apc64()) return pushLaunchLamp(s, spot.scene, spot.strip);
            return clipLamp(s, spot);
        },
        .keys => switch (layoutKey(s, kit, live, p)) {
            .none, .alias => return .{},
            .hard => |k| return if (pressed) .{ .color = white, .role = .plays } else .{ .color = darker(amber, 1 + (127 - @as(u32, k.velocity)) / 12), .role = if (k.velocity > 100) .on else .dim },
            .step => |k| return steps.lamp(0, k, live.at + k * steps.step, color),
            .note => |k| {
                if (pressed) return .{ .color = green, .role = .plays };
                if (k.drum) |d| if (live.push1()) {
                    const state = PushDrums.status(s, kit.?, d);
                    if (state.solo and !state.mute) return .{ .color = 0x2070ff, .role = .on };
                    if (state.mute) return .{ .color = red, .role = .on };
                    if (state.chosen) return .{ .color = white, .role = .on };
                    if (!state.present) return .{};
                };
                if (k.drum) |d| return if (d == live.pad) .{ .color = white, .role = .on } else .{ .color = darker(color, 2), .role = .idle };
                if (live.split and k.pitch == selectedPitch(s, kit, live)) return .{ .color = white, .role = .on };
                return if (k.root) .{ .color = color, .role = .on } else .{ .color = 0x303030, .role = .dim };
            },
        },
        .steps => {
            const pitch = rowPitch(s, kit, live, p[1]) orelse return .{};
            if (gridPitch(kit, pitch) != pitch) return .{};
            const x = steps.lamp(p[1], p[0], live.at + p[0] * steps.step, color);
            // The row of the root is easy to find.
            const root = kit == null and @mod(pitch - scaleOf(s)[0], 12) == 0;
            return if (x.role == .dark and root and live.at + p[0] * steps.step < steps.long) .{ .color = faint, .role = .dim } else x;
        },
        .mixer => {
            const i = stripAt(s, live, p[0]) orelse return .{};
            const track = vivid(grid.colorAt(s, i));
            const rows: i32 = live.model().grid()[1];
            const up = rows - 1 - p[1];
            switch (live.board) {
                .stop, .mute, .solo, .arm => {
                    const x = buttonLamp(ui, s, live, switch (live.board) {
                        .stop => .{ .stop = p[0] },
                        .mute => .{ .mute = p[0] },
                        .solo => .{ .solo = p[0] },
                        else => .{ .arm = p[0] },
                    });
                    // What is off only shows at the bottom.
                    return if (x.role == .dim and up > 0) .{} else x;
                },
                else => {},
            }
            const to = boardTarget(ui, s, live, p[0]) orelse return .{};
            const m = s.patch.find(to.setting.id) orelse return .{};
            const now = m.heard(to.setting.index);
            // As far as the value goes, from the bottom or from the middle.
            const v: f32 = @floatFromInt(boardValue(live.board, up, rows));
            const half = 50 / @as(f32, @floatFromInt(@max(1, rows - 1)));
            const lit = if (live.board != .pan) now >= v - half and (up > 0 or now > 0) else if (v == 0) true else if (v > 0) now >= v - 2 * half else now <= v + 2 * half;
            return if (!lit) .{} else if (live.board == .pan and v == 0) .{ .color = darker(track, 5), .role = .dim } else .{ .color = track, .role = .on };
        },
    }
}
/// The lamp of a button, by what it does.
fn buttonLamp(ui: *const Ui, s: *Session, live: *const Live, job: Job) Lamp {
    const plays = s.engine.playing.load(.monotonic);
    if (live.xlDevice()) switch (job) {
        .last_knobs => return lampOf(amber, live.bank > 0),
        .next_knobs => return lampOf(amber, if (device(ui, s, live)) |d| (live.bank + 1) * 24 < knobsOf(d, null) else false),
        else => {},
    };
    if (live.apc64()) switch (job) {
        .arm => |c| switch (live.board) {
            .mute => return buttonLamp(ui, s, live, .{ .mute = c }),
            .solo => return buttonLamp(ui, s, live, .{ .solo = c }),
            .stop => return buttonLamp(ui, s, live, .{ .stop = c }),
            else => {},
        },
        .board => |b| return lampOf(white, @backingInt(live.board) == b),
        .dials => |d| return lampOf(white, @backingInt(live.apc.strips) == d),
        .scene => |r| if (live.page == .steps and live.holds(.shift)) return lampOf(white, notes.stepOf(ui) == divisions[r]),
        else => {},
    };
    switch (job) {
        .dj => |data| {
            const key = Decks.Target.surface(ui.dj.pair, data) orelse return .{};
            return lampOf(green, Decks.current(s, key) > 0.5);
        },
        .dj_dial, .none, .pad => return .{},
        .scene => |r| {
            if (live.overview or (live.push1() and live.page == .keys and s.strip().sort() != .midi)) return .{};
            if (noteGrid(s, live) and !(live.page == .steps and live.holds(.shift)) and r < divisions.len)
                return lampOf(amber, notes.gridOf(ui) == divisions[r]);
            if (live.page == .mixer) return if (r < 8) lampOf(amber, @backingInt(live.board) == r) else .{};
            if (live.page == .steps) {
                const n = s.slot() orelse return .{};
                const page = sight(ui, live);
                return if (r * page < n.clip.length()) lampOf(white, live.at / page == r) else .{};
            }
            const scene = live.y + r;
            if (scene >= Session.scenes) return .{};
            if (live.page == .session and (live.push1() or live.apc64())) return pushLaunchLamp(s, @intCast(scene), null);
            var any = false;
            for (0..s.strips.items.len) |i| any = any or s.at(.{ .strip = i, .scene = @intCast(scene) }) != null;
            return if (any) .{ .color = 0x00a040, .role = .idle } else .{ .color = faint, .role = .dim };
        },
        .stop => |c| {
            const i = stripAt(s, live, c) orelse return .{};
            const on = for (s.strips.items[i..Groups.end(s, i)], i..) |*x, k| {
                if (live.push1() and (live.page == .session or live.page == .mixer)) {
                    if (x.under != 0) continue;
                    if (x.launched) |scene| {
                        if (!s.done(.{ .strip = k, .scene = scene })) break true;
                    } else if (plays and s.waits(k)) break true;
                    continue;
                }
                if (x.launched != null) break true;
            } else false;
            return lampOf(red, on);
        },
        .select => |c| {
            const i = stripAt(s, live, c) orelse return .{};
            if (live.push1() and (live.page == .session or live.page == .mixer)) {
                if (live.holds(.stop_held)) return buttonLamp(ui, s, live, .{ .stop = c });
                if (live.holds(.mute_held)) return lampOf(amber, switched(s, i, 2));
                // The upper row has no blue. Use its yellow solo lamp.
                if (live.holds(.solo_held)) return lampOf(0xffff00, switched(s, i, 3));
            }
            return if (i == s.open.strip and !ui.master) .{ .color = white, .role = .on } else .{ .color = darker(vivid(grid.colorAt(s, i)), 3), .role = .dim };
        },
        .mute => |c| {
            if (live.holds(.stop_held)) return buttonLamp(ui, s, live, .{ .stop = c });
            if (live.push1() and (live.page == .session or live.page == .mixer) and live.holds(.mute_held)) return lampOf(amber, switched(s, stripAt(s, live, c) orelse return .{}, 2));
            if (live.holds(.solo_held) or (live.push1() and live.holds(.shift))) return buttonLamp(ui, s, live, .{ .solo = c });
            return lampOf(amber, switched(s, stripAt(s, live, c) orelse return .{}, 2));
        },
        .solo => |c| return lampOf(0x2060ff, switched(s, stripAt(s, live, c) orelse return .{}, 3)),
        .arm => |c| {
            const i = stripAt(s, live, c) orelse return .{};
            const x = &s.strips.items[i];
            return switch (x.sort()) {
                .audio => lampOf(red, x.armed),
                .midi => lampOf(red, i == s.open.strip),
                else => .{},
            };
        },
        // These show the color of what they turn.
        .level, .pan, .dial => |c| return if (live.dials == .device and job == .dial) lampOf(white, targetOf(ui, s, live, job) != null) else .{ .color = vivid(grid.colorAt(s, stripAt(s, live, c) orelse return .{})), .role = .on },
        .send => |x| return if (targetOf(ui, s, live, job) != null) .{ .color = vivid(grid.colorAt(s, stripAt(s, live, x[0]) orelse return .{})), .role = .on } else .{},
        .knob => return lampOf(white, targetOf(ui, s, live, job) != null),
        .master, .tempo, .touch, .walk_across, .walk_down => return .{},
        .dials => |d| return lampOf(white, @backingInt(live.dials) == d),
        .bank_left, .bank_right => if (live.push1() and live.dials == .device) {
            const many = if (live.page == .keys and drumKit(s) != null)
                PushDrums.banks(s, drumKit(s).?, live.pad)
            else if (device(ui, s, live)) |m| (knobsOf(m, null) + 7) / 8 else 0;
            return lampOf(white, if (job == .bank_left) live.bank > 0 else live.bank + 1 < many);
        } else return buttonLamp(ui, s, live, if (job == .bank_left) .left else .right),
        .left => return lampOf(white, if (live.page == .session or live.page == .mixer) live.x > 0 else live.at > 0),
        .right => return lampOf(white, if (live.page == .session or live.page == .mixer) live.x + width(live.model()) < tracksIn(s) else if (s.slot()) |n| live.at + sight(ui, live) < n.clip.length() else false),
        .up, .page_up => return lampOf(white, (live.page != .session and live.page != .mixer) or live.y > 0),
        .down, .page_down => return lampOf(white, (live.page != .session and live.page != .mixer) or live.y + height(live.model()) < Session.scenes),
        .session => return lampOf(green, live.page == .session or live.page == .mixer and !live.model().has(.mixer)),
        .keys => return lampOf(0x2060ff, live.page == .keys or live.melodic),
        .steps => return lampOf(0xc030ff, live.page == .steps and !live.melodic),
        .repeat_held, .scales => return lampOf(amber, live.holds(job)),
        .master_view => return lampOf(white, ui.master),
        .show_clip => return lampOf(white, ui.low and ui.tab == .clip),
        .double_loop => return lampOf(white, s.slot() != null),
        .mixer => return lampOf(amber, live.page == .mixer),
        .board => |b| return lampOf(amber, live.page == .mixer and @backingInt(live.board) == b),
        .launch_timing => return lampOf(amber, s.quantize != .bar),
        .accent => return lampOf(amber, live.accent),
        .select_only, .stop_held, .mute_held, .solo_held, .shift, .delete, .double => return lampOf(if (job == .delete) red else white, live.holds(job)),
        .play => return if (plays) .{ .color = green, .role = .plays } else .{ .color = darker(green, 8), .role = .dim },
        .halt => return lampOf(white, !plays),
        .record => return if (s.recording()) .{ .color = red, .role = .records, .beat = .pulse } else .{ .color = darker(red, 8), .role = .dim },
        .click => return lampOf(0x2060ff, s.time.click.on),
        .loop => return lampOf(amber, s.time.loop.on),
        .write => return lampOf(red, s.chronicle.on()),
        .back => return lampOf(amber, Session.Timeline.returns(s)),
        .tap => return lampOf(white, plays and @mod(ui.beats, 1) < 0.2),
        else => return .{ .color = faint, .role = .dim },
    }
}
/// Lights one lamp to see whether it does, each in another color.
pub fn show(m: *Midi, out: u8, model: *const Model, c: *const Model.Control, i: usize) bool {
    const all = [_]struct { u24, Role }{ .{ red, .records }, .{ amber, .on }, .{ green, .plays }, .{ 0x00c0ff, .on }, .{ 0x4020ff, .on }, .{ 0xff20c0, .on }, .{ white, .on } };
    const x = all[i % all.len];
    return light(m, out, model, c, .{ .color = x[0], .role = x[1], .level = @intCast(16383 * (i % 8 + 1) / 8) }, true);
}
/// The message for one lamp. False if there is no room for it now.
fn light(m: *Midi, out: u8, model: *const Model, c: *const Model.Control, l: Lamp, firm: bool) bool {
    return lightTo(m, out, model, c, l, firm, null);
}
fn lightTo(m: *Midi, out: u8, model: *const Model, c: *const Model.Control, l: Lamp, firm: bool, wing: ?u32) bool {
    const at = c.light();
    const status = @as(u8, switch (at.kind) {
        .note => 0x90,
        .control => 0xb0,
        .bend => 0xe0,
        .pressure => return true,
    }) | at.channel;
    const v: u7 = switch (c.paint) {
        .none => return true,
        .onoff => if (l.role == .dark and firm and std.mem.eql(u8, model.name.text(), "Push")) 0 else if (@backingInt(l.role) >= @backingInt(Role.idle)) c.span[1] else c.span[0],
        .red_green => switch (l.role) {
            .dark => 0x0c,
            .dim => 0x1d,
            .idle, .on => 0x3f,
            .plays, .waits => 0x3c,
            .records => 0x0f,
        },
        .traffic => if (std.mem.startsWith(u8, model.name.text(), "monome grid")) switch (l.role) {
            .dark => 0,
            .dim => 15,
            .idle => 40,
            .on => 74,
            .plays, .waits => 127,
            .records => 97,
        } else switch (l.role) {
            .dark, .dim => 0,
            .idle, .on => 5,
            .plays, .waits => 1,
            .records => 3,
        },
        .colors => Model.nearest(&plain, l.color),
        .own => Model.nearest(model.colorsOf(), l.color),
        .mixed => {
            const p = Model.parts(l.color);
            return tellTo(m, out, model.mix.text(), &.{ .number = at.number, .channel = at.channel, .color = .{ @intCast(p[0] >> 1), @intCast(p[1] >> 1), @intCast(p[2] >> 1) } }, firm, wing);
        },
        .value => {
            if (at.kind == .bend) return sendTo(m, out, &.{ status, @intCast(l.level & 127), @intCast(l.level >> 7) }, firm, wing);
            const a: i32 = c.span[0];
            const b: i32 = c.span[1];
            const value: u7 = @intCast(a + @divTrunc((b - a) * l.level + 8191, 16383));
            return sendTo(m, out, &.{ status, at.number, value }, firm, wing);
        },
    };
    return sendTo(m, out, &.{ status, at.number, v }, firm, wing);
}
const plain = blk: {
    var all: [128]Model.Shade = undefined;
    for (&all, Model.palette, 0..) |*x, c, i| x.* = .{ .value = i, .color = c };
    break :blk all;
};
/// How many lamps change at once. The oldest device of all takes 400 messages in a
/// second, and the queue takes all of them.
const at_once = 40;

/// Called again and again, before the MIDI thread is told what belongs to the map.
pub fn tick(ui: *Ui, s: *Session, m: *Midi, taken: *[Midi.most][16][Remote.words]u64) void {
    const x = &ui.surfaces;
    if (x.wing.count != 0 and !x.wing.valid(m)) {
        x.wing.release(m);
        ui.status = "WING DAW control stopped. Check the USB ports and enable the group again.";
    }
    if (x.turns != m.turns) {
        settle(ui, s, m) catch |e| ui.say(e);
        x.turns = m.turns;
    }
    line_up(ui, s);
    for (x.live, 0..) |live, port| if (live) |l| {
        others(s, m, l, port);
        followPad(s, l);
        const kit = if (l.page == .keys or l.page == .steps) drumKit(s) else null;
        if (l.apc64() and l.page == .steps) turnPage(ui, s, l, 0);
        if (l.push1()) {
            if (l.page == .steps or kit != null or l.split) turnPage(ui, s, l, 0);
            // A release can reach the MIDI input while the UI queue is full.
            if (!m.repeat_down[port].load(.acquire)) {
                if (l.model().seek(.{ .kind = .control, .number = 56 })) |i| l.down.unset(i);
            }
            m.padRepeat(port, if (l.page == .keys and l.holds(.repeat_held) and s.strip().sort() == .midi) notes.stepOf(ui) else 0);
        }
        play(s, if (l.push1()) drumKit(s) else kit, m, l, port, &taken[port][0]);
        if (l.xl == null or XL.layer(l.xl.?.template)) claim(l, kit, port, taken);
        shine(ui, s, kit, m, l);
    };
}
/// A control that somebody has given to something in the song does only that.
fn others(s: *const Session, m: *Midi, live: *Live, port: usize) void {
    const was = live.others;
    live.others = .empty;
    for (s.remote.links.items) |*l| {
        // Two copies of a grid may exchange their numbered port names when
        // reconnected. Reserve a learned pad on the same input as the link.
        if (!m.accepts(&l.from, @intCast(port))) continue;
        if (l.from.xl_template) |template| if (live.xl == null or template != live.xl.?.template) continue;
        const at = Model.Address{ .kind = switch (l.from.kind) {
            .note => .note,
            .control => .control,
            .bend => .bend,
            .pressure => .pressure,
            else => continue,
        }, .channel = l.from.channel, .number = @intCast(l.from.number & 127) };
        if (live.model().seek(at)) |i| {
            live.others.set(i);
            live.down.unset(i);
        }
    }
    // Whoever gets one back does not know what it shows.
    var it = was.differenceWith(live.others).iterator(.{});
    while (it.next()) |i| live.shown[i] = null;
}
fn claim(live: *const Live, kit: ?*const Module, port: usize, taken: *[Midi.most][16][Remote.words]u64) void {
    const model = live.model();
    if (model.whole) {
        // Midi.playsAxis exempts playing pressure and bend at packet time.
        taken[port] = @splat(@splat(~@as(u64, 0)));
        return;
    }
    for (model.all()) |*c| {
        if (c.job == .drum_strip and live.page == .keys and kit == null) continue;
        const from = Remote.Source{ .channel = c.at.channel, .kind = switch (c.at.kind) {
            .note => .note,
            .control => .control,
            .bend => .bend,
            .pressure => .pressure,
        }, .number = c.at.number };
        var room: [6]usize = undefined;
        for (Remote.claims(&from, &room)) |k| for (0..16) |channel| {
            if (channel == c.at.channel or model.loose and c.at.kind != .bend) taken[port][channel][k / 64] |= @as(u64, 1) << @intCast(k % 64);
        };
    }
}
/// Tells the MIDI thread which pads are keys, so that they sound at once.
fn play(s: *const Session, kit: ?*const Module, m: *Midi, live: *Live, port: usize, mapped: *const [Remote.words]u64) void {
    const model = live.model();
    const push = live.push1();
    const prepare = push or live.page == .keys;
    var pages = Midi.PadPages{ .melodic = kit == null and s.strip().sort() == .midi };
    if (push and s.strip().sort() == .midi) {
        // A learned assignment always wins. Drums use the strip for banks.
        var buf: [6]usize = undefined;
        for ([_]Remote.Kind{ .pressure, .bend }) |kind| {
            const k = Remote.claims(&.{ .kind = kind, .channel = 0, .number = 0 }, &buf)[0];
            const mask = @as(u64, 1) << @intCast(k % 64);
            if (mapped[k / 64] & mask != 0) continue;
            if (kind == .pressure) pages.pressure = true else pages.bend = kit == null;
        }
    }
    var modifiers: u32 = 0;
    if (prepare and (kit != null or push)) {
        for (model.all(), 0..) |*c, i| {
            if (c.at.kind != .control or live.others.isSet(i)) continue;
            if (c.job == .select_only or kit != null and (c.job == .mute_held or c.job == .solo_held))
                modifiers = (modifiers << 8) | (@as(u32, c.at.number) + 1);
        }
    }
    m.pad_modifiers[port].store(modifiers, .monotonic);
    for (model.all(), 0..) |*c, i| {
        if (push and c.at.kind == .control and !live.others.isSet(i)) {
            const code = @as(u8, c.at.number) + 1;
            switch (c.job) {
                .keys => pages.note = code,
                .session => pages.session = code,
                .mixer => pages.mixer = code,
                .steps => pages.steps = code,
                .shift => pages.shift = code,
                .scales => pages.scales = code,
                else => {},
            }
        }
        if (c.job != .pad) continue;
        var pad = Midi.Pad{};
        if (prepare and !live.others.isSet(i)) switch (keyAt(s, kit, live, c.job.pad[0], c.job.pad[1])) {
            .none, .alias, .step => {},
            .note => |k| pad = .{ .on = true, .pitch = k.pitch, .velocity = if (live.accent) 127 else if (model.flat) 100 else 0, .editable = modifiers != 0 },
            .hard => |k| pad = .{ .on = true, .pitch = k.pitch, .velocity = k.velocity },
        };
        pad.page_key = push and pad.on;
        if (std.meta.eql(pad, live.keys[i])) continue;
        live.keys[i] = pad;
        m.pads[port][c.at.channel][c.at.number].store(@bitCast(pad), .monotonic);
    }
    if (push) m.padLayout(port, pages, live.keyMode());
}
/// The same channel and CC may mean two different things. Send template-
/// addressed LED frames, never raw control values that could hit another bank.
fn xlShine(ui: *Ui, s: *Session, m: *Midi, live: *Live, out: u8) void {
    const xl = &live.xl.?;
    if (!XL.layer(xl.template)) return;
    var lights = XL.Lights.init(xl.template);
    var next = live.shown;
    for (live.model().all(), 0..) |*c, i| {
        const index = XL.index(c.at) orelse continue;
        const lamp: Lamp = if (live.others.isSet(i)) .{ .role = .on, .color = amber } else buttonLamp(ui, s, live, c.job);
        if (next[i]) |old| if (std.meta.eql(old, lamp)) continue;
        const value: u7 = if (live.others.isSet(i)) 62 else if (index < 24)
            (if (targetOf(ui, s, live, c.job) == null) @as(u7, 12) else if (xl.template == XL.device) @as(u7, 63) else @as(u7, 60))
        else switch (lamp.role) {
            .dark => 12,
            .dim => 13,
            .records => 15,
            else => switch (c.job) {
                .mute, .record => 15,
                .solo => 62,
                else => if (xl.template == XL.device) @as(u7, 63) else @as(u7, 60),
            },
        };
        lights.put(index, value);
        next[i] = lamp;
    }
    if (lights.len == 8 or !m.surfaceMessage(out, xl.output, lights.message())) return;
    live.shown = next;
    xl.painted[@intFromBool(xl.template == XL.device)] = true;
}

fn shine(ui: *Ui, s: *Session, kit: ?*const Module, m: *Midi, live: *Live) void {
    const out = live.out orelse return;
    if (Midi.now() < live.ready) return;
    if (live.xl != null) return xlShine(ui, s, m, live, out);
    const apc = live.apc64();
    if (apc and !live.apc.ready(m, out)) {
        if (live.apc.phase == .waiting and live.apc.attempts == 3 and
            !live.apc.warned and since(live.apc.last_request) >= 1)
        {
            live.apc.warned = true;
            ui.status = "No APC64 reply. Check both DAW ports, then switch LIGHTS off and on.";
        }
        return;
    }
    const model = live.model();
    if (model.alive.len > 0 and since(live.alive) >= 1) {
        live.alive = Midi.now();
        _ = tell(m, out, model.alive.text(), &.{}, false);
    }
    const steps = if (live.page == .steps or live.page == .keys and (kit != null or live.split)) Steps.see(ui, s, kit, live) else Steps{};
    // While the song stands still, what waits blinks all the same.
    const beat = if (s.engine.playing.load(.monotonic)) ui.beats else @as(f64, @floatFromInt(Midi.now())) / Midi.second() * 2;
    var left: usize = at_once;
    for (model.all(), 0..) |*c, i| {
        if (c.paint == .none or live.others.isSet(i)) continue;
        if (apc and live.apc.view != 0 and (c.job == .pad or live.apc.view == 9)) continue;
        var l = Lamp{};
        if (c.paint == .value) {
            if (apc and c.job == .dial) {
                const col = c.job.dial;
                if (live.touches(col)) continue;
                const has = targetOf(ui, s, live, c.job) != null;
                const bipolar = live.apc.strips == .pan or (live.apc.strips == .channel and col == 1);
                const color = if (live.apc.strips == .channel or live.apc.strips == .device)
                    vivid(grid.colorAt(s, s.open.strip))
                else if (stripAt(s, live, col)) |track| vivid(grid.colorAt(s, track)) else 0;
                if (!live.apc.strip(m, out, col, if (has) Model.nearest(&plain, color) else 0, if (!has) 0 else if (bipolar) 3 else 1)) break;
                if (!has) {
                    live.shown[i] = null;
                    continue;
                }
            }
            // Nothing pulls at what somebody holds.
            if (live.shown[i] != null and since(live.links[i].turned) < 0.4 and c.way == .absolute) continue;
            if (c.job == .level and live.touches(c.job.level) or c.job == .master and live.touches(@intCast(@min(255, width(model))))) continue;
            if (targetOf(ui, s, live, c.job)) |to| l.level = @intFromFloat(@round(std.math.clamp(Remote.current(s, to), 0, 1) * 16383));
        } else l = if (c.job == .pad) padLamp(ui, s, kit, live, &steps, c.job.pad, live.down.isSet(i)) else buttonLamp(ui, s, live, c.job);
        if (apc) {
            if (live.shown[i]) |old| if (std.meta.eql(old, l)) continue;
            if (left == 0) break;
            const sent = if (c.job == .dial)
                live.apc.write(m, out, &.{ 0xe0 | @as(u8, c.at.channel), @intCast(l.level & 127), @intCast(l.level >> 7) })
            else
                live.apc.led(m, out, c, l, Model.nearest(&plain, l.color));
            if (!sent) break;
            live.shown[i] = l;
            left -= 1;
            continue;
        }
        switch (l.beat) {
            .still => {},
            .blink => if (@mod(beat * 2, 1) >= 0.5) {
                l = .{ .role = .dark };
            },
            // Lamps with few colors blink more slowly instead.
            .pulse => if (@mod(beat, 1) >= 0.5) {
                if (c.paint == .onoff or c.paint == .traffic or c.paint == .red_green) l = .{ .role = .dark } else l.color = darker(l.color, 3);
            },
        }
        l.beat = .still;
        // Where only the meaning shows, another color is no change, and the other way
        // round.
        switch (c.paint) {
            .onoff, .red_green, .traffic => l.color = 0,
            .colors, .own, .mixed => l.role = if (l.color == 0) .dark else .on,
            else => {},
        }
        if (live.shown[i]) |old| if (std.meta.eql(old, l)) continue;
        if (left == 0) break;
        if (!lightTo(m, out, model, c, l, false, if (live.wing) |w| w.destination else null)) break;
        live.shown[i] = l;
        left -= 1;
    }
    if (apc) {
        if (live.apc.view == 0) apcDisplay(ui, s, m, live, out);
    } else write(ui, s, m, live, out);
}
fn apcDisplay(ui: *const Ui, s: *Session, m: *Midi, live: *Live, out: u8) void {
    var buf: [96]u8 = undefined;
    var top = Apc.label(style.print(&buf, "T{d}-{d} S{d}-{d}", .{ live.x + 1, @min(tracksIn(s), live.x + 8), live.y + 1, live.y + 8 }));
    var bottom = Apc.label(style.print(&buf, "{s} {s}", .{ @tagName(live.apc.strips), @tagName(live.board) }));
    if (live.apc.strips == .sends) bottom = Apc.label(style.print(&buf, "Send {c} {s}", .{ @as(u8, 'A') + live.apc.send_index, @tagName(live.board) }));
    if (live.apc.strips == .device) bottom = Apc.label(style.print(&buf, "Device bank {d}", .{live.bank + 1}));
    if (live.page == .steps) {
        const first = live.at / notes.stepOf(ui) + 1;
        top = Apc.label(style.print(&buf, "Steps {d}-{d}", .{ first, first + 7 }));
        bottom = Apc.label(notes.stepName(ui));
    }
    for (0..8) |i| {
        const col: u8 = @intCast(i);
        if (!live.touches(col)) continue;
        const to = targetOf(ui, s, live, .{ .dial = col }) orelse break;
        const key = to.setting;
        const mod = s.patch.find(key.id) orelse break;
        var title: [Label.room + 8]u8 = undefined;
        const track = if (live.apc.strips == .channel or live.apc.strips == .device) s.open.strip else stripAt(s, live, col) orelse break;
        top = Apc.label(s.title(track, &title));
        var little: [16]u8 = undefined;
        bottom = Apc.label(style.print(&buf, "{s} {s}", .{ panel.nameOf(mod, key.index) orelse "", panel.valueOf(mod, key.index, &little) }));
        break;
    }
    live.apc.display(m, out, .{ top, bottom });
}
/// The letters on a device.
fn write(ui: *Ui, s: *Session, m: *Midi, live: *Live, out: u8) void {
    if (live.push1()) {
        if (!live.lcd.due()) return;
        var page = @import("push_lcd.zig").Page{};
        page.tracks = tracksIn(s);
        page.kit = drumKit(s);
        for (&page.columns, 0..) |*column, i| {
            const k: u8 = @intCast(i);
            column.strip = stripAt(s, live, k);
            if (live.dials == .device) {
                column.knob = knobAt(ui, s, live, k);
            } else if (targetOf(ui, s, live, .{ .dial = k })) |to| {
                column.knob = .{ .id = to.setting.id, .index = to.setting.index };
            }
        }
        for (0..11) |i| if (live.touches(@intCast(i))) {
            page.touch = i;
            break;
        };
        live.lcd.write(m, out, page.render(ui, s, live));
        return;
    }
    const model = live.model();
    for ([_][]const u8{ model.lines.names.text(), model.lines.values.text() }, &live.said, 0..) |text, *old, which| {
        if (text.len == 0) continue;
        var now: [128]u8 = @splat(' ');
        const cells: usize = model.lines.cells;
        const letters: usize = @min(now.len, model.lines.letters);
        for (0..cells) |i| {
            const from = i * letters / cells;
            const room = (i + 1) * letters / cells - from;
            var buf: [Label.room + 8]u8 = undefined;
            const said = cell(ui, s, live, @intCast(i), which == 0, &buf);
            // Neighbors do not touch.
            const n = @min(said.len, if (cells > 1) room -| 1 else room);
            @memcpy(now[from..][0..n], said[0..n]);
        }
        if (std.mem.eql(u8, &now, old)) continue;
        if (line(m, out, model, text, &now, false, if (live.wing) |w| w.destination else null)) old.* = now;
    }
}
fn line(m: *Midi, out: u8, model: *const Model, text: []const u8, letters: *const [128]u8, firm: bool, wing: ?u32) bool {
    const p = Phrase.read(text) catch return true;
    const all = letters[0..@min(letters.len, model.lines.letters)];
    if (!p.asks(.num)) return tellTo(m, out, text, &.{ .text = all }, firm, wing);
    const cells: usize = model.lines.cells;
    for (0..cells) |i| if (!tellTo(m, out, text, &.{ .number = @intCast(i), .text = all[i * all.len / cells .. (i + 1) * all.len / cells] }, firm, wing)) return false;
    return true;
}
fn cell(ui: *const Ui, s: *Session, live: *const Live, i: u8, name: bool, buf: *[Label.room + 8]u8) []const u8 {
    const model = live.model();
    var little: [16]u8 = undefined;
    if (model.lines.cells == 1) return if (name) s.title(s.open.strip, buf) else if (live.word_count > 0) live.words[0..live.word_count] else @tagName(live.page);
    const recent = live.moved != null and since(live.moved.?) < 2;
    const job: Job = if (recent) .{ .level = i } else .{ .dial = i };
    if (!recent and live.dials == .device) {
        const k = knobAt(ui, s, live, i) orelse return "";
        const m = s.patch.find(k.id).?;
        return if (name) panel.nameOf(m, k.index) orelse "" else style.print(buf, "{s}", .{panel.valueOf(m, k.index, &little)});
    }
    if (name) return s.title(stripAt(s, live, i) orelse return "", buf);
    const to = targetOf(ui, s, live, job) orelse return "";
    return style.print(buf, "{s}", .{panel.valueOf(s.patch.find(to.setting.id).?, to.setting.index, &little)});
}

/// Which clips the pads of a device are about, as a frame in the grid.
pub fn draw(ui: *Ui, s: *const Session) void {
    var n: usize = 0;
    for (ui.surfaces.live) |x| if (x) |live| {
        const model = live.model();
        if (model.grid()[0] == 0 or live.page != .session) continue;
        if (live.apc64() and (live.apc.phase != .active or live.apc.view != 0)) continue;
        defer n += 1;
        const first = stripAt(s, live, 0) orelse continue;
        var last = first;
        for (0..@intCast(width(model))) |k| last = stripAt(s, live, @intCast(k)) orelse break;
        // Returns stand elsewhere.
        while (last > first and s.strips.items[last].sort() == .back) last -= 1;
        const a = grid.cellAt(ui, s, .{ .strip = first, .scene = @intCast(live.y) });
        const b = grid.cellAt(ui, s, .{ .strip = last, .scene = @intCast(@min(Session.scenes - 1, live.y + model.grid()[1] - 1)) });
        const color = ([_]u32{ style.audio, style.cv, style.teal, style.red })[n % 4];
        const p = grid.shape(ui);
        const cells = style.Area{ .x = p.area.x, .y = p.cells - 2, .w = p.area.w, .h = p.stops - p.cells + 2 };
        ui.within(cells);
        defer ui.whole();
        const bottom = b.y + b.h + 2;
        for (0..2) |k| {
            const by: i32 = @intCast(k);
            ui.screen.frame(a.x - 2 + by, a.y - 2 + by, b.x + b.w - a.x + 4 - 2 * by, bottom - a.y + 2 - 2 * by, Screen.mix(style.deep, color, 6, 8));
        }
    };
}
/// The page of a device and what it shows, for the list of devices.
pub fn about(live: *const Live, buf: []u8) []const u8 {
    if (live.model().grid()[0] == 0) return style.print(buf, "TRACKS FROM {d}", .{live.x + 1});
    return switch (live.page) {
        .session => style.print(buf, "CLIPS {d}, {d}", .{ live.x + 1, live.y + 1 }),
        .keys => "KEYS",
        .steps => "STEPS",
        .mixer => "MIXER",
    };
}
test {
    _ = @import("../surface/shelf.zig");
    _ = @import("surfaces_tests.zig");
    _ = @import("push_tests.zig");
    _ = @import("push_session_nav_tests.zig");
    _ = @import("push_actions_tests.zig");
    _ = @import("push_mapping_tests.zig");
    _ = @import("additional_controller_tests.zig");
    _ = @import("apc64_tests.zig");
    _ = @import("xl_tests.zig");
}
