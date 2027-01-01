//! How the timeline looks: the heads of the tracks, what lies on their lines, the
//! ruler above them, and what a performance has written so far. What the mouse and
//! the keys do is in `timeline.zig`.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Track = @import("../../rack/track.zig");
const Module = @import("../../rack/module.zig");
const Label = @import("../../rack/label.zig");
const Screen = @import("../screen.zig");
const style = @import("style.zig");
const Theme = @import("theme/root.zig");
const panel = @import("panel.zig");
const grid = @import("grid.zig");
const clip = @import("clip.zig");
const View = @import("timeline.zig");
const Timeline = Session.Timeline;
const Groups = Session.Groups;
const Block = Timeline.Block;
const Leaf = Timeline.Leaf;
const Tape = Module.Tape;
const Area = style.Area;
const beat = 4 * Track.ticks_per_step;

/// The notes that clips play, for as long as the clips are in sight. What the
/// sequencer writes takes a while to find out.
pub const Sketches = struct {
    /// One time around a clip, in ticks from there.
    const Dot = struct { at: i32, long: i32, pitch: u8 };
    const Pass = struct { index: i64, origin: i64 };
    const Sheet = struct {
        /// The lowest and the highest note of all that was ever in sight.
        lo: u8 = 127,
        hi: u8 = 0,
        around: std.AutoHashMapUnmanaged(Pass, []Dot) = .empty,
        /// The picture that it was in last.
        seen: u32 = 0,
    };
    /// It holds the clips, so that no other one can take the place of one.
    all: std.array_hash_map.Auto(*Leaf, Sheet) = .empty,
    picture: u32 = 0,

    pub fn deinit(x: *Sketches, alloc: std.mem.Allocator) void {
        while (x.all.count() > 0) x.drop(alloc, x.all.count() - 1);
        x.all.deinit(alloc);
        x.* = .{};
    }
    fn drop(x: *Sketches, alloc: std.mem.Allocator, i: usize) void {
        const sheet = &x.all.values()[i];
        var it = sheet.around.valueIterator();
        while (it.next()) |dots| alloc.free(dots.*);
        sheet.around.deinit(alloc);
        x.all.keys()[i].release();
        x.all.swapRemoveAt(i);
    }
    /// The picture is done. What nobody has seen for a while goes, and so does what is
    /// on no track any more.
    fn tidy(x: *Sketches, alloc: std.mem.Allocator) void {
        x.picture +%= 1;
        var i = x.all.count();
        while (i > 0) {
            i -= 1;
            const age = x.picture -% x.all.values()[i].seen;
            if (age > 300 or age > 1 and x.all.keys()[i].refs == 1) x.drop(alloc, i);
        }
    }
    /// Null without memory.
    fn of(x: *Sketches, alloc: std.mem.Allocator, work: *Track.Lister, leaf: *Leaf, pass: i64, origin: i64) ?struct { *const Sheet, []const Dot } {
        const c = &leaf.slot.body.notes.clip;
        const e = x.all.getOrPut(alloc, leaf) catch return null;
        if (!e.found_existing) {
            _ = leaf.hold();
            e.value_ptr.* = .{};
        }
        const sheet = e.value_ptr;
        sheet.seen = x.picture;
        // Without the sequencer every time around is the same.
        const around = if (c.sequencer) pass else 0;
        // Two blocks can share a leaf yet land on different chords.
        const key = Pass{ .index = around, .origin = if (c.sequencer and c.scene_chords.on()) @mod(origin, c.scene_chords.long) else 0 };
        const y = sheet.around.getOrPut(alloc, key) catch return null;
        if (!y.found_existing) {
            const long = c.length();
            const written = if (c.sequencer) work.sequenceAt(c, around, origin) else &.{};
            const dots = alloc.alloc(Dot, written.len + c.count) catch {
                _ = sheet.around.remove(key);
                return null;
            };
            var n: usize = 0;
            for (written) |w| {
                dots[n] = .{ .at = @intCast(w.tick - around * long), .long = @intCast(w.end - w.tick), .pitch = w.pitch };
                n += 1;
            }
            for (c.notes()) |w| if (w.start < long) {
                dots[n] = .{ .at = @intCast(w.start), .long = @intCast(w.length), .pitch = w.pitch };
                n += 1;
            };
            for (dots[0..n]) |*d| {
                sheet.lo = @min(sheet.lo, d.pitch);
                sheet.hi = @max(sheet.hi, d.pitch);
            }
            y.value_ptr.* = alloc.realloc(dots, n) catch dots[0..n];
        }
        return .{ sheet, y.value_ptr.* };
    }
};

pub fn draw(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    const m = ui.areas().main;
    g.rect(m.x, m.y, m.w, m.h, style.deep);
    View.pursue(ui, s);
    View.scroll(ui, s, 0, 0);
    const p = View.shape(ui);
    const n = s.strips.items.len;
    var tops: View.Tops = undefined;
    View.measure(ui, s, &tops);
    ui.timeline.tops = &tops;
    defer ui.timeline.tops = null;
    ui.within(p.field);
    for (0..n + 1) |i| if (sees(ui, s, p.field, i)) |r| drawLine(ui, s, i, r);
    drawBars(ui, s, p.field);
    for (0..View.tracks(s)) |i| if (sees(ui, s, p.field, i)) |r| if (View.several(s, i)) drawSet(ui, s, i, r) else drawTrack(ui, s, i, r);
    drawFree(ui, s, p.field);
    drawRange(ui, s, p.field);
    drawHeld(ui, s);
    drawHead(ui, s, p.field, true);
    ui.within(p.heads);
    for (0..n + 1) |i| if (sees(ui, s, p.heads, i)) |r| drawTitle(ui, s, i, r);
    drawAdders(ui, s, p.heads);
    ui.whole();
    drawRuler(ui, s, p.ruler);
    drawCorner(ui, s, p.corner);
    drawEdits(ui, s, m);
    drawSight(ui, s, p.field);
    ui.timeline.sketches.tidy(s.engine.alloc);
}
/// Preview buttons are always available in mapping mode.
fn drawEdits(ui: *Ui, s: *const Session, m: Area) void {
    const g = &ui.screen;
    const pending = ui.timeline.pending;
    g.rect(m.x, m.y, m.w, View.toolbar, style.panel);
    const all = ui.map.on;
    const n: i32 = if (all) 12 else if (pending != null) 3 else 10;
    const w = @min(90, @divFloor(m.w - 6, n));
    var x = m.x + 3;
    var buf: [72]u8 = undefined;
    for (View.tools, View.labels, 0..) |action, label, i| {
        // The three after the eight edits are for a preview. The last is a switch.
        if (!all and (i >= 8 and i < 11) != (pending != null)) continue;
        const on = if (action == .auto_fade) s.time.auto_fade else if (pending) |p| action == .listen and p.listening else false;
        const color: u32 = if (i == 2 or i == 3 or action == .discard) style.red else if (i >= 5) style.teal else style.bright;
        const text = if (on and action == .listen) "BACK" else label;
        ui.small(x, m.y + 2, w - 3, 19, style.fit(text, style.small(w - 7)), color, on or action == .accept, .{ .timeline = .{ .edit = action } });
        x += w;
    }
    if (!all and pending == null) {
        ui.small(x, m.y + 2, w - 3, 19, "SET LIST", style.cv, false, .{ .set_list = .open });
        x += w;
    }
    const room = m.x + m.w - x - 10;
    if (room < 72) return;
    const hint = if (pending) |p| style.print(&buf, "{s} preview    {d} blocks    Space hear    Return keep    Esc cancel", .{ @tagName(p.kind), p.changed }) else "1–8    Drag below the clip titles to select time";
    g.text(.small, x + 5, m.y + 5, if (pending != null) style.cv else style.dim, style.fit(hint, style.small(room)));
}

fn visible(ui: *const Ui, s: *const Session, i: usize) []const Block {
    if (ui.timeline.pending) |p| if (p.range.has(i)) return p.blocks(i);
    return s.strips.items[i].line.items;
}

/// The line of a track if it is in sight.
fn sees(ui: *const Ui, s: *const Session, a: Area, i: usize) ?Area {
    if (i < s.strips.items.len and Groups.hidden(s, i)) return null;
    const r = View.rowOf(ui, s, i);
    return if (r.y + r.h > a.y and r.y < a.y + a.h) r else null;
}
fn line(ui: *const Ui, tick: i64) i32 {
    return View.scale(ui).x(@floatFromInt(tick));
}
fn points(x: i32) i32 {
    return @divFloor(x, 2);
}

/// The empty line of a track. The one that is open is a little brighter.
fn drawLine(ui: *Ui, s: *const Session, i: usize, r: Area) void {
    const chosen = if (ui.master) i == s.strips.items.len else i == s.open.strip;
    const own = i < View.tracks(s);
    ui.screen.rect(r.x, r.y, r.w, r.h, if (!own) 0x141720 else if (chosen) 0x1e2230 else style.panel);
    ui.hit(r.x, r.y, r.w, r.h, if (own) .{ .timeline = .{ .line = i } } else .{ .header = i });
}
/// The bars, and what is between them as far as there is room.
fn drawBars(ui: *Ui, s: *const Session, f: Area) void {
    const g = &ui.screen;
    const k = View.scale(ui);
    const by = View.lineStep(ui);
    var at = s.time.meters.grid(@intFromFloat(@max(0, k.tickAt(f.x))), by)[0];
    const last = k.tickAt(f.x + f.w);
    const n = View.tracks(s);
    const top = View.rowOf(ui, s, 0).y;
    const foot = View.free(ui, s).y;
    if (n == 0) return;
    while (@as(f64, @floatFromInt(at)) <= last) : (at = s.time.meters.grid(at, by)[1]) {
        const b = s.time.meters.at(at);
        const color: u32 = if (at != b.start) 0x222634 else if (@mod(b.number, 4) == 0) 0x3d4459 else style.edge;
        g.fine(line(ui, at), top * 2, 1, (foot - top) * 2, color);
    }
}
fn drawFree(ui: *Ui, s: *const Session, f: Area) void {
    const g = &ui.screen;
    const a = View.free(ui, s);
    const seen = a.cut(f) orelse return;
    ui.hit(a.x, a.y, a.w, a.h, .fresh);
    const mid = seen.x + @divTrunc(seen.w, 2);
    if (Timeline.empty(s) and !s.chronicle.on()) {
        const y = a.y + @divTrunc(a.h, 2);
        const has = for (s.strips.items) |*x| {
            if (for (x.clips) |c| {
                if (c != null) break true;
            } else false) break true;
        } else false;
        const up: i32 = if (has and a.h >= 80) 16 else 0;
        g.center(.body, mid, y - 9 - up, style.bright, "Nothing is on the timeline yet.", 0);
        g.center(.small, mid, y + 9 - up, style.dim, style.fit("Drag clips of the grid or sounds onto the tracks, double-click one, or press WRITE and play in the grid.", style.small(seen.w - 8)), 0);
        if (up > 0) ui.button(mid - 92, y + 12, 184, "PUT ALL SCENES HERE", style.teal, false, .{ .timeline = .lay_out });
    } else g.center(.small, mid, a.y + @divTrunc(a.h, 2), style.dim, style.fit("Drop devices and sounds here for a new track", style.small(seen.w - 8)), 0);
}

/// How a block is drawn.
const Look = struct {
    color: u32,
    /// It is what the song plays now.
    plays: bool = false,
    /// The editor below shows it, or it is marked.
    open: bool = false,
    marked: bool = false,
    /// The grid has its track, so nobody hears it.
    grey: bool = false,
    /// Notes go into it.
    records: bool = false,
};
fn drawTrack(ui: *Ui, s: *const Session, i: usize, r: Area) void {
    const strip = &s.strips.items[i];
    const color = grid.colorAt(s, i);
    const grey = View.away(s, i);
    const now = strip.current()[0];
    const range = &ui.timeline.range;
    const records = strip.sort() == .midi and s.trail.wants(s, i) and s.engine.where() != null;
    const held: ?*const View.Grip = if (ui.drag == .timeline and (ui.drag.timeline.how == .first or ui.drag.timeline.how == .last or ui.drag.timeline.how == .fade_in or ui.drag.timeline.how == .fade_out)) &ui.drag.timeline else null;
    for (visible(ui, s, i)) |*b| {
        const look = Look{
            .color = color,
            .plays = !grey and b.id == now and s.engine.playing.load(.monotonic),
            .open = s.time.open == b.id,
            .marked = range.long() > 0 and range.has(i) and b.at < range.to and b.end() > range.from,
            .grey = grey,
            .records = records and b.id == now,
        };
        if (held) |g| if (g.id == b.id) {
            var x = View.pulled(ui, s, g, b);
            drawBlock(ui, s, &x, r, look);
            continue;
        };
        drawBlock(ui, s, b, r, look);
        touch(ui, b, r);
        // Watershed takes it apart.
        const share = Ui.Streams.shareOf(ui, b.id) orelse continue;
        const x = std.math.clamp(points(line(ui, b.at)), r.x, r.x + r.w);
        const end = std.math.clamp(points(line(ui, b.end())), r.x, r.x + r.w);
        if (end > x) Ui.Streams.drawCell(ui, .{ .x = x, .y = r.y, .w = end - x, .h = @min(r.h, View.title) }, share);
    }
    // What somebody plays right now lies over all of it.
    for (s.chronicle.played(s, i)) |*b| drawNew(ui, s, b, r, color);
    if (s.chronicle.playing(s, i)) |b| drawNew(ui, s, &b, r, color);
    drawComing(ui, s, i, r);
}
/// What the tracks of a group have: a line for each, and above those what can be moved
/// as one.
fn drawSet(ui: *Ui, s: *const Session, i: usize, r: Area) void {
    const g = &ui.screen;
    const first = if (s.strips.items[i].group) i + 1 else i;
    const last = Groups.end(s, i);
    if (first == last) return;
    const right = (r.x + r.w) * 2;
    const own = grid.colorAt(s, i);
    const range = &ui.timeline.range;
    const band = @min(View.title, @divTrunc(r.h, 2));
    const now = if (s.engine.playing.load(.monotonic)) s.engine.place() else null;
    const grey = for (first..last) |k| {
        if (!View.away(s, k) and s.strips.items[k].line.items.len > 0) break false;
    } else true;
    var pieces = Groups.Pieces.of(s, i);
    while (pieces.step()) |p| {
        const x0 = @max(line(ui, p[0]), r.x * 2);
        const x1 = @min(@max(line(ui, p[0]) + 2, line(ui, p[1]) - 1), right);
        if (x0 >= right) break;
        if (x0 >= x1) continue;
        const marked = range.long() > 0 and range.has(i) and p[0] < range.to and p[1] > range.from;
        const plays = if (now) |at| at >= @as(f64, @floatFromInt(p[0])) and at < @as(f64, @floatFromInt(p[1])) else false;
        const color = if (grey) Screen.mix(style.panel, style.dim, 5, 8) else own;
        g.fine(x0, r.y * 2, x1 - x0, r.h * 2, Screen.mix(style.deep, color, if (plays) 2 else 1, 12));
        g.fine(x0, r.y * 2, x1 - x0, band * 2, Screen.mix(style.panel, color, if (marked) 7 else if (plays) 5 else 4, 8));
        const at = points(x0);
        const w = @max(2, points(x1) - at);
        if (ui.count <= ui.hits.len - 1500) ui.hit(at, r.y, w, band, .{ .timeline = .{ .piece = .{ .strip = i, .from = p[0], .to = p[1] } } });
    }
    // As many lines as there are tracks, in device pixels. If they are tall enough, they
    // show what is in the clips.
    const top = (r.y + band + 1) * 2;
    const room = (r.h - band - 2) * 2;
    const many: i32 = @intCast(last - first);
    const each = @divTrunc(room, 2 * many);
    for (first..last, 0..) |k, n| {
        const y = if (each >= 7) top + 2 * each * @as(i32, @intCast(n)) else top + @divTrunc(room * @as(i32, @intCast(n)), many);
        const h = if (each >= 7) 2 * each - 2 else @max(1, @divTrunc(room * @as(i32, @intCast(n + 1)), many) - @divTrunc(room * @as(i32, @intCast(n)), many) - 1);
        const strip = &s.strips.items[k];
        const away = View.away(s, k);
        const plays = if (now != null and !away) strip.current()[0] else 0;
        for (visible(ui, s, k)) |*b| {
            const c = &b.leaf.slot;
            const quiet = away or c.body == .sound and Session.Takes.quiet(&c.body.sound);
            const color = if (quiet) Screen.mix(style.panel, style.dim, 5, 8) else grid.colorAt(s, k);
            const lost = c.body == .sound and (c.body.sound.comp.first() orelse continue).frames.len == 0;
            const full = each >= 7 and !lost;
            if (!drawBar(ui, b, r, y, h, if (full) Screen.mix(style.deep, color, if (b.id == plays) 4 else 3, 12) else Screen.mix(style.panel, color, if (b.id == plays) 7 else 5, 8))) break;
            const x0 = @max(line(ui, b.at), r.x * 2);
            const x1 = @min(line(ui, b.end()) - 1, right);
            if (!full or x0 >= x1) continue;
            const a = Area{ .x = r.x, .y = points(y), .w = r.w, .h = points(h) };
            const ink = Screen.mix(color, if (quiet) style.panel else 0xffffff, 2, 8);
            switch (c.body) {
                .notes => drawNotes(ui, s, b, a, x0, x1, ink),
                .sound => |*x| drawSound(ui, s, b, x, a, x0, x1, ink),
            }
        }
        // What is played and recorded right now.
        for (s.chronicle.played(s, k)) |*b| _ = drawBar(ui, b, r, y, h, if (s.chronicle.sounds(b.leaf)) style.red else style.deep);
        if (s.chronicle.playing(s, k)) |b| _ = drawBar(ui, &b, r, y, h, style.red);
        if (Session.Trail.coming(s, k, 0)) |x| {
            const x0 = @max(View.scale(ui).x(x.from), r.x * 2);
            const x1 = @min(View.scale(ui).x(x.to), right);
            if (x0 < x1) g.fine(x0, y, x1 - x0, h, style.red);
        }
    }
}
/// False if it is beyond the right edge, like all that come after it.
fn drawBar(ui: *Ui, b: *const Block, r: Area, y: i32, h: i32, color: u32) bool {
    const x0 = @max(line(ui, b.at), r.x * 2);
    const x1 = @min(@max(line(ui, b.at) + 1, line(ui, b.end()) - 1), (r.x + r.w) * 2);
    if (x0 >= (r.x + r.w) * 2) return false;
    if (x0 < x1) ui.screen.fine(x0, y, x1 - x0, h, color);
    return true;
}
/// Where the mouse can take hold of it.
fn touch(ui: *Ui, b: *const Block, r: Area) void {
    const x = points(line(ui, b.at));
    const w = @max(2, points(line(ui, b.end())) - x);
    if (x >= r.x + r.w or x + w <= r.x) return;
    // Something has to be left for everything else.
    if (ui.count > ui.hits.len - 1500) return;
    const low = r.h < 2 * View.title;
    if (!low) ui.hit(x, r.y + View.title, w, r.h - View.title, .{ .timeline = .{ .body = b.id } });
    ui.hit(x, r.y, w, if (low) r.h else View.title, .{ .timeline = .{ .block = b.id } });
    if (w < 14) return;
    const end = @min(6, @divTrunc(w, 4));
    const tall = if (low) r.h else @min(r.h, View.title + 8);
    ui.hit(x, r.y, end, tall, .{ .timeline = .{ .first = b.id } });
    ui.hit(x + w - end, r.y, end, tall, .{ .timeline = .{ .last = b.id } });
    if (!low and w >= 24 and b.leaf.slot.body == .sound) {
        const a = points(line(ui, b.at + @max(b.edges.up, b.edges.blend)));
        const z = points(line(ui, b.end() - b.edges.down));
        ui.hit(a - 1, r.y + View.title + 1, 9, 9, .{ .timeline = .{ .fade_in = b.id } });
        ui.hit(z - 8, r.y + View.title + 1, 9, 9, .{ .timeline = .{ .fade_out = b.id } });
    }
}
fn drawBlock(ui: *Ui, s: *const Session, b: *const Block, r: Area, look: Look) void {
    const g = &ui.screen;
    const x0 = line(ui, b.at);
    // A thin gap tells it from the next one.
    const x1 = @max(x0 + 2, line(ui, b.end()) - 1);
    const left = @max(x0, r.x * 2);
    const right = @min(x1, (r.x + r.w) * 2);
    if (left >= right) return;
    const c = &b.leaf.slot;
    const mute = look.grey or c.body == .sound and Session.Takes.quiet(&c.body.sound);
    const color = if (mute) Screen.mix(style.panel, style.dim, 5, 8) else look.color;
    const back = Screen.mix(style.deep, color, if (look.plays) 3 else 2, 12);
    const head = Screen.mix(style.panel, color, if (look.open or look.marked) 7 else if (look.plays) 5 else 4, 8);
    const low = r.h < 2 * View.title;
    const top = if (low) r.h else View.title;
    // Unless it is tinted, the head has the face of the skin.
    const kind = ui.look.face();
    const solid = kind != .tinted;
    var on: u32 = 0;
    g.rim(points(left), r.y, points(right) - points(left), r.h, color);
    g.fine(left, r.y * 2, right - left, r.h * 2, back);
    if (solid) {
        const fill = g.dyed(if (mute) style.dim else look.color);
        const under = g.dyed(style.panel);
        const text = g.dyed(style.bright);
        const ink = g.bare();
        defer g.ink = ink;
        const lift: u32 = if (look.open or look.marked) 5 else if (look.plays) 4 else 2;
        on = Theme.faces.paint(g, kind, points(left), r.y, points(right) - points(left), top, fill, lift, under, text);
    } else g.fine(left, r.y * 2, right - left, top * 2, head);
    if (!low) {
        const body = Area{ .x = r.x, .y = r.y + View.title + 1, .w = r.w, .h = r.h - View.title - 2 };
        const ink = Screen.mix(color, if (mute) style.panel else 0xffffff, 2, 8);
        switch (c.body) {
            .notes => drawNotes(ui, s, b, body, left, right, ink),
            .sound => |*x| drawSound(ui, s, b, x, body, left, right, ink),
        }
        drawRounds(ui, b, r, left, right, Screen.mix(back, color, 5, 8));
        if (c.body == .sound) drawFades(ui, b, body);
    }
    // The name stays in sight for as long as the clip does.
    const at = points(left) + 4;
    const wide = points(right) - at - 2;
    if (wide > 10) {
        var buf: [40]u8 = undefined;
        var more: [32]u8 = undefined;
        const naming = ui.typing == .clip and ui.typing.clip == b.id;
        const name = if (naming) style.print(&buf, "{s}_", .{ui.text.text()}) else grid.clipName(c, &more);
        const ink = g.ink;
        defer g.ink = ink;
        if (solid) g.ink = null;
        g.text(.small, at, r.y + 1 + if (low) @divTrunc(r.h - View.title, 2) else @as(i32, 0), if (solid) on else if (look.open or look.marked) style.back else if (mute) style.dim else 0xffffff, style.fit(name, style.small(wide)));
    }
    if (look.open) {
        const x = points(left);
        g.frame(x, r.y, @max(2, points(right) - x), r.h, style.bright);
    }
    if (look.records) g.fine(left, r.y * 2, right - left, 4, style.red);
}
fn drawFades(ui: *Ui, b: *const Block, a: Area) void {
    const g = &ui.screen;
    const e = b.edges;
    const h = @max(1, a.h - 2);
    for ([_]bool{ true, false }) |incoming| {
        const duration = if (incoming) @max(e.up, e.blend) else e.down;
        const edge = if (incoming) b.at else b.end();
        const tip = if (incoming) edge + duration else edge - duration;
        const x = line(ui, edge);
        const z = line(ui, tip);
        const blend = incoming and e.blend > 0;
        const color: u32 = if (blend) style.cv else style.bright;
        if (duration > 0) {
            // The same equal-power law that the two playback heads use.
            for (0..16) |k| {
                const a0 = @as(f32, @floatFromInt(k)) / 16;
                const a1 = @as(f32, @floatFromInt(k + 1)) / 16;
                const left: f32 = @floatFromInt(x);
                const by: f32 = @floatFromInt(z - x);
                const base: f32 = @floatFromInt((a.y + h) * 2);
                const tall: f32 = @floatFromInt(h * 2);
                const angle: f32 = std.math.pi / 2.0;
                g.line(left + by * a0, base - tall * @sin(angle * a0), left + by * a1, base - tall * @sin(angle * a1), 2, color);
                if (blend) g.line(left + by * a0, base - tall * @cos(angle * a0), left + by * a1, base - tall * @cos(angle * a1), 2, style.teal);
            }
        }
        if (points(line(ui, b.end()) - line(ui, b.at)) >= 24) {
            const px = points(z) - @as(i32, if (incoming) 0 else 7);
            g.rect(px, a.y + 1, 7, 7, style.deep);
            g.frame(px, a.y + 1, 7, 7, color);
        }
    }
}
/// Where its clip begins again.
fn drawRounds(ui: *Ui, b: *const Block, r: Area, left: i32, right: i32, color: u32) void {
    const long = b.leaf.slot.length();
    const wide = @as(f64, @floatFromInt(long)) * ui.timeline.per;
    if (b.long <= long or wide < 12) return;
    var pass = @divFloor(@max(b.at, @as(i64, @intFromFloat(@max(0, View.scale(ui).tickAt(points(left)))))) - b.origin(), long);
    while (true) : (pass += 1) {
        const tick = b.origin() + pass * long;
        const x = line(ui, tick);
        if (tick >= b.end() or x >= right) return;
        if (tick > b.at and x > left) ui.screen.fine(x, (r.y + View.title) * 2, 2, (r.h - View.title) * 2, color);
    }
}
fn drawNotes(ui: *Ui, s: *const Session, b: *const Block, a: Area, left: i32, right: i32, color: u32) void {
    const g = &ui.screen;
    const c = &b.leaf.slot.body.notes.clip;
    const long = c.length();
    const k = View.scale(ui);
    const wide = @as(f64, @floatFromInt(long)) * k.per;
    if (!c.sequencer and c.count == 0) return;
    const first = @max(b.at, @as(i64, @intFromFloat(@max(0, k.tickAt(points(left))))));
    const last = @min(b.end(), @as(i64, @intFromFloat(@max(0, k.tickAt(points(right) + 1)))));
    var pass = @divFloor(first - b.origin(), long);
    // From far away nobody sees single notes.
    if (wide < 5) return g.fine(left, a.y * 2 + a.h - 3, right - left, 6, color);
    while (b.origin() + pass * long < last) : (pass += 1) {
        // Whatever is too small to tell apart may be the same.
        const start = b.origin() + pass * long;
        const sheet, const dots = ui.timeline.sketches.of(s.engine.alloc, &ui.work, b.leaf, if (wide < 24) 0 else pass, if (wide < 24) start else b.origin()) orelse return;
        // An octave is the least that is shown.
        const spare = @max(0, 12 - (@as(i32, sheet.hi) - sheet.lo));
        const lo = @as(i32, sheet.lo) - @divTrunc(spare, 2);
        const span = @max(12, @as(i32, sheet.hi) - sheet.lo);
        const thick = std.math.clamp(@divTrunc(a.h * 2, span + 1), 2, 8);
        const way = a.h * 2 - thick - 4;
        for (dots) |*d| {
            const from = @max(start + d.at, b.at);
            const to = @min(start + d.at + d.long, b.end(), start + long);
            if (to <= from) continue;
            const x = @max(left, k.x(@floatFromInt(from)));
            const z = @min(right, @max(x + 2, k.x(@floatFromInt(to)) - 1));
            if (z <= x) continue;
            g.fine(x, a.y * 2 + 2 + way - @divTrunc((@as(i32, d.pitch) - lo) * way, span), z - x, thick, color);
        }
    }
}
fn drawSound(ui: *Ui, s: *const Session, b: *const Block, c: *const Tape.Clip, a: Area, left: i32, right: i32, color: u32) void {
    const y = c.comp.first() orelse return;
    if (y.frames.len == 0) return ui.screen.text(.small, points(left) + 4, a.y + 2, style.red, style.fit("Its file is not where it was", style.small(points(right - left) - 6)));
    const k = View.scale(ui);
    const long = c.length();
    const first = @max(b.at, @as(i64, @intFromFloat(@max(0, k.tickAt(points(left))))));
    const last = @min(b.end(), @as(i64, @intFromFloat(@max(0, k.tickAt(points(right) + 1)))));
    const area = Area{ .x = points(left), .y = a.y, .w = points(right + 1) - points(left), .h = a.h };
    const n = c.sections();
    var pass = @divFloor(first - b.origin(), long);
    while (b.origin() + pass * long < last) : (pass += 1) {
        if (pass > 0 and !c.loop) return;
        const start = b.origin() + pass * long;
        // As if the clip were alone in the picture.
        const own = clip.Scale{ .left = k.left + @as(f64, @floatFromInt(start)) * k.per, .per = k.per };
        for (0..n) |i| {
            const part = c.section(i);
            const take = c.comp.parts[part.part].take;
            if (take >= c.comp.count or c.comp.takes[take].muted) continue;
            const from = @max(part.from, b.at - start);
            const to = @min(part.to, b.end() - start);
            if (from < to) clip.lay(&ui.screen, s, c, &c.comp.takes[take], area, own, start, .{ .from = from, .to = to, .alone = n == 1 }, color);
        }
    }
}
/// What a performance brings: clips, silence that takes away what was there before,
/// and in red what is still being recorded.
fn drawNew(ui: *Ui, s: *const Session, b: *const Block, r: Area, color: u32) void {
    const g = &ui.screen;
    const x0 = @max(line(ui, b.at), r.x * 2);
    const x1 = @min(line(ui, b.end()), (r.x + r.w) * 2);
    if (x0 >= x1) return;
    if (s.chronicle.sounds(b.leaf)) drawBlock(ui, s, b, r, .{ .color = color, .plays = true }) else {
        const owed = s.chronicle.owes(b.leaf);
        g.fine(x0, r.y * 2, x1 - x0, r.h * 2, if (owed) Screen.mix(style.deep, style.red, 3, 8) else style.deep);
        const wide = points(x1 - x0) - 6;
        if (wide > 24) g.text(.small, points(x0) + 4, r.y + 1, if (owed) style.bright else style.off, style.fit(if (owed) "● comes once it is recorded" else "silence", style.small(wide)));
    }
    g.fine(x0, r.y * 2, x1 - x0, 3, style.red);
}

/// What an audio track records right now, with its outline. The newest lies on top, and
/// below it there is no more than what still looks out.
fn drawComing(ui: *Ui, s: *const Session, i: usize, r: Area) void {
    const g = &ui.screen;
    var seen: [12]Session.Trail.Coming = undefined;
    var n: usize = 0;
    var before: usize = 0;
    next: while (n < seen.len) : (before += 1) {
        const x = Session.Trail.coming(s, i, before) orelse break;
        for (seen[0..n]) |*y| if (y.from <= x.from + 1 and y.to >= x.to - 1) continue :next;
        seen[n] = x;
        n += 1;
    }
    const k = View.scale(ui);
    while (n > 0) {
        n -= 1;
        const x = &seen[n];
        const left = @max(k.x(x.from), r.x * 2);
        const right = @min(@max(k.x(x.from) + 2, k.x(x.to)), (r.x + r.w) * 2);
        if (left >= right) continue;
        const low = r.h < 2 * View.title;
        const top = if (low) r.h else View.title;
        g.fine(left, r.y * 2, right - left, r.h * 2, Screen.mix(style.deep, style.red, 3, 12));
        g.fine(left, r.y * 2, right - left, top * 2, Screen.mix(style.panel, style.red, 5, 8));
        if (!low) {
            const long = x.to - x.from;
            // The tempo at which it fits there, whatever the song has done.
            const tempo = long / 960 * 60 / (@as(f64, @floatFromInt(@max(1, x.last - x.first))) / x.sound.rate);
            const take = Tape.Comp.Take{ .sound = @constCast(x.sound), .from = @intCast(x.first), .tempo = @intFromFloat(std.math.clamp(@round(tempo * 100), 1, 1_000_000)) };
            const c = Tape.Clip{ .warp = .beats };
            const own = clip.Scale{ .left = k.left + x.from * k.per, .per = k.per };
            const area = Area{ .x = points(left), .y = r.y + View.title + 1, .w = points(right + 1) - points(left), .h = r.h - View.title - 2 };
            clip.paint(g, &c, &take, area, own, s.engine.speed(), .{ .to = @intFromFloat(long), .limit = x.last, .alone = true }, style.red);
        }
        const wide = points(right) - points(left) - 6;
        if (wide > 24) g.text(.small, points(left) + 4, r.y + 1 + if (low) @divTrunc(r.h - View.title, 2) else @as(i32, 0), style.bright, style.fit("● recording", style.small(wide)));
    }
}

/// What is marked: a part of the song, or a place.
fn drawRange(ui: *Ui, s: *const Session, f: Area) void {
    const g = &ui.screen;
    const t = &ui.timeline;
    // Where the loop begins and ends.
    if (s.time.loop.on) for ([_]i64{ s.time.loop.from, s.time.loop.to }) |tick| {
        const x = line(ui, tick);
        const top = View.rowOf(ui, s, 0).y;
        if (x >= f.x * 2 and x < (f.x + f.w) * 2) g.fine(x, top * 2, 2, (View.free(ui, s).y - top) * 2, Screen.mix(style.panel, style.cv, 3, 8));
    };
    const n = View.tracks(s);
    const first = View.rowOf(ui, s, @min(t.range.first, n - 1));
    const last = View.rowOf(ui, s, @min(t.range.last, n - 1));
    const x = line(ui, t.range.from);
    if (t.range.long() == 0) return g.fine(x, first.y * 2, 2, (last.y + last.h - first.y) * 2, style.bright);
    const left = std.math.clamp(points(x), f.x, f.x + f.w);
    const right = std.math.clamp(points(line(ui, t.range.to)), f.x, f.x + f.w);
    g.tint(left, first.y, right - left, last.y + last.h - first.y, style.bright, 46);
    if (left > f.x) g.rect(left, first.y, 1, last.y + last.h - first.y, style.bright);
    if (right < f.x + f.w) g.rect(right - 1, first.y, 1, last.y + last.h - first.y, style.bright);
}
/// What the mouse holds, where it would go.
fn drawHeld(ui: *Ui, s: *const Session) void {
    if (ui.drag != .timeline or ui.drag.timeline.how != .move or !ui.drag.timeline.moved) return;
    const g = &ui.screen;
    const h = &ui.drag.timeline;
    const to = View.goalOf(ui, s, h);
    const color: u32 = if (to.fits) style.bright else style.red;
    const last = @min(h.base.last, View.tracks(s) - 1);
    // Of a folded group, all of it at once.
    var done: ?usize = null;
    for (h.base.first..last + 1, to.first..) |a, b| {
        const r = View.rowOf(ui, s, b);
        if (View.several(s, Groups.shown(s, b))) {
            const k = Groups.shown(s, b);
            if (done == k) continue;
            done = k;
            var pieces = Groups.Pieces.of(s, Groups.shown(s, a));
            if (Groups.folded(s, k)) while (pieces.step()) |x| drawShade(ui, s, h, to.at, x, r, grid.colorAt(s, k), color);
            continue;
        }
        for (s.strips.items[a].line.items) |*x| drawShade(ui, s, h, to.at, .{ x.at, x.end() }, r, grid.colorAt(s, a), color);
    }
    // Where that is, and that it is a copy.
    var buf: [40]u8 = undefined;
    var little: [24]u8 = undefined;
    const says = style.print(&buf, "{s}{s}", .{ if (ui.twin) "copy to " else "", position(s, to.at, &little) });
    const w = Screen.measure(.small, says, 0) + 10;
    const f = View.shape(ui).field;
    const x = std.math.clamp(points(line(ui, to.at)), f.x, f.x + f.w - w);
    const y = @max(f.y, View.rowOf(ui, s, to.first).y - 15);
    g.rect(x, y, w, 15, style.raised);
    g.frame(x, y, w, 15, color);
    g.text(.small, x + 5, y + 1, style.bright, says);
}
/// Where a part of what the mouse holds would be.
fn drawShade(ui: *Ui, _: *const Session, h: *const View.Grip, at: i64, x: [2]i64, r: Area, color: u32, edge: u32) void {
    const from = @max(x[0], h.base.from);
    const till = @min(x[1], h.base.to);
    if (from >= till) return;
    const left = std.math.clamp(points(line(ui, at + from - h.base.from)), r.x, r.x + r.w);
    const right = std.math.clamp(points(line(ui, at + till - h.base.from)), r.x, r.x + r.w);
    if (right <= left) return;
    ui.screen.tint(left, r.y, right - left, r.h, color, 110);
    ui.screen.frame(left, r.y, @max(2, right - left), r.h, edge);
}
/// Bars, beats and sixteenths, as many as it takes.
pub fn position(s: *const Session, tick: i64, buf: *[24]u8) []const u8 {
    const at = @max(0, tick);
    const b = s.time.meters.at(at);
    const beats = b.beat(at);
    const rest = @divFloor(@mod(at - b.start, b.unit()), Track.ticks_per_step);
    if (rest > 0) return style.print(buf, "{d}.{d}.{d}", .{ b.number + 1, beats + 1, rest + 1 });
    return if (beats > 0) style.print(buf, "{d}.{d}", .{ b.number + 1, beats + 1 }) else style.print(buf, "{d}", .{b.number + 1});
}
/// Where the song is.
/// While bars are counted, it comes from as far away.
fn drawHead(ui: *Ui, s: *const Session, f: Area, all: bool) void {
    const comes = Timeline.counted(s);
    const now = s.engine.place() orelse @as(f64, @floatFromInt(comes orelse return));
    const x = View.scale(ui).x(now);
    if (x < f.x * 2 - 2 or x >= (f.x + f.w) * 2) return;
    const color: u32 = if (s.chronicle.state == .writes or s.recording()) style.red else if (all) style.bright else style.teal;
    ui.screen.fine(x, f.y * 2, 3, f.h * 2, if (comes != null) Screen.mix(style.back, color, 1, 2) else color);
}

/// The head of a track: its name, whether it is heard, how loud it is, and whether
/// the grid has it.
fn drawTitle(ui: *Ui, s: *const Session, i: usize, row: Area) void {
    const g = &ui.screen;
    const n = s.strips.items.len;
    const x = View.shape(ui).heads.x;
    const w = View.heads - 2;
    const r = Area{ .x = x, .y = row.y, .w = w, .h = row.h };
    const color = grid.colorAt(s, i);
    const chosen = if (ui.master) i == n else i < n and ui.picked(s) & Session.bit(i) != 0;
    // The color of a group goes down along its tracks.
    const over = if (i < n) Groups.over(s, i) else null;
    const holds = i < n and Groups.holds(s, i);
    const in: i32 = if (over != null) 7 else 0;
    g.rect(r.x, r.y, r.w, r.h, if (chosen) Screen.mix(style.panel, color, 3, 8) else style.panel);
    if (over) |k| {
        g.rect(r.x, r.y - View.gap, 4, r.h + View.gap, grid.colorAt(s, k));
        g.rect(r.x + 4, r.y, 3, r.h, style.deep);
    }
    g.rect(r.x + in, r.y, 4, r.h, color);
    ui.hit(r.x, r.y, r.w, r.h, .{ .header = i });
    const m = if (i < n) s.strips.items[i].channel else s.out;
    var buf: [Label.room + 8]u8 = undefined;
    const naming = ui.typing == .track and ui.typing.track == i;
    const name = if (i == n) "Master" else if (naming) style.print(&buf, "{s}_", .{ui.text.text()}) else s.title(i, &buf);
    const ink = if (chosen) style.bright else color;
    // In a low row everything stands side by side.
    const two = r.h >= 46;
    const back = i < n and !Timeline.returns(s) and Groups.astray(s, i);
    const top = if (two) r.y + 6 else r.y + @divTrunc(r.h - 14, 2);
    const at_name = in + if (holds) @as(i32, 13) else 0;
    g.text(.body, r.x + 11 + at_name, top, ink, style.fit(name, style.body((if (two) r.w - (if (back) @as(i32, 46) else 18) else 58) - at_name)));
    if (holds) {
        style.arrow(g, r.x + 14, top + 7, !Groups.folded(s, i), ink);
        ui.hit(r.x, r.y, 24, if (two) 24 else r.h, .{ .fold_track = i });
    }
    if (i < n and Groups.below(s, i) != null) Ui.Ice.flake(g, r.x + r.w - if (back and two) @as(i32, 42) else 11, top + 7, if (chosen) style.bright else style.cv);
    if (back) ui.small(r.x + (if (two) r.w - 32 else 72), if (two) r.y + 5 else r.y + @divTrunc(r.h - 16, 2), if (two) 26 else 16, 16, "←", style.cv, true, .{ .timeline = .{ .back = i } });
    const y = if (two) r.y + 27 else r.y + @divTrunc(r.h - 18, 2);
    if (i < n) {
        const strip = &s.strips.items[i];
        const at = if (two) r.x + 11 + in else r.x + 92;
        const on = m.nearest(2) == 0;
        const label = if (strip.sort() == .back) style.print(&buf, "{c}", .{'A' + strip.send}) else style.print(&buf, "{d}", .{s.nth(i)});
        ui.small(at, y, 22, 18, label, color, on, .{ .choice = .{ .setting = .{ .id = m.id, .index = 2 }, .by = 1 } });
        ui.small(at + 25, y, 20, 18, "S", style.audio, m.get(3) == 1, .{ .choice = .{ .setting = .{ .id = m.id, .index = 3 }, .by = 1 } });
        if (two and strip.sort() == .audio) ui.small(at + 48, y, 20, 18, "●", style.red, strip.armed, .{ .arm = i });
        if (two and strip.sort() == .midi) ui.small(at + 48, y, 20, 18, "●", style.red, i == s.open.strip or strip.source.from != .open, .{ .header = i });
    }
    drawLevel(ui, s, m, if (two) r.x + 83 + in else if (i < n) r.x + 142 else r.x + 92, y, if (two) r.w - 90 - in else if (i < n) 24 else 74, 18);
    if (i < n and View.grows(s, i)) ui.hit(r.x, r.y + r.h - 3, r.w, 3 + View.gap, .{ .timeline = .tall });
}
/// Shows how loud a track is, and turns it.
fn drawLevel(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    const what = Ui.Setting{ .id = m.id, .index = 0 };
    const share = m.shareAt(0, m.heard(0));
    g.rect(x, y, w, h, style.back);
    g.rect(x, y, @intFromFloat(@as(f32, @floatFromInt(w)) * share), h, style.edge);
    // As in the mixer, twenty decibels take a third of the way.
    const loud: f32 = @as(f32, @bitCast(m.level.load(.monotonic)));
    const lit: i32 = @intFromFloat(@min(1, @sqrt(@max(0, loud) / 1.25)) * @as(f32, @floatFromInt(w)));
    g.rect(x, y + h - 4, lit, 4, if (loud > 0.98) style.red else style.teal);
    var buf: [16]u8 = undefined;
    if (w > 40) g.center(.small, x + @divTrunc(w, 2), y + 7, if (ui.turns(what)) style.bright else style.dim, style.decibels(m.nearest(0), &buf), 0);
    panel.dot(ui, s, m, 0, x + w - 4, y + 4);
    ui.hit(x, y, w, h, .{ .knob = what });
}
fn drawAdders(ui: *Ui, s: *const Session, heads: Area) void {
    const a = View.free(ui, s);
    const at = Area{ .x = heads.x, .y = a.y, .w = View.heads - 2, .h = a.h };
    if (at.cut(heads) == null) return;
    ui.hit(at.x, at.y, at.w, at.h, .fresh);
    const y = at.y + 6;
    ui.small(at.x + 4, y, 80, 21, "+ MIDI", style.teal, false, .{ .add_track = .midi });
    ui.small(at.x + 88, y, 80, 21, "+ AUDIO", style.audio, false, .{ .add_track = .audio });
    ui.small(at.x + 4, y + 25, 80, 21, "+ GROUP", style.bright, false, .{ .add_track = .group });
    ui.small(at.x + 88, y + 25, 80, 21, "+ RETURN", style.dim, false, .{ .add_track = .back });
}

fn drawRuler(ui: *Ui, s: *const Session, r: Area) void {
    const g = &ui.screen;
    const t = &ui.timeline;
    const k = View.scale(ui);
    var buf: [40]u8 = undefined;
    var little: [24]u8 = undefined;
    g.rect(r.x, r.y, r.w, r.h, style.panel);
    ui.within(r);
    const line_y = r.y + View.flags;
    const numbers = line_y + View.brace;
    ui.hit(r.x, r.y, r.w, View.flags, .{ .timeline = .marks });
    ui.hit(r.x, line_y, r.w, View.brace, .{ .timeline = .band });
    ui.hit(r.x, numbers, r.w, View.digits, .{ .timeline = .ruler });
    g.rect(r.x, line_y, r.w, View.brace, style.deep);
    // What is played round and round.
    const l = &s.time.loop;
    const from = points(line(ui, l.from));
    const wide = @max(3, points(line(ui, l.to)) - from);
    const color: u32 = if (!l.on) style.off else if (s.time.punch) style.red else style.cv;
    g.rect(from, line_y + 1, wide, View.brace - 2, Screen.mix(style.panel, color, if (l.on) 6 else 4, 8));
    ui.hit(from, line_y, wide, View.brace, .{ .timeline = .loop });
    for ([_]i32{ from, from + wide - 4 }, [_]View.Press{ .loop_first, .loop_last }) |x, what| {
        g.rect(x, line_y, 4, View.brace, color);
        if (wide >= 16) ui.hit(x - 2, line_y, 8, View.brace, .{ .timeline = what });
    }
    // The numbers stay a few letters apart.
    var by: i64 = View.lineStep(ui);
    while (@as(f64, @floatFromInt(by)) * k.per < 84) by *= if (by == beat) 4 else 2;
    var at = s.time.meters.grid(@intFromFloat(@max(0, k.tickAt(r.x))), by)[0];
    const last = k.tickAt(r.x + r.w);
    var until: i32 = -1000;
    while (@as(f64, @floatFromInt(at)) < last) : (at = s.time.meters.grid(at, by)[1]) {
        const x = line(ui, at);
        const b = s.time.meters.at(at);
        const change = s.time.meters.has(at);
        g.fine(x, numbers * 2 + 4, 1, View.digits * 2 - 4, if (change) style.teal else style.dim);
        if (points(x) < until and !change) continue;
        var label: [48]u8 = undefined;
        const m = Timeline.Meter.choices[b.meter];
        const name = if (change) style.print(&label, "{d}  {d}/{d}", .{ b.number + 1, m.beats, m.unit }) else position(s, at, &little);
        const label_width = Screen.measure(.small, name, 0) + 7;
        if (change) g.rect(points(x) + 1, numbers, label_width - 1, View.digits, style.deep);
        g.text(.small, points(x) + 3, numbers + 1, if (change) style.teal else if (b.start == at) style.bright else style.dim, name);
        until = points(x) + label_width;
    }
    // Where Play begins, below the numbers.
    const start = line(ui, s.time.start);
    for (0..10) |i| {
        const down: i32 = @intCast(i);
        g.fine(start, (numbers + View.digits) * 2 - 12 + down, 2 + 2 * (if (down < 5) down else 9 - down), 1, style.teal);
    }
    drawPaces(ui, s, .{ .x = r.x, .y = numbers + View.digits, .w = r.w, .h = View.paces });
    // Places that have a name.
    for (s.time.marks.items, 0..) |*m, n| {
        const x = points(line(ui, m.at));
        const naming = ui.typing == .mark and ui.typing.mark == n;
        var number: [8]u8 = undefined;
        const name = if (naming) style.print(&buf, "{s}_", .{ui.text.text()}) else Timeline.markName(s, n, &number);
        const next = if (n + 1 < s.time.marks.items.len) points(line(ui, s.time.marks.items[n + 1].at)) else r.x + r.w + 400;
        const w = @min(Screen.measure(.small, name, 0) + 8, @max(6, next - x - 1));
        if (x >= r.x + r.w or x + w < r.x) continue;
        const chosen = t.flagged == n and ui.focus == .timeline;
        g.rect(x, r.y + 1, w, View.flags - 2, if (chosen) style.bright else style.raised);
        g.rect(x, r.y + 1, 1, r.h - 1, if (chosen) style.bright else style.dim);
        g.text(.small, x + 4, r.y, if (chosen) style.back else style.bright, style.fit(name, style.small(w - 5)));
        ui.hit(x - 2, r.y, w + 2, View.flags, .{ .timeline = .{ .mark = n } });
    }
    drawHead(ui, s, .{ .x = r.x, .y = numbers, .w = r.w, .h = r.y + r.h - numbers }, false);
    ui.whole();
    g.rect(r.x, r.y + r.h - 1, r.w, 1, style.edge);
}
/// Modest accelerations are easy to miss over the full 40–240 BPM scale.
/// Use the range of the whole song so that scrolling leaves the heights alone.
const PaceScale = struct {
    low: f64,
    span: f64,

    fn of(s: *const Session) PaceScale {
        var low = Timeline.tempoOf(s, 0);
        var high = low;
        var ramps = false;
        for (s.time.tempos.items, 1..) |point, n| {
            const bpm = Timeline.tempoOf(s, n);
            low = @min(low, bpm);
            high = @max(high, bpm);
            ramps = ramps or point.ramp;
        }
        if (!ramps) return .{ .low = Session.slowest, .span = Session.fastest - Session.slowest };
        const span = @max(high - low, 32);
        return .{ .low = (low + high - span) / 2, .span = span };
    }
    fn height(scale: PaceScale, bpm: f64) i32 {
        return 4 + @as(i32, @intFromFloat((bpm - scale.low) / scale.span * (View.paces * 2 - 10)));
    }
};
/// Fill only as many strips as the ramp is tall. Use the actual endpoints,
/// even when the beginning or end of the segment is outside the window.
fn paceBand(g: *Screen, bottom: i32, x: i32, next: i32, a: i32, b: i32, color: u32) void {
    const shade = Screen.mix(style.deep, color, 2, 8);
    const edge = Screen.mix(style.deep, color, 5, 8);
    const low = @min(a, b);
    g.fine(x, bottom - low, next - x, low, shade);
    if (a == b) return g.fine(x, bottom - a, next - x, 2, edge);
    const rise = @max(a, b) - low;
    var row: i32 = 0;
    while (row < rise) : (row += 1) {
        const width = @divTrunc((next - x) * (2 * (rise - row) - 1), 2 * rise);
        g.fine(if (a < b) next - width else x, bottom - low - row - 1, width, 1, shade);
    }
    g.line(@floatFromInt(x), @floatFromInt(bottom - a + 1), @floatFromInt(next), @floatFromInt(bottom - b + 1), 2, edge);
}
/// How fast the song goes: the higher the faster, with the number where it begins.
fn drawPaces(ui: *Ui, s: *const Session, r: Area) void {
    const g = &ui.screen;
    const led = s.engine.follow.load(.monotonic) or s.engine.synq.on();
    ui.hit(r.x, r.y, r.w, r.h, .{ .timeline = .paces });
    g.rect(r.x, r.y, r.w, r.h, style.deep);
    const all = s.time.tempos.items;
    const scale = PaceScale.of(s);
    for (0..all.len + 1) |n| {
        const bpm = Timeline.tempoOf(s, n);
        const x = if (n == 0) line(ui, 0) else line(ui, all[n - 1].at);
        const next = if (n < all.len) line(ui, all[n].at) else (r.x + r.w) * 2;
        const from = @max(x, r.x * 2);
        if (next <= from or from >= (r.x + r.w) * 2) continue;
        const chosen = ui.timeline.paced == n and ui.focus == .timeline;
        const ramp = n < all.len and all[n].ramp;
        const high = scale.height(bpm);
        const color: u32 = if (led) style.off else if (chosen) style.bright else style.cv;
        paceBand(g, (r.y + r.h) * 2, x, next, high, if (ramp) scale.height(Timeline.tempoOf(s, n + 1)) else high, color);
        if (n > 0 and x >= r.x * 2) g.fine(x, r.y * 2, 2, r.h * 2, color);
        var digits: [16]u8 = undefined;
        var buf: [40]u8 = undefined;
        const typing = ui.typing == .tempo and ui.typing.tempo == n;
        const says = if (typing) style.print(&buf, "{s}_", .{ui.text.text()}) else Ui.tempoName(bpm, &digits);
        const left = points(from) + 4;
        const wide = Screen.measure(.small, says, 0);
        const free = points(next) - left;
        if (typing) g.rect(left - 2, r.y + 1, wide + 4, r.h - 2, style.raised);
        if (typing or wide <= free) g.text(.small, left, r.y + 2, if (led) style.dim else style.bright, says);
        ui.hit(points(from) - 2, r.y, @max(6, @min(wide, free) + 8), r.h, .{ .timeline = .{ .pace = n } });
        // Leave both the number and part of the lane free for dragging and
        // double-clicking. Shift+P also works at close-spaced tempo points.
        if (n < all.len and points(next) <= r.x + r.w and free >= wide + 52) {
            ui.small(points(next) - 37, r.y + 1, 34, r.h - 2, if (ramp) "RAMP" else "STEP", if (led or !ramp) style.dim else style.cv, ramp, .{ .timeline = .{ .ramp = n + 1 } });
        }
    }
}
fn drawCorner(ui: *Ui, s: *const Session, a: Area) void {
    const g = &ui.screen;
    g.rect(a.x, a.y, a.w, a.h, style.panel);
    g.rect(a.x, a.y + a.h - 1, a.w, 1, style.edge);
    ui.small(a.x + 4, a.y + 3, 44, 17, "LOOP", style.cv, s.time.loop.on, .{ .timeline = .looping });
    ui.small(a.x + 51, a.y + 3, 52, 17, "PUNCH", style.red, s.time.punch, .{ .timeline = .punch });
    ui.small(a.x + 106, a.y + 3, 60, 17, "FOLLOW", style.teal, ui.timeline.follow, .{ .timeline = .follow });
    ui.small(a.x + 4, a.y + 22, 20, 17, "←", style.dim, false, .{ .timeline = .{ .walk = -1 } });
    ui.small(a.x + 27, a.y + 22, 20, 17, "→", style.dim, false, .{ .timeline = .{ .walk = 1 } });
    ui.small(a.x + 51, a.y + 22, 52, 17, "+ MARK", style.dim, false, .{ .timeline = .add_mark });
    ui.small(a.x + 106, a.y + 22, 60, 17, View.stepName(ui), style.dim, false, .{ .timeline = .step });
    ui.small(a.x + 4, a.y + 41, 68, 16, "+ TEMPO", style.dim, false, .{ .timeline = .add_tempo });
    const b = s.time.meters.at(Timeline.place(s));
    const m = Timeline.Meter.choices[b.meter];
    var name: [24]u8 = undefined;
    ui.small(a.x + 75, a.y + 41, 67, 16, style.print(&name, "Y  {d}/{d}", .{ m.beats, m.unit }), style.teal, s.time.meters.has(b.start), .{ .timeline = .meter });
    ui.small(a.x + 145, a.y + 41, 21, 16, "-", style.dim, false, .{ .timeline = .clear_meter });
}
/// Which part of the song is in sight, below everything else.
fn drawSight(ui: *Ui, s: *const Session, f: Area) void {
    const g = &ui.screen;
    const k = View.scale(ui);
    const whole = @max(@as(f64, @floatFromInt(Timeline.end(s))), k.tickAt(f.x + f.w), 1);
    const wide: f64 = @floatFromInt(f.w);
    const y = f.y + f.h + 1;
    const from: i32 = @intFromFloat(@max(0, k.tickAt(f.x)) / whole * wide);
    const to: i32 = @intFromFloat(k.tickAt(f.x + f.w) / whole * wide);
    if (to - from < f.w - 1) g.rect(f.x + from, y, @max(12, to - from), 3, style.edge);
}
