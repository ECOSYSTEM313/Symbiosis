//! Keyboard focus for a visible native knob. Remember an address, never a module pointer.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const style = @import("style.zig");
const Keys = @This();

target: ?Ui.Setting = null,
kind: Module.Kind = undefined,
digits: [20]u8 = undefined,
len: usize = 0,

pub fn select(self: *Keys, k: Ui.Setting, m: *const Module) void {
    if (k.index >= m.about.params.len or m.about.params[k.index].labels != null) return;
    self.* = .{ .target = k, .kind = m.kind };
}

const Target = struct { m: *Module, k: Ui.Setting, box: style.Area };

fn resolve(ui: *const Ui, s: *const Session) ?Target {
    const self = &ui.knob_keys;
    const k = self.target orelse return null;
    if (ui.typing != .none or ui.map.on or ui.finder.on or ui.preferences.current != null or ui.timeline.pending != null or ui.warp_edit != null or Ui.Recall.on(ui)) return null;
    const m = s.patch.find(k.id) orelse return null;
    if (m.kind != self.kind or k.index >= m.about.params.len or m.about.params[k.index].labels != null) return null;
    var i = ui.count;
    while (i > 0) {
        i -= 1;
        const h = &ui.hits[i];
        if (h.action != .knob or !std.meta.eql(h.action.knob, k) or h.at.w < 1 or h.at.h < 1) continue;
        const over = ui.over(h.at.x + @divTrunc(h.at.w, 2), h.at.y + @divTrunc(h.at.h, 2)) orelse continue;
        if (over == h) return .{ .m = m, .k = k, .box = h.at };
    }
    return null;
}

fn apply(ui: *Ui, s: *Session, t: Target, value: i32) void {
    const p = t.m.about.params[t.k.index];
    const v = std.math.clamp(value, p.min, p.max);
    if (v == t.m.baseNearest(t.k.index)) return;
    const k = Ui.knobOf(t.k);
    Session.Hands.pick(s, k, v);
    Ui.Automation.touch(ui, s, k);
    ui.owns(s, k);
    if (t.m.kind == .channel) s.balance();
}

fn commit(ui: *Ui, s: *Session, t: Target) void {
    const self = &ui.knob_keys;
    const p = t.m.about.params[t.k.index];
    const number = std.fmt.parseFloat(f64, self.digits[0..self.len]) catch {
        ui.status = "Enter a number or press Esc to cancel.";
        return;
    };
    const scale = [_]f64{ 1, 10, 100, 1000 };
    const raw = if (t.m.fades(t.k.index))
        100 * std.math.pow(f64, 10, std.math.clamp(number, -200, 100) / 20)
    else
        number * scale[p.digits];
    if (!std.math.isFinite(raw)) return;
    apply(ui, s, t, @intFromFloat(@round(std.math.clamp(raw, @as(f64, @floatFromInt(p.min)), @as(f64, @floatFromInt(p.max))))));
    self.len = 0;
}

/// The caller owns the history boundary. A partially typed value is local to this window.
pub fn key(ui: *Ui, s: *Session, ch: u16, mods: Ui.Mods) bool {
    const self = &ui.knob_keys;
    if (self.target == null or ui.drag != .none or mods.option) return false;
    const t = resolve(ui, s) orelse {
        self.* = .{};
        return false;
    };
    switch (ch) {
        0xf700, 0xf701 => {
            self.len = 0;
            const by: i32 = if (mods.shift) 10 else 1;
            apply(ui, s, t, t.m.baseNearest(t.k.index) +| if (ch == 0xf700) by else -by);
        },
        27 => if (self.len != 0) {
            self.len = 0;
        } else {
            self.* = .{};
            // A click or drag only focused the knob. With no pending number,
            // the expanded editor can handle Escape as usual.
            if (ui.poly_editor != null or ui.slice_x4 != null or ui.spectral != null) return false;
        },
        8, 127 => {
            if (self.len == 0) return false;
            self.len -= 1;
        },
        3, 10, 13 => {
            if (self.len == 0) return false;
            commit(ui, s, t);
        },
        '0'...'9', '-', '+', '.', ',' => {
            const c: u8 = if (ch == ',') '.' else @intCast(ch);
            if (self.len >= self.digits.len or
                ((c == '-' or c == '+') and self.len != 0) or
                (c == '.' and std.mem.indexOfScalar(u8, self.digits[0..self.len], '.') != null)) return true;
            self.digits[self.len] = c;
            self.len += 1;
        },
        else => return false,
    }
    return true;
}

pub fn draw(ui: *Ui, s: *const Session) void {
    const self = &ui.knob_keys;
    if (self.target == null) return;
    const t = resolve(ui, s) orelse {
        self.* = .{};
        return;
    };
    const g = &ui.screen;
    const a = t.box;
    g.frame(a.x, a.y, a.w, a.h, style.teal);
    if (self.len == 0) return;
    const w: i32 = 232;
    const x = std.math.clamp(a.x + @divTrunc(a.w - w, 2), 4, g.w - w - 4);
    const y = if (a.y >= 48) a.y - 44 else a.y + a.h + 2;
    g.rect(x, y, w, 42, style.deep);
    g.frame(x, y, w, 42, style.teal);
    const p = t.m.about.params[t.k.index];
    var buf: [64]u8 = undefined;
    g.text(.small, x + 8, y + 4, style.dim, style.print(&buf, "{s}   RETURN / ESC", .{style.fit(p.name, 19)}));
    g.text(.body, x + 8, y + 20, style.bright, style.print(&buf, "{s}_{s}", .{ self.digits[0..self.len], if (t.m.fades(t.k.index)) " dB" else "" }));
}
