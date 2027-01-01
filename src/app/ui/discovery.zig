//! Learn from one instrument or controller, then audition the proposed
//! assignments visually before committing them to the normal project map.
const std = @import("std");
const Ui = @import("../ui.zig");
const Midi = @import("../midi.zig");
const Xd = @import("../minilogue.zig");
const XL = @import("../surface/xl.zig");
const Session = @import("../session.zig");
const Remote = @import("../remote.zig");
const Observe = @import("../midi_observe.zig");
const Library = @import("../midi_library.zig");
const Profiles = @import("../midi_profiles.zig");
const Plan = @import("../midi_bank.zig");
const Label = @import("../../rack/label.zig");
const style = @import("style.zig");
const Learn = @This();
const Port = struct {
    slot: u8,
    endpoint: u32,
    uid: i32,

    fn of(m: *const Midi, side: Midi.Side, at: u8) ?Port {
        if (at == Midi.own or at >= Midi.most) return null;
        const p = &m.slots.getPtrConst(side).items[at];
        if (p.endpoint == 0) return null;
        return .{ .slot = at, .endpoint = p.endpoint, .uid = p.unique };
    }
    fn get(port: ?Port, m: *const Midi, side: Midi.Side) ?*const Midi.Slot {
        const p = port orelse return null;
        if (!std.meta.eql(port, of(m, side, p.slot))) return null;
        return &m.slots.getPtrConst(side).items[p.slot];
    }
    fn next(port: ?Port, m: *const Midi, side: Midi.Side, by: i32) ?Port {
        var n: i32 = if (port) |p| p.slot else 0;
        for (0..Midi.most) |_| {
            n = @mod(n + by, Midi.most);
            if (side == .out and n == 0) return null;
            if (of(m, side, @intCast(n))) |p| return p;
        }
        return null;
    }
};
pub const Press = union(enum) {
    open: ?u8,
    close,
    input: i32,
    output: i32,
    profile: i32,
    channel: i32,
    scan,
    listen,
    clear,
    save,
    recall,
    mode: Plan.Mode,
    bank,
    pads,
    skip: usize,
    page: i32,
    scroll: i32,
    apply,
    show,
};

/// Preserve each layer's observed controls and exclusions across hardware
/// switches. An incomplete CC pair or NRPN cannot span a switch.
const Layer = struct {
    entries: [Observe.capacity]Observe.Item = undefined,
    len: usize = 0,
    overflow: bool = false,
    skip: Plan.Skip = .empty,
    channel: ?u4 = null,

    fn index(template: ?u4) ?usize {
        return switch (template orelse return null) {
            XL.mix => 0,
            XL.device => 1,
            else => null,
        };
    }
};

open: bool = false,
input: ?Port = null,
output: ?Port = null,
manual: bool = false,
listening: bool = false,
observed: Observe = .{},
layers: [2]Layer = @splat(.{}),
xl_confirmed: bool = false,
opt: Plan.Options = .{},
id: ?Observe.Identity = null,
multiple: bool = false,
started: ?u64 = null,
no_reply: bool = false,
clock: bool = false,
transport: bool = false,
under: i32 = 0,
created: ?u32 = null,
status: [180]u8 = undefined,

pub fn visible(ui: *const Ui) bool {
    return ui.discovery.open and !ui.maker.open and (if (ui.preferences.current) |p| p == .midi else ui.low and ui.tab == .midi and ui.view != .controls and !ui.stage.on and !ui.set_list.on);
}
fn select(x: *Learn, m: *const Midi, port: ?Port) void {
    x.* = .{ .open = true, .input = port };
    if (Port.get(port, m, .in)) |src| {
        x.opt.profile = Profiles.match(src.name.text());
        if (Xd.isPort(src.name.text(), .in)) {
            if (Xd.port(m, .in) != null) if (Xd.port(m, .out)) |i| {
                x.output = Port.of(m, .out, i);
            };
            return;
        }
        for (m.slots.getPtrConst(.out).items[1..], 1..) |*dest, i| {
            if (dest.endpoint != 0 and std.mem.eql(u8, dest.name.text(), src.name.text())) {
                x.output = Port.of(m, .out, @intCast(i));
                break;
            }
        }
    } else {
        x.output = Port.next(null, m, .out, 1);
        if (Port.get(x.output, m, .out)) |out| x.opt.profile = Profiles.match(out.name.text());
        x.opt.mode = .factory;
    }
}
fn changeLayer(x: *Learn, template: ?u4) bool {
    if (x.opt.xl_template == template) return false;
    if (Layer.index(x.opt.xl_template)) |i| {
        const old = &x.layers[i];
        old.len = x.observed.len;
        @memcpy(old.entries[0..old.len], x.observed.items());
        old.overflow = x.observed.overflow;
        old.skip = x.opt.skip;
        old.channel = x.opt.channel;
    }
    x.opt.xl_template = template;
    x.observed = .{};
    x.opt.skip = .empty;
    x.opt.channel = null;
    x.opt.page = 0;
    x.under = 0;
    if (Layer.index(template)) |i| {
        const saved = &x.layers[i];
        x.observed.len = saved.len;
        @memcpy(x.observed.entries[0..saved.len], saved.entries[0..saved.len]);
        x.observed.overflow = saved.overflow;
        x.opt.skip = saved.skip;
        x.opt.channel = saved.channel;
    }
    return true;
}
/// While listening, reports must be consumed from the observation queue in
/// wire order. The ordinary MAP queue may already have advanced to another layer.
fn followLayer(x: *Learn, ui: *const Ui) bool {
    const input = x.input orelse return false;
    // LISTEN also operates when MAP is disabled. In that case there is
    // no live surface yet, so keep the observed layer until Apply starts it.
    const slot = Port.get(input, ui.midi orelse return false, .in) orelse return false;
    if (!slot.use.remote) {
        if (ui.surfaces.entryOf(slot)) |entry| {
            if (!entry.own and std.mem.eql(u8, entry.model.name.text(), "Launch Control XL"))
                return x.changeLayer(x.opt.xl_template orelse XL.mix);
        }
    }
    const template = Ui.Surfaces.xlTemplate(ui, input.slot);
    x.xl_confirmed = if (template != null) ui.surfaces.live[input.slot].?.xl.?.confirmed else false;
    return x.changeLayer(template);
}
fn drain(x: *Learn, ui: *Ui, m: *Midi) bool {
    var dirty = false;
    while (m.observations.pop()) |event| {
        const b = &event.bytes;
        switch (b[0]) {
            0xf0 => {
                if (x.opt.xl_template != null) {
                    if (XL.read(b[0..event.length])) |template| {
                        x.xl_confirmed = true;
                        dirty = x.changeLayer(template) or dirty;
                        continue;
                    }
                }
                const id = Observe.identify(b[0..event.length]) orelse continue;
                if (x.id) |prev| if (!std.meta.eql(prev, id)) {
                    x.multiple = true;
                    if (!x.manual) x.opt.profile = null;
                };
                x.id = id;
                x.started = null;
                x.no_reply = false;
                if (!x.manual and !x.multiple) {
                    if (Profiles.identity(id.manufacturer, id.family, id.model)) |known| x.opt.profile = known;
                }
            },
            0xf8 => {
                if (x.clock) continue;
                x.clock = true;
            },
            0xfa...0xfc => {
                if (x.transport) continue;
                x.transport = true;
            },
            else => {
                const call = Remote.Call.from(x.input.?.slot, event.time, b[0..3].*) orelse continue;
                if (x.opt.xl_template != null and !x.xl_confirmed and (call.kind == .control or call.kind == .note)) {
                    const guess: ?u4 = switch (call.channel) {
                        0, 15 => XL.device,
                        8 => XL.mix,
                        else => null,
                    };
                    if (guess) |template| {
                        x.xl_confirmed = true;
                        _ = x.changeLayer(template);
                        Ui.Surfaces.xlObserved(ui, call.port, template);
                    }
                }
                if (call.kind == .control and call.number == 63) {
                    if (Port.get(x.input, m, .in)) |src| {
                        if (Xd.isPort(src.name.text(), .in)) continue;
                    }
                }
                x.observed.feed(call);
            },
        }
        dirty = true;
    }
    if (m.observations.rejected.swap(0, .monotonic) != 0) {
        // A dropped report could have changed which layer owns a control.
        if (x.opt.xl_template != null) {
            for (&x.layers) |*saved| saved.overflow = true;
        }
        x.observed.overflow = true;
        dirty = true;
    }
    if (x.started) |at| if (@as(f64, @floatFromInt(Midi.now() -| at)) > 2 * Midi.second()) {
        x.started = null;
        x.no_reply = true;
        dirty = true;
    };
    return dirty;
}
pub fn stop(ui: *Ui) void {
    const x = &ui.discovery;
    if (!x.listening) return;
    x.listening = false;
    if (ui.midi) |m| {
        m.listen(Midi.nobody);
        _ = x.drain(ui, m);
    }
    x.started = null;
}
pub fn tick(ui: *Ui, m: *Midi) bool {
    const x = &ui.discovery;
    if (!x.open) return false;
    if (x.input != null and Port.get(x.input, m, .in) == null) {
        stop(ui);
        x.input = null;
        ui.status = "MIDI input disconnected. Choose an input before learning again.";
        return true;
    }
    if (x.output != null and Port.get(x.output, m, .out) == null) {
        x.output = null;
        ui.status = "MIDI output disconnected. Check the route before scanning or adding a device.";
        return true;
    }
    if (!x.listening) return x.followLayer(ui);
    if (!visible(ui) or ui.view_locked or ui.map.on) {
        stop(ui);
        return true;
    }
    return x.drain(ui, m);
}
fn preview(x: *const Learn, s: *const Session, m: *const Midi) Plan {
    return Plan.preview(s, &x.opt, Port.get(x.input, m, .in), Port.get(x.output, m, .out), x.observed.items());
}
fn resetList(x: *Learn) void {
    x.under = 0;
    x.opt.page = 0;
    x.opt.skip = .empty;
    x.observed = .{};
    x.id = null;
    x.multiple = false;
    x.clock = false;
    x.transport = false;
    x.no_reply = false;
    x.started = null;
}
fn channel(x: *Learn, by: i32) void {
    if (x.opt.mode == .factory or x.opt.mode == .notes) {
        const n: i32 = x.opt.channel orelse if (x.opt.profile) |p| p.channel else 0;
        x.opt.channel = @intCast(@mod(n + by, 16));
        return;
    }
    const current: i32 = if (x.opt.channel) |n| @as(i32, n) + 1 else 0;
    const next = @mod(current + by, 17);
    x.opt.channel = if (next == 0) null else @intCast(next - 1);
    x.opt.page = 0;
}
fn apply(ui: *Ui, s: *Session, m: *Midi) void {
    const x = &ui.discovery;
    stop(ui);
    const bank = x.preview(s, m);
    if (bank.problem) |why| {
        ui.status = why;
        return;
    }
    if (x.observed.overflow and bank.mode != .factory and bank.mode != .notes) {
        ui.status = "Capture incomplete. Clear it and learn a smaller group.";
        return;
    }
    if (bank.mode == .notes and s.engine.playing.load(.acquire)) {
        ui.status = "Stop playback before claiming a hardware note output.";
        return;
    }
    if (s.recording()) {
        ui.status = "Finish recording before applying a MIDI bank.";
        return;
    }
    const result = bank.apply(s, Port.get(x.output, m, .out)) catch |err| return ui.say(err);
    x.created = result.module;
    if (bank.mode == .notes) {
        _ = m.claim(Session.Pigeons.tend(s));
        ui.status = "Added a muted hardware layer. Open the stack to set the audio return and unmute.";
        return;
    }
    if (result.bank) |b| ui.controls_page.selected = .{ .bank = b, .slot = 0 };
    if (!bank.mode.sends()) {
        const slot = x.input.?.slot;
        const enable = !m.slots.getPtr(.in).items[slot].use.remote;
        if (enable) m.flip(.in, slot, .remote);
        Ui.Map.tick(ui, s, m);
        if (enable and x.xl_confirmed) {
            if (x.opt.xl_template) |template| Ui.Surfaces.xlChanged(ui, s, m, slot, template);
        }
    }
    var room: [40]u8 = undefined;
    const also = if (result.bank) |b| style.print(&room, " Also in Controls bank {d}.", .{@as(u8, b) + 1}) else "";
    ui.status = style.print(&x.status, "{d} assignments.{s} {s}", .{ bank.len, also, if (bank.mode.sends()) "MIDI Control is disarmed. Verify the values before ARM." else if (bank.mode == .macros) "Open the device and use + LINK to choose destinations." else "Edit ranges in MAP. Undo removes this batch." });
}
pub fn press(ui: *Ui, s: *Session, action: Press) void {
    const x = &ui.discovery;
    const m = ui.midi orelse return;
    if (ui.view_locked and action != .close) return;
    if (!x.listening) _ = x.followLayer(ui);
    switch (action) {
        .open => |port| {
            stop(ui);
            if (ui.maker.open) Ui.Maker.press(ui, s, .close, 0, 0, false);
            if (ui.map.on) Ui.Map.flip(ui);
            ui.tall.set(.midi, @max(414, ui.tall.get(.midi)));
            if (port != null or x.input == null) {
                x.select(m, if (port) |p| Port.of(m, .in, p) else Port.next(null, m, .in, 1));
                x.opt.bank = ui.controls_page.selected.bank;
            }
            x.open = true;
            _ = x.followLayer(ui);
        },
        .close => {
            stop(ui);
            x.open = false;
        },
        .input => |by| {
            stop(ui);
            x.select(m, Port.next(x.input, m, .in, by));
            _ = x.followLayer(ui);
            x.opt.bank = ui.controls_page.selected.bank;
        },
        .output => |by| {
            stop(ui);
            x.output = Port.next(x.output, m, .out, by);
            x.id = null;
            x.multiple = false;
            x.no_reply = false;
            if (!x.manual) {
                const src = Port.get(x.input, m, .in) orelse Port.get(x.output, m, .out);
                x.opt.profile = if (src) |p| Profiles.match(p.name.text()) else null;
            }
        },
        .profile => |by| {
            const which = for (&Profiles.profiles, 1..) |*p, i| {
                if (x.opt.profile == p) break @as(i32, @intCast(i));
            } else @as(i32, 0);
            const n: usize = @intCast(@mod(which + by, @as(i32, Profiles.profiles.len + 1)));
            x.opt.profile = if (n == 0) null else &Profiles.profiles[n - 1];
            x.opt.page = 0;
            x.manual = true;
        },
        .channel => |by| x.channel(by),
        .scan, .listen => {
            if (x.listening and action == .listen) return stop(ui);
            if (Port.get(x.input, m, .in) == null) {
                ui.status = "Choose a connected hardware input first.";
                return;
            }
            if (!x.listening) {
                // Stop ordinary MAP before taking gestures from one port.
                if (ui.map.on) Ui.Map.flip(ui);
                x.opt.skip = .empty;
                x.listening = true;
                const port = x.input.?.slot;
                m.listen(port);
                Ui.Map.pauseInput(ui, s, m, port);
                Ui.Surfaces.pauseInput(ui, s, port);
            }
            if (action == .scan) {
                x.no_reply = false;
                x.multiple = false;
                x.id = null;
                if (x.output) |dest| {
                    if (!m.inquire(dest.slot, dest.endpoint)) {
                        ui.status = "Identity request unavailable. Listening only.";
                        return;
                    }
                    x.started = Midi.now();
                } else ui.status = "No paired output. Listening for gestures only.";
            }
        },
        .clear => {
            stop(ui);
            x.resetList();
        },
        .save, .recall => {
            stop(ui);
            const input = Port.get(x.input, m, .in) orelse return;
            if (action == .save) {
                if (x.observed.len == 0 or x.observed.overflow) {
                    ui.status = "Capture a complete set of controls before saving.";
                    return;
                }
                Library.store(s.engine.alloc, m, input, x.opt.xl_template, if (x.opt.profile) |p| p.name else "", x.observed.items()) catch {
                    ui.status = "Could not save this input's capture in MIDI preferences.";
                    return;
                };
                ui.status = "Saved this input's control list for other projects.";
            } else {
                const name = Library.recall(s.engine.alloc, m, input, x.opt.xl_template, &x.observed) catch {
                    ui.status = "No readable capture saved for this input.";
                    return;
                };
                x.opt.profile = for (&Profiles.profiles) |*p| {
                    if (std.mem.eql(u8, p.name, name.text())) break p;
                } else null;
                x.opt.page = 0;
                x.manual = true;
                x.no_reply = false;
                x.id = null;
                x.multiple = false;
                x.clock = false;
                x.transport = false;
                x.under = 0;
                x.opt.page = 0;
                x.opt.skip = .empty;
                ui.status = "Recalled the input's controls. Choose a destination and apply.";
            }
        },
        .mode => |mode| {
            x.under = 0;
            x.opt.mode = mode;
            x.opt.page = 0;
        },
        .bank => x.opt.bank +%= 1,
        .pads => {
            x.opt.pads = switch (x.opt.pads) {
                .auto => .notes,
                .notes => .cc,
                .cc => .program,
                .program => .auto,
            };
            x.opt.page = 0;
        },
        .skip => |i| {
            stop(ui);
            if (i < x.observed.len) x.opt.skip.toggle(i);
            x.opt.page = 0;
        },
        .page => |by| {
            const plan = x.preview(s, m);
            x.opt.page = @intCast(@mod(@as(i32, @intCast(plan.page)) + by, @as(i32, @intCast(plan.pages))));
        },
        .scroll => |by| scroll(ui, by * line * 4),
        .apply => apply(ui, s, m),
        .show => {
            const id = x.created orelse return;
            if (s.patch.find(id) == null) return;
            stop(ui);
            x.open = false;
            if (ui.preferences.current != null) Ui.Preferences.close(ui, s);
            if (ui.view == .controls) ui.visit(s, .grid);
            ui.master = false;
            ui.low = true;
            const module = s.patch.find(id).?;
            if (Ui.Mix.Hardware.owns(s, module)) {
                const i = s.stripOf(id) orelse return;
                ui.mix.page = .channel;
                Ui.Mix.Hardware.press(ui, s, .{ .id = s.strips.items[i].module.id, .what = .grid });
            } else ui.show(s, id);
        },
    }
}
pub fn scroll(ui: *Ui, by: i32) void {
    const x = &ui.discovery;
    x.under = std.math.clamp(x.under +| by, 0, Observe.capacity * line);
}
pub const hint = "SCAN sends one identity request. LISTEN only receives. Move controls in order. Click a row to exclude it, then APPLY.";
const line = 25;

fn button(ui: *Ui, x: i32, y: i32, w: i32, name: []const u8, color: u32, on: bool, action: Press) void {
    ui.small(x, y, w, 21, style.fit(name, style.small(w - 6)), color, on, .{ .discover = action });
}
fn picker(ui: *Ui, x: i32, y: i32, w: i32, label: []const u8, previous: Press, next: Press, color: u32) void {
    button(ui, x, y, 22, "←", style.dim, false, previous);
    button(ui, x + 24, y, w - 48, label, color, false, next);
    button(ui, x + w - 22, y, 22, "→", style.dim, false, next);
}
const mode_names = [_][]const u8{ "MACROS", "CONTROLS", "FADERS", "16 STEPS", "SEQ NAV", "CLIPS", "MIDI OUT", "FACTORY", "NOTES OUT" };
fn destination(s: *const Session, plan: *const Plan, k: usize, buf: *[64]u8) []const u8 {
    const item = &plan.lines[k];
    return switch (plan.mode) {
        .notes => if (plan.layer) |layer| style.print(buf, "Layer {d}  MUTED", .{layer + 1}) else "Stack full",
        .macros => style.print(buf, "Macro {d}", .{k + 1}),
        .output, .factory => style.print(buf, "Knob {d}   {d}", .{ k + 1, item.value }),
        .levels => style.print(buf, "Fader {d}", .{s.open.strip + k + 1}),
        else => Ui.Map.nameOf(s, item.target.?, buf),
    };
}
pub fn draw(ui: *Ui, s: *const Session) void {
    const m = ui.midi orelse return;
    const x = &ui.discovery;
    const a = ui.setupArea();
    const g = &ui.screen;
    const left = a.x + 14;
    const right = a.x + a.w - 14;
    const width = right - left;
    const y = a.y + 30;
    const foot = a.y + a.h - 29;
    const input = Port.get(x.input, m, .in);
    const out = Port.get(x.output, m, .out);
    const plan = x.preview(s, m);
    const sends = plan.mode.sends();
    const color: u32 = if (sends) style.cv else style.teal;
    var buf: [192]u8 = undefined;
    var title: [96]u8 = undefined;
    const w = @divTrunc(width - 312, 3);
    g.rect(a.x, a.y + 26, a.w, a.h - 26, style.deep);
    button(ui, left, y, 60, "PORTS", style.dim, false, .close);
    const input_label = if (input) |p| blk: {
        if (x.opt.xl_template) |id| break :blk style.print(&buf, "{c}{d}  {s}", .{ if (id >= 8) @as(u8, 'F') else 'U', id % 8 + 1, p.name.text() });
        break :blk style.print(&buf, "IN  {s}", .{p.name.text()});
    } else "NO INPUT";
    picker(ui, left + 68, y, w, input_label, .{ .input = -1 }, .{ .input = 1 }, style.teal);
    picker(ui, left + 74 + w, y, w, if (out) |p| style.print(&buf, "OUT  {s}", .{p.name.text()}) else "NO OUTPUT", .{ .output = -1 }, .{ .output = 1 }, style.cv);
    picker(ui, left + 80 + 2 * w, y, w, if (x.opt.profile) |p| p.name else "GENERIC", .{ .profile = -1 }, .{ .profile = 1 }, style.bright);
    button(ui, right - 222, y, 65, "SCAN ID", style.audio, false, .scan);
    button(ui, right - 153, y, 78, if (x.listening) "STOP" else "LISTEN", if (x.listening) style.red else style.teal, x.listening, .listen);
    button(ui, right - 71, y, 71, "CLEAR", style.dim, false, .clear);

    const message = if (x.multiple) "Several ID replies. Select a profile and channel." else if (x.id) |id| id.text(&title) else if (x.started != null) "Waiting for identity reply..." else if (x.no_reply) "No identity reply. Continue with panel gestures." else if (x.listening) "Listening on this input only. Move controls in order." else "SCAN ID requests identity. LISTEN runs a passive test.";
    const middle = left + @divTrunc(width * 55, 100);
    g.text(.small, left + 2, y + 29, if (x.no_reply or x.multiple) style.cv else style.audio, style.fit(message, style.small(middle - left - 10)));
    const guide: []const u8 = if (x.opt.xl_template) |id| switch (id) {
        XL.mix => "A MIX   •   SAVE and RECALL use this layer only.",
        XL.device => "B DEVICE   •   SAVE and RECALL use this layer only.",
        else => "Choose Factory 1 or User 1 for the two XL layers.",
    } else if (x.opt.profile) |p| p.hint else "For DIN connections select a profile with the arrows above.";
    g.text(.small, middle + 2, y + 29, style.dim, style.fit(guide, style.small(right - middle - 5)));
    const options = y + 48;
    const step = @divTrunc(width - 240, @as(i32, mode_names.len));
    for (std.enums.values(Plan.Mode), mode_names, 0..) |mode, name, i| {
        button(ui, left + step * @as(i32, @intCast(i)), options, step - 4, name, if (mode.sends()) style.cv else style.teal, mode == plan.mode, .{ .mode = mode });
    }
    const ch = x.opt.channel orelse if (plan.mode == .factory or plan.mode == .notes) (if (x.opt.profile) |p| p.channel else @as(u4, 0)) else null;
    picker(ui, right - 236, options, 108, if (ch) |c| style.print(&buf, "CH {d}", .{@as(u8, c) + 1}) else "ALL CH", .{ .channel = -1 }, .{ .channel = 1 }, style.bright);
    button(ui, right - 122, options, 56, "SAVE", style.audio, false, .save);
    button(ui, right - 62, options, 62, "RECALL", style.audio, false, .recall);

    const head = options + 30;
    const top = head + 25;
    const high = @max(1, foot - top - 4);
    const split = middle - 6;
    g.rect(left, head, split - left, 23, style.raised);
    g.rect(middle, head, right - middle, 23, style.raised);
    g.text(.small, left + 8, head + 6, style.bright, style.print(&buf, "HEARD  {d}", .{x.observed.len}));
    g.text(.small, left + 100, head + 6, style.dim, "MESSAGE");
    g.text(.small, left + 202, head + 6, style.dim, "CONTROL");
    g.text(.small, split - 171, head + 6, style.dim, "RANGE");
    g.text(.small, split - 77, head + 6, style.dim, "VALUE");
    const context = if (plan.mode == .notes) "HARDWARE  /  MUTED" else if (sends) "HARDWARE  /  DISARMED" else if (plan.mode == .steps or plan.mode == .navigation) "STEPS" else if (plan.mode == .bank) "CONTROLS" else style.print(&title, "TRACK {d}", .{s.open.strip + 1});
    g.text(.small, middle + 8, head + 6, color, style.print(&buf, "{s}    {d} LINKS", .{ context, plan.len }));
    if (plan.mode == .bank) button(ui, middle + 149, head + 1, 61, style.print(&buf, "BANK {d}", .{@as(u8, x.opt.bank) + 1}), style.audio, false, .bank);
    if (plan.mode.pads()) button(ui, middle + 152, head + 1, 65, switch (x.opt.pads) {
        .auto => "AUTO",
        .notes => "NOTES",
        .cc => "CC",
        .program => "PROGRAM",
    }, style.audio, false, .pads);
    const page_name = if (plan.mode == .factory and plan.pages > 1) x.opt.profile.?.bankName(plan.page) else style.print(&buf, "PAGE {d}/{d}", .{ plan.page + 1, plan.pages });
    picker(ui, right - 139, head + 1, 137, page_name, .{ .page = -1 }, .{ .page = 1 }, color);
    const count: i32 = @intCast(@max(x.observed.len, plan.len));
    const max_y = @max(0, line * count - high);
    x.under = std.math.clamp(x.under, 0, max_y);
    ui.within(.{ .x = left, .y = top, .w = width, .h = high });
    if (x.observed.len == 0) {
        g.text(.body, left + 9, top + 9, style.bright, if (x.listening) "Move a knob, press a pad or play a key." else "Learn an instrument or controller");
        g.text(.small, left + 9, top + 31, style.dim, "Controls appear in the order you move them.");
        g.text(.small, left + 9, top + 49, style.dim, "Click a control to leave it out. Scroll to see more.");
        g.text(.small, left + 9, top + 67, style.dim, "SAVE keeps this list for your other projects.");
    }
    for (x.observed.items(), 0..) |item, i| {
        const at = top + @as(i32, @intCast(i)) * line - x.under;
        if (at + line <= top or at >= top + high) continue;
        const ignored = x.opt.skip.isSet(i);
        const picked = for (plan.lines[0..plan.len]) |l| {
            if (l.at == i) break true;
        } else false;
        const ink: u32 = if (ignored) style.off else if (picked) color else style.dim;
        const source = Remote.Source{ .kind = item.kind, .number = item.number };
        const name = Plan.Line.label(x.opt.profile, item.kind, item.number);
        var short: [16]u8 = undefined;
        g.rect(left, at, split - left, line - 2, if (picked) style.panel else style.back);
        g.rect(left, at, 3, line - 2, ink);
        g.text(.small, left + 9, at + 6, ink, style.print(&buf, "{s}  CH {d}", .{ if (ignored) "–" else if (picked) "+" else "·", @as(u8, item.channel) + 1 }));
        g.text(.small, left + 100, at + 6, ink, source.text(&short));
        g.text(.small, left + 202, at + 6, if (ignored) style.off else style.bright, style.fit(name.text(), style.small(split - left - 380)));
        g.text(.small, split - 171, at + 6, ink, if (item.relative()) "ENDLESS" else style.print(&buf, "{d}–{d}", .{ item.low, item.high }));
        g.text(.small, split - 77, at + 6, ink, style.print(&buf, "{d}", .{item.value}));
        g.rect(split - 77, at + 19, @intCast(@as(u32, item.value) * 65 / item.top()), 2, ink);
        ui.hit(left, at, split - left, line - 2, .{ .discover = .{ .skip = i } });
    }
    const origin = if (plan.len * line <= high) 0 else @min(x.under, @as(i32, @intCast(plan.len)) * line - high);
    for (plan.lines[0..plan.len], 0..) |l, i| {
        const at = top + @as(i32, @intCast(i)) * line - origin;
        var dest: [64]u8 = undefined;
        var text: [16]u8 = undefined;
        const used = if (l.target) |to| s.remote.find(to) != null else false;
        g.rect(middle, at, right - middle, line - 2, style.panel);
        g.text(.small, middle + 8, at + 6, color, style.print(&buf, "{d:0>2}", .{i + 1}));
        g.text(.small, middle + 37, at + 6, style.dim, style.print(&buf, "{d}/{s}", .{ @as(u8, l.from.channel) + 1, if (plan.mode == .notes) "NOTES" else l.from.text(&text) }));
        g.text(.small, middle + 128, at + 6, style.bright, style.fit(l.name.text(), style.small(right - middle - 305)));
        g.text(.small, right - 171, at + 6, if (used) style.red else color, style.print(&buf, "→ {s}", .{style.fit(destination(s, &plan, i, &dest), 22)}));
    }
    if (plan.len == 0) {
        const how = switch (plan.mode) {
            .macros => "Create eight macro knobs, then use + LINK.",
            .bank => "Map the assigned slots in a Controls bank.",
            .levels => "Move faders starting at the selected track.",
            .steps => "Tap pads in order to toggle steps 1–16.",
            .navigation => "Page ← / →, pitch – / +, then clip sequencer.",
            .clips => "Launch clips on this track in scene order.",
            .output => "Assign observed CC, CC14 or NRPN to MIDI Control.",
            .notes => "Send notes to a synth or MIDI-to-CV converter.",
            .factory => "Choose a synth profile with a documented bank.",
        };
        g.text(.body, middle + 8, top + 9, style.bright, style.fit(how, style.body(right - middle - 16)));
    }
    ui.whole();
    if (max_y > 0) g.rect(split - 3, top + @divTrunc(x.under * (high - 14), max_y), 3, 14, style.audio);
    button(ui, left, foot, 28, "UP", style.dim, false, .{ .scroll = -1 });
    button(ui, left + 32, foot, 34, "DOWN", style.dim, false, .{ .scroll = 1 });
    const note = if (plan.mode == .notes) plan.problem orelse "Claim this port for track notes. Unmute in the hardware stack." else if (x.observed.overflow) "Capture full or interrupted. Clear and learn fewer controls." else plan.problem orelse if (sends) "Check channel and values. ARM sends all assigned values." else "Review the bank, then APPLY. Existing mappings are protected.";
    const summary = style.print(&buf, "{s}{s}{s}", .{ if (x.clock) "CLOCK  " else "", if (x.transport) "TRANSPORT  " else "", note });
    g.text(.small, left + 73, foot + 6, if (x.observed.overflow) style.red else if (plan.problem != null) style.dim else color, style.fit(summary, style.small(width - 343)));
    if (x.created) |id| if (s.patch.find(id)) |m0| button(ui, right - 258, foot, 114, if (m0.kind == .pigeon) "OPEN STACK" else "OPEN DEVICE", style.audio, false, .show);
    button(ui, right - 137, foot, 137, if (plan.mode == .notes) "ADD MUTED LAYER" else if (sends) "ADD MIDI CONTROL" else if (plan.mode == .macros) "ADD MACROS" else "APPLY MAP", color, plan.problem == null, .apply);
}

/// A library selection can be inspected offline. Never default to an
/// unrelated first port when the hardware is missing or ambiguous.
pub fn profilePage(ui: *Ui, s: *Session, p: *const Profiles.Profile) void {
    const m = ui.midi orelse {
        ui.status = "MIDI is unavailable.";
        return;
    };
    Ui.Preferences.show(ui, s, .midi);
    press(ui, s, .{ .open = null });
    const x = &ui.discovery;
    var matches: std.enums.EnumArray(Midi.Side, ?Port) = .initFill(null);
    for (std.enums.values(Midi.Side)) |side| {
        // Both xd USB port names identify the same profile, but KBD/KNOB
        // is the input and SOUND the output. Use the same directional
        // and duplicate checks as the widget and oscillator selector.
        const Synth = @import("../synth_editor.zig");
        if (p == Synth.Model.opsix.profile()) {
            if (Synth.port(.opsix, m, side)) |i| matches.set(side, Port.of(m, side, i));
            continue;
        }
        if (p == Xd.profile()) {
            if (Xd.port(m, side)) |i| matches.set(side, Port.of(m, side, i));
            continue;
        }
        const slots = m.slots.getPtrConst(side);
        for (slots.items[0..slots.count], 0..) |*slot, i| {
            if (i == Midi.own or slot.endpoint == 0 or Profiles.match(slot.name.text()) != p) continue;
            if (matches.get(side) != null) {
                matches.set(side, null);
                break;
            }
            matches.set(side, Port.of(m, side, @intCast(i)));
        }
    }
    x.select(m, matches.get(.in));
    x.output = matches.get(.out);
    x.manual = true;
    x.opt.profile = p;
    x.opt.mode = if (p.bankCount() != 0) .factory else .notes;
    x.opt.channel = p.channel;
    x.opt.bank = ui.controls_page.selected.bank;
    if (x.output == null) ui.status = "Mapping preview. Select a matching output before adding a device.";
    ui.draw(s);
}
