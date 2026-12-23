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
const Ui = @This();

const back = 0x0f1117;
const panel = 0x191c26;
const deep = 0x12141c;
const edge = 0x2d3242;
const dim = 0x8a91a6;
const bright = 0xe9ecf5;
const red = 0xff5d73;
const teal = 0x45dcc0;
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
    rack,
    title: u32,
    remove: u32,
    knob: Setting,
    choice: struct { setting: Setting, by: i32 },
    jack: Jack,
    clip: usize,
    new_clip,
    style: i32,
    seed,
    sequencer,
    snap,
    clear,
    longer: i32,
    times: enum { half, double },
    ruler,
};
const Hit = struct { x: i32, y: i32, w: i32, h: i32, action: Action };
const Drag = union(enum) {
    none,
    /// The setting as a share of the knob's way, before it snaps to a value.
    knob: struct { what: union(enum) { tempo, setting: Setting }, value: f32, x: i32, y: i32 },
    module: struct { id: u32, x: i32, y: i32, moved: bool },
    /// One end is plugged in. The other follows the mouse.
    cable: struct { end: Jack, x: i32, y: i32 },
    rack: struct { x: i32, y: i32 },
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
midi: ?*Midi = null,
work: Track.Lister = .{},
/// Device problems and refused cables.
status: []const u8 = "",
/// The share of time that audio takes.
load: f32 = 0,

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

const Cell = struct { x: i32, row: i32, index: usize };
/// Lays the settings out in two lines and returns how many units they take.
fn arrange(d: *const Module.Descriptor, cells: *[128]Cell) struct { []const Cell, i32 } {
    var total: i32 = 0;
    for (d.params) |*p| if (!p.hidden) {
        total += size(p);
    };
    var width = @divTrunc(total + 1, 2);
    while (true) : (width += 1) {
        var n: usize = 0;
        var x: i32 = 0;
        var row: i32 = 0;
        for (d.params, 0..) |*p, i| {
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
        const w = @max(arrange(d, &cells)[1], @as(i32, @intCast(d.in.len + d.out.len))) * unit + 8;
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
const slowest = 40;
const fastest = 240;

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
            error.TooManyCables => "No more notes cables fit into this jack.",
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
    if (action != .palette) ui.palette = false;
    switch (action) {
        .play => s.toggle(),
        .record => s.record(),
        .tempo => ui.drag = .{ .knob = .{ .what = .tempo, .value = (@as(f32, @floatFromInt(s.engine.tempo.load(.monotonic))) - slowest) / (fastest - slowest), .x = x, .y = y } },
        .lane => s.nextLane(),
        .midi_in => if (ui.midi) |m| m.nextInput(),
        .midi_out => if (ui.midi) |m| m.nextOutput(),
        .palette => ui.palette = !ui.palette,
        .add => |kind| ui.add(s, kind),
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
        },
        .jack => |j| ui.pull(s, j, x, y),
        .clip => |i| s.launch(i),
        .new_clip => ui.say(s.newClip()),
        .style => |by| s.nextStyle(by),
        .seed => s.newSeed(),
        .sequencer => s.toggleSequencer(),
        .snap => s.snap = !s.snap,
        .clear => s.clearPlayed(),
        .longer => |by| s.setLength(@as(i32, s.slot().clip.steps) + by),
        .times => |t| s.setLength(if (t == .half) @divTrunc(@as(i32, s.slot().clip.steps), 2) else @as(i32, s.slot().clip.steps) * 2),
        .ruler => {
            ui.drag = .{ .length = view(s) };
            ui.move(s, x, y);
        },
    }
}
fn add(ui: *Ui, s: *Session, kind: Module.Kind) void {
    // The shorter of the two rows in sight takes it.
    var ends: [Session.rows]i32 = @splat(0);
    ui.place(s);
    for (ui.boxes[0..ui.box_count]) |b| ends[b.row] = b.x + b.w + ui.scroll_x;
    const top: usize = @intCast(std.math.clamp(@divTrunc(ui.scroll_y + row_h / 2, row_h + 4), 0, Session.rows - 2));
    const row = if (ends[top + 1] < ends[top]) top + 1 else top;
    const m = s.addModule(kind, @intCast(row)) catch |e| return ui.say(e);
    ui.place(s);
    const b = ui.box(m.id).?;
    ui.scroll_x += @max(0, b.x + b.w + 8 - Screen.width);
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
/// The wheel only moves the rack while the mouse is over it.
pub fn wheel(ui: *Ui, s: *const Session, y: i32, dx: i32, dy: i32) void {
    if (y >= rack.y and y < rack.y + rack.h) ui.scroll(s, dx, dy);
}
pub fn key(s: *Session, ch: u16) bool {
    switch (ch) {
        ' ' => s.toggle(),
        'r', 'R' => s.record(),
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
    ui.drawRack(s);
    ui.drawTransport(s);
    ui.drawClip(s);
    if (ui.palette) ui.drawPalette();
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
    ui.button(544, 14, 196, std.fmt.bufPrint(&buf, "IN · {s}", .{if (ui.midi) |m| m.inputName() else "NO MIDI"}) catch "", dim, false, .midi_in);
    ui.button(750, 14, 196, std.fmt.bufPrint(&buf, "OUT · {s}", .{if (ui.midi) |m| m.outputName() else "NO MIDI"}) catch "", dim, false, .midi_out);
    ui.button(984, 14, 120, "+ MODULE", audio_color, ui.palette, .palette);
}
fn drawPalette(ui: *Ui) void {
    const g = &ui.screen;
    const kinds = std.enums.values(Module.Kind);
    const w = 330;
    const x = Screen.width - 16 - w;
    const rows: i32 = @intCast((kinds.len - 1) / 2);
    g.rect(x, 44, w, rows * 32 + 16, deep);
    g.frame(x, 44, w, rows * 32 + 16, edge);
    var i: i32 = 0;
    for (kinds) |kind| {
        // The track and its output are there already.
        if (kind == .track or kind == .out) continue;
        ui.button(x + 10 + @mod(i, 2) * 158, 54 + @divTrunc(i, 2) * 32, 152, Module.describe(kind).name, bright, false, .{ .add = kind });
        i += 1;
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
            g.center(.body, d.x, d.y, bright, Module.describe(m.kind).name, 0);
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
    g.text(.body, b.x + 8, b.y + 4, bright, d.name);
    const loud: f32 = @bitCast(m.level.load(.monotonic));
    g.rect(b.x + 1, b.y + 20, @intFromFloat(@min(1, @max(0, loud)) * @as(f32, @floatFromInt(b.w - 2))), 2, if (b.kind == .track) lane_colors[2] else teal);
    // Clicks on a panel's bare parts must not pan the rack.
    ui.rackHit(b.x, b.y, b.w, row_h, .{ .title = b.id });
    if (!s.fixed(b.id)) {
        g.center(.body, b.x + b.w - 12, b.y + 11, dim, "×", 0);
        ui.rackHit(b.x + b.w - 22, b.y, 22, 20, .{ .remove = b.id });
    }
    var cells: [128]Cell = undefined;
    for (arrange(d, &cells)[0]) |c| {
        const p = &d.params[c.index];
        const x = b.x + 4 + c.x * unit;
        const y = b.y + 24 + c.row * 54;
        const v = m.get(c.index);
        const setting = Setting{ .id = b.id, .index = c.index };
        if (p.labels) |labels| {
            g.center(.small, x + unit, y + 7, dim, p.name, 0);
            g.rect(x + 4, y + 17, 2 * unit - 8, 22, deep);
            g.frame(x + 4, y + 17, 2 * unit - 8, 22, edge);
            const word = labels[@intCast(v)];
            g.center(.small, x + unit, y + 28, bright, fit(word, 11), 0);
            g.center(.small, x + 10, y + 28, dim, "←", 0);
            g.center(.small, x + 2 * unit - 10, y + 28, dim, "→", 0);
            for ([_]i32{ -1, 1 }, [_]i32{ x, x + unit }) |by, left| ui.rackHit(left, y, unit, 48, .{ .choice = .{ .setting = setting, .by = by } });
            continue;
        }
        const turning = switch (ui.drag) {
            .knob => |k| k.what == .setting and std.meta.eql(k.what.setting, setting),
            else => false,
        };
        // While a knob turns, its value takes the place of its name.
        var buf: [16]u8 = undefined;
        g.center(.small, x + unit / 2, y + 7, if (turning) bright else dim, if (turning) std.fmt.bufPrint(&buf, "{d}", .{v}) catch "" else p.name, 0);
        g.knob(x + unit / 2, y + 31, true, if (p.min < 0) share(p, 0) else 0, share(p, v), edge, if (b.kind == .grain) lane_colors[1] else audio_color);
        ui.rackHit(x, y, unit, 50, .{ .knob = setting });
    }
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

/// Sixteenths in sight: the clip and a little room to make it longer.
fn view(s: *const Session) i32 {
    const steps: i32 = s.slot().clip.steps;
    return @divTrunc(steps + @divTrunc(steps, 8) + 16, 16) * 16;
}
fn drawClip(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    var buf: [96]u8 = undefined;
    const slot = s.slot();
    const c = &slot.clip;
    const top = 426;
    for (s.clips.items, 0..) |_, i| {
        const waits = s.waits(i);
        ui.button(16 + @as(i32, @intCast(i)) * 34, top, 30, std.fmt.bufPrint(&buf, "{d}", .{i + 1}) catch "", if (waits) cv_color else if (i == s.open) teal else dim, i == s.open and !waits, .{ .clip = i });
    }
    if (s.clips.items.len < Session.max_clips) ui.button(16 + @as(i32, @intCast(s.clips.items.len)) * 34, top, 30, "+", dim, false, .new_clip);
    const seq: u32 = if (c.sequencer) dim else edge;
    ui.button(300, top, 24, "←", seq, false, .{ .style = -1 });
    const name = @tagName(slot.style);
    var upper: [32]u8 = undefined;
    for (name, 0..) |ch, i| upper[i] = if (ch == '_') ' ' else std.ascii.toUpper(ch);
    g.center(.body, 390, top + 13, if (c.sequencer) bright else dim, upper[0..name.len], 0);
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
    var root: [96]u8 = undefined;
    const st = &c.settings;
    const foot = if (ui.status.len > 0) ui.status else std.fmt.bufPrint(&root, "{s} {s}  seed {d}  ·  Space plays  R records  N new seed  ·  audio {d:.1}%", .{ chrono.music.roots[st.root], chrono.music.catalog[st.scale].name, slot.seed, ui.load * 100 }) catch "";
    g.text(.small, 16, 681, if (ui.status.len > 0) red else dim, foot);
}
/// The time around the clip that is playing, just as the audio thread hears it.
fn drawRoll(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    const c = &s.slot().clip;
    const steps: i32 = c.steps;
    const seen = switch (ui.drag) {
        .length => |v| v,
        else => view(s),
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
    const length = c.length();
    const pass: i64 = if (at) |t| @intFromFloat(@floor(t / @as(f64, @floatFromInt(length)))) else 0;
    const start = pass * length;
    const written = ui.work.sequence(c, pass);
    const lane_h = roll.h / Track.lanes;
    for (0..Track.lanes) |lane| {
        const top: i32 = roll.y + @as(i32, @intCast(lane)) * lane_h;
        if (lane > 0) g.fine(roll.x * 2, top * 2, roll.w * 2, 1, edge);
        g.text(.small, roll.x + 5, top + 2, if (lane == s.lane()) lane_colors[lane] else dim, chrono.Pattern.names[lane]);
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
        for (written) |n| if (n.lane == lane) note(g, top, lo, hi, n.pitch, n.tick - start, @min(n.end - start, length), scale, now, Screen.mix(panel, lane_colors[lane], 60 + @as(u32, n.velocity), 187));
        for (c.notes()) |n| if (n.lane == lane) note(g, top, lo, hi, n.pitch, n.start, if (n.start < length) @min(n.start + n.length, length) else n.start + n.length, scale, now, if (n.start < length) bright else edge);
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
        t.ui.screen.deinit();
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
    const t = try Test.init();
    defer t.deinit();
    for (std.enums.values(Module.Kind)) |kind| {
        const m = if (kind == .track) t.s.track else try t.s.addModule(kind, 2);
        t.ui.draw(t.s);
        t.ui.scroll_y = 2 * (row_h + 4);
        t.ui.scroll_x = 0;
        t.ui.place(t.s);
        t.ui.scroll_x = if (t.ui.box(m.id)) |b| b.x - 8 else 0;
        for (Module.describe(kind).params, 0..) |*p, i| {
            if (p.hidden) continue;
            const setting = Setting{ .id = m.id, .index = i };
            if (p.labels) |labels| {
                for (labels) |_| try t.click(.{ .choice = .{ .setting = setting, .by = 1 } });
                try equal(p.initial, m.get(i));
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
    try t.pullTo(.{ .jack = .{ .id = t.s.track.id, .output = true, .index = 0 } }, .{ .jack = .{ .id = voices.id, .output = true, .index = 0 } });
    try equal(before, cables.items.len);
    try expect(t.ui.status.len > 0);
    try expect(source[0] > 0);
    // Removing a module takes its cables along. The track has no cross.
    try t.click(.{ .remove = voices.id });
    try expect(cables.items.len < before);
    try std.testing.expectError(error.NotOnScreen, t.spot(.{ .remove = t.s.track.id }));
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
    try t.click(.new_clip);
    try equal(1, t.s.open);
    const c = &t.s.slot().clip;
    try equal(16, c.steps);
    try t.click(.{ .longer = 1 });
    try equal(17, c.steps);
    try t.click(.{ .times = .double });
    try equal(34, c.steps);
    // The handle goes where the mouse is.
    const steps = view(t.s);
    t.ui.down(t.s, roll.x + @divTrunc(7 * roll.w, steps), roll.y - 10, 1);
    try equal(7, c.steps);
    t.ui.move(t.s, roll.x + @divTrunc(21 * roll.w, steps) + 1, roll.y - 10);
    try equal(21, c.steps);
    t.ui.up(t.s, 0, 0);
    for (0..12) |_| try t.click(.{ .times = .double });
    try equal(Track.Clip.max_steps, c.steps);
    for (0..12) |_| try t.click(.{ .times = .half });
    try equal(1, c.steps);
    try t.click(.{ .clip = 0 });
    try equal(0, t.s.open);
    while (t.s.clips.items.len < Session.max_clips) try t.click(.new_clip);
    try std.testing.expectError(error.NotOnScreen, t.spot(.new_clip));
}
test "keys and buttons play, record and change the style" {
    const t = try Test.init();
    defer t.deinit();
    try t.click(.play);
    try expect(t.s.engine.playing.load(.monotonic));
    try expect(key(t.s, ' '));
    try expect(!t.s.engine.playing.load(.monotonic));
    try t.click(.record);
    try expect(t.s.recording() and t.s.engine.playing.load(.monotonic));
    try t.click(.play);
    try expect(!t.s.recording());
    for (0..Track.lanes) |_| try t.click(.lane);
    try equal(0, t.s.lane());
    // Every style draws, and going once around the list returns to the start.
    const first = t.s.slot().style;
    for (1..std.enums.values(chrono.Flavor.Id).len) |_| {
        try expect(key(t.s, 0xf703));
        try expect(t.s.slot().style != .free);
        t.ui.draw(t.s);
    }
    try equal(first, t.s.slot().style);
}
