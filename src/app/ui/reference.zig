//! The reference page of the mix: a finished record that is loaded, heard in place
//! of the mix, and compared with it. How that is done is in `app/reference.zig`.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Reference = @import("../reference.zig");
const Profile = @import("../profile.zig");
const Advice = @import("../advice.zig");
const Screen = @import("../screen.zig");
const style = @import("style.zig");
const print = style.print;
const Versus = @This();

pub const Press = union(enum) {
    show,
    hide,
    load,
    /// The mix or the record.
    hear: bool,
    flip,
    seek,
    compare,
    stop,
    clear,
    /// The part that the numbers, the curve and the advice are about. Null for all.
    part: ?Advice.Part,
    network,
    /// Saves the numbers for a model on this computer.
    report,
};

/// Made when it is first needed.
it: ?Reference = null,
/// Whether the page is up in place of the desk.
open: bool = false,
part: ?Advice.Part = null,
/// Where the mix is rendered to. The window knows a good place.
folder: []const u8 = "",
/// Where the position of the record was drawn.
bar: [2]i32 = .{ 0, 1 },
/// What was drawn last.
seen: u64 = 0,

/// What the last comparison found, if there has been one.
pub fn findings(v: *const Versus) ?*const Advice.Findings {
    const r = &(v.it orelse return null);
    return if (r.mine == null) null else &r.findings;
}
pub fn deinit(v: *Versus, s: *Session) void {
    if (v.it) |*r| r.deinit(&s.engine.room);
    v.it = null;
}
/// Another song comes. The record stays, what was found out about this one does not.
pub fn newSong(ui: *Ui, s: *Session) void {
    const r = if (ui.versus.it) |*x| x else return;
    r.stop();
    s.engine.room.other.store(false, .monotonic);
    s.engine.room.play(r.io, null);
    r.mine = null;
    r.findings = .{};
}

fn get(ui: *Ui, s: *Session) !*Reference {
    const v = &ui.versus;
    if (v.it == null) v.it = .init(ui.io orelse return error.NoReference, s.engine.alloc);
    return &v.it.?;
}
/// How loud the mix is at the master, if it has been heard.
fn heard(ui: *const Ui) ?f32 {
    return if (ui.mix.reading.integrated > -70) ui.mix.reading.integrated else null;
}
/// A file for the page, from a panel or dropped onto it.
pub fn take(ui: *Ui, s: *Session, path: []const u8) void {
    const r = get(ui, s) catch |e| return ui.say(e);
    r.load(&s.engine.room, path) catch |e| return ui.say(e);
    ui.status = "The reference is read and measured. You can play on.";
}

/// Whether the record is heard in place of the mix.
pub fn other(s: *const Session) bool {
    return s.engine.room.other.load(.monotonic);
}
fn hear(ui: *Ui, s: *Session, theirs: bool) void {
    const v = &ui.versus;
    const r = if (v.it) |*x| x else null;
    if (r == null or r.?.record == null) {
        v.open = true;
        ui.tab = .mix;
        ui.low = true;
        ui.status = "Load a reference song first, or drop one here.";
        return;
    }
    if (theirs == other(s)) return;
    r.?.flip(&s.engine.room, heard(ui));
    ui.status = if (!theirs) "A: your mix." else if (r.?.matched) "B: the reference, at the loudness of your mix." else "B: the reference. Its peaks leave no room to make it as loud as your mix.";
}
fn compare(ui: *Ui, s: *Session) !void {
    const r = try get(ui, s);
    if (ui.versus.folder.len == 0) return error.NoReference;
    try r.workIn(ui.versus.folder);
    r.network = null;
    for ([_][]const u8{ ui.streams.chosen, ui.streams.usual }) |folder| {
        var network = ui.streams.network;
        network.folder = folder;
        if (folder.len > 0 and network.here(r.io, folder) catch false) {
            r.network = network;
            break;
        }
    }
    try r.compare(s);
    ui.status = "Your mix is rendered and compared. The song stays as it is.";
}

pub fn press(ui: *Ui, s: *Session, what: Press, x: i32) void {
    const v = &ui.versus;
    switch (what) {
        .show => {
            v.open = true;
            ui.tab = .mix;
            ui.low = true;
        },
        .hide => v.open = false,
        .load => ui.wants = .reference_file,
        .hear => |theirs| hear(ui, s, theirs),
        .flip => hear(ui, s, !other(s)),
        .seek => if (v.it) |*r| if (r.record) |record| {
            const share = std.math.clamp(@as(f64, @floatFromInt(x - v.bar[0])) / @as(f64, @floatFromInt(v.bar[1])), 0, 1);
            s.engine.room.seek.store(@intFromFloat(share * @as(f64, @floatFromInt(record.frames.len -| 1))), .monotonic);
        },
        .compare => compare(ui, s) catch |e| {
            ui.status = explain(e);
        },
        .stop => if (v.it) |*r| {
            r.stop();
            ui.status = "Stopped. Nothing has changed.";
        },
        .clear => if (v.it) |*r| r.clear(&s.engine.room),
        .part => |p| v.part = p,
        .network => ui.wants = .network,
        .report => if (ui.mix.reading.integrated <= -70) {
            ui.status = "Play the mix first, so that the report has its levels.";
        } else {
            ui.wants = .mix_report;
        },
    }
}
fn explain(e: anyerror) []const u8 {
    return switch (e) {
        error.NothingToExport, error.Silent => "There is nothing to hear in your song yet, so there is nothing to compare.",
        error.NoReference => "Load a reference song first.",
        error.NothingHeard, error.NotASound => "This file has no sound that can be read.",
        error.Busy => "One thing at a time.",
        else => "The comparison could not be done.",
    };
}

/// Called again and again. True if there is something new to see.
pub fn tick(ui: *Ui, s: *Session) bool {
    const v = &ui.versus;
    const r = if (v.it) |*x| x else return false;
    const before = r.stage();
    const busy = r.tick();
    const now = r.stage();
    if (before != now) {
        if (r.trouble) |e| {
            ui.status = explain(e);
        } else if (now == .ready and before == .measuring) {
            ui.status = if (r.findings.count == 0) "Nothing stands out against the reference." else "Compared. The largest differences come first.";
        }
        if (other(s)) r.level(&s.engine.room, heard(ui));
        return true;
    }
    // The position moves while the record is heard.
    const spot = s.engine.room.head.load(.monotonic) / 12000 + @as(u64, r.share()) * 1_000_000;
    defer v.seen = spot;
    return v.open and ui.tab == .mix and ui.low and (busy or spot != v.seen);
}

pub fn hint(ui: *const Ui) []const u8 {
    return if (ui.versus.open and ui.low and ui.tab == .mix) "Drop a finished song here. COMPARE renders your mix and says what differs. It changes nothing: you decide." else "";
}
fn time(buf: []u8, seconds: f64) []const u8 {
    const n: u64 = @intFromFloat(@max(0, seconds));
    return print(buf, "{d}:{d:0>2}", .{ n / 60, n % 60 });
}
const names = [_][]const u8{ "ALL", "VOICE", "DRUMS", "BASS", "OTHER" };

pub fn draw(ui: *Ui, s: *const Session) void {
    const d = ui.areas().detail;
    const y = d.y + 36;
    left(ui, s, 14, y, 280);
    const g = &ui.screen;
    var x: i32 = 310;
    g.rect(x - 8, y, 1, 184, style.edge);
    for (names, 0..) |name, i| {
        const p: ?Advice.Part = if (i == 0) null else @fromBackingInt(@intCast(i - 1));
        ui.small(x + @as(i32, @intCast(i)) * 50, y, 46, 18, name, style.teal, std.meta.eql(ui.versus.part, p), .{ .versus = .{ .part = p } });
    }
    table(ui, x, y + 26);
    x += 266;
    // In a narrow window the advice matters more than the curve.
    if (d.w >= 1120) {
        g.rect(x - 8, y, 1, 184, style.edge);
        curve(ui, x, y, 300);
        x += 316;
    }
    g.rect(x - 8, y, 1, 184, style.edge);
    advice(ui, x, y, d.x + d.w - x - 14);
}
fn left(ui: *Ui, s: *const Session, x: i32, y: i32, w: i32) void {
    const g = &ui.screen;
    const r: ?*Reference = if (ui.versus.it) |*it| it else null;
    var buf: [96]u8 = undefined;
    g.text(.small, x, y + 4, style.bright, "REFERENCE TRACK");
    ui.small(x + w - 70, y, 70, 18, "DESK", style.dim, false, .{ .versus = .hide });
    const record = if (r) |it| it.record else null;
    const stage: Reference.Stage = if (r) |it| it.stage() else .empty;
    g.text(.small, x, y + 30, if (record != null) style.audio else style.dim, style.fit(if (record != null) r.?.title() else if (stage == .loading) "Reading…" else "Drop a finished song here.", style.small(w - 66)));
    ui.small(x + w - 60, y + 24, 60, 20, "LOAD…", style.teal, false, .{ .versus = .load });
    const theirs = other(s);
    const half = @divTrunc(w - 4, 2);
    ui.small(x, y + 52, half, 24, "A   YOUR MIX", style.teal, !theirs, .{ .versus = .{ .hear = false } });
    ui.small(x + half + 4, y + 52, half, 24, "B   REFERENCE", if (record != null) style.audio else style.off, theirs, .{ .versus = .{ .hear = true } });
    const bar = w - 84;
    ui.versus.bar = .{ x, bar };
    g.rect(x, y + 86, bar, 6, style.deep);
    if (record) |sound| {
        const long: f64 = @floatFromInt(sound.frames.len);
        const at: f64 = @floatFromInt(s.engine.room.head.load(.monotonic));
        g.rect(x, y + 86, @intFromFloat(@as(f64, @floatFromInt(bar)) * std.math.clamp(at / long, 0, 1)), 6, style.audio);
        ui.hit(x, y + 80, bar, 18, .{ .versus = .seek });
        var a: [16]u8 = undefined;
        var b: [16]u8 = undefined;
        g.text(.small, x + bar + 8, y + 85, style.dim, print(&buf, "{s} / {s}", .{ time(&a, at / sound.rate), time(&b, long / sound.rate) }));
    }
    switch (stage) {
        .rendering, .measuring => {
            const share = r.?.share();
            g.text(.small, x, y + 110, style.bright, if (stage == .rendering) "Rendering your mix…" else if (share > 0 and share < 1000) print(&buf, "Taking the reference apart… {d} %", .{share / 10}) else "Measuring…");
            ui.small(x + w - 76, y + 104, 76, 20, "CANCEL", style.cv, false, .{ .versus = .stop });
        },
        else => {
            const can = stage == .ready;
            ui.small(x, y + 104, w - 82, 22, if (r != null and r.?.mine != null) "COMPARE AGAIN" else "COMPARE WITH MY MIX", if (can) style.teal else style.off, false, .{ .versus = .compare });
            ui.small(x + w - 76, y + 104, 76, 22, "REMOVE", if (can) style.dim else style.off, false, .{ .versus = .clear });
        },
    }
    if (theirs and r != null) g.text(.small, x, y + 138, style.audio, print(&buf, "B plays {d:.1} dB {s}{s}", .{ @abs(r.?.gain), if (r.?.gain < 0) "quieter" else "louder", if (r.?.matched) "" else ", held by its peaks" })) else if (record != null) g.text(.small, x, y + 138, style.dim, "Cmd+B switches. B is never exported.");
    if (r != null and r.?.mine != null) switch (r.?.missing) {
        .nothing => {},
        .no_network => ui.small(x, y + 158, w, 20, "BY INSTRUMENT NEEDS WATERSHED…", style.cv, false, .{ .versus = .network }),
        .old_system => g.text(.small, x, y + 164, style.dim, "By instrument needs a newer macOS."),
        .failed => g.text(.small, x, y + 164, style.cv, "The reference could not be taken apart."),
    };
}
/// The two sides of what the numbers are about.
fn sides(ui: *Ui) struct { ?Profile, ?Profile, f32, f32 } {
    const r = if (ui.versus.it) |*it| it else return .{ null, null, 0, 0 };
    const theirs: ?Profile = if (r.record == null) null else if (ui.versus.part) |p| r.theirs.part[@backingInt(p)] else r.theirs.whole;
    const mine: ?Profile = if (r.mine) |m| if (ui.versus.part) |p| m.part[@backingInt(p)] else m.whole else null;
    // A part is as loud as it is within its song.
    const mine_from: f32 = if (ui.versus.part == null) 0 else if (r.mine) |m| m.base orelse m.whole.integrated else 0;
    const theirs_from: f32 = if (ui.versus.part == null) 0 else r.theirs.base orelse r.theirs.whole.integrated;
    return .{ mine, theirs, mine_from, theirs_from };
}
fn table(ui: *Ui, x: i32, y: i32) void {
    const g = &ui.screen;
    const mine, const theirs, const mine_from, const theirs_from = sides(ui);
    g.text(.small, x + 92, y, style.teal, "MIX");
    g.text(.small, x + 144, y, style.audio, "REF");
    g.text(.small, x + 196, y, style.dim, "DIFF");
    const part = ui.versus.part != null;
    const rows = [_]struct { []const u8, f32, f32, f32 }{
        .{ if (part) "LEVEL LU" else "LUFS", value(mine, "integrated") - mine_from, value(theirs, "integrated") - theirs_from, 1 },
        .{ "PEAK dBTP", value(mine, "peak"), value(theirs, "peak"), 1 },
        .{ "RANGE LU", value(mine, "range"), value(theirs, "range"), 1 },
        .{ "CREST dB", value(mine, "crest"), value(theirs, "crest"), 1 },
        .{ "WIDTH LOW %", wide(mine, 0), wide(theirs, 0), 100 },
        .{ "WIDTH MID %", wide(mine, 1), wide(theirs, 1), 100 },
        .{ "WIDTH TOP %", wide(mine, 2), wide(theirs, 2), 100 },
    };
    for (rows, 0..) |row, i| {
        const at = y + 18 + @as(i32, @intCast(i)) * 18;
        const name, const a, const b, const scale = row;
        var buf: [16]u8 = undefined;
        g.text(.small, x, at, style.dim, name);
        g.text(.small, x + 92, at, style.bright, if (mine == null) "--" else print(&buf, "{d:.1}", .{a * scale}));
        g.text(.small, x + 144, at, style.bright, if (theirs == null) "--" else print(&buf, "{d:.1}", .{b * scale}));
        g.text(.small, x + 196, at, style.dim, if (mine == null or theirs == null) "" else print(&buf, "{s}{d:.1}", .{ if (a > b) "+" else "", (a - b) * scale }));
    }
}
fn value(p: ?Profile, comptime name: []const u8) f32 {
    return if (p) |x| @field(x, name) else 0;
}
fn wide(p: ?Profile, i: usize) f32 {
    return if (p) |x| x.width[i] else 0;
}
/// How the sound is spread over the frequencies, in thirds of an octave.
fn curve(ui: *Ui, x: i32, y: i32, w: i32) void {
    const g = &ui.screen;
    const mine, const theirs, _, _ = sides(ui);
    const top = y + 14;
    const high = 154;
    g.text(.small, x, y, style.dim, "TONE");
    g.rect(x, top, w, high, style.deep);
    for ([_]struct { usize, []const u8 }{ .{ 7, "100" }, .{ 17, "1k" }, .{ 27, "10k" } }) |mark| {
        const at = x + @divTrunc(@as(i32, @intCast(mark[0])) * (w - 1), Profile.tones - 1);
        g.rect(at, top, 1, high, style.edge);
        g.center(.small, at, top + high + 8, style.dim, mark[1], 0);
    }
    for ([_]?Profile{ theirs, mine }, [_]u32{ style.audio, style.teal }) |side, color| {
        const p = side orelse continue;
        var last: ?[2]f32 = null;
        for (p.tone, 0..) |t, i| {
            // Lines are drawn in the screen's own finer points.
            const fine = Screen.scale;
            const at = [2]f32{
                @floatFromInt(fine * x + @divTrunc(@as(i32, @intCast(i)) * fine * (w - 1), Profile.tones - 1)),
                @as(f32, @floatFromInt(fine * (top + 1))) - std.math.clamp(t, -40, 0) / 40 * fine * (high - 2),
            };
            if (last) |from| g.line(from[0], from[1], at[0], at[1], 3, color);
            last = at;
        }
    }
}
/// What differs, in words, the largest first.
fn advice(ui: *Ui, x: i32, y: i32, w: i32) void {
    const g = &ui.screen;
    g.text(.small, x, y + 4, style.bright, "WHAT DIFFERS");
    const compared = ui.versus.findings() != null;
    if (compared) ui.small(x + w - 90, y, 90, 18, "SLM REPORT", style.teal, false, .{ .versus = .report });
    const r = if (ui.versus.it) |*it| it else null;
    if (r == null or r.?.mine == null) {
        g.text(.small, x, y + 24, style.dim, style.fit("Load a song you would like to sound like,", style.small(w)));
        g.text(.small, x, y + 38, style.dim, style.fit("then compare it with yours.", style.small(w)));
        return;
    }
    const room = style.small(w - 10);
    if (room < 16) return;
    var at = y + 22;
    var shown: usize = 0;
    var left_out: usize = 0;
    for (r.?.findings.slice()) |*f| {
        if (ui.versus.part) |p| if (f.part != p) continue;
        var lines: [6][]const u8 = undefined;
        const n = wrap(f.words(), room, &lines);
        if (at + @as(i32, @intCast(n)) * 12 > y + 182) {
            left_out += 1;
            continue;
        }
        g.rect(x, at + 1, 3, @intCast(@as(i32, @intCast(n)) * 12 - 4), if (f.weight >= 2) style.cv else style.dim);
        for (lines[0..n]) |line| {
            g.text(.small, x + 8, at, style.bright, line);
            at += 12;
        }
        at += 4;
        shown += 1;
    }
    var buf: [48]u8 = undefined;
    if (left_out > 0) g.text(.small, x + w - 160, y + 4, style.dim, print(&buf, "+{d} MORE", .{left_out}));
    if (shown == 0 and left_out == 0) g.text(.small, x, y + 24, style.teal, "Nothing stands out.");
}
/// Lines of no more than so many signs, broken between words.
fn wrap(text: []const u8, room: usize, lines: [][]const u8) usize {
    var rest = text;
    var n: usize = 0;
    while (rest.len > 0 and n < lines.len) : (n += 1) {
        var end = rest.len;
        if (end > room) end = std.mem.findScalarLast(u8, rest[0 .. room + 1], ' ') orelse room;
        lines[n] = rest[0..end];
        rest = std.mem.trimStart(u8, rest[end..], " ");
    }
    return n;
}
