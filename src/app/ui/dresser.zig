//! The page LOOK of the settings: a skin for the window, for one track or for one device,
//! the parts that go with it, and own ones. Whoever changes a color of a built-in skin
//! gets a copy of it, and that is kept as a file.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const Screen = @import("../screen.zig");
const Ink = @import("../ink.zig");
const Label = @import("../../rack/label.zig");
const Theme = @import("theme/root.zig");
const style = @import("style.zig");
const panel = @import("panel.zig");
const Skin = Theme.Skin;
const Tone = Theme.Tone;
const Kit = Theme.Kit;
const Area = style.Area;
const Dresser = @This();

/// What wears it. Tracks and devices go by their modules.
pub const Target = union(enum) { window, track: u32, device: u32 };
/// Where a skin comes from: none of its own, the computer, or only this song.
const Pick = union(enum) { none, shelf: usize, song: usize };
pub const Axis = enum { hue, color, light };
pub const Field = enum { name, hex };
pub const Press = union(enum) {
    open: Target,
    target: Target,
    pick: Pick,
    kit: Kit,
    knob: i32,
    fader: i32,
    meter: i32,
    face: i32,
    clip_face: Theme.faces.Face,
    edge: i32,
    copy,
    remove,
    text: Field,
    folder,
    tone: Tone,
    axis: Axis,
    /// The next skin or the other parts, always for the window.
    step: i32,
    era: Kit,
};

target: Target = .window,
tone: Tone = .teal,
/// The chosen color as its sliders have it. A grey has forgotten its hue.
axes: [3]f32 = .{ 0, 0, 0 },
of: u32 = 0xffffffff,
scroll: i32 = 0,
/// An own skin that is not in its file yet.
dirty: Label = .{},

const list_w = 256;
const row = 24;
const most_color = 0.26;

fn module(ui: *const Ui, s: *const Session) ?*Module {
    const id = switch (ui.dresser.target) {
        .window => return null,
        .track, .device => |id| id,
    };
    return s.patch.find(id);
}
/// The name of what the target wears, or nothing.
fn nameNow(ui: *const Ui, s: *const Session) []const u8 {
    if (ui.dresser.target == .window) return ui.look.skin().name.text();
    return Theme.nameOf(module(ui, s) orelse return "");
}
fn skinNow(ui: *const Ui, s: *const Session) *const Skin {
    if (ui.dresser.target == .window) return ui.look.skin();
    return ui.look.find(s, nameNow(ui, s)) orelse ui.look.skin();
}
fn pickNow(ui: *const Ui, s: *const Session) Pick {
    const name = nameNow(ui, s);
    if (ui.look.wardrobe) |w| if (w.find(name)) |i| return .{ .shelf = i };
    for (s.skins.items, 0..) |*x, i| if (std.mem.eql(u8, x.name.text(), name)) return .{ .song = i };
    return .none;
}
/// The song may have changed behind the page.
fn check(ui: *Ui, s: *const Session) void {
    if (ui.dresser.target != .window and module(ui, s) == null) ui.dresser.target = .window;
}

pub fn press(ui: *Ui, s: *Session, what: Press, x: i32, y: i32) void {
    // The grid switch changes only the window preference. Keep the saved
    // skin, any track overrides and the editor's current target intact.
    if (what == .clip_face) {
        var skin = ui.look.skin().*;
        if (skin.parts.face == what.clip_face) return;
        settle(ui);
        skin.parts.face = what.clip_face;
        return dress(ui, &skin);
    }
    const d = &ui.dresser;
    check(ui, s);
    ui.say(act(ui, s, what));
    switch (what) {
        .axis => |a| {
            ui.drag = .{ .skin = a };
            move(ui, s, x, y);
        },
        else => settle(ui),
    }
    // Another color or another skin has other sliders.
    if (d.of != colorNow(ui, s)) follow(ui, s);
}
fn act(ui: *Ui, s: *Session, what: Press) !void {
    const d = &ui.dresser;
    const w = ui.look.wardrobe orelse return error.NoSkin;
    switch (what) {
        .open => |to| {
            Ui.Preferences.show(ui, s, .look);
            if (ui.preferences.current == .look) d.target = to;
            reveal(ui, s);
        },
        .target => |to| d.target = to,
        .pick => |p| switch (p) {
            .none => try wear(ui, s, null),
            .shelf => |i| if (i < w.len()) try wear(ui, s, w.at(i)),
            .song => |i| if (i < s.skins.items.len) {
                const skin = s.skins.items[i];
                try wear(ui, s, &skin);
            },
        },
        .step => |by| {
            const n: i32 = @intCast(w.len());
            const at: i32 = if (w.find(ui.look.skin().name.text())) |i| @intCast(i) else 0;
            dress(ui, w.at(@intCast(@mod(at + by, n))));
        },
        .era => |k| try parts(ui, s, .window, .{ .kit = k }),
        .kit => |k| try parts(ui, s, d.target, .{ .kit = k }),
        .knob => |by| try parts(ui, s, d.target, .{ .knob = by }),
        .fader => |by| try parts(ui, s, d.target, .{ .fader = by }),
        .meter => |by| try parts(ui, s, d.target, .{ .meter = by }),
        .face => |by| try parts(ui, s, d.target, .{ .face = by }),
        .clip_face => unreachable, // handled before opening the wardrobe
        .edge => |by| try parts(ui, s, d.target, .{ .edge = by }),
        .copy => {
            const from = skinNow(ui, s).*;
            const i = try w.add(&from, from.name.text());
            try wear(ui, s, w.at(i));
            ui.status = style.print(&ui.words, "{s} is yours. Its colors and parts can be changed, and it is kept on this Mac.", .{w.at(i).name.text()});
        },
        .remove => {
            const i = w.find(nameNow(ui, s)) orelse return;
            if (!w.owns(i)) return;
            const name = w.at(i).name;
            d.dirty = .{};
            try w.remove(i);
            // What wears it in this song keeps it, because the song has a copy.
            if (std.mem.eql(u8, ui.look.skin().name.text(), name.text())) dress(ui, w.at(0)) else ui.look.refresh();
            ui.status = style.print(&ui.words, "{s} is gone from this Mac. Songs that use it keep their copies.", .{name.text()});
        },
        .text => |f| {
            if (f == .name) {
                const i = w.find(nameNow(ui, s)) orelse return;
                if (!w.owns(i)) return;
                ui.text = w.at(i).name;
            } else {
                var buf: [8]u8 = undefined;
                const c = colorNow(ui, s);
                ui.text = if (c == Skin.from_kit) .{} else .from(style.print(&buf, "{x:0>6}", .{c}));
            }
            ui.typing = .{ .skin = f };
        },
        .folder => ui.wants = .skins,
        // A second click on what a knob is made of gives it back to its kit.
        .tone => |t| if (t == d.tone and @backingInt(t) >= @backingInt(Tone.body) and colorNow(ui, s) != Skin.from_kit) try paint(ui, s, Skin.from_kit) else {
            d.tone = t;
            d.of = Skin.from_kit - 1;
        },
        .axis => {},
    }
}
/// The window wears this, now and after the next start.
pub fn dress(ui: *Ui, skin: *const Skin) void {
    const x = skin.*;
    ui.look.wear(&x);
    if (ui.look.wardrobe) |w| w.remember(&x) catch {
        ui.status = "The skin could not be remembered for the next start.";
    };
}
fn wear(ui: *Ui, s: *Session, skin: ?*const Skin) !void {
    if (ui.dresser.target == .window) return dress(ui, skin orelse return);
    const m = module(ui, s) orelse return;
    try give(ui, s, m, skin);
}
/// A track or a device wears it, and the song takes own ones along.
pub fn give(ui: *Ui, s: *Session, m: *Module, skin: ?*const Skin) !void {
    if (skin) |x| {
        if (x.group == .own) try s.keepSkin(x);
        m.skin = x.name;
    } else m.skin = if (Theme.housing(m.kind).len > 0) .from(Theme.plain) else .{};
    // One that its own text asks for would come back.
    if (m.state == .protein and skin == null and Theme.nameOf(m).len > 0) {
        ui.status = "This device names a skin in its text. Take the line “# skin” out of it in the lab.";
    }
}
const Part = union(enum) { kit: Kit, knob: i32, fader: i32, meter: i32, face: i32, edge: i32 };
fn parts(ui: *Ui, s: *Session, target: Target, what: Part) !void {
    const d = &ui.dresser;
    const kept = d.target;
    d.target = target;
    defer d.target = kept;
    check(ui, s);
    var x = skinNow(ui, s).*;
    switch (what) {
        .kit => |k| {
            x.kit = k;
            x.parts = k.parts();
        },
        inline else => |by, tag| {
            const to = &@field(x.parts, @tagName(tag));
            const n: i32 = @TypeOf(to.*).names.len;
            to.* = @fromBackingInt(@intCast(@mod(@as(i32, @backingInt(to.*)) + by, n)));
        },
    }
    const w = ui.look.wardrobe.?;
    const own = if (w.find(x.name.text())) |i| w.owns(i) else false;
    // The window may have other parts than its skin came with.
    if (d.target == .window and !own) return dress(ui, &x);
    try change(ui, s, &x);
}
/// What the target wears looks like this now. If it is a built-in one, a copy of it does.
fn change(ui: *Ui, s: *Session, skin: *const Skin) !void {
    const w = ui.look.wardrobe orelse return error.NoSkin;
    var x = skin.*;
    const old = x.name;
    const i = if (w.find(old.text())) |i| (if (w.owns(i)) i else null) else null;
    if (i) |k| w.hold(k, &x) else {
        const k = try w.add(&x, old.text());
        x = w.at(k).*;
        try wear(ui, s, &x);
        ui.status = style.print(&ui.words, "This is {s} now, a copy that is yours.", .{x.name.text()});
    }
    x.group = .own;
    ui.dresser.dirty = x.name;
    if (s.skinBy(x.name.text()) != null) try s.keepSkin(&x);
    // The window wears the same one, whoever was meant.
    if (std.mem.eql(u8, ui.look.skin().name.text(), x.name.text())) ui.look.wear(&x) else ui.look.refresh();
}
/// Writes down what has changed, once the mouse lets go.
pub fn settle(ui: *Ui) void {
    const d = &ui.dresser;
    if (d.dirty.len == 0) return;
    const w = ui.look.wardrobe orelse return;
    const i = w.find(d.dirty.text()) orelse return;
    d.dirty = .{};
    const skin = w.at(i).*;
    w.put(i, &skin) catch {
        ui.status = "The skin could not be written into its file.";
    };
    if (std.mem.eql(u8, ui.look.skin().name.text(), skin.name.text())) w.remember(&skin) catch {};
}
fn colorNow(ui: *const Ui, s: *const Session) u32 {
    return skinNow(ui, s).get(ui.dresser.tone);
}
/// What it looks like, even if only the kit knows.
fn shown(skin: *const Skin, t: Tone) u32 {
    const c = skin.get(t);
    if (c != Skin.from_kit) return c;
    const p = Theme.kits.palette(skin);
    return switch (t) {
        .body => p.body,
        .cap => p.cap,
        else => p.mark,
    };
}
fn follow(ui: *Ui, s: *const Session) void {
    const d = &ui.dresser;
    d.of = colorNow(ui, s);
    const x = Ink.lab(shown(skinNow(ui, s), d.tone));
    const c = x.chroma();
    d.axes = .{ if (c > 0.004) x.hue() else d.axes[0], @min(1, c / most_color), x.l };
}
fn paint(ui: *Ui, s: *Session, color: u32) !void {
    var x = skinNow(ui, s).*;
    if (x.get(ui.dresser.tone) == color) return;
    x.set(ui.dresser.tone, color);
    try change(ui, s, &x);
}
fn sliderAt(ui: *const Ui, a: Axis) Area {
    const p = Places.of(ui);
    const wide = @divTrunc(p.right.w - 24, 3);
    return .{ .x = p.right.x + @as(i32, @backingInt(a)) * (wide + 12), .y = p.edit + 34, .w = wide, .h = 14 };
}
pub fn move(ui: *Ui, s: *Session, x: i32, _: i32) void {
    if (ui.drag != .skin) return;
    const d = &ui.dresser;
    const a = sliderAt(ui, ui.drag.skin);
    d.axes[@backingInt(ui.drag.skin)] = std.math.clamp(@as(f32, @floatFromInt(x - a.x)) / @as(f32, @floatFromInt(a.w - 1)), 0, 1);
    const axes = d.axes;
    paint(ui, s, colorAt(axes)) catch |e| ui.say(e);
    d.of = colorNow(ui, s);
    // What no display can show does not push the sliders back.
    d.axes = axes;
}
fn colorAt(axes: [3]f32) u32 {
    return Ink.rgb(.from(axes[2], axes[1] * most_color, axes[0]));
}
/// Something was typed.
pub fn typed(ui: *Ui, s: *Session, f: Field) void {
    ui.say(take(ui, s, f));
    settle(ui);
    follow(ui, s);
}
fn take(ui: *Ui, s: *Session, f: Field) !void {
    const w = ui.look.wardrobe orelse return;
    if (f == .hex) return paint(ui, s, Skin.hex(ui.text.text()) orelse {
        ui.status = "A color has six digits, such as 45dcc0.";
        return;
    });
    const old = nameNow(ui, s);
    const i = w.find(old) orelse return;
    const wish = std.mem.trim(u8, ui.text.text(), " ");
    if (!w.owns(i) or wish.len == 0 or std.mem.eql(u8, wish, old)) return;
    var x = w.at(i).*;
    const before = x.name;
    x.name = .from(wish);
    try w.put(i, &x);
    x = w.at(i).*;
    ui.dresser.dirty = .{};
    // Whatever wears it goes along.
    for (s.skins.items) |*y| if (std.mem.eql(u8, y.name.text(), before.text())) {
        y.name = x.name;
    };
    for (s.patch.modules.items) |m| if (std.mem.eql(u8, m.skin.text(), before.text())) {
        m.skin = x.name;
    };
    if (std.mem.eql(u8, ui.look.skin().name.text(), before.text())) dress(ui, &x) else ui.look.refresh();
}
/// The page opens. Files may have come into the folder since the last time.
pub fn enter(ui: *Ui, s: *Session) void {
    settle(ui);
    check(ui, s);
    ui.dresser.of = Skin.from_kit - 1;
    if (ui.look.wardrobe) |w| {
        w.read() catch |e| ui.say(e);
        ui.look.refresh();
    }
    follow(ui, s);
    reveal(ui, s);
}
/// A file with a skin was dropped on the window.
pub fn import(ui: *Ui, s: *Session, path: []const u8) void {
    const w = ui.look.wardrobe orelse return;
    const i = w.import(path) catch |e| return ui.say(e);
    ui.look.refresh();
    if (ui.preferences.current != .look) ui.dresser.target = .window;
    wear(ui, s, w.at(i)) catch |e| return ui.say(e);
    follow(ui, s);
    ui.status = style.print(&ui.words, "{s} is one of your skins now.", .{w.at(i).name.text()});
}
pub fn accepts(path: []const u8) bool {
    return std.ascii.endsWithIgnoreCase(path, Theme.Wardrobe.ending);
}

const Places = struct {
    list: Area,
    right: Area,
    show: i32,
    kits: i32,
    colors: i32,
    edit: i32,

    fn of(ui: *const Ui) Places {
        const g = &ui.screen;
        const right = Area{ .x = 20 + list_w + 20, .y = 112, .w = g.w - list_w - 60, .h = g.h - 152 };
        // What is left over goes to the picture.
        return .{
            .list = .{ .x = 20, .y = 134, .w = list_w, .h = g.h - 184 },
            .right = right,
            .show = 176,
            .kits = g.h - 40 - 268,
            .colors = g.h - 40 - 168,
            .edit = g.h - 40 - 82,
        };
    }
};
/// One line after the other, with what it is and how tall.
const Lines = struct {
    ui: *const Ui,
    s: *const Session,
    i: usize = 0,
    group: ?Skin.Group = null,
    waits: ?Pick = null,
    step: enum { none, shelf, song, over } = .none,
    y: i32 = 0,

    const Line = struct { y: i32, h: i32, what: union(enum) { title: []const u8, pick: Pick } };
    fn put(l: *Lines, h: i32, what: @FieldType(Line, "what")) Line {
        defer l.y += h;
        return .{ .y = l.y, .h = h, .what = what };
    }
    fn next(l: *Lines) ?Line {
        if (l.waits) |p| {
            l.waits = null;
            return l.put(row, .{ .pick = p });
        }
        switch (l.step) {
            .none => {
                l.step = .shelf;
                return if (l.ui.dresser.target == .window) l.next() else l.put(row, .{ .pick = .none });
            },
            .shelf => {
                const w = l.ui.look.wardrobe orelse return null;
                if (l.i == w.len()) {
                    l.step = .song;
                    l.i = 0;
                    l.group = null;
                    return l.next();
                }
                defer l.i += 1;
                const group = w.at(l.i).group;
                if (l.group == group) return l.put(row, .{ .pick = .{ .shelf = l.i } });
                l.group = group;
                l.waits = .{ .shelf = l.i };
                return l.put(row, .{ .title = Skin.Group.names[@backingInt(group)] });
            },
            .song => {
                // Those that this computer has too are in the list already.
                while (l.i < l.s.skins.items.len) : (l.i += 1) {
                    const name = l.s.skins.items[l.i].name.text();
                    if (l.ui.look.wardrobe) |w| if (w.find(name) != null) continue;
                    defer l.i += 1;
                    if (l.group != null) return l.put(row, .{ .pick = .{ .song = l.i } });
                    l.group = .own;
                    l.waits = .{ .song = l.i };
                    return l.put(row, .{ .title = "IN THIS SONG" });
                }
                l.step = .over;
                return null;
            },
            .over => return null,
        }
    }
};
fn tall(ui: *const Ui, s: *const Session) i32 {
    var l = Lines{ .ui = ui, .s = s };
    while (l.next()) |_| {}
    return l.y;
}
fn reveal(ui: *Ui, s: *const Session) void {
    const now = pickNow(ui, s);
    const h = Places.of(ui).list.h;
    var l = Lines{ .ui = ui, .s = s };
    while (l.next()) |x| if (x.what == .pick and std.meta.eql(x.what.pick, now)) {
        ui.dresser.scroll = std.math.clamp(ui.dresser.scroll, @max(0, x.y + 2 * row - h), @max(0, x.y - row));
    };
}
pub fn wheel(ui: *Ui, x: i32, dy: i32) void {
    if (x < 20 + list_w + 10) ui.dresser.scroll += dy;
}

pub fn draw(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    const d = &ui.dresser;
    check(ui, s);
    const p = Places.of(ui);
    const now = pickNow(ui, s);
    // The list. Every line has the colors of its skin.
    g.text(.small, p.list.x, 116, style.audio, "SKINS");
    d.scroll = std.math.clamp(d.scroll, 0, @max(0, tall(ui, s) - p.list.h));
    ui.within(p.list);
    g.rect(p.list.x, p.list.y, p.list.w, p.list.h, style.deep);
    var l = Lines{ .ui = ui, .s = s };
    while (l.next()) |x| {
        const y = p.list.y + x.y - d.scroll;
        if (y + x.h < p.list.y or y > p.list.y + p.list.h) continue;
        switch (x.what) {
            .title => |t| g.text(.small, p.list.x + 8, y + 9, style.dim, t),
            .pick => |pick| line(ui, s, pick, y, std.meta.eql(pick, now)),
        }
    }
    ui.whole();
    if (tall(ui, s) > p.list.h) {
        const all = tall(ui, s);
        g.rect(p.list.x + p.list.w - 3, p.list.y + @divTrunc(d.scroll * p.list.h, all), 3, @divTrunc(p.list.h * p.list.h, all), style.edge);
    }
    // Who wears it.
    const r = p.right;
    var at = r.x;
    g.text(.small, at, 116, style.dim, "FOR");
    at += 30;
    at = wearer(ui, at, "THE WINDOW", .window);
    const strip = if (ui.master) s.strips.items.len else s.open.strip;
    var room: [Label.room + 16]u8 = undefined;
    var name: [Label.room + 8]u8 = undefined;
    at = wearer(ui, at, style.print(&room, "TRACK  {s}", .{style.fit(if (strip == s.strips.items.len) "Master" else s.title(strip, &name), 22)}), .{ .track = s.goal(strip).id });
    const device: ?u32 = if (d.target == .device) d.target.device else if (ui.focus == .device) ui.focus.device else null;
    if (device) |id| if (s.patch.find(id)) |m| if (!s.fixed(id)) {
        _ = wearer(ui, at, style.print(&room, "DEVICE  {s}", .{style.fit(m.title(), 22)}), .{ .device = id });
    };
    // Its name, and what can be done with it.
    const skin = skinNow(ui, s).*;
    const own = now == .shelf and ui.look.wardrobe.?.owns(now.shelf);
    var buf: [Label.room + 2]u8 = undefined;
    const typing = ui.typing == .skin and ui.typing.skin == .name;
    const title = if (typing) style.print(&buf, "{s}_", .{style.fit(ui.text.text(), Theme.Wardrobe.letters)}) else if (now == .none) "As the window" else skin.name.text();
    g.text(.value, r.x, 146, style.bright, title);
    if (own) ui.hit(r.x - 4, 140, Screen.measure(.value, title, 0) + 12, 26, .{ .look = .{ .text = .name } });
    var x = r.x + r.w;
    const Button = struct { label: []const u8, w: i32, what: Press, color: u32, on: bool };
    for ([_]Button{
        .{ .label = "SHOW FILES", .w = 84, .what = .folder, .color = style.dim, .on = true },
        .{ .label = "DELETE", .w = 58, .what = .remove, .color = style.red, .on = own },
        .{ .label = "RENAME", .w = 58, .what = .{ .text = .name }, .color = style.dim, .on = own },
        .{ .label = "COPY", .w = 48, .what = .copy, .color = style.teal, .on = true },
    }) |b| if (b.on) {
        x -= b.w;
        ui.small(x, 142, b.w, 22, b.label, b.color, false, .{ .look = b.what });
        x -= 6;
    };
    if (ui.look.wardrobe == null) return;
    // Everything from here on is drawn in the skin that it is about.
    const before = ui.look.dress(g, s, if (d.target == .window) "" else skin.name.text());
    sample(ui, .{ .x = r.x, .y = p.show, .w = r.w, .h = p.kits - p.show - 12 });
    ui.look.back(g, before);
    // The kits in two rows, and what the parts are like above the picture.
    const half = (std.enums.values(Kit).len + 1) / 2;
    const step = @divTrunc(r.w + 4, @as(i32, @intCast(half)));
    for (std.enums.values(Kit), Kit.names, 0..) |k, label, i| {
        const cx = r.x + @as(i32, @intCast(i % half)) * step;
        const cy = p.kits + @as(i32, @intCast(i / half)) * 22;
        ui.small(cx, cy, step - 4, 20, label, style.teal, skin.kit == k and std.meta.eql(skin.parts, k.parts()), .{ .look = .{ .kit = k } });
    }
    g.text(.small, r.x, 164, style.dim, style.fit(if (std.meta.eql(skin.parts, skin.kit.parts())) Kit.about[@backingInt(skin.kit)] else "Parts from more than one time", style.small(r.w)));
    at = r.x - 4;
    inline for (.{ "knob", "fader", "meter", "face", "edge" }, .{ "KNOBS", "FADERS", "METERS", "CLIPS", "EDGES" }) |f, label| {
        // Five of them go into the smallest window too.
        const w: i32 = @min(150, @divTrunc(r.w - 4 * 6, 5));
        const part = @field(skin.parts, f);
        panel.pick(ui, at, p.kits + 48, w, label, @TypeOf(part).names[@backingInt(part)], style.bright);
        for ([_]i32{ -1, 1 }, 0..) |by, i| ui.hit(at + @as(i32, @intCast(i)) * @divTrunc(w, 2), p.kits + 48, @divTrunc(w, 2), 44, .{ .look = @unionInit(Press, f, by) });
        at += w + 6;
    }
    swatches(ui, &skin, p);
    edit(ui, s, &skin, p);
}
fn wearer(ui: *Ui, x: i32, label: []const u8, to: Target) i32 {
    const w = Screen.measure(.small, label, 0) + 18;
    ui.small(x, 110, w, 22, label, style.teal, std.meta.eql(ui.dresser.target, to), .{ .look = .{ .target = to } });
    return x + w + 6;
}
fn line(ui: *Ui, s: *const Session, pick: Pick, y: i32, on: bool) void {
    const g = &ui.screen;
    const x = Places.of(ui).list.x;
    if (on) g.rect(x, y, list_w, row, style.edge);
    ui.hit(x, y, list_w - 4, row, .{ .look = .{ .pick = pick } });
    const skin = switch (pick) {
        .none => return g.text(.body, x + 74, y + 5, if (on) style.bright else style.dim, "As the window"),
        .shelf => |i| ui.look.wardrobe.?.at(i),
        .song => |i| &s.skins.items[i],
    };
    const ink = g.bare();
    g.rect(x + 8, y + 4, 56, row - 8, skin.get(.back));
    g.rect(x + 8, y + 4, 16, row - 8, skin.get(.panel));
    g.rect(x + 11, y + 8, 10, 2, skin.get(.text));
    g.rect(x + 11, y + 13, 7, 2, skin.get(.soft));
    for ([_]Tone{ .teal, .yellow, .red, .violet }, 0..) |t, i| g.rect(x + 28 + @as(i32, @intCast(i)) * 9, y + 8, 7, 8, skin.get(t));
    g.ink = ink;
    g.frame(x + 7, y + 3, 58, row - 6, style.edge);
    g.text(.body, x + 74, y + 5, if (on) style.bright else 0xc3c8d8, skin.name.text());
}
/// A bit of everything.
fn sample(ui: *Ui, a: Area) void {
    const g = &ui.screen;
    g.rect(a.x, a.y, a.w, a.h, style.back);
    g.frame(a.x, a.y, a.w, a.h, style.edge);
    const y = a.y + 12;
    const inner = Area{ .x = a.x + 12, .y = y, .w = a.w - 24 - 250, .h = a.h - 24 };
    g.rect(inner.x, inner.y, inner.w, inner.h, style.panel);
    g.rect(inner.x, inner.y, inner.w, 2, style.lanes[1]);
    g.text(.body, inner.x + 10, y + 8, style.bright, "Titles and values");
    g.text(.small, inner.x + 10, y + 26, style.dim, "Small words that say what a knob does");
    const colors = [_]u32{ style.teal, style.audio, style.cv, style.red, style.lanes[1], style.lanes[2], 0xff8fd8, 0x8fdc5a };
    for (colors, 0..) |c, i| {
        const x = inner.x + 32 + @as(i32, @intCast(i)) * 50;
        if (x + 24 > inner.x + inner.w) break;
        ui.look.drawKnob(g, x, y + 62, true, 0, 0.2 + 0.09 * @as(f32, @floatFromInt(i)), c);
    }
    if (inner.h >= 112) for (colors, 0..) |c, i| {
        const x = inner.x + 10 + @as(i32, @intCast(i)) * Ui.grid.step;
        if (x + Ui.grid.step > inner.x + inner.w) break;
        Ui.grid.preview(ui, x, y + 88, c, i == 1);
    };
    if (inner.h > 160) for ([_][]const u8{ "PLAY", "REC", "SOLO" }, [_]u32{ style.teal, style.red, style.cv }, 0..) |label, c, i| for ([_]bool{ true, false }, 0..) |lit, k| {
        const x = inner.x + 10 + @as(i32, @intCast(2 * i + k)) * 58;
        g.rect(x, y + 118, 54, 22, if (lit) c else style.panel);
        g.frame(x, y + 118, 54, 22, c);
        g.center(.small, x + 27, y + 129, if (lit) style.back else c, label, 0);
    };
    // Notes in a clip, and the line that plays them.
    const roll = Area{ .x = inner.x + 10, .y = y + 154, .w = inner.w - 20, .h = inner.y + inner.h - y - 164 };
    if (roll.h >= 40) {
        g.rect(roll.x, roll.y, roll.w, roll.h, style.deep);
        for (0..17) |i| g.rect(roll.x + @divTrunc(roll.w * @as(i32, @intCast(i)), 16), roll.y, 1, roll.h, if (i % 4 == 0) style.edge else style.raised);
        const rows = @divTrunc(roll.h, 9);
        for (0..16) |i| {
            const k: i32 = @intCast(i);
            const at = @mod(k * 5 + @divTrunc(k, 3), rows);
            g.rect(roll.x + @divTrunc(roll.w * k, 16) + 1, roll.y + 1 + at * 9, @divTrunc(roll.w, @as(i32, if (i % 3 == 0) 17 else 24)), 7, colors[i % colors.len]);
        }
        g.rect(roll.x + @divTrunc(roll.w * 5, 11), roll.y, 1, roll.h, style.bright);
    }
    // A strip of the desk.
    const right = a.x + a.w - 250;
    ui.look.drawBridge(g, right, y, 118, 65, -5);
    const travel = @max(40, a.h - 24 - 34);
    const x = right + 176;
    g.rect(x - 6, y + 14, 12, travel + 9, style.edge);
    g.rect(x - 5, y + 13, 10, travel + 9, style.back);
    ui.look.drawMeter(g, x + 34, y + 14, 15, travel, @divTrunc(travel * 3, 4), @divTrunc(travel * 9, 10), false);
    ui.look.drawFader(g, x, y + 14 + @divTrunc(travel, 3), style.teal, false);
    if (a.h > 150) for ([_]f32{ 0.25, 0.6 }, 0..) |v, i| ui.look.drawKnob(g, right + 30 + @as(i32, @intCast(i)) * 56, y + 100, false, 0, v, if (i == 0) style.teal else style.lanes[1]);
}
fn swatchAt(p: Places, i: usize) Area {
    const w = @divTrunc(p.right.w, 10);
    // Greys with the outside of a knob, and hues with its line.
    const col: i32 = @intCast(if (i < 16) i % 8 else if (i == 18) 8 else 8 + i - 16);
    const down: i32 = if (i < 8 or i == 16 or i == 17) 0 else 1;
    return .{ .x = p.right.x + col * w, .y = p.colors + down * 42, .w = w - 6, .h = 38 };
}
fn swatches(ui: *Ui, skin: *const Skin, p: Places) void {
    const g = &ui.screen;
    for (std.enums.values(Tone), Tone.names, 0..) |t, label, i| {
        const a = swatchAt(p, i);
        const on = ui.dresser.tone == t;
        const ink = g.bare();
        g.rect(a.x, a.y, a.w, 22, shown(skin, t));
        g.ink = ink;
        g.frame(a.x - 1, a.y - 1, a.w + 2, 24, if (on) style.bright else style.edge);
        if (on) g.frame(a.x - 2, a.y - 2, a.w + 4, 26, style.bright);
        g.center(.small, a.x + @divTrunc(a.w, 2), a.y + 31, if (on) style.bright else style.dim, style.fit(label, style.small(a.w + 4)), 0);
        ui.hit(a.x, a.y, a.w, a.h, .{ .look = .{ .tone = t } });
    }
}
fn edit(ui: *Ui, s: *const Session, skin: *const Skin, p: Places) void {
    const g = &ui.screen;
    const d = &ui.dresser;
    if (d.of != colorNow(ui, s)) follow(ui, s);
    const r = p.right;
    const at = @backingInt(d.tone);
    g.text(.small, r.x, p.edit + 4, style.bright, Tone.names[at]);
    g.text(.small, r.x + 60, p.edit + 4, style.dim, style.fit(Tone.about[at], style.small(r.w - 160)));
    var buf: [Label.room + 2]u8 = undefined;
    const typing = ui.typing == .skin and ui.typing.skin == .hex;
    const own = skin.get(d.tone) == Skin.from_kit;
    const text = if (typing) style.print(&buf, "#{s}_", .{style.fit(ui.text.text(), 7)}) else if (own) "AS THE KIT" else style.print(&buf, "#{x:0>6}", .{skin.get(d.tone)});
    g.rect(r.x + r.w - 80, p.edit, 80, 20, style.deep);
    g.frame(r.x + r.w - 80, p.edit, 80, 20, if (typing) style.teal else style.edge);
    g.center(.small, r.x + r.w - 40, p.edit + 10, style.bright, text, 0);
    ui.hit(r.x + r.w - 80, p.edit, 80, 20, .{ .look = .{ .text = .hex } });
    for (std.enums.values(Axis), [_][]const u8{ "HUE", "COLOR", "LIGHT" }) |axis, label| {
        const a = sliderAt(ui, axis);
        g.text(.small, a.x, a.y - 12, style.dim, label);
        const ink = g.bare();
        // Every slider shows what it would make of the color.
        const n = 48;
        for (0..n) |i| {
            var axes = d.axes;
            axes[@backingInt(axis)] = (@as(f32, @floatFromInt(i)) + 0.5) / n;
            if (axis == .hue) axes[1] = @max(axes[1], 0.4);
            const from = @divTrunc(2 * a.w * @as(i32, @intCast(i)), n);
            const to = @divTrunc(2 * a.w * @as(i32, @intCast(i + 1)), n);
            g.fine(2 * a.x + from, 2 * a.y, to - from, 2 * a.h, colorAt(axes));
        }
        g.ink = ink;
        const x = a.x + @as(i32, @intFromFloat(d.axes[@backingInt(axis)] * @as(f32, @floatFromInt(a.w - 1))));
        g.rect(x - 2, a.y - 3, 5, a.h + 6, style.back);
        g.rect(x - 1, a.y - 2, 3, a.h + 4, style.bright);
        ui.hit(a.x - 4, a.y - 5, a.w + 8, a.h + 10, .{ .look = .{ .axis = axis } });
    }
    const worst = skin.worst();
    const bad = worst.ratio < 4.5;
    const says = if (bad) style.print(&buf, "Hard to read: {s} has only {d:.1} to 1. Small letters need 4.5.", .{ Tone.names[@backingInt(worst.tone)], worst.ratio }) else style.print(&buf, "Everything can be read. The weakest is {s} with {d:.1} to 1.", .{ Tone.names[@backingInt(worst.tone)], worst.ratio });
    g.text(.small, r.x, p.edit + 58, if (bad) style.red else style.dim, style.fit(says, style.small(r.w)));
}
pub const hint = "A click wears a skin. Change a color of a built-in one and you get a copy of it that is yours. Drop a .skin.json file here to take it in.";
