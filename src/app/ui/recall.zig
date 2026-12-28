//! Preview the actual take and the proposed timing above it. No clip edits until Keep.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Recall = @import("../recall.zig");
const Track = @import("../../rack/track.zig");
const style = @import("style.zig");
const Sound = @import("retrace.zig");
pub const Press = enum { open, hear, timing, copy, groove, idle, window, grid, less, more, straight, swing, new, merge, replace, duplicate, apply, cancel, forget };
const names = [_][]const u8{ "NEW CLIP", "MERGE", "REPLACE", "DUPLICATE" };
const modes = [_]Press{ .new, .merge, .replace, .duplicate };

/// Whether one of the two is open, that for notes or that for sound.
pub fn on(ui: *const Ui) bool {
    return ui.recall != null or ui.retrace != null;
}
pub fn close(ui: *Ui, s: *Session) void {
    Sound.close(ui, s);
    if (ui.recall) |r| {
        r.restore(s);
        s.engine.alloc.destroy(r);
    }
    ui.recall = null;
}
pub fn press(ui: *Ui, s: *Session, action: Press) void {
    if (ui.warp_edit != null) return;
    // The second press keeps what the first one has shown.
    if (ui.retrace != null) return if (action == .open) Sound.press(ui, s, .apply, 0);
    if (action == .open and ui.recall == null and (ui.master or s.strip().sort() != .midi)) return Sound.open(ui, s);
    if ((action == .open or action == .timing) and ui.recall == null) {
        if (ui.master or s.strip().sort() != .midi) {
            ui.status = "Select the MIDI track you played.";
            return;
        }
        const take = s.engine.alloc.create(Recall) catch |err| return ui.say(err);
        take.* = .{};
        ui.status = "";
        (if (action == .timing) take.readClip(s) else take.read(s)) catch |err| {
            s.engine.alloc.destroy(take);
            return ui.say(err);
        };
        ui.recall = take;
        return;
    }
    const r = ui.recall orelse return;
    const o = &r.options;
    if (r.editing) switch (action) {
        .forget, .open, .new, .replace, .window => return,
        else => {},
    };
    ui.status = "";
    switch (action) {
        .timing => return,
        .hear => {
            if (r.listening) r.restore(s) else r.hear(s) catch |err| return ui.say(err);
            return;
        },
        .copy => {
            if (r.count == 0) {
                ui.status = "Choose some notes to copy their timing.";
                return;
            }
            ui.groove = Recall.Groove.from(r);
            o.groove = null;
            ui.status = "Timing copied. Open another passage and use G to try it there.";
        },
        .groove => {
            if (o.groove != null) o.groove = null else if (ui.groove) |g| {
                o.groove = g;
                o.grid = 0;
            } else {
                ui.status = "Copy timing from your source notes first.";
                return;
            }
        },
        .idle => return,
        .cancel => return close(ui, s),
        .forget => {
            if (s.strip().module.id == r.track and s.strip().sort() == .midi) s.strip().module.state.track.performance.forget();
            close(ui, s);
            ui.status = "Cleared recent MIDI on this track. Saved clips are unchanged.";
            return;
        },
        .apply, .open => {
            // A mapped button can keep a new take on its second press. Replacing
            // a clip always requires the explicit Keep action.
            if (action == .open and o.mode != .new) return;
            const editing = r.editing;
            r.apply(s) catch |err| return ui.say(err);
            close(ui, s);
            if (!ui.view_locked) {
                if (!s.time.front and ui.workspace.mode != .clip) ui.visit(s, .grid);
                ui.tab = .clip;
                ui.low = true;
                if (ui.auto.on) ui.automate(s, false);
                ui.unroll(s, true);
            }
            ui.status = if (editing) "Timing applied. Undo restores your original timing." else "Captured MIDI. Undo restores the previous edit.";
            return;
        },
        .window => o.window = (o.window + 1) % Recall.windows.len,
        .grid => {
            o.groove = null;
            o.grid = (o.grid + 1) % Recall.grids.len;
        },
        .less => o.strength -|= 10,
        .more => o.strength = @min(100, o.strength + 10),
        .straight => o.swing -|= 10,
        .swing => {
            if (o.grid == 0) o.grid = 3;
            o.groove = null;
            o.swing = @min(100, o.swing + 10);
        },
        .new => o.mode = .new,
        .merge => o.mode = .merge,
        .replace => o.mode = .replace,
        .duplicate => o.mode = .duplicate,
    }
    r.preview();
    if (r.listening) r.hear(s) catch |err| {
        r.restore(s);
        ui.say(err);
    };
}
pub fn key(ui: *Ui, s: *Session, ch: u16) void {
    if (ui.retrace != null) return Sound.key(ui, s, ch);
    const action: Press = switch (ch) {
        0x1b => .cancel,
        '\r', 3 => .apply,
        '1'...'4' => modes[ch - '1'],
        'b', 'B' => .window,
        'c', 'C' => .copy,
        'g', 'G' => .groove,
        'q', 'Q' => .grid,
        '[', 0xf702 => .less,
        ']', 0xf703 => .more,
        '-', 0xf701 => .straight,
        '+', '=', 0xf700 => .swing,
        0x7f, 8 => .forget,
        ' ' => .hear,
        else => return,
    };
    press(ui, s, action);
}
fn button(ui: *Ui, x: i32, y: i32, w: i32, text: []const u8, lit: bool, action: Press) void {
    ui.small(x, y, w, 24, text, if (action == .replace or action == .forget) style.red else style.teal, lit, .{ .recall = action });
}
fn pos(t: u32, span: u32) i32 {
    return @intCast(t * 612 / @max(1, span));
}
pub fn draw(ui: *Ui, s: *const Session) void {
    if (ui.retrace != null) return Sound.draw(ui, s);
    const r = ui.recall orelse return;
    const o = r.options;
    const g = &ui.screen;
    const x = @divTrunc(g.w - 656, 2);
    const y = @divTrunc(g.h - 350, 2);
    ui.count = 0;
    ui.hit(0, 0, g.w, g.h, .{ .recall = .cancel });
    ui.hit(x, y, 656, 350, .{ .recall = .idle });
    g.rect(x, y, 656, 350, style.panel);
    g.frame(x, y, 656, 350, style.teal);
    var buf: [128]u8 = undefined;
    g.text(.body, x + 20, y + 16, style.bright, if (r.editing) "NOTE TIMING" else "RECALL MIDI");
    g.text(.small, x + 152, y + 17, style.dim, style.print(&buf, "{d} notes   {d} controls   {d}/{d}{s}", .{ r.count, r.moves, Session.Timeline.Meter.choices[r.meters.at(r.base).meter].beats, Session.Timeline.Meter.choices[r.meters.at(r.base).meter].unit, if (r.held) "    Keys held" else "" }));
    if (r.editing) {
        g.text(.small, x + 20, y + 50, style.teal, if (r.selection) "Selected notes" else "Whole lane");
    } else button(ui, x + 20, y + 44, 116, style.print(&buf, "B   {d} BARS", .{Recall.windows[o.window]}), false, .window);
    button(ui, x + 144, y + 44, 120, style.print(&buf, "Q   {s}", .{if (o.groove != null) "Groove" else Recall.labels[o.grid]}), o.grid != 0 or o.groove != null, .grid);
    button(ui, x + 280, y + 44, 26, "-", false, .less);
    g.text(.small, x + 315, y + 50, style.bright, style.print(&buf, "Amount {d}%", .{o.strength}));
    button(ui, x + 417, y + 44, 26, "+", false, .more);
    button(ui, x + 471, y + 44, 26, "-", false, .straight);
    g.text(.small, x + 507, y + 50, style.bright, style.print(&buf, "Swing {d}%", .{o.swing}));
    button(ui, x + 610, y + 44, 26, "+", false, .swing);
    button(ui, x + 510, y + 10, 126, if (r.listening) "SPACE   BACK" else "SPACE   HEAR", r.listening, .hear);
    const left = x + 22;
    const top = y + 82;
    g.rect(left - 2, top, 616, 124, style.deep);
    var at: u32 = 0;
    while (at < r.duration) {
        const b = r.meters.at(r.base + at);
        g.rect(left + pos(at, r.duration), top, 1, 124, if (r.base + at == b.start) style.off else style.edge);
        at = @intCast(@min(b.end, b.start + (b.beat(r.base + at) + 1) * b.unit()) - r.base);
    }
    var low: i32 = 127;
    var high: i32 = 0;
    for (r.notes[0..r.count]) |n| {
        low = @min(low, n.pitch);
        high = @max(high, n.pitch);
    }
    for (r.notes[0..r.count], r.original[0..r.count]) |n, raw| {
        const yy = top + 5 + @divTrunc((high - n.pitch) * 96, @max(1, high - low));
        const width = @max(2, pos(n.length, r.duration));
        g.rect(left + pos(raw, r.duration), yy + 5, @min(width, 613 - pos(raw, r.duration)), 2, style.dim);
        g.rect(left + pos(n.start, r.duration), yy, width, 4, style.lanes[n.lane]);
    }
    for (r.turns[0..r.moves]) |p| g.rect(left + pos(p.at, r.duration), top + 116 - @divTrunc(@as(i32, p.value) * 5, Curves.full), 2, 2, style.cv);
    g.text(.small, x + 20, y + 214, style.dim, if (r.full) "Buffer exceeds clip capacity. Choose fewer bars." else if (r.raw.wrapped) "Older events have rolled out of the buffer." else "Gray shows your timing. Color previews the edit. Yellow marks controllers.");
    if (r.editing) {
        button(ui, x + 20, y + 238, 148, "2   EDIT CLIP", o.mode == .merge, .merge);
        button(ui, x + 176, y + 238, 148, "4   DUPLICATE", o.mode == .duplicate, .duplicate);
    } else for (modes, names, 0..) |mode, name, i| button(ui, x + 20 + @as(i32, @intCast(i)) * 156, y + 238, 148, style.print(&buf, "{d}   {s}", .{ i + 1, name }), @backingInt(o.mode) == i, mode);
    const what: []const u8 = if (o.groove != null) "Using copied sixteenth timing. Amount blends it with your original timing." else if (r.editing) "Move attacks only. Copy timing to reuse the original feel on other notes." else switch (o.mode) {
        .new => "Keep in an empty slot on this track.",
        .merge => "Add to the selected clip. Existing notes stay.",
        .replace => "Replace notes and MIDI controls in this clip. Keep knob automation.",
        .duplicate => "Copy the selected clip to an empty slot and add this take there.",
    };
    g.text(.small, x + 20, y + 274, if (o.mode == .replace) style.red else style.bright, if (ui.status.len > 0) style.fit(ui.status, 82) else what);
    button(ui, x + 140, y + 304, 118, "C COPY TIMING", false, .copy);
    button(ui, x + 266, y + 304, 116, "G USE TIMING", o.groove != null, .groove);
    if (!r.editing) button(ui, x + 20, y + 304, 112, "CLEAR BUFFER", false, .forget);
    button(ui, x + 398, y + 304, 106, "ESC  CANCEL", false, .cancel);
    button(ui, x + 512, y + 304, 124, "RETURN  KEEP", true, .apply);
}
const Curves = Track.Curves;
