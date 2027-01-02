//! One plug-in, whatever its format: a song with a single track, on which the device
//! stands. The host's song leads it, the host's sound goes in, and the host sees the
//! knobs as its own. The formats only translate.
//!
//! The main thread makes and frees it, changes it, and calls `pulse` again and again. The
//! audio thread calls `note`, `move` and `turn` with what comes, and then `run`. A format
//! whose hosts may send keys from any thread calls `post` and `calm` instead.
const std = @import("std");
const sig = @import("../rack/signal.zig");
const Engine = @import("../rack/engine.zig");
const Mts = @import("../rack/mts.zig");
const Module = @import("../rack/module.zig");
const Track = @import("../rack/track.zig");
const Drum = @import("../rack/drum.zig");
const Session = @import("../app/session.zig");
const Project = @import("../app/project.zig");
const panel = @import("../app/ui/panel.zig");
const Label = @import("../rack/label.zig");
const midi = @import("midi");
const Shelf = @import("shelf.zig");
const Ring = @import("../rack/ring.zig").Ring;
const Atomic = @import("wide").Value;
const Core = @This();
pub const Device = Shelf.Device;

/// A setting that the host can turn. It is a share of its way there.
pub const Param = struct {
    id: u32,
    name: Label,
    part: u8,
    index: u16,
    about: *const Module.Param,
    /// Where it begins.
    begins: f32 = 0,
    /// Steps from one end to the other, or 0 if it moves freely.
    pub fn steps(p: *const Param) u32 {
        const long: u32 = @intCast(p.about.max - p.about.min);
        return if (p.about.labels != null or !p.about.log and long <= 24) long else 0;
    }
};
/// The switch that lets everything through an effect. No other setting has this number.
pub const bypass_id = 0x7ffffff0;

/// Where the host is told what somebody does in the window. Main thread.
pub const Host = struct {
    context: *anyopaque,
    /// Somebody takes hold of a knob, turns it, and lets go. The number is that of the
    /// setting in `params`, and the one after the last is the switch.
    hold: *const fn (*anyopaque, usize) void,
    turn: *const fn (*anyopaque, usize, f32) void,
    leave: *const fn (*anyopaque, usize) void,
    /// Everything may be different now.
    renewed: *const fn (*anyopaque) void,
    /// Something has changed that is no setting of the host.
    changed: *const fn (*anyopaque) void,
    /// The sound comes out later or earlier than before.
    late: *const fn (*anyopaque) void,
};
/// A host can supply playback and tempo without a position. A reported beat
/// of zero is meaningful, including when a loop jumps back to the start.
pub const Song = struct { playing: bool = false, beat: ?f64 = null, tempo: f64 = 120 };

alloc: std.mem.Allocator,
device: *const Device,
session: *Session,
rate: f64,
params: []Param,
/// The numbers that the parts have in the rack.
parts: [Shelf.most_parts]Atomic(u32) = @splat(.init(0)),
/// The whole values that the host knows, and its shares.
told: []Atomic(i32),
shares: []Atomic(f32),
told_off: Atomic(bool) = .init(false),
/// Something of that has not reached its knob yet.
waits: Atomic(bool) = .init(false),
/// What the main thread asks for while the audio thread plays, as the bits of a share, or
/// `none`. The last one is the switch.
wishes: []Atomic(u32),
asked: Atomic(bool) = .init(false),
/// The clock of the audio thread as others see it, and as `pulse` saw it the last time.
clock: Atomic(u64) = .init(0),
clocked: u64 = 0,
/// Whether the format has no other way than `ask`, so that nothing asked for may be lost.
trusts: bool = false,
/// Hosts may save, load and start again on another thread than the one with the window.
/// Whoever has it may take it again.
owner: Atomic(std.Thread.Id) = .init(nobody),
depth: u32 = 0,
host: ?Host = null,
/// The knob that somebody holds in the window, as far as the host knows.
held: ?usize = null,
/// How late the host believes the sound to be.
late: u32 = 0,
/// The history had this number the last time.
kept: u64 = 0,
/// The session that belongs to this number is another one.
turnover: u32 = 0,
// Audio thread.
ran: Atomic(bool) = .init(false),
guest: Engine.Host = .{},
/// So many frames until it asks again how it is tuned.
untuned: u32 = 0,
events: [2048]Event = undefined,
count: usize = 0,
turns: [4096]Engine.Host.Turn = undefined,
turned: usize = 0,
now: u64 = 1 << 32,
/// When the host has turned each knob the last time.
turned_at: []u64,
/// The keys that are down, by their channels.
down: [16]u128 = @splat(0),
room: [chunk]sig.Pair = undefined,
/// The host has used the switch.
switched: bool = false,
/// Something has come at the side since the host has plugged it in. Many hosts always have
/// silence there, and whoever listened to that would never hear anything.
sided: Atomic(bool) = .init(false),
// Any thread.
/// What a host has said from a thread that does not play. `run` takes it in when a buffer
/// begins, so that only the audio thread touches the keys.
mail: Ring(Mail, 2048) = .{},
/// The queue is for one thread that writes, and a host may have two.
posting: Atomic(bool) = .init(false),

const none = 0xffffffff;
const nobody: std.Thread.Id = 0;
pub fn seize(c: *Core) void {
    const me = std.Thread.getCurrentId();
    if (c.owner.load(.acquire) != me) {
        while (c.owner.cmpxchgWeak(nobody, me, .acquire, .monotonic) != null) std.Thread.yield() catch {};
    }
    c.depth += 1;
}
pub fn free(c: *Core) void {
    c.depth -= 1;
    if (c.depth == 0) c.owner.store(nobody, .release);
}

const Event = struct { frame: u32, played: Engine.Played };
/// Three bytes as they come from a device and their frame, or the wish to let go of all.
const Mail = struct { frame: u32 = 0, data: [3]u8 = @splat(0), quiet: bool = false };
/// So much is played at once. It is a whole number of blocks.
const chunk = 4 * sig.block;

/// The tables of the synths are made with the first one that needs them, and hosts may
/// make plug-ins on several threads.
var gate: Atomic(bool) = .init(false);
pub fn enter() void {
    while (gate.cmpxchgWeak(false, true, .acquire, .monotonic) != null) std.Thread.yield() catch {};
}
pub fn leave() void {
    gate.store(false, .release);
}

pub fn create(alloc: std.mem.Allocator, d: *const Device, rate: f64) !*Core {
    enter();
    defer leave();
    const session = try stage(alloc, d, rate);
    errdefer session.destroy();
    var list: std.ArrayList(Param) = .empty;
    errdefer list.deinit(alloc);
    var part: usize = 0;
    while (d.part(part)) |kind| : (part += 1) for (Module.describe(kind).params, 0..) |*p, i| {
        // These engines switch their voice limits at a block boundary.
        // Keep the selectors fixed in the rack but let hosts recall them.
        // This export only exposes Main. A-D belong to the project patch.
        if (kind == .drums and i >= Drum.bus(0) and i <= Drum.bus(Drum.pads - 1)) continue;
        const voice_limit = if (Module.voiceIndex(kind)) |v| i == v else false;
        if (p.hidden or (p.fixed and !voice_limit)) continue;
        try list.append(alloc, .{ .id = numberOf(d, part, p.name), .name = nameOf(d, part, p.name), .part = @intCast(part), .index = @intCast(i), .about = p });
    };
    const params = try list.toOwnedSlice(alloc);
    errdefer alloc.free(params);
    const told = try alloc.alloc(Atomic(i32), params.len);
    errdefer alloc.free(told);
    const shares = try alloc.alloc(Atomic(f32), params.len);
    errdefer alloc.free(shares);
    const wishes = try alloc.alloc(Atomic(u32), params.len + 1);
    errdefer alloc.free(wishes);
    @memset(wishes, .init(none));
    const turned_at = try alloc.alloc(u64, params.len + 1);
    errdefer alloc.free(turned_at);
    @memset(turned_at, 0);
    const c = try alloc.create(Core);
    errdefer alloc.destroy(c);
    Mts.join();
    errdefer Mts.leaveAlone();
    c.* = .{ .alloc = alloc, .device = d, .session = session, .rate = rate, .params = params, .told = told, .shares = shares, .wishes = wishes, .turned_at = turned_at };
    try c.settle();
    for (params, shares) |*p, *x| p.begins = x.load(.monotonic);
    c.late = c.behind();
    c.kept = session.history.count;
    return c;
}
/// Nobody plays it any more.
pub fn destroy(c: *Core) void {
    const alloc = c.alloc;
    Mts.leaveAlone();
    c.session.destroy();
    alloc.free(c.params);
    alloc.free(c.told);
    alloc.free(c.shares);
    alloc.free(c.wishes);
    alloc.free(c.turned_at);
    alloc.destroy(c);
}
/// Channels that go in: the sound, and what comes at the side.
const ways = 4;
/// A song with one track and the device on it.
fn stage(alloc: std.mem.Allocator, d: *const Device, rate: f64) !*Session {
    const s = try Session.blank(alloc, rate);
    errdefer s.destroy();
    // What comes out goes to a mixer, so nothing has to end at full scale.
    s.patch.offline = true;
    s.out = try s.put(.out, 0, 0);
    s.out.set(0, 100);
    if (d.instrument()) {
        _ = try s.addTrack(.midi);
        _ = try s.load(0, d.item, null);
        if (d.sort == .drum) s.pickLane(Track.drum_lane);
    } else {
        // A group has nothing but its channel.
        const i = try s.addTrack(.group);
        const m = try s.load(i, d.item, null);
        const in = try s.put(.input, 0, s.strips.items[i].module.id);
        try s.patch.connect(in, 0, m, 0);
        if (d.side()) |jack| try s.patch.connect(in, 3, m, jack);
    }
    // Only the song itself has a limit for that.
    s.strips.items[0].channel.set(0, 100);
    try s.engine.publish(&s.patch);
    try s.history.mark(s);
    return s;
}
fn twins(d: *const Device, part: usize) struct { usize, usize } {
    const kind = d.part(part).?;
    var before: usize = 0;
    var many: usize = 0;
    var i: usize = 0;
    while (d.part(i)) |k| : (i += 1) if (k == kind) {
        if (i < part) before += 1;
        many += 1;
    };
    return .{ before, many };
}
/// The number of a setting follows from what it is called and not from where it stands,
/// so that new ones can come in anywhere.
fn numberOf(d: *const Device, part: usize, name: []const u8) u32 {
    var h = std.hash.Fnv1a_32.init();
    if (d.item.patch() != null) {
        h.update(Module.word(d.part(part).?));
        h.update(&.{ '0' + @as(u8, @intCast(twins(d, part)[0])), '.' });
    }
    h.update(name);
    return h.final() & 0x3fffffff;
}
fn nameOf(d: *const Device, part: usize, name: []const u8) Label {
    if (d.item.patch() == null) return .from(name);
    const before, const many = twins(d, part);
    var buf: [128]u8 = undefined;
    const title = Module.describe(d.part(part).?).name;
    return .from((if (many > 1) std.fmt.bufPrint(&buf, "{s} {d} {s}", .{ title, before + 1, name }) else std.fmt.bufPrint(&buf, "{s} {s}", .{ title, name })) catch name);
}
/// Main thread: finds the parts again, and tells what their knobs say. Fails if the song
/// does not have this device on its track.
fn settle(c: *Core) !void {
    const s = c.session;
    var found: [Shelf.most_parts]*Module = undefined;
    try locate(s, c.device, &found);
    for (c.parts[0..], 0..) |*to, i| to.store(if (c.device.part(i) != null) found[i].id else 0, .release);
    for (c.params, c.told, c.shares) |*p, *t, *x| {
        const m = found[p.part];
        t.store(m.get(p.index), .monotonic);
        x.store(m.shareAt(p.index, @floatFromInt(m.get(p.index))), .monotonic);
    }
    if (!c.device.instrument()) c.told_off.store(found[0].off.load(.monotonic), .monotonic);
}
/// The parts of the device in their own order, which is the one of the rack.
fn locate(s: *const Session, d: *const Device, found: *[Shelf.most_parts]*Module) !void {
    if (s.strips.items.len != 1) return error.NotAProject;
    var n: usize = 0;
    for (s.places.items) |p| {
        const m = s.patch.find(p.id).?;
        // The rack brings its pads, and a song its track, its channel and its ends.
        if (m.parent != 0) continue;
        switch (m.kind) {
            .track, .channel, .out, .input => continue,
            else => {},
        }
        if (d.part(n) != m.kind) return error.NotAProject;
        found[n] = m;
        n += 1;
    }
    if (d.part(n) != null) return error.NotAProject;
}
/// Main thread.
pub fn module(c: *const Core, part: usize) ?*Module {
    return c.session.patch.find(c.parts[part].load(.monotonic));
}
pub fn indexOf(c: *const Core, id: u32) ?usize {
    return for (c.params, 0..) |*p, i| {
        if (p.id == id) break i;
    } else null;
}
/// Any thread: where the host has a knob, or where somebody has turned it.
pub fn shareOf(c: *const Core, k: usize) f32 {
    const wish = c.wishes[k].load(.acquire);
    if (wish != none) return @bitCast(wish);
    return if (k == c.params.len) @floatFromInt(@intFromBool(c.told_off.load(.monotonic))) else c.shares[k].load(.monotonic);
}
/// What a knob says at a share of its way.
pub fn say(c: *const Core, k: usize, share: f32, buf: *[16]u8) []const u8 {
    if (k == c.params.len) return if (share >= 0.5) "On" else "Off";
    const p = &c.params[k];
    return panel.worded(c.module(p.part) orelse return "", p.index, std.math.clamp(share, 0, 1), buf);
}
/// The share that somebody means who types this.
pub fn understand(c: *const Core, k: usize, text: []const u8) ?f32 {
    const x = std.mem.trim(u8, text, " \t");
    if (k == c.params.len) return if (std.ascii.eqlIgnoreCase(x, "on")) 1 else if (std.ascii.eqlIgnoreCase(x, "off")) 0 else null;
    const p = &c.params[k];
    const m = c.module(p.part) orelse return null;
    if (p.about.labels) |all| {
        for (all, 0..) |l, i| if (std.ascii.eqlIgnoreCase(l, x)) return m.shareAt(p.index, @floatFromInt(p.about.min + @as(i32, @intCast(i))));
        return null;
    }
    var end: usize = 0;
    while (end < x.len and (std.ascii.isDigit(x[end]) or x[end] == '-' or x[end] == '+' or x[end] == '.')) end += 1;
    const v = (std.fmt.parseFloat(f32, x[0..end]) catch return null) * std.math.pow(f32, 10, @floatFromInt(p.about.digits));
    if (!std.math.isFinite(v)) return null;
    return m.shareAt(p.index, std.math.clamp(v, @as(f32, @floatFromInt(p.about.min)), @as(f32, @floatFromInt(p.about.max))));
}
/// Main thread, while nothing plays or as somebody who types: brings a knob to a share.
pub fn set(c: *Core, k: usize, share: f32) void {
    if (!std.math.isFinite(share)) return;
    if (k == c.params.len) {
        if (c.device.instrument()) return;
        c.told_off.store(share >= 0.5, .monotonic);
        if (c.module(0)) |m| m.off.store(share >= 0.5, .monotonic);
        return;
    }
    const p = &c.params[k];
    const m = c.module(p.part) orelse return;
    c.keep(k, m, share);
    m.set(p.index, c.told[k].load(.monotonic));
}
/// The same while it plays: the audio thread does it with its next buffer. Many hosts tell
/// both threads of what they turn, and this one later. So it only counts if the other one
/// has not heard of this knob for a while.
pub fn ask(c: *Core, k: usize, share: f32) void {
    if (!std.math.isFinite(share)) return;
    c.wishes[k].store(@bitCast(std.math.clamp(share, 0, 1)), .release);
    c.asked.store(true, .release);
}
/// Main thread: nobody plays after all, so what was asked for happens here.
pub fn heed(c: *Core) void {
    if (!c.asked.swap(false, .acquire)) return;
    for (c.wishes, 0..) |*w, k| {
        const x = w.swap(none, .acq_rel);
        if (x != none) c.set(k, @bitCast(x));
    }
}
/// What the host has turned is known before the knob moves, so nobody takes it for a hand
/// in the window.
fn keep(c: *Core, k: usize, m: *const Module, share: f32) void {
    const x = std.math.clamp(share, 0, 1);
    c.shares[k].store(x, .monotonic);
    c.told[k].store(@intFromFloat(@round(m.valueAt(c.params[k].index, x))), .release);
}

/// Main thread: tells the host what has happened here. Again and again, best thirty times
/// a second while the window is open. `busy` says that somebody still holds something.
pub fn pulse(c: *Core, busy: bool) void {
    const s = c.session;
    _ = s.tend();
    s.engine.collect();
    const clock = c.clock.load(.monotonic);
    if (clock == c.clocked) c.heed();
    c.clocked = clock;
    // A new sound for a sampler brings a new module.
    var found: [Shelf.most_parts]*Module = undefined;
    locate(s, c.device, &found) catch return;
    for (c.parts[0..], 0..) |*to, i| if (c.device.part(i) != null) to.store(found[i].id, .release);
    var any = false;
    for (c.params, 0..) |*p, k| {
        const m = found[p.part];
        const old = c.told[k].load(.acquire);
        if (m.get(p.index) == old) continue;
        // The audio thread may be between the two.
        if (c.waits.load(.seq_cst)) break;
        const v = m.get(p.index);
        if (v == old or c.told[k].load(.acquire) != old) continue;
        const share = m.shareAt(p.index, @floatFromInt(v));
        c.shares[k].store(share, .monotonic);
        c.told[k].store(v, .release);
        c.tell(k, share);
        any = true;
    }
    if (!c.device.instrument()) {
        const off = found[0].off.load(.monotonic);
        if (off != c.told_off.load(.monotonic) and !c.waits.load(.seq_cst)) {
            c.told_off.store(off, .monotonic);
            c.tell(c.params.len, @floatFromInt(@intFromBool(off)));
            any = true;
        }
    }
    if (!busy) c.loosen();
    const h = c.host orelse return;
    if (c.behind() != c.late) {
        c.late = c.behind();
        h.late(h.context);
    }
    if (!busy and s.history.count != c.kept) {
        c.kept = s.history.count;
        // The host has heard of the knobs by itself.
        if (!any) h.changed(h.context);
    }
}
fn tell(c: *Core, k: usize, share: f32) void {
    const h = c.host orelse return;
    if (c.held != k) {
        c.loosen();
        h.hold(h.context, k);
        c.held = k;
    }
    h.turn(h.context, k, share);
}
/// Nobody holds anything any more.
pub fn loosen(c: *Core) void {
    const k = c.held orelse return;
    c.held = null;
    const h = c.host orelse return;
    h.leave(h.context, k);
}
/// Any thread: by how many frames the sound comes out later than it goes in.
pub fn behind(c: *const Core) u32 {
    var late: u32 = 0;
    for (c.parts[0..], 0..) |*p, i| if (c.device.part(i) != null) {
        if (c.session.patch.find(p.load(.monotonic))) |m| late = @max(late, m.late());
    };
    return late;
}

const mark = "Symbiosis device 1\n";
/// Main thread: everything that belongs to the device, with its sounds. The caller frees
/// it.
pub fn save(c: *Core, alloc: std.mem.Allocator) ![]u8 {
    c.seize();
    defer c.free();
    const text = try Project.write(alloc, c.session);
    defer alloc.free(text);
    var out: std.Io.Writer.Allocating = .init(alloc);
    errdefer out.deinit();
    try out.writer.print("{s}{s}{s}\n", .{ mark, c.device.word, if (c.sided.load(.monotonic)) " side" else "" });
    // The song has whole values, and the host may have had one between two of them.
    for (c.params, c.told, c.shares) |*p, *t, *x| {
        const m = c.module(p.part) orelse continue;
        const share = x.load(.monotonic);
        if (t.load(.monotonic) == m.get(p.index) and share != m.shareAt(p.index, @floatFromInt(m.get(p.index)))) try out.writer.print("={x} {d}\n", .{ p.id, share });
    }
    try out.writer.writeAll(text);
    return out.toOwnedSlice();
}
/// Main thread: takes over what was saved. It may play meanwhile. If that is something
/// else, all stays as it was.
pub fn load(c: *Core, text: []const u8) !void {
    c.seize();
    defer c.free();
    const rest = std.mem.cutPrefix(u8, text, mark) orelse return error.NotAProject;
    const line = std.mem.findScalar(u8, rest, '\n') orelse return error.NotAProject;
    const word = std.mem.cutSuffix(u8, rest[0..line], " side") orelse rest[0..line];
    if (!std.mem.eql(u8, word, c.device.word)) return error.NotAProject;
    var song = rest[line + 1 ..];
    const finer = song;
    while (song.len > 0 and song[0] == '=') song = song[(std.mem.findScalar(u8, song, '\n') orelse return error.NotAProject) + 1 ..];
    enter();
    defer leave();
    const other = try c.revive(song, c.rate);
    c.session.become(other) catch |e| {
        other.destroy();
        return e;
    };
    c.sided.store(word.len < line, .monotonic);
    c.turnover +%= 1;
    try c.settle();
    var lines = std.mem.splitScalar(u8, finer[0 .. finer.len - song.len], '\n');
    while (lines.next()) |x| if (x.len > 0) c.refine(x);
    // Those were about what was there before.
    for (c.wishes) |*w| w.store(none, .release);
    c.session.engine.collect();
    c.held = null;
    c.kept = c.session.history.count;
    if (c.host) |h| h.renewed(h.context);
}
/// The finer value of a knob, if it still belongs to its whole one.
fn refine(c: *Core, line: []const u8) void {
    var words = std.mem.splitScalar(u8, line[1..], ' ');
    const k = c.indexOf(std.fmt.parseInt(u32, words.first(), 16) catch return) orelse return;
    const share = std.fmt.parseFloat(f32, words.next() orelse return) catch return;
    const p = &c.params[k];
    const m = c.module(p.part) orelse return;
    if (!(share >= 0 and share <= 1) or @as(i32, @intFromFloat(@round(m.valueAt(p.index, share)))) != c.told[k].load(.monotonic)) return;
    c.shares[k].store(share, .monotonic);
}
/// A song from what was saved, if it has this device and nothing that does not belong
/// there.
fn revive(c: *const Core, text: []const u8, rate: f64) !*Session {
    const s = try Project.read(c.alloc, rate, text);
    errdefer s.destroy();
    var found: [Shelf.most_parts]*Module = undefined;
    try locate(s, c.device, &found);
    s.patch.offline = true;
    for (s.patch.modules.items) |m| m.offline = true;
    try s.history.mark(s);
    return s;
}
/// Main thread, while nobody plays: from now on it plays at this rate, and nothing of
/// what it has played before is left.
pub fn prepare(c: *Core, rate: f64) !void {
    if (!(rate >= 1000 and rate <= 768000)) return error.Rate;
    if (rate == c.rate and !c.ran.load(.acquire)) return;
    c.seize();
    defer c.free();
    const text = try Project.write(c.alloc, c.session);
    defer c.alloc.free(text);
    enter();
    defer leave();
    const other = try c.revive(text, rate);
    const old = c.session;
    c.session = other;
    c.kept = other.history.count;
    c.rate = rate;
    c.turnover +%= 1;
    old.destroy();
    c.ran.store(false, .monotonic);
    c.down = @splat(0);
    c.count = 0;
    c.turned = 0;
    while (c.mail.pop()) |_| {}
    c.guest.holds = 0;
    // The host still has the finer values.
    var found: [Shelf.most_parts]*Module = undefined;
    try locate(other, c.device, &found);
    for (c.parts[0..], 0..) |*to, i| to.store(if (c.device.part(i) != null) found[i].id else 0, .release);
}

// Audio thread. What has the same frame has to come in its order.
fn push(c: *Core, frame: usize, p: Engine.Played) void {
    if (c.count == c.events.len) return;
    c.events[c.count] = .{ .frame = @intCast(@min(frame, 1 << 24)), .played = p };
    c.count += 1;
}
/// On a track, channel 10 plays the drums. Here all channels play the one device.
fn apart(channel: u4) u4 {
    return if (channel == 9) 8 else channel;
}
pub fn note(c: *Core, frame: usize, on: bool, from: u4, pitch: u7, velocity: f64) void {
    if (!c.device.instrument()) return;
    const channel = apart(from);
    const bit = @as(u128, 1) << pitch;
    // Of two that are the same, only the first one counts.
    if ((c.down[channel] & bit != 0) == on) return;
    if (c.count == c.events.len) return;
    c.down[channel] ^= bit;
    const v = if (std.math.isFinite(velocity)) std.math.clamp(velocity, 0, 1) else 0.8;
    c.push(frame, .{ .time = 0, .on = on, .pitch = pitch, .velocity = if (on) @max(1, @as(u7, @intFromFloat(@round(v * 127)))) else 0, .channel = channel });
}
/// A wheel or a lever, by its number in MIDI, or `midi.bend` or `midi.pressure`.
pub fn move(c: *Core, frame: usize, from: u4, number: u8, value: f64, pitch: ?u7) void {
    if (!c.device.instrument() or !std.math.isFinite(value)) return;
    const channel = apart(from);
    // All notes off, or all sound.
    if (number == 120 or number == 123) return c.hush(frame, channel);
    if (number > midi.bend) return;
    c.push(frame, .{ .time = 0, .channel = channel, .move = .{ .number = number, .value = @floatCast(std.math.clamp(value, @as(f64, if (number == midi.bend) -1 else 0), 1)), .pitch = pitch } });
}
/// Three bytes as they come from a device.
pub fn message(c: *Core, frame: usize, data: [3]u8) void {
    const channel: u4 = @intCast(data[0] & 15);
    const a: u7 = @truncate(data[1]);
    const b: u7 = @truncate(data[2]);
    const whole = @as(f64, @floatFromInt(b)) / 127;
    switch (data[0] >> 4) {
        8 => c.note(frame, false, channel, a, 0),
        9 => c.note(frame, b > 0, channel, a, whole),
        10 => c.move(frame, channel, midi.pressure, whole, a),
        11 => c.move(frame, channel, a, whole, null),
        13 => c.move(frame, channel, midi.pressure, @as(f64, @floatFromInt(a)) / 127, null),
        14 => {
            const v: f64 = @floatFromInt((@as(i32, b) << 7 | a) - 8192);
            c.move(frame, channel, midi.bend, v / @as(f64, if (v < 0) 8192 else 8191), null);
        },
        else => {},
    }
}
/// Any thread: the same bytes from a host that does not say on which thread it sends them.
/// They count with the next buffer, at their frame in it and in the order in which they
/// came. From the audio thread right before a buffer that is as exact as `message`.
pub fn post(c: *Core, frame: usize, data: [3]u8) void {
    c.send(.{ .frame = @intCast(@min(frame, 1 << 24)), .data = data });
}
/// Any thread: lets go of everything when the next buffer begins.
pub fn calm(c: *Core) void {
    c.send(.{ .quiet = true });
}
fn send(c: *Core, m: Mail) void {
    // Held for as long as it takes to write one of them down.
    while (c.posting.cmpxchgWeak(false, true, .acquire, .monotonic) != null) std.atomic.spinLoopHint();
    defer c.posting.store(false, .release);
    _ = c.mail.push(m);
}
/// Any thread: the host has nothing at the side any more.
pub fn unplug(c: *Core) void {
    c.sided.store(false, .monotonic);
}
/// Lets go of all keys of a channel.
fn hush(c: *Core, frame: usize, channel: u4) void {
    var keys = c.down[apart(channel)];
    while (keys != 0) : (keys &= keys - 1) c.note(frame, false, channel, @intCast(@ctz(keys)), 0);
}
/// Lets go of this key, or of all, on this channel, or on all.
pub fn lift(c: *Core, frame: usize, channel: ?u4, pitch: ?u7) void {
    for (0..16) |i| if (channel == null or apart(channel.?) == i) {
        if (pitch) |p| c.note(frame, false, @intCast(i), p, 0) else c.hush(frame, @intCast(i));
    };
}
pub fn hasRepeatMemory(c: *const Core) bool {
    return c.device.part(0) == .cl1_repeat or c.device.part(0) == .cl1_memory;
}
/// Discard an old slice on a host reset or sample-position discontinuity.
/// Touch only the audio thread's current plan.
pub fn clearRepeatMemory(c: *Core) void {
    if (!c.hasRepeatMemory()) return;
    const plan = c.session.engine.plan orelse return;
    const m = plan.moduleOf(c.parts[0].load(.acquire)) orelse return;
    if (m.kind == .cl1_repeat) m.state.fx.fx.cl1_repeat.state.reset();
    if (m.kind == .cl1_memory) m.state.fx.fx.cl1_memory.state.reset();
}
/// Lets go of everything.
pub fn silence(c: *Core) void {
    c.clearRepeatMemory();
    for (0..16) |i| {
        c.hush(0, @intCast(i));
        c.move(0, @intCast(i), 64, 0, null);
        c.move(0, @intCast(i), midi.bend, 0, null);
    }
}
/// The host turns a knob. The order counts for each knob, but not between them.
pub fn turn(c: *Core, frame: usize, k: usize, share: f64) void {
    if (!std.math.isFinite(share) or k > c.params.len) return;
    c.turned_at[k] = c.now;
    c.waits.store(true, .seq_cst);
    if (k == c.params.len) {
        c.told_off.store(share >= 0.5, .monotonic);
        c.switched = true;
        return;
    }
    if (c.turned == c.turns.len) return;
    const p = &c.params[k];
    const x: f32 = @floatCast(std.math.clamp(share, 0, 1));
    c.turns[c.turned] = .{ .frame = @intCast(@min(frame, 1 << 24)), .id = c.parts[p.part].load(.acquire), .index = p.index, .share = x };
    c.turned += 1;
    // Which value that is follows from the knob alone.
    const v = if (p.about.labels != null) @round(Module.sweepAt(p.about, x)) else Module.sweepAt(p.about, x);
    c.shares[k].store(x, .monotonic);
    c.told[k].store(@intFromFloat(@round(v)), .release);
}
/// Plays so many frames with all that has come. A side that is missing stays silent, and
/// one that nobody wants to hear is left out. The first two
/// channels that go in are the sound, and the next two are the side.
pub fn run(c: *Core, frames: usize, song: Song, input: []const ?[*]const f32, output: []const ?[*]f32) void {
    const e = &c.session.engine;
    const g = &c.guest;
    e.host = g;
    if (frames > 0 and c.asked.swap(false, .acquire)) for (c.wishes, 0..) |*w, k| {
        const x = w.load(.acquire);
        if (x == none) continue;
        const before = c.turned_at[k];
        if (c.trusts or c.now - before > @as(u64, @intFromFloat(c.rate / 4))) c.turn(0, k, @as(f32, @bitCast(x)));
        c.turned_at[k] = before;
        // Unless somebody has asked for something else in the meantime.
        _ = w.cmpxchgStrong(x, none, .acq_rel, .monotonic);
    };
    defer c.waits.store(false, .seq_cst);
    if (frames == 0) {
        // Some hosts only turn knobs that way. Keys wait for the next buffer.
        const plan = e.plan orelse e.staged() orelse return;
        g.turns = c.turns[0..c.turned];
        g.turn(plan, std.math.maxInt(usize), 0, c.rate);
        c.turned = 0;
        return c.flip(plan);
    }
    c.ran.store(true, .release);
    // What came from other threads is first, as it was said before this buffer.
    while (c.mail.pop()) |m| if (m.quiet) c.silence() else c.message(m.frame, m.data);
    if (Mts.available) {
        // Another plug-in may say how all are tuned.
        c.untuned -|= @intCast(@min(frames, 1 << 20));
        if (c.untuned == 0) {
            c.untuned = 4096;
            e.tune(Mts.listen() orelse &.usual);
        }
    }
    std.sort.block(Engine.Host.Turn, c.turns[0..c.turned], {}, struct {
        fn before(_: void, a: Engine.Host.Turn, b: Engine.Host.Turn) bool {
            return a.frame < b.frame;
        }
    }.before);
    std.sort.block(Event, c.events[0..c.count], {}, struct {
        fn before(_: void, a: Event, b: Event) bool {
            return a.frame < b.frame;
        }
    }.before);
    g.tempo = song.tempo;
    const speed = g.pace() * 960 / 60 / c.rate;
    // With a tempo-only transport, restart at zero once and continue the
    // repeat grid from the last rendered tick across host buffer boundaries.
    const start = if (song.beat) |beat| beat * 960 else if (e.running and c.hasRepeatMemory()) e.position else 0;
    var turns: []Engine.Host.Turn = c.turns[0..c.turned];
    var heard: usize = 0;
    var done: usize = 0;
    while (done < frames) {
        const n = @min(chunk, frames - done);
        g.playing = song.playing;
        g.position = start + @as(f64, @floatFromInt(done)) * speed;
        g.count = @min(2, input.len);
        for (0..ways) |i| {
            const x = if (i < input.len) input[i] else null;
            g.input[i] = if (x) |p| p + done else &nothing;
        }
        if (input.len > 2) {
            if (!c.sided.load(.monotonic)) for (g.input[2..ways]) |x| for (x[0..n]) |v| if (@abs(v) > 0.00001) c.sided.store(true, .monotonic);
            if (c.sided.load(.monotonic)) g.count = ways;
        }
        var upto: usize = 0;
        while (upto < turns.len and (turns[upto].frame < done + n or done + n == frames)) : (upto += 1) turns[upto].frame -|= @intCast(done);
        g.turns = turns[0..upto];
        turns = turns[upto..];
        // A frame is a tick of this clock.
        c.now += n;
        while (heard < c.count and (c.events[heard].frame < done + n or done + n == frames)) : (heard += 1) {
            const at = @min(c.events[heard].frame -| done, n - 1);
            var p = c.events[heard].played;
            p.time = c.now - (n - at);
            _ = e.inbox.push(p);
        }
        e.time = .{ .now = c.now, .heard = c.now, .frame = 1 };
        if (e.plan orelse e.staged()) |plan| c.flip(plan);
        e.render(c.room[0..n]);
        for (output, 0..) |o, i| if (o) |p| for (p[done..][0..n], c.room[0..n]) |*y, x| {
            y.* = if (output.len == 1) (x[0] + x[1]) * 0.5 else switch (i) {
                0 => x[0],
                1 => x[1],
                else => 0,
            };
        };
        done += n;
    }
    c.count = 0;
    c.turned = 0;
    c.clock.store(c.now, .monotonic);
}
/// Brings the switch to where the host wants it.
fn flip(c: *Core, plan: anytype) void {
    if (!c.switched) return;
    c.switched = false;
    if (plan.moduleOf(c.parts[0].load(.acquire))) |m| m.off.store(c.told_off.load(.monotonic), .monotonic);
}
const nothing: [chunk]f32 = @splat(0);
