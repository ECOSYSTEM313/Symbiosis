//! Editor-side snapshot. A device belongs to its owning strip regardless of
//! where cables send its output. A drum rack accounts for its internal pads.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Patch = @import("../../rack/patch.zig");
const style = @import("style.zig");
const Load = @This();

const Track = struct {
    sum: f32 = 0,
    peak: f32 = -1,
    id: u32 = 0,
};
on: bool = false,
device: [Patch.max_modules]f32 = undefined,
tracks: [Session.max_strips + 1]Track = undefined,

pub fn refresh(l: *Load, s: *const Session) void {
    const engine = &s.engine;
    const stamp = engine.profile.active();
    l.on = stamp != 0;
    if (!l.on) return;
    const master = s.strips.items.len;
    @memset(l.tracks[0 .. master + 1], .{});
    @memset(&l.device, -1);
    if (engine.profile.asleep.load(.monotonic)) return;
    // The editor owns this list of retained plans. Never dereference the
    // audio thread's mutable plan pointer. Only read stable node identities
    // and atomic meter values, and skip edits not yet heard.
    const serial = engine.seen.load(.acquire);
    for (engine.plans.items) |plan| {
        if (plan.serial != serial) continue;
        for (plan.groups) |*group| for (group.nodes) |*n| {
            const value = n.meter.read(stamp) orelse continue;
            const slot = s.patch.indexOf(n.module.id) orelse continue;
            if (s.patch.modules.items[slot] == n.module) l.device[slot] = value;
        };
        break;
    }
    var owners: [Patch.max_modules]u16 = @splat(@intCast(master));
    for (s.strips.items, 0..) |*strip, i| {
        const slot = s.patch.indexOf(strip.module.id) orelse continue;
        owners[slot] = @intCast(i);
    }
    for (s.places.items) |place| {
        const value = l.device[s.patch.indexOf(place.id) orelse continue];
        if (value < 0) continue;
        const i = if (s.patch.indexOf(place.owner)) |slot| owners[slot] else master;
        const t = &l.tracks[i];
        t.sum += value;
        if (value > t.peak) {
            t.peak = value;
            t.id = place.id;
        }
    }
}

fn color(value: f32) u32 {
    return if (value < 0) style.dim else if (value >= 20) style.red else if (value >= 5) style.cv else style.teal;
}
fn percent(buf: *[24]u8, value: f32) []const u8 {
    if (value < 0) return "—";
    if (value > 999) return ">999%";
    if (value > 0 and value < 0.1) return "<0.1%";
    return style.print(buf, "{d:.1}%", .{value});
}
pub fn badge(l: *const Load, ui: *Ui, s: *const Session, id: u32, x: i32, y: i32) void {
    const value = l.device[s.patch.indexOf(id) orelse return];
    var buf: [24]u8 = undefined;
    ui.screen.center(.small, x, y, color(value), percent(&buf, value), 0);
}
pub fn bar(l: *const Load, ui: *Ui, i: usize, x: i32, y: i32, span: i32) void {
    if (!l.on) return;
    const value = l.tracks[i].sum;
    ui.screen.rect(x, y, span, 3, style.deep);
    if (value > 0) {
        const w: i32 = @intFromFloat(@ceil(@as(f32, @floatFromInt(span)) * @min(1, value * 0.01)));
        ui.screen.rect(x, y, w, 3, color(value));
    }
}
pub const width = 116;
pub fn card(l: *const Load, ui: *Ui, s: *const Session, i: usize, area: style.Area) void {
    const g = &ui.screen;
    const x = area.x + 8;
    const y = area.y + 8;
    const track = l.tracks[i];
    const value = if (track.peak >= 0) track.sum else -1;
    var buf: [24]u8 = undefined;
    ui.within(area);
    defer ui.whole();
    g.rect(area.x, area.y, width, area.h, style.panel);
    g.text(.small, x, y, style.dim, if (i == s.strips.items.len) "MASTER LOAD" else "TRACK LOAD");
    g.text(.body, x, y + 17, color(value), percent(&buf, value));
    l.bar(ui, i, x, y + 37, 100);
    Ui.Ice.drawButton(ui, s, i, x, y + 50);
    if (track.peak >= 0) if (s.patch.find(track.id)) |m| {
        g.text(.small, x, y + 104, style.dim, "HEAVIEST");
        g.text(.small, x, y + 120, style.bright, style.fit(m.title(), 15));
        g.text(.small, x, y + 136, color(track.peak), percent(&buf, track.peak));
    };
}

test "Rack load toggles, sums each device once and keeps Freeze accessible" {
    const Test = @import("tests.zig").Test;
    const t = try Test.init();
    defer t.deinit();
    try std.testing.expect(!t.ui.profile.on);
    try t.click(.show_load);
    t.ui.tab = .devices;
    t.s.engine.playing.store(true, .monotonic);
    t.render(4);
    _ = try t.spot(.{ .ice = .freeze });
    try std.testing.expect(t.ui.profile.on);
    var sum: f32 = 0;
    for (t.s.places.items) |place| {
        const value = t.ui.profile.device[t.s.patch.indexOf(place.id).?];
        try std.testing.expect(value >= 0 and std.math.isFinite(value));
        if (place.owner == t.s.strip().module.id) sum += value;
    }
    try std.testing.expectEqual(sum, t.ui.profile.tracks[0].sum);
    try std.testing.expectEqual(t.ui.profile.device[t.s.patch.indexOf(t.s.out.id).?], t.ui.profile.tracks[1].sum);
    try t.click(.show_load);
    t.ui.draw(t.s);
    try std.testing.expect(!t.ui.profile.on);
    try t.click(.show_load);
    t.ui.draw(t.s);
    try std.testing.expect(t.ui.profile.tracks[0].peak < 0);
}

test "Rack load sampling leaves the feedback loop and the rendered audio unchanged" {
    const Pair = @import("../../rack/signal.zig").Pair;
    const a = try Session.create(std.testing.allocator, 48000);
    defer a.destroy();
    const b = try Session.create(std.testing.allocator, 48000);
    defer b.destroy();
    a.toggle();
    b.toggle();
    _ = b.engine.profile.toggle();
    var plain: [512]Pair = undefined;
    var profiled: [512]Pair = undefined;
    var audible = false;
    for ([_]usize{ 64, 13, 512, 512, 1, 16, 512, 512 }) |frames| {
        a.engine.render(plain[0..frames]);
        b.engine.render(profiled[0..frames]);
        for (plain[0..frames]) |v| if (v[0] != 0) {
            audible = true;
            break;
        };
        try std.testing.expectEqualSlices(u8, std.mem.sliceAsBytes(plain[0..frames]), std.mem.sliceAsBytes(profiled[0..frames]));
    }
    try std.testing.expect(audible);
}
