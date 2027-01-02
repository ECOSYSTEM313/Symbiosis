//! A WING's general MIDI port has different numbers on the two-port and
//! four-port models. Never treat a missing extender as a control port.
//! WING Remote Protocols 3.1 p.137 and WING DAW Control pp.3-7.
const std = @import("std");
const Midi = @import("midi.zig");
pub const Role = enum { daw1, daw2, daw3, control };
pub const Model = enum { standard, rack, compact };
const Name = struct { model: Model, which: Role, instance: []const u8 };
const eq = std.ascii.eqlIgnoreCase;

fn trimPrefix(s: *[]const u8, prefix: []const u8) bool {
    if (!std.ascii.startsWithIgnoreCase(s.*, prefix)) return false;
    s.* = std.mem.trimStart(u8, s.*[prefix.len..], " -_");
    return true;
}
fn parse(label: []const u8) ?Name {
    var s = std.mem.trim(u8, label, " ");
    var instance: []const u8 = "";
    if (std.mem.endsWith(u8, s, ")")) {
        const at = std.mem.findScalarLast(u8, s, '(') orelse return null;
        if (at + 2 >= s.len) return null;
        for (s[at + 1 .. s.len - 1]) |b| if (!std.ascii.isDigit(b)) return null;
        instance = s[at..];
        s = std.mem.trimEnd(u8, s[0..at], " ");
    }
    _ = trimPrefix(&s, "Behringer");
    if (!trimPrefix(&s, "WING")) return null;
    const model: Model = if (trimPrefix(&s, "Rack")) .rack else if (trimPrefix(&s, "Compact")) .compact else .standard;
    if (eq(s, "MIDI Control") or eq(s, "Control")) return .{ .model = model, .which = .control, .instance = instance };
    if (!trimPrefix(&s, "MIDI DAW") and !trimPrefix(&s, "DAW")) _ = trimPrefix(&s, "Port");
    if (s.len != 1) return null;
    const which: Role = switch (s[0]) {
        '1' => .daw1,
        '2' => if (model == .standard) .daw2 else .control,
        '3' => if (model == .standard) .daw3 else return null,
        '4' => if (model == .standard) .control else return null,
        else => return null,
    };
    return .{ .model = model, .which = which, .instance = instance };
}
pub fn role(name: []const u8) ?Role {
    return (parse(name) orelse return null).which;
}

// Midi.settle disambiguates equal endpoint labels by appending " 2", " 3",
// etc. Input and output enumeration order can differ. Matching the first
// unsuffixed pair in that situation could drive a different desk's motors.
fn numberedCopy(label: []const u8) bool {
    const at = std.mem.findScalarLast(u8, label, ' ') orelse return false;
    const suffix = label[at + 1 ..];
    if (suffix.len == 0 or suffix.len > 2) return false;
    for (suffix) |c| if (!std.ascii.isDigit(c)) return false;
    const n = std.fmt.parseInt(u8, suffix, 10) catch return false;
    return n >= 2 and parse(label[0..at]) != null;
}

pub const Pair = struct {
    input: u8,
    output: u8,
    uid: i32,
    output_uid: i32,
    source: u32,
    destination: u32,

    pub fn find(m: *const Midi, which: Role) ?Pair {
        if (m.stale.load(.acquire)) return null;
        var model: ?Name = null;
        var ends: [2]u8 = undefined;
        for ([_]Midi.Side{ .in, .out }, 0..) |side, n| {
            const slots = m.slots.getPtrConst(side);
            var match: ?u8 = null;
            for (slots.items[0..slots.count], 0..) |*slot, i| {
                if (i == Midi.own or slot.endpoint == 0) continue;
                const id = parse(slot.name.text()) orelse {
                    if (numberedCopy(slot.name.text())) return null;
                    continue;
                };
                if (model) |prev| {
                    if (prev.model != id.model or !eq(prev.instance, id.instance)) return null;
                } else model = id;
                if (id.which != which) continue;
                if (match != null) return null;
                match = @intCast(i);
            }
            ends[n] = match orelse return null;
        }
        const a = m.slots.getPtrConst(.in).items[ends[0]];
        const b = m.slots.getPtrConst(.out).items[ends[1]];
        return .{ .input = ends[0], .output = ends[1], .uid = a.unique, .output_uid = b.unique, .source = a.endpoint, .destination = b.endpoint };
    }
    pub fn connected(p: Pair, m: *const Midi, which: Role) bool {
        return std.meta.eql(p, find(m, which) orelse return false) and m.endpoint(p.output) == p.destination;
    }
};

test "WING general port is never mistaken for an MCU extender" {
    const equal = std.testing.expectEqual;
    for ([_][]const u8{ "WING 4", "WING Port 4", "WING MIDI Control", "WING-Compact Port 2", "WING-Rack Port 2", "WING RACK MIDI DAW 2", "BEHRINGER WING-Rack Port 2 (3)" }) |label| try equal(Role.control, role(label).?);
    try equal(Role.daw1, role("WING-Compact Port 1").?);
    try equal(Role.daw2, role("WING 2").?);
    try equal(Role.daw3, role("WING MIDI DAW 3").?);
    for ([_][]const u8{ "SWING 4", "WING", "Port 2", "WING-Compact Port 3", "WING RACK 4", "WING 4 MIDI DIN", "Wingman Port 1", "MIDI Control" }) |label| try equal(null, role(label));
}
