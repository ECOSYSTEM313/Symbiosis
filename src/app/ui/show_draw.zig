//! The left column always shows the running order. The cue in progress
//! stays on the right while the performer lines up another launch.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Timeline = Session.Timeline;
const Cue = Timeline.SetList.Cue;
const Show = Ui.Show;
const Label = @import("../../rack/label.zig");
const style = @import("style.zig");
const Area = style.Area;
const Text = []const u8;
const amber = style.cv;
const mint = style.teal;

fn button(ui: *Ui, x: i32, y: i32, w: i32, text: Text, color: u32, action: Show.Action) void {
    ui.plate(x, y, w, 30, .body, text, color, false, .{ .set_list = action });
}
fn name(c: *const Cue) Text {
    return if (c.title.len == 0) "Untitled section" else c.title.text();
}
fn mode(c: *const Cue) Text {
    return switch (c.transition) {
        .through => "CONTINUE",
        .loop => "LOOP",
        .stop => "STOP",
    };
}
fn count(c: *const Cue) Text {
    return switch (c.count) {
        0 => "NO COUNT",
        1 => "1 BAR",
        else => "2 BARS",
    };
}
fn big(points: i32) usize {
    return @intCast(@max(1, @divTrunc(points, 16)));
}
fn order(ui: *Ui, s: *const Session, w: i32, active: u32, queued: u32) void {
    const g = &ui.screen;
    const rows = s.time.set.all();
    const i = Show.index(ui, s);
    var buf: [160]u8 = undefined;
    g.rect(0, 64, w, g.h - 180, style.deep);
    g.rect(w - 1, 64, 1, g.h - 180, style.edge);
    g.text(.small, 22, 81, style.dim, style.print(&buf, "RUNNING ORDER   {d} / {d}", .{ @min(i + 1, rows.len), rows.len }));
    const editing = !ui.view_locked and active == 0 and queued == 0 and !ui.map.on;
    if (editing) {
        button(ui, w - 182, 72, 77, "+ HERE", mint, .add);
        button(ui, w - 98, 72, 82, "+ MARKS", mint, .marks);
    }
    const top = @min(ui.set_list.top, rows.len -| Show.visible(ui));
    const width = w - 32;
    for (rows[top..@min(rows.len, top + Show.visible(ui))], top..) |*c, n| {
        const y: i32 = 114 + @as(i32, @intCast(n - top)) * Show.row_h;
        const color: u32 = if (c.id == queued) amber else if (c.id == active) mint else if (n == i) style.bright else style.dim;
        g.rect(16, y, width, 50, if (n == i) style.raised else style.panel);
        if (n == i or active == c.id or queued == c.id) g.rect(16, y, 3, 50, color);
        g.text(.value, 29, y + 17, color, style.print(&buf, "{d:0>2}", .{n + 1}));
        g.text(.value, 62, y + 7, color, style.fit(name(c), @intCast(@divFloor(w - 152, 8))));
        const b = s.time.meters.at(c.at);
        const key = if (c.key.len > 0) style.fit(c.key.text(), 8) else "—";
        g.text(.small, 62, y + 28, style.dim, style.fit(style.print(&buf, "Bar {d}.{d}   {s}   {s}", .{ b.number + 1, b.beat(c.at) + 1, key, mode(c) }), style.small(w - 154)));
        ui.hit(16, y, width - 68, 50, .{ .set_list = .{ .select = c.id } });
        ui.plate(w - 81, y + 8, 56, 34, .body, if (c.id == queued) "QUEUED" else if (c.id == active) "ON AIR" else "▶ GO", color, c.id == queued or c.id == active, .{ .set_list = .{ .launch = c.id } });
    }
    if (rows.len == 0) {
        g.text(.body, 24, 135, style.bright, "Start with a timeline marker or the playhead.");
        g.text(.body, 24, 160, style.dim, "Each section can appear more than once.");
    } else if (editing) {
        const bw = @divTrunc(width - 18, 4);
        for ([_]Text{ "MOVE UP", "MOVE DOWN", "DUPLICATE", "REMOVE" }, [_]Show.Action{ .up, .down, .repeat, .remove }, 0..) |title, action, k| {
            button(ui, 16 + @as(i32, @intCast(k)) * (bw + 6), g.h - 154, bw, title, if (k == 3) style.red else style.dim, action);
        }
    }
}
fn entry(ui: *Ui, c: *const Cue, field: Show.Field, x: i32, y: i32, w: i32, placeholder: Text) void {
    const writing = ui.typing == .set_entry and ui.typing.set_entry.id == c.id and ui.typing.set_entry.field == field;
    const value = if (writing) ui.text.text() else switch (field) {
        inline else => |f| @field(c, @tagName(f)).text(),
    };
    const g = &ui.screen;
    g.rect(x, y, w, 31, style.deep);
    g.frame(x, y, w, 31, if (writing) amber else style.edge);
    const cap = style.body(w - 24);
    var visible = value;
    if (writing) while (style.fit(visible, cap).len < visible.len) {
        visible = visible[style.fit(visible, 1).len..];
    };
    g.text(.body, x + 10, y + 9, if (writing) amber else if (value.len == 0) style.dim else style.bright, if (!writing and value.len == 0) placeholder else style.fit(visible, cap));
    if (writing) g.rect(x + 11 + @import("../screen.zig").measure(.body, visible, 0), y + 7, 1, 17, amber);
    ui.hit(x, y, w, 31, .{ .set_list = .{ .edit = field } });
}
fn editor(ui: *Ui, s: *const Session, c: *const Cue, x: i32, w: i32) void {
    const g = &ui.screen;
    const y = g.h - 274;
    var buf: [160]u8 = undefined;
    const n = Show.index(ui, s);
    const b = s.time.meters.at(c.at);
    g.text(.small, x, y, style.dim, style.print(&buf, "EDIT SECTION  {d:0>2}     BAR {d}.{d}     NAME / KEY / CUE", .{ n + 1, b.number + 1, b.beat(c.at) + 1 }));
    entry(ui, c, .title, x, y + 21, w - 134, "Section name");
    entry(ui, c, .key, x + w - 126, y + 21, 126, "Key");
    entry(ui, c, .cue, x, y + 59, w, "Performance cue");
    button(ui, x, y + 99, 123, style.print(&buf, "IN   {s}", .{count(c)}), style.dim, .count);
    button(ui, x + 131, y + 99, 143, style.print(&buf, "END   {s}", .{mode(c)}), mint, .transition);
    var room: [Label.room + 8]u8 = undefined;
    const idx = Show.backupIndex(s, c);
    const title = if (idx) |k| s.title(k, &room) else if (c.backup != 0) "MISSING" else "OFF";
    const available = if (idx) |k| Show.ready(s, k, c.at) else false;
    if (c.backup != 0 and !available) g.text(.small, x + 282, y + 133, style.red, "Check muted track and audio at start");
    button(ui, x + 282, y + 99, w - 282, style.print(&buf, "BACKUP   {s}", .{title}), if (c.backup != 0 and !available) style.red else style.dim, .backup_track);
}
fn details(ui: *Ui, s: *const Session, x: i32, w: i32, active: u32, queued: u32) void {
    const g = &ui.screen;
    const rows = s.time.set.all();
    if (rows.len == 0) {
        g.text(.stage, x, 124, style.bright, "Build your set");
        g.text(.value, x, 188, mint, "01    + MARKS adds the timeline markers in order.");
        g.text(.value, x, 222, mint, "02    Set the key, cue, count-in and ending for each.");
        g.text(.value, x, 256, mint, "03    Select a row and press Return to launch it.");
        g.text(.body, x, 321, style.dim, "Use MAP to assign a pedal. LOCK protects the running order.");
        return;
    }
    const selected = Show.index(ui, s);
    const sounding = s.time.set.index(active);
    const current = sounding orelse s.time.set.index(queued) orelse selected;
    const c = &rows[current];
    const now = if (sounding != null) @max(0, Timeline.place(s)) else c.at;
    const b = s.time.meters.at(now);
    const meter = Timeline.Meter.choices[b.meter];
    const live = sounding != null;
    const left = s.engine.click.left.load(.monotonic);
    const color: u32 = if (live) mint else amber;
    const backing = s.engine.backup.load(.acquire) != 0;
    var buf: [320]u8 = undefined;
    const label: Text = if (backing) "BACKUP MIX" else if (live) "ON AIR" else if (queued != 0 and left > 0) "COUNT IN" else "READY";
    g.spaced(.value, x, 88, color, style.print(&buf, "{s}  /  {d:0>2}", .{ label, current + 1 }), 1);
    const speed = if (live) s.engine.speed() else s.engine.course().at(@floatFromInt(c.at));
    g.text(.value, x + w - 282, 88, style.bright, style.print(&buf, "{d:.1} BPM    {d}/{d}    BAR {d}.{d}", .{ speed, meter.beats, meter.unit, b.number + 1, b.beat(now) + 1 }));
    g.text(.stage, x, 122, style.bright, style.fit(name(c), big(w - 148)));
    g.text(.stage, x + w - 130, 122, color, style.fit(c.key.text(), 8));
    const length = Show.end(s, c.at) - c.at;
    const elapsed = std.math.clamp(now - c.at, 0, @max(1, length));
    g.rect(x, 176, w, 4, style.edge);
    if (live and length > 0) g.rect(x, 176, @intCast(@divFloor(elapsed * w, length)), 4, color);
    const following = if (queued != 0 and live) s.time.set.index(queued) orelse current + 1 else if (selected != current) selected else current + 1;
    const next = if (following < rows.len) style.print(&buf, "{s}   {d:0>2}    {s}", .{ if (queued != 0 and live) "QUEUED" else if (selected != current) "SELECTED" else "NEXT", following + 1, name(&rows[following]) }) else "END OF SET";
    g.text(.value, x, 197, if (queued != 0) amber else style.dim, style.fit(next, @intCast(@divTrunc(w - 126, 8))));
    g.text(.small, x + w - 112, 198, color, mode(c));
    const writing = !ui.view_locked and !ui.map.on and active == 0 and queued == 0 and !ui.set_list.lyrics;
    const bottom = if (writing) g.h - 293 else g.h - 135;
    if (ui.set_list.lyrics) {
        Ui.Stage.panel(ui, s, .{ .x = x, .y = 230, .w = w, .h = bottom - 230 });
    } else {
        if (left > 0 and queued != 0) {
            g.text(.stage, x, 252, amber, style.print(&buf, "Count in   {d}", .{@divFloor(left + b.unit() - 1, b.unit())}));
        } else {
            const note = c.cue.text();
            if (note.len == 0) g.text(.value, x, 251, style.dim, if (writing) "Add a cue below for the stage." else "No cue text");
            var rest = note;
            var y: i32 = 239;
            while (rest.len > 0 and y + 34 <= bottom) : (y += 39) {
                var part = style.fit(rest, big(w));
                if (part.len < rest.len) if (std.mem.findScalarLast(u8, part, ' ')) |p| if (p > 0) {
                    part = part[0..p];
                };
                g.text(.stage, x, y, style.bright, part);
                rest = std.mem.trimStart(u8, rest[part.len..], " ");
            }
        }
        if (writing) editor(ui, s, &rows[selected], x, w);
    }
}
pub fn draw(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    const a = s.engine.on_stage.load(.acquire);
    const q = s.engine.queued_section.load(.acquire);
    const backing = s.engine.backup.load(.acquire) != 0;
    g.rect(0, 0, g.w, g.h, style.back);
    g.rect(0, 0, g.w, 64, style.panel);
    g.spaced(.value, 24, 24, mint, "SET LIST", 2);
    const title = if (ui.exports.song.len == 0) "Untitled" else ui.exports.song;
    const sending = ui.cvOff(g.w - 484, 23);
    g.text(.body, 154, 25, style.dim, style.fit(title, style.body(g.w - @as(i32, if (sending) 664 else 570))));
    ui.button(g.w - 390, 19, 91, if (ui.set_list.lyrics) "CUES" else "LYRICS", style.bright, ui.set_list.lyrics, .{ .set_list = .lyrics });
    ui.button(g.w - 288, 19, 70, "MAP", style.audio, ui.map.on, .map);
    ui.button(g.w - 207, 19, 86, if (ui.view_locked) "LOCKED" else "LOCK", amber, ui.view_locked, .view_lock);
    button(ui, g.w - 110, 17, 88, "CLOSE", style.dim, .close);
    const list = std.math.clamp(@divTrunc(g.w * 37, 100), 370, 570);
    order(ui, s, list, a, q);
    details(ui, s, list + 32, g.w - list - 64, a, q);
    const step = @divTrunc(g.w - 80, 5);
    const controls = [_]Session.Remote.Show{ .previous, .next, .launch, .stop, .backup };
    const labels = [_]Text{ "← PREVIOUS", "NEXT →", "▶ LAUNCH", "■ STOP", if (backing) "LIVE MIX" else "BACKUP MIX" };
    for (controls, labels, 0..) |op, label, k| {
        const color: u32 = switch (op) {
            .launch => mint,
            .stop => style.red,
            .backup => amber,
            else => style.bright,
        };
        ui.plate(24 + @as(i32, @intCast(k)) * (step + 8), g.h - 99, step, 48, .value, label, color, op == .launch or (op == .backup and backing), .{ .set_list = .{ .control = op } });
    }
    const hint: Text = if (ui.map.on) "Select a section or a blue control, then move a pedal or button. Delete unlinks. Esc ends MAP." else if (ui.view_locked) "Locked    Arrows select    Return launches    Space stops    B switches mixes    Unlock to edit or leave" else "Arrows select    Return launches    Space plays / stops    Shift + arrows reorder    B switches mixes    Esc leaves";
    if (ui.map.on) Ui.Map.draw(ui, s);
    g.text(.body, 24, g.h - 33, if (ui.status.len > 0) amber else style.dim, style.fit(if (ui.status.len > 0) ui.status else hint, style.body(g.w - 48)));
}
