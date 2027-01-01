//! Sample Keys on the screen: a short panel for the rack, and a page of its own with a big
//! green display for the sound, six large knobs under it, and the map of the sounds right
//! above the keys that play them. Whatever changes the map makes a new one in a new module,
//! so that the history can bring the old one back.
const std = @import("std");
const Module = @import("../../rack/module.zig");
const Keys = Module.SampleKeys;
const Map = Keys.Map;
const Zone = Map.Zone;
const Id = Keys.Id;
const Instruments = @import("../instruments.zig");
const Packer = @import("../pack.zig");
const Sound = @import("../sound.zig");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Screen = @import("../screen.zig");
const style = @import("style.zig");
const panel = @import("panel.zig");
const Area = style.Area;
const print = style.print;

const housing = 0x1b2136;
const well = 0x10141f;
const edge = 0x38415f;
const label = 0xdfe3f2;
const dim = 0x98a1bd;
const glass = 0xa9cc8a;
const ink = 0x14301c;
const pale = 0x8bb070;
const yellow = 0xffd05b;
const coral = 0xff7a66;
const mint = 0x66e0b0;
const sky = 0x6bb8ff;
const violet = 0xb08cff;
const pink = 0xff86c8;
const big = [_]Id{ .cutoff, .reso, .drive, .attack, .release, .volume };
const big_ink = [_]u32{ coral, coral, yellow, mint, mint, sky };
const choices = [_]Id{ .stretch, .loop, .character, .filter, .play, .key_up, .reverse };
const Group = struct { name: []const u8, color: u32, ids: []const Id };
const rows = [2][]const Group{
    &.{
        .{ .name = "KEYS", .color = sky, .ids = &.{ .voices, .glide, .bend, .tune } },
        .{ .name = "SOUND", .color = yellow, .ids = &.{ .speed, .formant, .start, .fade, .clock } },
        .{ .name = "TOUCH", .color = pink, .ids = &.{ .velocity, .layers, .press } },
        .{ .name = "LEVEL", .color = mint, .ids = &.{ .decay, .sustain } },
    },
    &.{
        .{ .name = "FILTER", .color = coral, .ids = &.{ .f_env, .f_keys, .f_velocity, .f_attack, .f_decay, .f_sustain, .f_release } },
        .{ .name = "MOTION", .color = violet, .ids = &.{ .lfo_hz, .vibrato, .wah, .tremolo } },
        .{ .name = "BEND", .color = pink, .ids = &.{ .p_env, .p_decay } },
        .{ .name = "WIDTH", .color = sky, .ids = &.{.spread} },
    },
};
/// The two pages of the panel in the rack, each with two lines.
const rack_pages = [2][2][]const Id{
    .{ &.{ .stretch, .loop, .character, .filter, .tune, .glide, .bend, .volume }, &.{ .cutoff, .reso, .f_env, .attack, .decay, .sustain, .release, .vibrato, .velocity, .spread, .formant, .press } },
    .{ &.{ .play, .key_up, .reverse, .speed, .start, .fade, .clock, .drive, .layers }, &.{ .voices, .f_attack, .f_decay, .f_sustain, .f_release, .f_keys, .f_velocity, .lfo_hz, .wah, .tremolo, .p_env, .p_decay } },
};
const side = 210;
pub const width = side + 12 * panel.unit;

pub const State = struct {
    open: ?u32 = null,
    /// The track of it, by which it is found again after an undo.
    strip: ?usize = null,
    zone: usize = 0,
    /// What the mouse makes of the chosen zone before it lets go.
    draft: ?Zone = null,
    live: bool = false,
    /// The next sounds that come join those that are there.
    adding: bool = false,
    /// How often FIND LOOP was pressed on the same sound.
    tries: usize = 0,
    wave: Wave = .{},
    words: [160]u8 = undefined,
};
/// The outline of a sound, which is only worked out when something else is to be seen.
const Wave = struct {
    stamp: u64 = 0,
    low: [2048]i16 = @splat(0),
    high: [2048]i16 = @splat(0),
};
const Op = enum { open, close, page, load, add, record, sfz, multisample, keyboard, note, zone, wave, tune, root, cent, gain, pan, trim, find, loop, spread, fixed, delete };
pub const Action = struct { id: u32, what: Op, value: i32 = 0 };
pub const Part = enum { move, low, high, soft, loud, from, to, begin, end };
pub const Grip = struct { id: u32, part: Part, x: i32, y: i32, was: Zone, area: Area };
pub const Save = struct { id: u32, kind: enum { sfz, multisample } };

fn int(x: anytype) i32 {
    return @intCast(x);
}
fn f(x: anytype) f32 {
    return @floatFromInt(x);
}
fn div(a: i32, b: i32) i32 {
    return @divTrunc(a, b);
}
fn act(m: *const Module, what: Op, value: i32) Ui.Action {
    return .{ .sample_keys = .{ .id = m.id, .what = what, .value = value } };
}
fn index(id: Id) usize {
    return @backingInt(id);
}
pub fn mapOf(m: *const Module) ?*Map {
    return m.state.sample_keys.map.raw;
}
fn busy(m: *const Module) bool {
    return switch (m.state.sample_keys.deck.state.load(.acquire)) {
        .empty => false,
        else => true,
    };
}

// What it does ---------------------------------------------------------------------------

/// The module that the page is about, also after an undo has brought an older one back.
pub fn current(ui: *Ui, s: *const Session) ?*Module {
    const id = ui.sampler.open orelse return null;
    if (s.patch.find(id)) |m| if (m.kind == .sample_keys) return m;
    if (ui.sampler.strip) |strip| for (s.places.items) |p| if (s.patch.find(p.id)) |m| if (m.kind == .sample_keys and s.stripOf(m.id) == strip) {
        ui.sampler.open = m.id;
        return m;
    };
    ui.sampler.open = null;
    return null;
}
pub fn close(ui: *Ui, s: *Session) void {
    ui.letGo(s);
    ui.sampler.open = null;
    ui.sampler.draft = null;
    ui.count = 0;
    ui.draw(s);
}
/// Another map, in a module that takes the place of the old one. Takes the share of it.
fn swap(ui: *Ui, s: *Session, m: *Module, map: *Map) !*Module {
    errdefer map.destroy();
    if (busy(m)) return error.StillRecording;
    const old = m.id;
    const new = try s.renew(old);
    new.state.sample_keys.give(map);
    if (ui.sampler.open == old) ui.sampler.open = new.id;
    if (ui.focus == .device and ui.focus.device == old) ui.focus = .{ .device = new.id };
    ui.sampler.zone = @min(ui.sampler.zone, map.zones.len - 1);
    ui.sampler.wave.stamp = 0;
    return new;
}
/// The same sounds with other zones.
fn change(ui: *Ui, s: *Session, m: *Module, zones: []const Zone) !void {
    _ = try swap(ui, s, m, try .create(s.engine.alloc, zones));
    ui.mark(s);
}
/// One sound more or less for the chosen zone, by what `edit` makes of it.
fn alter(ui: *Ui, s: *Session, m: *Module, z: Zone) !void {
    const map = mapOf(m) orelse return;
    var zones: [Map.most]Zone = undefined;
    @memcpy(zones[0..map.zones.len], map.zones);
    zones[@min(ui.sampler.zone, map.zones.len - 1)] = z;
    try change(ui, s, m, zones[0..map.zones.len]);
}
/// Files for it: an instrument, one sound, many of them or a folder. Returns the module that
/// stands there now.
pub fn take(ui: *Ui, s: *Session, id: u32, paths: []const []const u8, key: ?u7) !*Module {
    const m = s.patch.find(id) orelse return error.Gone;
    if (busy(m)) return error.StillRecording;
    const io = ui.io orelse return error.NoFile;
    const alloc = s.engine.alloc;
    const adds = (ui.sampler.adding or key != null) and mapOf(m) != null;
    ui.sampler.adding = false;
    ui.sampler.tries = 0;
    if (Instruments.isInstrument(paths[0])) {
        const found = try Instruments.read(io, alloc, paths[0]);
        const new = try swap(ui, s, m, found.map);
        for (found.settings[0..found.count]) |x| _ = new.setNamed(x.name, x.value);
        ui.sampler.zone = 0;
        ui.status = found.tell(&ui.sampler.words);
        return new;
    }
    if (paths.len == 1 or adds) {
        var map: ?*Map = if (adds) mapOf(m).?.retain() else null;
        errdefer if (map) |x| x.destroy();
        var cut = false;
        for (paths) |path| {
            const x = try Sound.light(io, alloc, path);
            defer x.own.destroy();
            cut = cut or x.cut;
            const tag = Packer.Tag.read(io, path);
            const next: *Map = if (map) |old| try old.with(alloc, x.own, tag.root, key) else try .single(alloc, x.own, tag.root);
            if (map) |old| old.destroy();
            map = next;
        }
        const whole = map.?;
        map = null;
        const new = try swap(ui, s, m, whole);
        ui.sampler.zone = whole.zones.len - 1;
        var room: [24]u8 = undefined;
        ui.status = if (cut) "This file is too long. Its beginning was loaded." else print(&ui.sampler.words, "{s} sounds on {s}{s}", .{ whole.zones[ui.sampler.zone].own.name(), nameOf(whole.zones[ui.sampler.zone].root, &room), if (whole.zones[ui.sampler.zone].loop == null) ". It has no loop." else ", with a loop." });
        return new;
    }
    const pack = try Packer.make(io, alloc, paths);
    defer pack.destroy();
    const new = try swap(ui, s, m, try .many(alloc, pack));
    ui.sampler.zone = 0;
    ui.status = print(&ui.sampler.words, "{d} sounds lie on the keys, each tuned by listening.", .{pack.zones.len});
    return new;
}
/// An instrument for a track that has another one or none.
pub fn bring(ui: *Ui, s: *Session, strip: usize, path: []const u8) !void {
    const found = try Instruments.read(ui.io orelse return error.NoFile, s.engine.alloc, path);
    errdefer found.map.destroy();
    const m = try s.load(strip, .{ .kind = .sample_keys }, null);
    dress(ui, m, &found);
    ui.show(s, m.id);
}
pub fn dress(ui: *Ui, m: *Module, found: *const Instruments.Found) void {
    m.state.sample_keys.give(found.map);
    for (found.settings[0..found.count]) |x| _ = m.setNamed(x.name, x.value);
    ui.sampler.zone = 0;
    ui.status = found.tell(&ui.sampler.words);
}
/// What the window asked a place for.
pub fn save(ui: *Ui, s: *Session, id: u32, path: []const u8) !void {
    const m = s.patch.find(id) orelse return error.Gone;
    if (m.kind != .sample_keys) return error.Gone;
    try Instruments.write(ui.io orelse return error.NoFile, s.engine.alloc, mapOf(m) orelse return error.EmptyInstrument, path);
    ui.status = if (std.ascii.endsWithIgnoreCase(path, ".sfz")) "Written, with its sounds in the folder beside it." else "Written, with its sounds inside.";
}
/// Waits for a sound, or ends the recording.
fn record(ui: *Ui, s: *Session, m: *Module) !void {
    const k = m.state.sample_keys;
    if (busy(m)) return k.stop();
    const plugged = for (s.patch.cables.items) |c| {
        if (c.to == m.id and c.input == 3) break true;
    } else false;
    if (!plugged) {
        const row = for (s.places.items) |p| {
            if (p.id == m.id) break p.row;
        } else 0;
        const from = try s.loose(s.stripOf(m.id) orelse s.open.strip, .{ .kind = .input }, row);
        try s.connect(.{ .from = from.id, .output = 0, .to = m.id, .input = 3 });
        ui.mark(s);
    }
    try k.arm(s.engine.alloc, @floatCast(m.rate));
    ui.status = if (plugged) "It records as soon as it hears something at its jack. Press REC again to end it." else "It listens to the first audio input. Play or sing one note, then press REC again.";
}
/// A recording that is over becomes a sound on the keys.
fn recorded(ui: *Ui, s: *Session, m: *Module) !void {
    const alloc = s.engine.alloc;
    var name: [24]u8 = undefined;
    const n = if (mapOf(m)) |x| x.zones.len + 1 else 1;
    const own = try m.state.sample_keys.recorded(alloc, print(&name, "Recording {d}", .{n}), @floatCast(m.rate)) orelse {
        ui.status = "Nothing came in.";
        return;
    };
    defer own.destroy();
    const map: *Map = if (mapOf(m)) |old| try old.with(alloc, own, null, null) else try .single(alloc, own, null);
    _ = try swap(ui, s, m, map);
    ui.sampler.zone = map.zones.len - 1;
    ui.sampler.tries = 0;
    var room: [24]u8 = undefined;
    ui.status = print(&ui.sampler.words, "Recorded. It lies on {s}. Record another note to add it.", .{nameOf(map.zones[ui.sampler.zone].root, &room)});
    ui.mark(s);
}
/// True if there is something new to see.
pub fn tick(ui: *Ui, s: *Session) bool {
    var changed = false;
    // A recording ends wherever one looks.
    for (s.patch.modules.items) |m| {
        if (m.kind != .sample_keys) continue;
        switch (m.state.sample_keys.deck.state.load(.acquire)) {
            .empty => continue,
            .done => {
                ui.say(recorded(ui, s, m));
                return true;
            },
            else => changed = true,
        }
    }
    const m = current(ui, s) orelse return changed;
    const playing = m.state.sample_keys.display.count.load(.monotonic) != 0;
    if (playing or ui.sampler.live) changed = true;
    ui.sampler.live = playing;
    return changed;
}
/// Files from the Finder, over the page. On the map or the keys they join what is there.
pub fn drop(ui: *Ui, s: *Session, m: *Module, x: i32, y: i32, paths: []const []const u8) void {
    const a = Layout.of(&ui.screen);
    const key: ?u7 = if (y >= a.map.y) keyAt(a.keys, x) else null;
    if (take(ui, s, m.id, paths, key)) |_| ui.mark(s) else |e| ui.say(e);
}
pub fn press(ui: *Ui, s: *Session, a: Action, area: Area, x: i32, y: i32) void {
    const m = s.patch.find(a.id) orelse return;
    if (m.kind != .sample_keys) return;
    switch (a.what) {
        .open, .close, .page, .note, .keyboard, .zone, .wave => {},
        else => if (ui.view_locked or ui.map.on) return,
    }
    const before = ui.sampler.zone;
    ui.say(perform(ui, s, m, a, area, x, y));
    if (ui.sampler.zone != before or a.what != .find) ui.sampler.tries = 0;
    ui.draw(s);
}
fn perform(ui: *Ui, s: *Session, m: *Module, a: Action, area: Area, x: i32, y: i32) !void {
    const state = &ui.sampler;
    switch (a.what) {
        .open => {
            if (ui.map.on or ui.view_locked) return;
            state.strip = s.stripOf(m.id);
            if (state.strip) |i| ui.select(s, i);
            state.open = m.id;
            state.zone = 0;
            state.draft = null;
            ui.focus = .{ .device = m.id };
            return;
        },
        .close => return close(ui, s),
        .page => {
            m.state.sample_keys.rack_page = (m.state.sample_keys.rack_page + 1) % rack_pages.len;
            return;
        },
        .keyboard => return ui.command(s, .keyboard),
        .load, .add => {
            state.adding = a.what == .add;
            ui.wants = .{ .sample = m.id };
            return;
        },
        .record => return record(ui, s, m),
        .sfz => {
            ui.wants = .{ .instrument = .{ .id = m.id, .kind = .sfz } };
            return;
        },
        .multisample => {
            ui.wants = .{ .instrument = .{ .id = m.id, .kind = .multisample } };
            return;
        },
        .note => {
            if (s.stripOf(m.id)) |owner| if (owner != s.open.strip) ui.select(s, owner);
            const key: u7 = @intCast(a.value);
            // Lower on a key is harder, as on a real one further out.
            const strength: u7 = @intCast(std.math.clamp(40 + div(87 * (y - area.y), @max(1, area.h)), 1, 127));
            if (mapOf(m)) |map| for (map.zones, 0..) |*z, i| if (z.has(key, strength)) {
                state.zone = i;
                break;
            };
            Ui.notes.hold(ui, s, key, strength);
            ui.drag = .widget_preview;
            return;
        },
        else => {},
    }
    const map = mapOf(m) orelse return error.EmptyInstrument;
    state.zone = @min(state.zone, map.zones.len - 1);
    const alloc = s.engine.alloc;
    switch (a.what) {
        .zone => {
            const i: usize = @intCast(a.value);
            if (i >= map.zones.len) return;
            state.zone = i;
            const z = map.zones[i];
            const box = Layout.of(&ui.screen).zoneArea(&z);
            const near = 5;
            const part: Part = if (x <= box.x + near) .low else if (x >= box.x + box.w - near) .high else if (y <= box.y + 3) .loud else if (y >= box.y + box.h - 3) .soft else .move;
            if (!ui.view_locked) ui.drag = .{ .sample_keys = .{ .id = m.id, .part = part, .x = x, .y = y, .was = z, .area = area } };
            return;
        },
        .wave => {
            const z = map.zones[state.zone];
            // The handle that is nearest. The loop is taken above, the ends below.
            const upper = y < area.y + div(area.h, 2);
            var part: Part = .from;
            var least: i32 = std.math.maxInt(i32);
            const loop = z.loop orelse [2]u32{ z.from, z.to };
            for ([_]Part{ .from, .to, .begin, .end }, [_]u32{ z.from, z.to, loop[0], loop[1] }) |p, at| {
                if (z.loop == null and (p == .begin or p == .end)) continue;
                if (z.loop != null and upper != (p == .begin or p == .end)) continue;
                const off: i32 = @intCast(@abs(x - placeOf(area, &z, at)));
                if (off < least) {
                    least = off;
                    part = p;
                }
            }
            if (least > 12 or ui.view_locked) return;
            ui.drag = .{ .sample_keys = .{ .id = m.id, .part = part, .x = x, .y = y, .was = z, .area = area } };
            return;
        },
        .spread => {
            var zones: [Map.most]Zone = undefined;
            @memcpy(zones[0..map.zones.len], map.zones);
            Map.spread(zones[0..map.zones.len]);
            return change(ui, s, m, zones[0..map.zones.len]);
        },
        .delete => {
            if (map.zones.len == 1) return error.LastSound;
            var zones: [Map.most]Zone = undefined;
            var n: usize = 0;
            for (map.zones, 0..) |z, i| if (i != state.zone) {
                zones[n] = z;
                n += 1;
            };
            return change(ui, s, m, zones[0..n]);
        },
        else => {},
    }
    var z = map.zones[state.zone];
    switch (a.what) {
        .root => z.root += f(a.value),
        .cent => z.root -= f(a.value) / 100,
        .gain => z.gain += f(a.value),
        .pan => z.pan = @round(z.pan * 10 + f(a.value)) / 10,
        .fixed => z.fixed = !z.fixed,
        .tune, .trim, .find, .loop => {
            const sound = try Map.floats(alloc, z.own);
            defer alloc.free(sound);
            const rate = z.own.sample.rate;
            switch (a.what) {
                .tune => z.root = Map.heard(sound, rate) orelse return error.NoPitch,
                .trim => {
                    const part = Map.trim(sound, rate);
                    z.from = part[0];
                    z.to = part[1];
                },
                .loop => z.loop = if (z.loop != null) null else Map.loopOf(sound, rate, z.from, z.to, z.cycle(), true, 0) orelse return error.NoLoop,
                .find => {
                    z.loop = Map.loopOf(sound, rate, z.from, z.to, z.cycle(), true, state.tries) orelse return error.NoLoop;
                    state.tries += 1;
                    ui.status = "Press again for the next best place.";
                },
                else => unreachable,
            }
        },
        else => return,
    }
    try alter(ui, s, m, z);
}
pub fn move(ui: *Ui, s: *Session, x: i32, y: i32) void {
    const g = ui.drag.sample_keys;
    if (s.patch.find(g.id) == null) return;
    var z = g.was;
    const a = Layout.of(&ui.screen);
    switch (g.part) {
        .low => z.low = @min(z.high, keyAt(a.keys, x)),
        .high => z.high = @max(z.low, keyAt(a.keys, x)),
        .soft => z.soft = @min(z.loud, strengthAt(a.map, y)),
        .loud => z.loud = @max(z.soft, strengthAt(a.map, y)),
        .move => {
            const by = std.math.clamp(@as(i32, keyAt(a.keys, x)) - keyAt(a.keys, g.x), -@as(i32, z.low), 127 - @as(i32, z.high));
            z.low = @intCast(z.low + by);
            z.high = @intCast(z.high + by);
        },
        else => {
            // Half as fast as the mouse is far too coarse for a loop, so it snaps to where the
            // sound crosses the middle on its way up.
            const moved = @as(f64, f(x - g.x)) / f(@max(1, g.area.w)) * f(z.frames());
            const was: u32 = switch (g.part) {
                .from => z.from,
                .to => z.to,
                .begin => z.loop.?[0],
                else => z.loop.?[1],
            };
            const at: u32 = @intFromFloat(std.math.clamp(@as(f64, @floatFromInt(was)) + moved, 0, @as(f64, @floatFromInt(z.frames()))));
            const snapped = if (x == g.x) was else crossing(z.own.sample.clean, at);
            switch (g.part) {
                .from => z.from = @min(snapped, z.to -| Map.least),
                .to => z.to = @max(snapped, z.from + Map.least),
                .begin => z.loop = .{ std.math.clamp(snapped, z.from, z.loop.?[1] - Map.least), z.loop.?[1] },
                else => z.loop = .{ z.loop.?[0], std.math.clamp(snapped, z.loop.?[0] + Map.least, z.to) },
            }
        },
    }
    z.mend();
    ui.sampler.draft = if (std.meta.eql(z, g.was)) null else z;
}
/// The nearest place where a sound goes up through the middle, within a hundredth of a second.
fn crossing(x: []const i16, at: u32) u32 {
    for (0..500) |d| for ([_]i64{ 1, -1 }) |way| {
        const i = @as(i64, at) + way * int(d);
        if (i < 1 or i >= x.len) continue;
        const n: usize = @intCast(i);
        if (x[n - 1] < 0 and x[n] >= 0) return @intCast(n);
    };
    return @min(at, @as(u32, @intCast(x.len)));
}
pub fn release(ui: *Ui, s: *Session, g: Grip) void {
    const z = ui.sampler.draft orelse return;
    ui.sampler.draft = null;
    const m = s.patch.find(g.id) orelse return;
    ui.say(alter(ui, s, m, z));
}

// Where things are -----------------------------------------------------------------------

const Layout = struct {
    glass: Area,
    wave: Area,
    soft: Area,
    knobs: Area,
    map: Area,
    keys: Area,
    fn of(g: *const Screen) Layout {
        const keys = std.math.clamp(div(g.h * 12, 100), 68, 120);
        const map = std.math.clamp(div(g.h, 10), 46, 100);
        const x = 20;
        const w = g.w - 40;
        const bottom = g.h - 14 - keys;
        const knobs = Area{ .x = x, .y = bottom - 6 - map - 10 - 232, .w = w, .h = 232 };
        const soft = Area{ .x = x + 8, .y = knobs.y - 38, .w = w - 16, .h = 26 };
        const lcd = Area{ .x = x + 8, .y = 64, .w = w - 16, .h = soft.y - 70 };
        return .{ .glass = lcd, .wave = .{ .x = lcd.x + 10, .y = lcd.y + 26, .w = lcd.w - 20 - 190, .h = lcd.h - 36 }, .soft = soft, .knobs = knobs, .map = .{ .x = x, .y = bottom - 6 - map, .w = w, .h = map }, .keys = .{ .x = x, .y = bottom, .w = w, .h = keys } };
    }
    fn zoneArea(a: Layout, z: *const Zone) Area {
        const left = border(a.keys, z.low);
        const right = border(a.keys, @as(u8, z.high) + 1);
        const top = a.map.y + div((127 - @as(i32, z.loud)) * a.map.h, 127);
        const bottom = a.map.y + div((128 - @as(i32, z.soft)) * a.map.h, 127);
        return .{ .x = left, .y = top, .w = @max(3, right - left), .h = @max(4, bottom - top) };
    }
};
const first = 21;
const last = 108;
const whites = 52;
/// The middle of a key in halves of a white one, from the lowest A on.
fn middle(key: i32) i32 {
    // C has its middle at one half, C sharp at two, and there is none between E and F.
    const halves = [12]i32{ 1, 2, 3, 4, 5, 7, 8, 9, 10, 11, 12, 13 };
    return 14 * @divFloor(key, 12) + halves[@intCast(@mod(key, 12))] - (14 * 1 + 10);
}
/// Where a key begins on the map. Beyond the keys that are there, it ends with them.
fn border(a: Area, key: u8) i32 {
    if (key <= first) return a.x;
    if (key > last) return a.x + a.w;
    return a.x + div((middle(key - 1) + middle(key)) * a.w, 4 * whites);
}
fn keyAt(a: Area, x: i32) u7 {
    // At the ends it is about all that lies beyond.
    if (x <= a.x + 1) return 0;
    if (x >= a.x + a.w - 2) return 127;
    for (first + 1..last + 1) |k| if (x < border(a, @intCast(k))) return @intCast(k - 1);
    return last;
}
fn strengthAt(a: Area, y: i32) u7 {
    return @intCast(std.math.clamp(127 - div((y - a.y) * 127, @max(1, a.h)), 1, 127));
}
fn placeOf(a: Area, z: *const Zone, frame: u32) i32 {
    return a.x + int(@as(u64, frame) * @as(u64, @intCast(a.w)) / @max(1, z.frames()));
}
/// A key with its octave and its cents.
fn nameOf(root: f32, buf: []u8) []const u8 {
    const key: i32 = @intFromFloat(@round(root));
    const cents: i32 = @intFromFloat(@round((root - f(key)) * 100));
    const name = Ui.notes.names[@intCast(@mod(key, 12))];
    const octave = @divFloor(key, 12) - 1;
    if (cents == 0) return print(buf, "{s}{d}", .{ name, octave });
    return print(buf, "{s}{d} {s}{d} ct", .{ name, octave, if (cents > 0) "+" else "-", @abs(cents) });
}

// How it looks ---------------------------------------------------------------------------

fn shade(a: u32, b: u32, t: f32) u32 {
    return Screen.mix(a, b, @intFromFloat(std.math.clamp(t, 0, 1) * 255), 255);
}
fn button(ui: *Ui, x: i32, y: i32, w: i32, h: i32, text: []const u8, color: u32, on: bool, action: Ui.Action) void {
    const g = &ui.screen;
    g.rect(x, y + 1, w, h, 0x0a0d16);
    g.rect(x, y, w, h - 1, if (on) color else shade(housing, color, 0.16));
    g.rect(x, y, w, 1, shade(color, 0xffffff, 0.35));
    g.center(.small, x + div(w, 2), y + div(h, 2), if (on) 0x10131c else label, text, 0);
    ui.hit(x, y, w, h, action);
}
/// A rubber cap with a colored crown.
fn dial(g: *Screen, cx: i32, cy: i32, r: i32, from: f32, value: f32, color: u32, hot: bool) void {
    const k = Screen.scale;
    const x = f(cx * k);
    const y = f(cy * k);
    const radius = f(r * k);
    const begin: f32 = 0.75 * std.math.pi;
    const sweep: f32 = 1.5 * std.math.pi;
    const low = @min(from, value);
    const high = @max(from, value);
    const n = 40;
    for (0..n) |i| {
        const t0 = f(i) / n;
        const t1 = f(i + 1) / n;
        const lit = t1 > low + 0.001 and t0 < high - 0.001;
        g.stroke(x + @cos(begin + sweep * t0) * radius, y + @sin(begin + sweep * t0) * radius, x + @cos(begin + sweep * t1) * radius, y + @sin(begin + sweep * t1) * radius, if (r > 20) 5 else 3.4, if (lit) color else edge, 1, true);
    }
    const cap = radius * 0.78;
    g.disc(x, y + radius * 0.10, cap, 0x080a12, 0.8);
    g.disc(x, y, cap, 0x262d45, 1);
    g.disc(x, y - 1, cap * 0.94, 0x323b5a, 1);
    g.disc(x, y, cap * 0.72, shade(color, 0x202640, if (hot) 0.0 else 0.22), 1);
    g.disc(x - cap * 0.16, y - cap * 0.2, cap * 0.38, shade(color, 0xffffff, 0.3), 0.35);
    const a = begin + sweep * std.math.clamp(value, 0, 1);
    g.stroke(x + @cos(a) * cap * 0.3, y + @sin(a) * cap * 0.3, x + @cos(a) * cap * 0.9, y + @sin(a) * cap * 0.9, if (r > 20) 5 else 3.5, 0xffffff, 1, true);
}
fn knob(ui: *Ui, s: *const Session, m: *const Module, id: Id, x: i32, y: i32, w: i32, h: i32, r: i32, color: u32) void {
    const g = &ui.screen;
    const i = index(id);
    const p = &m.about.params[i];
    const what = Ui.Setting{ .id = m.id, .index = i };
    const hot = ui.turns(what);
    const cx = x + div(w, 2);
    var buf: [16]u8 = undefined;
    g.center(.small, cx, y + 7, if (hot) 0xffffff else label, style.fit(p.name, style.small(w - 2)), 0);
    dial(g, cx, y + 16 + r, r, if (p.min < 0) m.shareAt(i, 0) else 0, m.shareAt(i, m.heard(i)), color, hot);
    g.center(.small, cx, y + 24 + 2 * r, if (hot) 0xffffff else dim, panel.valueOf(m, i, &buf), 0);
    panel.dot(ui, s, m, i, x + w - 6, y + 7);
    ui.hit(x, y, w, h, .{ .knob = what });
}
fn chooser(ui: *Ui, s: *const Session, m: *const Module, id: Id, x: i32, y: i32, w: i32) void {
    const g = &ui.screen;
    const i = index(id);
    const what = Ui.Setting{ .id = m.id, .index = i };
    var buf: [16]u8 = undefined;
    g.text(.small, x + 2, y, dim, m.about.params[i].name);
    g.rect(x, y + 15, w, 25, 0x0a0d16);
    g.rect(x + 1, y + 16, w - 2, 23, shade(glass, ink, 0.1));
    g.center(.small, x + div(w, 2), y + 27, ink, style.fit(panel.valueOf(m, i, &buf), style.small(w - 26)), 0);
    g.center(.small, x + 8, y + 27, ink, "<", 0);
    g.center(.small, x + w - 8, y + 27, ink, ">", 0);
    const half = div(w, 2);
    ui.hit(x, y + 13, half, 29, .{ .choice = .{ .setting = what, .by = -1 } });
    ui.hit(x + half, y + 13, w - half, 29, .{ .choice = .{ .setting = what, .by = 1 } });
    panel.dot(ui, s, m, i, x + w - 6, y + 7);
}
/// The outline between two frames, one column of a pixel each.
fn outline(ui: *Ui, map: *const Map, z: *const Zone, w: usize) *const Wave {
    const wave = &ui.sampler.wave;
    const x = z.own.sample.clean;
    var h = std.hash.Wyhash.init(w);
    h.update(std.mem.asBytes(&[_]usize{ @intFromPtr(map), @intFromPtr(x.ptr), x.len }));
    // Something else can lie at the same address by now.
    for (0..32) |i| h.update(std.mem.asBytes(&x[i * (x.len - 1) / 31]));
    const stamp = h.final() | 1;
    if (wave.stamp == stamp) return wave;
    wave.stamp = stamp;
    for (0..w) |i| {
        const from = i * x.len / w;
        const part = x[from..@max(from + 1, (i + 1) * x.len / w)];
        wave.low[i], wave.high[i] = std.mem.minMax(i16, part);
    }
    return wave;
}
/// The outline goes by the sound, and the ends by what the mouse has made of them.
fn drawWave(ui: *Ui, m: *const Module, map: *const Map, mine: usize, z: *const Zone, a: Area, small: bool) void {
    const g = &ui.screen;
    const w: usize = @intCast(std.math.clamp(a.w, 1, 1024));
    const wave = outline(ui, map, z, w);
    const mid = a.y + div(a.h, 2);
    g.rect(a.x, mid, a.w, 1, pale);
    const left = placeOf(a, z, z.from);
    const right = placeOf(a, z, z.to);
    if (z.loop) |l| {
        const p = placeOf(a, z, l[0]);
        g.rect(p, a.y, @max(1, placeOf(a, z, l[1]) - p), a.h, shade(glass, 0xffffff, 0.28));
    }
    const half = div(a.h, 2) - 2;
    for (0..w) |i| {
        const x = a.x + div(int(i) * a.w, int(w));
        const next = a.x + div(int(i + 1) * a.w, int(w));
        const top = mid - div(@as(i32, wave.high[i]) * half, 32768);
        const low = mid - div(@as(i32, wave.low[i]) * half, 32768);
        g.rect(x, top, @max(1, next - x), @max(1, low - top), if (x < left or x >= right) pale else ink);
    }
    if (!small) {
        for ([_]i32{ left, right }, [_]i32{ 0, -7 }) |x, by| {
            g.rect(x, a.y, 1, a.h, ink);
            g.rect(x + by, a.y + a.h - 8, 8, 8, ink);
        }
        if (z.loop) |l| for (l, [_]i32{ 0, -7 }) |at, by| {
            const x = placeOf(a, z, at);
            g.rect(x, a.y, 1, a.h, 0x2f6d3f);
            g.rect(x + by, a.y, 8, 8, 0x2f6d3f);
        };
    }
    for (&m.state.sample_keys.display.at) |*v| {
        const now = v.load(.monotonic);
        if (now >> 32 != mine + 1) continue;
        g.rect(placeOf(a, z, @truncate(now)), a.y, 2, a.h, 0xffffff);
    }
}
fn empty(g: *Screen, a: Area, small: bool) void {
    g.center(if (small) .small else .value, a.x + div(a.w, 2), a.y + div(a.h, 2) - @as(i32, if (small) 0 else 12), ink, if (small) "DROP A SOUND HERE" else "DROP A SOUND, A FOLDER OR AN INSTRUMENT HERE", 0);
    if (!small) g.center(.small, a.x + div(a.w, 2), a.y + div(a.h, 2) + 14, ink, "WAV, AIFF, FLAC and more, .sfz and .multisample. Or press REC and play one note.", 0);
}
fn recordText(m: *const Module) []const u8 {
    return switch (m.state.sample_keys.deck.state.load(.acquire)) {
        .empty => "REC",
        .armed => "WAITS",
        else => "STOP",
    };
}
/// On the panel in the rack.
pub fn compact(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32) void {
    const g = &ui.screen;
    const a = Area{ .x = x + 6, .y = y + 4, .w = side - 14, .h = 72 };
    g.rect(a.x - 2, a.y - 2, a.w + 4, a.h + 4, 0x0a0d16);
    g.rect(a.x, a.y, a.w, a.h, glass);
    const wave = Area{ .x = a.x + 4, .y = a.y + 16, .w = a.w - 8, .h = a.h - 20 };
    if (mapOf(m)) |map| {
        var buf: [64]u8 = undefined;
        var name: [24]u8 = undefined;
        const z = &map.zones[0];
        g.text(.small, a.x + 5, a.y + 3, ink, if (map.zones.len == 1) print(&buf, "{s}  {s}", .{ style.fit(z.own.name(), 16), nameOf(z.root, &name) }) else print(&buf, "{d} SOUNDS  {s}", .{ map.zones.len, style.fit(z.own.name(), 14) }));
        drawWave(ui, m, map, 0, z, wave, true);
    } else empty(g, a, true);
    ui.hit(a.x, a.y, a.w, a.h, act(m, .open, 0));
    const page = m.state.sample_keys.rack_page % rack_pages.len;
    var buf: [8]u8 = undefined;
    for ([_][]const u8{ "LOAD", recordText(m), "EDIT", print(&buf, "{d} / {d}", .{ page + 1, rack_pages.len }) }, [_]u32{ mint, coral, violet, sky }, [_]Op{ .load, .record, .open, .page }, 0..) |text, color, what, i| {
        const left = a.x + div(int(i) * a.w, 4);
        button(ui, left, y + 81, a.x + div(int(i + 1) * a.w, 4) - left - 3, 22, text, color, what == .record and busy(m), act(m, what, 0));
    }
    for (rack_pages[page], 0..) |ids, row| {
        var left = x + side;
        for (ids) |id| {
            panel.setting(ui, s, m, index(id), left, y + int(row) * panel.line);
            left += if (Keys.params[index(id)].labels == null) panel.unit else 2 * panel.unit;
        }
    }
}
/// The page of the panel that has a setting.
pub fn pageOf(i: usize) usize {
    for (rack_pages, 0..) |lines, page| for (lines) |ids| for (ids) |id| if (index(id) == i) return page;
    unreachable;
}
pub fn draw(ui: *Ui, s: *const Session, m: *const Module) void {
    const g = &ui.screen;
    g.ink = null;
    g.rect(0, 0, g.w, g.h, housing);
    for (0..@intCast(@max(0, div(g.w, 8) + 1))) |i| g.rect(int(i) * 8, 0, 8, 50, shade(0x7b3fc4, 0x2b6fe0, f(int(i) * 8) / f(@max(1, g.w))));
    g.rect(0, 50, g.w, 2, 0x0a0d16);
    g.spaced(.value, 20, 17, 0xffffff, "SAMPLE KEYS", 2);
    g.spaced(.value, 130, 17, yellow, "E1", 1);
    button(ui, g.w - 84, 11, 66, 28, "RACK  X", coral, false, act(m, .close, 0));
    if (g.w < 1000 or g.h < 640) {
        g.center(.body, div(g.w, 2), div(g.h, 2), label, "Enlarge the window to 1000 x 640.", 0);
        return;
    }
    button(ui, 196, 11, 80, 28, if (ui.keys.on) "KEYS  ON" else "KEYS  OFF", yellow, ui.keys.on, act(m, .keyboard, 0));
    var x: i32 = 300;
    for ([_]struct { []const u8, u32, Op }{ .{ "LOAD", mint, .load }, .{ "ADD", mint, .add }, .{ recordText(m), coral, .record }, .{ "SAVE .SFZ", sky, .sfz }, .{ "SAVE .MULTISAMPLE", sky, .multisample } }) |b| {
        const w: i32 = if (b[2] == .multisample) 138 else if (b[2] == .sfz) 84 else 62;
        button(ui, x, 11, w, 28, b[0], b[1], b[2] == .record and busy(m), act(m, b[2], 0));
        x += w + 8;
    }
    const a = Layout.of(g);
    const live = &m.state.sample_keys.display;
    // The display.
    g.rect(a.glass.x - 8, a.glass.y - 6, a.glass.w + 16, a.soft.y + a.soft.h - a.glass.y + 12, well);
    g.rect(a.glass.x - 2, a.glass.y - 2, a.glass.w + 4, a.glass.h + 4, 0x05070b);
    for (0..@intCast(a.glass.h)) |i| g.rect(a.glass.x, a.glass.y + int(i), a.glass.w, 1, shade(shade(glass, 0xffffff, 0.08), glass, f(i) / f(a.glass.h)));
    const right = Area{ .x = a.wave.x + a.wave.w + 14, .y = a.wave.y, .w = 176, .h = a.wave.h };
    if (mapOf(m)) |map| {
        const chosen = @min(ui.sampler.zone, map.zones.len - 1);
        var draft = map.zones[chosen];
        if (ui.sampler.draft) |d| if (ui.drag == .sample_keys) {
            draft = d;
        };
        drawChosen(ui, m, map, chosen, &draft, a);
        drawSeam(g, &draft, .{ .x = right.x, .y = right.y + 12, .w = right.w, .h = div(right.h, 2) - 20 });
    } else empty(g, a.glass, false);
    // What comes out.
    const scope = Area{ .x = right.x, .y = right.y + div(right.h, 2) + 12, .w = right.w, .h = right.h - div(right.h, 2) - 12 };
    var buf: [48]u8 = undefined;
    g.text(.small, scope.x, scope.y - 13, ink, print(&buf, "OUTPUT   {d} OF {d} VOICES", .{ live.count.load(.monotonic), m.nearest(index(.voices)) }));
    g.frame(scope.x, scope.y, scope.w, scope.h, pale);
    const cursor = live.cursor.load(.acquire);
    var before: f32 = 0;
    const k = Screen.scale;
    for (0..128) |i| {
        const v = std.math.clamp(live.scope[(@as(usize, cursor) + 2 * i) % 256].load(.monotonic), -1, 1);
        const at = f(scope.y * k) + f(scope.h * k) * (0.5 - 0.46 * v);
        if (i > 0) g.line(f(scope.x * k) + f(scope.w * k) * f(i - 1) / 127, before, f(scope.x * k) + f(scope.w * k) * f(i) / 127, at, 2, ink);
        before = at;
    }
    if (busy(m)) {
        const loud = @min(1, @sqrt(live.input.load(.monotonic)));
        g.rect(a.glass.x + 10, a.glass.y + a.glass.h - 8, @intFromFloat(loud * f(a.wave.w)), 5, 0xb3261e);
    }
    drawKnobs(ui, s, m, a.knobs);
    drawMap(ui, m, a);
    drawKeys(ui, m, a.keys);
    if (ui.status.len > 0) {
        const room = g.w - x - 110;
        if (room > 60) g.text(.small, x + 10, 19, 0xffffff, style.fit(ui.status, style.small(room)));
    }
}
fn drawChosen(ui: *Ui, m: *const Module, map: *const Map, chosen: usize, z: *const Zone, a: Layout) void {
    const g = &ui.screen;
    var buf: [200]u8 = undefined;
    var names: [3][24]u8 = undefined;
    const rate = z.own.sample.rate;
    var loop: [40]u8 = undefined;
    g.text(.body, a.glass.x + 10, a.glass.y + 6, ink, style.fit(z.own.name(), 30));
    const told = print(&buf, "{d}/{d}   ROOT {s}   KEYS {s} - {s}   TOUCH {d} - {d}   {s}   {d:.0} dB{s}", .{ chosen + 1, map.zones.len, nameOf(z.root, &names[0]), nameOf(f(z.low), &names[1]), nameOf(f(z.high), &names[2]), z.soft, z.loud, if (z.loop) |l| print(&loop, "LOOP {d:.3} - {d:.3} s", .{ f(l[0]) / rate, f(l[1]) / rate }) else "NO LOOP", z.gain, if (z.own.right == null) "   MONO" else "   STEREO" });
    g.text(.small, a.glass.x + 260, a.glass.y + 8, ink, style.fit(told, style.small(a.glass.w - 270)));
    drawWave(ui, m, map, chosen, z, a.wave, false);
    ui.hit(a.wave.x, a.wave.y, a.wave.w, a.wave.h, act(m, .wave, 0));
    const soft = [_]struct { []const u8, Op, i32, i32 }{
        .{ "TUNE", .tune, 0, 2 },         .{ "ROOT -", .root, -1, 2 },       .{ "ROOT +", .root, 1, 2 },   .{ "CENT -", .cent, -1, 2 }, .{ "CENT +", .cent, 1, 2 },
        .{ "TRIM", .trim, 0, 2 },         .{ "FIND LOOP", .find, 0, 3 },     .{ "LOOP", .loop, 0, 2 },     .{ "GAIN -", .gain, -1, 2 }, .{ "GAIN +", .gain, 1, 2 },
        .{ "LEFT", .pan, -1, 2 },         .{ "RIGHT", .pan, 1, 2 },          .{ "ONE PITCH", .fixed, 0, 3 }, .{ "SPREAD", .spread, 0, 2 }, .{ "DELETE", .delete, 0, 2 },
    };
    var all: i32 = 0;
    for (soft) |b| all += b[3];
    var n: i32 = 0;
    for (soft) |b| {
        const left = a.soft.x + div(n * a.soft.w, all);
        n += b[3];
        const on = b[1] == .loop and z.loop != null or b[1] == .fixed and z.fixed;
        button(ui, left, a.soft.y, a.soft.x + div(n * a.soft.w, all) - left - 4, a.soft.h, b[0], if (b[1] == .delete) coral else pale, on, act(m, b[1], b[2]));
    }
}
/// How the sound goes on at the end of its loop: what is before it, and what comes after.
fn drawSeam(g: *Screen, z: *const Zone, a: Area) void {
    g.text(.small, a.x, a.y - 13, ink, "LOOP SEAM");
    g.frame(a.x, a.y, a.w, a.h, pale);
    const l = z.loop orelse return;
    const x = z.own.sample.clean;
    const k = Screen.scale;
    const reach: i64 = @intFromFloat(@max(24, z.cycle() * 1.25));
    const n = 120;
    var before: f32 = 0;
    for (0..n + 1) |i| {
        const off = @divTrunc(reach * 2 * @as(i64, @intCast(i)), n) - reach;
        const at = if (off < 0) @as(i64, l[1]) + off else @as(i64, l[0]) + off;
        const v: f32 = if (at < 0 or at >= x.len) 0 else f(x[@intCast(at)]) / 32768;
        const y = f(a.y * k) + f(a.h * k) * (0.5 - 0.47 * v);
        if (i > 0) g.line(f(a.x * k) + f(a.w * k) * f(i - 1) / n, before, f(a.x * k) + f(a.w * k) * f(i) / n, y, 2, if (off <= 0) ink else 0x2f6d3f);
        before = y;
    }
    g.rect(a.x + div(a.w, 2), a.y, 1, a.h, pale);
}
fn drawKnobs(ui: *Ui, s: *const Session, m: *const Module, a: Area) void {
    const g = &ui.screen;
    g.rect(a.x, a.y, a.w, a.h, 0x232a43);
    g.rect(a.x, a.y, a.w, 1, edge);
    const large = 88;
    for (big, big_ink, 0..) |id, color, i| knob(ui, s, m, id, a.x + 8 + int(i) * large, a.y + 6, large, 98, 30, color);
    const left = a.x + 8 + 6 * large + 14;
    const w = div(a.x + a.w - 10 - left, 4);
    for (choices, 0..) |id, i| chooser(ui, s, m, id, left + int(i % 4) * w, a.y + 8 + int(i / 4) * 48, w - 8);
    for (rows, 0..) |groups, r| {
        const y = a.y + 108 + int(r) * 62;
        var n: i32 = 0;
        const cell = div(a.w - 16, 14);
        for (groups) |group| {
            const x = a.x + 8 + n * cell;
            const many = int(group.ids.len);
            g.rect(x + 3, y, many * cell - 6, 2, group.color);
            for (group.ids, 0..) |id, i| knob(ui, s, m, id, x + int(i) * cell, y + 3, cell, 58, 13, group.color);
            n += many;
        }
    }
}
fn drawMap(ui: *Ui, m: *const Module, a: Layout) void {
    const g = &ui.screen;
    g.rect(a.map.x - 2, a.map.y - 2, a.map.w + 4, a.map.h + 4, 0x05070b);
    g.rect(a.map.x, a.map.y, a.map.w, a.map.h, glass);
    const map = mapOf(m) orelse return;
    const chosen = @min(ui.sampler.zone, map.zones.len - 1);
    var lit: [Map.most]bool = @splat(false);
    for (&m.state.sample_keys.display.at) |*v| {
        const z = v.load(.monotonic) >> 32;
        if (z > 0 and z <= map.zones.len) lit[@intCast(z - 1)] = true;
    }
    // The chosen one comes last, so that it lies on top and the mouse finds it first.
    for (0..map.zones.len + 1) |k| {
        if (k == chosen) continue;
        const i = if (k == map.zones.len) chosen else k;
        var z = map.zones[i];
        if (i == chosen) if (ui.sampler.draft) |d| if (ui.drag == .sample_keys) {
            z = d;
        };
        const b = a.zoneArea(&z);
        const on = i == chosen;
        g.rect(b.x, b.y, b.w, b.h, if (lit[i]) 0xffffff else if (on) ink else shade(pale, glass, if (i % 2 == 0) 0.2 else 0.5));
        g.frame(b.x, b.y, b.w, b.h, if (on) 0xffffff else ink);
        const root = std.math.clamp(@as(i32, @intFromFloat(@round(z.root))), first, last);
        if (root >= z.low and root <= z.high) g.rect(a.keys.x + div(middle(root) * a.keys.w, 2 * whites) - 1, b.y + b.h - 6, 3, 5, if (on) 0xffffff else ink);
        if (b.w > 70 and b.h > 14) g.text(.small, b.x + 5, b.y + 3, if (on and !lit[i]) glass else ink, style.fit(z.own.name(), style.small(b.w - 10)));
        ui.hit(b.x, b.y, b.w, b.h, act(m, .zone, int(i)));
    }
}
fn drawKeys(ui: *Ui, m: *const Module, a: Area) void {
    const g = &ui.screen;
    g.rect(a.x - 2, a.y - 2, a.w + 4, a.h + 4, 0x05070b);
    const live = &m.state.sample_keys.display;
    const held = [_]u64{ live.held[0].load(.monotonic), live.held[1].load(.monotonic) };
    for ([_]bool{ false, true }) |dark| for (first..last + 1) |n| {
        if (Ui.notes.dark(int(n)) != dark) continue;
        const mid = middle(int(n));
        const on = ui.roll.held == @as(u7, @intCast(n)) or held[n / 64] >> @intCast(n % 64) & 1 != 0;
        const wide = @max(5, div(a.w * 6, whites * 10));
        const x = if (dark) a.x + div(mid * a.w, 2 * whites) - div(wide, 2) else a.x + div((mid - 1) * a.w, 2 * whites);
        const w = if (dark) wide else a.x + div((mid + 1) * a.w, 2 * whites) - x - 1;
        const h = if (dark) div(a.h * 6, 10) else a.h;
        if (dark) g.rect(x - 1, a.y, w + 2, h + 1, 0x05070b);
        g.rect(x, a.y, w, h, if (on) violet else if (dark) 0x262b38 else 0xeceef2);
        g.rect(x, a.y + h - 4, w, 4, if (on) 0x7b3fc4 else if (dark) 0x0c0f17 else 0xb4b9c6);
        if (!dark and n % 12 == 0) {
            var b: [8]u8 = undefined;
            g.center(.small, x + div(w, 2), a.y + h - 13, 0x5b6275, print(&b, "C{d}", .{n / 12 - 1}), 0);
        }
        ui.hit(x, a.y, w, h, act(m, .note, int(n)));
    };
}
/// An instrument from the browser or the Finder, wherever it was let go of.
pub fn receive(ui: *Ui, s: *Session, path: []const u8, to: Ui.Target) !void {
    switch (to) {
        .sampler => |id| {
            const m = s.patch.find(id) orelse return error.Gone;
            if (m.kind != .sample_keys) return error.NeedsKeys;
            _ = try take(ui, s, id, &.{path}, null);
        },
        .chain => |c| try onTrack(ui, s, c.strip, path),
        .cell => |spot| try onTrack(ui, s, spot.strip, path),
        .lane => |w| try onTrack(ui, s, w.strip orelse return fresh(ui, s, path), path),
        .fresh => try fresh(ui, s, path),
        .rack => |r| {
            const found = try Instruments.read(ui.io orelse return error.NoFile, s.engine.alloc, path);
            errdefer found.map.destroy();
            const m = try s.loose(s.open.strip, .{ .kind = .sample_keys }, r.row);
            s.moveModule(m.id, r.row, r.before);
            dress(ui, m, &found);
            ui.show(s, m.id);
        },
        else => return error.NeedsKeys,
    }
}
fn onTrack(ui: *Ui, s: *Session, strip: usize, path: []const u8) !void {
    if (strip >= s.strips.items.len or s.strips.items[strip].sort() != .midi) return error.NeedsMidi;
    if (strip != s.open.strip) ui.select(s, strip);
    try bring(ui, s, strip, path);
}
fn fresh(ui: *Ui, s: *Session, path: []const u8) !void {
    const i = try s.addTrack(.midi);
    errdefer s.removeStrip(i) catch {};
    try onTrack(ui, s, i, path);
}
/// The first instrument that lies in a folder, by its name.
pub fn within(io: std.Io, a: std.mem.Allocator, folder: []const u8) !?[]const u8 {
    var dir = std.Io.Dir.cwd().openDir(io, folder, .{ .iterate = true }) catch return null;
    defer dir.close(io);
    var best: ?[]const u8 = null;
    var each = dir.iterate();
    while (each.next(io) catch null) |x| {
        if (x.kind == .directory or x.name[0] == '.' or !Instruments.isInstrument(x.name)) continue;
        if (best == null or std.ascii.orderIgnoreCase(x.name, best.?) == .lt) best = try a.dupe(u8, x.name);
    }
    return try std.fs.path.join(a, &.{ folder, best orelse return null });
}
test {
    _ = @import("sample_keys_tests.zig");
}
