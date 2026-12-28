//! A point-in-time check for the operator. Only PREFLIGHT and RECHECK inspect the
//! session. The report owns every string so a project edit, unplug or plug-in
//! restart cannot invalidate the operator's copy.
const std = @import("std");
const builtin = @import("builtin");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Interface = @import("../interface.zig");
const Engine = @import("../../rack/engine.zig");
const Module = @import("../../rack/module.zig");
const Sections = @import("show_sections.zig");
const Resources = @import("show_resources.zig");
const style = @import("style.zig");
const Report = @This();
const Text = []const u8;

pub const Power = enum {
    ac,
    battery,
    ups,
    unknown,

    extern fn IOPSCopyPowerSourcesInfo() ?*anyopaque;
    extern fn IOPSGetProvidingPowerSourceType(*anyopaque) ?*anyopaque;
    extern fn CFStringGetCString(*anyopaque, [*]u8, isize, u32) u8;
    extern fn CFRelease(*anyopaque) void;

    pub fn read() Power {
        if (builtin.os.tag != .macos) return .unknown;
        const info = IOPSCopyPowerSourcesInfo() orelse return .unknown;
        defer CFRelease(info);
        const source = IOPSGetProvidingPowerSourceType(info) orelse return .unknown;
        var buf: [32]u8 = undefined;
        if (CFStringGetCString(source, &buf, buf.len, 0x08000100) == 0) return .unknown;
        const name = std.mem.sliceTo(&buf, 0);
        if (std.mem.eql(u8, name, "AC Power")) return .ac;
        if (std.mem.eql(u8, name, "Battery Power")) return .battery;
        if (std.mem.eql(u8, name, "UPS Power")) return .ups;
        return .unknown;
    }
};

pub const Item = enum {
    audio,
    routing,
    midi,
    power,
    transport,
    sections,
    backups,
    gaps,
    sounds,
    plugins,

    fn title(i: Item) Text {
        return switch (i) {
            .audio => "Audio output",
            .routing => "Output routing",
            .midi => "Stage MIDI",
            .power => "Power",
            .transport => "Transport",
            .sections => "Sections",
            .backups => "Backup starts",
            .gaps => "Backup gaps",
            .sounds => "Audio files",
            .plugins => "Plug-ins",
        };
    }
};
pub const Status = enum { ok, info, review, problem };
pub const Row = struct {
    status: Status,
    len: usize,
    note: [256]u8,
    section: ?u32 = null,

    pub fn text(self: *const Row) Text {
        return self.note[0..self.len];
    }
};

rows: std.enums.EnumArray(Item, Row) = undefined,

pub fn row(r: *const Report, i: Item) *const Row {
    return r.rows.getPtrConst(i);
}

fn set(r: *Report, item: Item, status: Status, comptime format: Text, args: anytype) void {
    const check = r.rows.getPtr(item);
    check.* = .{ .status = status, .len = 0, .note = undefined };
    check.len = (std.fmt.bufPrint(&check.note, format, args) catch
        (std.fmt.bufPrint(&check.note, "Check {s}.", .{item.title()}) catch unreachable)).len;
}

pub fn issues(r: *const Report) usize {
    var count: usize = 0;
    for (std.enums.values(Item)) |i| switch (r.row(i).status) {
        .problem, .review => count += 1,
        else => {},
    };
    return count;
}

fn soundcard(r: *Report, ui: *const Ui, s: *const Session) void {
    r.set(.routing, .info, "Check routing when an output is open.", .{});
    r.set(.audio, .problem, "No sound output. Connect an interface or select one in Audio Settings.", .{});
    const a = ui.interface orelse return;
    switch (a.state) {
        .turning => return r.set(.audio, .review, "Sample rate is changing. Recheck once the interface opens.", .{}),
        .broken => return r.set(.audio, .problem, "Output stopped responding. Check the device in Audio Settings.", .{}),
        .missing => return,
        .open => {},
    }
    const d = if (a.now) |*dev| dev else return;
    if (d.outs == 0) return;
    const name = style.fit(d.name.text(), 34);
    if (a.misses(.out)) {
        r.set(.audio, .review, "Preferred device missing. Playing through {s}.", .{name});
    } else if (a.misses(.in)) {
        r.set(.audio, .review, "Output on {s}. The selected input is missing.", .{name});
    } else {
        r.set(.audio, .ok, "{s}     {d:.0} Hz     {d} frames     {d} outputs", .{ name, d.rate, d.frames, d.outs });
    }

    const pairs = a.pairs();
    const main = a.wish.main;
    const cue = a.wish.cue;
    const room = &s.engine.room;
    if (room.mute.load(.monotonic)) return r.set(.routing, .problem, "Control Room has muted the main output. Check CUT in the mixer.", .{});
    if (s.out.get(0) == 0) return r.set(.routing, .problem, "The master level is at zero. Turn it up in the mixer.", .{});
    if (main >= pairs) return r.set(.routing, .review, "Master pair unavailable. Audio falls back to the first output.", .{});
    if (cue != Engine.no_cue and cue >= pairs) return r.set(.routing, .review, "The click and browser output pair is unavailable. Check Audio Settings.", .{});
    const routes = room.routes(pairs, main);
    for (&room.pairs, routes, 1..) |*p, active, n| {
        const target = p.load(.monotonic);
        if (target != active or a.reserved(target)) return r.set(.routing, .review, "Cue {d} needs a separate available output pair. Check Audio Settings.", .{n});
    }
    for (s.patch.modules.items) |m| {
        if (m.kind != .outward) continue;
        const pair: usize = @intCast(m.get(0));
        if (pair < pairs and !a.reserved(pair)) continue;
        for (s.patch.cables.items) |c| if (c.to == m.id) {
            return r.set(.routing, .review, "A connected rack output needs pair {s}. Check Audio Settings.", .{Module.pair_names[pair]});
        };
    }
    if (room.dim.load(.monotonic)) return r.set(.routing, .review, "Control Room has reduced the main level by 20 dB. Check DIM in the mixer.", .{});
    r.set(.routing, .ok, "Master {s}     Click and browser {s}", .{ Module.pair_names[main], if (cue == Engine.no_cue) "on master" else Module.pair_names[cue] });
}

fn controls(r: *Report, ui: *const Ui, s: *const Session) void {
    var mapped: usize = 0;
    var missing: usize = 0;
    var first: Text = "";
    for (s.remote.links.items) |*l| {
        if (l.to != .show and l.to != .section) continue;
        if (l.to == .section and s.time.set.index(l.to.section) == null) continue;
        mapped += 1;
        // A named input that's gone can fall back to another mapped port.
        // Surface this even when the virtual Symbiosis endpoint is available.
        const device = &l.from.device;
        if (ui.midi) |m| {
            if (device.len != 0 and m.find(.in, device) != null) continue;
            if (device.len == 0) {
                const inputs = m.slots.getPtr(.in);
                const any = for (inputs.items[0..inputs.count]) |*slot| {
                    if (slot.endpoint != 0 and slot.use.remote) break true;
                } else false;
                if (any) continue;
            }
        }
        if (missing == 0) first = if (device.len > 0) device.text() else "MIDI input";
        missing += 1;
    }
    if (mapped == 0) return r.set(.midi, .info, "No stage mappings. Keyboard and on-screen controls are available.", .{});
    if (missing > 0) return r.set(.midi, .review, "{d}/{d} mappings need a check. Connect {s} or enable MAP.", .{ missing, mapped, style.fit(first, 29) });
    r.set(.midi, .ok, "{d} mapped. All inputs enabled. Test the controls.", .{mapped});
}

fn order(r: *Report, s: *const Session) void {
    if (Sections.blocker(s)) |why| switch (why) {
        .recording => r.set(.transport, .problem, "Finish recording before launching a section.", .{}),
        .external_clock => r.set(.transport, .problem, "Turn off EXT to launch sections. MIDI clock owns the playhead.", .{}),
    } else r.set(.transport, .ok, "Section launches enabled.", .{});

    const checks = Sections.inspect(s);
    const rows = s.time.set.all();
    if (checks.launch.first) |i| {
        r.set(.sections, .problem, "{d} cannot launch. Check the start and end of section {d:0>2}.", .{ checks.launch.count, i + 1 });
        r.rows.getPtr(.sections).section = rows[i].id;
    } else if (checks.total == 0) {
        r.set(.sections, .review, "No sections yet. Add a marker or use + HERE.", .{});
    } else r.set(.sections, .ok, "{d} in the running order. All start and end points are valid.", .{checks.total});
    if (checks.backup.first) |i| {
        r.set(.backups, .problem, "{d} unavailable. Check mute, level, routing and audio at section {d:0>2}.", .{ checks.backup.count, i + 1 });
        r.rows.getPtr(.backups).section = rows[i].id;
    } else if (checks.assigned == 0) {
        r.set(.backups, .info, "No backup mixes assigned. Backups are optional.", .{});
    } else r.set(.backups, .ok, "{d} assigned. Audio available at every assigned start.", .{checks.assigned});
    if (checks.gaps.first) |i| {
        r.set(.gaps, .review, "{d} with gaps after the start. Rehearse section {d:0>2} first.", .{ checks.gaps.count, i + 1 });
        r.rows.getPtr(.gaps).section = rows[i].id;
    } else if (checks.assigned == checks.backup.count) {
        r.set(.gaps, .info, "{s}", .{if (checks.assigned == 0) "No backup audio to check." else "Fix the backup starts and recheck for gaps."});
    } else r.set(.gaps, .ok, "No gaps detected at sampled boundaries. Listen through each backup.", .{});
}

fn resources(r: *Report, s: *const Session) void {
    const media = Resources.inspect(s);
    if (media.sounds != 0) {
        r.set(.sounds, .problem, "{d} missing. Track {d} needs {s}. Use Find Missing Sounds.", .{ media.sounds, media.sound_track, style.fit(media.first_sound, 33) });
    } else r.set(.sounds, .ok, "No missing playback audio found in clips, takes or decks.", .{});

    if (media.plugins != 0) {
        var buf: [40]u8 = undefined;
        const where = if (media.plugin_track > 0) style.print(&buf, "Track {d}", .{media.plugin_track}) else "Rack";
        r.set(.plugins, .problem, "{d} unavailable     {s}    {s}     {d} failed workers", .{ media.plugins, where, style.fit(media.first_plugin, 26), media.workers_failed });
    } else if (media.state_warnings != 0) {
        r.set(.plugins, .review, "{d} with older saved states. Check {s} before reloading.", .{ media.state_warnings, style.fit(media.first_warning, 32) });
    } else if (media.total_plugins + media.bypassed == 0) {
        r.set(.plugins, .info, "No hosted plug-ins in use.", .{});
    } else r.set(.plugins, if (media.total_plugins == 0) .info else .ok, "{d} active     {d} isolated     {d} bypassed", .{ media.total_plugins, media.isolated, media.bypassed });
}

pub fn inspect(ui: *const Ui, s: *const Session, power: Power) Report {
    var r: Report = .{};
    r.soundcard(ui, s);
    r.controls(ui, s);
    switch (power) {
        .ac => r.set(.power, .ok, "Mac connected to AC power.", .{}),
        .battery => r.set(.power, .review, "Running on battery. Connect power before the show.", .{}),
        .ups => r.set(.power, .review, "Running on UPS battery. Check mains power.", .{}),
        .unknown => r.set(.power, .review, "Power source unknown. Check the Mac's power supply.", .{}),
    }
    r.order(s);
    r.resources(s);
    return r;
}

pub fn draw(r: *const Report, ui: *Ui) void {
    const g = &ui.screen;
    const count = r.issues();
    var buf: [96]u8 = undefined;
    const left = @max(24, @divTrunc(g.w - 1340, 2));
    const width = g.w - 2 * left;
    const lines: i32 = std.enums.values(Item).len;
    const height = @min(65, @divTrunc(g.h - 259, lines));
    const top = 64 + @divTrunc(g.h - 180 - 78 - height * lines, 2);
    g.spaced(.value, left, top + 13, style.bright, "PREFLIGHT", 2);
    const summary = if (count == 0) "No issues detected" else if (count == 1) "1 check needs attention" else style.print(&buf, "{d} checks need attention", .{count});
    g.text(.value, left + 136, top + 13, if (count > 0) style.cv else style.teal, summary);
    g.text(.body, left, top + 40, style.dim, "Last check only. Recheck after changing your setup or reconnecting a device.");
    ui.plate(left + width - 128, top + 15, 128, 34, .body, "RECHECK   R", style.teal, false, .{ .set_list = .recheck });
    for (std.enums.values(Item), 0..) |i, n| {
        const check = r.row(i);
        const y = top + 70 + @as(i32, @intCast(n)) * height;
        const mid = y + @divTrunc(height, 2);
        const color: u32 = switch (check.status) {
            .ok => style.teal,
            .info => style.dim,
            .review => style.cv,
            .problem => style.red,
        };
        const state: Text = switch (check.status) {
            .ok => "OK",
            .info => "INFO",
            .review => "REVIEW",
            .problem => "FIX",
        };
        g.rect(left, y, width, height - 2, if (n % 2 == 0) style.panel else style.deep);
        g.rect(left, y, 3, height - 2, color);
        g.text(.value, left + 19, mid - 9, style.bright, i.title());
        g.spaced(.body, left + 195, mid - 7, color, state, 1);
        const inset: i32 = if (check.section != null) 119 else 20;
        g.text(.body, left + 278, mid - 7, style.bright, style.fit(check.text(), style.body(width - 278 - inset)));
        if (check.section) |id| ui.plate(left + width - 105, mid - 14, 94, 26, .body, "SHOW ROW", color, false, .{ .set_list = .{ .select = id } });
    }
}
