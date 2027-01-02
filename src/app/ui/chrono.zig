//! Chrono shows one part per MIDI track in a scene, or all four lanes of a
//! single clip. Both grids read and edit the same underlying pattern.
const std = @import("std");
const engine = @import("clip");
const Pattern = engine.Pattern;
const Generator = @FieldType(Pattern, "generator");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Screen = @import("../screen.zig");
const Track = @import("../../rack/track.zig");
const Drum = @import("../../rack/drum.zig");
const Pads = @import("push_drums.zig");
const Label = @import("../../rack/label.zig");
const Clip = Track.Clip;
const style = @import("style.zig");
const Tracker = @import("tracker.zig");
const grid = @import("grid.zig");
const Chrono = @This();

const columns = 16;
const kit = Track.drum_lane;
const pad_defaults = [_]u7{ 36, 38, 42 };
const primary = [Track.lanes]Generator.Kind{ .melody, .bass, .chords, .rhythm };
const names = [Track.lanes][]const u8{ "MELODY", "BASS", "CHORDS", "DRUMS" };
const Field = enum { pitch, velocity, gate, chance, repeats };
const catalog_size = 16;
const Scope = enum { song, row };
pub const Source = struct {
    lane: u2,
    kind: Generator.Kind,
    strip: ?usize = null,

    fn current(src: Source, c: *const Clip) ?u8 {
        const g = &c.pattern.generator;
        return switch (src.kind) {
            .melody => g.lanes[src.lane].melody,
            .bass => g.lanes[src.lane].bass,
            .chords => g.progression,
            .formula => g.formula,
            .rhythm => g.lanes[src.lane].rhythm,
            .groove => g.lanes[src.lane].groove,
            else => null,
        };
    }

    fn valid(src: Source, rhythm: bool) bool {
        if (rhythm and src.lane != kit) return false;
        return src.kind == primary[src.lane] or src.kind == .rhythm or src.kind == .groove or
            (src.kind == .formula and src.lane == 2);
    }

    fn use(src: Source, c: *Clip, index: ?u8) bool {
        if (index) |i| if (i >= Generator.count(src.kind)) return false;
        if (src.current(c) == index) return false;
        return Generator.change(&c.pattern, c.settings, if (index) |i|
            .{ .apply = .{ .kind = src.kind, .lane = src.lane, .index = i } }
        else
            .{ .clear = .{ .kind = src.kind, .lane = src.lane } });
    }

    fn next(src: Source, c: *Clip, by: i8) bool {
        // Zero is the style's own part. Each library follows in catalog order.
        const n: i32 = @intCast(Generator.count(src.kind));
        const now: i32 = if (src.current(c)) |i| @as(i32, i) + 1 else 0;
        const pick = @mod(now + by, n + 1);
        return src.use(c, if (pick > 0) @intCast(pick - 1) else null);
    }
};

pub const Press = union(enum) {
    overview: bool,
    track: usize,
    make: usize,
    enable: usize,
    scope: Scope,
    assign: ?Session.LaneRole,
    clip_role: u2,
    scroll: i8,
    group_page: i8,
    create,
    follow,
    page: i8,
    lane: u2,
    step: u8,
    cell: struct { lane: u2, step: u8, strip: ?usize = null },
    pad: struct { row: u2, by: i8 },
    hit: struct { row: u2, step: u8 },
    select,
    voice,
    adjust: struct { field: Field, by: i8 },
    lock,
    reset,
    reset_lane,
    change: struct { source: Source, by: i8 },
    catalog: Source,
    browse: i8,
    use: ?u8,
    close,
};

// Keep selection independent of the live keyboard's input lane.
overview: bool = false,
scope: Scope = .song,
top: usize = 0,
visible: usize = 0,
seen: ?usize = null,
group_page: u8 = 0,
id: u32 = 0,
lane: u2 = 0,
resolved: ?u2 = null,
step: u8 = 0,
voice: u8 = 0,
page: u8 = 0,
// Origin of the displayed pattern cycle in sequencer steps and song ticks.
index: i64 = 0,
tick: i64 = 0,
follow: bool = false,
select: bool = false,
catalog: ?Source = null,
first: usize = 0,
// Each of these rows is a view onto one MIDI key of the same drum lane.
pads: [pad_defaults.len]u7 = pad_defaults,

fn span(c: *const Clip) u8 {
    return @intCast(@min(c.steps, c.settings.steps()));
}

fn focus(v: *Chrono, lane: u2, step: u8) void {
    v.lane = lane;
    v.step = step;
    v.voice = 0;
}

/// A live drum key or a muted melodic lane does not turn a mixed rack into
/// a kit. Use the actual destination and explicit song/row part assignment.
pub fn rhythmOnly(s: *const Session, i: usize) bool {
    if (i >= s.strips.items.len or s.strips.items[i].sort() != .midi) return false;
    if (!s.time.front) return s.clipRole(i, s.open.scene) == .drums;
    return s.unheard(i) == ~(@as(u4, 1) << kit);
}

pub fn permitsLane(s: *const Session, lane: usize) bool {
    return lane < Track.lanes and (lane == kit or !rhythmOnly(s, s.open.strip));
}

pub fn rhythmView(ui: *const Ui, s: *const Session) bool {
    return !ui.chrono.overview and ui.row.view.lens == .steps and rhythmOnly(s, s.open.strip);
}

pub fn single(s: *const Session) ?u2 {
    if (s.time.front or s.instrumentType(s.open.strip) == .mixed) return null;
    return s.clipRole(s.open.strip, s.open.scene).lane();
}
pub fn roleName(s: *const Session, l: u2) []const u8 {
    return if (l == 0 and s.instrumentType(s.open.strip) == .mono) "LEAD" else names[l];
}
pub fn nextRole(s: *const Session, l: u2) u2 {
    const profile = s.instrumentType(s.open.strip);
    var next = l +% 1;
    while (!profile.accepts(next)) next +%= 1;
    return next;
}
fn part(s: *const Session, i: usize) u2 {
    if (rhythmOnly(s, i)) return kit;
    return s.roleFor(i, s.open.scene).lane() orelse 0;
}

fn eligible(s: *const Session, i: usize) bool {
    return i < s.strips.items.len and s.strips.items[i].sort() == .midi and !Session.Groups.hidden(s, i);
}

fn sync(v: *Chrono, s: *const Session) void {
    const id = if (s.slot()) |own| own.clip.id else 0;
    const resolved = if (!v.overview) single(s) else null;
    if (v.resolved != resolved) {
        v.resolved = resolved;
        v.catalog = null;
        if (resolved) |lane| v.focus(lane, v.step);
    }
    if (v.id == id) {
        // Routing and role can change without replacing a clip.
        if (rhythmOnly(s, s.open.strip)) {
            if (v.lane != kit) v.focus(kit, v.step);
            if (v.catalog) |src| if (!src.valid(true)) {
                v.catalog = null;
            };
        }
        return;
    }
    v.id = id;
    v.page = 0;
    v.catalog = null;
    v.pads = pad_defaults;
    v.focus(resolved orelse if (id != 0) part(s, s.open.strip) else 0, 0);
}

/// A scene can have different clip lengths, pattern cycles and launch
/// offsets. Read each track's playhead before drawing or editing its steps.
fn cycle(v: *Chrono, s: *const Session, i: usize, c: *const Clip) ?u8 {
    v.tick = 0;
    v.index = 0;
    const id, const start = s.strips.items[i].current();
    if (id != c.id) return null;
    const now = s.engine.where() orelse return null;
    const at = @max(0, now - @as(f64, @floatFromInt(start)));
    const k: i64 = @intFromFloat(@floor(at / Track.ticks_per_step));
    const index = c.place(k).index;
    const play: u8 = @intCast(@mod(index, c.settings.steps()));
    v.index = index - play;
    v.tick = start + (k - play) * Track.ticks_per_step;
    return play;
}

const Tracks = struct {
    items: [Session.max_strips]usize = undefined,
    count: usize = 0,
    selected: ?usize = null,
    steps: u8 = columns,

    fn list(s: *const Session) Tracks {
        var result = Tracks{};
        for (s.strips.items, 0..) |*track, i| {
            if (!eligible(s, i)) continue;
            if (i == s.open.strip) result.selected = result.count;
            result.items[result.count] = i;
            result.count += 1;
            if (track.clips[s.open.scene]) |slot| result.steps = @max(result.steps, span(&slot.body.notes.clip));
        }
        return result;
    }
};

pub fn wheel(ui: *Ui, s: *const Session, dy: i32) void {
    const v = &ui.chrono;
    if (!v.overview or v.catalog != null or s.time.front) return;
    const last = Tracks.list(s).count -| v.visible;
    v.top = @intCast(std.math.clamp(@as(i64, @intCast(v.top)) + dy, 0, @as(i64, @intCast(last))));
}

fn cellAt(v: *const Chrono, c: *const Clip, lane: u2, step: u8) Pattern.Cell {
    const settings = c.atTick(v.tick + @as(i64, step) * Track.ticks_per_step);
    return c.pattern.cell(settings, c.pattern.at(settings, lane, v.index + step));
}

fn edit(c: *Clip, v: *const Chrono, prop: Pattern.Property, by: i16) bool {
    if (v.step >= span(c)) return false;
    const settings = c.atTick(v.tick + @as(i64, v.step) * Track.ticks_per_step);
    const t = c.pattern.at(settings, v.lane, v.index + v.step);
    const before = c.pattern.cells[v.lane][t.step];
    c.pattern.edit(settings, t, prop, by, v.voice);
    return !std.meta.eql(before, c.pattern.cells[v.lane][t.step]);
}

fn resetLane(c: *Clip, lane: u2) bool {
    var changed = false;
    for (&c.pattern.cells[lane]) |*cell| {
        if (!cell.manual or cell.locked) continue;
        cell.* = .{};
        changed = true;
    }
    return changed;
}

fn voiceOf(cell: Pattern.Cell, pitch: u7) ?u8 {
    for (0..cell.count) |i| if (cell.pitch(i) == pitch) return @intCast(i);
    return null;
}

fn hitPad(ui: *Ui, c: *Clip, row: u2, step: u8) bool {
    const v = &ui.chrono;
    if (row >= v.pads.len or step >= span(c)) return false;
    const pitch = v.pads[row];
    const settings = c.atTick(v.tick + @as(i64, step) * Track.ticks_per_step);
    const t = c.pattern.at(settings, kit, v.index + step);
    const cell = c.pattern.cell(settings, t);
    const found = voiceOf(cell, pitch);
    v.focus(kit, step);
    if (found) |voice| v.voice = voice;
    if (v.select or cell.locked) return false;
    if (found != null) {
        c.pattern.note(settings, t, .{ .remove = pitch });
        v.voice = 0;
    } else {
        // Pattern.note normally replaces the nearest pitch in a full cell.
        // A pad press must never steal an unrelated hit.
        if (cell.count >= c.pattern.polyphony(kit)) {
            ui.status = "This step holds three hits. Remove one before adding a fourth.";
            return false;
        }
        c.pattern.note(settings, t, .{ .add = .{ .pitch = pitch, .velocity = 100, .gate = cell.gate } });
        v.voice = cell.count;
    }
    return true;
}

fn allows(v: *const Chrono, p: Press, rhythm: bool) bool {
    return switch (p) {
        .catalog => |src| src.valid(rhythm),
        .change => |change| change.source.valid(rhythm),
        .browse, .use => if (v.catalog) |src| src.valid(rhythm) else false,
        .lane => |lane| !rhythm or lane == kit,
        .cell => |key| !rhythm or key.lane == kit,
        .assign => |role| !rhythm or role == null or role == .auto or role == .drums,
        .adjust => |a| !rhythm or (v.lane == kit and a.field != .pitch),
        .lock, .reset, .reset_lane, .voice => !rhythm or v.lane == kit,
        .pad, .hit => rhythm and !v.overview,
        else => true,
    };
}

pub fn press(ui: *Ui, s: *Session, p: Press, twice: bool) void {
    const v = &ui.chrono;
    if (s.time.front) return;
    // Targets in the scene grid carry their strip. Select the target before
    // invoking the same edit, publication and history path as the clip view.
    const target: ?usize = switch (p) {
        .track, .make, .enable => |i| i,
        .cell => |key| key.strip,
        .change => |change| change.source.strip,
        .catalog => |src| src.strip,
        else => null,
    };
    if (p == .clip_role) {
        if ((ui.tab == .chrono and v.overview) or !eligible(s, s.open.strip) or !s.instrumentType(s.open.strip).accepts(p.clip_role)) return;
        s.setRole(s.open.strip, s.open.scene, .of(p.clip_role));
        s.pickLane(p.clip_role);
        v.catalog = null;
        v.focus(p.clip_role, v.step);
        return;
    }
    if (!v.overview) if (single(s)) |l| {
        const requested: ?u2 = switch (p) {
            .lane => |a| a,
            .cell => |a| a.lane,
            .change => |a| a.source.lane,
            .catalog => |a| a.lane,
            else => null,
        };
        if (requested != null and requested.? != l) return;
    };
    // Check the target before a stale overview click can select another track.
    if (!v.allows(p, rhythmOnly(s, target orelse s.open.strip))) return;
    if (target) |i| {
        if (!v.overview or !eligible(s, i)) return;
        if (s.open.strip != i) s.pick(i);
        v.sync(s);
        if (s.slot()) |own| _ = v.cycle(s, i, &own.clip);
    }
    switch (p) {
        .overview => |on| {
            if (ui.navigationBlocked()) return;
            v.overview = on;
            v.catalog = null;
            v.seen = null;
            if (!on and eligible(s, s.open.strip)) {
                v.lane = part(s, s.open.strip);
                v.page = v.step / columns;
            }
            return;
        },
        .track => |i| {
            v.focus(part(s, i), v.step);
            if (twice) press(ui, s, .{ .overview = false }, false);
            return;
        },
        .enable => |i| {
            const c = &(s.slot() orelse return).clip;
            const lane = part(s, i);
            if (c.sequencer and c.silent >> lane & 1 != 0) return s.toggleLane(lane);
            return s.toggleSequencer();
        },
        .select => {
            v.select = !v.select;
            return;
        },
        .scope => |scope| {
            v.scope = scope;
            return;
        },
        .assign => |role| {
            if (!eligible(s, s.open.strip) or (role == null and v.scope == .song)) return;
            s.setRole(s.open.strip, if (v.scope == .row) s.open.scene else null, role);
            v.focus(part(s, s.open.strip), v.step);
            if (v.scope == .song and s.strip().roles[s.open.scene] != null)
                ui.status = "Song part saved. This row has its own part. Choose ROW then USE SONG to follow the song.";
            return;
        },
        .scroll => |by| return wheel(ui, s, @as(i32, @intCast(v.visible)) * by),
        .group_page => |by| {
            const pages = (Tracks.list(s).steps - 1) / columns + 1;
            v.group_page = @intCast(@mod(@as(i16, v.group_page) + by, pages));
            return;
        },
        else => {},
    }
    if (p == .create or p == .make) {
        if (s.at(s.open) != null or s.strip().sort() != .midi) return;
        s.newClip(s.open) catch |err| return ui.say(err);
        s.toggleSequencer();
        return;
    }
    const c = &(s.slot() orelse return).clip;
    if (v.id != c.id) return;
    switch (p) {
        .clip_role, .create, .overview, .track, .enable, .make, .scope, .assign, .scroll, .group_page, .select => unreachable,
        .lane => |lane| return v.focus(lane, v.step),
        .step => |step| {
            if (step < span(c)) v.focus(v.lane, step);
            return;
        },
        .page => |by| {
            v.follow = false;
            const pages = (span(c) - 1) / columns + 1;
            v.page = @intCast(@mod(@as(i16, v.page) + by, pages));
            v.focus(v.lane, @min(span(c) - 1, v.page * columns + v.step % columns));
            return;
        },
        .follow => {
            v.follow = !v.follow;
            return;
        },
        .voice => {
            const cell = v.cellAt(c, v.lane, v.step);
            v.voice = (v.voice + 1) % @max(cell.count, 1);
            return;
        },
        .cell => |key| {
            if (key.step >= span(c)) return;
            v.focus(key.lane, key.step);
            if (v.select or !edit(c, v, if (twice) .reset else .toggle, 0)) return;
        },
        .pad => |a| {
            if (a.row >= v.pads.len or a.by == 0) return;
            var pitch = v.pads[a.row];
            // Keep the three rows distinct, even when wrapping at MIDI 127.
            for (0..v.pads.len) |_| {
                pitch = if (a.by > 0) pitch +% 1 else pitch -% 1;
                if (std.mem.indexOfScalar(u7, &v.pads, pitch) == null) break;
            }
            v.pads[a.row] = pitch;
            return;
        },
        .hit => |a| if (!hitPad(ui, c, a.row, a.step)) return,
        .lock => if (!edit(c, v, .lock, 0)) return,
        .reset => if (!edit(c, v, .reset, 0)) return,
        .reset_lane => if (!resetLane(c, v.lane)) return,
        .adjust => |a| {
            const cell = v.cellAt(c, v.lane, v.step);
            if (cell.count == 0 or (a.field == .chance and a.by > 0 and cell.chance == 100)) return;
            const prop: Pattern.Property = switch (a.field) {
                .pitch => .pitch,
                .velocity => .velocity,
                .gate => .gate,
                .chance => .chance,
                .repeats => .repeats,
            };
            if (!edit(c, v, prop, a.by)) return;
        },
        .change => |change| {
            v.focus(change.source.lane, v.step);
            if (!change.source.next(c, change.by)) return;
        },
        .catalog => |src| {
            v.focus(src.lane, v.step);
            v.catalog = src;
            v.first = @as(usize, src.current(c) orelse 0) / catalog_size * catalog_size;
            return;
        },
        .browse => |by| {
            const src = v.catalog orelse return;
            const pages = (Generator.count(src.kind) - 1) / catalog_size + 1;
            v.first = @intCast(@mod(@as(i32, @intCast(v.first / catalog_size)) + by, @as(i32, @intCast(pages))) * catalog_size);
            return;
        },
        .use => |index| {
            const src = v.catalog orelse return;
            v.catalog = null;
            if (!src.use(c, index)) return;
        },
        .close => {
            v.catalog = null;
            return;
        },
    }
    // Playing the sequencer never erases the clip's hand-played MIDI.
    if (!c.sequencer and p != .reset and p != .reset_lane) {
        c.sequencer = true;
        ui.status = "Chrono is on. SEQUENCER turns it off and keeps your edits.";
    }
    c.version +%= 1;
    s.commit();
}

fn button(ui: *Ui, x: i32, y: i32, w: i32, label: []const u8, color: u32, lit: bool, p: Press) void {
    ui.small(x, y, w, 22, label, color, lit, .{ .chrono = p });
}

/// The arrows audition adjacent entries. Click the name for direct access.
fn selector(ui: *Ui, c: *const Clip, x: i32, y: i32, w: i32, src: Source, fallback: []const u8) void {
    const selected = src.current(c);
    const name = if (selected) |i| Generator.entry(src.kind, i).name else fallback;
    const color = style.lanes[src.lane];
    button(ui, x, y, 23, "←", style.dim, false, .{ .change = .{ .source = src, .by = -1 } });
    button(ui, x + 26, y, w - 52, name, if (selected != null) color else style.dim, false, .{ .catalog = src });
    button(ui, x + w - 23, y, 23, "→", style.dim, false, .{ .change = .{ .source = src, .by = 1 } });
}

fn library(ui: *Ui, c: *const Clip, a: style.Area, src: Source) void {
    const g = &ui.screen;
    const x = a.x + 16;
    const y = a.y + 8;
    const right = a.x + a.w - 16;
    const first = ui.chrono.first;
    const total = Generator.count(src.kind);
    const color = style.lanes[src.lane];
    var buf: [128]u8 = undefined;
    g.text(.body, x, y + 5, color, style.print(&buf, "{s}   /   {s}    {d}–{d} of {d}", .{ names[src.lane], @tagName(src.kind), first + 1, @min(first + catalog_size, total), total }));
    button(ui, right - 337, y, 114, "USE DEFAULT", style.bright, src.current(c) == null, .{ .use = null });
    if (total > catalog_size) {
        button(ui, right - 210, y, 60, "← PREV", style.dim, false, .{ .browse = -1 });
        button(ui, right - 144, y, 60, "NEXT →", style.dim, false, .{ .browse = 1 });
    }
    button(ui, right - 70, y, 70, "CLOSE", style.bright, false, .close);
    const w = @divTrunc(right - x + 6, 4);
    const h = @min(96, @divTrunc(a.h - 44, 4));
    for (first..@min(first + catalog_size, total)) |i| {
        const item = Generator.entry(src.kind, i);
        const left = x + @as(i32, @intCast((i - first) % 4)) * w;
        const top = y + 32 + @as(i32, @intCast((i - first) / 4)) * h;
        const lit = src.current(c) == @as(u8, @intCast(i));
        const room = style.small(w - 22);
        g.rect(left, top, w - 6, h - 6, if (lit) style.raised else style.panel);
        g.frame(left, top, w - 6, h - 6, if (lit) color else style.edge);
        g.text(.small, left + 8, top + 6, color, style.fit(item.name, room));
        g.text(.small, left + 8, top + 21, style.dim, style.fit(item.category, room));
        if (h >= 64) g.text(.small, left + 8, top + h - 26, style.bright, style.fit(item.description, room));
        ui.hit(left, top, w - 6, h - 6, .{ .chrono = .{ .use = @intCast(i) } });
    }
}

fn header(ui: *Ui, s: *const Session, own: *const Session.Notes, x: i32, right: i32, y: i32) void {
    const c = &own.clip;
    const v = &ui.chrono;
    const g = &ui.screen;
    var buf: [32]u8 = undefined;
    button(ui, x, y, 68, "TRACKS", style.teal, false, .{ .overview = true });
    ui.small(x + 76, y, 23, 22, "←", style.dim, false, .{ .style = -1 });
    g.center(.small, x + 165, y + 11, style.bright, style.fit(grid.styleName(own.style, &buf), 20), 0);
    ui.small(x + 231, y, 23, 22, "→", style.dim, false, .{ .style = 1 });
    ui.small(x + 264, y, 64, 22, engine.Flavor.part_names[@backingInt(own.part)], style.dim, false, .part);
    ui.small(x + 334, y, 96, 22, style.print(&buf, "SEED {d}", .{own.seed}), style.dim, false, .seed);
    ui.small(x + 436, y, 106, 22, "SEQUENCER", style.teal, c.sequencer, .sequencer);
    const playing = grid.look(s, s.open);
    if (playing == .plays or (playing == .waits and s.engine.playing.load(.monotonic))) {
        ui.small(x + 548, y, 84, 22, "STOP CLIP", style.red, false, .{ .stop = s.open.strip });
    } else ui.small(x + 548, y, 84, 22, "PLAY CLIP", style.teal, false, .{ .launch = s.open });
    const n = span(c);
    if (n > columns) {
        button(ui, right - 236, y, 68, "FOLLOW", style.teal, v.follow, .follow);
        button(ui, right - 160, y, 24, "←", style.dim, false, .{ .page = -1 });
        button(ui, right - 24, y, 24, "→", style.dim, false, .{ .page = 1 });
    }
    const start = v.page * columns;
    g.center(.small, right - 80, y + 11, style.bright, style.print(&buf, "STEPS {d}–{d} / {d}", .{ start + 1, @min(start + columns, n), n }), 0);
}

fn tile(ui: *Ui, v: *const Chrono, strip: ?usize, c: *const Clip, a: style.Area, lane: u2, step: u8, playing: bool, muted: bool) void {
    const g = &ui.screen;
    const cell = v.cellAt(c, lane, step);
    const selected = ui.chrono.id == c.id and lane == v.lane and v.step == step;
    const color = if (muted) style.dim else style.lanes[lane];
    const base: u32 = if (step % 4 == 0) style.raised else style.panel;
    const fill = if (cell.count > 0) Screen.mix(base, color, if (muted) 1 else 2, 5) else base;
    g.rect(a.x, a.y, a.w, a.h, fill);
    if (cell.count > 0) {
        const n = if (selected) @min(cell.count - 1, v.voice) else 0;
        const vel: i32 = cell.velocity(n);
        const width = @divTrunc((a.w - 8) * vel, 127);
        var buf: [16]u8 = undefined;
        const pitch = if (lane == kit) style.print(&buf, "{d}", .{cell.pitch(n)}) else Tracker.pitchName(&buf, cell.pitch(n));
        g.center(.small, a.x + @divTrunc(a.w, 2), a.y + @divTrunc(a.h, 2), if (muted) style.dim else style.bright, pitch, 0);
        g.rect(a.x + 4, a.y + a.h - 5, @max(1, width), 2, color);
        if (cell.count > 1) g.rect(a.x + a.w - 7, a.y + 4, 3, 3, color);
    }
    if (cell.manual) g.rect(a.x + 3, a.y + 3, if (cell.locked) 9 else 4, 4, if (cell.locked) style.cv else color);
    if (selected or playing or cell.manual) g.frame(a.x, a.y, a.w, a.h, if (selected) style.bright else color);
    if (playing) g.rect(a.x, a.y, a.w, 2, style.teal);
    ui.hit(a.x, a.y, a.w, a.h, .{ .chrono = .{ .cell = .{ .strip = strip, .lane = lane, .step = step } } });
}

fn column(a: style.Area, j: usize) style.Area {
    const col: i32 = @intCast(j);
    const start = a.x + @divTrunc(a.w * col, columns);
    const end = a.x + @divTrunc(a.w * (col + 1), columns);
    const w = end - start - (if (j % 4 == 3) @as(i32, 6) else 3);
    return .{ .x = start, .y = a.y, .w = w, .h = a.h - 4 };
}

fn ruler(ui: *Ui, a: style.Area, page: u8, n: u8, play: ?u8) void {
    var buf: [16]u8 = undefined;
    for (0..columns) |j| {
        const step = page * columns + @as(u8, @intCast(j));
        if (step >= n) break;
        const box = column(a, j);
        const ink: u32 = if (play == step) style.teal else if ((!ui.chrono.overview and ui.chrono.step == step) or step % 4 == 0) style.bright else style.dim;
        ui.screen.center(.small, box.x + @divTrunc(box.w, 2), box.y - 11, ink, style.print(&buf, "{d}", .{step + 1}), 0);
        if (!ui.chrono.overview) ui.hit(box.x, box.y - 21, box.w, 20, .{ .chrono = .{ .step = step } });
    }
}

fn drawSteps(ui: *Ui, v: *const Chrono, strip: ?usize, c: *const Clip, lane: u2, play: ?u8, a: style.Area) void {
    const muted = c.silent >> lane & 1 != 0 or (strip != null and !c.sequencer);
    for (0..columns) |j| {
        const step = v.page * columns + @as(u8, @intCast(j));
        const box = column(a, j);
        if (step >= span(c)) {
            ui.screen.rect(box.x, box.y, box.w, box.h, style.deep);
            continue;
        }
        tile(ui, v, strip, c, box, lane, step, play == step, muted);
    }
}

fn assignment(ui: *Ui, s: *const Session, x: i32, y: i32) void {
    const v = &ui.chrono;
    if (!eligible(s, s.open.strip)) {
        ui.screen.text(.small, x, y + 5, style.dim, "Select a MIDI track to assign its part.");
        return;
    }
    const strip = s.strip();
    const local = strip.roles[s.open.scene];
    const role = if (v.scope == .song) strip.role else local;
    var buf: [Label.room + 8]u8 = undefined;
    ui.screen.text(.small, x, y + 5, grid.colorAt(s, s.open.strip), style.fit(s.title(s.open.strip, &buf), 21));
    button(ui, x + 138, y, 56, "SONG", style.teal, v.scope == .song, .{ .scope = .song });
    button(ui, x + 198, y, 48, "ROW", style.teal, v.scope == .row, .{ .scope = .row });
    button(ui, x + 264, y, 56, "AUTO", style.bright, role == .auto, .{ .assign = .auto });
    for (names, 0..) |name, j| {
        const choice = Session.LaneRole.of(@intCast(j));
        if (j != kit and rhythmOnly(s, s.open.strip)) continue;
        button(ui, x + 324 + @as(i32, @intCast(j)) * 68, y, 64, name, style.lanes[j], role == choice, .{ .assign = choice });
    }
    if (v.scope == .row) {
        button(ui, x + 600, y, 80, "USE SONG", style.bright, role == null, .{ .assign = null });
        ui.screen.text(.small, x + 694, y + 5, style.dim, if (local == null) "Following the song part." else "This part applies only to this row.");
    } else {
        ui.screen.text(.small, x + 610, y + 5, if (local == null) style.dim else style.cv, if (local != null) "ROW overrides the song part here." else if (role == .auto) "AUTO keeps the clip’s own lanes." else "Applies to rows without their own part.");
    }
}

fn overviewGrid(ui: *Ui, s: *const Session, a: style.Area) void {
    const v = &ui.chrono;
    const g = &ui.screen;
    const list = Tracks.list(s);
    const x = a.x + 16;
    const right = a.x + a.w - 16;
    const y = a.y + 6;
    if (list.count == 0) {
        g.text(.body, x, y + 6, style.bright, "Chrono needs a visible MIDI track.");
        ui.button(x, y + 34, 160, "ADD MIDI TRACK", style.teal, false, .{ .add_track = .midi });
        return;
    }
    // Fit the entire scene where possible, keeping a playable pad size on
    // large projects. Track navigation reveals the selection without
    // overriding deliberate scrolling while the selection stays put.
    const height = a.h - 94;
    v.visible = @min(list.count, @as(usize, @intCast(@divTrunc(height, 28))));
    const h = @min(80, @divTrunc(height, @as(i32, @intCast(v.visible))));
    if (v.seen != s.open.strip) {
        if (list.selected) |k| v.top = std.math.clamp(v.top, k + 1 -| v.visible, k);
        v.seen = s.open.strip;
    }
    v.top = @min(v.top, list.count - v.visible);
    v.group_page = @min(v.group_page, (list.steps - 1) / columns);
    var buf: [Label.room + 8]u8 = undefined;
    g.text(.small, x, y + 5, style.bright, style.print(&buf, "TRACKS {d}–{d} / {d}", .{ v.top + 1, v.top + v.visible, list.count }));
    if (v.visible < list.count) {
        button(ui, x + 138, y, 52, "PREV", style.dim, false, .{ .scroll = -1 });
        button(ui, x + 194, y, 52, "NEXT", style.dim, false, .{ .scroll = 1 });
    }
    button(ui, x + 264, y, 96, "EDIT CLIP", style.teal, false, .{ .overview = false });
    button(ui, x + 366, y, 70, "SELECT", style.bright, v.select, .select);
    g.text(.small, x + 448, y + 5, style.dim, if (v.select) "Click a step, then EDIT CLIP for its controls." else "Select a track to assign its part below.");
    if (list.steps > columns) {
        button(ui, right - 160, y, 24, "←", style.dim, false, .{ .group_page = -1 });
        button(ui, right - 24, y, 24, "→", style.dim, false, .{ .group_page = 1 });
    }
    const base = v.group_page * columns;
    g.center(.small, right - 80, y + 11, style.bright, style.print(&buf, "STEPS {d}–{d} / {d}", .{ base + 1, @min(base + columns, list.steps), list.steps }), 0);
    assignment(ui, s, x, y + 30);
    const top = y + 80;
    const left = x + std.math.clamp(@divTrunc((right - x) * 45, 100), 430, 530);
    g.rect(x, y + 58, right - x, 1, style.edge);
    g.text(.small, x + 2, top - 17, style.dim, "MIDI TRACK");
    g.text(.small, x + 138, top - 17, style.dim, "PART");
    g.text(.small, x + 235, top - 17, style.dim, "SEQ");
    g.text(.small, x + 274, top - 17, style.dim, "GENERATOR");
    ruler(ui, .{ .x = left, .y = top, .w = right - left, .h = h }, v.group_page, list.steps, null);
    for (list.items[v.top..][0..v.visible], 0..) |i, row| {
        const start = top + @as(i32, @intCast(row)) * h;
        const mid = start + @divTrunc(h - 26, 2);
        const strip = &s.strips.items[i];
        const lane = part(s, i);
        const color = style.lanes[lane];
        const source = if (strip.roles[s.open.scene] != null) "ROW" else if (strip.role == .auto) "AUTO" else "SONG";
        button(ui, x, mid, 132, s.title(i, &buf), grid.colorAt(s, i), i == s.open.strip, .{ .track = i });
        button(ui, x + 138, mid, 86, style.print(&buf, "{s} {s}", .{ source, names[lane] }), color, false, .{ .track = i });
        const slot = strip.clips[s.open.scene] orelse {
            button(ui, x + 230, mid, left - x - 240, "+ NEW CLIP", color, false, .{ .make = i });
            g.rect(left, start, right - left - 6, h - 4, style.deep);
            continue;
        };
        const own = &slot.body.notes;
        const c = &own.clip;
        const silent = c.silent >> lane & 1 != 0;
        button(ui, x + 230, mid, 38, if (!c.sequencer) "OFF" else if (silent) "MUTE" else "ON", if (silent) style.red else color, c.sequencer and !silent, .{ .enable = i });
        var title: [32]u8 = undefined;
        selector(ui, c, x + 274, mid, left - x - 284, .{ .lane = lane, .kind = primary[lane], .strip = i }, grid.styleName(own.style, &title));
        var cursor = v.*;
        cursor.page = v.group_page;
        const play = cursor.cycle(s, i, c);
        drawSteps(ui, &cursor, i, c, lane, play, .{ .x = left, .y = start, .w = right - left, .h = h });
    }
}

fn padRows(ui: *Ui, s: *const Session, c: *const Clip, x: i32, area: style.Area, play: ?u8) void {
    const v = &ui.chrono;
    const g = &ui.screen;
    const rack = Ui.notes.kitOf(s) orelse s.externalDrums(s.open.strip);
    const muted = c.silent >> kit & 1 != 0;
    const color = if (muted) style.dim else style.drums;
    var cells: [columns]Pattern.Cell = undefined;
    const first = v.page * columns;
    const visible = @min(columns, span(c) - first);
    for (cells[0..visible], 0..) |*cell, j| cell.* = v.cellAt(c, kit, first + @as(u8, @intCast(j)));
    for (v.pads, 0..) |pitch, row| {
        const index: u2 = @intCast(row);
        var line = area;
        line.y += @as(i32, @intCast(row)) * line.h;
        const mid = line.y + @divTrunc(line.h - 26, 2);
        var buf: [48]u8 = undefined;
        const label = if (rack) |m| label: {
            const pad = if (m.kind == .drums) Drum.padFor(m, pitch) else Drum.padOf(pitch);
            if (pad < Session.padCount(m)) break :label Pads.name(s, m, @intCast(pad), &buf);
            break :label "MIDI";
        } else "MIDI";
        var key: [16]u8 = undefined;
        button(ui, x, mid, 23, "-", style.dim, false, .{ .pad = .{ .row = index, .by = -1 } });
        g.center(.small, x + 59, mid + 11, color, style.print(&key, "KEY {d}", .{pitch}), 0);
        button(ui, x + 95, mid, 23, "+", style.dim, false, .{ .pad = .{ .row = index, .by = 1 } });
        g.text(.small, x + 131, mid + 5, style.bright, style.fit(label, style.small(area.x - x - 142)));
        for (0..columns) |j| {
            const box = column(line, j);
            const base: u32 = if (j % 4 == 0) style.raised else style.panel;
            g.rect(box.x, box.y, box.w, box.h, if (j < visible) base else style.deep);
            if (j >= visible) continue;
            const step = first + @as(u8, @intCast(j));
            const cell = cells[j];
            if (voiceOf(cell, pitch)) |voice| {
                const h = @max(2, @divTrunc((box.h - 6) * @as(i32, cell.velocity(voice)), 127));
                g.rect(box.x + 3, box.y + box.h - h - 3, box.w - 6, h, color);
                if (step == v.step and v.voice == voice) g.frame(box.x, box.y, box.w, box.h, style.bright);
            }
            if (cell.locked) g.rect(box.x + 2, box.y + 3, 8, 3, style.cv);
            if (play == step) g.rect(box.x, box.y, box.w, 2, style.teal);
            ui.hit(box.x, box.y, box.w, box.h, .{ .chrono = .{ .hit = .{ .row = index, .step = step } } });
        }
    }
}

fn matrix(ui: *Ui, s: *const Session, own: *const Session.Notes, x: i32, right: i32, y: i32, h: i32, play: ?u8, rhythm: bool) void {
    const c = &own.clip;
    const v = &ui.chrono;
    const g = &ui.screen;
    const left = x + std.math.clamp(@divTrunc(right - x, 3), 285, 406);
    g.text(.small, x + 2, y - 17, style.dim, "LANE");
    g.text(.small, x + 100, y - 17, style.dim, "GENERATOR");
    ruler(ui, .{ .x = left, .w = right - left, .y = y, .h = h }, v.page, span(c), play);
    for (0..Track.lanes) |i| {
        if (rhythm and i != kit) continue;
        if (v.resolved) |only| if (i != only) continue;
        const lane: u2 = @intCast(i);
        const top = if (rhythm or v.resolved != null) y else y + @as(i32, lane) * h;
        const middle = top + @divTrunc(h - 26, 2);
        const muted = c.silent >> lane & 1 != 0;
        const color = style.lanes[lane];
        if (v.resolved != null and s.instrumentType(s.open.strip) != .drums) {
            button(ui, x, middle, 65, roleName(s, lane), color, true, .{ .clip_role = nextRole(s, lane) });
        } else button(ui, x, middle, 65, names[lane], color, v.lane == lane, .{ .lane = lane });
        ui.small(x + 69, middle, 24, 22, "M", if (muted) style.red else style.dim, muted, .{ .voice = i });
        selector(ui, c, x + 100, middle, left - x - 111, .{ .lane = lane, .kind = primary[lane] }, switch (lane) {
            0 => "Style melody",
            1 => "Style bass",
            2 => "Style chords",
            3 => "Style kit",
        });
        drawSteps(ui, v, null, c, lane, play, .{ .x = left, .w = right - left, .y = top, .h = h });
    }
    if (rhythm) padRows(ui, s, c, x, .{ .x = left, .w = right - left, .y = y + h, .h = h }, play);
}

fn adjust(ui: *Ui, x: i32, y: i32, w: i32, field: Field, amount: i8, text: []const u8, enabled: bool) void {
    const color: u32 = if (enabled) style.bright else style.off;
    if (enabled) {
        button(ui, x, y, 20, "-", style.dim, false, .{ .adjust = .{ .field = field, .by = -amount } });
        button(ui, x + w - 20, y, 20, "+", style.dim, false, .{ .adjust = .{ .field = field, .by = amount } });
    }
    ui.screen.center(.small, x + @divTrunc(w, 2), y + 11, color, text, 0);
}

fn inspector(ui: *Ui, s: *const Session, own: *const Session.Notes, x: i32, right: i32, y: i32, rhythm: bool) void {
    const v = &ui.chrono;
    const c = &own.clip;
    const g = &ui.screen;
    const color = style.lanes[v.lane];
    const cell = v.cellAt(c, v.lane, v.step);
    const enabled = cell.count != 0 and !cell.locked;
    v.voice = @min(v.voice, cell.count -| 1);
    var buf: [64]u8 = undefined;
    g.rect(x, y - 6, right - x, 1, style.edge);
    button(ui, x, y, 67, "SELECT", color, v.select, .select);
    g.text(.small, x + 77, y + 5, color, style.print(&buf, "STEP {d}", .{v.step + 1}));
    if (cell.count > 1) {
        button(ui, x + 136, y, 53, style.print(&buf, "{d}/{d}", .{ v.voice + 1, cell.count }), color, false, .voice);
    } else g.text(.small, x + 140, y + 5, style.dim, if (cell.count == 0) "REST" else "NOTE");
    const fields = x + 198;
    const w = @divTrunc(right - fields - 136, 5);
    const pitch = if (cell.count == 0) "–" else if (rhythm) style.print(&buf, "KEY {d}", .{cell.pitch(v.voice)}) else Tracker.pitchName(&buf, cell.pitch(v.voice));
    if (rhythm) g.center(.small, fields + @divTrunc(w - 8, 2), y + 11, style.bright, pitch, 0) else adjust(ui, fields, y, w - 8, .pitch, 1, pitch, enabled);
    adjust(ui, fields + w, y, w - 8, .velocity, 4, style.print(&buf, "VEL {d}", .{cell.velocity(v.voice)}), enabled);
    const gate = if (cell.gate == Pattern.tie) "TIE" else if (cell.gate > 100)
        style.print(&buf, "HOLD {d}", .{cell.gate - 99})
    else
        style.print(&buf, "GATE {d}%", .{cell.gate});
    adjust(ui, fields + 2 * w, y, w - 8, .gate, 5, gate, enabled);
    adjust(ui, fields + 3 * w, y, w - 8, .chance, 5, style.print(&buf, "PROB {d}%", .{cell.chance}), enabled);
    adjust(ui, fields + 4 * w, y, w - 8, .repeats, 1, style.print(&buf, "HITS {d}", .{@as(u8, cell.repeats) + 1}), enabled);
    button(ui, right - 132, y, 56, "LOCK", style.cv, cell.locked, .lock);
    button(ui, right - 70, y, 70, "STEP AUTO", if (cell.manual and !cell.locked) color else style.off, false, .reset);

    const tools = y + 30;
    g.text(.small, x, tools + 6, color, names[v.lane]);
    ui.small(x + 68, tools, 66, 22, style.print(&buf, "TAKE {d}", .{@as(u8, own.takes[v.lane]) + 1}), color, false, .{ .take = v.lane });
    switch (v.lane) {
        0, 1 => Ui.clip.keyTools(ui, s, v.lane, x + 146, tools),
        2 => selector(ui, c, x + 146, tools, 231, .{ .kind = .formula, .lane = 2 }, "Chord formula"),
        3 => g.text(.small, x + 146, tools + 6, style.dim, if (rhythm) "Select a key per row. Tap a pad to add or remove a hit." else "Choose a rhythm on the drum lane"),
    }
    const width = @divTrunc(right - x - 480, 2);
    if (v.lane != 3) selector(ui, c, x + 390, tools, width - 8, .{ .kind = .rhythm, .lane = v.lane }, "Rhythm");
    selector(ui, c, x + 390 + width, tools, width - 8, .{ .kind = .groove, .lane = v.lane }, "Groove");
    button(ui, right - 82, tools, 82, "LANE AUTO", color, false, .reset_lane);
}

pub fn draw(ui: *Ui, s: *const Session, a: style.Area) void {
    const g = &ui.screen;
    const v = &ui.chrono;
    const middle = a.x + @divTrunc(a.w, 2);
    const center = a.y + @divTrunc(a.h, 2);
    if (a.w < 920 or a.h < 240) {
        g.center(.small, middle, center, style.dim, "Expand the Clip view to edit Chrono.", 0);
        return;
    }
    v.sync(s);
    if (s.slot()) |own| if (v.catalog) |src| return library(ui, &own.clip, a, src);
    if (v.overview and !s.time.front) return overviewGrid(ui, s, a);
    if (s.time.front or s.slot() == null) {
        if (!s.time.front) button(ui, a.x + 16, a.y + 6, 68, "TRACKS", style.teal, false, .{ .overview = true });
        const empty = !s.time.front and s.strip().sort() == .midi and s.at(s.open) == null;
        g.center(.body, middle, center - 22, style.bright, if (!empty) "Choose a MIDI clip in the session grid." else if (rhythmOnly(s, s.open.strip)) "Start a drum pattern in this slot." else "Start a four-lane pattern in this slot.", 0);
        if (empty) ui.button(middle - 90, center, 180, "NEW CHRONO CLIP", style.teal, false, .{ .chrono = .create });
        return;
    }
    const own = s.slot().?;
    const c = &own.clip;
    const play = v.cycle(s, s.open.strip, c);
    if (v.follow) if (play) |step| {
        v.page = step / columns;
    };
    v.page = @min(v.page, (span(c) - 1) / columns);
    v.step = @min(v.step, span(c) - 1);
    const x = a.x + 16;
    const right = a.x + a.w - 16;
    const y = a.y + 58;
    const h = @min(96, @divTrunc(a.h - 126 - @as(i32, if (a.h >= 304) 24 else 0), 4));
    header(ui, s, own, x, right, a.y + 6);
    const rhythm = rhythmOnly(s, s.open.strip);
    matrix(ui, s, own, x, right, y, h, play, rhythm);
    const focused = v.resolved != null and !rhythm;
    const bottom = y + h * @as(i32, if (focused) 1 else 4) + 6;
    inspector(ui, s, own, x, right, bottom, rhythm);
    if (bottom + 80 <= a.y + a.h) {
        const tip = if (v.resolved != null and s.instrumentType(s.open.strip) != .drums) "Click the lane name to switch the part for this clip. TRACKS sets the song default." else if (!c.sequencer)
            "Chrono is off. Edit a step or choose a generator to switch it on. Recorded notes stay in the clip."
        else if (v.select)
            "Select a step to inspect it. Click SELECT to return to drawing. LANE AUTO releases all unlocked edits on the lane."
        else
            "Click a step to toggle it. Double-click to restore it. SELECT inspects a hit. Click a generator name to browse its library.";
        g.text(.small, x, bottom + 63, style.dim, tip);
    }
}

test {
    _ = @import("chrono_tests.zig");
}
