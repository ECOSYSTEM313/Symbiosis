//! Modules that are made of others, on the rack. Folded, there is one panel with the
//! knobs and jacks that somebody has chosen, and they are those of the modules behind
//! it. Open, all of these stand there again behind a narrow plate, where one says what
//! goes on the panel, what it is called, and that it is kept for other songs.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Project = @import("../project.zig");
const Module = @import("../../rack/module.zig");
const Shapes = @import("shapes.zig");
const Screen = @import("../screen.zig");
const style = @import("style.zig");
const panel = @import("panel.zig");
const treads = @import("treads.zig");
const Bundle = Session.Bundle;
const Setting = Ui.Setting;
const Jack = Ui.Jack;
const rack = Ui.rack;
const Bundles = @This();

pub const plate_w = 74;
const color = style.teal;
const ending = ".premade";
const most_files = 400;
/// Sounds of samplers may be in there.
const most_bytes = 256 << 20;
/// One from the folder.
pub const Kept = struct { name: []const u8, path: []const u8 };

/// Which modules shall be one, while somebody clicks at them.
picking: bool = false,
ids: [Bundle.most]u32 = undefined,
many: usize = 0,
/// Clicks on its knobs and jacks put them on the panel, or take them off.
facing: u32 = 0,
/// Whoever keeps one twice wants the other one of that name to go.
twice: u32 = 0,
arena: ?std.heap.ArenaAllocator = null,
all: []const Kept = &.{},
/// Where the own ones are. Without it there are none.
folder: []const u8 = "",
known: bool = false,

pub const Press = union(enum) {
    /// Begins to choose, or thinks better of it.
    choose,
    box_track,
    pick: u32,
    join,
    /// The panel itself, which can be dragged.
    hold: u32,
    fold: u32,
    open: u32,
    face: u32,
    name: u32,
    keep: u32,
    apart: u32,
    remove: u32,
    knob: Setting,
    jack: Jack,
};

pub fn deinit(x: *Bundles) void {
    if (x.arena) |*a| a.deinit();
    x.* = .{ .folder = x.folder };
}
/// Reads the folder, unless it is known already.
pub fn look(ui: *Ui, s: *const Session) void {
    const x = &ui.bundles;
    if (x.known) return;
    x.known = true;
    // Nobody may hold on to the old list.
    if (ui.browser.picked) |p| if (p == .kept) {
        ui.browser.picked = null;
    };
    if (ui.drag == .carry and ui.drag.carry.what == .pick and ui.drag.carry.what.pick == .kept) ui.drag = .none;
    if (x.arena) |*a| a.deinit();
    x.arena = .init(s.engine.alloc);
    x.all = &.{};
    x.all = x.scan(x.arena.?.allocator(), ui.io orelse return) catch |e| return ui.say(e);
}
fn scan(x: *const Bundles, a: std.mem.Allocator, io: std.Io) ![]const Kept {
    var list: std.ArrayList(Kept) = .empty;
    if (x.folder.len == 0) return list.items;
    var dir = std.Io.Dir.cwd().openDir(io, x.folder, .{ .iterate = true }) catch return list.items;
    defer dir.close(io);
    var it = dir.iterate();
    while (it.next(io) catch null) |e| {
        if (e.kind == .directory or e.name.len == 0 or e.name[0] == '.' or !std.mem.endsWith(u8, e.name, ending)) continue;
        if (list.items.len == most_files) break;
        try list.append(a, .{ .name = try a.dupe(u8, e.name[0 .. e.name.len - ending.len]), .path = try std.fs.path.join(a, &.{ x.folder, e.name }) });
    }
    std.mem.sort(Kept, list.items, {}, struct {
        fn before(_: void, p: Kept, q: Kept) bool {
            return std.ascii.lessThanIgnoreCase(p.name, q.name);
        }
    }.before);
    return list.items;
}
/// Puts one from the folder on a row. It belongs to a track, or to the master.
pub fn loadPad(ui: *Ui, s: *Session, kept: *const Kept, pad: Ui.Setting) !void {
    const io = ui.io orelse return error.NoPreset;
    const alloc = s.engine.alloc;
    const text = std.Io.Dir.cwd().readFileAlloc(io, kept.path, alloc, .limited(most_bytes)) catch |e| return if (e == error.OutOfMemory) e else error.NoPreset;
    defer alloc.free(text);
    _ = try Session.PadChain.kept(s, pad.id, @intCast(pad.index), text, kept.name);
}

pub fn load(ui: *Ui, s: *Session, kept: *const Kept, row: u16, before: ?u32) !void {
    const io = ui.io orelse return;
    const alloc = s.engine.alloc;
    const text = std.Io.Dir.cwd().readFileAlloc(io, kept.path, alloc, .limited(most_bytes)) catch |e| return if (e == error.OutOfMemory) e else error.NoPreset;
    defer alloc.free(text);
    const i = Ui.devices.strip(ui, s);
    const start = s.places.items.len;
    const m = try Project.takePremade(alloc, s, text, kept.name, row, if (i < s.strips.items.len) s.strips.items[i].module.id else 0);
    errdefer while (s.places.items.len > start) s.drop(s.places.items[s.places.items.len - 1].id);
    try s.engine.publish(&s.patch);
    Bundle.move(s, Bundle.of(s, m.id).?.number, row, before);
    ui.show(s, m.id);
}

pub fn press(ui: *Ui, s: *Session, what: Press, x: i32, y: i32, twice: bool) void {
    const b = &ui.bundles;
    if (what != .keep) b.twice = 0;
    switch (what) {
        .box_track => if (!twice and !ui.view_locked) {
            const number = Bundle.boxTrack(s, Ui.devices.strip(ui, s)) catch |err| return ui.say(err);
            b.facing = 0;
            b.picking = false;
            b.many = 0;
            ui.focus = .{ .device = Bundle.first(s, number).?.id };
            show(ui, s, number);
            ui.status = "Track rack folded. OPEN reveals the chains. PANEL selects controls, SPLIT leaves the wiring in place.";
        },
        .choose => {
            b.picking = !b.picking;
            b.many = 0;
            b.facing = 0;
        },
        .pick => |id| if (std.mem.findScalar(u32, b.ids[0..b.many], id)) |k| {
            std.mem.copyForwards(u32, b.ids[k .. b.many - 1], b.ids[k + 1 .. b.many]);
            b.many -= 1;
        } else if (b.many < b.ids.len) {
            b.ids[b.many] = id;
            b.many += 1;
        } else ui.say(error.TooManyInside),
        .join => {
            const number = Bundle.gather(s, b.ids[0..b.many], "My module") catch |e| return ui.say(e);
            b.picking = false;
            b.many = 0;
            b.facing = number;
            show(ui, s, number);
            begin(ui, s, number);
        },
        .hold => |n| {
            const p = Bundle.first(s, n) orelse return;
            ui.focus = .{ .device = p.id };
            if (s.stripOf(p.id)) |i| if (i != s.open.strip or ui.master) ui.select(s, i);
            ui.drag = .{ .carry = .{ .what = .{ .bundle = n }, .x = x, .y = y } };
        },
        .fold, .open => |n| if (!twice) {
            Bundle.fold(s, n, what == .fold);
            b.facing = 0;
            show(ui, s, n);
        },
        .face => |n| if (!twice) {
            b.facing = if (b.facing == n) 0 else n;
            b.picking = false;
        },
        .name => |n| begin(ui, s, n),
        .keep => |n| keep(ui, s, n),
        .apart => |n| {
            Bundle.dissolve(s, n);
            b.facing = 0;
        },
        .remove => |n| if (!twice) ui.say(Bundle.remove(s, n)),
        .knob => |k| if (Bundle.of(s, k.id)) |x_| x_.flip(k.index),
        .jack => |j| if (Bundle.of(s, j.id)) |x_| x_.flipJack(j.output, j.index),
    }
}
/// All of it if there is room, and its beginning if there is not.
fn show(ui: *Ui, s: *const Session, number: u32) void {
    const p = Bundle.first(s, number) orelse return;
    var last = p.id;
    for (s.places.items) |x| if (x.bundle.number == number and x.row == p.row) {
        last = x.id;
    };
    rack.reveal(ui, s, last);
    rack.reveal(ui, s, p.id);
}
fn begin(ui: *Ui, s: *const Session, number: u32) void {
    const p = Bundle.first(s, number) orelse return;
    ui.typing = .{ .bundle = number };
    ui.text = p.bundle.name;
}
fn keep(ui: *Ui, s: *Session, number: u32) void {
    const x = &ui.bundles;
    const io = ui.io orelse return;
    const p = Bundle.first(s, number) orelse return;
    const alloc = s.engine.alloc;
    const text = Project.writePremade(alloc, s, number) catch |e| return ui.say(e);
    defer alloc.free(text);
    var room: [@import("../../rack/label.zig").room + 16]u8 = undefined;
    const got = Shapes.store(alloc, io, x.folder, Shapes.fileName(p.bundle.name.text(), ending, &room), text, most_bytes, x.twice == number) catch |e| return ui.say(e);
    x.twice = if (got == .there) number else 0;
    if (got == .new or got == .replaced) x.known = false;
    ui.status = switch (got) {
        .new => "It is among the premade modules in the browser now.",
        .same => "The browser has it already.",
        .replaced => "The one in the browser is this one now. Songs keep what they have.",
        .there => "There is another one of this name. KEEP once more replaces it, or give this one another name.",
    };
}
/// What the bar above the rack says meanwhile.
pub fn hint(ui: *const Ui) ?[]const u8 {
    const b = &ui.bundles;
    return if (b.picking) "Click the modules to join." else if (b.facing != 0) "Click what goes on the panel, then FOLD." else null;
}
/// Forgets what is gone.
pub fn settle(ui: *Ui, s: *const Session) void {
    const b = &ui.bundles;
    if (ui.view != .rack) {
        b.picking = false;
        b.facing = 0;
    }
    var n: usize = 0;
    for (b.ids[0..b.many]) |id| if (Bundle.fits(s, id)) {
        b.ids[n] = id;
        n += 1;
    };
    b.many = n;
    if (b.facing != 0) {
        const p = Bundle.first(s, b.facing);
        if (p == null or p.?.bundle.folded) b.facing = 0;
    }
}
/// The buttons in that bar. Tells where the next thing goes.
pub fn bar(ui: *Ui, x: i32, y: i32) i32 {
    const b = &ui.bundles;
    if (!b.picking) {
        const main = ui.areas().main;
        const space = main.x + main.w - x;
        // Leave room for the main Rack's WINDOW button at intermediate widths.
        const wide = space >= 198 and (!Ui.RackWindow.native or ui.rack_window.detached or space >= 244);
        const w: i32 = if (wide) 108 else 58;
        ui.small(x, y, w, 20, if (wide) "MAKE A MODULE" else "MODULE", color, false, .{ .bundle = .choose });
        if (space < w + 85) return x + w + 8;
        ui.small(x + w + 4, y, 80, 20, "BOX TRACK", if (ui.view_locked) style.off else color, false, .{ .bundle = .box_track });
        return x + w + 92;
    }
    var buf: [32]u8 = undefined;
    ui.small(x, y, 70, 20, style.print(&buf, "JOIN  {d}", .{b.many}), if (b.many < 2) style.off else color, b.many >= 2, .{ .bundle = .join });
    ui.small(x + 74, y, 56, 20, "CANCEL", style.dim, false, .{ .bundle = .choose });
    return x + 138;
}

const Cell = struct { id: u32, index: u8, x: i32, row: i32, w: i32 };
/// Two lines, the first one filled first. Tells how wide they are.
fn lay(s: *const Session, number: u32, out: *[Bundle.widest]Cell) struct { []const Cell, i32 } {
    var room: [Bundle.widest]Bundle.Knob = undefined;
    const all = Bundle.face(s, number, &room);
    var total: i32 = 0;
    for (all, out[0..all.len]) |k, *c| {
        const p = &s.patch.find(k.id).?.about.params[k.index];
        c.* = .{ .id = k.id, .index = k.index, .x = 0, .row = 0, .w = if (p.labels == null) 1 else 2 };
        total += c.w;
    }
    var across = @divTrunc(total + 1, 2);
    while (true) : (across += 1) {
        var x: i32 = 0;
        var row: i32 = 0;
        for (out[0..all.len]) |*c| {
            if (row == 0 and x + c.w > across) {
                row = 1;
                x = 0;
            }
            c.x = x;
            c.row = row;
            x += c.w;
        }
        if (row == 0 or x <= across) return .{ out[0..all.len], across };
    }
}
/// The steps of a drum sequencer are on the panel as well, because nobody can play it
/// without them.
fn stepsOf(s: *const Session, number: u32) ?*Module {
    var room: [Bundle.most]u32 = undefined;
    for (Bundle.members(s, number, &room)) |id| {
        const m = s.patch.find(id) orelse continue;
        if (treads.width(m.kind) > 0) return m;
    }
    return null;
}
fn front(s: *const Session, number: u32) i32 {
    return if (stepsOf(s, number)) |m| treads.width(m.kind) else 0;
}
pub fn width(s: *const Session, number: u32) i32 {
    var cells: [Bundle.widest]Cell = undefined;
    var a: [Bundle.widest]Bundle.Jack = undefined;
    var b: [Bundle.widest]Bundle.Jack = undefined;
    const p = Bundle.first(s, number) orelse return 0;
    const many_jacks: i32 = @intCast(Bundle.jacks(s, number, false, &a).len + Bundle.jacks(s, number, true, &b).len);
    return @max(front(s, number) + lay(s, number, &cells)[1] * panel.unit + 8, @max(many_jacks * panel.unit + 8, Screen.measure(.body, style.fit(p.bundle.name.text(), 40), 0) + 90));
}
/// The one thing that is meant where several have the same name.
fn alias(buf: *[32]u8, name: []const u8, nth: usize, total: usize, room: usize) []const u8 {
    if (total < 2 or nth == 0) return name;
    return style.print(buf, "{s} {d}", .{ style.fit(name, room), nth + 1 });
}

pub fn drawFolded(ui: *Ui, s: *const Session, b: *rack.Box) void {
    const g = &ui.screen;
    const p = Bundle.first(s, b.bundle) orelse return;
    const lit = if (ui.focus == .device) Bundle.within(s, b.bundle, ui.focus.device) else false;
    const window = ui.look.dress(g, s, if (s.stripOf(b.id)) |i| s.goal(i).skin.text() else "");
    defer ui.look.back(g, window);
    g.rect(b.x, b.y, b.w, rack.height(ui), style.panel);
    g.frame(b.x, b.y, b.w, rack.height(ui), if (lit) style.bright else style.edge);
    ui.hit(b.x, b.y, b.w, rack.height(ui), .{ .bundle = .{ .hold = b.bundle } });
    // Its color says whose it is, and the second line that there is more behind it.
    const mine: u32 = if (s.stripOf(b.id)) |i| style.tracks[s.strips.items[i].number] else style.dim;
    g.rect(b.x, b.y, b.w, 2, mine);
    g.rect(b.x + 3, b.y + 4, b.w - 6, 1, mine);
    const right = b.x + b.w - 4;
    g.center(.body, right - 8, b.y + 14, style.dim, "×", 0);
    ui.hit(right - 18, b.y + 3, 22, 20, .{ .bundle = .{ .remove = b.bundle } });
    g.center(.small, right - 38, b.y + 14, color, "OPEN", 0);
    ui.hit(right - 56, b.y + 3, 36, 20, .{ .bundle = .{ .open = b.bundle } });
    g.text(.body, b.x + 8, b.y + 7, if (lit) 0xffffff else style.bright, style.fit(p.bundle.name.text(), style.body(b.w - 78)));

    const left = b.x + 4 + front(s, b.bundle);
    if (stepsOf(s, b.bundle)) |m| treads.draw(ui, m, b.x + 6, b.y + 26, 2);
    b.first = ui.count;
    var cells: [Bundle.widest]Cell = undefined;
    const all = lay(s, b.bundle, &cells)[0];
    for (all, 0..) |c, i| {
        const m = s.patch.find(c.id).?;
        const name = panel.nameOf(m, c.index) orelse continue;
        var nth: usize = 0;
        var total: usize = 0;
        for (all, 0..) |o, k| if (std.mem.eql(u8, panel.nameOf(s.patch.find(o.id).?, o.index) orelse "", name)) {
            nth += @intFromBool(k < i);
            total += 1;
        };
        var buf: [32]u8 = undefined;
        ui.alias = if (total > 1 and nth > 0) alias(&buf, name, nth, total, 6) else null;
        defer ui.alias = null;
        panel.setting(ui, s, m, c.index, left + c.x * panel.unit, b.y + 26 + c.row * panel.line);
    }
    b.end = ui.count;
    rack.targets(ui, s, b);
    for ([_]bool{ false, true }) |output| {
        var room: [Bundle.widest]Bundle.Jack = undefined;
        const jacks = Bundle.jacks(s, b.bundle, output, &room);
        for (jacks, 0..) |j, i| {
            const m = s.patch.find(j.id).?;
            const name = m.jackName(output, j.index);
            var nth: usize = 0;
            var total: usize = 0;
            for (jacks, 0..) |o, k| if (std.mem.eql(u8, s.patch.find(o.id).?.jackName(output, o.index), name)) {
                nth += @intFromBool(k < i);
                total += 1;
            };
            var buf: [32]u8 = undefined;
            var short: [64]u8 = undefined;
            rack.drawJack(ui, s, m, .{ .id = j.id, .output = output, .index = j.index }, jackAt(b, output, i, jacks.len), alias(&buf, style.brief(&short, name, 8), nth, total, 6));
        }
    }
}
fn jackAt(b: *const rack.Box, output: bool, i: usize, total: usize) [2]i32 {
    const k: i32 = @intCast(i);
    const n: i32 = @intCast(total);
    return .{ if (output) b.x + b.w - 4 - panel.unit * (n - k) + panel.unit / 2 else b.x + 4 + panel.unit * k + panel.unit / 2, rack.jackY(b, output) };
}
/// Where a jack of a module behind this panel is on it.
pub fn where(s: *const Session, b: *const rack.Box, j: Jack) ?[2]i32 {
    var room: [Bundle.widest]Bundle.Jack = undefined;
    const all = Bundle.jacks(s, b.bundle, j.output, &room);
    for (all, 0..) |x, i| if (x.id == j.id and x.index == j.index) return jackAt(b, j.output, i, all.len);
    return null;
}

/// Stands before the modules while they can be seen.
pub fn drawPlate(ui: *Ui, s: *const Session, b: *const rack.Box) void {
    const g = &ui.screen;
    const p = Bundle.first(s, b.bundle) orelse return;
    const n = b.bundle;
    g.rect(b.x, b.y, b.w, rack.height(ui), style.raised);
    g.frame(b.x, b.y, b.w, rack.height(ui), color);
    ui.hit(b.x, b.y, b.w, rack.height(ui), .{ .bundle = .{ .hold = n } });
    const typing = ui.typing == .bundle and ui.typing.bundle == n;
    var buf: [128]u8 = undefined;
    // Its end is what somebody types at.
    const room = style.small(b.w - 10);
    const whole = if (typing) style.tail(style.print(&buf, "{s}_", .{ui.text.text()}), 2 * room) else p.bundle.name.text();
    const first = style.fit(whole, room);
    const rest = whole[first.len..];
    g.rect(b.x + 3, b.y + 4, b.w - 6, 30, if (typing) style.back else style.panel);
    g.text(.small, b.x + 6, b.y + 7, style.bright, first);
    g.text(.small, b.x + 6, b.y + 20, style.bright, style.fit(rest, room));
    ui.hit(b.x + 3, b.y + 4, b.w - 6, 30, .{ .bundle = .{ .name = n } });
    const facing = ui.bundles.facing == n;
    for ([_][]const u8{ "FOLD", "PANEL", "KEEP", "SPLIT" }, [_]Press{ .{ .fold = n }, .{ .face = n }, .{ .keep = n }, .{ .apart = n } }, 0..) |label, what, i| {
        const y = b.y + 40 + @as(i32, @intCast(i)) * 26;
        ui.small(b.x + 4, y, b.w - 8, 21, label, if (what == .apart) style.dim else color, what == .face and facing, .{ .bundle = what });
    }
}
/// What lies over an open module while somebody chooses. It gets the clicks.
pub fn overlay(ui: *Ui, s: *const Session, b: *const rack.Box, m: *const Module) void {
    const x = &ui.bundles;
    const g = &ui.screen;
    if (x.picking) {
        if (!Bundle.fits(s, b.id)) return;
        const on = std.mem.findScalar(u32, x.ids[0..x.many], b.id) != null;
        for (0..if (on) @as(usize, 3) else 1) |i| {
            const k: i32 = @intCast(i);
            g.frame(b.x + k, b.y + k, b.w - 2 * k, rack.height(ui) - 2 * k, color);
        }
        return ui.hit(b.x, b.y, b.w, rack.height(ui), .{ .bundle = .{ .pick = b.id } });
    }
    const p = Bundle.of(s, b.id) orelse return;
    // One can see that they belong together.
    g.rect(b.x, b.y + rack.height(ui) - 3, b.w, 3, color);
    if (x.facing != p.number) return;
    var i = b.first;
    const end = b.end;
    while (i < end) : (i += 1) {
        const k = rack.setting(ui.hits[i].action) orelse continue;
        if (k.id != m.id or k.index >= Bundle.most_knobs) continue;
        var a = ui.hits[i].at;
        // A choice has two halves.
        if (i + 1 < end) if (rack.setting(ui.hits[i + 1].action)) |other| if (std.meta.eql(k, other)) {
            i += 1;
            a.w += ui.hits[i].at.w;
        };
        const on = p.has(k.index);
        g.frame(a.x + 1, a.y, a.w - 2, a.h - 2, if (on) color else style.edge);
        if (on) g.frame(a.x + 2, a.y + 1, a.w - 4, a.h - 4, color);
        ui.hit(a.x, a.y, a.w, a.h, .{ .bundle = .{ .knob = k } });
    }
    for ([_]bool{ false, true }) |output| for (0..if (output) m.about.out.len else m.about.in.len) |k| {
        if (!m.shows(output, k)) continue;
        const at = rack.jackAt(m, b, output, k);
        const j = Jack{ .id = m.id, .output = output, .index = @intCast(k) };
        const on = p.hasJack(output, k);
        const half = panel.unit / 2;
        g.frame(at[0] - half + 2, at[1] - 13, panel.unit - 4, 39, if (on) color else style.edge);
        if (on) g.frame(at[0] - half + 3, at[1] - 12, panel.unit - 6, 37, color);
        ui.hit(at[0] - half, at[1] - 14, panel.unit, 42, .{ .bundle = .{ .jack = j } });
    };
}
