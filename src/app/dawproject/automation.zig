//! Timeline mixer controls. A native fader stores how far it has moved.
//! DAWproject stores its linear amplitude. Convert through the channel so
//! the middle of a fade keeps the shape the musician drew.
const std = @import("std");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const Curves = @import("../../rack/curves.zig");
const XML = @import("xml.zig");
const Report = @import("report.zig");
const Node = XML.Node;
const eq = XML.eq;
const Text = []const u8;

const names = [_]Text{ "Volume", "Pan", "Mute" };
const ids = [_]Text{ "vol", "pan", "mute" };
pub const SendLevels = [Module.sends]?*const Node;

pub fn supported(s: *const Session, strip: *const Session.Strip, knob: usize) bool {
    if (knob < names.len) return true;
    const slot = Module.Strip.sendSlot(knob) orelse return false;
    if (strip.sort() == .back) return false;
    for (s.strips.items) |*x| if (x.under == 0 and x.sort() == .back and x.send == slot) return true;
    return false;
}

fn real(w: *XML.Writer, tick: u32, value: f64) !void {
    try w.print("<RealPoint time=\"{d}\" value=\"{d}\" interpolation=\"linear\"/>", .{ @as(f64, @floatFromInt(tick)) / 960, value });
}
fn absolute(channel: *const Module, knob: usize, v: f64) f64 {
    const x: f64 = channel.valueAt(knob, Curves.shareOf(v));
    return if (knob == 1) (x + 100) / 200 else x / 100;
}

/// Re-exporting a converted song should not multiply the point count on
/// every pass. Keep a single line if it already follows the fader closely.
fn straight(channel: *const Module, knob: usize, segment: []const Curves.Point) bool {
    const a = absolute(channel, knob, @floatFromInt(segment[0].value));
    const b = absolute(channel, knob, @floatFromInt(segment[1].value));
    const start: f64 = @floatFromInt(segment[0].at);
    const span: f64 = @floatFromInt(segment[1].at - segment[0].at);
    for ([_]f64{ 0.25, 0.5, 0.75 }) |t| {
        const actual = absolute(channel, knob, Curves.at(segment, start + span * t));
        if (@abs(actual - (a + (b - a) * t)) > 0.0005) return false;
    }
    return true;
}

pub fn output(w: *XML.Writer, s: *const Session, index: usize, report: *Report) !void {
    const strip = &s.strips.items[index];
    const lanes = &s.time.lanes;
    for (0..names.len + Module.sends) |which| {
        const knob = if (which < names.len) which else Module.Strip.sendIndex(which - names.len);
        const target = lanes.lookup(.{ .id = strip.channel.id, .index = @intCast(knob) }) orelse continue;
        if (!supported(s, strip, knob)) continue;
        const name = if (which < names.len) names[which] else strip.channel.about.params[knob].name;
        const curve = lanes.of(target);
        if (strip.mode == .off) {
            try report.warn("Track {d} {s} automation is switched off and was omitted.", .{ index + 1, name });
            continue;
        }
        const unit: Text = switch (knob) {
            1 => " unit=\"normalized\"",
            2 => "",
            else => " unit=\"linear\"",
        };
        if (Module.Strip.sendSlot(knob)) |slot| {
            try w.print("<Points timeUnit=\"beats\"{s}><Target parameter=\"send{d}_{d}\"/>", .{ unit, index, slot });
        } else {
            try w.print("<Points timeUnit=\"beats\"{s}><Target parameter=\"{s}{d}\"/>", .{ unit, ids[knob], index });
        }
        var sampled = false;
        for (curve, 0..) |point, i| {
            if (knob == 2) {
                try w.print("<BoolPoint time=\"{d}\" value=\"{}\"/>", .{ @as(f64, @floatFromInt(point.at)) / 960, point.value >= Curves.full / 2 });
                continue;
            }
            try real(w, point.at, absolute(strip.channel, knob, @floatFromInt(point.value)));
            if (i + 1 == curve.len) break;
            const next = curve[i + 1];
            if (point.value == next.value or (knob != 0 and point.bend == 0)) continue;
            // Never let the added samples crowd out the user's own points
            // when the song is read back into a fixed-size timeline.
            const span = next.at - point.at;
            if (span < 2) continue;
            sampled = true;
            if (straight(strip.channel, knob, curve[i..][0..2])) continue;
            const count = @min(32, span, Curves.most / lanes.count);
            for (1..count) |k| {
                const at: u32 = point.at + @as(u32, @intCast(k * span / count));
                try real(w, at, absolute(strip.channel, knob, Curves.at(curve, @floatFromInt(at))));
            }
        }
        if (sampled) try report.warn("Track {d} {s} automation uses straight segments to approximate the fader curve.", .{ index + 1, name });
        try w.raw("</Points>");
    }
}

/// A linear amplitude ramp bends sharply in fader space near silence.
/// Split wide moves at even fader intervals, then fit each midpoint.
/// Linear decibel ramps are exponential already and need just one bend.
fn fitFade(data: []Curves.Point, end: u32, value: i16, decibels: bool) usize {
    const start = data[0];
    const a: f64 = @floatFromInt(start.value);
    const b: f64 = @floatFromInt(value);
    const span: f64 = @floatFromInt(end - start.at);
    const steps = if (decibels) 1 else @min(data.len, 1 + @abs(value - start.value) / 512);
    var n: usize = 0;
    for (1..steps + 1) |i| {
        const share_of_move = @as(f64, @floatFromInt(i)) / @as(f64, @floatFromInt(steps));
        const fader = a + (b - a) * share_of_move;
        const tick: u32 = @intFromFloat(@round(span * ((fader * fader - a * a) / (b * b - a * a))));
        const to = start.at + tick;
        if (to <= data[n].at) continue;
        const x: f64 = @floatFromInt(data[n].value);
        const y = if (to == end) b else @round(@sqrt(a * a + (b * b - a * a) * (@as(f64, @floatFromInt(tick)) / span)));
        const mid = if (decibels) @sqrt(x * y) else @sqrt((x * x + y * y) / 2);
        if (x != y) data[n].bend = Curves.bendFor((mid - x) / (y - x));
        if (to == end) break;
        n += 1;
        data[n] = .{ .at = to, .value = @intFromFloat(y), .wheel = start.wheel };
    }
    return n;
}

fn share(channel: *const Module, knob: usize, x: f64, unit: Text, clipped: *bool) ?i16 {
    const raw = if (knob != 1) v: {
        if (eq(unit, "linear") or unit.len == 0) break :v x * 100;
        if (eq(unit, "percent")) break :v x;
        if (eq(unit, "decibel")) break :v 100 * @exp2(@min(2, x / 6.020599913279624));
        return null;
    } else v: {
        if (eq(unit, "normalized") or unit.len == 0) break :v x * 200 - 100;
        if (eq(unit, "linear")) break :v x * 100;
        return null;
    };
    const p = channel.about.params[knob];
    const clamped = std.math.clamp(raw, @as(f64, @floatFromInt(p.min)), @as(f64, @floatFromInt(p.max)));
    if (clamped != raw) clipped.* = true;
    return Curves.valueOf(channel.shareAt(knob, @floatCast(clamped)));
}

pub fn input(s: *Session, index: usize, channel: *const Node, points: *const Node, report: *Report) !void {
    return inputTimed(s, index, channel, points, false, report);
}
/// A time unit on the Points element wins over the enclosing timeline.
pub fn inputTimed(s: *Session, index: usize, channel: *const Node, points: *const Node, seconds: bool, report: *Report) !void {
    return inputRouted(s, index, channel, &.{}, points, seconds, report);
}
/// Only enabled, resolved sends carry a parameter ID. Their order in the XML
/// need not match the order of the return tracks.
pub fn inputRouted(s: *Session, index: usize, channel: *const Node, sends: []const ?*const Node, points: *const Node, seconds: bool, report: *Report) !void {
    const target = points.child("Target") orelse return error.InvalidDAWproject;
    const id = target.get("parameter");
    const knob = for (names, 0..) |name, k| {
        const control = channel.child(name) orelse continue;
        if (id.len != 0 and eq(control.get("id"), id)) break k;
    } else for (sends, 0..) |send, slot| {
        const control = send orelse continue;
        if (id.len != 0 and eq(control.get("id"), id)) break Module.Strip.sendIndex(slot);
    } else return report.warn("Track {d} automation for '{s}' was omitted because its target is unsupported.", .{ index + 1, target.attr("parameter") orelse target.get("expression") });
    const mod = s.strips.items[index].channel;
    const name = if (knob < names.len) names[knob] else mod.about.params[knob].name;
    const time = points.attr("timeUnit") orelse if (seconds) "seconds" else "beats";
    if (!eq(time, "beats") and !eq(time, "seconds")) return report.warn("Track {d} {s} automation uses an unsupported time unit and was omitted.", .{ index + 1, name });
    const control = if (Module.Strip.sendSlot(knob)) |slot| sends[slot].? else channel.child(name).?;
    const unit = points.attr("unit") orelse control.get("unit");
    const key = Curves.Knob{ .id = mod.id, .index = @intCast(knob) };
    const lanes = &s.time.lanes;
    if (lanes.lookup(key) != null) return report.warn("Track {d} duplicate {s} automation was omitted.", .{ index + 1, name });
    const wheel = lanes.place(key, knob == 2) orelse return report.warn("Track {d} {s} automation exceeds the lane limit and was omitted.", .{ index + 1, name });
    var data: [Curves.most]Curves.Point = undefined;
    var n: usize = 0;
    var hold = false;
    var clipped = false;
    var merged = false;
    var stepped = false;
    var shaped = false;
    for (points.children.items, 0..) |p, i| {
        if (p.is("Target")) continue;
        if (!p.is(if (knob == 2) "BoolPoint" else "RealPoint")) return report.warn("Track {d} {s} automation contains unsupported points and was omitted.", .{ index + 1, name });
        const t = try p.num("time", -1);
        const tick = @round(if (eq(time, "beats")) t * 960 else s.engine.course().later(0, t));
        if (tick < 0 or tick >= Session.Timeline.longest) return report.warn("Track {d} {s} automation falls outside the timeline and was omitted.", .{ index + 1, name });
        const at: u32 = @intFromFloat(tick);
        const raw = p.attr("value") orelse return error.InvalidDAWproject;
        const v: i16 = if (knob == 2) v: {
            if (eq(raw, "true") or eq(raw, "1")) break :v Curves.full;
            if (eq(raw, "false") or eq(raw, "0")) break :v 0;
            return error.InvalidDAWproject;
        } else share(mod, knob, try p.num("value", 0), unit, &clipped) orelse return report.warn("Track {d} {s} automation uses unsupported units '{s}' and was omitted.", .{ index + 1, name, unit });
        if (n > 0) {
            const prev = &data[n - 1];
            if (at < prev.at) return report.warn("Track {d} {s} points are out of order. This lane was omitted.", .{ index + 1, name });
            if (at == prev.at) {
                n -= 1;
                merged = true;
            } else if (at > prev.at + 1 and prev.value != v and knob != 2) {
                if (hold) {
                    if (n == data.len) return report.warn("Track {d} {s} automation exceeds the point limit and was omitted.", .{ index + 1, name });
                    data[n] = .{ .at = at - 1, .value = prev.value, .wheel = wheel };
                    n += 1;
                    stepped = true;
                } else if (knob == 0) {
                    const room = (Curves.most - lanes.count - n) / (points.children.items.len - i);
                    const extra = fitFade(data[n - 1 ..][0..@max(1, room)], at, v, eq(unit, "decibel"));
                    n += extra;
                    shaped = shaped or extra != 0 or prev.bend != 0;
                }
            }
        }
        if (n >= Curves.most - lanes.count) return report.warn("Track {d} {s} automation exceeds the point limit and was omitted.", .{ index + 1, name });
        data[n] = .{ .at = at, .value = v, .wheel = wheel };
        n += 1;
        const mode = p.attr("interpolation") orelse "hold";
        if (!eq(mode, "hold") and !eq(mode, "linear")) return report.warn("Track {d} {s} automation has unsupported interpolation and was omitted.", .{ index + 1, name });
        hold = eq(mode, "hold");
    }
    if (n == 0) return;
    if (!lanes.put(wheel, data[0..n])) return error.InvalidDAWproject;
    if (merged) try report.warn("Track {d} {s} automation points sharing a tick were merged.", .{ index + 1, name });
    if (clipped) try report.warn("Track {d} {s} automation was limited to the available range.", .{ index + 1, name });
    if (stepped) try report.warn("Track {d} {s} automation holds change over one tick.", .{ index + 1, name });
    if (shaped) try report.warn("Track {d} volume fades were fitted to the Symbiosis fader response.", .{index + 1});
}

const testing = std.testing;
const header =
    \\<Lanes><Channel><Volume id="vol0" unit="linear"/><Pan id="pan0" unit="normalized"/><Mute id="mute0"/></Channel>
;

test "DAWproject automation round trips fader response, pan and stepped mute" {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var r: Report = .{ .a = a };
    const s = try Session.create(testing.allocator, 48000);
    defer s.destroy();
    const lanes = &s.time.lanes;
    const channel = s.strips.items[0].channel;
    for (0..3) |k| {
        const wheel = lanes.place(.{ .id = channel.id, .index = @intCast(k) }, k == 2).?;
        try testing.expect(lanes.put(wheel, &.{
            .{ .at = 0, .value = 0, .wheel = wheel },
            .{ .at = 1920, .value = Curves.full, .wheel = wheel },
        }));
    }
    var out: XML.Writer = .{ .a = a };
    try out.raw(header);
    try output(&out, s, 0, &r);
    try out.raw("</Lanes>");
    try testing.expect(std.mem.find(u8, out.bytes.items, "<RealPoint time=\"1\" value=\"0.3125\"") != null);
    const root = try XML.parse(a, out.bytes.items);
    lanes.* = .{};
    for (root.children.items[1..]) |p| try input(s, 0, root.child("Channel").?, p, &r);
    for (0..3) |k| {
        const wheel = lanes.lookup(.{ .id = channel.id, .index = @intCast(k) }).?;
        const curve = lanes.of(wheel);
        try testing.expectEqual(if (k == 2) @as(f64, 0) else @as(f64, 4096), Curves.at(curve, 960));
        try testing.expectEqual(8192, Curves.at(curve, 1920));
    }
    var again: XML.Writer = .{ .a = a };
    try output(&again, s, 0, &r);
    try testing.expectEqual(std.mem.count(u8, out.bytes.items, "<RealPoint "), std.mem.count(u8, again.bytes.items, "<RealPoint "));
}
test "DAWproject automation tracks amplitude through long fades to and from silence" {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var r: Report = .{ .a = a };
    const s = try Session.create(testing.allocator, 48000);
    defer s.destroy();
    const root = try XML.parse(a, header ++
        \\<Points><Target parameter="vol0"/><RealPoint time="0" value="0" interpolation="linear"/>
        \\<RealPoint time="4" value="1.25" interpolation="linear"/><RealPoint time="8" value="0"/></Points></Lanes>
    );
    try input(s, 0, root.child("Channel").?, root.child("Points").?, &r);
    for (0..7681) |tick| {
        const t: f64 = @floatFromInt(tick);
        const v = Curves.at(s.time.lanes.all(), t);
        const want = 1.25 * (1 - @abs(1 - t / 3840));
        try testing.expectApproxEqAbs(want, absolute(s.strips.items[0].channel, 0, v), 0.001);
    }
}
test "DAWproject automation handles held controls, seconds, clipping and unknown targets" {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var r: Report = .{ .a = a };
    const s = try Session.create(testing.allocator, 48000);
    defer s.destroy();
    Session.Timeline.setTempo(s, 0, 120);
    _ = try Session.Timeline.addTempo(s, 960, 60);
    const root = try XML.parse(a, header ++
        \\<Points><Target parameter="pan0"/><RealPoint time="0" value="0.25"/><RealPoint time="1.5" value="2"/></Points>
        \\<Points><Target parameter="unknown"/><RealPoint time="0" value="1"/></Points></Lanes>
    );
    for (root.children.items[1..]) |p| try inputTimed(s, 0, root.child("Channel").?, p, true, &r);
    try testing.expectEqual(3, r.issues);
    const curve = s.time.lanes.all();
    try testing.expectEqual(3, curve.len);
    try testing.expectEqual(2048, Curves.at(curve, 1919));
    try testing.expectEqual(8192, Curves.at(curve, 1920));
}
