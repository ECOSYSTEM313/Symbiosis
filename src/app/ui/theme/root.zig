//! How everything looks. A window has one look. It wears a skin, and while a track or a
//! device is drawn that has one of its own, it wears that instead.
const std = @import("std");
const Screen = @import("../../screen.zig");
const Session = @import("../../session.zig");
const Module = @import("../../../rack/module.zig");
pub const Skin = @import("skin.zig");
pub const Wardrobe = @import("wardrobe.zig");
pub const kits = @import("kit.zig");
pub const knobs = @import("knobs.zig");
pub const faders = @import("faders.zig");
pub const meters = @import("meters.zig");
pub const Kit = kits.Kit;
pub const Tone = Skin.Tone;
pub const faces = @import("faces.zig");

/// A skin, ready to draw with.
const Worn = struct {
    skin: Skin = Skin.plain,
    palette: kits.Palette = undefined,
    ink: Screen.Ink = undefined,
    used: u32 = 0,

    fn wear(x: *Worn, skin: *const Skin) void {
        x.skin = skin.*;
        x.palette = kits.palette(skin);
        if (!skin.standard()) skin.inkOf(&x.ink);
    }
};
/// What was worn before, to go back to.
pub const Before = struct { at: u8, ink: ?*Screen.Ink, edging: Screen.Rim };

pub const Look = struct {
    /// The first one is that of the window, and behind it are those of devices and tracks.
    worn: [7]Worn = @splat(.{}),
    ready: bool = false,
    at: u8 = 0,
    clock: u32 = 0,
    /// Another number after every change, so that other windows know of it.
    stamp: u32 = 0,
    wardrobe: ?*Wardrobe = null,

    pub fn skin(l: *const Look) *const Skin {
        return &l.worn[0].skin;
    }
    /// The whole window wears this from now on.
    pub fn wear(l: *Look, x: *const Skin) void {
        l.worn[0].wear(x);
        l.refresh();
    }
    /// Some skin has changed, so those that are ready may be wrong.
    pub fn refresh(l: *Look) void {
        for (l.worn[1..]) |*w| w.used = 0;
        l.ready = true;
        l.at = 0;
        l.stamp +%= 1;
    }
    /// Another window looks like the first one.
    pub fn follow(l: *Look, from: *const Look) void {
        l.wardrobe = from.wardrobe;
        if (l.ready and l.stamp == from.stamp) return;
        l.wear(from.skin());
        l.stamp = from.stamp;
    }
    /// Before anything is drawn.
    pub fn begin(l: *Look, g: *Screen) void {
        if (!l.ready) {
            const stamp = l.stamp;
            l.wear(l.skin());
            l.stamp = stamp;
        }
        l.at = 0;
        l.dip(g);
    }
    fn dip(l: *Look, g: *Screen) void {
        const w = &l.worn[l.at];
        g.ink = if (w.skin.standard()) null else &w.ink;
        g.edging = w.skin.parts.edge.rim();
    }
    /// The skin of a track or a device, by its name, until `back`. Without a name, or with
    /// one that nobody knows, everything stays as it is.
    pub fn dress(l: *Look, g: *Screen, s: *const Session, name: []const u8) Before {
        const before = Before{ .at = l.at, .ink = g.ink, .edging = g.edging };
        if (name.len == 0 or !l.ready) return before;
        l.clock +%= 1;
        l.at = l.known(name) orelse blk: {
            const x = l.find(s, name) orelse return before;
            var oldest: u8 = 1;
            for (1..l.worn.len) |i| if (i != before.at and (oldest == before.at or l.worn[i].used < l.worn[oldest].used)) {
                oldest = @intCast(i);
            };
            l.worn[oldest].wear(x);
            break :blk oldest;
        };
        if (l.at > 0) l.worn[l.at].used = @max(1, l.clock);
        l.dip(g);
        return before;
    }
    fn known(l: *const Look, name: []const u8) ?u8 {
        for (l.worn[1..], 1..) |*w, i| if (w.used > 0 and std.mem.eql(u8, w.skin.name.text(), name)) return @intCast(i);
        return null;
    }
    /// One on this computer comes before the one that a song has brought along.
    pub fn find(l: *const Look, s: *const Session, name: []const u8) ?*const Skin {
        if (l.wardrobe) |w| if (w.find(name)) |i| return w.at(i);
        return s.skinBy(name);
    }
    pub fn back(l: *Look, g: *Screen, before: Before) void {
        l.at = before.at;
        g.ink = before.ink;
        g.edging = before.edging;
    }

    fn now(l: *Look) *Worn {
        if (!l.ready) l.wear(l.skin());
        return &l.worn[l.at];
    }
    pub fn face(l: *Look) faces.Face {
        return l.now().skin.parts.face;
    }
    // Hardware has colors of its own. Only what comes from outside is dyed.
    pub fn drawKnob(l: *Look, g: *Screen, x: i32, y: i32, small: bool, from: f32, value: f32, accent: u32) void {
        const w = l.now();
        const color = g.dyed(accent);
        const ink = g.bare();
        defer g.ink = ink;
        knobs.draw(g, w.skin.parts.knob, &w.palette, x, y, small, from, value, color);
    }
    pub fn fader(l: *Look) faders.Fader {
        return l.now().skin.parts.fader;
    }
    pub fn drawFader(l: *Look, g: *Screen, x: i32, y: i32, color: u32, main: bool) void {
        const w = l.now();
        const dyed = g.dyed(color);
        const ink = g.bare();
        defer g.ink = ink;
        faders.draw(g, w.skin.parts.fader, &w.palette, x, y, dyed, main);
    }
    pub fn drawMeter(l: *Look, g: *Screen, x: i32, y: i32, w: i32, travel: i32, lit: i32, unity: i32, clip: bool) void {
        const x_ = l.now();
        const ink = g.bare();
        defer g.ink = ink;
        meters.draw(g, x_.skin.parts.meter, &x_.palette, x, y, w, travel, lit, unity, clip);
    }
    pub fn drawBridge(l: *Look, g: *Screen, x: i32, y: i32, w: i32, h: i32, db: f32) void {
        const x_ = l.now();
        const ink = g.bare();
        defer g.ink = ink;
        meters.wide(g, x_.skin.parts.meter, &x_.palette, x, y, w, h, db);
    }
};

/// The skin that a device asks for. One from the lab can name it in its text, in a line
/// such as `# skin Tropical`, and takes it along that way.
pub fn nameOf(m: *const Module) []const u8 {
    if (std.mem.eql(u8, m.skin.text(), plain)) return "";
    if (m.skin.len > 0) return m.skin.text();
    return if (m.state == .protein) inText(m.state.protein.text.bytes) else housing(m.kind);
}
/// What a module is written down with that has a housing of its own and has taken it off.
/// No skin can be called that, and an older version that finds it leaves everything as it
/// is.
pub const plain = "-";
/// The modules after old drum machines come in a housing from their time. Another skin
/// can be put over it, and it comes off like any other.
pub fn housing(kind: Module.Kind) []const u8 {
    return switch (kind) {
        .hammerhead => "Ember",
        .cowbird => "Amber Glow",
        .razorbill => "Silver",
        .boar => "Evergreen",
        .hailstone => "Graphite",
        .starfall => "Neon",
        .taiga => "Blue Steel",
        .gale => "Polar Night",
        .cinder => "Volcano",
        .mantis => "Midnight",
        .locust => "Clear Dark",
        .coyote => "Walnut",
        .millipede => "Rack Grey",
        else => "",
    };
}
const sign = "# skin ";
pub fn inText(text: []const u8) []const u8 {
    // Only the first lines count, so nothing has to be read to the end.
    var it = std.mem.splitScalar(u8, text, '\n');
    for (0..12) |_| {
        const line = std.mem.trim(u8, it.next() orelse break, " \r\t");
        if (std.mem.startsWith(u8, line, sign)) return std.mem.trim(u8, line[sign.len..], " ");
    }
    return "";
}
/// The text with this skin in it, or without one. The caller frees it.
pub fn withSkin(alloc: std.mem.Allocator, text: []const u8, name: []const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(alloc);
    var it = std.mem.splitScalar(u8, text, '\n');
    var i: usize = 0;
    while (it.next()) |line| {
        defer i += 1;
        if (i < 12 and std.mem.startsWith(u8, std.mem.trim(u8, line, " \r\t"), sign)) continue;
        if (out.items.len > 0 or i > 0) try out.append(alloc, '\n');
        try out.appendSlice(alloc, line);
        // Behind the head, which says what it is.
        if (i == 0 and name.len > 0) {
            try out.append(alloc, '\n');
            try out.appendSlice(alloc, sign);
            try out.appendSlice(alloc, name);
        }
    }
    return out.toOwnedSlice(alloc);
}

const testing = std.testing;
test {
    _ = Skin;
    _ = Wardrobe;
}
test "every part is drawn in every skin and stays in its place" {
    var g = Screen{};
    defer g.deinit();
    g.resize(1600, 640);
    try testing.expect(g.ensure());
    const all = try testing.allocator.create([Skin.built]Skin);
    defer testing.allocator.destroy(all);
    Skin.makeAll(all);
    var look = try testing.allocator.create(Look);
    defer testing.allocator.destroy(look);
    look.* = .{};
    const back = 0x00fe01;
    for (all) |*skin| {
        for (std.enums.values(Kit)) |kit| {
            var x = skin.*;
            x.kit = kit;
            x.parts = kit.parts();
            look.wear(&x);
            look.begin(&g);
            try testing.expectEqual(x.standard(), g.ink == null);
            look.drawFader(&g, 100, 200, 0x45dcc0, false);
            look.drawMeter(&g, 140, 100, 15, 160, 90, 110, true);
            look.drawBridge(&g, 200, 60, 118, 65, -6);
        }
        look.wear(skin);
        look.begin(&g);
        const ink = g.bare();
        g.rect(0, 0, 1600, 640, back);
        g.ink = ink;
        for (std.enums.values(knobs.Knob), 0..) |knob, i| {
            look.worn[0].skin.parts.knob = knob;
            for ([_]f32{ 0, 0.3, 1 }, 0..) |v, k| look.drawKnob(&g, 40 + 50 * @as(i32, @intCast(i)), 340 + 50 * @as(i32, @intCast(k)), true, 0, v, 0x45dcc0);
        }
        // No knob goes over its cell, and each of them shows where it stands.
        for (std.enums.values(knobs.Knob), 0..) |_, i| {
            const x = 40 + 50 * i;
            for (320..460) |y| for ([_]usize{ x - 24, x + 24 }) |edge| try testing.expectEqual(back, g.pixels[y * 2 * g.columns + edge * 2]);
            var differs = false;
            for (0..60) |dy| for (0..60) |dx| {
                const a = g.pixels[(2 * 340 - 30 + dy) * g.columns + 2 * x - 30 + dx];
                differs = differs or a != g.pixels[(2 * 440 - 30 + dy) * g.columns + 2 * x - 30 + dx];
            };
            try testing.expect(differs);
        }
    }
}
test "a text from the lab names its skin and can change it" {
    const a = testing.allocator;
    const text = "protein osc Tide Pool\nknob x 0 to 1 at 0.4\nout = saw(pitch)";
    try testing.expectEqualStrings("", inText(text));
    const with = try withSkin(a, text, "Deep Sea");
    defer a.free(with);
    try testing.expectEqualStrings("Deep Sea", inText(with));
    try testing.expect(std.mem.startsWith(u8, with, "protein osc Tide Pool\n# skin Deep Sea\nknob x"));
    const other = try withSkin(a, with, "Winter");
    defer a.free(other);
    try testing.expectEqualStrings("Winter", inText(other));
    const none = try withSkin(a, other, "");
    defer a.free(none);
    try testing.expectEqualStrings(text, none);
}
