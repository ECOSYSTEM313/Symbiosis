//! Compare one take at its original and proposed timing.
const std = @import("std");
const Session = @import("../session.zig");
const Ui = @import("../ui.zig");
const Edit = @import("../warp.zig");
const Tape = @import("../../rack/tape.zig");
const Recall = @import("../recall.zig");
const clip = @import("clip.zig");
const style = @import("style.zig");
pub const Press = enum { open, idle, original, select, back, next, lock, less, more, straight, swing, grid, mode, natural, hear, apply, cancel };

pub fn close(ui: *Ui, s: *Session) void {
    if (ui.warp_edit) |w| w.destroy(s);
    ui.warp_edit = null;
}
pub fn press(ui: *Ui, s: *Session, action: Press, x: i32) void {
    ui.status = "";
    if (action == .open) {
        if (ui.warp_edit == null and !Ui.Recall.on(ui)) ui.warp_edit = Edit.create(s, clip.tempoOf(s)) catch |e| return ui.say(e);
        return;
    }
    const w = ui.warp_edit orelse return;
    const o = &w.timing;
    switch (action) {
        .open, .idle => return,
        .cancel => return close(ui, s),
        .apply => {
            w.apply(s) catch |e| return ui.say(e);
            close(ui, s);
            ui.status = "Warp applied to the chosen take. Undo restores the previous timing.";
            return;
        },
        .hear => {
            if (w.listening) w.restore(s) else w.hear(s) catch |e| return ui.say(e);
            return;
        },
        .original, .select => {
            const k = scale(ui, w);
            var best: f64 = std.math.inf(f64);
            for (w.hits[0..w.count], 0..) |h, i| {
                const d = @abs(k.tickAt(x) - (if (action == .original) w.display(&w.original, h.frame) else h.after));
                if (d < best) {
                    best = d;
                    w.selected = i;
                }
            }
            return;
        },
        .next, .back => {
            if (w.count > 0) w.selected = (w.selected + if ((action == .next) != w.original.reverse) @as(usize, 1) else w.count - 1) % w.count;
            return;
        },
        .lock => if (w.count > 0 and !w.hits[w.selected].fixed) {
            const h = &w.hits[w.selected];
            h.locked = !h.locked;
        },
        .less => o.strength -|= 10,
        .more => o.strength = @min(100, o.strength + 10),
        .straight => o.swing -|= 10,
        .swing => o.swing = @min(100, o.swing + 10),
        .grid => o.grid = 1 + o.grid % (Recall.grids.len - 1),
        .mode => {
            w.mode = switch (w.mode) {
                .beats => .tones,
                .tones => .texture,
                .texture => .mix,
                .mix => if (w.natural) .beats else .repitch,
                else => .beats,
            };
        },
        .natural => {
            w.natural = !w.natural;
            if (w.natural and w.mode == .repitch) w.mode = .beats;
        },
    }
    w.refresh(s) catch |e| {
        w.restore(s);
        ui.say(e);
    };
}
pub fn key(ui: *Ui, s: *Session, ch: u16) void {
    const action: Press = switch (ch) {
        0x1b => .cancel,
        '\r', 3 => .apply,
        ' ' => .hear,
        'q', 'Q' => .grid,
        'm', 'M' => .mode,
        'p', 'P' => .natural,
        'x', 'X' => .lock,
        0xf702 => .back,
        0xf703 => .next,
        '[' => .less,
        ']' => .more,
        '-' => .straight,
        '+', '=' => .swing,
        else => return,
    };
    press(ui, s, action, 0);
}
fn button(ui: *Ui, x: i32, y: i32, width: i32, label: []const u8, on: bool, act: Press) void {
    ui.small(x, y, width, 23, label, style.teal, on, .{ .warp_edit = act });
}
fn scale(ui: *const Ui, w: *const Edit) clip.Scale {
    return .{ .left = @floatFromInt((@divTrunc(ui.screen.w - 760, 2) + 20) * 2), .per = 1440 / @as(f64, @floatFromInt(w.original.length())) };
}
pub fn draw(ui: *Ui) void {
    const w = ui.warp_edit orelse return;
    const g = &ui.screen;
    const x = @divTrunc(g.w - 760, 2);
    const y = @divTrunc(g.h - 396, 2);
    ui.count = 0;
    ui.hit(0, 0, g.w, g.h, .{ .warp_edit = .cancel });
    ui.hit(x, y, 760, 396, .{ .warp_edit = .idle });
    g.rect(x, y, 760, 396, style.panel);
    g.frame(x, y, 760, 396, style.teal);
    var buf: [180]u8 = undefined;
    g.text(.body, x + 20, y + 16, style.bright, "WARP EDIT");
    g.text(.small, x + 122, y + 17, style.dim, style.print(&buf, "Take {d}    {d} attacks    {d} moved    Existing pins stay fixed", .{ w.original.comp.open().number, w.count, w.changed }));
    button(ui, x + 615, y + 10, 125, if (w.listening) "SPACE  BACK" else "SPACE  HEAR", w.listening, .hear);
    button(ui, x + 20, y + 45, 90, style.print(&buf, "Q  {s}", .{Recall.labels[w.timing.grid]}), false, .grid);
    button(ui, x + 121, y + 45, 24, "-", false, .less);
    g.text(.small, x + 154, y + 51, style.bright, style.print(&buf, "Amount {d}%", .{w.timing.strength}));
    button(ui, x + 246, y + 45, 24, "+", false, .more);
    button(ui, x + 281, y + 45, 24, "-", false, .straight);
    g.text(.small, x + 313, y + 51, style.bright, style.print(&buf, "Swing {d}%", .{w.timing.swing}));
    button(ui, x + 398, y + 45, 24, "+", false, .swing);
    button(ui, x + 435, y + 45, 128, style.print(&buf, "M   {s}", .{@tagName(w.mode)}), false, .mode);
    button(ui, x + 576, y + 45, 164, "P  SOURCE PITCH", w.natural, .natural);
    const k = scale(ui, w);
    for ([_]*const Tape.Clip{ &w.original, &w.trial }, 0..) |c, i| {
        const top = y + 83 + @as(i32, @intCast(i)) * 94;
        g.text(.small, x + 20, top, if (i == 0) style.dim else style.teal, if (i == 0) "ORIGINAL" else "PROPOSED");
        const area = style.Area{ .x = x + 20, .y = top + 16, .w = 720, .h = 68 };
        g.rect(area.x, area.y, area.w, area.h, style.deep);
        ui.within(area);
        var tick: i64 = 0;
        const step = Recall.grids[w.timing.grid];
        const stride = if (@as(f64, @floatFromInt(step)) * k.per < 10) @as(i64, 960) else step;
        while (tick < c.length()) : (tick += stride) g.fine(k.x(@floatFromInt(tick)), area.y * 2, 1, area.h * 2, if (@mod(tick, 960) == 0) style.off else style.edge);
        clip.paint(g, c, c.comp.open(), area, k, w.tempo, .{ .alone = c.sections() == 1 }, if (i == 0) style.dim else style.teal);
        for (w.hits[0..w.count], 0..) |h, j| {
            const at = k.x(std.math.clamp(if (i == 0) w.display(c, h.frame) else h.after, -1e6, 1e6));
            g.fine(at, area.y * 2, if (j == w.selected) 3 else 2, if (j == w.selected) area.h * 2 else 15, if (j == w.selected) style.bright else if (h.locked or h.fixed) style.red else style.cv);
        }
        ui.whole();
        ui.hit(area.x, area.y, area.w, area.h, .{ .warp_edit = if (i == 0) .original else .select });
    }
    if (w.count > 0) {
        const h = w.hits[w.selected];
        const ms = @as(f64, @floatFromInt(h.frame)) * 1000 / w.original.comp.open().sound.?.rate;
        button(ui, x + 20, y + 274, 30, "←", false, .back);
        button(ui, x + 54, y + 274, 30, "→", false, .next);
        button(ui, x + 92, y + 274, 110, if (h.fixed) "FIXED" else if (h.locked) "X  UNLOCK" else "X  LOCK", h.locked, .lock);
        g.text(.small, x + 217, y + 280, style.bright, style.print(&buf, "Source {d:.2} ms   Frame {d}    Clip tick {d:.1} to {d:.1}", .{ ms, h.frame, w.display(&w.original, h.frame), h.after }));
    } else g.text(.small, x + 20, y + 280, style.dim, "No attacks in this take. Use the waveform to add pins by hand.");
    g.text(.small, x + 20, y + 312, style.dim, if (ui.status.len != 0) style.fit(ui.status, 95) else if (w.natural) "Source pitch resets transpose and cents. Beats protects attacks, Tones suits single notes, Mix whole songs." else if (w.mode == .repitch) "Re-pitch changes pitch with speed. P restores source pitch using Beats." else "Select an attack with the arrows. X leaves it in place. [ ] adjust amount and - + adjust swing.");
    button(ui, x + 20, y + 354, 120, "ESC  CANCEL", false, .cancel);
    button(ui, x + 600, y + 354, 140, "RETURN  KEEP", true, .apply);
}
