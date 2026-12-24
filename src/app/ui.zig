//! Draws the rack with the clip editor docked below it, and turns mouse and
//! keys into edits. It knows nothing of the window system, so tests and the
//! picture command use it directly.
const std = @import("std");
const chrono = @import("clip");
const Screen = @import("screen.zig");
const Session = @import("session.zig");
const Midi = @import("midi.zig");
const Track = @import("../rack/track.zig");
const Module = @import("../rack/module.zig");
const Patch = @import("../rack/patch.zig");
const Drum = @import("../rack/drum.zig");
const Plugin = Module.Plugin;
const drums = @import("drums");
const Ui = @This();

const back = 0x0f1117;
const panel = 0x191c26;
const deep = 0x12141c;
const edge = 0x2d3242;
const dim = 0x8a91a6;
const bright = 0xe9ecf5;
const red = 0xff5d73;
const teal = 0x45dcc0;
const track_colors = [Session.max_strips]u32{ teal, 0xff9a3c, 0xa77cff, audio_color, 0xff8fd8, 0x8fdc5a, cv_color, red };
const lane_colors = [4]u32{ teal, 0xff9a3c, 0xa77cff, red };
const audio_color = 0x4ea6ff;
const cv_color = 0xffd23f;

const Jack = struct { id: u32, output: bool, index: u8 };
const Setting = struct { id: u32, index: usize };
const Action = union(enum) {
    play,
    record,
    tempo,
    lane,
    midi_in,
    midi_out,
    palette,
    add: Module.Kind,
    /// From the menu's modules to its plugins, and back.
    plugins,
    palette_back,
    load: usize,
    edit: u32,
    learn: Setting,
    rack,
    title: u32,
    remove: u32,
    knob: Setting,
    choice: struct { setting: Setting, by: i32 },
    pad: Setting,
    /// The synth on the pad that the panel shows.
    synth: struct { id: u32, by: i32 },
    jack: Jack,
    view,
    add_track: Session.Sort,
    remove_track: usize,
    header: usize,
    cell: Session.Spot,
    launch: Session.Spot,
    scene: usize,
    stop: usize,
    stop_all,
    mixer: Mixer,
    /// The effects of a track, in the mixer.
    add_effect: usize,
    slot: Slot,
    /// Switches an effect off and on.
    power: u32,
    new_clip,
    copy,
    delete,
    voice: usize,
    style: i32,
    seed,
    sequencer,
    snap,
    clear,
    longer: i32,
    times: enum { half, double },
    ruler,
};
const Mixer = enum { levels, effects };
const Slot = struct { strip: usize, id: u32 };
const Hit = struct { x: i32, y: i32, w: i32, h: i32, action: Action };
const Drag = union(enum) {
    none,
    /// The setting as a share of the knob's way, before it snaps to a value.
    knob: struct { what: union(enum) { tempo, setting: Setting }, value: f32, x: i32, y: i32 },
    module: struct { id: u32, x: i32, y: i32, moved: bool },
    /// One end is plugged in. The other follows the mouse.
    cable: struct { end: Jack, x: i32, y: i32 },
    rack: struct { x: i32, y: i32 },
    cell: struct { from: Session.Spot, x: i32, y: i32, moved: bool },
    slot: struct { from: Slot, x: i32, y: i32, moved: bool },
    /// The roll keeps its scale until the mouse lets go.
    length: i32,
};

const rack = .{ .y = 54, .h = 364 };
const row_h = 176;
const unit = 50;
const roll = .{ .x = 16, .y = 478, .w = 1088, .h = 196 };
/// Where a module stands on the screen.
const Box = struct { id: u32, kind: Module.Kind, x: i32, y: i32, w: i32, row: u8 };

screen: Screen = .{},
hits: [1024]Hit = undefined,
count: usize = 0,
boxes: [Patch.max_modules]Box = undefined,
box_count: usize = 0,
drag: Drag = .none,
scroll_x: i32 = 0,
scroll_y: i32 = 0,
palette: bool = false,
/// The menu shows plugins instead of modules, from this line on.
browsing: bool = false,
top: usize = 0,
search: [24]u8 = undefined,
search_len: usize = 0,
/// Looked up when the menu first shows them.
plugins: ?[]Plugin.Entry = null,
/// The plugin whose own window should open, until the window system asks.
asked: ?u32 = null,
view: enum { rack, grid } = .rack,
mixer: Mixer = .levels,
/// The first effect that each track shows.
slot_tops: [Session.max_strips]usize = @splat(0),
/// What the wheel has turned since the last whole row.
turned: i32 = 0,
midi: ?*Midi = null,
work: Track.Lister = .{},
/// Device problems and refused cables.
status: []const u8 = "",
/// The share of time that audio takes.
load: f32 = 0,

pub fn deinit(ui: *Ui, alloc: std.mem.Allocator) void {
    ui.screen.deinit();
    if (ui.plugins) |p| alloc.free(p);
}
fn hit(ui: *Ui, x: i32, y: i32, w: i32, h: i32, action: Action) void {
    if (ui.count == ui.hits.len) return;
    ui.hits[ui.count] = .{ .x = x, .y = y, .w = w, .h = h, .action = action };
    ui.count += 1;
}
fn button(ui: *Ui, x: i32, y: i32, w: i32, label: []const u8, color: u32, lit: bool, action: Action) void {
    const g = &ui.screen;
    const h = 26;
    g.rect(x, y, w, h, if (lit) color else panel);
    g.frame(x, y, w, h, color);
    const room: usize = @intCast(@max(1, @divTrunc((w - 6) * 2, 13)));
    g.center(.body, x + @divTrunc(w, 2), y + 13, if (lit) back else color, fit(label, room), 0);
    ui.hit(x, y, w, h, action);
}

/// The first letters of a text, as many as there is room for.
fn fit(str: []const u8, room: usize) []const u8 {
    var end: usize = 0;
    for (0..room) |_| {
        if (end >= str.len) return str;
        end += std.unicode.utf8ByteSequenceLength(str[end]) catch 1;
    }
    return str[0..@min(end, str.len)];
}

/// The panel of a drum rack: its pads, the settings of the one that is chosen,
/// and those of its synth.
const pads = struct {
    const step = 50;
    const h = 27;
    const settings = 4 * step + 8;
    const synth = settings + 3 * unit + 8;
    /// Wide enough for the synth with the most knobs.
    const w = synth + 14 * unit + 8;
    fn at(b: *const Box, i: usize) [2]i32 {
        const k: i32 = @intCast(i);
        // The kick is at the bottom left, as on hardware.
        return .{ b.x + 5 + @mod(k, 4) * step, b.y + 24 + (3 - @divTrunc(k, 4)) * h };
    }
};
const Cell = struct { x: i32, row: i32, index: usize };
/// Lays the settings out in two lines and returns how many units they take.
fn arrange(params: []const Module.Param, cells: *[128]Cell) struct { []const Cell, i32 } {
    var total: i32 = 0;
    for (params) |*p| if (!p.hidden) {
        total += size(p);
    };
    var width = @divTrunc(total + 1, 2);
    while (true) : (width += 1) {
        var n: usize = 0;
        var x: i32 = 0;
        var row: i32 = 0;
        for (params, 0..) |*p, i| {
            if (p.hidden) continue;
            if (x + size(p) > width) {
                x = 0;
                row += 1;
            }
            cells[n] = .{ .x = x, .row = row, .index = i };
            n += 1;
            x += size(p);
        }
        if (row < 2) return .{ cells[0..n], width };
    }
}
fn size(p: *const Module.Param) i32 {
    return if (p.labels == null) 1 else 2;
}
fn place(ui: *Ui, s: *const Session) void {
    var ends: [Session.rows]i32 = @splat(8 - ui.scroll_x);
    ui.box_count = 0;
    for (s.places.items) |p| {
        const kind = (s.patch.find(p.id) orelse continue).kind;
        const d = Module.describe(kind);
        var cells: [128]Cell = undefined;
        const w = if (kind == .drums) pads.w else @max(arrange(d.params, &cells)[1], @as(i32, @intCast(d.in.len + d.out.len))) * unit + 8;
        ui.boxes[ui.box_count] = .{ .id = p.id, .kind = kind, .x = ends[p.row], .y = rack.y + 4 - ui.scroll_y + @as(i32, p.row) * (row_h + 4), .w = w, .row = p.row };
        ui.box_count += 1;
        ends[p.row] += w + 6;
    }
}
fn box(ui: *const Ui, id: u32) ?*const Box {
    for (ui.boxes[0..ui.box_count]) |*b| if (b.id == id) return b;
    return null;
}
fn jackAt(b: *const Box, output: bool, index: usize) [2]i32 {
    const n: i32 = @intCast(Module.describe(b.kind).out.len);
    const i: i32 = @intCast(index);
    return .{ if (output) b.x + b.w - 4 - unit * (n - i) + unit / 2 else b.x + 4 + unit * i + unit / 2, b.y + 146 };
}
fn portOf(s: *const Session, j: Jack) ?Module.Port {
    const d = Module.describe((s.patch.find(j.id) orelse return null).kind);
    return if (j.output) d.out[j.index] else d.in[j.index];
}
/// The cable from one jack to another, if they fit together.
fn between(s: *const Session, a: Jack, b: Jack) ?Patch.Cable {
    if (a.output == b.output) return null;
    const from, const to = if (a.output) .{ a, b } else .{ b, a };
    if (!(portOf(s, from) orelse return null).type.feeds((portOf(s, to) orelse return null).type)) return null;
    return .{ .from = from.id, .output = from.index, .to = to.id, .input = to.index };
}

/// Knobs that sweep evenly in their own scale.
fn share(p: *const Module.Param, v: i32) f32 {
    const f = scaleOf(p);
    return (level(p, v) - f[0]) / (f[1] - f[0]);
}
fn level(p: *const Module.Param, v: i32) f32 {
    const x: f32 = @floatFromInt(v);
    return if (p.log) @log2(x) else x;
}
fn scaleOf(p: *const Module.Param) [2]f32 {
    return .{ level(p, p.min), level(p, p.max) };
}
fn valueAt(p: *const Module.Param, f: f32) i32 {
    const k = scaleOf(p);
    const x = k[0] + std.math.clamp(f, 0, 1) * (k[1] - k[0]);
    return @intFromFloat(@round(if (p.log) @exp2(x) else x));
}
const slowest = Session.slowest;
const fastest = Session.fastest;

fn find(ui: *const Ui, x: i32, y: i32) ?Action {
    // What was drawn last lies on top.
    var i = ui.count;
    while (i > 0) {
        i -= 1;
        const h = &ui.hits[i];
        if (x >= h.x and y >= h.y and x < h.x + h.w and y < h.y + h.h) return h.action;
    }
    return null;
}
fn say(ui: *Ui, result: anyerror!void) void {
    result catch |e| {
        ui.status = switch (e) {
            error.NoteLoop => "A notes cable cannot run in a circle.",
            error.AlreadyConnected => "These two are already connected.",
            error.TooManyModules => "The rack is full.",
            error.TooManyClips => "The track is full.",
            error.TooManyTracks => "There is no room for another track.",
            error.TooManyCables => "No more notes cables fit into this jack.",
            error.PluginMissing => "This plugin is not installed any more.",
            error.Plugin => "This plugin did not start.",
            else => "Out of memory.",
        };
    };
}
pub fn down(ui: *Ui, s: *Session, x: i32, y: i32, clicks: usize) void {
    ui.status = "";
    const action = ui.find(x, y) orelse {
        ui.palette = false;
        return;
    };
    if (action != .palette and action != .plugins and action != .palette_back) ui.palette = false;
    switch (action) {
        .play => s.toggle(),
        .record => ui.say(s.record()),
        .tempo => ui.drag = .{ .knob = .{ .what = .tempo, .value = (@as(f32, @floatFromInt(s.engine.tempo.load(.monotonic))) - slowest) / (fastest - slowest), .x = x, .y = y } },
        .lane => s.nextLane(),
        .midi_in => if (ui.midi) |m| m.nextInput(),
        .midi_out => if (ui.midi) |m| m.nextOutput(),
        .palette => ui.palette = !ui.palette,
        .palette_back => {},
        .plugins => {
            ui.browsing = !ui.browsing;
            ui.top = 0;
            ui.search_len = 0;
            if (ui.plugins == null) ui.plugins = Plugin.list(s.engine.alloc) catch |e| return ui.say(e);
        },
        .add => |kind| if (ui.view == .rack) ui.show(s, s.addModule(kind, ui.free(s))) else {
            _ = s.addModule(kind, 0) catch |e| return ui.say(e);
            // Drawing brings it back to the last ones.
            ui.slot_tops[s.open.strip] = Session.longest;
        },
        .mixer => |m| ui.mixer = m,
        .add_effect => |i| {
            s.show(.{ .strip = i, .scene = s.open.scene });
            ui.palette = true;
        },
        .slot => |from| {
            s.show(.{ .strip = from.strip, .scene = s.open.scene });
            if (clicks > 1) {
                ui.flip(s);
                ui.show(s, s.patch.find(from.id) orelse return);
            } else ui.drag = .{ .slot = .{ .from = from, .x = x, .y = y, .moved = false } };
        },
        .power => |id| if (s.patch.find(id)) |m| m.off.store(!m.off.load(.monotonic), .monotonic),
        .load => |i| ui.show(s, s.addPlugin(ui.plugins.?[i].id, ui.free(s))),
        .edit => |id| ui.asked = id,
        .learn => |k| if (s.patch.find(k.id)) |m| {
            const p = m.state.plugin;
            p.learn(k.index - Plugin.first_knob);
            if (p.learning != null) ui.status = "Now move a control in the plugin's own window.";
        },
        .rack => ui.drag = .{ .rack = .{ .x = x, .y = y } },
        .title => |id| ui.drag = .{ .module = .{ .id = id, .x = x, .y = y, .moved = false } },
        .remove => |id| ui.say(s.removeModule(id)),
        .knob => |k| {
            const m = s.patch.find(k.id) orelse return;
            const p = &Module.describe(m.kind).params[k.index];
            if (clicks > 1) return m.set(k.index, p.initial);
            ui.drag = .{ .knob = .{ .what = .{ .setting = k }, .value = share(p, m.get(k.index)), .x = x, .y = y } };
        },
        .choice => |c| {
            const m = s.patch.find(c.setting.id) orelse return;
            const n: i32 = @intCast(Module.describe(m.kind).params[c.setting.index].labels.?.len);
            m.set(c.setting.index, @mod(m.get(c.setting.index) + c.by, n));
            s.balance();
        },
        .pad => |p| if (s.patch.find(p.id)) |m| {
            m.chosen = @intCast(p.index);
            _ = m.poked.fetchOr(@as(u32, 1) << @intCast(p.index), .monotonic);
        },
        .synth => |c| if (s.patch.find(c.id)) |m| {
            // One step below the first synth, the pad is empty.
            const now: i32 = if (s.patch.onPad(m.id, m.chosen)) |synth| @backingInt(Module.synthOf(synth.kind).?) else -1;
            const to = @mod(now + 1 + c.by, @as(i32, drums.count) + 1) - 1;
            ui.say(s.setPad(m.id, m.chosen, if (to < 0) null else @fromBackingInt(@intCast(to))));
        },
        .jack => |j| ui.pull(s, j, x, y),
        .view => ui.flip(s),
        .add_track => |sort| ui.say(s.addStrip(sort)),
        .remove_track => |i| ui.say(s.removeStrip(i)),
        .header => |i| {
            s.show(.{ .strip = i, .scene = s.open.scene });
            if (clicks > 1) ui.flip(s);
        },
        .cell => |spot| if (s.at(spot) != null) {
            s.show(spot);
            ui.drag = .{ .cell = .{ .from = spot, .x = x, .y = y, .moved = false } };
        } else if (clicks > 1) ui.say(s.newClip(spot)) else s.show(spot),
        .launch => |spot| s.launch(spot),
        .scene => |i| s.launchScene(i),
        .stop => |i| s.stop(i),
        .stop_all => for (0..s.strips.items.len) |i| s.stop(i),
        .new_clip => ui.say(s.newClip(s.open)),
        .copy => ui.say(s.copyClip()),
        .delete => s.removeClip(),
        .voice => |i| s.toggleLane(i),
        .style => |by| s.nextStyle(by),
        .seed => s.newSeed(),
        .sequencer => s.toggleSequencer(),
        .snap => s.snap = !s.snap,
        .clear => s.clearPlayed(),
        .longer => |by| s.setLength(length(s) + by),
        .times => |t| s.setLength(if (t == .half) @divTrunc(length(s), 2) else length(s) * 2),
        .ruler => {
            ui.drag = .{ .length = span(s) };
            ui.move(s, x, y);
        },
    }
}
fn length(s: *const Session) i32 {
    return if (s.slot()) |x| x.clip.steps else 16;
}
/// Between the grid and the rack, which opens at the track that is selected.
fn flip(ui: *Ui, s: *const Session) void {
    ui.view = if (ui.view == .rack) .grid else .rack;
    ui.drag = .none;
    ui.scroll_x = 0;
    for (s.places.items) |p| if (p.id == s.strip().module.id) {
        ui.scroll_y = @as(i32, p.row) * (row_h + 4);
    };
    ui.scroll(s, 0, 0);
}
/// The shorter of the two rows in sight, for a new module.
fn free(ui: *Ui, s: *const Session) u8 {
    var ends: [Session.rows]i32 = @splat(0);
    ui.place(s);
    for (ui.boxes[0..ui.box_count]) |b| ends[b.row] = b.x + b.w + ui.scroll_x;
    const top: usize = @intCast(std.math.clamp(@divTrunc(ui.scroll_y + row_h / 2, row_h + 4), 0, Session.rows - 2));
    return @intCast(if (ends[top + 1] < ends[top]) top + 1 else top);
}
fn show(ui: *Ui, s: *const Session, added: anyerror!*Module) void {
    const m = added catch |e| return ui.say(e);
    ui.place(s);
    const b = ui.box(m.id).?;
    // Effects go next to the channel, which may be on a row out of sight.
    const y = b.y - rack.y;
    if (y < 0 or y + row_h > rack.h) ui.scroll_y = @as(i32, b.row) * (row_h + 4);
    ui.scroll_x += @max(0, b.x + b.w + 8 - Screen.width);
    if (b.x < 0) ui.scroll_x += b.x - 8;
    ui.scroll(s, 0, 0);
}
/// Takes the end of a cable out of an input, or begins a new cable.
fn pull(ui: *Ui, s: *Session, j: Jack, x: i32, y: i32) void {
    var end = j;
    if (!j.output) {
        var i = s.patch.cables.items.len;
        while (i > 0) {
            i -= 1;
            const c = s.patch.cables.items[i];
            if (c.to != j.id or c.input != j.index) continue;
            end = .{ .id = c.from, .output = true, .index = c.output };
            ui.say(s.disconnect(c));
            break;
        }
    }
    ui.drag = .{ .cable = .{ .end = end, .x = x, .y = y } };
}
/// Up and right both turn a knob clockwise.
pub fn move(ui: *Ui, s: *Session, x: i32, y: i32) void {
    switch (ui.drag) {
        .none => {},
        .knob => |k| {
            const f = std.math.clamp(k.value + @as(f32, @floatFromInt((x - k.x) - (y - k.y))) / 180, 0, 1);
            switch (k.what) {
                .tempo => s.engine.tempo.store(@intFromFloat(@round(slowest + f * (fastest - slowest))), .monotonic),
                .setting => |w| if (s.patch.find(w.id)) |m| m.set(w.index, valueAt(&Module.describe(m.kind).params[w.index], f)),
            }
        },
        .module => |*d| {
            d.moved = d.moved or @abs(x - d.x) + @abs(y - d.y) > 4;
            d.x = x;
            d.y = y;
        },
        inline .cell, .slot => |*d| {
            d.moved = d.moved or @abs(x - d.x) + @abs(y - d.y) > 4;
            d.x = x;
            d.y = y;
        },
        .cable => |*c| {
            c.x = x;
            c.y = y;
        },
        .rack => |*d| {
            ui.scroll(s, d.x - x, d.y - y);
            d.x = x;
            d.y = y;
        },
        .length => |steps| s.setLength(@intFromFloat(@round(@as(f32, @floatFromInt((x - roll.x) * steps)) / roll.w))),
    }
}
pub fn up(ui: *Ui, s: *Session, x: i32, y: i32) void {
    const was = ui.drag;
    ui.drag = .none;
    switch (was) {
        .cable => |c| if (ui.find(x, y)) |a| if (a == .jack) {
            // Letting go where the cable began leaves it unplugged.
            if (std.meta.eql(a.jack, c.end)) return;
            if (between(s, c.end, a.jack)) |cable| ui.say(s.connect(cable)) else ui.status = "These two do not fit together.";
        },
        .cell => |d| if (d.moved) if (ui.find(x, y)) |a| switch (a) {
            .cell, .launch => |to| s.moveClip(d.from, to),
            else => {},
        },
        .slot => |d| if (d.moved) if (ui.find(x, y)) |a| switch (a) {
            .slot => |to| {
                // Downwards it takes the place after the one it is dropped on.
                var room: [Session.longest]u32 = undefined;
                const all = s.chain(to.strip, &room);
                const at = std.mem.indexOfScalar(u32, all, to.id) orelse return;
                const old = std.mem.indexOfScalar(u32, all, d.from.id) orelse all.len;
                ui.say(s.moveEffect(d.from.id, to.strip, if (old > at) to.id else if (at + 1 < all.len) all[at + 1] else null));
            },
            .add_effect => |i| ui.say(s.moveEffect(d.from.id, i, null)),
            else => {},
        },
        .module => |d| if (d.moved) {
            const row: u8 = @intCast(std.math.clamp(@divFloor(y - rack.y - 4 + ui.scroll_y, row_h + 4), 0, Session.rows - 1));
            const before: ?u32 = for (ui.boxes[0..ui.box_count]) |b| {
                if (b.row == row and x < b.x + @divTrunc(b.w, 2)) break b.id;
            } else null;
            s.moveModule(d.id, row, before);
        },
        else => {},
    }
}
pub fn scroll(ui: *Ui, s: *const Session, dx: i32, dy: i32) void {
    ui.place(s);
    var right: i32 = 0;
    var bottom: i32 = 0;
    for (ui.boxes[0..ui.box_count]) |b| {
        right = @max(right, b.x + b.w + ui.scroll_x);
        bottom = @max(bottom, b.row);
    }
    ui.scroll_x = std.math.clamp(ui.scroll_x + dx, 0, @max(0, right + 8 - Screen.width));
    // One empty row stays in reach, to drag modules to.
    ui.scroll_y = std.math.clamp(ui.scroll_y + dy, 0, @max(0, (@min(bottom + 2, Session.rows)) * (row_h + 4) - rack.h + 4));
}
/// The wheel only moves what the mouse is over.
pub fn wheel(ui: *Ui, s: *const Session, x: i32, y: i32, dx: i32, dy: i32) void {
    if (ui.view == .grid and ui.mixer == .effects and y >= table.mixer and y < rack.y + rack.h and x >= table.x(0)) {
        const i: usize = @intCast(@divTrunc(x - table.x(0), table.step));
        ui.turned += dy;
        const rows = @divTrunc(ui.turned, slots.h);
        ui.turned -= rows * slots.h;
        if (i < s.strips.items.len) ui.slot_tops[i] = @intCast(@max(0, @as(i32, @intCast(ui.slot_tops[i])) + rows));
        return;
    }
    if (ui.palette and ui.view == .rack and ui.browsing) {
        const lines = std.math.clamp(@divTrunc(dy + 5 * @as(i32, std.math.sign(dy)), 6), -40, 40);
        // Drawing brings it back if it went too far.
        ui.top = @intCast(@max(0, @as(i32, @intCast(ui.top)) + lines));
        return;
    }
    if (ui.view == .rack and y >= rack.y and y < rack.y + rack.h) ui.scroll(s, dx, dy);
}
pub fn key(ui: *Ui, s: *Session, ch: u16) bool {
    ui.status = "";
    if (ui.palette) {
        if (ch == 0x1b) {
            ui.palette = false;
            return true;
        }
        // The plugins take the letters as a search.
        if (ui.browsing and ui.view == .rack) {
            if (ch == 0x7f) ui.search_len -|= 1 else if (ch >= ' ' and ch < 0x7f and ui.search_len < ui.search.len) {
                ui.search[ui.search_len] = @intCast(ch);
                ui.search_len += 1;
            } else return false;
            ui.top = 0;
            return true;
        }
    }
    switch (ch) {
        '\t' => ui.flip(s),
        '\r' => s.launch(s.open),
        ' ' => s.toggle(),
        'r', 'R' => ui.say(s.record()),
        'n', 'N' => s.newSeed(),
        0xf702 => s.nextStyle(-1), // left arrow
        0xf703 => s.nextStyle(1),
        else => return false,
    }
    return true;
}

pub fn draw(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    if (!g.ensure()) return;
    ui.count = 0;
    g.rect(0, 0, Screen.width, Screen.height, back);
    if (ui.view == .rack) ui.drawRack(s) else ui.drawGrid(s);
    ui.drawTransport(s);
    ui.drawClip(s);
    if (ui.palette) if (ui.browsing and ui.view == .rack) ui.drawPlugins() else ui.drawPalette();
}
fn drawTransport(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    var buf: [96]u8 = undefined;
    const playing = s.engine.playing.load(.monotonic);
    ui.button(16, 14, 84, if (playing) "■ STOP" else "▶ PLAY", teal, playing, .play);
    ui.button(108, 14, 84, "● REC", red, s.recording(), .record);
    if (s.engine.where()) |t| {
        const beat: u64 = @intFromFloat(t / 960);
        g.text(.value, 206, 19, bright, std.fmt.bufPrint(&buf, "{d}.{d}", .{ beat / 4 + 1, beat % 4 + 1 }) catch "");
    }
    const tempo = s.engine.tempo.load(.monotonic);
    g.knob(296, 27, true, 0, (@as(f32, @floatFromInt(tempo)) - slowest) / (fastest - slowest), edge, bright);
    g.text(.body, 318, 20, bright, std.fmt.bufPrint(&buf, "{d} BPM", .{tempo}) catch "");
    ui.hit(278, 8, 92, 38, .tempo);
    const lane = s.lane();
    var upper: [16]u8 = undefined;
    const name = chrono.Pattern.names[lane];
    ui.button(384, 14, 150, std.fmt.bufPrint(&buf, "KEYS → {s}", .{std.ascii.upperString(&upper, name)}) catch "", lane_colors[lane], false, .lane);
    ui.button(544, 14, 150, std.fmt.bufPrint(&buf, "IN · {s}", .{if (ui.midi) |m| m.inputName() else "NO MIDI"}) catch "", dim, false, .midi_in);
    ui.button(704, 14, 150, std.fmt.bufPrint(&buf, "OUT · {s}", .{if (ui.midi) |m| m.outputName() else "NO MIDI"}) catch "", dim, false, .midi_out);
    ui.button(864, 14, 120, if (ui.view == .rack) "RACK → GRID" else "GRID → RACK", bright, false, .view);
    if (ui.view == .rack) ui.button(994, 14, 110, "+ MODULE", audio_color, ui.palette, .palette) else for ([_][]const u8{ "+ SYNTH", "+ DRUMS" }, [_]u32{ audio_color, lane_colors[Track.drum_lane] }, std.enums.values(Session.Sort), 0..) |label, color, sort, i| {
        ui.button(994 + @as(i32, @intCast(i)) * 57, 14, 53, label, color, false, .{ .add_track = sort });
    }
}
const browser = struct {
    const w = 640;
    const x = Screen.width - 16 - w;
    const lines = 22;
    const h = 44 + lines * 26 + 8;
};
fn drawPlugins(ui: *Ui) void {
    const g = &ui.screen;
    const x = browser.x;
    var buf: [64]u8 = undefined;
    g.rect(x, 44, browser.w, browser.h, deep);
    g.frame(x, 44, browser.w, browser.h, edge);
    // Clicks between the names must not close it or reach the rack.
    ui.hit(x, 44, browser.w, browser.h, .palette_back);
    ui.button(x + 10, 52, 120, "← MODULES", audio_color, false, .plugins);
    const search = ui.search[0..ui.search_len];
    const all = ui.plugins orelse &.{};
    var fits: usize = 0;
    for (all) |*e| fits += @intFromBool(e.matches(search));
    const lines = (fits + 1) / 2;
    ui.top = @min(ui.top, lines -| browser.lines);
    g.text(.body, x + 144, 58, if (search.len > 0) bright else dim, if (search.len > 0) std.fmt.bufPrint(&buf, "{s}_", .{search}) catch "" else "Type to search");
    const total = std.fmt.bufPrint(&buf, "{d} PLUGINS", .{fits}) catch "";
    g.text(.small, x + browser.w - 12 - Screen.measure(.small, total, 0), 60, dim, total);
    var n: usize = 0;
    for (all, 0..) |*e, i| {
        if (!e.matches(search)) continue;
        defer n += 1;
        if (n < ui.top * 2 or n >= (ui.top + browser.lines) * 2) continue;
        const k: i32 = @intCast(n - ui.top * 2);
        const left = x + 10 + @mod(k, 2) * 312;
        const y = 86 + @divTrunc(k, 2) * 26;
        g.rect(left, y, 308, 23, panel);
        g.rect(left, y, 3, 23, if (e.id.instrument()) lane_colors[1] else audio_color);
        const maker = fit(e.maker.text(), 16);
        const room = 308 - 24 - Screen.measure(.small, maker, 0);
        g.text(.small, left + 300 - Screen.measure(.small, maker, 0), y + 5, dim, maker);
        g.text(.body, left + 10, y + 4, bright, fit(e.name.text(), @intCast(@divTrunc(room * 2, 13))));
        ui.hit(left, y, 308, 23, .{ .load = i });
    }
    if (lines > browser.lines) {
        const track = browser.lines * 26 - 3;
        const long = @divTrunc(track * browser.lines, @as(i32, @intCast(lines)));
        g.rect(x + browser.w - 6, 86 + @divTrunc(track * @as(i32, @intCast(ui.top)), @as(i32, @intCast(lines))), 3, long, dim);
    }
}
/// In the grid, only what fits into the chain of a track.
fn drawPalette(ui: *Ui) void {
    const g = &ui.screen;
    const parts: []const usize = if (ui.view == .rack) &.{ 0, 1, 2 } else &.{1};
    const spare: i32 = @intCast(parts.len);
    const columns = 4;
    const step = 144;
    const w = columns * step + 14;
    const x = Screen.width - 16 - w;
    var n: i32 = 0;
    var heads: [3]i32 = undefined;
    const names = [_][]const u8{ "MODULES", "EFFECTS", "DRUMS" };
    // First to measure, then to draw.
    for ([_]bool{ false, true }) |real| {
        if (real) {
            const h = @divTrunc(n + columns - 1, columns) * 32 + spare * 24 + 12;
            g.rect(x, 44, w, h, deep);
            g.frame(x, 44, w, h, edge);
            for (parts, 0..) |part, i| g.text(.small, x + 10, 52 + @divTrunc(heads[i], columns) * 32 + @as(i32, @intCast(i)) * 24, dim, names[part]);
        }
        n = 0;
        for (parts, 0..) |part, line| {
            // Each part begins on a line of its own.
            n = @divTrunc(n + columns - 1, columns) * columns;
            heads[line] = n;
            for (std.enums.values(Module.Kind)) |kind| {
                // These come with a track.
                if (kind == .track or kind == .channel or kind == .out) continue;
                const own: usize = if (Module.effect(kind)) 1 else if (kind == .drums or Module.synthOf(kind) != null) 2 else 0;
                if (own != part or ui.view == .grid and !Module.inserts(kind)) continue;
                // The plugins have a page of their own.
                const label, const color, const action = if (kind == .plugin) .{ "PLUGINS →", teal, Action.plugins } else .{ Module.describe(kind).name, switch (part) {
                    0 => bright,
                    1 => audio_color,
                    else => lane_colors[Track.drum_lane],
                }, Action{ .add = kind } };
                if (real) ui.button(x + 10 + @mod(n, columns) * step, 68 + @divTrunc(n, columns) * 32 + @as(i32, @intCast(line)) * 24, step - 6, label, color, false, action);
                n += 1;
            }
        }
    }
}

fn colorOf(m: *const Module, output: usize) u32 {
    return switch (Module.describe(m.kind).out[output].type) {
        .notes => if (output >= Track.first_lane and output < Track.first_lane + Track.lanes) lane_colors[output - Track.first_lane] else bright,
        .audio => audio_color,
        .cv => cv_color,
    };
}
fn drawRack(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    ui.place(s);
    g.rect(0, rack.y, Screen.width, rack.h, deep);
    ui.hit(0, rack.y, Screen.width, rack.h, .rack);
    g.within(0, rack.y, Screen.width, rack.h);
    defer g.whole();
    for (0..Session.rows) |i| g.rect(0, rack.y + 2 - ui.scroll_y + @as(i32, @intCast(i)) * (row_h + 4), Screen.width, 1, panel);
    for (ui.boxes[0..ui.box_count]) |*b| ui.drawModule(s, b);
    for (s.patch.cables.items) |c| {
        const from = ui.box(c.from) orelse continue;
        const to = ui.box(c.to) orelse continue;
        drawCable(g, jackAt(from, true, c.output), jackAt(to, false, c.input), colorOf(s.patch.find(c.from).?, c.output));
    }
    switch (ui.drag) {
        .cable => |c| if (ui.box(c.end.id)) |b| {
            const fixed = jackAt(b, c.end.output, c.end.index);
            const loose = [2]i32{ c.x, c.y };
            if (c.end.output) drawCable(g, fixed, loose, bright) else drawCable(g, loose, fixed, bright);
        },
        .module => |d| if (d.moved) {
            const m = s.patch.find(d.id) orelse return;
            g.rect(d.x - 60, d.y - 10, 120, 20, edge);
            g.center(.body, d.x, d.y, bright, fit(m.title(), 18), 0);
        },
        else => {},
    }
}
/// Hits must not reach into the bars above and below the rack.
fn rackHit(ui: *Ui, x: i32, y: i32, w: i32, h: i32, action: Action) void {
    const top = @max(y, rack.y);
    const bottom = @min(y + h, rack.y + rack.h);
    if (bottom > top) ui.hit(x, top, w, bottom - top, action);
}
fn drawModule(ui: *Ui, s: *const Session, b: *const Box) void {
    if (b.x > Screen.width or b.x + b.w < 0 or b.y > rack.y + rack.h or b.y + row_h < rack.y) return;
    const g = &ui.screen;
    const m = s.patch.find(b.id) orelse return;
    const d = Module.describe(b.kind);
    g.rect(b.x, b.y, b.w, row_h, panel);
    g.frame(b.x, b.y, b.w, row_h, edge);
    const own = if (s.stripOf(b.id)) |i| track_colors[i] else dim;
    g.rect(b.x, b.y, b.w, 2, own);
    if (b.kind == .track) {
        var buf: [32]u8 = undefined;
        g.text(.body, b.x + 8, b.y + 4, own, std.fmt.bufPrint(&buf, "{s} {d}", .{ d.name, (s.stripOf(b.id) orelse 0) + 1 }) catch "");
    } else g.text(.body, b.x + 8, b.y + 4, bright, fit(m.title(), 24));
    const loud: f32 = @bitCast(m.level.load(.monotonic));
    g.rect(b.x + 1, b.y + 20, @intFromFloat(@min(1, @max(0, loud)) * @as(f32, @floatFromInt(b.w - 2))), 2, own);
    // Clicks on a panel's bare parts must not pan the rack.
    ui.rackHit(b.x, b.y, b.w, row_h, .{ .title = b.id });
    if (!s.fixed(b.id)) {
        g.center(.body, b.x + b.w - 12, b.y + 11, dim, "×", 0);
        ui.rackHit(b.x + b.w - 22, b.y, 22, 20, .{ .remove = b.id });
    }
    if (Module.inserts(b.kind)) {
        ui.drawPower(b.x + b.w - 30, b.y + 11, m.off.load(.monotonic));
        ui.rackHit(b.x + b.w - 40, b.y, 18, 20, .{ .power = b.id });
    }
    if (b.kind == .plugin and m.state.plugin.id != null) if (m.state.plugin.unit != null) {
        g.center(.small, b.x + b.w - 46, b.y + 11, teal, "WINDOW", 0);
        ui.rackHit(b.x + b.w - 70, b.y, 46, 20, .{ .edit = b.id });
    } else g.center(.small, b.x + b.w - 46, b.y + 11, red, "MISSING", 0);
    if (b.kind == .drums) ui.drawPads(s, b, m) else ui.drawSettings(m, d.params, b.x + 4, b.y + 24);
    for ([_]bool{ false, true }) |output| for (if (output) d.out else d.in, 0..) |port, i| {
        const j = Jack{ .id = b.id, .output = output, .index = @intCast(i) };
        const at = jackAt(b, output, i);
        const color: u32 = if (output) colorOf(m, i) else switch (port.type) {
            .notes => bright,
            .audio => audio_color,
            .cv => cv_color,
        };
        // While a cable is in hand, the jacks where it fits light up.
        const fits = switch (ui.drag) {
            .cable => |c| between(s, c.end, j) != null,
            else => false,
        };
        const x: f32 = @floatFromInt(at[0] * 2);
        const y: f32 = @floatFromInt(at[1] * 2);
        if (output) g.rect(at[0] - unit / 2 + 1, at[1] - 12, unit - 2, 38, edge);
        g.disc(x, y, 14, if (fits) bright else dim, 1);
        g.disc(x, y, 11, back, 1);
        g.disc(x, y, 5, color, 1);
        g.center(.small, at[0], at[1] + 18, if (fits) bright else dim, port.name, 0);
        ui.rackHit(at[0] - unit / 2, at[1] - 14, unit, 42, .{ .jack = j });
    };
}
fn drawSettings(ui: *Ui, m: *const Module, params: []const Module.Param, left: i32, top: i32) void {
    var cells: [128]Cell = undefined;
    for (arrange(params, &cells)[0]) |c| ui.drawSetting(m, c.index, left + c.x * unit, top + c.row * 54);
}
fn drawSetting(ui: *Ui, m: *const Module, index: usize, x: i32, y: i32) void {
    const g = &ui.screen;
    const p = &Module.describe(m.kind).params[index];
    const v = m.get(index);
    const setting = Setting{ .id = m.id, .index = index };
    if (p.labels) |labels| {
        ui.drawChoice(x, y, if (m.kind == .drums) "CHOKE" else p.name, labels[@intCast(v)]);
        for ([_]i32{ -1, 1 }, [_]i32{ x, x + unit }) |by, left| ui.rackHit(left, y, unit, 48, .{ .choice = .{ .setting = setting, .by = by } });
        return;
    }
    const turning = switch (ui.drag) {
        .knob => |k| k.what == .setting and std.meta.eql(k.what.setting, setting),
        else => false,
    };
    // While a knob turns, its value takes the place of its name.
    var buf: [16]u8 = undefined;
    const own: ?usize = if (m.kind == .plugin and index >= Plugin.first_knob) index - Plugin.first_knob else null;
    const learning = own != null and m.state.plugin.learning == own;
    const name = if (own) |k| m.state.plugin.knobName(k) orelse if (m.state.plugin.unit == null) p.name else "-" else if (m.kind == .drums) p.name[0..std.mem.findScalar(u8, p.name, ' ').?] else p.name;
    const says = if (learning) "MOVE IT" else if (!turning) name else if (own) |k| actual(m.state.plugin.shown(k, v), &buf) else shown(p, v, &buf);
    g.center(.small, x + unit / 2, y + 7, if (learning) cv_color else if (turning) bright else dim, fit(says, 8), 0);
    g.knob(x + unit / 2, y + 31, true, if (p.min < 0) share(p, 0) else 0, share(p, v), edge, if (m.kind == .grain) lane_colors[1] else if (m.kind == .drums or Module.synthOf(m.kind) != null) lane_colors[Track.drum_lane] else audio_color);
    ui.rackHit(x, y, unit, 50, .{ .knob = setting });
    // Its name asks for another parameter.
    if (own != null and m.state.plugin.unit != null) ui.rackHit(x, y, unit, 14, .{ .learn = setting });
}
/// A name above a word between two arrows. The caller says what they do.
fn drawChoice(ui: *Ui, x: i32, y: i32, name: []const u8, word: []const u8) void {
    const g = &ui.screen;
    g.center(.small, x + unit, y + 7, dim, name, 0);
    g.rect(x + 4, y + 17, 2 * unit - 8, 22, deep);
    g.frame(x + 4, y + 17, 2 * unit - 8, 22, edge);
    g.center(.small, x + unit, y + 28, bright, fit(word, 11), 0);
    g.center(.small, x + 10, y + 28, dim, "←", 0);
    g.center(.small, x + 2 * unit - 10, y + 28, dim, "→", 0);
}
fn shown(p: *const Module.Param, v: i32, buf: *[16]u8) []const u8 {
    if (p.digits == 0) return std.fmt.bufPrint(buf, "{d}", .{v}) catch "";
    const x = @as(f32, @floatFromInt(v)) / std.math.pow(f32, 10, @floatFromInt(p.digits));
    return std.fmt.bufPrint(buf, "{d:.[1]}", .{ x, @as(usize, p.digits) }) catch "";
}
/// A parameter in the plugin's own units.
fn actual(value: ?f32, buf: *[16]u8) []const u8 {
    const v = value orelse return "";
    const digits: usize = if (@abs(v) >= 1000) 0 else if (@abs(v) >= 100) 1 else 2;
    return std.fmt.bufPrint(buf, "{d:.[1]}", .{ v, digits }) catch "";
}
fn drawPads(ui: *Ui, s: *const Session, b: *const Box, m: *const Module) void {
    const g = &ui.screen;
    const hot = lane_colors[Track.drum_lane];
    for (0..Drum.pads) |i| {
        const at = pads.at(b, i);
        const synth = s.patch.onPad(m.id, @intCast(i));
        const loud: f32 = if (synth) |x| std.math.clamp(@as(f32, @bitCast(x.level.load(.monotonic))), 0, 1) else 0;
        g.rect(at[0], at[1], pads.step - 4, pads.h - 4, Screen.mix(if (synth == null) back else deep, hot, @intFromFloat(loud * 200), 255));
        g.frame(at[0], at[1], pads.step - 4, pads.h - 4, if (i == m.chosen) bright else edge);
        if (synth) |x| g.center(.small, at[0] + pads.step / 2 - 2, at[1] + 12, bright, drums.short(Module.synthOf(x.kind).?), 0);
        ui.rackHit(at[0], at[1], pads.step - 4, pads.h - 4, .{ .pad = .{ .id = m.id, .index = i } });
    }
    const chosen = s.patch.onPad(m.id, m.chosen);
    const x = b.x + pads.settings;
    const y = b.y + 24;
    var buf: [16]u8 = undefined;
    ui.drawChoice(x, y, std.fmt.bufPrint(&buf, "PAD {d} · KEY {d}", .{ m.chosen + 1, m.chosen + Drum.first_key }) catch "", if (chosen) |c| drums.short(Module.synthOf(c.kind).?) else "EMPTY");
    for ([_]i32{ -1, 1 }, [_]i32{ x, x + unit }) |by, left| ui.rackHit(left, y, unit, 48, .{ .synth = .{ .id = m.id, .by = by } });
    ui.drawSetting(m, Drum.level + m.chosen, x + 2 * unit, y);
    ui.drawSetting(m, Drum.choke + m.chosen, x, y + 54);
    ui.drawSetting(m, Drum.side + m.chosen, x + 2 * unit, y + 54);
    g.rect(b.x + pads.synth - 5, y, 1, 104, edge);
    const c = chosen orelse return;
    // The pad already decides about the key.
    const params = Module.describe(c.kind).params;
    ui.drawSettings(c, params[0 .. params.len - 1], b.x + pads.synth, y);
}
fn drawCable(g: *Screen, from: [2]i32, to: [2]i32, color: u32) void {
    const a = [2]f32{ @floatFromInt(from[0] * 2), @floatFromInt(from[1] * 2) };
    const b = [2]f32{ @floatFromInt(to[0] * 2), @floatFromInt(to[1] * 2) };
    // Cables hang, the more the longer they are.
    const sag = 24 + @min(90, @abs(b[0] - a[0]) * 0.12);
    var last = a;
    for (1..29) |i| {
        const t = @as(f32, @floatFromInt(i)) / 28;
        const hang = 4 * t * (1 - t) * sag;
        const p = [2]f32{ a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t + hang };
        g.stroke(last[0], last[1], p[0], p[1], 5, color, 0.55, false);
        last = p;
    }
    g.disc(a[0], a[1], 7, color, 1);
    g.disc(b[0], b[1], 7, color, 1);
}

const Look = enum { empty, idle, waits, plays };
fn look(s: *const Session, spot: Session.Spot) Look {
    if (s.at(spot) == null) return .empty;
    if (s.strips.items[spot.strip].launched != spot.scene) return .idle;
    if (s.waits(spot.strip)) return .waits;
    return if (s.engine.playing.load(.monotonic)) .plays else .idle;
}
fn styleName(style: Session.Style, out: *[32]u8) []const u8 {
    const name = @tagName(style);
    for (name, 0..) |ch, i| out[i] = if (ch == '_') ' ' else std.ascii.toUpper(ch);
    return out[0..name.len];
}
const table = struct {
    const w = 122;
    const step = w + 4;
    const cells = 92;
    const cell_h = 25;
    const stops = cells + Session.scenes * cell_h;
    const mixer = stops + 30;
    fn x(i: usize) i32 {
        return 16 + @as(i32, @intCast(i)) * step;
    }
};
fn drawGrid(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    var buf: [32]u8 = undefined;
    g.rect(0, rack.y, Screen.width, rack.h, deep);
    for (s.strips.items, 0..) |*strip, i| {
        const x = table.x(i);
        const color = track_colors[i];
        const chosen = i == s.open.strip;
        g.rect(x, 60, table.w, 28, if (chosen) color else panel);
        g.frame(x, 60, table.w, 28, color);
        g.text(.body, x + 8, 66, if (chosen) back else color, std.fmt.bufPrint(&buf, "TRACK {d}", .{i + 1}) catch "");
        ui.hit(x, 60, table.w, 28, .{ .header = i });
        if (s.strips.items.len > 1) {
            g.center(.body, x + table.w - 12, 74, if (chosen) back else dim, "×", 0);
            ui.hit(x + table.w - 24, 60, 24, 28, .{ .remove_track = i });
        }
        for (0..Session.scenes) |scene| ui.drawCell(s, .{ .strip = i, .scene = scene }, color);
        const silent = strip.launched == null;
        g.frame(x, table.stops, table.w, 23, edge);
        g.center(.small, x + table.w / 2, table.stops + 11, if (silent) edge else dim, "■ STOP", 0);
        ui.hit(x, table.stops, table.w, 23, .{ .stop = i });
        if (ui.mixer == .levels) ui.drawStrip(strip, x) else ui.drawSlots(s, i, x);
    }
    const x = table.x(Session.max_strips);
    const w = Screen.width - 16 - x;
    g.center(.small, x + @divTrunc(w, 2), 74, dim, "SCENES", 0);
    for (0..Session.scenes) |scene| {
        const y = table.cells + @as(i32, @intCast(scene)) * table.cell_h;
        g.rect(x, y, w, 23, panel);
        g.center(.small, x + @divTrunc(w, 2), y + 11, bright, std.fmt.bufPrint(&buf, "▶ {d}", .{scene + 1}) catch "", 0);
        ui.hit(x, y, w, 23, .{ .scene = scene });
    }
    g.frame(x, table.stops, w, 23, edge);
    g.center(.small, x + @divTrunc(w, 2), table.stops + 11, dim, "■ ALL", 0);
    ui.hit(x, table.stops, w, 23, .stop_all);
    for ([_][]const u8{ "LEVELS", "EFFECTS" }, std.enums.values(Mixer), 0..) |label, m, i| ui.button(x, table.mixer + @as(i32, @intCast(i)) * 32, w, label, bright, ui.mixer == m, .{ .mixer = m });
    if (ui.drag == .cell and ui.drag.cell.moved) {
        const d = ui.drag.cell;
        g.rect(d.x - 50, d.y - 11, 100, 22, track_colors[d.from.strip]);
    }
    if (ui.drag == .slot and ui.drag.slot.moved) {
        const d = ui.drag.slot;
        const m = s.patch.find(d.from.id) orelse return;
        g.rect(d.x - 60, d.y - 10, 120, 20, edge);
        g.center(.small, d.x, d.y, bright, fit(m.title(), 18), 0);
    }
}
fn drawCell(ui: *Ui, s: *const Session, spot: Session.Spot, color: u32) void {
    const g = &ui.screen;
    const x = table.x(spot.strip);
    const y = table.cells + @as(i32, @intCast(spot.scene)) * table.cell_h;
    const chosen = std.meta.eql(spot, s.open);
    g.rect(x, y, table.w, 23, if (s.at(spot) == null) back else panel);
    ui.hit(x, y, table.w, 23, .{ .cell = spot });
    defer if (chosen) g.frame(x, y, table.w, 23, bright);
    const slot = s.at(spot) orelse return;
    const state = look(s, spot);
    if (state == .plays) {
        g.rect(x, y, table.w, 23, Screen.mix(panel, color, 1, 4));
        if (s.progress(spot)) |t| {
            const share_done = @mod(t, @as(f64, @floatFromInt(slot.clip.length()))) / @as(f64, @floatFromInt(slot.clip.length()));
            g.rect(x, y + 20, @intFromFloat(share_done * table.w), 3, color);
        }
    }
    const hot = state == .plays and chosen and s.recording();
    g.center(.body, x + 12, y + 11, if (hot) red else if (state == .waits) cv_color else if (state == .plays) color else dim, if (hot) "●" else "▶", 0);
    var buf: [32]u8 = undefined;
    const name = if (slot.clip.sequencer) styleName(slot.style, &buf) else if (slot.clip.count > 0) "PLAYED" else "EMPTY";
    g.text(.small, x + 26, y + 5, if (state == .plays) bright else color, fit(name, 14));
    ui.hit(x, y, 24, 23, .{ .launch = spot });
}
const slots = struct {
    const seen = 3;
    const h = 23;
};
/// The effects of a track, first to last.
fn drawSlots(ui: *Ui, s: *const Session, i: usize, x: i32) void {
    const g = &ui.screen;
    var room: [Session.longest]u32 = undefined;
    const all = s.chain(i, &room);
    const top = &ui.slot_tops[i];
    top.* = @min(top.*, all.len -| slots.seen);
    g.rect(x, table.mixer, table.w, 92, panel);
    for (all[top.*..@min(all.len, top.* + slots.seen)], 0..) |id, k| {
        const m = s.patch.find(id).?;
        const y = table.mixer + @as(i32, @intCast(k)) * slots.h;
        const off = m.off.load(.monotonic);
        g.rect(x + 1, y + 1, table.w - 2, slots.h - 2, deep);
        g.text(.small, x + 22, y + 6, if (off) dim else bright, fit(m.title(), 13));
        ui.hit(x, y, table.w, slots.h, .{ .slot = .{ .strip = i, .id = id } });
        ui.drawPower(x + 11, y + 11, off);
        ui.hit(x, y, 20, slots.h, .{ .power = id });
        g.center(.body, x + table.w - 10, y + 11, dim, "×", 0);
        ui.hit(x + table.w - 20, y, 20, slots.h, .{ .remove = id });
    }
    const y = table.mixer + slots.seen * slots.h;
    var buf: [32]u8 = undefined;
    const last = @min(all.len, top.* + slots.seen);
    g.text(.small, x + 8, y + 6, audio_color, if (all.len > slots.seen) std.fmt.bufPrint(&buf, "+ EFFECT  {d}-{d}/{d}", .{ top.* + 1, last, all.len }) catch "" else "+ EFFECT");
    ui.hit(x, y, table.w, slots.h, .{ .add_effect = i });
}
fn drawPower(ui: *Ui, x: i32, y: i32, off: bool) void {
    ui.screen.disc(@floatFromInt(x * 2), @floatFromInt(y * 2), 8, if (off) dim else teal, 1);
    if (off) ui.screen.disc(@floatFromInt(x * 2), @floatFromInt(y * 2), 5, deep, 1);
}
/// The knobs of the track's Channel module.
fn drawStrip(ui: *Ui, strip: *const Session.Strip, x: i32) void {
    const g = &ui.screen;
    const m = strip.channel;
    const params = Module.describe(.channel).params;
    const y = table.mixer;
    g.rect(x, y, table.w, 92, panel);
    for (0..2) |i| {
        const at = x + 26 + @as(i32, @intCast(i)) * 46;
        const p = &params[i];
        g.center(.small, at, y + 10, dim, p.name, 0);
        g.knob(at, y + 34, true, if (p.min < 0) share(p, 0) else 0, share(p, m.get(i)), edge, bright);
        ui.hit(at - 23, y, 46, 54, .{ .knob = .{ .id = m.id, .index = i } });
    }
    for ([_][]const u8{ "M", "S" }, [_]u32{ cv_color, audio_color }, 2..) |label, color, i| {
        ui.button(x + 6 + @as(i32, @intCast(i - 2)) * 46, y + 60, 40, label, color, m.get(i) == 1, .{ .choice = .{ .setting = .{ .id = m.id, .index = i }, .by = 1 } });
    }
    const loud: f32 = @min(1, @as(f32, @bitCast(m.level.load(.monotonic))));
    const h: i32 = @intFromFloat(loud * 80);
    g.rect(x + table.w - 14, y + 6, 8, 80, deep);
    g.rect(x + table.w - 14, y + 86 - h, 8, h, if (loud > 0.98) red else teal);
}

/// Sixteenths in sight: the clip and a little room to make it longer.
fn span(s: *const Session) i32 {
    const steps = length(s);
    return @divTrunc(steps + @divTrunc(steps, 8) + 16, 16) * 16;
}
fn drawClip(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    var buf: [96]u8 = undefined;
    const top = 426;
    g.text(.body, 16, top + 6, track_colors[s.open.strip], std.fmt.bufPrint(&buf, "{d} · {d}", .{ s.open.strip + 1, s.open.scene + 1 }) catch "");
    const slot = s.slot() orelse {
        ui.button(70, top, 110, "+ NEW CLIP", teal, false, .new_clip);
        g.rect(roll.x, roll.y, roll.w, roll.h, deep);
        g.text(.small, 16, 681, if (ui.status.len > 0) red else dim, if (ui.status.len > 0) ui.status else "This place is empty.");
        return;
    };
    const c = &slot.clip;
    const state = look(s, s.open);
    if (state == .plays) ui.button(70, top, 30, "■", teal, true, .{ .stop = s.open.strip }) else ui.button(70, top, 30, "▶", if (state == .waits) cv_color else teal, false, .{ .launch = s.open });
    ui.button(108, top, 60, "COPY", dim, false, .copy);
    ui.button(174, top, 70, "DELETE", dim, false, .delete);
    const seq: u32 = if (c.sequencer) dim else edge;
    ui.button(300, top, 24, "←", seq, false, .{ .style = -1 });
    var upper: [32]u8 = undefined;
    g.center(.body, 390, top + 13, if (c.sequencer) bright else dim, styleName(slot.style, &upper), 0);
    ui.button(456, top, 24, "→", seq, false, .{ .style = 1 });
    ui.button(488, top, 80, "NEW SEED", seq, false, .seed);
    ui.button(576, top, 100, "SEQUENCER", teal, c.sequencer, .sequencer);
    ui.button(684, top, 78, "SNAP 16", dim, s.snap, .snap);
    if (c.count > 0) ui.button(770, top, 112, "CLEAR PLAYED", red, false, .clear);
    ui.button(900, top, 26, "/2", dim, false, .{ .times = .half });
    ui.button(930, top, 26, "-", dim, false, .{ .longer = -1 });
    const steps: i32 = c.steps;
    g.center(.value, 998, top + 13, bright, std.fmt.bufPrint(&buf, "{d}.{d}.{d}", .{ @as(u32, @intCast(@divTrunc(steps, 16))), @as(u32, @intCast(@divTrunc(@mod(steps, 16), 4))), @as(u32, @intCast(@mod(steps, 4))) }) catch "", 0);
    ui.button(1040, top, 26, "+", dim, false, .{ .longer = 1 });
    ui.button(1070, top, 34, "×2", dim, false, .{ .times = .double });
    ui.drawRoll(s);
    var root: [192]u8 = undefined;
    const st = &c.settings;
    const foot = if (ui.status.len > 0) ui.status else std.fmt.bufPrint(&root, "{s} {s}  seed {d}  ·  Space plays  Return launches  R records  Tab turns the page  ·  audio {d:.1}%", .{ chrono.music.roots[st.root], chrono.music.catalog[st.scale].name, slot.seed, ui.load * 100 }) catch "";
    g.text(.small, 16, 681, if (ui.status.len > 0) red else dim, foot);
}
/// The time around the clip that is playing, just as the audio thread hears it.
fn drawRoll(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    const c = &s.slot().?.clip;
    const steps: i32 = c.steps;
    const seen = switch (ui.drag) {
        .length => |v| v,
        else => span(s),
    };
    const scale = @as(f64, roll.w * 2) / @as(f64, @floatFromInt(seen * Track.ticks_per_step));
    const end: i32 = @min(roll.w, @divTrunc(steps * roll.w, seen));
    g.rect(roll.x, roll.y, roll.w, roll.h, deep);
    g.rect(roll.x, roll.y, end, roll.h, panel);
    g.rect(roll.x, roll.y - 19, end, 15, edge);
    g.rect(roll.x + end - 4, roll.y - 19, 8, 15 + 4, teal);
    ui.hit(roll.x, roll.y - 22, roll.w, 22, .ruler);
    // Lines stay at least a few points apart.
    var grid: i32 = 1;
    while (@divTrunc(grid * roll.w, seen) < 12) grid *= 4;
    var i: i32 = 0;
    var buf: [16]u8 = undefined;
    while (i <= seen) : (i += grid) {
        const x = @divTrunc(i * roll.w * 2, seen);
        g.fine(roll.x * 2 + x, roll.y * 2, 1, roll.h * 2, if (@mod(i, 16) == 0) dim else edge);
        if (@mod(i, @max(16, grid)) == 0 and i < seen) g.text(.small, roll.x + @divTrunc(x, 2) + 3, roll.y - 18, if (i < steps) bright else dim, std.fmt.bufPrint(&buf, "{d}", .{@as(u32, @intCast(@divTrunc(i, 16))) + 1}) catch "");
    }
    const at = s.where();
    const long = c.length();
    const pass: i64 = if (at) |t| @intFromFloat(@floor(t / @as(f64, @floatFromInt(long)))) else 0;
    const start = pass * long;
    const written = ui.work.sequence(c, pass);
    const lane_h = roll.h / Track.lanes;
    for (0..Track.lanes) |lane| {
        const top: i32 = roll.y + @as(i32, @intCast(lane)) * lane_h;
        if (lane > 0) g.fine(roll.x * 2, top * 2, roll.w * 2, 1, edge);
        const off = c.silent >> @intCast(lane) & 1 != 0;
        g.text(.small, roll.x + 5, top + 2, if (off) edge else if (lane == s.lane()) lane_colors[lane] else dim, chrono.Pattern.names[lane]);
        if (off) g.text(.small, roll.x + 50, top + 2, dim, "off");
        ui.hit(roll.x, top, 80, 16, .{ .voice = lane });
        var lo: i32 = 127;
        var hi: i32 = 0;
        for (written) |n| if (n.lane == lane) {
            lo = @min(lo, n.pitch);
            hi = @max(hi, n.pitch);
        };
        for (c.notes()) |n| if (n.lane == lane) {
            lo = @min(lo, n.pitch);
            hi = @max(hi, n.pitch);
        };
        const now = if (at) |t| t - @as(f64, @floatFromInt(start)) else null;
        for (written) |n| if (n.lane == lane) note(g, top, lo, hi, n.pitch, n.tick - start, @min(n.end - start, long), scale, now, Screen.mix(panel, lane_colors[lane], 60 + @as(u32, n.velocity), 187));
        for (c.notes()) |n| if (n.lane == lane) note(g, top, lo, hi, n.pitch, n.start, if (n.start < long) @min(n.start + n.length, long) else n.start + n.length, scale, now, if (n.start < long) bright else edge);
    }
    if (at) |t| g.fine(roll.x * 2 + @as(i32, @intFromFloat((t - @as(f64, @floatFromInt(start))) * scale)), roll.y * 2, 3, roll.h * 2, if (s.recording()) red else bright);
}
fn note(g: *Screen, top: i32, lo: i32, hi: i32, pitch: u7, start: i64, end: i64, scale: f64, now: ?f64, color: u32) void {
    const x: i32 = @intFromFloat(@as(f64, @floatFromInt(start)) * scale);
    const w: i32 = @intFromFloat(@max(5, @as(f64, @floatFromInt(end - start)) * scale - 2));
    if (x >= roll.w * 2) return;
    const y = top * 2 + 84 - @divTrunc((@as(i32, pitch) - lo) * 54, @max(1, hi - lo));
    const sounding = if (now) |t| t >= @as(f64, @floatFromInt(start)) and t < @as(f64, @floatFromInt(@max(end, start + 120))) else false;
    g.fine(roll.x * 2 + x, y, @min(w, roll.w * 2 - x), 8, if (sounding) 0xffffff else color);
}

const Test = struct {
    s: *Session,
    ui: *Ui,
    fn init() !Test {
        const s = try Session.create(std.testing.allocator, 48000);
        errdefer s.destroy();
        const ui = try std.testing.allocator.create(Ui);
        ui.* = .{};
        ui.draw(s);
        return .{ .s = s, .ui = ui };
    }
    fn deinit(t: Test) void {
        t.ui.deinit(std.testing.allocator);
        std.testing.allocator.destroy(t.ui);
        t.s.destroy();
    }
    /// The middle of the place where an action answers.
    fn spot(t: Test, action: Action) ![2]i32 {
        t.ui.draw(t.s);
        for (t.ui.hits[0..t.ui.count]) |h| if (std.meta.eql(h.action, action)) return .{ h.x + @divTrunc(h.w, 2), h.y + @divTrunc(h.h, 2) };
        return error.NotOnScreen;
    }
    fn click(t: Test, action: Action) !void {
        const p = try t.spot(action);
        t.ui.down(t.s, p[0], p[1], 1);
        t.ui.up(t.s, p[0], p[1]);
    }
    fn pullTo(t: Test, from: Action, to: Action) !void {
        const a = try t.spot(from);
        const b = try t.spot(to);
        t.ui.down(t.s, a[0], a[1], 1);
        t.ui.move(t.s, b[0], b[1]);
        t.ui.draw(t.s);
        t.ui.up(t.s, b[0], b[1]);
    }
};
const equal = std.testing.expectEqual;
const expect = std.testing.expect;

test "every knob in sight reaches both ends, and every choice comes around" {
    try turnAll(0);
}
test "so do those of the second quarter of the modules" {
    try turnAll(1);
}
test "so do those of the third quarter" {
    try turnAll(2);
}
test "so do those of the last quarter" {
    try turnAll(3);
}
/// In four parts, which can run at the same time.
fn turnAll(part: usize) !void {
    const t = try Test.init();
    defer t.deinit();
    for (std.enums.values(Module.Kind), 0..) |kind, k| {
        if (k % 4 != part) continue;
        const m = if (kind == .track) t.s.strip().module else try t.s.addModule(kind, 2);
        t.ui.draw(t.s);
        t.ui.scroll_x = 0;
        t.ui.place(t.s);
        t.ui.scroll_y = t.ui.box(m.id).?.row * @as(i32, row_h + 4);
        t.ui.scroll_x = t.ui.box(m.id).?.x - 8;
        for (Module.describe(kind).params, 0..) |*p, i| {
            if (p.hidden) continue;
            // A drum rack shows one pad at a time.
            if (kind == .drums) m.chosen = @intCast(i % Drum.pads);
            const setting = Setting{ .id = m.id, .index = i };
            if (p.labels) |labels| {
                const start = m.get(i);
                for (labels) |_| try t.click(.{ .choice = .{ .setting = setting, .by = 1 } });
                try equal(start, m.get(i));
                continue;
            }
            const at = try t.spot(.{ .knob = setting });
            t.ui.down(t.s, at[0], at[1], 1);
            t.ui.move(t.s, at[0] + 5000, at[1]);
            try equal(p.max, m.get(i));
            t.ui.move(t.s, at[0] - 5000, at[1]);
            try equal(p.min, m.get(i));
            t.ui.up(t.s, at[0], at[1]);
            t.ui.move(t.s, at[0], at[1]);
            try equal(p.min, m.get(i));
            t.ui.down(t.s, at[0], at[1], 2);
            try equal(p.initial, m.get(i));
        }
        if (kind != .track) try t.s.removeModule(m.id);
    }
}
test "a plugin is found by its name, loaded, and shows its own knobs" {
    const t = try Test.init();
    defer t.deinit();
    try t.click(.palette);
    try t.click(.plugins);
    const all = t.ui.plugins.?;
    const i = for (all, 0..) |*e, i| {
        if (std.mem.eql(u8, e.name.text(), "AULowpass")) break i;
    } else return error.NotInstalled;
    for ("Lowpaxx") |ch| try expect(t.ui.key(t.s, ch));
    try std.testing.expectError(error.NotOnScreen, t.spot(.{ .load = i }));
    for (0..2) |_| try expect(t.ui.key(t.s, 0x7f));
    // Between the names it stays open. A space does not start playback.
    try t.click(.palette_back);
    try expect(t.ui.palette);
    try expect(t.ui.key(t.s, ' '));
    try expect(!t.s.engine.playing.load(.monotonic));
    // The wheel cannot leave the list.
    t.ui.wheel(t.s, 600, 200, 0, 5000);
    t.ui.wheel(t.s, 600, 200, 0, -5000);
    t.ui.wheel(t.s, 600, 200, 0, 5000);
    const count = t.s.patch.modules.items.len;
    try t.click(.{ .load = i });
    try expect(!t.ui.palette);
    try equal(count + 1, t.s.patch.modules.items.len);
    const m = t.s.patch.modules.items[count];
    const p = m.state.plugin;
    const setting = Setting{ .id = m.id, .index = Plugin.first_knob + 1 };
    try t.click(.{ .learn = setting });
    try equal(1, p.learning);
    try t.click(.{ .learn = setting });
    try equal(null, p.learning);
    try t.click(.{ .edit = m.id });
    try equal(m.id, t.ui.asked);
    // Escape closes the menu.
    try t.click(.palette);
    try expect(t.ui.key(t.s, 0x1b));
    try expect(!t.ui.palette);
}
test "an effect from the menu goes in front of the channel, in sight, and leaves no gap" {
    const t = try Test.init();
    defer t.deinit();
    const channel = t.s.strip().channel;
    const count = t.s.patch.cables.items.len;
    const old = for (t.s.patch.cables.items) |c| {
        if (c.to == channel.id) break c;
    } else unreachable;
    var ids: [2]u32 = undefined;
    for ([_]Module.Kind{ .echo, .limiter }, &ids) |kind, *id| {
        try t.click(.palette);
        try t.click(.{ .add = kind });
        id.* = t.s.patch.modules.items[t.s.patch.modules.items.len - 1].id;
        const at = try t.spot(.{ .title = id.* });
        try expect(at[0] >= 0 and at[0] < Screen.width);
        const b = t.ui.box(id.*).?;
        try expect(b.x >= 0 and b.x + b.w <= Screen.width);
    }
    // The second one follows the first.
    for ([_]Patch.Cable{ .{ .from = old.from, .output = 0, .to = ids[0], .input = 0 }, .{ .from = ids[0], .output = 0, .to = ids[1], .input = 0 }, .{ .from = ids[1], .output = 0, .to = channel.id, .input = 0 } }) |want| {
        for (t.s.patch.cables.items) |c| {
            if (std.meta.eql(c, want)) break;
        } else return error.NoCable;
    }
    try equal(count + 2, t.s.patch.cables.items.len);
    for (ids) |id| try t.s.removeModule(id);
    try equal(count, t.s.patch.cables.items.len);
    for (t.s.patch.cables.items) |c| {
        if (std.meta.eql(c, old)) break;
    } else return error.NoCable;
}
test "the mixer adds effects to a track, moves them, switches them off and opens them" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    try t.click(.view);
    try t.click(.{ .add_track = .synth });
    try t.click(.{ .mixer = .effects });
    const before = s.patch.cables.items.len;
    var room: [Session.longest]u32 = undefined;
    for ([_]Module.Kind{ .eq8, .chorus, .crystal_caves, .twin_delay }) |kind| {
        try t.click(.{ .add_effect = 1 });
        // Only effects are offered here.
        try std.testing.expectError(error.NotOnScreen, t.spot(.{ .add = .analog }));
        try t.click(.{ .add = kind });
        try expect(!t.ui.palette and t.ui.view == .grid);
    }
    try equal(before + 4, s.patch.cables.items.len);
    const kinds = struct {
        fn f(x: *const Session, i: usize, want: []const Module.Kind) !void {
            var r: [Session.longest]u32 = undefined;
            const all = x.chain(i, &r);
            try equal(want.len, all.len);
            for (want, all) |k, id| try equal(k, x.patch.find(id).?.kind);
        }
    }.f;
    try kinds(s, 1, &.{ .eq8, .chorus, .crystal_caves, .twin_delay });
    try equal(0, s.chain(0, &room).len);
    var ids: [4]u32 = undefined;
    @memcpy(&ids, s.chain(1, &room));
    // Three are in sight, the last ones first.
    try std.testing.expectError(error.NotOnScreen, t.spot(.{ .slot = .{ .strip = 1, .id = ids[0] } }));
    t.ui.wheel(s, table.x(1) + 5, table.mixer + 5, 0, -40);
    const slot = struct {
        fn f(strip: usize, id: u32) Action {
            return .{ .slot = .{ .strip = strip, .id = id } };
        }
    }.f;
    // Down, up, to the end, and over to the other track.
    try t.pullTo(slot(1, ids[0]), slot(1, ids[1]));
    try kinds(s, 1, &.{ .chorus, .eq8, .crystal_caves, .twin_delay });
    try t.pullTo(slot(1, ids[2]), slot(1, ids[1]));
    try kinds(s, 1, &.{ .crystal_caves, .chorus, .eq8, .twin_delay });
    try t.pullTo(slot(1, ids[1]), .{ .add_effect = 1 });
    try kinds(s, 1, &.{ .crystal_caves, .eq8, .twin_delay, .chorus });
    try t.pullTo(slot(1, ids[0]), .{ .add_effect = 0 });
    try kinds(s, 1, &.{ .crystal_caves, .twin_delay, .chorus });
    try kinds(s, 0, &.{.eq8});
    try equal(0, s.stripOf(ids[0]));
    try t.pullTo(slot(1, ids[3]), slot(0, ids[0]));
    try kinds(s, 0, &.{ .twin_delay, .eq8 });
    try equal(before + 4, s.patch.cables.items.len);
    try t.click(.{ .power = ids[3] });
    try expect(s.patch.find(ids[3]).?.off.load(.monotonic));
    try t.click(.{ .remove = ids[0] });
    try kinds(s, 0, &.{.twin_delay});
    // A double click shows its panel, where it can be switched on again.
    const at = try t.spot(slot(0, ids[3]));
    t.ui.down(s, at[0], at[1], 2);
    t.ui.up(s, at[0], at[1]);
    try expect(t.ui.view == .rack);
    _ = try t.spot(.{ .title = ids[3] });
    try t.click(.{ .power = ids[3] });
    try expect(!s.patch.find(ids[3]).?.off.load(.monotonic));
}
test "pads are chosen, played, and get another synth" {
    const t = try Test.init();
    defer t.deinit();
    t.ui.scroll_y = 2 * (row_h + 4);
    const rack_id = for (t.s.patch.modules.items) |m| {
        if (m.kind == .drums) break m.id;
    } else unreachable;
    const m = t.s.patch.find(rack_id).?;
    try t.click(.{ .pad = .{ .id = m.id, .index = 5 } });
    try equal(5, m.chosen);
    try equal(1 << 5, m.poked.load(.monotonic));
    // Once around: every synth, and the empty pad.
    const start = t.s.patch.onPad(m.id, 5).?.kind;
    var empty: usize = 0;
    for (0..drums.count + 1) |_| {
        try t.click(.{ .synth = .{ .id = m.id, .by = 1 } });
        const synth = t.s.patch.onPad(m.id, 5) orelse {
            empty += 1;
            continue;
        };
        // All of its knobs fit into the panel.
        t.ui.place(t.s);
        const b = t.ui.box(m.id).?;
        const params = Module.describe(synth.kind).params;
        var cells: [128]Cell = undefined;
        try expect(pads.synth + arrange(params[0 .. params.len - 1], &cells)[1] * unit <= b.w);
        for (cells[0..1]) |c| if (params[c.index].labels == null) {
            _ = try t.spot(.{ .knob = .{ .id = synth.id, .index = c.index } });
        };
    }
    try equal(1, empty);
    try equal(start, t.s.patch.onPad(m.id, 5).?.kind);
}
test "cables are drawn, moved and pulled out with the mouse" {
    const t = try Test.init();
    defer t.deinit();
    const cables = &t.s.patch.cables;
    const before = cables.items.len;
    try t.click(.palette);
    try t.click(.{ .add = .string });
    const string = t.s.patch.modules.items[t.s.patch.modules.items.len - 1];
    try equal(.string, string.kind);
    const pitch = Action{ .jack = .{ .id = string.id, .output = false, .index = 0 } };
    const gate = Action{ .jack = .{ .id = string.id, .output = false, .index = 1 } };
    // From an input back to an output works as well.
    const voices = t.s.patch.modules.items[1];
    try equal(.voices, voices.kind);
    t.ui.scroll_x = 0;
    const source = try t.spot(.{ .jack = .{ .id = voices.id, .output = true, .index = 0 } });
    try t.s.connect(.{ .from = voices.id, .output = 0, .to = string.id, .input = 0 });
    try equal(before + 1, cables.items.len);
    t.ui.scroll(t.s, 5000, 0);
    try t.pullTo(pitch, gate);
    try equal(before + 1, cables.items.len);
    try equal(1, cables.items[before].input);
    // Letting go over nothing takes the cable away.
    try t.pullTo(gate, .play);
    try equal(before, cables.items.len);
    // Notes do not fit into a pitch jack.
    t.ui.scroll_x = 0;
    try t.pullTo(.{ .jack = .{ .id = t.s.strip().module.id, .output = true, .index = 0 } }, .{ .jack = .{ .id = voices.id, .output = true, .index = 0 } });
    try equal(before, cables.items.len);
    try expect(t.ui.status.len > 0);
    try expect(source[0] > 0);
    // Removing a module takes its cables along. The track has no cross.
    try t.click(.{ .remove = voices.id });
    try expect(cables.items.len < before);
    try std.testing.expectError(error.NotOnScreen, t.spot(.{ .remove = t.s.strip().module.id }));
}
test "a module moves to where its title is dropped" {
    const t = try Test.init();
    defer t.deinit();
    const voices = t.s.places.items[1].id;
    const from = try t.spot(.{ .title = voices });
    t.ui.down(t.s, from[0], t.ui.box(voices).?.y + 6, 1);
    t.ui.move(t.s, 2, rack.y + row_h + 20);
    t.ui.draw(t.s);
    t.ui.up(t.s, 2, rack.y + row_h + 20);
    t.ui.place(t.s);
    try equal(1, t.ui.box(voices).?.row);
    try equal(8, t.ui.box(voices).?.x);
}
test "clips are created and get any length by button and by ruler" {
    const t = try Test.init();
    defer t.deinit();
    t.ui.view = .grid;
    const spot = Session.Spot{ .strip = 0, .scene = 3 };
    try t.click(.{ .cell = spot });
    try expect(t.s.slot() == null);
    try t.click(.new_clip);
    try equal(spot, t.s.open);
    const c = &t.s.slot().?.clip;
    try equal(16, c.steps);
    try t.click(.{ .longer = 1 });
    try equal(17, c.steps);
    try t.click(.{ .times = .double });
    try equal(34, c.steps);
    // The handle goes where the mouse is.
    const steps = span(t.s);
    t.ui.down(t.s, roll.x + @divTrunc(7 * roll.w, steps), roll.y - 10, 1);
    try equal(7, c.steps);
    t.ui.move(t.s, roll.x + @divTrunc(21 * roll.w, steps) + 1, roll.y - 10);
    try equal(21, c.steps);
    t.ui.up(t.s, 0, 0);
    for (0..12) |_| try t.click(.{ .times = .double });
    try equal(Track.Clip.max_steps, c.steps);
    for (0..12) |_| try t.click(.{ .times = .half });
    try equal(1, c.steps);
    // Copies fill the track. A deleted clip leaves its place empty.
    for (0..Session.scenes - 2) |_| try t.click(.copy);
    try equal(1, t.s.slot().?.clip.steps);
    try t.click(.copy);
    try expect(t.ui.status.len > 0);
    try t.click(.delete);
    try expect(t.s.slot() == null);
}
test "the grid launches clips and scenes, moves clips and mixes tracks" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const here = Session.Spot{ .strip = 1, .scene = 2 };
    try t.click(.view);
    try expect(t.ui.view == .grid);
    try t.click(.{ .add_track = .synth });
    try equal(2, s.strips.items.len);
    s.show(here);
    try t.click(.new_clip);
    try t.click(.{ .launch = here });
    try equal(2, s.strips.items[1].launched);
    try expect(s.engine.playing.load(.monotonic));
    // The empty place on the first track stops it.
    try t.click(.{ .scene = 2 });
    try expect(s.strips.items[0].launched == null);
    try t.click(.{ .scene = 0 });
    try equal(0, s.strips.items[0].launched);
    try expect(s.strips.items[1].launched == null);
    const to = Session.Spot{ .strip = 0, .scene = 5 };
    const a = try t.spot(.{ .cell = here });
    const b = try t.spot(.{ .cell = to });
    t.ui.down(s, a[0], a[1], 1);
    t.ui.move(s, b[0], b[1]);
    t.ui.draw(s);
    t.ui.up(s, b[0], b[1]);
    try expect(s.at(here) == null and s.at(to) != null);
    try equal(to, s.open);
    const first = s.strips.items[0].channel;
    const second = s.strips.items[1].channel;
    try t.click(.{ .choice = .{ .setting = .{ .id = second.id, .index = 3 }, .by = 1 } });
    try equal(1, first.get(4));
    try equal(0, second.get(4));
    // A track takes its solo along.
    try t.click(.{ .remove_track = 1 });
    try equal(1, s.strips.items.len);
    try equal(0, first.get(4));
    try std.testing.expectError(error.NotOnScreen, t.spot(.{ .remove_track = 0 }));
    for (1..Session.max_strips) |_| try t.click(.{ .add_track = .synth });
    try t.click(.{ .add_track = .synth });
    try expect(t.ui.status.len > 0);
    try t.click(.view);
    t.ui.draw(s);
    try expect(t.ui.scroll_y > 0);
    try expect(t.ui.box(s.strip().module.id).?.y < rack.y + 200);
}
test "a lane can be left out of the sequence" {
    const t = try Test.init();
    defer t.deinit();
    const c = &t.s.slot().?.clip;
    const before = t.ui.work.sequence(c, 0).len;
    try t.click(.{ .voice = 3 });
    const after = t.ui.work.sequence(c, 0);
    try expect(after.len > 0 and after.len < before);
    for (after) |n| try expect(n.lane != 3);
    try t.click(.{ .voice = 3 });
    try equal(before, t.ui.work.sequence(c, 0).len);
}
test "keys and buttons play, record and change the style" {
    const t = try Test.init();
    defer t.deinit();
    try t.click(.play);
    try expect(t.s.engine.playing.load(.monotonic));
    try expect(t.ui.key(t.s, ' '));
    try expect(!t.s.engine.playing.load(.monotonic));
    try t.click(.record);
    try expect(t.s.recording() and t.s.engine.playing.load(.monotonic));
    try t.click(.play);
    try expect(!t.s.recording());
    for (0..Track.lanes) |_| try t.click(.lane);
    try equal(0, t.s.lane());
    // Every style draws, and going once around the list returns to the start.
    const first = t.s.slot().?.style;
    for (1..std.enums.values(chrono.Flavor.Id).len) |_| {
        try expect(t.ui.key(t.s, 0xf703));
        try expect(t.s.slot().?.style != .free);
        t.ui.draw(t.s);
    }
    try equal(first, t.s.slot().?.style);
}
