//! Local A/B library and selective interpolation. All sends remain on the
//! hardware widget, separate from naming, previewing and applying a sound.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Label = @import("../../rack/label.zig");
const Panel = @import("pro800.zig");
const Pro = @import("../pro800.zig");
const Sounds = @import("../pro800_sounds.zig");
const style = @import("style.zig");
const amber = 0xffab55;
const violet = 0xbf9cff;
const visible = 7;
const side = [_][]const u8{ "A", "B" };

pub const Press = union(enum) {
    name,
    refresh,
    page: bool,
    save: enum { a, b, mix },
    load: struct { row: usize, index: u1 },
    track: u1,
    all,
    none,
    shared,
    layer: u1,
    group: struct { layer: u1, index: u4 },
    factory: u3,
};

pub fn refresh(ui: *Ui, s: *Session) void {
    const st = &ui.preferences.pro;
    const root = ui.presets.list.folder;
    st.library.refresh(s.engine.alloc, ui.io orelse return, root, st.fw) catch |e| {
        ui.status = if (e == error.NoPlace) "Choose a preset folder to keep sounds." else "Could not read the Behringer preset folder.";
    };
}

pub fn press(ui: *Ui, s: *Session, action: Press) void {
    const st = &ui.preferences.pro;
    const lib = &st.library;
    const root = ui.presets.list.folder;
    const a = s.engine.alloc;
    if (st.waiting != null) {
        ui.status = "Wait for the current USB read to finish.";
        return;
    }
    switch (action) {
        .name => {
            ui.typing = .pro_sound;
            ui.text = lib.name;
        },
        .refresh => refresh(ui, s),
        .page => |up| {
            if (up) {
                if (lib.first + visible < lib.names.items.len) lib.first += visible;
            } else lib.first -|= visible;
        },
        .save => |choice| {
            const sound = (switch (choice) {
                .a => st.bank[0],
                .b => st.bank[1],
                .mix => st.mixed(),
            }) orelse return;
            const title = std.mem.trim(u8, lib.name.text(), " ");
            if (title.len == 0) {
                ui.typing = .pro_sound;
                ui.text = .{};
                ui.status = "Type a name, press Return and choose SAVE again.";
                return;
            }
            Sounds.save(a, ui.io orelse return, root, title, sound) catch |e| {
                ui.status = switch (e) {
                    error.PathAlreadyExists => "That name already exists. Choose another to keep both.",
                    error.InvalidName => "Choose a name with no slash, colon or leading period.",
                    else => "Could not save the sound. Check the Music folder and free space.",
                };
                return;
            };
            ui.status = "Saved in Music / Symbiosis / Presets / Behringer. No MIDI sent.";
            refresh(ui, s);
            for (lib.names.items, 0..) |*name, i| if (std.ascii.eqlIgnoreCase(name.text(), title)) {
                lib.first = i / visible * visible;
                break;
            };
            lib.name = .{};
        },
        .load => |p| {
            if (p.row >= lib.names.items.len) return;
            const title = lib.names.items[p.row].text();
            const sound = Sounds.load(a, ui.io orelse return, root, st.fw, title) catch {
                ui.status = "Could not read this sound for the selected panel. A and B are unchanged.";
                return;
            };
            st.store(p.index, sound, title);
            ui.status = "Loaded for preview. MORPH changes the blend. APPLY copies it to a disarmed track.";
        },
        .track => |index| {
            const p = Pro.existing(s, st.channel) orelse {
                ui.status = "Use SETUP to add the selected track first.";
                return;
            };
            const sound = Sounds.Sound.fromTrack(s, p, st.fw) catch |e| {
                ui.status = if (e == error.Busy) "Disarm the track pages before taking a snapshot." else "Use the original panel and channel for this track.";
                return;
            };
            st.store(index, sound, "Track values");
            ui.status = "Copied the mapped track values locally. Hardware switches outside the panel are excluded.";
        },
        .all => st.mask = .{},
        .none => st.mask = .{ .factory = 0, .layers = .{ 0, 0 }, .shared = false },
        .shared => st.mask.shared = !st.mask.shared,
        .factory => |i| if (i < 7) {
            st.mask.factory ^= @as(u7, 1) << i;
        },
        .layer => |i| st.mask.layers[i] = if (st.mask.layers[i] == 511) 0 else 511,
        .group => |p| {
            if (p.index >= Sounds.groups.len) return;
            const flag = @as(u9, 1) << p.index;
            st.mask.layers[p.layer] ^= flag;
        },
    }
}
fn key(ui: *Ui, x: i32, y: i32, w: i32, text: []const u8, color: u32, on: bool, action: Press) void {
    Panel.button(ui, x, y, w, text, color, on, .{ .shelf = action });
}
fn heading(ui: *Ui, x: i32, y: i32, width: i32, i: u1) void {
    const st = &ui.preferences.pro;
    const g = &ui.screen;
    const color: u32 = if (i == 0) style.teal else violet;
    var buf: [64]u8 = undefined;
    const source = if (st.bank[i]) |sound| switch (sound) {
        .factory => "55 controls",
        .klaine => |k| if (std.meta.eql(k.version, [3]u8{ 0, 0, 0 })) "Links unknown" else style.print(&buf, "v{d}.{d}.{d}", .{ k.version[0], k.version[1], k.version[2] }),
    } else "";
    g.text(.body, x, y, color, side[i]);
    g.text(.body, x + 26, y, style.bright, style.fit(if (st.bank[i] == null) "Empty" else st.names[i].text(), style.body(width - 145)));
    g.text(.small, x + width - 108, y + 1, style.dim, source);
}
fn apply(ui: *Ui, s: *const Session, x: i32, y: i32, w: i32) void {
    const st = &ui.preferences.pro;
    if (st.waiting != null) return;
    const track = Pro.existing(s, st.channel);
    if (st.mixed() == null) {
        ui.screen.text(.small, x, y + 11, style.dim, if (st.bank[0] != null and st.bank[1] != null) "Match source, version and links, or choose ALL and A or B." else "Load A and B to compare, or load one to restore it.");
    } else Panel.button(ui, x, y, w, if (track == null) "ADD TRACK FROM PREVIEW" else "APPLY TO DISARMED TRACK", style.teal, false, .apply);
}

pub fn drawLibrary(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    const st = &ui.preferences.pro;
    const lib = &st.library;
    const w = @divTrunc(g.w - 56, 2);
    const inner = w - 32;
    const r = w + 52;
    const half = @divTrunc(inner - 10, 2);
    var buf: [150]u8 = undefined;
    for ([_]i32{ 36, r }) |x| {
        g.rect(x - 16, 156, w, 432, style.deep);
        g.rect(x - 16, 156, w, 2, if (x == 36) style.teal else violet);
    }
    g.text(.body, 36, 178, style.teal, "SAVED SOUNDS");
    key(ui, 36 + inner - 86, 166, 86, "REFRESH", style.dim, false, .refresh);
    if (lib.names.items.len == 0) {
        g.text(.body, 36, 265, style.bright, "Keep your first sound");
        g.text(.small, 36, 303, style.dim, "1    Copy a disarmed track to A.");
        g.text(.small, 36, 331, style.dim, "2    Name the sound on the right and click SAVE A.");
        g.text(.small, 36, 359, style.dim, "3    Load it into A or B from here in any session.");
        g.text(.small, 36, 419, style.dim, "The library stores only the mapped control positions.");
    }
    const last = @min(lib.first + visible, lib.names.items.len);
    for (@min(lib.first, last)..last) |i| {
        const row: i32 = @intCast(i - lib.first);
        const y = 218 + 42 * row;
        const name = lib.names.items[i].text();
        g.text(.body, 36, y + 11, style.bright, style.fit(name, style.body(inner - 135)));
        for (0..2) |k| {
            const color: u32 = if (k == 0) style.teal else violet;
            key(ui, 36 + inner - 118 + @as(i32, @intCast(k)) * 62, y, 56, if (k == 0) "TO A" else "TO B", color, std.mem.eql(u8, st.names[k].text(), name), .{ .load = .{ .row = i, .index = @intCast(k) } });
        }
    }
    if (lib.first != 0) key(ui, 36, 527, 68, "PREV", style.teal, false, .{ .page = false });
    if (last < lib.names.items.len) key(ui, 36 + inner - 68, 527, 68, "NEXT", style.teal, false, .{ .page = true });
    g.center(.small, 36 + @divTrunc(inner, 2), 545, style.dim, style.print(&buf, "{s}    /    {d} sounds", .{ st.fw.title(), lib.names.items.len }), 0);

    g.text(.body, r, 178, violet, "LOCAL PREVIEW");
    for (0..2) |i| heading(ui, r, 216 + @as(i32, @intCast(i)) * 30, inner, @intCast(i));
    key(ui, r, 279, half, "TRACK TO A", style.teal, false, .{ .track = 0 });
    key(ui, r + half + 10, 279, half, "TRACK TO B", violet, false, .{ .track = 1 });
    const editing = ui.typing == .pro_sound;
    const text = if (editing) ui.text.text() else lib.name.text();
    key(ui, r, 341, inner, if (editing) style.print(&buf, "{s}|", .{style.tail(text, style.small(inner - 20))}) else if (text.len == 0) "NAME NEW SOUND" else text, if (editing) style.teal else style.bright, false, .name);
    const third = @divTrunc(inner + 9, 3);
    if (st.bank[0] != null) key(ui, r, 389, third - 9, "SAVE A", style.teal, false, .{ .save = .a });
    if (st.bank[1] != null) key(ui, r + third, 389, third - 9, "SAVE B", violet, false, .{ .save = .b });
    if (st.bank[0] != null and st.bank[1] != null and st.mixed() != null) key(ui, r + 2 * third, 389, third - 9, "SAVE BLEND", amber, false, .{ .save = .mix });
    g.text(.small, r, 447, style.dim, "Loading a sound resets the morph selection to ALL.");
    Panel.button(ui, r, 477, inner, style.print(&buf, "MORPH     /     {d}% A      {d}% B", .{ 100 - st.blend, st.blend }), amber, false, .{ .tab = .morph });
    apply(ui, s, r, 527, inner);
}

pub fn drawMorph(ui: *Ui, s: *const Session) void {
    const st = &ui.preferences.pro;
    const g = &ui.screen;
    const inner = g.w - 72;
    const half = @divTrunc(inner - 12, 2);
    var buf: [128]u8 = undefined;
    g.rect(20, 156, g.w - 40, 432, style.deep);
    g.rect(20, 156, g.w - 40, 2, style.teal);
    heading(ui, 36, 178, half, 0);
    heading(ui, 48 + half, 178, half, 1);
    if (st.bank[0] != null and st.bank[1] != null) {
        const end = inner + 36;
        Panel.button(ui, 36, 213, 50, "A", style.teal, st.blend == 0, .{ .mix = -100 });
        Panel.button(ui, 94, 213, 54, "- 5", style.teal, false, .{ .mix = -5 });
        Panel.button(ui, end - 112, 213, 54, "+ 5", violet, false, .{ .mix = 5 });
        Panel.button(ui, end - 50, 213, 50, "B", violet, st.blend == 100, .{ .mix = 100 });
        const width = inner - 260;
        const filled = @divTrunc(width * st.blend, 100);
        g.rect(166, 239, width, 6, style.edge);
        g.rect(166, 239, filled, 6, violet);
        g.rect(162 + filled, 233, 8, 18, style.bright);
        for (0..21) |index| {
            const i: i32 = @intCast(index);
            const x = 166 + @divTrunc(width * i, 21);
            const end_x = 166 + @divTrunc(width * (i + 1), 21);
            const delta: i8 = @intCast(5 * i - st.blend);
            ui.hit(x, 210, end_x - x, 44, .{ .preferences = .{ .pro800 = .{ .mix = delta } } });
        }
        g.center(.body, @divTrunc(g.w, 2), 222, style.bright, style.print(&buf, "{d}% A    /    {d}% B", .{ 100 - st.blend, st.blend }), 0);
    } else {
        Panel.button(ui, 36, 213, inner, "OPEN LIBRARY    /    LOAD A AND B TO BLEND", style.teal, false, .{ .tab = .library });
    }
    g.text(.body, 36, 283, style.bright, "MORPH SELECTION");
    g.text(.small, 210, 285, style.dim, "Lit groups follow the blend. Others stay at A.");
    key(ui, inner - 128, 271, 76, "NONE", style.dim, false, .none);
    key(ui, inner - 40, 271, 76, "ALL", style.teal, st.mask.full(st.fw), .all);
    const output = st.mixed();
    if (st.fw == .factory) {
        const step = @divTrunc(inner + 8, 7);
        for (Sounds.pages, 0..) |name, i| {
            key(ui, 36 + @as(i32, @intCast(i)) * step, 343, step - 8, name, amber, st.mask.factory & (@as(u7, 1) << @intCast(i)) != 0, .{ .factory = @intCast(i) });
        }
        g.text(.small, 36, 407, style.dim, "Switches, key tracking and LFO shape change at the midpoint. Continuous controls interpolate at 14-bit resolution.");
        if (output) |sound| {
            const row = sound.factory[0];
            g.text(.body, 36, 465, style.teal, style.print(&buf, "Cutoff   {d}       Resonance   {d}       Filter env   {d}       Noise   {d}", .{ row[0], row[1], row[2], row[3] }));
        }
    } else {
        const step = @divTrunc(inner - 110, 9);
        const links = if (st.bank[0]) |sound| sound.klaine.links else 0;
        for (0..2) |i| {
            const layer: u1 = @intCast(i);
            const y = 325 + @as(i32, @intCast(i)) * 46;
            const color: u32 = if (layer == 0) style.teal else violet;
            key(ui, 36, y, 100, if (layer == 0) "LAYER 1" else "LAYER 2", color, st.mask.layers[i] == 511, .{ .layer = layer });
            for (Sounds.groups, 0..) |name, j| {
                const index: u4 = @intCast(j);
                const x = 148 + step * @as(i32, @intCast(j));
                const included = st.mask.layers[i] & (@as(u9, 1) << index) != 0;
                const linked = links & (@as(u9, 1) << index) != 0;
                const held = included and !st.mask.enabled(layer, index, links);
                key(ui, x, y, step - 6, if (held) "HELD" else name, if (held) style.dim else color, included and !held, .{ .group = .{ .layer = layer, .index = index } });
                if (linked and layer == 0) g.rect(x + @divTrunc(step - 6, 2) - 2, y + 36, 4, 10, amber);
            }
        }
        key(ui, 36, 420, 100, "SHARED", amber, st.mask.shared, .shared);
        g.text(.small, 148, 432, style.dim, "Resonance, pulse widths, oscillator levels, poly mod B and noise");
        if (output) |sound| {
            const snap = sound.klaine;
            g.text(.small, 36, 479, style.bright, style.print(&buf, "Cutoff 1   {d}        Cutoff 2   {d}        Resonance   {d}", .{ snap.knobs[0][24], snap.knobs[1][24], snap.knobs[0][8] }));
            g.text(.small, 36 + half + 12, 479, style.dim, if (std.meta.eql(snap.version, [3]u8{ 0, 0, 0 })) "Track snapshot. Check layer links on the synth." else "Linked groups need both layers selected.");
        }
    }
    Panel.button(ui, 36, 527, half, "LIBRARY    /    SAVE OR RECALL", amber, false, .{ .tab = .library });
    apply(ui, s, 48 + half, 527, half);
}
