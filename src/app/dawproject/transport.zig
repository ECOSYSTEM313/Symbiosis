//! Read the project clock before placing any clips. Markers and meter changes
//! in seconds need the completed tempo map, even if they occur earlier in XML.
const std = @import("std");
const Session = @import("../session.zig");
const Timeline = Session.Timeline;
const Tempo = @import("../../rack/tempo.zig");
const Label = @import("../../rack/label.zig");
const XML = @import("xml.zig");
const Node = XML.Node;
const Report = @import("report.zig");
const eq = XML.eq;

pub fn input(s: *Session, root: *const Node, r: *Report) !void {
    const transport = root.child("Transport");
    const arrangement = root.child("Arrangement");
    var base: f32 = 120;
    if (transport) |t| {
        if (t.child("Tempo")) |n| {
            if (try bpmUnit(n, r)) base = try bpm(n, 0, r);
        }
        if (t.child("TimeSignature")) |n| try meter(s, n, 0, false, r);
    }
    if (arrangement) |a| if (a.child("TempoAutomation")) |points| {
        if (try bpmUnit(points, r)) try tempos(s, points, &base, r);
    };
    s.engine.tempo.store(base, .monotonic);
    try s.engine.chart(s.time.tempos.items);
    const a = arrangement orelse return;
    if (a.child("TimeSignatureAutomation")) |points| {
        const seconds = try secondsUnit(points, r);
        for (points.children.items) |p| {
            if (p.is("Target")) continue;
            if (!p.is("TimeSignaturePoint")) {
                try r.warn("Skipped unsupported {s} in the meter map.", .{p.name});
                continue;
            }
            const tick = try place(s, p, seconds, r) orelse continue;
            try meter(s, p, tick, true, r);
        }
    }
    if (a.child("Markers")) |marks| {
        const seconds = try secondsUnit(marks, r);
        for (marks.children.items) |m| {
            if (!m.is("Marker")) continue;
            const tick = try place(s, m, seconds, r) orelse continue;
            const name = Label.from(m.get("name"));
            if (!eq(m.get("name"), name.text())) try r.warn("Shortened the marker at tick {d} to “{s}”.", .{ tick, name.text() });
            const before = s.time.marks.items.len;
            _ = Timeline.mark(s, tick, name) catch |err| switch (err) {
                error.TooManyMarks => {
                    try r.warn("Skipped marker “{s}” at tick {d} beyond the {d} marker limit.", .{ name.text(), tick, Timeline.most_marks });
                    continue;
                },
                else => return err,
            };
            if (before == s.time.marks.items.len) try r.warn("Multiple markers at tick {d}. Kept “{s}”.", .{ tick, name.text() });
        }
    }
}

fn secondsUnit(n: *const Node, r: *Report) !bool {
    const unit = n.attr("timeUnit") orelse "beats";
    if (eq(unit, "seconds")) return true;
    if (!eq(unit, "beats")) try r.warn("Treated {s} time unit “{s}” as beats.", .{ n.name, unit });
    return false;
}

fn bpmUnit(n: *const Node, r: *Report) !bool {
    const unit = n.attr("unit") orelse "bpm";
    if (eq(unit, "bpm")) return true;
    try r.warn("Skipped {s} with unsupported tempo unit “{s}”.", .{ n.name, unit });
    return false;
}

fn bpm(n: *const Node, time: f64, r: *Report) !f32 {
    const value = try n.num("value", 120);
    const result = Timeline.tempered(value);
    if (@abs(Tempo.clean(result) - value) > 0.00001) {
        try r.warn("Changed {d} BPM at time {d} to {d} BPM.", .{ value, time, Tempo.clean(result) });
    }
    return result;
}

const Point = struct {
    time: f64,
    value: f32,
    linear: bool,

    fn earlier(_: void, a: Point, b: Point) bool {
        return a.time < b.time;
    }
};

fn tempos(s: *Session, lane: *const Node, base: *f32, r: *Report) !void {
    const seconds = try secondsUnit(lane, r);
    const points = try r.a.alloc(Point, lane.children.items.len);
    var count: usize = 0;
    for (lane.children.items) |p| {
        if (p.is("Target")) continue;
        if (!p.is("RealPoint") and !p.is("IntegerPoint")) {
            try r.warn("Skipped unsupported {s} in the tempo map.", .{p.name});
            continue;
        }
        const time = try p.num("time", 0);
        if (time < 0) {
            try r.warn("Skipped tempo before the song at time {d}.", .{time});
            continue;
        }
        const curve = p.attr("interpolation") orelse "hold";
        const linear = eq(curve, "linear");
        if (!linear and !eq(curve, "hold")) try r.warn("Converted tempo curve “{s}” at time {d} to a step.", .{ curve, time });
        points[count] = .{ .time = time, .value = try bpm(p, time, r), .linear = linear };
        count += 1;
    }
    // DAWproject describes the segment leaving a point. Symbiosis stores
    // the shape on its destination. Process points in chronological order.
    std.mem.sort(Point, points[0..count], {}, Point.earlier);
    const steps = &s.time.tempos;
    try steps.ensureTotalCapacity(s.engine.alloc, @min(count, Tempo.most));
    var prev = Point{ .time = 0, .value = base.*, .linear = false };
    var at: f64 = 0;
    var last: i64 = -1;
    for (points[0..count], 0..) |p, i| {
        if (seconds) {
            const start = Tempo.clean(prev.value);
            const change = Tempo.clean(p.value) - start;
            var speed = start;
            if (prev.linear and change != 0 and p.time > prev.time) {
                // Choose a beat length whose integral under the new slope
                // has the original duration, keeping the two anchors in time.
                speed = change / std.math.log1p(change / start);
                try r.warn("Converted the time-linear tempo ramp from {d} to {d} seconds to a beat-linear ramp.", .{ prev.time, p.time });
            }
            at += (p.time - prev.time) * speed * Tempo.unit;
        } else at = p.time * 960;
        if (@round(at) > Timeline.longest) {
            try r.warn("Skipped {d} tempo points beyond the timeline.", .{count - i});
            break;
        }
        const tick: i64 = @intFromFloat(@round(at));
        if (tick == last) try r.warn("Multiple tempos at tick {d}. Kept {d} BPM.", .{ tick, Tempo.clean(p.value) });
        if (tick == 0) {
            base.* = p.value;
        } else if (tick == last) {
            steps.items[steps.items.len - 1].bpm = p.value;
        } else if (steps.items.len == Tempo.most) {
            try r.warn("Skipped {d} tempo changes beyond the {d} point limit.", .{ count - i, Tempo.most });
            break;
        } else {
            steps.appendAssumeCapacity(.{ .at = tick, .bpm = p.value, .ramp = prev.linear });
        }
        last = tick;
        prev = p;
    }
}

fn place(s: *const Session, p: *const Node, seconds: bool, r: *Report) !?i64 {
    const value = try p.num("time", 0);
    const tick = @round(if (seconds) s.engine.course().later(0, value) else value * 960);
    if (value < 0 or tick > Timeline.longest) {
        try r.warn("Skipped {s} outside the timeline at time {d}.", .{ p.name, value });
        return null;
    }
    return @intFromFloat(tick);
}

fn meter(s: *Session, n: *const Node, tick: i64, explicit: bool, r: *Report) !void {
    const top = try n.num("numerator", 4);
    const bottom = try n.num("denominator", 4);
    const id: u3 = for (Timeline.Meter.choices, 0..) |m, i| {
        if (top == @as(f64, @floatFromInt(m.beats)) and bottom == @as(f64, @floatFromInt(m.unit))) break @intCast(i);
    } else {
        try r.warn("Skipped unsupported time signature {d}/{d} at tick {d}.", .{ top, bottom, tick });
        return;
    };
    if (!explicit and id == 0) return;
    const at = @divFloor(tick + 120, 240) * 240;
    if (tick != at) try r.warn("Moved the {d}/{d} time signature from tick {d} to {d} on the sixteenth-note grid.", .{ top, bottom, tick, at });
    s.time.meters.set(at, id) catch |err| switch (err) {
        error.TooManyMeters => try r.warn("Skipped {d}/{d} at tick {d} beyond the {d} time signature limit.", .{ top, bottom, at, Timeline.Meter.most }),
        else => return err,
    };
}

const testing = std.testing;

test "DAWproject transport transfers outgoing ramps, meter changes and markers measured in seconds" {
    const source =
        \\<Project><Transport>
        \\  <Tempo unit="bpm" value="120"/><TimeSignature numerator="3" denominator="4"/>
        \\</Transport><Arrangement>
        \\  <Markers timeUnit="seconds"><Marker time="0.5" name="A &amp; B"/><Marker time="3.77258872224" name="End"/></Markers>
        \\  <TempoAutomation unit="bpm"><Target/>
        \\    <RealPoint time="6" value="60"/>
        \\    <RealPoint time="0" value="120"/>
        \\    <RealPoint time="2" value="120" interpolation="linear"/>
        \\    <RealPoint time="7" value="90"/>
        \\  </TempoAutomation>
        \\  <TimeSignatureAutomation><Target/><TimeSignaturePoint time="6" numerator="7" denominator="8"/></TimeSignatureAutomation>
        \\</Arrangement></Project>
    ;
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    var report = Report{ .a = arena.allocator() };
    const s = try Session.blank(testing.allocator, 48000);
    defer s.destroy();
    try input(s, try XML.parse(report.a, source), &report);
    try testing.expectEqual(0, report.issues);
    try testing.expectEqual(0, s.strips.items.len);
    try testing.expectEqual(3, s.time.tempos.items.len);
    const c = s.engine.course();
    try testing.expect(!c.steps[0].ramp and c.steps[1].ramp and !c.steps[2].ramp);
    try testing.expectEqual(90, c.at(4 * 960));
    try testing.expectEqual(60, c.at(6.5 * 960));
    try testing.expectEqual(1, s.time.meters.at(0).meter);
    try testing.expectEqual(5, s.time.meters.at(6 * 960).meter);
    try testing.expectEqual(960, s.time.marks.items[0].at);
    try testing.expectEqualStrings("A & B", s.time.marks.items[0].name.text());
    try testing.expectEqual(6 * 960, s.time.marks.items[1].at);
}

test "DAWproject transport reports conversion losses and preserves second-based tempo anchors" {
    const source =
        \\<Project><Transport><Tempo unit="bpm" value="400"/></Transport><Arrangement>
        \\  <Markers><Marker time="-1" name="Preroll"/></Markers>
        \\  <TempoAutomation unit="bpm" timeUnit="seconds"><Target/>
        \\    <RealPoint time="0" value="90" interpolation="linear"/>
        \\    <RealPoint time="2" value="180" interpolation="exponential"/>
        \\    <RealPoint time="3" value="130"/>
        \\  </TempoAutomation>
        \\  <TimeSignatureAutomation timeUnit="seconds"><Target/>
        \\    <TimeSignaturePoint time="0" numerator="11" denominator="16"/>
        \\    <TimeSignaturePoint time="2" numerator="6" denominator="8"/>
        \\  </TimeSignatureAutomation>
        \\</Arrangement></Project>
    ;
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    var report = Report{ .a = arena.allocator() };
    const s = try Session.blank(testing.allocator, 48000);
    defer s.destroy();
    try input(s, try XML.parse(report.a, source), &report);
    const c = s.engine.course();
    try testing.expectEqual(90, c.at(0));
    try testing.expect(c.steps[0].ramp and !c.steps[1].ramp);
    try testing.expectApproxEqAbs(2, c.seconds(0, @floatFromInt(c.steps[0].at)), 0.0003);
    try testing.expectApproxEqAbs(3, c.seconds(0, @floatFromInt(c.steps[1].at)), 0.0003);
    try testing.expectEqual(0, s.time.marks.items.len);
    try testing.expectEqual(1, s.time.meters.len);
    try testing.expectEqual(4, s.time.meters.points[0].meter);
    try testing.expectEqual(6, report.issues);
}
