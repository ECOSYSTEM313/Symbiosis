//! Map mode: everything that a MIDI device can turn or press is blue. A click
//! chooses one of them, and the next control that somebody moves belongs to it.
//! What is joined stands at the left, instead of the browser. This also does
//! what the controls ask for, in this mode and outside of it.
const std = @import("std");
const chrono = @import("clip");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Midi = @import("../midi.zig");
const Minilogue = @import("../minilogue.zig");
const Synth = @import("../synth_editor.zig");
const Label = @import("../../rack/label.zig");
const Drum = @import("../../rack/drum.zig");
const Module = @import("../../rack/module.zig");
const Remote = Session.Remote;
const Options = @import("../options.zig");
const Target = Remote.Target;
const Link = Remote.Link;
const Call = Remote.Call;
const Screen = @import("../screen.zig");
const style = @import("style.zig");
const panel = @import("panel.zig");
const grid = @import("grid.zig");
const devices = @import("devices.zig");
const Plugin = Module.Plugin;
const Area = style.Area;
const Map = @This();

/// Where the list begins, and how tall its lines are. The chosen one has more.
const head = 78;
const line = 34;
const more = 36;
/// Commands that have no place on the screen. Those about takes only show up
/// while a sound clip is open.
const extra = [_]Target{ .left, .right, .up, .down, .launch, .{ .version = .older }, .{ .version = .newer } } ++ about_takes;
const about_takes = [_]Target{ .{ .takes = .earlier }, .{ .takes = .later }, .{ .takes = .back }, .{ .takes = .on }, .{ .takes = .use }, .{ .takes = .everywhere }, .{ .takes = .sooner }, .{ .takes = .farther }, .{ .use = 0 } };

/// Gesture history belongs to a single physical input and MIDI channel.
const Gesture = struct {
    last_cc: ?u14 = null,
    last_time: u64 = 0,
    key: bool = false,
    key_time: ?u64 = null,
    number_time: ?u64 = null,
    xd_time: ?u64 = null,
    xd_next: u32 = 0,
    xd_low: u3 = 0,
    fn recent(then: ?u64, now: u64, within: f64) bool {
        const t = then orelse return false;
        return now >= t and @as(f64, @floatFromInt(now - t)) < within * Midi.second();
    }
    /// The xd sends low bits *first*. One CC 63 belongs only to the next
    /// knob on this port and channel, including across separate USB packets.
    fn xd(g: *Gesture, c: *const Call) ?u10 {
        const at = g.xd_time;
        g.xd_time = null;
        if (c.kind != .control) return null;
        if (c.number == 63) {
            g.last_cc = null;
            if (c.value <= 7) {
                g.xd_time = c.time;
                g.xd_next = c.ordinal +% 1;
                g.xd_low = @intCast(c.value);
            }
            return null;
        }
        if (!Module.Courier.xdCCNumber(c.number)) return null;
        g.last_cc = null;
        const low = if (g.xd_next == c.ordinal and recent(at, c.time, 0.010)) g.xd_low else 0;
        return @intCast(c.value << 3 | low);
    }
};

on: bool = false,
chosen: ?Target = null,
/// How far the list is scrolled, how long it is, and whether it should go to
/// the chosen one.
under: i32 = 0,
tall: i32 = 0,
seek: bool = false,
/// When a control moved something last. The history keeps it once it rests.
moved: ?u64 = null,
gestures: [Midi.most][16]Gesture = @splat(@splat(.{})),
input_turns: ?u32 = null,
inputs: [Midi.most]Midi.Slot = @splat(.{}),
/// Puts together what comes in several messages.
ears: [Midi.most][16]Remote.Ear = @splat(@splat(.{})),
/// Whose lamps are lit by us.
lights: u32 = 0,

/// What a click would turn or press, if a device can do the same.
pub fn targetOf(s: *const Session, action: Ui.Action) ?Target {
    const all = s.strips.items;
    const to: Target = switch (action) {
        .dj => |a| if (a == .deck) .{ .dj = a.deck } else if (a == .wave) .{ .dj = .{ .op = .jog, .number = a.wave } } else return null,
        .set_list => |a| switch (a) {
            .control => |op| .{ .show = op },
            .select, .launch => |id| .{ .section = id },
            else => return null,
        },
        .play => .play,
        .record => .record,
        .song_lanes => .song_lanes,
        .lane_range => .lane_range,
        .lane_smooth => .lane_smooth,
        .lane_reset => .lane_reset,
        .warp_edit => |a| if (a == .open) .warp_edit else return null,
        .recall => |a| if (a == .open) .recall else return null,
        .tempo => .tempo,
        .tap => .tap,
        .follow => .follow,
        .board => |p| switch (p) {
            .widget => |w| switch (w) {
                .knob => |k| .{ .setting = .{ .id = k.id, .index = @intCast(k.index) } },
                else => return null,
            },
            .sequence => |op| switch (op) {
                .step => |n| .{ .step = n },
                .sequence => .{ .sequence = .toggle },
                .page => |by| .{ .sequence = if (by < 0) .previous else .next },
                .lane => |by| .{ .sequence = if (by < 0) .lower else .higher },
            },
            .value => |pos| blk: {
                const slot = pos.get(s);
                const m = slot.resolve(s) orelse return null;
                break :blk .{ .setting = .{ .id = m.id, .index = slot.index } };
            },
            else => return null,
        },
        .knob, .learn => |k| .{ .setting = .{ .id = k.id, .index = @intCast(k.index) } },
        .choice => |c| .{ .setting = .{ .id = c.setting.id, .index = @intCast(c.setting.index) } },
        .fader => |id| .{ .setting = .{ .id = id, .index = 0 } },
        .power => |id| .{ .power = id },
        .cell, .launch => |spot| .{ .clip = .{ .id = all[spot.strip].module.id, .scene = @intCast(spot.scene) } },
        .stop => |i| .{ .stop = all[i].module.id },
        .arm => |i| .{ .arm = all[i].module.id },
        .scene => |i| .{ .scene = @intCast(i) },
        .stop_all => .stop_all,
        .seed => .seed,
        .part => .part,
        .style => |by| if (by < 0) .earlier else .later,
        .voice => |i| .{ .lane = @intCast(i) },
        .clip_knob => |h| .{ .handle = h },
        .takes => |deed| .{ .takes = deed },
        // Its name stands for the take, whichever one is chosen, and its buttons
        // for what is done with the chosen one.
        .take_of => |t| blk: {
            const c = s.sound() orelse return null;
            if (t.index >= c.comp.count) return null;
            const deed: Session.Takes.Deed = switch (t.what) {
                .lane, .name => break :blk .{ .use = c.comp.takes[t.index].number },
                .listen => .listen,
                .mute => .mute,
                .like => .like,
                .remove => .remove,
            };
            if (t.index != c.comp.chosen) return null;
            break :blk .{ .takes = deed };
        },
        .bounce => .bounce,
        .apart => |what| switch (what) {
            .all => .{ .apart = .all },
            .voice => .{ .apart = .voice },
            .drums => .{ .apart = .drums },
            else => return null,
        },
        .option => |o| .{ .option = @backingInt(o.id) },
        .mode => .{ .mode = all[s.open.strip].module.id },
        .next_mode => |i| .{ .mode = all[i].module.id },
        .version => |press_of| switch (press_of) {
            .act => |deed| .{ .version = deed },
            .back => .{ .version = .look },
            .settle => .{ .version = .restore },
            else => return null,
        },
        .regain => .yield,
        .click => .{ .time = .click },
        .count => .{ .time = .count },
        .timeline => |what| switch (what) {
            .edit => |operation| .{ .time = operation },
            .looping => .{ .time = .loop },
            .punch => .{ .time = .punch },
            .write => .{ .time = .write },
            .back_all => .{ .time = .back },
            .back => |i| .{ .home = all[i].module.id },
            .walk => |by| .{ .time = if (by < 0) .before else .after },
            .add_mark => .{ .time = .mark },
            .add_tempo => .{ .time = .tempo },
            .meter => .{ .time = .meter },
            .clear_meter => .{ .time = .clear_meter },
            else => return null,
        },
        .ride => |x| if (x == .knob) .{ .setting = .{ .id = x.knob.id, .index = x.knob.index } } else return null,
        else => return null,
    };
    return if (Remote.sortOf(s, to) == null) null else to;
}
pub fn choose(ui: *Ui, to: Target) void {
    ui.map.chosen = to;
    ui.map.seek = true;
    ui.map.gestures = @splat(@splat(.{}));
}
pub fn flip(ui: *Ui) void {
    Ui.Board.cancel(ui);
    ui.map.on = !ui.map.on;
    ui.map.chosen = null;
    ui.map.gestures = @splat(@splat(.{}));
}
/// Takes the control away from what is chosen. True if it had one.
pub fn unlink(ui: *Ui, s: *Session) bool {
    const to = ui.map.chosen orelse return false;
    if (s.remote.find(to) == null) return false;
    s.remote.remove(to);
    return true;
}
/// Goes to where a target is.
pub fn visit(ui: *Ui, s: *Session, to: Target) void {
    if (ui.navigationBlocked()) return;
    switch (to) {
        .step, .sequence => {
            ui.visit(s, .controls);
            ui.controls_page.page = .steps;
        },
        .show, .section => {
            if (to == .section) ui.set_list.selected = to.section;
            Ui.Show.open(ui, s);
        },
        .setting => |x| {
            open(ui, s, x.id);
            const m = s.patch.find(x.id) orelse return;
            if (m.kind == .drums and x.index < m.params.len and x.index != Drum.legacy) m.chosen = @intCast(Drum.padAt(x.index));
        },
        .power => |id| open(ui, s, id),
        .clip => |x| if (stripOf(s, x.id)) |i| {
            ui.master = false;
            ui.visit(s, .grid);
            s.show(.{ .strip = i, .scene = x.scene });
            grid.reveal(ui, s);
        },
        .stop, .arm, .home, .mode => |id| if (stripOf(s, id)) |i| ui.select(s, i),
        .scene => |i| {
            ui.visit(s, .grid);
            s.show(.{ .strip = s.open.strip, .scene = i });
            grid.reveal(ui, s);
        },
        .time => |deed| if (deed != .click and deed != .count) ui.visit(s, .timeline),
        .seed, .part, .earlier, .later, .lane, .takes, .use, .handle, .apart => ui.tab = .clip,
        .bounce, .option => {
            ui.low = true;
            ui.tab = .bounce;
        },
        .version => Ui.Past.open(ui),
        else => {},
    }
}
/// Opens the track of a module, and shows its panel. The mixer has its own.
fn open(ui: *Ui, s: *Session, id: u32) void {
    const m = s.patch.find(id) orelse return;
    if (ui.view == .controls) ui.visit(s, .grid);
    const home = if (m.parent != 0) m.parent else id;
    const i = s.stripOf(home) orelse s.strips.items.len;
    if (i != devices.strip(ui, s)) ui.select(s, i);
    if (m.kind == .channel or m.kind == .out) return;
    ui.low = true;
    ui.show(s, home);
    const pads = s.patch.find(home).?;
    if (pads != m) pads.chosen = m.pad;
}
fn stripOf(s: *const Session, id: u32) ?usize {
    for (s.strips.items, 0..) |*x, i| if (x.module.id == id) return i;
    return null;
}

/// Which way comes next, of those that make sense for this kind of control.
pub fn nextWay(s: *const Session, l: *Link) void {
    const sort = Remote.sortOf(s, l.to) orelse return;
    const all: []const Remote.Way = switch (l.from.kind) {
        .control => if (sort == .onoff) &.{ .toggle, .absolute } else if (l.from.xd()) &.{ .absolute, .toggle } else &.{ .absolute, .toggle, .relative },
        .note => if (sort == .knob) &.{ .toggle, .absolute, .press } else &.{ .toggle, .absolute },
        .program => &.{.toggle},
        .fine, .nrpn, .rpn => if (sort == .onoff) &.{ .toggle, .absolute } else &.{ .absolute, .toggle },
        .bend, .pressure, .touch => &.{ .absolute, .toggle },
    };
    const now = std.mem.findScalar(Remote.Way, all, l.way) orelse all.len - 1;
    l.way = all[(now + 1) % all.len];
}
fn wayName(l: *const Link, sort: Remote.Sort) []const u8 {
    if (sort == .onoff) return if (l.way == .absolute) "HOLD" else if (l.way == .toggle) "SWITCH" else "ENDLESS";
    return switch (l.way) {
        .absolute => if (l.from.kind == .note) "HOW HARD" else "KNOB",
        .toggle => if (sort == .choice) "NEXT ONE" else "SWITCH",
        .relative => "ENDLESS",
        .press => "PRESSURE",
    };
}

fn active(ui: *const Ui, m: *const Midi, f: *const Remote.Source, port: u8) bool {
    if (!m.accepts(f, port)) return false;
    if (f.xd() and !Minilogue.isPort(m.slots.getPtrConst(.in).items[port].name.text(), .in)) return false;
    return f.xl_template == null or f.xl_template == Ui.Surfaces.xlTemplate(ui, port);
}
fn fits(ui: *const Ui, m: *const Midi, l: *const Link, c: *const Call) bool {
    const f = &l.from;
    const presses = l.way == .press and f.kind == .note and c.kind == .touch;
    if (f.kind != c.kind and !presses or f.channel != c.channel or f.number != c.number) return false;
    return active(ui, m, f, c.port);
}
/// Detach a port for testing. Its controls may return in different positions.
pub fn pauseInput(ui: *Ui, s: *Session, m: *Midi, port: u8) void {
    _ = hear(ui, s);
    resetInput(ui, s, m, port);
}
/// Safe during ordered template dispatch. Do not consume the next queued event.
pub fn resetInput(ui: *Ui, s: *Session, m: *Midi, port: u8) void {
    resetSlot(ui, s, &m.slots.getPtr(.in).items[port], port);
}
fn resetSlot(ui: *Ui, s: *Session, slot: *const Midi.Slot, port: usize) void {
    ui.map.ears[port] = @splat(.{});
    ui.map.gestures[port] = @splat(.{});
    for (s.remote.links.items) |*l| {
        if (!slot.accepts(&l.from)) continue;
        if (l.held and l.to == .dj) Ui.DJ.letGo(s, l.to.dj);
        if (l.held and l.way == .absolute and Remote.sortOf(s, l.to) == .onoff)
            turn(ui, s, l.to, l.low > l.high);
        if (l.way == .press and l.held) Remote.place(s, l, l.low);
        l.* = l.fresh();
    }
}
/// Release held controls against the old identity before a reused slot can play.
fn syncInputs(ui: *Ui, s: *Session, m: *Midi) void {
    if (ui.map.input_turns == m.turns) return;
    ui.map.input_turns = m.turns;
    for (m.slots.getPtr(.in).slice(), 0..) |*slot, i| {
        const old = &ui.map.inputs[i];
        if (old.endpoint != slot.endpoint or old.unique != slot.unique or old.use.remote != slot.use.remote) {
            if (old.endpoint != 0) resetSlot(ui, s, old, i);
            old.* = slot.*;
        }
    }
}
/// Does what devices ask for. True if there was anything.
pub fn hear(ui: *Ui, s: *Session) bool {
    const m = ui.midi orelse return false;
    syncInputs(ui, s, m);
    var any = false;
    while (m.calls.pop()) |c| {
        const slot = &m.slots.getPtr(.in).items[c.port];
        if (c.endpoint != slot.endpoint or slot.endpoint == 0 or !slot.use.remote) continue;
        any = true;
        if (c.xl_template) |template| {
            Ui.Surfaces.xlChanged(ui, s, m, c.port, template);
            continue;
        }
        const gesture = &ui.map.gestures[c.port][c.channel];
        if (ui.discovery.listening and ui.discovery.input.?.slot == c.port) {
            gesture.xd_time = null;
            continue;
        }
        var xd: ?u10 = null;
        if (Minilogue.isPort(slot.name.text(), .in)) {
            xd = gesture.xd(&c);
            // The low byte is never a learnable knob, nor CC 31's LSB.
            if (c.kind == .control and c.number == 63) continue;
        }
        Ui.Surfaces.xlBefore(ui, s, m, &c);
        if (c.apc_report) |report| {
            Ui.Surfaces.apcReport(ui, s, m, c.port, report, c.time);
            continue;
        }
        if (Ui.Maker.hear(ui, s, &c)) continue;
        const learns = ui.map.on and ui.map.chosen != null;
        // What the song says about a control comes before what its device does with it.
        if (learns) learn(ui, s, m, &c, xd != null) else if (!obey(ui, s, m, &c, xd, false)) _ = Ui.Surfaces.hear(ui, s, m, &c);
        if (xd != null) continue;
        const whole = ui.map.ears[c.port][c.channel].hear(&c) orelse continue;
        if (learns) refine(ui, s, m, &whole) else _ = obey(ui, s, m, &whole, null, c.number == 38 or c.number == 96 or c.number == 97);
    }
    return any;
}
fn learned(ui: *const Ui, m: *const Midi, c: *const Call) Remote.Source {
    const slot = &m.slots.getPtrConst(.in).items[c.port];
    return .{
        .device = slot.name,
        .input = slot.unique,
        .manual = true,
        .xl_template = Ui.Surfaces.xlTemplate(ui, c.port),
        .channel = c.channel,
        .kind = c.kind,
        .number = c.number,
    };
}
fn learn(ui: *Ui, s: *Session, m: *Midi, c: *const Call, xd: bool) void {
    const to = ui.map.chosen.?;
    const sort = Remote.sortOf(s, to) orelse return;
    if (!xd and ui.map.passes(c)) return;
    // The number of a parameter need not come again with every value.
    if (c.kind == .control and (c.number == 6 or c.number == 38)) if (s.remote.find(to)) |l| if (l.from.kind.numbered() and l.from.channel == c.channel and active(ui, m, &l.from, c.port)) return;
    var from = learned(ui, m, c);
    if (xd) from.top = 1023;
    const l = s.remote.join(s.engine.alloc, from, to, sort) catch |e| return ui.say(e);
    // Several successive low-bit changes can have the same upper byte.
    if (!xd) l.sense(c);
    l.before_time = c.time;
    ui.map.seek = true;
    ui.map.moved = Midi.now();
}
/// Several messages were one. The first of them may have been taken for a knob.
fn refine(ui: *Ui, s: *Session, m: *Midi, c: *const Call) void {
    const to = ui.map.chosen.?;
    const sort = Remote.sortOf(s, to) orelse return;
    var from = learned(ui, m, c);
    if (c.kind == .fine) {
        const l = s.remote.find(to) orelse return;
        from.kind = .control;
        // Its other half has to come at once, or this is a knob of its own.
        const at = l.before_time orelse return;
        if (!l.from.same(&from) or @as(f64, @floatFromInt(c.time -| at)) > 0.01 * Midi.second()) return;
        l.from.kind = .fine;
        if (l.way == .relative) l.way = .absolute;
        return;
    }
    from.top = 127;
    // Whoever has asked for a parameter long ago may turn an ordinary knob now.
    const asked = Gesture.recent(ui.map.gestures[c.port][c.channel].number_time, c.time, 0.05);
    if (!asked and (s.remote.find(to) == null or !s.remote.find(to).?.from.same(&from))) return;
    const l = s.remote.join(s.engine.alloc, from, to, sort) catch |e| return ui.say(e);
    grow(l, c.value);
    ui.map.seek = true;
    ui.map.moved = Midi.now();
}
/// Nobody says how far a parameter goes. It is learned from the largest value.
fn grow(l: *Link, value: u14) void {
    if (value <= l.from.top) return;
    // One that only sends its coarse half goes all the way.
    l.from.top = for ([_]u14{ 127, 255, 1023, 4095 }) |x| {
        if (value <= x and value & 127 != 0) break x;
    } else 16383;
}
/// Whether a message is only part of another one, or the end of one.
fn passes(x: *Map, c: *const Call) bool {
    const ear = &x.gestures[c.port][c.channel];
    defer {
        ear.last_cc = if (c.kind == .control) c.number else null;
        ear.last_time = c.time;
    }
    switch (c.kind) {
        .note => {
            ear.key_time = c.time;
            ear.key = c.value > 0;
        },
        // A key that is held is also pressed.
        .touch => return true,
        .pressure => if (ear.key or Gesture.recent(ear.key_time, c.time, 0.3)) return true,
        .control => {
            // The finer half of a knob that speaks twice.
            if (c.number >= 32 and c.number < 64 and ear.last_cc == c.number - 32 and Gesture.recent(ear.last_time, c.time, 0.01)) return true;
            if (c.number >= 98 and c.number <= 101) {
                ear.number_time = c.time;
                return true;
            }
            if ((c.number == 6 or c.number == 38) and Gesture.recent(ear.number_time, c.time, 0.05)) return true;
        },
        else => {},
    }
    // Something was let go of.
    return c.value == 0;
}
fn obey(ui: *Ui, s: *Session, m: *Midi, c: *const Call, xd: ?u10, nrpn_complete: bool) bool {
    var any = false;
    // Another version of the song has links of its own, so that comes last.
    var after: std.EnumMap(@FieldType(Target, "version"), ?bool) = .{};
    for (s.remote.links.items) |*l| {
        if (!fits(ui, m, l, c)) continue;
        any = true;
        const sort = Remote.sortOf(s, l.to) orelse continue;
        ui.map.moved = Midi.now();
        var here = c.*;
        const input = m.slots.getPtrConst(.in).items[c.port].name.text();
        const page = @import("widget.zig").directPage(s, l, input);
        const slot = if (page) |p| &p.state.courier.config.slots[l.to.setting.index] else null;
        if (slot != null and slot.?.mode == .dm_nrpn) {
            // DeepMind panel data is bounded at 255. A first CC 6 alone
            // would create a false 0/128 crossing before CC 38 arrives.
            if (!nrpn_complete or c.value > 255) continue;
            here.value = Module.Courier.dmValue(@intCast(c.value));
        } else if (l.from.xd()) {
            // Convert only this link. A legacy link on the same controller
            // must still get the original seven-bit value.
            here.kind = .fine;
            here.value = Module.Courier.xdCCValue(xd orelse continue);
        } else if (c.kind.numbered()) {
            grow(l, c.value);
            here.value = @intCast((@as(u32, c.value) * 16383 + l.from.top / 2) / l.from.top);
        }
        if (l.to == .dj and here.value == 0) Ui.DJ.letGo(s, l.to.dj);
        const binary = if (slot) |control| control.mode == .pro800_switch or
            (control.mode == .cc and control.number == 65 and control.style == .button and Synth.Model.opsix.matches(input, .in)) else false;
        // PRO switches and opsix glide mode cannot sweep for pickup.
        // Both 64 (legato) and 127 (on) are active for opsix CC 65.
        if (binary) here.value = if (c.value >= 64) 127 else 0;
        const deed = Remote.read(l, &here, sort, Remote.current(s, l.to), if (binary) .jump else m.takeover);
        // The control shows this by itself, or it has switched off its lamp.
        l.lit = if (sort == .knob and l.way == .absolute and c.kind != .note and c.kind != .touch) here.value else null;
        l.turned = c.time;
        if (l.to == .version) {
            switch (deed) {
                .press => after.put(l.to.version, null),
                .on => |to| after.put(l.to.version, to),
                else => {},
            }
            continue;
        }
        switch (deed) {
            .nothing => {},
            .press => press(ui, s, l.to, c),
            .on => |to| turn(ui, s, l.to, to),
            .set => |v| if (page) |p| {
                const index = l.to.setting.index;
                const bank = p.state.courier;
                const old = p.baseNearest(index);
                // Receiving just the high seven bits of a value we already
                // have should leave the fine position intact.
                const keep = bank.config.slots[index].mode == .pro800_cc and old >> 7 == c.value and v == c.share();
                bank.beginInput(index);
                Remote.place(s, l, if (keep) p.shareAt(index, @floatFromInt(old)) else v);
                bank.endInput(index, @intCast(p.baseNearest(index)));
            } else Remote.place(s, l, v),
            .by => |n| Remote.turn(s, l, n),
        }
        if (deed != .nothing and l.to == .setting) Ui.Automation.touch(ui, s, .{ .id = l.to.setting.id, .index = l.to.setting.index });
    }
    var it = after.iterator();
    while (it.next()) |x| if (x.value.*) |on| turn(ui, s, .{ .version = x.key }, on) else press(ui, s, .{ .version = x.key }, c);
    return any;
}
fn press(ui: *Ui, s: *Session, to: Target, c: *const Call) void {
    switch (to) {
        .step => |n| ui.controls_page.steps.press(s, .{ .step = n }),
        .sequence => |op| ui.controls_page.steps.press(s, switch (op) {
            .previous => .{ .page = -1 },
            .next => .{ .page = 1 },
            .lower => .{ .lane = -1 },
            .higher => .{ .lane = 1 },
            .toggle => .sequence,
        }),
        .section => |id| Ui.Show.launch(ui, s, id),
        .show => |what| Ui.Show.control(ui, s, what),
        .clip => |x| if (stripOf(s, x.id)) |i| ui.say(s.press(.{ .strip = i, .scene = x.scene })),
        .stop => |id| if (stripOf(s, id)) |i| Session.Groups.stop(s, i),
        .home => |id| if (stripOf(s, id)) |i| Session.Groups.back(s, i),
        .stop_all => s.stopAll(),
        .song_lanes => ui.songLanes(s),
        .lane_range => Ui.Automation.change(ui, s, .range),
        .lane_smooth => Ui.Automation.change(ui, s, .smooth),
        .lane_reset => Ui.Automation.change(ui, s, .reset),
        .dj => |k| Ui.DJ.perform(ui, s, k, false),
        .warp_edit => Ui.WarpEdit.press(ui, s, .open, 0),
        .recall => Ui.Recall.press(ui, s, .open),
        .yield => Session.Hands.yield(s),
        .scene => |i| ui.fire(s, i),
        .tap => s.tap(@as(f64, @floatFromInt(c.time)) / Midi.second()),
        .seed => s.newSeed(),
        .part => s.nextPart(),
        .earlier => s.nextStyle(-1),
        .later => s.nextStyle(1),
        .left => ui.step(s, -1, 0),
        .right => ui.step(s, 1, 0),
        .up => ui.step(s, 0, -1),
        .down => ui.step(s, 0, 1),
        .launch => ui.start(s),
        .takes => |deed| {
            ui.stack.seek = true;
            ui.say(Session.Takes.do(s, deed));
        },
        .use => |number| {
            ui.stack.seek = true;
            ui.say(Session.Takes.use(s, number));
        },
        .version => |deed| Ui.Past.act(ui, s, deed),
        .time => |deed| switch (deed) {
            .back => s.backAll(),
            .before, .after => Ui.Timeline.walk(ui, s, if (deed == .before) -1 else 1),
            .mark => _ = Ui.Timeline.flagHere(ui, s),
            .meter, .clear_meter => Ui.Timeline.press(ui, s, if (deed == .meter) .meter else .clear_meter, 0, 0, false),
            .tempo => Ui.Timeline.paceHere(ui, s),
            .count => ui.nextCount(s),
            .loop, .punch, .write, .click => {},
            else => Ui.Timeline.edit(ui, s, deed),
        },
        else => {},
    }
}
fn turn(ui: *Ui, s: *Session, to: Target, want: bool) void {
    if ((Remote.current(s, to) >= 0.5) == want) return;
    switch (to) {
        .play => ui.playOrStop(s),
        .record => ui.say(s.record()),
        .follow => ui.follow(s),
        .time => |deed| switch (deed) {
            .loop => Session.Timeline.toggleLoop(s),
            .punch => Session.Timeline.togglePunch(s),
            .write => Ui.Timeline.write(ui, s),
            .click => ui.toggleClick(s),
            else => {},
        },
        .lane => |i| if (Ui.Chrono.permitsLane(s, i)) s.toggleLane(i),
        .takes => |deed| if (deed == .record) ui.recordTakes(s) else ui.say(Session.Takes.do(s, deed)),
        .bounce => Ui.Exports.press(ui, s),
        .apart => |way| Ui.Streams.press(ui, s, if (!want) .stop else switch (way) {
            .all => .all,
            .voice => .voice,
            .drums => .drums,
        }),
        .version => if (want) Ui.Past.act(ui, s, .look) else Ui.Past.back(ui, s),
        .arm => |id| if (stripOf(s, id)) |i| ui.arm(s, i),
        .power => |id| if (s.patch.find(id)) |m| m.off.store(!want, .monotonic),
        .setting, .option => Remote.put(s, to, @floatFromInt(@intFromBool(want)), Midi.now()),
        else => {},
    }
}

/// Called again and again: tells the MIDI thread which messages belong here, and
/// lights the lamps of the devices.
pub fn tick(ui: *Ui, s: *Session, m: *Midi) void {
    m.learning.store(ui.map.on and ui.map.chosen != null or Ui.Maker.listens(ui), .monotonic);
    var taken: [Midi.most][16][Remote.words]u64 = @splat(@splat(@splat(0)));
    for (s.remote.links.items) |*l| {
        var room: [6]usize = undefined;
        const parts = Remote.claims(&l.from, &room);
        for (0..m.slots.getPtr(.in).count) |port| {
            if (!active(ui, m, &l.from, @intCast(port))) continue;
            for (parts) |k| taken[port][l.from.channel][k / 64] |= @as(u64, 1) << @intCast(k % 64);
            if (Remote.further(l)) |k| taken[port][l.from.channel][k / 64] |= @as(u64, 1) << @intCast(k % 64);
        }
    }
    Ui.Surfaces.tick(ui, s, m, &taken);
    for (&taken, &m.taken) |*from, *to| for (from, to) |*a, *b| for (a, b) |v, *x| if (x.load(.monotonic) != v) x.store(v, .monotonic);
    shine(ui, s, m);
    const rests = if (ui.map.moved) |t| @as(f64, @floatFromInt(Midi.now() -| t)) > 0.5 * Midi.second() else false;
    if (!rests or ui.drag != .none) return;
    ui.map.moved = null;
    ui.mark(s);
}
fn shine(ui: *Ui, s: *Session, m: *Midi) void {
    var there: u32 = 0;
    for (m.slots.getPtr(.out).slice(), 0..) |*x, i| if (x.endpoint != 0 and x.use.remote) {
        there |= @as(u32, 1) << @intCast(i);
    };
    // One that was away does not know anything any more.
    if (there & ~ui.map.lights != 0) for (s.remote.links.items) |*l| {
        l.lit = null;
    };
    ui.map.lights = there;
    if (there == 0) return;
    for (s.remote.links.items) |*l| {
        // A learned synth knob is an input. Blind feedback could edit a patch.
        if (l.from.xd() or (l.from.input != null and !l.from.manual)) continue;
        const port = m.inputFor(&l.from) orelse continue;
        if (!active(ui, m, &l.from, port)) continue;
        // XL LEDs have a template and position of their own. Echoing a raw
        // CC can light another control or another template on the same unit.
        if (Ui.Surfaces.xlTemplate(ui, port) != null) continue;
        const input = &m.slots.getPtr(.in).items[port];
        const out = m.find(.out, &input.name) orelse continue;
        // Nothing pulls at a fader that somebody holds.
        if (l.lit != null and @as(f64, @floatFromInt(Midi.now() -| l.turned)) < 0.4 * Midi.second()) continue;
        const v = Remote.level(s, l, ui.beats);
        if (l.lit == v) continue;
        var parts: [4][3]u8 = undefined;
        const all = Remote.messages(&l.from, v, &parts);
        // What does not fit into the queue comes the next time.
        if (m.lights.free() < all.len) continue;
        const expected = m.endpoint(out);
        for (all) |x| {
            if (!m.surfaceMessage(out, expected, &x)) break;
        } else l.lit = v;
    }
}

/// What a target is called.
pub fn nameOf(s: *const Session, to: Target, buf: *[64]u8) []const u8 {
    return switch (to) {
        .setting => |x| blk: {
            const m = s.patch.find(x.id) orelse break :blk "";
            if (m.kind == .plugin) if (Plugin.knobAt(x.index)) |k| if (m.state.plugin.knobName(k)) |name| break :blk style.print(buf, "{s}", .{style.fit(name, 30)});
            if (m.state == .protein) break :blk style.print(buf, "{s}", .{m.state.protein.knobName(x.index) orelse "-"});
            break :blk Module.describe(m.kind).params[x.index].name;
        },
        .section => |id| if (s.time.set.index(id)) |i| style.print(buf, "Launch {d} {s}", .{ i + 1, style.fit(s.time.set.all()[i].title.text(), 22) }) else "Missing section",
        .show => |op| switch (op) {
            .previous => "Previous section",
            .next => "Next section",
            .launch => "Launch selected",
            .stop => "Stop show",
            .backup => "Backup mix",
        },
        .step => |n| style.print(buf, "Step {d}", .{@as(u8, n) + 1}),
        .sequence => |op| switch (op) {
            .previous => "Previous step page",
            .next => "Next step page",
            .lower => "Previous pitch or pad",
            .higher => "Next pitch or pad",
            .toggle => "Toggle clip sequencer",
        },
        .power => "On and off",
        .clip => |x| style.print(buf, "Clip in scene {d}", .{@as(u32, x.scene) + 1}),
        .stop => "Stop",
        .home => "Back to the timeline",
        .arm => "Arm",
        .mode => "Automation mode",
        .yield => "Resume the automation",
        .scene => |i| style.print(buf, "Scene {d}", .{@as(u32, i) + 1}),
        .stop_all => "Stop all",
        .play => "Play",
        .record => "Record",
        .song_lanes => "Song automation",
        .lane_range => "Song automation range",
        .lane_smooth => "Song automation smooth",
        .lane_reset => "Song automation reset",
        .dj => |k| style.print(buf, "Deck {c} {s}", .{ 'A' + @as(u8, k.number), @tagName(k.op) }),
        .warp_edit => "Edit warp timing",
        .recall => "Recall what was just played",
        .tempo => "Tempo",
        .tap => "Tap",
        .follow => "External clock",
        .seed => "New seed",
        .part => "Next part",
        .earlier => "Style before",
        .later => "Next style",
        .lane => |i| style.print(buf, "{s} on and off", .{chrono.Pattern.names[i]}),
        .takes => |deed| switch (deed) {
            .record => "Record takes",
            .earlier => "Take above",
            .later => "Take below",
            .back => "Section before",
            .on => "Next section",
            .use => "Use the take in it",
            .everywhere => "Use it everywhere",
            .listen => "Listen to the take",
            .mute => "Mute the take",
            .like => "Favorite",
            .split => "Split the section",
            .join => "Join two sections",
            .sooner => "Begin it earlier",
            .farther => "Begin it later",
            .remove => "Delete the take",
            .tidy => "Tidy up the takes",
            .flatten => "Flatten the takes",
        },
        .use => |number| if (number == 0) "Silence in the section" else style.print(buf, "Use take {d}", .{number}),
        .handle => |h| Ui.clip.handles.getPtrConst(h).name,
        .bounce => "Export or record",
        .apart => |way| switch (way) {
            .all => "Voice, drums, bass, rest",
            .voice => "Voice and rest",
            .drums => "CL1 drums and rest",
        },
        .option => |i| Options.about(@fromBackingInt(@intCast(i))).name,
        .version => |deed| switch (deed) {
            .keep => "Keep a version",
            .look => "Look at a version",
            .restore => "Restore a version",
            .older => "Older version",
            .newer => "Newer version",
        },
        .time => |deed| switch (deed) {
            .loop => "Loop",
            .punch => "Write only in the loop",
            .write => "Write a performance",
            .back => "All tracks back to it",
            .before => "Mark before",
            .after => "Next mark",
            .mark => "New mark",
            .tempo => "New tempo from here on",
            .meter => "Cycle meter at this bar",
            .clear_meter => "Remove meter change",
            .click => "Metronome",
            .count => "Bars to count",
            else => for (Ui.Timeline.tools, Ui.Timeline.labels) |action, label| {
                if (action == deed) break label;
            } else unreachable,
        },
        .left => "Track before",
        .right => "Next track",
        .up => "Scene or clip before",
        .down => "Next scene or clip",
        .launch => "Launch",
    };
}
/// And where it is.
pub fn placeOf(s: *const Session, to: Target, buf: *[96]u8) []const u8 {
    var room: [Label.room + 8]u8 = undefined;
    return switch (to) {
        .setting => |x| moduleName(s, x.id, buf),
        .power => |id| moduleName(s, id, buf),
        .clip => |x| if (stripOf(s, x.id)) |i| style.print(buf, "{s}", .{style.fit(s.title(i, &room), 24)}) else "",
        .stop, .arm, .home, .mode => |id| if (stripOf(s, id)) |i| style.print(buf, "{s}", .{style.fit(s.title(i, &room), 24)}) else "",
        .seed, .part, .earlier, .later, .lane, .launch, .handle, .step, .sequence => "The open clip",
        .takes, .use => "The takes of the open clip",
        .show, .section => "Set list",
        .scene, .stop_all => "The grid",
        .left, .right, .up, .down => "The grid or the timeline",
        .time => |deed| if (deed == .click or deed == .count) "The song" else "The timeline",
        .bounce, .option => "The export",
        .apart => |way| if (way == .drums) "CL1, the open clip" else "Watershed, the open clip",
        .version => "The versions of the song",
        else => "The song",
    };
}
fn moduleName(s: *const Session, id: u32, buf: *[96]u8) []const u8 {
    const m = s.patch.find(id) orelse return "";
    var room: [Label.room + 8]u8 = undefined;
    const track = if (s.stripOf(if (m.parent != 0) m.parent else id)) |i| s.title(i, &room) else "Master";
    if (m.parent != 0) return style.print(buf, "{s} · pad {d} · {s}", .{ style.fit(track, 14), @as(u32, m.pad) + 1, style.fit(panel.padName(m), 12) });
    if (m.kind == .channel) return style.print(buf, "{s}", .{style.fit(track, 24)});
    return style.print(buf, "{s} · {s}", .{ style.fit(track, 16), style.fit(m.title(), 16) });
}
pub const modes = [_][]const u8{ "READ", "TOUCH", "LATCH", "OFF", "T/L" };
comptime {
    std.debug.assert(modes.len == std.enums.values(Session.Hands.Mode).len);
}
/// A share of the way, in the words of the target.
pub fn valueOf(s: *const Session, to: Target, share: f32, buf: *[16]u8) []const u8 {
    switch (to) {
        .setting => |x| {
            const m = s.patch.find(x.id) orelse return "";
            return panel.worded(m, x.index, share, buf);
        },
        .mode => return modes[@intFromFloat(@round(std.math.clamp(share, 0, 1) * @as(f32, modes.len - 1)))],
        .tempo => return style.print(buf, "{d}", .{Remote.tempoAt(share)}),
        .handle => |h| {
            const p = Ui.clip.handles.getPtrConst(h);
            return panel.shown(p, style.valueAt(p, share), buf);
        },
        .option => |i| {
            const id: Options.Id = @fromBackingInt(@intCast(i));
            return Options.about(id).words[Remote.optionAt(id, share)];
        },
        else => return "",
    }
}

/// The list of everything that is joined.
pub fn list(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    const x = &ui.map;
    const a = ui.areas().side;
    const w = a.w - 1;
    g.rect(a.x, a.y, a.w, a.h, style.deep);
    g.rect(a.x + w, a.y, 1, a.h, style.edge);
    g.text(.body, a.x + 10, a.y + 9, style.audio, "MIDI MAP");
    ui.small(a.x + w - 52, a.y + 6, 44, 22, "DONE", style.audio, false, .map);
    // What to do next.
    var buf: [64]u8 = undefined;
    const joined = if (x.chosen) |to| s.remote.find(to) else null;
    var hint: [Label.room + 32]u8 = undefined;
    const prompt = if (joined) |l| blk: {
        const port = if (ui.midi) |m| m.inputFor(&l.from) else null;
        const source = if (port) |i| ui.midi.?.slots.getPtr(.in).items[i].name.text() else l.from.device.text();
        break :blk style.print(&hint, "{s}   Move to replace", .{source});
    } else "Now move a knob or press a key.";
    const says: [2][]const u8 = if (x.chosen) |to| .{ nameOf(s, to, &buf), prompt } else .{ "Click something blue,", "then move a knob or press a key." };
    g.rect(a.x + 8, a.y + 34, w - 16, 38, style.panel);
    if (x.chosen != null) g.frame(a.x + 8, a.y + 34, w - 16, 38, style.audio);
    g.text(.body, a.x + 15, a.y + 38, style.bright, style.fit(says[0], style.body(w - 30)));
    g.text(.small, a.x + 15, a.y + 55, style.dim, style.fit(says[1], style.small(w - 30)));
    const area = Area{ .x = a.x, .y = a.y + head, .w = w, .h = a.h - head };
    x.under = std.math.clamp(x.under, 0, @max(0, x.tall - area.h));
    ui.within(area);
    defer ui.whole();
    var y = area.y - x.under;
    for (s.remote.links.items) |*l| {
        const this = x.chosen != null and std.meta.eql(l.to, x.chosen.?);
        const long: i32 = if (this and settles(s, l) != null) line + more else line;
        if (this and x.seek) {
            const at = y + x.under - area.y;
            if (at < x.under) x.under = at else if (at + long > x.under + area.h) x.under = at + long - area.h;
        }
        if (y + long > area.y and y < area.y + area.h) row(ui, s, l, .{ .x = area.x, .y = y, .w = w, .h = long }, this);
        y += long + 2;
    }
    x.seek = false;
    if (s.remote.links.items.len > 0) y += 8;
    g.text(.small, area.x + 10, y, style.dim, "NOT ON THE SCREEN");
    y += 18;
    for (extra) |to| if (s.remote.find(to) == null and (s.sound() != null or to != .takes and to != .use)) {
        const this = x.chosen != null and std.meta.eql(to, x.chosen.?);
        g.rect(area.x + 8, y, w - 16, 18, if (this) style.raised else style.panel);
        if (this) g.frame(area.x + 8, y, w - 16, 18, style.audio);
        g.text(.body, area.x + 15, y + 2, if (this) style.bright else style.dim, nameOf(s, to, &buf));
        ui.hit(area.x + 8, y, w - 16, 18, .{ .link = to });
        y += 20;
    };
    x.tall = y + x.under - area.y + 4;
    if (x.tall > area.h) {
        const long = @max(20, @divTrunc(area.h * area.h, x.tall));
        g.rect(area.x + w - 4, area.y + @divTrunc((area.h - long) * x.under, x.tall - area.h), 3, long, style.edge);
    }
}
/// What can be set about a link, if anything can.
fn settles(s: *const Session, l: *const Link) ?Remote.Sort {
    const sort = Remote.sortOf(s, l.to) orelse return null;
    return if (sort == .button) null else sort;
}
fn row(ui: *Ui, s: *const Session, l: *const Link, a: Area, chosen: bool) void {
    const g = &ui.screen;
    var buf: [96]u8 = undefined;
    var name: [64]u8 = undefined;
    var little: [16]u8 = undefined;
    g.rect(a.x + 8, a.y, a.w - 16, a.h, if (chosen) style.raised else style.panel);
    if (chosen) g.frame(a.x + 8, a.y, a.w - 16, a.h, style.audio);
    ui.hit(a.x + 8, a.y, a.w - 16, a.h, .{ .link = l.to });
    const right = a.x + a.w - 14;
    g.center(.body, right - 6, a.y + 10, style.dim, "×", 0);
    ui.hit(right - 16, a.y, 22, 20, .{ .unlink = l.to });
    const from = l.from.text(&little);
    const wide = Screen.measure(.small, from, 0);
    g.text(.small, right - 20 - wide, a.y + 4, style.cv, from);
    g.text(.body, a.x + 15, a.y + 3, style.bright, style.fit(nameOf(s, l.to, &name), style.body(right - 26 - wide - a.x - 15)));
    const port = if (ui.midi) |m| m.inputFor(&l.from) else null;
    const channel = if (l.from.xl_template) |id|
        style.print(&little, "{c}{d}  ch {d}", .{ if (id >= 8) @as(u8, 'F') else 'U', id % 8 + 1, @as(u32, l.from.channel) + 1 })
    else
        style.print(&little, "ch {d}", .{@as(u32, l.from.channel) + 1});
    const bright = if (port) |i| active(ui, ui.midi.?, &l.from, i) else false;
    const left = right - Screen.measure(.small, channel, 0);
    g.text(.small, left, a.y + 19, if (port == null) style.red else if (bright and l.from.xl_template != null) style.audio else style.dim, channel);
    g.text(.small, a.x + 15, a.y + 19, style.dim, style.fit(placeOf(s, l.to, &buf), style.small(left - 8 - a.x - 15)));
    if (!chosen) return;
    const sort = settles(s, l) orelse return;
    const y = a.y + line;
    if ((sort == .knob or sort == .choice and l.way != .toggle)) for ([_]bool{ false, true }, [_][]const u8{ "MIN", "MAX" }, [_]i32{ 0, 70 }) |high, label, dx| {
        const v = if (high) l.high else l.low;
        const held = ui.drag == .knob and ui.drag.knob.what == .bound and ui.drag.knob.what.bound.high == high;
        g.text(.small, a.x + 15 + dx, y - 1, style.dim, label);
        g.rect(a.x + 15 + dx, y + 11, 64, 18, style.deep);
        g.rect(a.x + 15 + dx, y + 27, @intFromFloat(64 * v), 2, style.audio);
        g.center(.small, a.x + 47 + dx, y + 19, if (held) 0xffffff else style.bright, style.fit(valueOf(s, l.to, v, &little), 10), 0);
        ui.hit(a.x + 15 + dx, y, 64, 30, .{ .bound = .{ .to = l.to, .high = high } });
    };
    ui.small(a.x + 155, y + 11, 62, 18, wayName(l, sort), style.audio, false, .{ .way = l.to });
}

/// Everything that can be joined is blue, and says with what it is.
pub fn draw(ui: *Ui, s: *const Session) void {
    drawFrom(ui, s, 0);
}
pub fn drawFrom(ui: *Ui, s: *const Session, start: usize) void {
    const g = &ui.screen;
    const Spot = struct { at: Area, to: Target };
    var spots: [1500]Spot = undefined;
    var n: usize = 0;
    for (ui.hits[start..ui.count]) |*h| {
        const to = targetOf(s, h.action) orelse continue;
        // Its parts lie side by side, or one on the other.
        const old = for (0..@min(n, 3)) |k| {
            const x = &spots[n - 1 - k];
            if (std.meta.eql(x.to, to) and h.at.x <= x.at.x + x.at.w and h.at.y <= x.at.y + x.at.h and x.at.x <= h.at.x + h.at.w and x.at.y <= h.at.y + h.at.h) break x;
        } else null;
        if (old) |x| {
            const right = @max(x.at.x + x.at.w, h.at.x + h.at.w);
            const bottom = @max(x.at.y + x.at.h, h.at.y + h.at.h);
            x.at.x = @min(x.at.x, h.at.x);
            x.at.y = @min(x.at.y, h.at.y);
            x.at.w = right - x.at.x;
            x.at.h = bottom - x.at.y;
        } else if (n < spots.len) {
            spots[n] = .{ .at = h.at, .to = to };
            n += 1;
        }
    }
    for (spots[0..n]) |*x| {
        const a = x.at;
        const l = s.remote.find(x.to);
        g.tint(a.x + 1, a.y + 1, a.w - 2, a.h - 2, style.audio, if (l == null) 60 else 110);
        if (ui.map.chosen != null and std.meta.eql(x.to, ui.map.chosen.?)) for (0..2) |k| {
            const i: i32 = @intCast(k);
            g.frame(a.x + i, a.y + i, a.w - 2 * i, a.h - 2 * i, style.bright);
        };
        const from = if (l) |y| &y.from else continue;
        var buf: [16]u8 = undefined;
        const text = from.text(&buf);
        // On a small button the number has to do.
        const says = if (from.kind == .control and Screen.measure(.small, text, 0) > a.w + 2) text[2..] else text;
        const w = Screen.measure(.small, says, 0) + 6;
        // Where there is a name as well, both can be read.
        const x0 = if (a.w > 80) a.x + a.w - w - 4 else a.x + @divTrunc(a.w - w, 2);
        const y0 = a.y + @divTrunc(a.h - 13, 2);
        g.rect(x0, y0, w, 13, style.back);
        g.text(.small, x0 + 3, y0, style.cv, says);
    }
}
