//! The page LOOK, with a folder of its own and nothing of the user's.
const std = @import("std");
const Session = @import("../session.zig");
const Project = @import("../project.zig");
const Ui = @import("../ui.zig");
const Theme = @import("theme/root.zig");
const Dresser = @import("dresser.zig");
const Ink = @import("../ink.zig");
const Test = @import("tests.zig").Test;
const a = std.testing.allocator;
const io = std.testing.io;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const same = std.testing.expectEqualStrings;

const Shop = struct {
    t: Test,
    tmp: std.testing.TmpDir,
    folder: []u8,
    file: []u8,

    fn init() !Shop {
        const tmp = std.testing.tmpDir(.{ .iterate = true });
        const t = try Test.init();
        const x = Shop{
            .t = t,
            .tmp = tmp,
            .folder = try std.fmt.allocPrint(a, ".zig-cache/tmp/{s}/Skins", .{tmp.sub_path}),
            .file = try std.fmt.allocPrint(a, ".zig-cache/tmp/{s}/look.json", .{tmp.sub_path}),
        };
        const w = try Theme.Wardrobe.create(a);
        w.io = io;
        w.folder = x.folder;
        w.file = x.file;
        t.ui.look.wardrobe = w;
        t.ui.screen.resize(1360, 820);
        return x;
    }
    fn deinit(x: *Shop) void {
        x.t.ui.look.wardrobe.?.destroy();
        x.t.ui.look.wardrobe = null;
        x.t.deinit();
        x.tmp.cleanup();
        a.free(x.folder);
        a.free(x.file);
    }
    fn shelf(x: *const Shop) *Theme.Wardrobe {
        return x.t.ui.look.wardrobe.?;
    }
    fn act(x: *const Shop, what: Dresser.Press) void {
        Dresser.press(x.t.ui, x.t.s, what, 0, 0);
        x.t.ui.draw(x.t.s);
    }
    fn pick(x: *const Shop, name: []const u8) void {
        x.act(.{ .pick = .{ .shelf = x.shelf().find(name).? } });
    }
    fn worn(x: *const Shop) []const u8 {
        return x.t.ui.look.skin().name.text();
    }
};

test "desktop clip style persists across restarts without replacing custom skin parts" {
    var x = try Shop.init();
    defer x.deinit();
    const ui = x.t.ui;
    ui.view = .grid;
    const face = Theme.faces.Face;
    try equal(face.outline, ui.look.skin().parts.face);
    const stamp = ui.look.stamp;
    try x.t.click(.{ .look = .{ .clip_face = .solid } });
    try expect(ui.look.stamp != stamp);
    try equal(face.solid, x.shelf().last().?.parts.face);
    try same("Matte", face.names[@backingInt(face.solid)]);
    try x.t.click(.{ .look = .{ .clip_face = .outline } });
    try expect(x.shelf().last().?.same(&Theme.Skin.plain));

    const old = try Theme.Skin.heard(&.{ .name = "Original" });
    try equal(face.solid, old.parts.face);
    const custom = try Theme.Skin.heard(&.{ .name = "Pearl", .face = "glass", .meter = "tube" });
    const i = try x.shelf().add(&custom, "Pearl");
    x.pick("Pearl");
    try equal(face.glass, ui.look.skin().parts.face);
    try x.t.click(.{ .look = .{ .clip_face = .outline } });
    try equal(face.outline, x.shelf().last().?.parts.face);
    try equal(custom.parts.meter, ui.look.skin().parts.meter);
    try expect(x.shelf().at(i).same(&custom));
}

test "the window wears a skin, remembers it, and a changed one becomes an own copy" {
    var x = try Shop.init();
    defer x.deinit();
    const ui = x.t.ui;
    const s = x.t.s;
    const before = try Project.write(a, s);
    defer a.free(before);
    ui.command(s, .look);
    try equal(Ui.Preferences.Page.look, ui.preferences.current.?);
    // The first lines can be clicked, and the others are a turn of the wheel away.
    try x.t.click(.{ .look = .{ .pick = .{ .shelf = x.shelf().find("Midnight").? } } });
    try same("Midnight", x.worn());
    x.pick("Tropical");
    try same("Tropical", x.shelf().last().?.name.text());
    try expect(ui.screen.ink != null);
    // Other parts are no other skin, but they are remembered too.
    try x.t.click(.{ .look = .{ .kit = .nineties } });
    try same("Tropical", x.worn());
    try equal(Theme.Kit.nineties.parts(), x.shelf().last().?.parts);
    try x.t.click(.{ .look = .{ .knob = 1 } });
    try expect(x.shelf().last().?.parts.knob != Theme.Kit.nineties.parts().knob);
    // Another color makes a copy, and the built-in one stays what it was.
    const original = x.shelf().at(x.shelf().find("Tropical").?).*;
    try x.t.click(.{ .look = .{ .tone = .red } });
    const from = try x.t.spot(.{ .look = .{ .axis = .hue } });
    x.t.drag(from, .{ from[0] + 60, from[1] });
    try same("Tropical 2", x.worn());
    try expect(x.shelf().at(x.shelf().find("Tropical").?).same(&original));
    const mine = x.shelf().find("Tropical 2").?;
    try expect(x.shelf().owns(mine) and x.shelf().at(mine).get(.red) != original.get(.red));
    try x.tmp.dir.access(io, "Skins/Tropical 2.skin.json", .{});
    // Digits, a new name, and nonsense.
    try x.t.click(.{ .look = .{ .text = .hex } });
    ui.text = .{};
    x.t.type_("12ab34");
    _ = ui.key(s, 13, .{});
    try equal(0x12ab34, ui.look.skin().get(.red));
    try x.t.click(.{ .look = .{ .text = .hex } });
    ui.text = .{};
    x.t.type_("zz");
    _ = ui.key(s, 13, .{});
    try equal(0x12ab34, ui.look.skin().get(.red));
    try x.t.click(.{ .look = .{ .text = .name } });
    ui.text = .{};
    x.t.type_("Beach");
    _ = ui.key(s, 13, .{});
    try same("Beach", x.worn());
    try same("Beach", x.shelf().last().?.name.text());
    // The next start finds it again.
    try x.shelf().read();
    try equal(0x12ab34, x.shelf().at(x.shelf().find("Beach").?).get(.red));
    try x.t.click(.{ .look = .remove });
    try expect(x.shelf().find("Beach") == null and ui.look.skin().standard());
    x.t.ui.draw(s);
    try expect(ui.screen.ink == null);
    // Nothing of this is in the song.
    const after = try Project.write(a, s);
    defer a.free(after);
    try same(before, after);
}
test "a track and a device wear skins of their own, which the song takes along and undo takes off" {
    var x = try Shop.init();
    defer x.deinit();
    const ui = x.t.ui;
    const s = x.t.s;
    var room: [Session.longest]u32 = undefined;
    const device = s.instrument(s.open.strip, &room)[0];
    x.act(.{ .open = .{ .device = device } });
    x.pick("Winter");
    try same("Winter", s.patch.find(device).?.skin.text());
    try expect(ui.look.skin().standard() and s.skins.items.len == 0);
    // An own one goes into the song.
    x.act(.{ .tone = .teal });
    ui.text = .from("ff00aa");
    Dresser.typed(ui, s, .hex);
    const name = s.patch.find(device).?.skin;
    try same("Winter 2", name.text());
    try equal(0xff00aa, s.skinBy("Winter 2").?.get(.teal));
    try s.history.mark(s);
    const text = try Project.write(a, s);
    defer a.free(text);
    // On a computer without it the song brings it, and it can be worn there.
    try x.shelf().remove(x.shelf().find("Winter 2").?);
    const other = try Project.read(a, 48000, text);
    defer other.destroy();
    try equal(0xff00aa, other.skinBy("Winter 2").?.get(.teal));
    try equal(0xff00aa, ui.look.find(other, "Winter 2").?.get(.teal));
    var there: [Session.longest]u32 = undefined;
    try same("Winter 2", other.patch.find(other.instrument(s.open.strip, &there)[0]).?.skin.text());
    // Back to the look of the window, and undone.
    x.act(.{ .pick = .none });
    try equal(0, s.patch.find(device).?.skin.len);
    try s.history.mark(s);
    ui.command(s, .undo);
    try same("Winter 2", s.patch.find(device).?.skin.text());
    // Whoever is taken away while the page is open leaves the window.
    ui.dresser.target = .{ .device = 0xfffffff };
    x.act(.{ .tone = .blue });
    try equal(Dresser.Target.window, ui.dresser.target);
}
test "the song looks the same after a device is drawn, and the page fits into small windows" {
    var x = try Shop.init();
    defer x.deinit();
    const ui = x.t.ui;
    const s = x.t.s;
    var room: [Session.longest]u32 = undefined;
    const m = s.patch.find(s.instrument(s.open.strip, &room)[0]).?;
    ui.tab = .devices;
    ui.draw(s);
    const plain = try a.dupe(u32, ui.screen.pixels);
    defer a.free(plain);
    m.skin = .from("Paper");
    ui.draw(s);
    try expect(ui.screen.ink == null and ui.look.at == 0);
    // Only the lower half has changed.
    const g = &ui.screen;
    try std.testing.expectEqualSlices(u32, plain[0 .. g.columns * 200], g.pixels[0 .. g.columns * 200]);
    try expect(!std.mem.eql(u32, plain, g.pixels));
    // A name that nobody knows is no skin.
    m.skin = .from("Nobody");
    ui.draw(s);
    try std.testing.expectEqualSlices(u32, plain, g.pixels);
    for ([_][2]i32{ .{ 1000, 640 }, .{ 1360, 820 }, .{ 2560, 1400 } }) |size| {
        ui.screen.resize(size[0], size[1]);
        x.act(.{ .open = .window });
        for (ui.hits[0..ui.count]) |*h| {
            if (h.action != .look) continue;
            try expect(h.at.x >= 0 and h.at.y >= 0 and h.at.x + h.at.w <= size[0] and h.at.y + h.at.h <= size[1]);
        }
        for ([_]Dresser.Press{ .copy, .folder, .{ .kit = .toy }, .{ .tone = .mark }, .{ .axis = .light }, .{ .text = .hex } }) |what| _ = try x.t.spot(.{ .look = what });
    }
}
test "a drum module comes in a housing of its time, which can be changed and taken off" {
    var x = try Shop.init();
    defer x.deinit();
    const s = x.t.s;
    // Every housing is on the shelf.
    for (std.enums.values(@import("../../rack/module.zig").Kind)) |kind| {
        const name = Theme.housing(kind);
        if (name.len > 0) try std.testing.expect(x.shelf().find(name) != null);
    }
    const m = try s.addModule(.taiga, 1);
    try std.testing.expectEqualStrings("Blue Steel", Theme.nameOf(m));
    try Dresser.give(x.t.ui, s, m, x.shelf().at(x.shelf().find("Paper").?));
    try std.testing.expectEqualStrings("Paper", Theme.nameOf(m));
    // Without one it looks like the window, and not like the housing again.
    try Dresser.give(x.t.ui, s, m, null);
    try std.testing.expectEqualStrings("", Theme.nameOf(m));
    const plain = try s.addModule(.lfo, 1);
    try Dresser.give(x.t.ui, s, plain, null);
    try std.testing.expectEqual(0, plain.skin.len);
}

test "desktop clip style keeps the empty slot prompt under New Clip" {
    var x = try Shop.init();
    defer x.deinit();
    const t = x.t;
    const ui = t.ui;
    ui.screen.resize(1360, 900);
    ui.view = .grid;
    ui.low = true;
    ui.tab = .clip;
    t.s.show(.{ .strip = 0, .scene = 9 });
    for ([_]Theme.faces.Face{ .solid, .outline }) |face| {
        try t.click(.{ .look = .{ .clip_face = face } });
        const p = try t.spot(.{ .look = .{ .clip_face = .outline } });
        ui.down(t.s, p[0] + 32, p[1], 1);
        ui.up(t.s, p[0] + 32, p[1]);
        try equal(face, ui.look.skin().parts.face);
        const b = try t.spot(.new_clip);
        const left: usize = @intCast((b[0] - 80) * 2);
        const top: usize = @intCast((b[1] + 23) * 2);
        var ink: usize = 0;
        for (top..top + 30) |row| {
            const start = row * ui.screen.columns + left;
            for (ui.screen.pixels[start..][0..200]) |pixel| {
                if (pixel != ui.screen.pixels[start - 1]) ink += 1;
            }
        }
        try expect(ink > 50);
    }
}
