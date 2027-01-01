//! Offline hardware clip automation. Drawing and writing use the same sequence.
//! Only normal clip playback on an explicitly armed page can reach the synth.
const std = @import("std");
const random = @import("clip").music.random;
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const Track = @import("../../rack/track.zig");
const Curves = Track.Curves;
const Pro = @import("../pro800.zig");
const Synth = @import("../synth_editor.zig");
const Console = @import("console.zig");
const style = @import("style.zig");
const Motion = @This();

page: u3 = 0,
control: u3 = 0,
scene: ?u4 = null,
recipe: Recipe = .{},
shown: ?Target = null,

const Shape = enum { steps, glide, drift };
const Recipe = struct {
    shape: Shape = .steps,
    rate: u2 = 0,
    depth: u8 = 20,
    chance: u8 = 75,
    seed: u16 = 1,
};
pub const Press = union(enum) {
    page: u3,
    control: u3,
    scene: bool,
    shape: Shape,
    rate: u2,
    depth: bool,
    chance: bool,
    seed: bool,
    write,
};

const Pattern = struct {
    // A held step uses a corner on each side of the jump. The usual
    // continuous automation lane then preserves the jump on save and reload.
    points: [Track.Clip.max_steps * 2]Curves.Point = undefined,
    len: usize = 0,

    fn add(p: *Pattern, tick: u32, value: i32) void {
        p.points[p.len] = .{ .at = tick, .value = @intCast(value), .wheel = .{ .code = 0, .lane = 0, .knob = true } };
        p.len += 1;
    }

    fn build(p: *Pattern, recipe: Recipe, steps: u32, rest: i16) []const Curves.Point {
        p.len = 0;
        const interval = @as(u32, 1) << recipe.rate;
        const radius = (@as(u32, recipe.depth) * Curves.full + 50) / 100;
        const lo: i32 = @max(0, @as(i32, rest) - @as(i32, @intCast(radius)));
        const hi: i32 = @min(Curves.full, @as(i32, rest) + @as(i32, @intCast(radius)));
        var last: i32 = rest;
        p.add(0, last);
        var step: u32 = interval;
        while (step < steps) : (step += interval) {
            const tick = step * Track.ticks_per_step;
            const index = 2 * (step / interval);
            // Separate draws keep the same random targets when chance changes.
            const advance = random(recipe.seed, index) % 100 < recipe.chance;
            const goal = lo + @as(i32, @intCast(random(recipe.seed, index + 1) % @as(u32, @intCast(hi - lo + 1))));
            const value = if (!advance) last else if (recipe.shape == .drift) @divTrunc(last * 2 + goal + 1, 3) else goal;
            if (recipe.shape == .steps) {
                if (value == last) continue;
                p.add(tick - 1, last);
            }
            p.add(tick, value);
            last = value;
        }
        if (recipe.shape != .steps and last != rest) p.add(steps * Track.ticks_per_step - 1, rest);
        return p.points[0..p.len];
    }
};

const Profile = union(enum) {
    pro: Pro.Firmware,
    synth: Synth.Model,

    fn title(profile: Profile) []const u8 {
        return switch (profile) {
            .pro => |fw| fw.title(),
            .synth => |model| model.title(),
        };
    }
};

const Editor = struct {
    profile: Profile,
    channel: u4,
    motion: *Motion,

    fn current(ui: *Ui) Editor {
        if (ui.preferences.current == .synth) {
            const p = &ui.preferences.synth;
            return .{ .profile = .{ .synth = p.model }, .channel = p.channel, .motion = &p.motion };
        }
        const p = &ui.preferences.pro;
        return .{ .profile = .{ .pro = p.fw }, .channel = p.channel, .motion = &p.motion };
    }
};

fn allowed(profile: Profile, slot: Module.Courier.Slot) bool {
    if (profile == .synth) {
        const model = profile.synth;
        if (slot.style == .button) return false;
        if (model == .deepmind_nrpn) return slot.mode == .dm_nrpn and Module.Courier.dmNumber(slot.number);
        // The learn profiles include performance switches, mixer settings and
        // selectors. Exclude those even if a user restyles one as a knob.
        if (slot.mode != .cc or model.profile().label(.control, slot.number) == null) return false;
        return switch (slot.number) {
            7, 10, 11, 64 => false,
            65, 70 => model != .opsix,
            2, 4, 8, 105...108, 113, 114 => model != .deepmind,
            else => true,
        };
    }
    const fw = profile.pro;
    if (fw == .factory) return slot.mode == .pro800_cc and Module.Courier.pro800Fine(slot.number) != null;
    if (slot.mode != .nrpn) return false;
    const id = slot.number & 127;
    const group = slot.number >> 7;
    return switch (id) {
        8, 13, 14, 15, 21, 22, 25 => group == 3,
        20 => false,
        else => id < 36 and (group == 1 or group == 2),
    };
}

fn first(profile: Profile, page: *const Module) ?u3 {
    const config = &page.state.courier.config;
    for (config.order()) |i| if (allowed(profile, config.slots[i])) return i;
    return null;
}

const Rack = struct {
    strip: usize,
    pages: [8]*Module = undefined,
    count: usize = 0,

    fn find(s: *const Session, editor: Editor) ?Rack {
        const ch = editor.channel;
        const host = (switch (editor.profile) {
            .pro => Pro.existing(s, ch),
            .synth => |model| Synth.existing(s, ch, model),
        }) orelse return null;
        if (!std.mem.eql(u8, host.state.pigeon.widget_name.text(), editor.profile.title())) return null;
        const strip = s.stripOf(host.id) orelse return null;
        if (s.strips.items[strip].sort() != .midi) return null;
        var rack = Rack{ .strip = strip };
        var room: [Session.longest]u32 = undefined;
        for (s.devices(strip, &room)) |id| {
            const m = s.patch.find(id) orelse continue;
            if (m.kind != .courier) continue;
            const cfg = &m.state.courier.config;
            if (cfg.channel != ch or !std.mem.eql(u8, cfg.name.text(), host.state.pigeon.name.text())) continue;
            if (first(editor.profile, m) == null) continue;
            if (rack.count == rack.pages.len) return null;
            rack.pages[rack.count] = m;
            rack.count += 1;
        }
        return if (rack.count == 0) null else rack;
    }
};

// Re-resolve addresses after every edit. No graph pointer survives a frame.
const Target = struct {
    spot: Session.Spot,
    clip: ?u32,
    steps: u32,
    knob: Curves.Knob,
    number: u14,
    rest: i16,
    recipe: Recipe,
};

fn target(st: *const Motion, s: *const Session, rack: *const Rack, profile: Profile) ?Target {
    if (st.page >= rack.count) return null;
    const m = rack.pages[st.page];
    const control = m.state.courier.config.slots[st.control];
    if (!allowed(profile, control) or !m.moves(st.control)) return null;
    const spot = Session.Spot{ .strip = rack.strip, .scene = if (st.scene) |i| i else s.open.scene };
    const clip = s.at(spot);
    const steps: u32 = if (clip) |c| blk: {
        if (c.body != .notes or c.steps() < 1 or c.steps() > Track.Clip.max_steps) return null;
        break :blk @intCast(c.steps());
    } else blk: {
        const measure = s.time.meters.at(Session.Timeline.place(s));
        break :blk @intCast(Session.Timeline.Meter.choices[measure.meter].bar() / Track.ticks_per_step);
    };
    return .{
        .spot = spot,
        .clip = if (clip) |c| c.id() else null,
        .steps = steps,
        .knob = .{ .id = m.id, .index = st.control },
        .number = control.number,
        .rest = Curves.valueOf(m.shareAt(st.control, @floatFromInt(s.hands.standing(m, st.control)))),
        .recipe = st.recipe,
    };
}

fn blocked(s: *const Session, m: *const Module, pin: Target, points: []const Curves.Point) ?[]const u8 {
    if (s.engine.playing.load(.acquire) or s.recording() or s.hands.writing() or s.trail.on()) return "Stop playback and recording first.";
    if (m.state.courier.armed()) return "Disarm this control page first.";
    if (s.strips.items[pin.spot.strip].mode != .read) return "Set this track's automation to READ.";
    if (s.patch.leader(pin.knob.id, pin.knob.index) != null) return "A macro controls this knob.";
    if (s.time.lanes.lookup(pin.knob) != null) return "A song lane controls this knob.";
    if (s.at(pin.spot)) |clip| {
        if (clip.link != 0) return "Unlink this clip before writing.";
        const c = clip.lanes();
        if (c.lookup(pin.knob) != null) return "Lane in use. Pick another knob or scene.";
        if (c.count + points.len > Curves.most) return "No room for this many points.";
        var i = c.firstKnob();
        var used: usize = 0;
        while (c.from(i)) |curve| : (i += curve.len) used += 1;
        if (used >= Curves.room) return "All automation lanes are in use.";
    }
    for (points) |point| if (point.value != pin.rest) return null;
    return "Flat preview. Try a faster rate or new seed.";
}

fn write(ui: *Ui, s: *Session, pin: Target, points: []const Curves.Point) !void {
    const old = s.at(pin.spot);
    var staged: Curves = if (old) |clip| clip.lanes().* else .{};
    const w = staged.place(pin.knob, false) orelse return error.PassageFull;
    if (!staged.put(w, points)) return error.PassageFull;
    try s.history.mark(s);
    if (old == null) try s.blankClip(pin.spot);
    const clip = s.at(pin.spot).?;
    clip.curves().* = staged;
    if (s.strips.items[pin.spot.strip].launched == pin.spot.scene) s.hand(pin.spot.strip, clip);
    s.patch.find(pin.knob.id).?.yield(pin.knob.index);
    ui.status = "Automation added. Use Undo to remove it. Arm the control page and launch this scene to play.";
    ui.mark(s);
}

pub fn press(ui: *Ui, s: *Session, action: Press) void {
    const editor = Editor.current(ui);
    const st = editor.motion;
    const rack = Rack.find(s, editor) orelse return;
    const recipe = &st.recipe;
    const shown = st.shown;
    st.shown = null;
    switch (action) {
        .page => |i| {
            if (i >= rack.count) return;
            st.page = i;
            st.control = first(editor.profile, rack.pages[i]) orelse return;
        },
        .control => |i| {
            if (st.page >= rack.count or !allowed(editor.profile, rack.pages[st.page].state.courier.config.slots[i])) return;
            st.control = i;
        },
        .scene => |up| {
            const i = st.scene orelse @as(u4, @intCast(s.open.scene));
            st.scene = if (up) i +% 1 else i -% 1;
        },
        .shape => |shape| recipe.shape = shape,
        .rate => |i| recipe.rate = i,
        .depth => |up| recipe.depth = if (up) @min(recipe.depth + 5, 100) else @max(recipe.depth - 5, 5),
        .chance => |up| recipe.chance = if (up) @min(recipe.chance + 5, 100) else @max(recipe.chance - 5, 5),
        .seed => |up| recipe.seed = if (up) recipe.seed +% 1 else recipe.seed -% 1,
        .write => {
            const pin = st.target(s, &rack, editor.profile) orelse return;
            if (shown == null or !std.meta.eql(shown.?, pin)) {
                ui.status = "The target changed. Check the new preview first.";
                return;
            }
            var pattern = Pattern{};
            const points = pattern.build(pin.recipe, pin.steps, pin.rest);
            if (blocked(s, rack.pages[st.page], pin, points)) |why| {
                ui.status = why;
                return;
            }
            if (!Console.canChange(ui, s)) {
                ui.status = "Finish the current edit before writing automation.";
                return;
            }
            write(ui, s, pin, points) catch |e| ui.say(e);
        },
    }
}

fn button(ui: *Ui, x: i32, y: i32, w: i32, label: []const u8, color: u32, lit: bool, action: Press) void {
    const target_action: Ui.Action = if (ui.preferences.current == .synth)
        .{ .preferences = .{ .synth = .{ .motion = action } } }
    else
        .{ .preferences = .{ .pro800 = .{ .motion = action } } };
    ui.small(x, y, w, 34, label, color, lit, target_action);
}

fn adjust(ui: *Ui, x: i32, y: i32, w: i32, label: []const u8, value: []const u8, minus: Press, plus: Press) void {
    ui.screen.center(.small, x + @divTrunc(w, 2), y - 13, style.dim, label, 0);
    button(ui, x, y, 34, "-", style.teal, false, minus);
    ui.screen.center(.body, x + @divTrunc(w, 2), y + 17, style.bright, value, 0);
    button(ui, x + w - 34, y, 34, "+", style.teal, false, plus);
}

fn ordinate(value: i16) i32 {
    return 315 - @divTrunc(@as(i32, value) * 100, Curves.full);
}

fn plot(ui: *Ui, x: i32, w: i32, pin: Target, points: []const Curves.Point) void {
    const g = &ui.screen;
    g.rect(x, 205, w, 120, style.back);
    g.frame(x, 205, w, 120, style.edge);
    const start = x + 9;
    const width = w - 18;
    const grid: i32 = @intCast(@min(32, pin.steps));
    for (0..@intCast(grid + 1)) |i| {
        const j: i32 = @intCast(i);
        g.rect(start + @divTrunc(j * width, grid), 215, 1, 101, if (@mod(j, 4) == 0) style.edge else style.panel);
    }
    const center = ordinate(pin.rest);
    g.rect(start, center, width, 1, style.off);
    const total = pin.steps * Track.ticks_per_step;
    var px = start;
    var py = center;
    for (points) |p| {
        const nx = start + @as(i32, @intCast(@as(u64, p.at) * @as(u32, @intCast(width)) / total));
        const ny = ordinate(p.value);
        // Screen.line uses physical pixels. The grid and control points use logical points.
        const scale = @import("../screen.zig").scale;
        g.line(@floatFromInt(px * scale), @floatFromInt(py * scale), @floatFromInt(nx * scale), @floatFromInt(ny * scale), 1.6 * scale, style.teal);
        if (points.len <= 100) g.rect(nx - 2, ny - 2, 4, 4, style.teal);
        px = nx;
        py = ny;
    }
    g.rect(px, py - 1, start + width - px + 1, 2, style.teal);
}

pub fn draw(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    const editor = Editor.current(ui);
    const st = editor.motion;
    st.shown = null;
    var buf: [128]u8 = undefined;
    const tint: u32 = switch (editor.profile) {
        .pro => |fw| if (fw == .factory) 0xffab55 else 0xbf9cff,
        .synth => |model| if (model == .opsix) style.audio else style.teal,
    };
    const rack = Rack.find(s, editor) orelse {
        g.rect(20, 156, g.w - 40, 196, style.deep);
        g.text(.body, 38, 182, tint, "CLIP MOTION");
        g.text(.small, 38, 220, style.bright, style.print(&buf, "Open SETUP and add a {s} track on this channel to start.", .{editor.profile.title()}));
        g.text(.small, 38, 252, style.dim, "Choose a control, preview a pattern and write it into an empty automation lane.");
        g.text(.small, 38, 284, style.dim, "The pattern stays in the clip. Arm its page when you want to hear it.");
        return;
    };
    const left = @divTrunc((g.w - 56) * 44, 100);
    const right = g.w - left - 56;
    const l = 36;
    const r = left + 52;
    const lw = left - 32;
    const rw = right - 32;
    g.rect(20, 156, left, 432, style.deep);
    g.rect(20, 156, left, 2, tint);
    g.rect(r - 16, 156, right, 432, style.deep);
    g.rect(r - 16, 156, right, 2, style.teal);
    g.text(.body, l, 173, tint, "CONTROL PAGE");
    if (st.page >= rack.count) st.page = 0;
    const m = rack.pages[st.page];
    const config = &m.state.courier.config;
    if (!allowed(editor.profile, config.slots[st.control])) st.control = first(editor.profile, m).?;
    const bank = @divTrunc(lw + 6, 4);
    for (rack.pages[0..rack.count], 0..) |page, i| {
        const cfg = &page.state.courier.config;
        button(ui, l + bank * @as(i32, @intCast(i % 4)), 202 + 40 * @as(i32, @intCast(i / 4)), bank - 6, cfg.title.text(), if (cfg.accent != 0) cfg.accent else tint, st.page == i, .{ .page = @intCast(i) });
    }
    const pin = st.target(s, &rack, editor.profile) orelse return;
    st.shown = pin;
    g.text(.body, l, 298, tint, "PARAMETER");
    g.text(.small, l + 117, 300, style.dim, "Continuous controls only");
    const each = @divTrunc(lw + 6, 2);
    for (config.order(), 0..) |k, i| {
        const slot = &config.slots[k];
        if (slot.mode == .off) continue;
        const x = l + each * @as(i32, @intCast(i % 2));
        const y = 326 + 40 * @as(i32, @intCast(i / 2));
        if (allowed(editor.profile, slot.*)) {
            button(ui, x, y, each - 6, slot.name.text(), tint, k == st.control, .{ .control = k });
        } else {
            g.center(.small, x + @divTrunc(each - 6, 2), y + 17, style.off, style.fit(slot.name.text(), style.small(each - 8)), 0);
        }
    }
    g.rect(l, 502, lw, 1, style.edge);
    button(ui, l, 521, 36, "-", tint, false, .{ .scene = false });
    g.center(.body, l + 93, 538, style.bright, style.print(&buf, "SCENE {d}", .{pin.spot.scene + 1}), 0);
    button(ui, l + 148, 521, 36, "+", tint, false, .{ .scene = true });
    g.text(.small, l + 204, 519, style.bright, if (pin.clip == null) "New MIDI clip" else "Existing MIDI clip");
    g.text(.small, l + 204, 542, style.dim, style.print(&buf, "{d} steps", .{pin.steps}));

    var pattern = Pattern{};
    const p = st.recipe;
    const points = pattern.build(p, pin.steps, pin.rest);
    g.text(.body, r, 173, style.teal, "PATTERN PREVIEW");
    g.text(.small, r + 153, 175, style.dim, style.print(&buf, "Base {d}%    /    {d} points", .{ @divTrunc(@as(i32, pin.rest) * 100 + Curves.full / 2, Curves.full), points.len }));
    plot(ui, r, rw, pin, points);
    const lane_width = @divTrunc(rw - 62, 3);
    g.text(.small, r, 350, style.dim, "SHAPE");
    for ([_][]const u8{ "STEPS", "GLIDE", "DRIFT" }, 0..) |name, i| {
        const shape: Shape = @fromBackingInt(@intCast(i));
        button(ui, r + 68 + lane_width * @as(i32, @intCast(i)), 339, lane_width - 6, name, style.teal, p.shape == shape, .{ .shape = shape });
    }
    const unit = @divTrunc(rw - 62, 4);
    g.text(.small, r, 392, style.dim, "RATE");
    for ([_][]const u8{ "1/16", "1/8", "1/4", "1/2" }, 0..) |name, i| {
        button(ui, r + 68 + unit * @as(i32, @intCast(i)), 381, unit - 6, name, style.audio, p.rate == i, .{ .rate = @intCast(i) });
    }
    const stride = @divTrunc(rw + 14, 3);
    adjust(ui, r, 454, stride - 14, "DEPTH", style.print(&buf, "{d}%", .{p.depth}), .{ .depth = false }, .{ .depth = true });
    adjust(ui, r + stride, 454, stride - 14, "CHANCE", style.print(&buf, "{d}%", .{p.chance}), .{ .chance = false }, .{ .chance = true });
    adjust(ui, r + 2 * stride, 454, stride - 14, "SEED", style.print(&buf, "{d}", .{p.seed}), .{ .seed = false }, .{ .seed = true });
    if (blocked(s, m, pin, points)) |why| {
        g.center(.small, r + @divTrunc(rw, 2), 538, style.cv, why, 0);
    } else {
        button(ui, r, 516, rw, if (pin.clip == null) "CREATE CLIP WITH AUTOMATION" else "WRITE EMPTY AUTOMATION LANE", style.teal, false, .write);
    }
    g.center(.small, r + @divTrunc(rw, 2), 570, style.dim, "Local edit only. Launch the clip with the page armed to play.", 0);
}

const Bench = @import("surfaces_tests.zig").Bench;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const alloc = std.testing.allocator;

fn hit(p: Press) Ui.Action {
    return .{ .preferences = .{ .pro800 = .{ .motion = p } } };
}

fn synthHit(p: Press) Ui.Action {
    return .{ .preferences = .{ .synth = .{ .motion = p } } };
}

test "DeepMind and opsix Motion exclude switches and selectors for each model" {
    const op = Profile{ .synth = .opsix };
    const dm = Profile{ .synth = .deepmind };
    const nr = Profile{ .synth = .deepmind_nrpn };
    for ([_]u14{ 7, 10, 11, 64, 65, 70 }) |n| try expect(!allowed(op, .{ .mode = .cc, .number = n }));
    for ([_]u14{ 7, 8, 10, 11, 64, 105, 106, 107, 108, 113, 114 }) |n| try expect(!allowed(dm, .{ .mode = .cc, .number = n }));
    try expect(allowed(dm, .{ .mode = .cc, .number = 65 }));
    try expect(allowed(op, .{ .mode = .cc, .number = 105 }));
    try expect(!allowed(op, .{ .mode = .cc, .number = 105, .style = .button }));
    try expect(!allowed(dm, .{ .mode = .dm_nrpn, .number = 39 }));
    try expect(!allowed(nr, .{ .mode = .cc, .number = 39 }));
    try expect(!allowed(nr, .{ .mode = .nrpn, .number = 39 }));
    try expect(!allowed(nr, .{ .mode = .dm_nrpn, .number = 50 }));
    try expect(allowed(nr, .{ .mode = .dm_nrpn, .number = 39 }));
}

test "DeepMind and opsix Motion writes an empty lane on the selected synth without sending MIDI" {
    for ([_]Synth.Model{ .opsix, .deepmind, .deepmind_nrpn }) |model| {
        const b = try Bench.init(&.{if (model == .opsix) "opsix module" else "DeepMind12D(4)"});
        defer b.deinit();
        const t = b.t;
        t.ui.screen.resize(1000, 640);
        @import("synth_editor.zig").open(t.ui, t.s, model, 3);
        try t.click(.{ .preferences = .{ .synth = .track } });
        try t.click(.{ .board = .{ .widget = .synth } });
        try t.click(.{ .preferences = .{ .synth = .{ .tab = .motion } } });
        try t.gone(hit(.write));
        if (model == .opsix) {
            try t.click(synthHit(.{ .page = 2 }));
            try t.gone(synthHit(.{ .control = 0 })); // Algorithm
            try t.click(synthHit(.{ .page = 3 }));
            for (2..6) |i| try t.gone(synthHit(.{ .control = @intCast(i) })); // Glide switch and mixer
            try t.click(synthHit(.{ .page = 0 }));
        }
        try t.click(synthHit(.{ .control = 0 }));
        try t.click(synthHit(.{ .scene = true }));
        try t.click(synthHit(.{ .shape = .drift }));
        _ = try t.spot(synthHit(.write));
        const pin = t.ui.preferences.synth.motion.shown.?;
        const m = t.s.patch.find(pin.knob.id).?;
        const page = m.state.courier;
        try equal(3, page.config.channel);
        try equal(@as(u14, switch (model) {
            .opsix => 102,
            .deepmind => 29,
            .deepmind_nrpn => 39,
        }), pin.number);
        try expect(allowed(.{ .synth = model }, page.config.slots[pin.knob.index]));
        try equal(.drift, pin.recipe.shape);
        try expect(pin.clip == null and t.ui.preferences.pro.motion.shown == null);
        try t.click(synthHit(.write));
        try expect(t.s.at(pin.spot).?.lanes().lookup(pin.knob) != null);
        try t.gone(synthHit(.write));
        t.render(5);
        try expect(!page.armed() and t.s.engine.controls.empty() and b.m.lights.empty());
    }
}

fn setup(fw: Pro.Firmware) !Bench {
    const b = try Bench.init(&.{"PRO 800"});
    errdefer b.deinit();
    const t = b.t;
    t.ui.screen.resize(1000, 640);
    t.ui.command(t.s, .mappings);
    try t.click(.{ .fold = .{ .company = .behringer } });
    try t.click(.{ .mapping = .{ .pro800 = fw } });
    try t.click(.{ .preferences = .{ .pro800 = .track } });
    try t.click(.{ .board = .{ .widget = .pro800 } });
    try t.click(.{ .preferences = .{ .pro800 = .{ .tab = .motion } } });
    return b;
}

test "PRO-800 Motion makes deterministic, bounded automation including the longest clip and a partial bar" {
    var a = Pattern{};
    var b = Pattern{};
    for ([_]Shape{ .steps, .glide, .drift }) |shape| {
        const r = Recipe{ .shape = shape, .depth = 25, .seed = 531 };
        for ([_]i16{ 0, 4096, Curves.full }) |rest| {
            const points = a.build(r, Track.Clip.max_steps, rest);
            try std.testing.expectEqualSlices(Curves.Point, points, b.build(r, Track.Clip.max_steps, rest));
            try equal(rest, points[0].value);
            try equal(0, points[0].at);
            try expect(points.len > 1);
            for (points[1..], 0..) |p, i| {
                try expect(p.at > points[i].at and p.at < Track.Clip.max_steps * Track.ticks_per_step);
                try expect(p.value >= 0 and p.value <= Curves.full and @abs(p.value - rest) <= Curves.full / 4);
                if (shape == .steps and points[i].value != p.value) try equal(1, p.at - points[i].at);
            }
            if (shape != .steps) try equal(rest, points[points.len - 1].value);
        }
    }
    const points = a.build(.{ .shape = .glide, .rate = 2, .chance = 100 }, 15, 4000);
    try equal(5, points.len);
    try equal(4 * Track.ticks_per_step, points[1].at);
    try equal(15 * Track.ticks_per_step - 1, points[4].at);
    const still = b.build(.{ .chance = 0 }, 15, 4000);
    try equal(1, still.len);
    try equal(4000, still[0].value);
    const other = b.build(.{ .shape = .glide, .rate = 2, .chance = 100, .seed = 2 }, 15, 4000);
    try expect(!std.meta.eql(points[1], other[1]));
}

test "PRO-800 Motion writes the preview to a new scene, preserves it on save and supports Undo" {
    const Project = @import("../project.zig");
    const b = try setup(.factory);
    defer b.deinit();
    const t = b.t;
    const s = t.s;
    const st = &t.ui.preferences.pro.motion;
    const scene = s.open.scene;
    const before = s.history.count;
    try t.gone(hit(.{ .control = 7 })); // Unison switch
    try t.gone(hit(.{ .page = 5 })); // Switch-only page
    try t.click(hit(.{ .scene = true }));
    try t.click(hit(.{ .shape = .drift }));
    try t.click(hit(.{ .rate = 1 }));
    try t.click(hit(.{ .chance = true }));
    try t.click(hit(.{ .depth = false }));
    try t.click(hit(.{ .seed = true }));
    _ = try t.spot(hit(.write));
    const pin = st.shown.?;
    try equal((scene + 1) % Session.scenes, pin.spot.scene);
    try expect(pin.clip == null);
    try equal(before, s.history.count);
    try equal(80, pin.recipe.chance);
    try equal(15, pin.recipe.depth);
    try equal(2, pin.recipe.seed);
    var pattern = Pattern{};
    const preview = pattern.build(pin.recipe, pin.steps, pin.rest);
    try t.click(hit(.write));
    const c = s.at(pin.spot).?.lanes();
    const curve = c.of(c.lookup(pin.knob).?);
    try equal(preview.len, curve.len);
    for (curve, preview) |actual, expected| {
        try equal(expected.at, actual.at);
        try equal(expected.value, actual.value);
    }
    try equal(scene, s.open.scene);
    try expect(s.strips.items[pin.spot.strip].launched != pin.spot.scene);
    try t.gone(hit(.write));
    t.render(5);
    try expect(s.engine.controls.empty() and b.m.lights.empty());
    const bytes = try Project.write(alloc, s);
    defer alloc.free(bytes);
    const copy = try Project.read(alloc, 48000, bytes);
    defer copy.destroy();
    try expect(c.alike(copy.at(pin.spot).?.lanes()));
    try expect(try s.history.undo(s));
    try expect(s.at(pin.spot) == null);
    try expect(try s.history.redo(s));
    try expect(s.at(pin.spot).?.lanes().lookup(pin.knob) != null);
    // Render to the bench queue only. ON MOVE should emit the chosen
    // coarse/fine pair and leave every other knob on this page untouched.
    const m = s.patch.find(pin.knob.id).?;
    const courier = m.state.courier;
    courier.route(1, 50);
    courier.armChanges(m);
    t.render(3);
    try expect(s.engine.controls.empty());
    s.launch(pin.spot);
    t.render(75);
    var sent: usize = 0;
    while (s.engine.controls.pop()) |p| {
        try equal(50, p.endpoint);
        try equal(6, p.len);
        try equal(15, p.bytes[1]);
        try equal(87, p.bytes[4]);
        sent += 1;
    }
    try expect(sent > 1);
}

test "PRO-8000 Motion honors layer and scene, protects notes and occupied lanes, and refuses armed or stale writes" {
    const b = try setup(.klaine);
    defer b.deinit();
    const t = b.t;
    const s = t.s;
    try s.newClip(s.open);
    const clip = &s.slot().?.clip;
    const note = Track.Clip.Played{ .start = 0, .pitch = 61, .velocity = 101, .length = 72, .lane = 0 };
    try expect(clip.add(note));
    try t.click(hit(.{ .page = 3 }));
    try t.click(hit(.{ .control = 1 }));
    _ = try t.spot(hit(.write));
    const st = &t.ui.preferences.pro.motion;
    const pin = st.shown.?;
    try equal(265, pin.number);
    const m = s.patch.find(pin.knob.id).?;
    const courier = m.state.courier;
    const base = m.get(1);
    m.set(1, base + 500);
    press(t.ui, s, .write);
    try equal(0, clip.curves.count);
    courier.route(1, 50);
    courier.arm(true);
    try t.gone(hit(.write));
    press(t.ui, s, .write);
    try equal(0, clip.curves.count);
    courier.arm(false);
    s.at(pin.spot).?.link = 33;
    try t.gone(hit(.write));
    s.at(pin.spot).?.link = 0;
    const w = s.time.lanes.place(pin.knob, false).?;
    try expect(s.time.lanes.put(w, &.{.{ .at = 0, .value = 4096, .wheel = w }}));
    try t.gone(hit(.write));
    s.time.lanes = .{};
    try t.click(hit(.write));
    const saved = clip.curves;
    try expect(saved.lookup(pin.knob) != null);
    try t.gone(hit(.write));
    press(t.ui, s, .write);
    try expect(saved.alike(&clip.curves));
    try std.testing.expectEqualDeep(note, clip.notes()[0]);
    try t.click(hit(.{ .control = 0 }));
    try t.click(hit(.write));
    try expect(clip.curves.lookup(.{ .id = m.id, .index = 0 }) != null);
    try std.testing.expectEqualSlices(Curves.Point, saved.of(saved.lookup(pin.knob).?), clip.curves.of(clip.curves.lookup(pin.knob).?));
    try expect(!courier.armed());
    t.render(4);
    try expect(s.engine.controls.empty() and b.m.lights.empty());
}
