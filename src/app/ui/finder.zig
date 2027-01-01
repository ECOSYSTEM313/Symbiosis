//! One place to look for everything that has a name: the commands of the menus, the
//! settings, the tracks, clips, marks and devices of the song, and what could be added.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Menus = @import("../menus.zig");
const Module = @import("../../rack/module.zig");
const Label = @import("../../rack/label.zig");
const Screen = @import("../screen.zig");
const premade = @import("../premade.zig");
const voice = @import("../voice.zig");
const style = @import("style.zig");
const grid = @import("grid.zig");
const Browser = @import("browser.zig");
const Preferences = @import("preferences.zig");
const Finder = @This();

pub const Press = union(enum) { idle, close, row: usize };
/// What was found. Tracks and marks go by their places, so whoever goes there looks
/// first whether there still is one.
pub const What = union(enum) {
    menu: *const Menus.Item,
    page: Preferences.Page,
    track: usize,
    clip: u32,
    mark: usize,
    device: u32,
    add: Browser.Pick,
    /// One of the wardrobe, by its place there.
    skin: usize,
};
const Found = struct { what: What, score: u32 };
const most = 1024;
const line = 22;
const rows = 14;

on: bool = false,
words: Label = .{},
found: [most]Found = undefined,
count: usize = 0,
/// The one that Return takes.
at: usize = 0,
top: usize = 0,
/// The last commands that were found here. They come first while nothing is typed.
last: [5]?*const Menus.Item = @splat(null),

pub fn open(ui: *Ui, s: *Session) void {
    const f = &ui.finder;
    if (f.on) return close(ui);
    if (ui.preferences.current != null or ui.stage.on or ui.set_list.on or ui.timeline.pending != null or ui.warp_edit != null or Ui.Recall.on(ui)) {
        ui.status = "Close what is open in front first.";
        return;
    }
    ui.finish(s, true);
    f.on = true;
    f.words = .{};
    f.at = 0;
    f.top = 0;
    // Without them it still finds the rest.
    ui.browser.plugins.find(s.engine.alloc) catch |e| ui.say(e);
    ui.lab.shapes.read(s.engine.alloc, ui.io) catch |e| ui.say(e);
    look(ui, s);
}
pub fn close(ui: *Ui) void {
    ui.finder.on = false;
}

/// How well something fits, less being better. Every word has to be somewhere: at best
/// where a word of the name begins, at worst inside what else it is called.
fn rate(name: []const u8, others: []const []const u8, search: []const u8) ?u32 {
    var sum: u32 = if (std.ascii.eqlIgnoreCase(name, search)) 0 else if (std.ascii.startsWithIgnoreCase(name, search)) 1 else 2;
    var words = std.mem.tokenizeScalar(u8, search, ' ');
    while (words.next()) |w| {
        var best: ?u32 = if (begins(name, w)) |b| (if (b) 0 else 6) else null;
        for (others) |x| if (begins(x, w)) |b| {
            best = @min(best orelse 99, @as(u32, if (b) 3 else 9));
        };
        sum += best orelse return null;
    }
    return sum;
}
/// Whether it is there at all, and then whether a word begins with it.
fn begins(text: []const u8, word: []const u8) ?bool {
    var from: usize = 0;
    while (std.ascii.findIgnoreCasePos(text, from, word)) |i| {
        if (i == 0 or !std.ascii.isAlphanumeric(text[i - 1])) return true;
        from = i + 1;
    }
    return if (from > 0) false else null;
}
const Search = struct {
    f: *Finder,
    words: []const u8,
    fn try_(x: Search, what: What, name: []const u8, others: []const []const u8) void {
        const score = rate(name, others, x.words) orelse return;
        if (x.f.count == most) return;
        x.f.found[x.f.count] = .{ .what = what, .score = score };
        x.f.count += 1;
    }
};
pub fn look(ui: *Ui, s: *const Session) void {
    const f = &ui.finder;
    f.count = 0;
    const x = Search{ .f = f, .words = std.mem.trim(u8, f.words.text(), " ") };
    if (x.words.len == 0) {
        for (f.last) |i| x.try_(.{ .menu = i orelse break }, "", &.{});
        // About, Hide and Quit are the last that somebody needs help with.
        for (1..Menus.all.len + 1) |k| for (Menus.all[k % Menus.all.len].items) |*i| if (listed(i) and std.mem.findScalar(?*const Menus.Item, &f.last, i) == null) x.try_(.{ .menu = i }, "", &.{});
    } else {
        var buf: [Label.room + 8]u8 = undefined;
        var more: [32]u8 = undefined;
        for (&Menus.all) |*m| for (m.items) |*i| if (listed(i)) x.try_(.{ .menu = i }, i.title.?, &.{ i.also, m.title });
        for (std.enums.values(Preferences.Page)) |p| x.try_(.{ .page = p }, pageName(p), &.{"settings preferences options"});
        if (ui.look.wardrobe) |w| for (0..w.len()) |i| x.try_(.{ .skin = i }, w.at(i).name.text(), &.{ "skin look color theme", Ui.Theme.Skin.Group.names[@backingInt(w.at(i).group)] });
        for (0..s.strips.items.len) |i| x.try_(.{ .track = i }, s.title(i, &buf), &.{"track"});
        for (s.time.marks.items, 0..) |*m, i| x.try_(.{ .mark = i }, m.name.text(), &.{"mark timeline"});
        for (s.strips.items) |*strip| {
            for (strip.clips) |c| if (c) |clip| x.try_(.{ .clip = clip.id() }, grid.clipName(clip, &more), &.{"clip"});
            // What several blocks share is one clip.
            for (strip.line.items, 0..) |*b, k| {
                for (strip.line.items[0..k]) |*z| {
                    if (z.leaf == b.leaf) break;
                } else x.try_(.{ .clip = b.id }, grid.clipName(&b.leaf.slot, &more), &.{"clip timeline"});
            }
        }
        for (s.patch.modules.items) |m| if (m.kind == .plugin or Browser.shelfOf(m.kind) != null) x.try_(.{ .device = m.id }, m.title(), &.{ m.about.name, m.about.what, m.about.words, "device" });
        for (std.enums.values(Module.Kind)) |k| if (Browser.shelfOf(k)) |shelf| {
            const about = Module.describe(k);
            x.try_(.{ .add = .{ .item = .{ .kind = k } } }, about.name, &.{ about.what, about.words, shelf.name(), "add" });
        };
        for (std.enums.values(voice.Ready)) |k| x.try_(.{ .add = .{ .item = .{ .ready = k } } }, voice.about(k).name, &.{ voice.about(k).what, voice.about(k).words, "add instruments" });
        for (std.enums.values(premade.Id)) |k| x.try_(.{ .add = .{ .item = .{ .premade = k } } }, premade.about(k).name, &.{ premade.about(k).what, premade.about(k).words, "add premade modules" });
        for (ui.bundles.all) |*p| x.try_(.{ .add = .{ .kept = p } }, p.name, &.{"your own add premade modules"});
        for (ui.lab.shapes.all) |*p| x.try_(.{ .add = .{ .protein = p } }, p.name, &.{ p.what, p.sort.name(), "add proteins" });
        for (ui.browser.plugins.all.items) |e| x.try_(.{ .add = .{ .item = .{ .plugin = e } } }, e.name.text(), &.{ e.maker.text(), std.meta.activeTag(e.id).name(), "add plug-ins" });
        std.sort.block(Found, f.found[0..f.count], {}, struct {
            fn less(_: void, a: Found, b: Found) bool {
                return a.score < b.score;
            }
        }.less);
    }
    f.at = @min(f.at, f.count -| 1);
}
fn listed(i: *const Menus.Item) bool {
    return i.title != null and i.what != .finder;
}
fn pageName(p: Preferences.Page) []const u8 {
    return switch (p) {
        .audio => "Audio settings",
        .midi => "MIDI settings",
        .sh4d => "SH-4d settings",
        .synth => "DeepMind 12 and opsix editors",
        .pro800 => "Behringer PRO-800 and PRO-8000 mappings",
        .xd => "Korg minilogue xd mappings and oscillator library",
        .dj => "DJ folders",
        .plugins => "Plug-in folders",
        .drums => "Drum folders",
        .look => "Look and skins",
    };
}

pub fn press(ui: *Ui, s: *Session, what: Press) void {
    switch (what) {
        .idle => {},
        .close => close(ui),
        .row => |i| if (i < ui.finder.count) {
            ui.finder.at = i;
            run(ui, s);
        },
    }
}
pub fn key(ui: *Ui, s: *Session, ch: u16, text: []const u8) void {
    const f = &ui.finder;
    switch (ch) {
        0x1b => return close(ui),
        '\r', 3 => return run(ui, s),
        // Up and down, one or as many as are in sight.
        0xf700 => f.at -|= 1,
        0xf701 => f.at = @min(f.at + 1, f.count -| 1),
        0xf72c => f.at -|= rows,
        0xf72d => f.at = @min(f.at + rows, f.count -| 1),
        '\t', 0x19 => {},
        else => {
            const was = f.words;
            if (ch == 0x7f) f.words.shorten() else if (ch < 0xf700) f.words.append(text);
            if (std.mem.eql(u8, was.text(), f.words.text())) return;
            f.at = 0;
            f.top = 0;
            look(ui, s);
        },
    }
}
pub fn wheel(ui: *Ui, dy: i32) void {
    const f = &ui.finder;
    const by = @divTrunc(dy, 4) + std.math.sign(dy);
    f.top = @intCast(std.math.clamp(@as(i64, @intCast(f.top)) + by, 0, @as(i64, @intCast(f.count -| rows))));
    // The chosen one stays in sight.
    f.at = std.math.clamp(f.at, f.top, @min(f.top + rows, @max(f.count, 1)) - 1);
}
fn run(ui: *Ui, s: *Session) void {
    const f = &ui.finder;
    if (f.at >= f.count) return;
    const what = f.found[f.at].what;
    close(ui);
    switch (what) {
        .menu => |i| {
            const k = std.mem.findScalar(?*const Menus.Item, &f.last, i) orelse f.last.len - 1;
            std.mem.copyBackwards(?*const Menus.Item, f.last[1 .. k + 1], f.last[0..k]);
            f.last[0] = i;
            if (i.what) |w| ui.command(s, w) else ui.wants = .{ .menu = i };
        },
        .page => |p| Preferences.show(ui, s, p),
        .track => |i| if (i < s.strips.items.len) ui.select(s, i),
        .device => |id| if (s.patch.find(id) != null) {
            // The rack also has what is on no track.
            if (s.chainOf(id) == null and !ui.view_locked) ui.visit(s, .rack);
            ui.show(s, id);
        },
        .clip => |id| if (s.spotOf(id)) |spot| {
            if (!ui.view_locked) ui.visit(s, .grid);
            ui.select(s, spot.strip);
            s.show(spot);
            ui.focus = .clip;
            if (ui.view == .grid) grid.reveal(ui, s);
        } else if (Session.Timeline.find(s, id)) |r| {
            if (!ui.view_locked) ui.visit(s, .timeline);
            Session.Timeline.show(s, id) catch |e| return ui.say(e);
            ui.focus = .clip;
            const b = Session.Timeline.at(s, r);
            if (ui.view == .timeline) Ui.Timeline.reveal(ui, s, r.strip, b.at, b.at + b.long);
        },
        .mark => |i| if (i < s.time.marks.items.len) {
            if (!ui.view_locked) ui.visit(s, .timeline);
            const at = s.time.marks.items[i].at;
            // A song that plays goes on. Only its marks on the timeline lead it somewhere.
            if (!s.engine.playing.load(.monotonic)) Session.Timeline.begin(s, at);
            if (ui.view == .timeline) Ui.Timeline.reveal(ui, s, s.open.strip, at, at);
        },
        .add => |p| ui.put(s, p) catch |e| ui.say(e),
        .skin => |i| if (ui.look.wardrobe) |w| if (i < w.len()) Ui.Dresser.dress(ui, w.at(i)),
    }
}

pub fn draw(ui: *Ui, s: *const Session) void {
    const f = &ui.finder;
    if (!f.on) return;
    look(ui, s);
    const g = &ui.screen;
    const w = @min(620, g.w - 40);
    const x = @divTrunc(g.w - w, 2);
    const y: i32 = 58;
    const h = 72 + line * rows;
    ui.count = 0;
    ui.hit(0, 0, g.w, g.h, .{ .finder = .close });
    ui.hit(x, y, w, h, .{ .finder = .idle });
    g.rect(x, y, w, h, style.panel);
    g.frame(x, y, w, h, style.teal);
    g.rect(x + 12, y + 12, w - 24, 26, style.back);
    var buf: [Label.room + 8]u8 = undefined;
    const words = f.words.text();
    // The end of a long text is what somebody types.
    var from = words.len -| style.body(w - 50);
    while (from < words.len and words[from] & 0xc0 == 0x80) from += 1;
    g.text(.body, x + 20, y + 18, style.bright, style.print(&buf, "{s}_", .{words[from..]}));
    if (words.len == 0) g.text(.body, x + 36, y + 18, style.off, style.fit("A command, a track, a clip, a device …", style.body(w - 60)));
    f.top = @min(f.top, f.count -| rows);
    f.top = std.math.clamp(f.top, f.at -| (rows - 1), f.at);
    for (f.found[f.top..@min(f.count, f.top + rows)], f.top..) |*z, i| {
        const top = y + 46 + @as(i32, @intCast(i - f.top)) * line;
        if (i == f.at) g.rect(x + 8, top, w - 16, line - 1, style.edge);
        var a: [128]u8 = undefined;
        var b: [160]u8 = undefined;
        const row = describe(ui, s, z.what, &a, &b);
        g.rect(x + 14, top + 5, 3, line - 11, row.color);
        const side = style.fit(row.side, style.small(@divTrunc(w, 2)));
        const right = x + w - 18 - Screen.measure(.small, side, 0);
        g.text(.small, right, top + 4, style.dim, side);
        g.text(.body, x + 26, top + 4, if (i == f.at) style.bright else 0xc3c8d8, style.fit(row.name, style.body(right - x - 34)));
        ui.hit(x + 8, top, w - 16, line, .{ .finder = .{ .row = i } });
    }
    if (f.count == 0) g.text(.body, x + 26, y + 50, style.dim, "Nothing is called that. Sounds and songs are in the browser.");
    g.text(.small, x + 14, y + h - 18, style.off, "Up and Down choose    Return does it    Esc closes");
}
const Row = struct { name: []const u8, side: []const u8, color: u32 };
fn describe(ui: *const Ui, s: *const Session, what: What, a: *[128]u8, b: *[160]u8) Row {
    var own: [Label.room + 8]u8 = undefined;
    var small: [64]u8 = undefined;
    var more: [32]u8 = undefined;
    switch (what) {
        .menu => |i| {
            var keys: [40]u8 = undefined;
            const menu = for (&Menus.all) |*m| {
                if (@intFromPtr(i) >= @intFromPtr(m.items.ptr) and @intFromPtr(i) < @intFromPtr(m.items.ptr + m.items.len)) break m.title;
            } else "";
            const said = Menus.keys(i, &keys);
            return .{ .name = i.title.?, .side = if (said.len > 0) style.print(b, "{s}    {s}", .{ menu, said }) else menu, .color = style.teal };
        },
        .skin => |i| return .{ .name = if (ui.look.wardrobe) |w| (if (i < w.len()) w.at(i).name.text() else "") else "", .side = "Skin", .color = style.lanes[2] },
        .page => |p| return .{ .name = pageName(p), .side = "Settings", .color = style.teal },
        .track => |i| return .{ .name = style.print(a, "{s}", .{s.title(i, &own)}), .side = "Track", .color = grid.colorAt(s, i) },
        .mark => |i| return .{ .name = style.print(a, "{s}", .{s.time.marks.items[i].name.text()}), .side = "Mark on the timeline", .color = style.cv },
        .clip => |id| {
            const clip = s.clipBy(id) orelse return .{ .name = "", .side = "", .color = style.off };
            const strip = s.trackBy(id) orelse 0;
            return .{ .name = style.print(a, "{s}", .{grid.clipName(clip, &more)}), .side = style.print(b, "Clip on {s}", .{s.title(strip, &own)}), .color = grid.colorAt(s, strip) };
        },
        .device => |id| {
            const m = s.patch.find(id) orelse return .{ .name = "", .side = "", .color = style.off };
            return .{ .name = style.print(a, "{s}", .{m.title()}), .side = if (s.chainOf(id)) |i| style.print(b, "On {s}", .{if (i < s.strips.items.len) s.title(i, &own) else "the master"}) else "In the rack", .color = style.colorOf(m.kind) };
        },
        .add => |p| {
            const place = switch (p) {
                .item => |item| switch (item) {
                    .kind => |k| if (Browser.shelfOf(k)) |x| x.name() else "",
                    .plugin => |e| std.meta.activeTag(e.id).name(),
                    .premade => "Premade modules",
                    else => "Instruments",
                },
                .kept => "Premade modules",
                else => "Proteins",
            };
            return .{ .name = style.print(a, "{s}", .{Browser.title(p, &small)}), .side = style.print(b, "Add    {s}", .{place}), .color = Browser.colorOf(p) };
        },
    }
}
