//! The workshop for control surfaces, in the MIDI tab. It says which device a port is,
//! shows a picture of it, and makes new ones: somebody presses four pads and the grid is
//! there, or the first and the last knob of a row. What each control does is a click. It
//! also shows everything that a device says, and sends whatever it should hear.
const std = @import("std");
const midi = @import("midi");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Midi = @import("../midi.zig");
const Remote = @import("../remote.zig");
const Label = @import("../../rack/label.zig");
const Screen = @import("../screen.zig");
const Model = @import("../surface/model.zig");
const Shelf = @import("../surface/shelf.zig");
const Surfaces = @import("surfaces.zig");
const Ports = @import("ports.zig");
const style = @import("style.zig");
const Phrase = midi.Phrase;
const Job = Model.Job;
const Address = Model.Address;
const Area = style.Area;
const Maker = @This();

pub const Page = enum { control, device, monitor };
pub const Add = enum { pads, buttons, knobs, faders, one };
pub const Field = enum { name, hears, tells, greeting, farewell, mix, alive, names, values, say };
pub const Flag = enum { flat, whole, loose };
pub const Press = union(enum) {
    /// For a port, or only to look around.
    open: ?u8,
    xl: struct { port: u8, template: u4 },
    close,
    auto,
    none,
    entry: u16,
    new,
    copy,
    delete,
    page: Page,
    add: Add,
    enough,
    control: u8,
    bare,
    /// All that were made together, or only one of them.
    scope,
    shape: i32,
    paint: i32,
    way: i32,
    number: struct { n: u1, by: i32 },
    span: u1,
    lamp,
    remove,
    job: Job.Tag,
    text: Field,
    flag: Flag,
    letters: i32,
    cells: i32,
    ask,
    clear,
};
pub const Grip = struct { what: union(enum) { move, span: u1 }, x: i32, y: i32, moved: bool = false };
const Text = Model.Text(800);
const Line = struct { bytes: [96]u8 = undefined, len: usize = 0, long: bool = false };

open: bool = false,
port: ?u8 = null,
page: Page = .control,
/// The name of the one in the picture.
shown: Label = .{},
chosen: ?usize = null,
together: bool = true,
/// How far the list and the page at the right are scrolled.
under: i32 = 0,
low: i32 = 0,
/// What somebody should press now, and what was pressed so far.
asks: ?Add = null,
took: [4]Address = undefined,
taken: usize = 0,
/// How the first knob of a row speaks.
sense: Remote.Link = undefined,
/// What is being written, and where it goes.
field: Field = .name,
words: Text = .{},
/// It has to be written to its file.
dirty: bool = false,
/// The lamps that are tried out are given back then.
tries: ?u64 = null,
log: [40]Line = @splat(.{}),
logged: usize = 0,
/// What the picture looked like.
face: u64 = 0,
/// What was sent last.
sent: Text = .{},

const top = 26;
const head = 28;
const list_w = 232;
const side_w = 384;
const row_h = 18;

pub fn entry(ui: *const Ui) ?*Shelf.Entry {
    return ui.surfaces.shelf.find(ui.maker.shown.text());
}
fn slotOf(ui: *const Ui) ?*Midi.Slot {
    const m = ui.midi orelse return null;
    const p = ui.maker.port orelse return null;
    const all = m.slots.getPtr(.in).slice();
    return if (p < all.len and all[p].endpoint != 0) &all[p] else null;
}
fn liveOf(ui: *const Ui) ?*Surfaces.Live {
    const e = entry(ui) orelse return null;
    if (ui.maker.port) |p| if (ui.surfaces.live[p]) |l| if (l.entry == e) return l;
    return for (ui.surfaces.live) |x| {
        if (x) |l| if (l.entry == e) break l;
    } else null;
}
/// Where something for this device goes.
fn outOf(ui: *const Ui) ?u8 {
    const m = ui.midi orelse return null;
    if (liveOf(ui)) |l| if (l.out) |o| return o;
    const slot = slotOf(ui) orelse return null;
    // Also one whose lamps are off can be asked who it is.
    const all = m.slots.getPtr(.out).slice();
    for (all, 0..) |*o, i| if (o.endpoint != 0 and std.mem.eql(u8, o.name.text(), slot.name.text())) return @intCast(i);
    const e = entry(ui) orelse return null;
    for (all, 0..) |*o, i| if (o.endpoint != 0 and Model.fits(e.model.tells.text(), o.name.text())) return @intCast(i);
    return null;
}
pub fn inSight(ui: *const Ui) bool {
    return ui.maker.open and (if (ui.preferences.current) |page| page == .midi else ui.low and ui.tab == .midi);
}
/// Every message goes to the window, because somebody should press something.
pub fn listens(ui: *const Ui) bool {
    return ui.maker.asks != null and inSight(ui);
}
/// Shows the surface that belongs to the port.
fn look(ui: *Ui) void {
    const x = &ui.maker;
    x.chosen = null;
    x.asks = null;
    if (slotOf(ui)) |slot| {
        x.shown = if (Surfaces.entryOf(&ui.surfaces, slot)) |e| e.model.name else .{};
    }
}
/// The one in the picture, if it can be changed. Whoever has it lets go of it before.
fn change(ui: *Ui, s: *Session) ?*Shelf.Entry {
    const e = entry(ui) orelse {
        ui.status = "NEW makes a surface, and COPY takes one that is there already.";
        return null;
    };
    if (!e.own) {
        ui.status = "This one is built in. COPY makes one that is yours.";
        return null;
    }
    Surfaces.drop(ui, s.engine.alloc, e);
    ui.maker.dirty = true;
    return e;
}
/// Writes what was changed. Called before anything else is shown.
fn keep(ui: *Ui, s: *Session) void {
    if (!ui.maker.dirty) return;
    ui.maker.dirty = false;
    if (entry(ui)) |e| ui.say(ui.surfaces.shelf.keep(s.engine.alloc, ui.io, e));
}
fn assign(ui: *Ui, name: []const u8) void {
    const slot = slotOf(ui) orelse return;
    slot.surface = .from(name);
    const m = ui.midi.?;
    // Whoever says what a device is wants to use it.
    if (!std.mem.eql(u8, name, "-")) slot.use.remote = true;
    m.tell();
    m.save();
}
/// The controls that are meant.
fn meant(x: *const Maker, m: *const Model, i: usize) bool {
    const c = x.chosen orelse return false;
    if (c >= m.count) return false;
    return i == c or x.together and m.controls[c].run != 0 and m.controls[i].run == m.controls[c].run;
}

pub fn press(ui: *Ui, s: *Session, p: Press, px: i32, py: i32, twice: bool) void {
    const x = &ui.maker;
    const alloc = s.engine.alloc;
    const shelf = &ui.surfaces.shelf;
    switch (p) {
        .xl => |choice| Surfaces.xlSelect(ui, s, choice.port, choice.template),
        .open => |port| {
            shelf.read(alloc, ui.io) catch |e| return ui.say(e);
            keep(ui, s);
            x.open = true;
            if (x.port != port) x.logged = 0;
            x.port = port;
            x.low = 0;
            if (port != null or x.shown.len == 0) x.shown = .{};
            look(ui);
            if (port == null and entry(ui) == null) x.shown = shelf.all.items[0].model.name;
            ui.tall.set(.midi, @max(ui.tall.get(.midi), 420));
        },
        .close => {
            keep(ui, s);
            x.open = false;
            x.asks = null;
        },
        .auto, .none => {
            keep(ui, s);
            assign(ui, if (p == .auto) "" else "-");
            look(ui);
        },
        .entry => |i| if (i < shelf.all.items.len) {
            keep(ui, s);
            const e = shelf.all.items[i];
            x.shown = e.model.name;
            x.chosen = null;
            x.asks = null;
            assign(ui, e.model.name.text());
        },
        .new => {
            keep(ui, s);
            const slot = slotOf(ui);
            const e = shelf.make(alloc, null, if (slot) |k| k.name.text() else "My surface") catch |err| return ui.say(err);
            if (slot) |k| {
                e.model.hears = .from(plainName(k.name.text()).text());
                e.model.tells = e.model.hears;
            }
            made(ui, e);
        },
        .copy => {
            const from = entry(ui) orelse {
                ui.status = "There is nothing to copy. Choose a surface at the left.";
                return;
            };
            keep(ui, s);
            made(ui, shelf.make(alloc, visibleModel(ui, from), from.model.name.text()) catch |err| return ui.say(err));
        },
        .delete => {
            const e = change(ui, s) orelse return;
            x.dirty = false;
            const name = e.model.name;
            shelf.remove(alloc, ui.io, e);
            rename(ui, &name, "");
            x.shown = .{};
            look(ui);
        },
        .page => |to| {
            x.page = to;
            x.low = 0;
        },
        .add => |what| {
            if (change(ui, s) == null) return;
            if (ui.midi == null) {
                ui.status = "There is no device that could be pressed.";
                return;
            }
            x.asks = if (x.asks == what) null else what;
            x.taken = 0;
            x.sense = .{ .from = .{ .kind = .control }, .to = .yield };
        },
        .enough => x.asks = null,
        .control => |i| {
            const again = x.chosen == i;
            x.chosen = i;
            if (twice) x.together = !x.together;
            if (x.page != .control) x.page = .control;
            const e = entry(ui) orelse return;
            if (e.own and (again or !twice)) ui.drag = .{ .maker = .{ .what = .move, .x = px, .y = py } };
        },
        .bare => x.chosen = null,
        .scope => x.together = !x.together,
        .shape, .paint, .way => {
            const m = &(change(ui, s) orelse return).model;
            const c = x.chosen orelse return;
            if (c >= m.count) return;
            const now = m.controls[c];
            for (m.controls[0..m.count], 0..) |*k, i| if (meant(x, m, i)) switch (p) {
                .shape => |by| k.shape = turned(now.shape, by),
                .paint => |by| {
                    k.paint = turned(now.paint, by);
                    // A device without colors of its own has none to choose from.
                    if (k.paint == .own and m.shade_count == 0 or k.paint == .mixed and m.mix.len == 0) k.paint = turned(k.paint, by);
                    if (k.paint == .own and m.shade_count == 0 or k.paint == .mixed and m.mix.len == 0) k.paint = turned(k.paint, by);
                },
                .way => |by| k.way = turned(now.way, by),
                else => unreachable,
            };
        },
        .number => |n| {
            const m = &(change(ui, s) orelse return).model;
            // All of them move together, or none does.
            for (m.all(), 0..) |*k, i| if (meant(x, m, i)) {
                const to = @as(i32, k.job.at(n.n)) + n.by;
                if (to < 0 or to >= Model.wide) return;
            };
            for (m.controls[0..m.count], 0..) |*k, i| if (meant(x, m, i)) {
                var all = [2]i32{ k.job.at(0), k.job.at(1) };
                all[n.n] += n.by;
                k.job = .make(k.job, @intCast(all[0]), @intCast(all[1]));
            };
        },
        .span => |n| if (change(ui, s) != null) {
            ui.drag = .{ .maker = .{ .what = .{ .span = n }, .x = px, .y = py } };
        },
        .lamp => tryOut(ui),
        .remove => removeChosen(ui, s),
        .job => |tag| give(ui, s, tag),
        .text => |f| {
            if (f != .say and change(ui, s) == null) return;
            x.field = f;
            x.words = if (f == .say) x.sent else textOf(&entry(ui).?.model, f);
            ui.typing = .surface;
        },
        .flag => |f| {
            const m = &(change(ui, s) orelse return).model;
            switch (f) {
                .flat => m.flat = !m.flat,
                .whole => m.whole = !m.whole,
                .loose => m.loose = !m.loose,
            }
        },
        .letters => |by| {
            const m = &(change(ui, s) orelse return).model;
            m.lines.letters = @intCast(std.math.clamp(@as(i32, m.lines.letters) + by, 1, 128));
        },
        .cells => |by| {
            const m = &(change(ui, s) orelse return).model;
            m.lines.cells = @intCast(std.math.clamp(@as(i32, m.lines.cells) + by, 1, 32));
        },
        .ask => send(ui, "F0 7E 7F 06 01 F7"),
        .clear => x.logged = 0,
    }
}
fn made(ui: *Ui, e: *Shelf.Entry) void {
    const x = &ui.maker;
    x.shown = e.model.name;
    x.chosen = null;
    x.asks = null;
    x.dirty = true;
    assign(ui, e.model.name.text());
}
/// The name of a port as words that `Model.fits` finds in it again.
fn plainName(name: []const u8) Label {
    var l = Label.from(name);
    for (l.bytes[0..l.len], 0..) |*c, i| if (c.* == '|' or c.* == '!' and (i == 0 or l.bytes[i - 1] == ' ')) {
        c.* = ' ';
    };
    return l;
}
/// Ports that had a surface keep it when it has another name, or lose it.
fn rename(ui: *Ui, from: *const Label, to: []const u8) void {
    const m = ui.midi orelse return;
    var any = false;
    for (std.enums.values(Midi.Side)) |side| for (m.slots.getPtr(side).slice()) |*k| if (std.mem.eql(u8, k.surface.text(), from.text())) {
        k.surface = .from(to);
        any = true;
    };
    if (!any) return;
    m.tell();
    m.save();
}
fn turned(now: anytype, by: i32) @TypeOf(now) {
    const n: i32 = @typeInfo(@TypeOf(now)).@"enum".field_names.len;
    return @fromBackingInt(@intCast(@mod(@as(i32, @backingInt(now)) + by, n)));
}
pub fn removeChosen(ui: *Ui, s: *Session) void {
    const x = &ui.maker;
    if (x.chosen == null) return;
    const m = &(change(ui, s) orelse return).model;
    var i = m.count;
    // The marks go by what is chosen, so they are made before anything goes.
    var gone: [Model.most]bool = undefined;
    for (gone[0..i], 0..) |*g, k| g.* = meant(x, m, k);
    while (i > 0) {
        i -= 1;
        if (gone[i]) m.remove(i);
    }
    x.chosen = null;
}
/// What the chosen ones do. In a row they are counted, and in a grid they go by their
/// places.
fn give(ui: *Ui, s: *Session, tag: Job.Tag) void {
    const x = &ui.maker;
    const c = x.chosen orelse return;
    const m = &(change(ui, s) orelse return).model;
    if (c >= m.count) return;
    if (Job.numbers(tag) == 0 or !x.together) {
        const k = &m.controls[c];
        k.job = .make(tag, k.job.at(0), k.job.at(1));
        return;
    }
    var xs: std.StaticBitSet(512) = .empty;
    var ys: std.StaticBitSet(512) = .empty;
    for (m.all(), 0..) |*k, i| if (meant(x, m, i)) {
        xs.set(@intCast(std.math.clamp(k.x, 0, 511)));
        ys.set(@intCast(std.math.clamp(k.y, 0, 511)));
    };
    const rank = struct {
        fn f(set: *const std.StaticBitSet(512), at: i16) u8 {
            var n: usize = 0;
            for (0..@intCast(std.math.clamp(at, 0, 511))) |i| n += @intFromBool(set.isSet(i));
            return @intCast(@min(n, Model.wide - 1));
        }
    }.f;
    var n: u8 = 0;
    for (m.controls[0..m.count], 0..) |*k, i| if (meant(x, m, i)) {
        k.job = if (tag == .pad) .{ .pad = .{ rank(&xs, k.x), rank(&ys, k.y) } } else .make(tag, n, 0);
        if (n < Model.wide - 1) n += 1;
    };
}
/// Lights the chosen lamps for a moment, each in another color.
fn tryOut(ui: *Ui) void {
    const x = &ui.maker;
    const m = ui.midi orelse return;
    const e = entry(ui) orelse return;
    const out = outOf(ui) orelse {
        ui.status = "Nothing is plugged in here that could light up.";
        return;
    };
    if (!e.own and std.mem.eql(u8, e.model.name.text(), "Launch Control XL")) {
        const XL = @import("../surface/xl.zig");
        const port = x.port orelse return;
        const live = ui.surfaces.live[port] orelse return;
        const xl = live.xl orelse return;
        if (!XL.layer(xl.template) or out != live.out) return;
        var lights = XL.Lights.init(xl.template);
        const model = live.model();
        for (model.all(), 0..) |*control, i| {
            if (x.chosen != null and !meant(x, model, i)) continue;
            const index = XL.index(control.at) orelse continue;
            lights.put(index, ([_]u7{ 60, 63, 15 })[index % 3]);
        }
        if (lights.len > 8 and m.surfaceMessage(out, xl.output, lights.message())) {
            live.xl.?.painted[@intFromBool(xl.template == XL.device)] = true;
            live.pause(1.5);
            x.tries = Midi.now();
        }
        return;
    }
    var n: usize = 0;
    for (e.model.all(), 0..) |*c, i| if (x.chosen == null or meant(x, &e.model, i)) {
        _ = Surfaces.show(m, out, &e.model, c, n);
        n += 1;
        if (n == 200) break;
    };
    if (liveOf(ui)) |l| l.pause(1.5);
    x.tries = Midi.now();
}
fn send(ui: *Ui, text: []const u8) void {
    const m = ui.midi orelse return;
    const out = outOf(ui) orelse {
        ui.status = "Nothing is plugged in here that could hear this.";
        return;
    };
    if (!Surfaces.tell(m, out, text, &.{}, true)) ui.status = "The device has not heard everything yet. Try it again in a moment.";
    ui.maker.page = .monitor;
}

// What is written.

fn textOf(m: *const Model, f: Field) Text {
    return .from(switch (f) {
        .name => m.name.text(),
        .hears => m.hears.text(),
        .tells => m.tells.text(),
        .greeting => m.greeting.text(),
        .farewell => m.farewell.text(),
        .mix => m.mix.text(),
        .alive => m.alive.text(),
        .names => m.lines.names.text(),
        .values => m.lines.values.text(),
        .say => "",
    });
}
pub fn finish(ui: *Ui, s: *Session) void {
    const x = &ui.maker;
    const said = std.mem.trim(u8, x.words.text(), " ");
    // Messages have to make sense.
    switch (x.field) {
        .name, .hears, .tells => {},
        else => if (Phrase.read(said)) |_| {} else |err| {
            ui.status = switch (err) {
                error.NotHex => "A message is written in hexadecimal digits, such as F0 00 20 29 F7.",
                error.NoSuchBlank => "There is no such word in braces. {num}, {r}, {g}, {b} and {text} are some that there are.",
                error.TooLong => "This is too long for one message.",
                error.NoEnd => "What begins with F0 has to end with F7.",
                error.DataTooLarge => "Between F0 and F7 no byte is larger than 7F.",
            };
            return;
        },
    }
    if (x.field == .say) {
        x.sent = .from(said);
        if (said.len > 0) send(ui, said);
        return;
    }
    const e = change(ui, s) orelse return;
    const m = &e.model;
    switch (x.field) {
        .name => {
            const old = m.name;
            m.name = ui.surfaces.shelf.free(said, e);
            x.shown = m.name;
            rename(ui, &old, m.name.text());
        },
        .hears => m.hears = .from(said),
        .tells => m.tells = .from(said),
        .greeting => m.greeting = .from(said),
        .farewell => m.farewell = .from(said),
        .mix => m.mix = .from(said),
        .alive => m.alive = .from(said),
        .names => m.lines.names = .from(said),
        .values => m.lines.values = .from(said),
        .say => unreachable,
    }
}
pub fn letter(ui: *Ui, ch: u16, text: []const u8) void {
    const w = &ui.maker.words;
    if (ch == 0x7f) {
        while (w.len > 0) {
            w.len -= 1;
            if (w.bytes[w.len] & 0xc0 != 0x80) break;
        }
    } else if (ch < 0xf700) write(w, text);
}
fn write(w: *Text, text: []const u8) void {
    if (!std.unicode.utf8ValidateSlice(text)) return;
    var it = std.unicode.Utf8View.initUnchecked(text).iterator();
    while (it.nextCodepointSlice()) |c| {
        // What comes in several lines is one text here.
        const one = if (c[0] < ' ') " " else c;
        if (one[0] == ' ' and (w.len == 0 or w.bytes[w.len - 1] == ' ')) continue;
        if (w.len + one.len > w.bytes.len) return;
        @memcpy(w.bytes[w.len..][0..one.len], one);
        w.len += one.len;
    }
}
/// Copy and Paste are about what is being written.
pub fn edits(ui: *Ui, s: *Session, what: Ui.Command) bool {
    const w = &ui.maker.words;
    const b = ui.board;
    switch (what) {
        .copy, .cut => {
            if (b) |x| if (w.len > 0) x.put(w.text());
            if (what == .cut) w.len = 0;
        },
        .paste => if (b) |x| if (x.get(s.engine.alloc)) |from| {
            defer s.engine.alloc.free(from);
            write(w, from);
        },
        .undo, .redo, .all, .duplicate => {},
        else => return false,
    }
    return true;
}

// What comes in.

/// Whether a message was the answer to what somebody was asked to press.
pub fn hear(ui: *Ui, s: *Session, c: *const Remote.Call) bool {
    const x = &ui.maker;
    if (!listens(ui)) return false;
    const what = x.asks.?;
    if (x.port) |p| if (p != c.port) return false;
    const at = Address{ .kind = switch (c.kind) {
        .note => .note,
        .control => .control,
        .bend => .bend,
        else => return true,
    }, .channel = c.channel, .number = @intCast(c.number & 127) };
    const turns = what == .knobs or what == .faders;
    if (turns and at.kind == .note) return true;
    if (!turns and (c.value == 0 or at.kind == .bend)) return true;
    if (x.taken > 0) {
        const last = x.took[x.taken - 1];
        if (std.meta.eql(last, at)) {
            if (turns) listenTo(x, c);
            return true;
        }
        // The finer half of a knob that speaks twice.
        if (turns and at.kind == .control and last.kind == .control and at.channel == last.channel and at.number == @as(u32, last.number) + 32) return true;
        // One that is still moving is not the next one.
        for (x.took[0..x.taken]) |t| if (std.meta.eql(t, at) and turns) return true;
    }
    x.took[x.taken] = at;
    x.taken += 1;
    if (turns and x.taken == 1) listenTo(x, c);
    const enough: usize = switch (what) {
        .pads => 4,
        .buttons, .knobs, .faders => 2,
        .one => 1,
    };
    if (x.taken < enough) return true;
    x.taken = 0;
    x.asks = null;
    build(ui, s, what) catch |e| {
        x.asks = what;
        ui.status = switch (e) {
            error.OtherKind => "Some of these are keys and others are controls. Once more, from the first one.",
            error.SamePad => "That was the same one twice. Once more, from the first one.",
            error.NoGrid => "These four do not make a grid. Once more: top left, the one to its right, the one below the first, and bottom right.",
            error.NoRow => "These two do not make a row. Add them one by one with + ONE.",
        };
    };
    return true;
}
fn listenTo(x: *Maker, c: *const Remote.Call) void {
    x.sense.from = .{ .channel = c.channel, .kind = c.kind, .number = c.number };
    x.sense.sense(c);
    if (c.kind == .control) _ = x.sense.steps(c.value);
}
/// Puts new controls into the picture: a column of buttons beside the grid, everything
/// else below.
fn build(ui: *Ui, s: *Session, what: Add) Model.Trouble!void {
    const x = &ui.maker;
    const layout: ?Model.Layout = if (what == .pads) try Model.gridFrom(&x.took) else null;
    const row: ?Model.Row = switch (what) {
        .pads => null,
        .one => .{ .first = x.took[0], .step = .{}, .count = 1 },
        else => try Model.rowFrom(x.took[0], x.took[1]),
    };
    const m = &(change(ui, s) orelse return).model;
    const run = m.nextRun();
    const size = m.size();
    const from = m.place();
    const before = m.count;
    if (layout) |l| {
        for (0..l.rows) |r| for (0..l.columns) |k| {
            const at = l.at(k, r) orelse continue;
            _ = m.add(.{ .at = at, .job = .{ .pad = .{ @intCast(k), @intCast(r) } }, .paint = .colors, .run = run, .x = @intCast(from[0] + 4 * @as(i32, @intCast(k))), .y = @intCast(from[1] + 4 * @as(i32, @intCast(r))) });
        };
    } else if (row) |r| {
        const grid = m.grid();
        const shape: Model.Shape = switch (what) {
            .knobs => .knob,
            .faders => .fader,
            else => .button,
        };
        // As many as there are rows, and not as many as there are columns.
        const beside = shape == .button and r.count == grid[1] and (grid[0] != grid[1] or @abs(r.step.number) > 1);
        const way: Model.Way = if (x.sense.way != .relative) .absolute else switch (x.sense.code) {
            .unknown, .two => .two,
            .sign => .sign,
            .offset => .offset,
        };
        var up: i32 = 0;
        for (m.all()) |*c| if (c.job == .pad and c.job.pad[1] == 0) {
            up = c.y;
        };
        for (0..r.count) |i| {
            const n: u8 = @intCast(i);
            const at = Model.inRow(&r, i) orelse continue;
            _ = m.add(.{
                .at = at,
                .shape = shape,
                .run = run,
                .way = if (at.kind == .control and shape != .button) way else .absolute,
                .paint = if (shape == .button) .onoff else .none,
                .h = if (shape == .fader) 12 else 4,
                .x = @intCast(if (beside) size[0] + 1 else from[0] + 4 * @as(i32, n)),
                .y = @intCast(if (beside) up + 4 * @as(i32, n) else from[1]),
                .job = switch (what) {
                    .buttons => if (beside) .{ .scene = n } else .{ .select = n },
                    // The ninth fader is the one of the master nearly everywhere.
                    .faders => if (n == 8 and r.count == 9) .master else .{ .level = n },
                    .knobs => .{ .dial = n },
                    else => .none,
                },
            });
        }
    }
    if (m.count == before) {
        ui.status = "The surface has these already.";
        return;
    }
    x.chosen = before;
    x.together = true;
    x.page = .control;
    ui.status = if (m.count == Model.most) "The surface is full." else "There they are. A click on the right says what they do.";
}

/// True if it has to be drawn again.
pub fn tick(ui: *Ui, s: *Session, m: *Midi) bool {
    const x = &ui.maker;
    const Synth = @import("synth_editor.zig");
    var changed = @import("pro800.zig").tick(ui, m);
    if (Synth.tick(ui, m)) changed = true;
    m.watched.store(if (inSight(ui) and x.page == .monitor) x.port orelse Midi.nobody else Midi.nobody, .monotonic);
    while (m.heard.pop()) |h| {
        var room: [@import("../opsix_read.zig").max_frame]u8 = undefined;
        const bytes = if (h.long > 0) m.fetch(&h, &room) else room[0..0];
        if (h.long > 0 and h.long == bytes.len and Synth.receive(ui, m, h, bytes)) changed = true;
        if (h.long == @import("../pro800.zig").Snapshot.size and @import("pro800.zig").receive(ui, m, h, bytes)) changed = true;
        // User mode can change without reconnecting the USB port.
        if (bytes.len == 9 and std.mem.eql(u8, bytes[0..7], &.{ 0xf0, 0x47, 0x7f, 0x15, 0x62, 0, 1 }) and bytes[8] == 0xf7) {
            if (ui.surfaces.live[h.port]) |live| if (live.push1()) {
                if (bytes[7] == 1) live.pause(0.15);
                if (bytes[7] == 0) {
                    Surfaces.pauseInput(ui, s, h.port);
                    m.quiet(h.port);
                }
            };
        }
        if (x.port != h.port or !x.open) continue;
        note(x, if (h.long > 0) bytes[0..@min(bytes.len, 64)] else h.message[0..lengthOf(h.message[0])], h.long);
        changed = true;
    }
    if (!x.open) return changed;
    if (x.port != null and slotOf(ui) == null) {
        // It was unplugged. What is in the picture stays there.
        x.port = null;
        x.asks = null;
        changed = true;
    }
    if (x.dirty and ui.typing != .surface and ui.drag == .none) keep(ui, s);
    if (!inSight(ui)) return changed;
    var face = std.hash.Wyhash.init(0);
    if (liveOf(ui)) |l| for (0..l.entry.model.count) |i| {
        const lamp = l.colorOf(i);
        face.update(std.mem.asBytes(&[2]u32{ lamp orelse 1 << 24, @intFromBool(l.down.isSet(i)) }));
    };
    const now = face.final();
    if (now != x.face) changed = true;
    x.face = now;
    return changed;
}
fn lengthOf(status: u8) usize {
    return switch (status >> 4) {
        0xc, 0xd => 2,
        0xf => switch (status) {
            0xf1, 0xf3 => 2,
            0xf2 => 3,
            else => 1,
        },
        else => 3,
    };
}
/// One more line for the list of what came in.
fn note(x: *Maker, bytes: []const u8, long: u32) void {
    if (bytes.len == 0) return;
    const l = &x.log[x.logged % x.log.len];
    x.logged += 1;
    l.* = .{ .long = long > 0 };
    var w = std.Io.Writer.fixed(&l.bytes);
    describe(&w, bytes, long) catch {};
    l.len = w.end;
}
fn describe(w: *std.Io.Writer, bytes: []const u8, long: u32) !void {
    if (long == 0) {
        const channel = @as(u32, bytes[0] & 15) + 1;
        const a = if (bytes.len > 1) bytes[1] else 0;
        const b = if (bytes.len > 2) bytes[2] else 0;
        for (bytes) |k| try w.print("{X:0>2} ", .{k});
        try w.splatByteAll(' ', 11 - bytes.len * 3);
        return switch (bytes[0] >> 4) {
            0x8 => w.print("CH {d}  NOTE {d} OFF", .{ channel, a }),
            0x9 => if (b == 0) w.print("CH {d}  NOTE {d} OFF", .{ channel, a }) else w.print("CH {d}  NOTE {d} VELOCITY {d}", .{ channel, a, b }),
            0xa => w.print("CH {d}  NOTE {d} PRESSURE {d}", .{ channel, a, b }),
            0xb => w.print("CH {d}  CONTROL {d} = {d}", .{ channel, a, b }),
            0xc => w.print("CH {d}  PROGRAM {d}", .{ channel, @as(u32, a) + 1 }),
            0xd => w.print("CH {d}  PRESSURE {d}", .{ channel, a }),
            0xe => w.print("CH {d}  BEND {d}", .{ channel, @as(i32, b) * 128 + a - 8192 }),
            else => w.writeAll("SYSTEM"),
        };
    }
    if (whose(bytes)) |name| try w.print("{s}: ", .{name});
    for (bytes, 0..) |k, i| {
        if (w.end + 14 > w.buffer.len) return w.print(".. {d} BYTES", .{long});
        try w.print("{s}{X:0>2}", .{ if (i > 0) " " else "", k });
    }
    if (long > bytes.len) try w.print(" .. {d} BYTES", .{long});
}
/// Who made a device that says what it is.
fn whose(bytes: []const u8) ?[]const u8 {
    if (bytes.len < 7 or bytes[0] != 0xf0 or bytes[1] != 0x7e or bytes[3] != 6 or bytes[4] != 2) return null;
    const makers = [_]struct { u32, []const u8 }{ .{ 0x01, "SEQUENTIAL" }, .{ 0x04, "MOOG" }, .{ 0x10, "OBERHEIM" }, .{ 0x40, "KAWAI" }, .{ 0x41, "ROLAND" }, .{ 0x42, "KORG" }, .{ 0x43, "YAMAHA" }, .{ 0x44, "CASIO" }, .{ 0x47, "AKAI" }, .{ 0x000066, "MACKIE" }, .{ 0x000106, "PRESONUS" }, .{ 0x000179, "DJ TECHTOOLS" }, .{ 0x002029, "NOVATION" }, .{ 0x002032, "BEHRINGER" }, .{ 0x00203c, "ELEKTRON" }, .{ 0x00206b, "ARTURIA" }, .{ 0x002109, "NATIVE INSTRUMENTS" }, .{ 0x00211d, "ABLETON" } };
    const wide = bytes[5] == 0;
    if (wide and bytes.len < 8) return "IDENTITY";
    const id: u32 = if (wide) @as(u32, bytes[6]) << 8 | bytes[7] else bytes[5];
    // Three bytes of which the first is zero are told apart from a single one by size.
    for (makers) |k| if (k[0] == id and wide == (k[0] > 0x47 or k[0] == 0x66)) return k[1];
    return "IDENTITY";
}

// The mouse and the picture.

const Parts = struct { list: Area, picture: Area, side: Area };
fn parts(ui: *const Ui) Parts {
    const d = ui.setupArea();
    const a = Area{ .x = d.x, .y = d.y + top + head, .w = d.w, .h = d.h - top - head };
    const lower: i32 = if (narrow(ui)) 23 else 0;
    const w = a.w - list_w - side_w - 48;
    const e = entry(ui);
    const lines: i32 = if (e == null or e.?.hint.len == 0) 0 else @intCast(e.?.hint.len / @max(1, style.small(w - 60)) + 1);
    return .{
        .list = .{ .x = a.x + 12, .y = a.y, .w = list_w, .h = a.h },
        .picture = .{ .x = a.x + 24 + list_w, .y = a.y + lower, .w = w, .h = a.h - 8 - lower - 13 * lines },
        .side = .{ .x = a.x + a.w - side_w - 12, .y = a.y, .w = side_w, .h = a.h },
    };
}
fn narrow(ui: *const Ui) bool {
    return ui.setupArea().w - list_w - side_w < 530;
}
/// How many device pixels a quarter of a pad is.
fn scaleOf(m: *const Model, a: Area) i32 {
    const n = m.size();
    if (n[0] == 0 or n[1] == 0) return 10;
    return std.math.clamp(@min(@divTrunc(2 * a.w, n[0]), @divTrunc(2 * a.h, n[1])), 2, 16);
}
pub fn scroll(ui: *Ui, x: i32, dy: i32) void {
    const p = parts(ui);
    if (x < p.picture.x) ui.maker.under += dy else if (x >= p.side.x) ui.maker.low += dy;
}
pub fn move(ui: *Ui, s: *Session, px: i32, py: i32) void {
    const g = &ui.drag.maker;
    const x = &ui.maker;
    const e = entry(ui) orelse return;
    const m = &e.model;
    if (!e.own) return;
    switch (g.what) {
        .move => {
            const k = scaleOf(m, parts(ui).picture);
            const dx = @divTrunc(2 * (px - g.x), k);
            const dy = @divTrunc(2 * (py - g.y), k);
            if (dx == 0 and dy == 0) return;
            // Nothing leaves the picture at the top or at the left.
            var least = [2]i32{ 400, 400 };
            var largest = [2]i32{ 0, 0 };
            for (m.all(), 0..) |*c, i| if (meant(x, m, i)) {
                least = .{ @min(least[0], c.x), @min(least[1], c.y) };
                largest = .{ @max(largest[0], c.x), @max(largest[1], c.y) };
            };
            const by = [2]i32{ std.math.clamp(dx, -least[0], @max(0, 400 - largest[0])), std.math.clamp(dy, -least[1], @max(0, 400 - largest[1])) };
            for (m.controls[0..m.count], 0..) |*c, i| if (meant(x, m, i)) {
                c.x = @intCast(c.x + by[0]);
                c.y = @intCast(c.y + by[1]);
            };
            // The scale can change with it, so this begins again from here.
            g.x = px;
            g.y = py;
            g.moved = true;
            x.dirty = true;
        },
        .span => |n| {
            const by = @divTrunc(g.y - py + px - g.x, 2);
            if (by == 0) return;
            g.x = px;
            g.y = py;
            Surfaces.drop(ui, s.engine.alloc, e);
            for (m.controls[0..m.count], 0..) |*c, i| if (meant(x, m, i)) {
                c.span[n] = @intCast(std.math.clamp(@as(i32, c.span[n]) + by, 0, 127));
            };
            x.dirty = true;
        },
    }
}
pub fn key(ui: *Ui, s: *Session, ch: u16) bool {
    const x = &ui.maker;
    switch (ch) {
        0x1b => if (x.asks != null) {
            x.asks = null;
        } else if (x.chosen != null) {
            x.chosen = null;
        } else press(ui, s, .close, 0, 0, false),
        0x7f, 0xf728 => if (x.chosen != null) removeChosen(ui, s) else {
            ui.status = "Click a control in the picture, and Delete takes it away.";
        },
        else => return false,
    }
    return true;
}
pub fn hint(ui: *const Ui) []const u8 {
    const x = &ui.maker;
    if (ui.typing == .surface) return "Return keeps the text, Esc leaves it as it was. Paste works here.";
    if (x.asks) |what| return switch (what) {
        .pads => switch (x.taken) {
            0 => "Press the pad at the top left of the grid.",
            1 => "Now the pad to the right of it.",
            2 => "Now the pad below the first one.",
            else => "And now the pad at the bottom right.",
        },
        .buttons => if (x.taken == 0) "Press the first button of the row: the one at the left, or at the top." else "Now the last button of the row.",
        .knobs => if (x.taken == 0) "Turn the first knob of the row slowly to the right." else "Now turn the last knob of the row.",
        .faders => if (x.taken == 0) "Move the first fader of the row." else "Now move the last fader of the row.",
        .one => "Press the button.",
    };
    if (x.page == .monitor) return "Everything that the device says stands here. WHO IS IT asks for its name, and SEND tells it something in hexadecimal digits.";
    const e = entry(ui) orelse return "Choose at the left what this device is. NEW builds one from what you press.";
    if (!e.own) return if (x.chosen != null) "This is what the control does. COPY makes a surface of your own that can be changed." else "Click a control to see what it does. COPY makes a surface of your own.";
    return if (x.chosen != null) "Click what it should do. Drag it to another place. A double click takes one out of its row, Delete removes it." else "+ PADS, + BUTTONS, + KNOBS and + FADERS add what you press or move on the device.";
}

/// What stands on the buttons for the jobs, in their order.
fn nameOf(tag: Job.Tag) []const u8 {
    return switch (tag) {
        .dj => "DJ DECK",
        .dj_dial => "DJ DIAL",
        .none => "NOTHING",
        .pad => "GRID",
        .scene => "SCENE",
        .stop => "STOP TRACK",
        .select => "SELECT TRACK",
        .mute => "MUTE",
        .solo => "SOLO",
        .arm => "ARM",
        .level => "LEVEL",
        .pan => "PAN",
        .send => "SEND",
        .master => "MASTER",
        .tempo => "TEMPO",
        .knob => "DEVICE KNOB",
        .dial => "TRACK KNOB",
        .dials => "KNOBS ARE",
        .next_knobs => "NEXT KNOBS",
        .last_knobs => "KNOBS BEFORE",
        .next_device => "NEXT DEVICE",
        .last_device => "DEVICE BEFORE",
        .left => "VIEW LEFT",
        .right => "VIEW RIGHT",
        .up => "VIEW UP",
        .down => "VIEW DOWN",
        .walk_across => "WHEEL TRACKS",
        .walk_down => "WHEEL SCENES",
        .go_left => "TRACK BEFORE",
        .go_right => "NEXT TRACK",
        .go_up => "SCENE BEFORE",
        .go_down => "NEXT SCENE",
        .session => "PAGE CLIPS",
        .keys => "PAGE KEYS",
        .steps => "PAGE STEPS",
        .mixer => "PAGE MIXER",
        .next_page => "NEXT PAGE",
        .shift => "SHIFT",
        .delete => "HOLD: DELETE",
        .double => "HOLD: DOUBLE",
        .play => "PLAY / STOP",
        .halt => "STOP",
        .record => "RECORD",
        .bank_left => "PAGE LEFT",
        .bank_right => "PAGE RIGHT",
        .board => "MIXER PART",
        .touch => "FADER TOUCH",
        .launch => "LAUNCH CLIP",
        .stop_all => "STOP ALL",
        .new_clip => "NEW CLIP",
        .undo => "UNDO",
        .redo => "REDO",
        .tap => "TAP TEMPO",
        .click => "METRONOME",
        .loop => "LOOP",
        .before => "MARK BEFORE",
        .after => "NEXT MARK",
        .write => "WRITE",
        .back => "TO TIMELINE",
        .automation => "RESUME",
        .seed => "NEW SEED",
        .next_lane => "NEXT LANE",
        .select_only => "SELECT ONLY",
        .stop_held => "HOLD STOP",
        .mute_held => "HOLD MUTE",
        .solo_held => "HOLD SOLO",
        .accent => "ACCENT",
        .swing => "STEP SWING",
        .launch_timing => "LAUNCH GRID",
        .drum_strip => "DRUM BANK",
        .page_up => "PAGE UP",
        .page_down => "PAGE DOWN",
        .repeat_held => "HOLD REPEAT",
        .scales => "SCALES",
        .show_clip => "SHOW CLIP",
        .double_loop => "DOUBLE LOOP",
        .master_view => "MASTER VIEW",
    };
}
/// The same for a small button: four letters at most.
fn shortOf(tag: Job.Tag) []const u8 {
    return switch (tag) {
        .left, .bank_left, .last_knobs, .last_device => "<",
        .right, .bank_right, .next_knobs, .next_device => ">",
        .up => "UP",
        .down => "DN",
        .go_left => "TR-",
        .go_right => "TR+",
        .go_up => "SC-",
        .go_down => "SC+",
        .session => "CLIP",
        .keys => "KEYS",
        .steps => "STEP",
        .mixer => "MIX",
        .next_page => "PAGE",
        .shift => "SHFT",
        .delete => "DEL",
        .double => "DBL",
        .record => "REC",
        .master => "MSTR",
        .tempo, .tap => "TAP",
        .click => "CLCK",
        .launch => "PLAY",
        .stop_all => "ALL",
        .new_clip => "NEW",
        .before => "MK-",
        .after => "MK+",
        .write => "WRT",
        .back => "BACK",
        .automation => "RSM",
        .seed => "SEED",
        .next_lane => "LANE",
        .select_only => "SEL",
        .stop_held => "STOP",
        .mute_held => "MUTE",
        .solo_held => "SOLO",
        .accent => "ACC",
        .swing => "SWNG",
        .launch_timing => "QNT",
        .drum_strip => "BANK",
        .page_up => "PGUP",
        .page_down => "PGDN",
        .repeat_held => "RPT",
        .scales => "KEY",
        .show_clip => "CLIP",
        .double_loop => "x2",
        .master_view => "MAIN",
        .walk_across => "TR",
        .walk_down => "SC",
        else => nameOf(tag),
    };
}
fn ink(job: Job) u32 {
    return switch (job) {
        .none => style.off,
        .pad => style.teal,
        .scene, .stop, .launch, .stop_all, .new_clip => style.cv,
        .select, .mute, .solo, .arm, .level, .pan, .send, .master, .dial, .dials, .board, .touch => style.audio,
        .knob, .next_knobs, .last_knobs, .next_device, .last_device => style.lanes[2],
        .play, .halt, .record, .tempo, .tap, .click, .loop, .before, .after, .write, .back, .automation => style.red,
        .session, .keys, .steps, .mixer, .next_page => style.lanes[1],
        else => style.dim,
    };
}
fn paintName(p: Model.Paint) []const u8 {
    return switch (p) {
        .none => "NO LAMP",
        .onoff => "ON / OFF",
        .red_green => "RED GREEN",
        .traffic => "3 COLORS",
        .colors => "128 COLORS",
        .own => "OWN COLORS",
        .mixed => "ANY COLOR",
        .value => "VALUE",
    };
}
fn wayName(w: Model.Way) []const u8 {
    return switch (w) {
        .absolute => "WHERE IT IS",
        .two => "ENDLESS 127",
        .sign => "ENDLESS 65",
        .offset => "ENDLESS 63",
    };
}

fn visibleModel(ui: *const Ui, e: *const Shelf.Entry) *const Model {
    if (ui.maker.port) |port| if (ui.surfaces.live[port]) |live| {
        if (live.entry == e and live.xl != null) return live.model();
    };
    return &e.model;
}

pub fn draw(ui: *Ui) void {
    const g = &ui.screen;
    const x = &ui.maker;
    const d = ui.setupArea();
    const p = parts(ui);
    var buf: [Label.room + 40]u8 = undefined;
    g.rect(d.x, d.y + top, d.w, d.h - top, style.deep);
    const y = d.y + top + 5;
    ui.small(d.x + 12, y, 74, 18, "← DEVICES", style.bright, false, .{ .maker = .close });
    g.text(.small, d.x + 96, y + 3, if (slotOf(ui) != null) style.bright else style.dim, style.fit(if (slotOf(ui)) |k| k.name.text() else "NO DEVICE", 24));
    const e = entry(ui);
    const own = e != null and e.?.own;
    var at = p.picture.x;
    var down = y;
    for ([_][]const u8{ "NEW", "COPY", "DELETE" }, [_]i32{ 42, 46, 56 }, [_]Press{ .new, .copy, .delete }, [_]bool{ true, e != null, own }) |label, w, action, on| {
        ui.small(at, y, w, 18, label, if (on) style.bright else style.off, false, .{ .maker = action });
        at += w + 4;
    }
    at += 12;
    // In a small window these have a line of their own.
    if (narrow(ui)) {
        at = p.picture.x;
        down += 23;
    }
    const xl = if (x.port) |port| Surfaces.xlTemplate(ui, port) else null;
    if (xl != null and e != null and !own and std.mem.eql(u8, e.?.model.name.text(), "Launch Control XL")) {
        ui.small(at, down, 108, 18, "A MIX   F1", style.teal, xl.? == 8, .{ .maker = .{ .xl = .{ .port = x.port.?, .template = 8 } } });
        ui.small(at + 112, down, 116, 18, "B DEVICE   U1", style.audio, xl.? == 0, .{ .maker = .{ .xl = .{ .port = x.port.?, .template = 0 } } });
        ui.small(at + 232, down, 78, 18, "HELP CARD", style.bright, false, .{ .help_card = .launch_control_xl });
    } else for ([_][]const u8{ "+ PADS", "+ BUTTONS", "+ KNOBS", "+ FADERS", "+ ONE" }, [_]i32{ 56, 72, 60, 66, 48 }, std.enums.values(Add)) |label, w, what| {
        ui.small(at, down, w, 18, label, if (own) style.teal else style.off, x.asks == what, .{ .maker = .{ .add = what } });
        at += w + 4;
    }
    at = p.side.x;
    for ([_][]const u8{ "CONTROL", "DEVICE", "MONITOR" }, std.enums.values(Page)) |label, page| {
        ui.small(at, y, 70, 18, label, style.bright, x.page == page, .{ .maker = .{ .page = page } });
        at += 74;
    }
    drawList(ui, p.list);
    if (e) |k| {
        drawPicture(ui, visibleModel(ui, k), p.picture);
        // What somebody has to know about it, in full lines.
        var rest = k.hint;
        const room = style.small(p.picture.w);
        var below = p.picture.y + p.picture.h + 2;
        while (rest.len > 0) {
            var n = style.fit(rest, room).len;
            if (n < rest.len) n = if (std.mem.findScalarLast(u8, rest[0..n], ' ')) |i| i + 1 else n;
            g.center(.small, p.picture.x + @divTrunc(p.picture.w, 2), below + 6, style.dim, std.mem.trim(u8, rest[0..n], " "), 0);
            rest = rest[n..];
            below += 13;
        }
    } else g.center(.body, p.picture.x + @divTrunc(p.picture.w, 2), p.picture.y + @divTrunc(p.picture.h, 2), style.dim, "This device is no surface. Its knobs and keys can still be mapped one by one.", 0);
    ui.within(p.side);
    defer ui.whole();
    const tall = switch (x.page) {
        .control => if (e) |k| drawControl(ui, visibleModel(ui, k), own, p.side) else 0,
        .device => if (e) |k| drawDevice(ui, visibleModel(ui, k), own, p.side, &buf) else 0,
        .monitor => drawMonitor(ui, p.side),
    };
    x.low = std.math.clamp(x.low, 0, @max(0, tall - p.side.h + 6));
}
fn drawList(ui: *Ui, a: Area) void {
    const g = &ui.screen;
    const x = &ui.maker;
    const shelf = &ui.surfaces.shelf;
    const slot = slotOf(ui);
    const named = if (slot) |k| k.surface.text() else "";
    ui.within(a);
    defer ui.whole();
    var y = a.y - x.under;
    if (slot) |k| {
        var buf: [Label.room + 20]u8 = undefined;
        const by_name = shelf.known_by(k.name.text());
        line(ui, a, y, style.print(&buf, "AUTOMATIC: {s}", .{if (by_name) |e| e.model.name.text() else "none"}), named.len == 0, .auto);
        y += row_h;
        line(ui, a, y, "NO SURFACE", std.mem.eql(u8, named, "-"), .none);
        y += row_h + 6;
    }
    for ([_]bool{ true, false }) |own| {
        var any = false;
        for (shelf.all.items, 0..) |e, i| if (e.own == own) {
            if (!any) {
                g.text(.small, a.x + 6, y + 4, style.dim, if (own) "YOUR OWN" else "BUILT IN");
                y += row_h;
                any = true;
            }
            line(ui, a, y, e.model.name.text(), std.mem.eql(u8, e.model.name.text(), x.shown.text()), .{ .entry = @intCast(i) });
            y += row_h;
        };
        if (any) y += 6;
    }
    x.under = std.math.clamp(x.under, 0, @max(0, y + x.under - a.y - a.h + 6));
}
fn line(ui: *Ui, a: Area, y: i32, name: []const u8, on: bool, action: Press) void {
    const g = &ui.screen;
    if (y > a.y + a.h or y < a.y - row_h) return;
    g.rect(a.x, y, a.w, row_h - 2, if (on) style.edge else style.panel);
    g.text(.small, a.x + 8, y + 3, if (on) style.bright else style.dim, style.fit(name, style.small(a.w - 12)));
    ui.hit(a.x, y, a.w, row_h - 2, .{ .maker = action });
}
fn drawPicture(ui: *Ui, m: *const Model, a: Area) void {
    const g = &ui.screen;
    const x = &ui.maker;
    ui.within(a);
    defer ui.whole();
    ui.hit(a.x, a.y, a.w, a.h, .{ .maker = .bare });
    if (m.count == 0) {
        g.center(.body, a.x + @divTrunc(a.w, 2), a.y + @divTrunc(a.h, 2) - 10, style.bright, "Nothing is here yet.", 0);
        return g.center(.small, a.x + @divTrunc(a.w, 2), a.y + @divTrunc(a.h, 2) + 10, style.dim, "+ PADS makes a grid from four pads that you press.", 0);
    }
    const n = m.size();
    const k = scaleOf(m, a);
    // In device pixels, in the middle.
    const left = 2 * a.x + @max(0, @divTrunc(2 * a.w - n[0] * k, 2));
    const up = 2 * a.y + @max(0, @divTrunc(2 * a.h - n[1] * k, 2));
    const live = liveOf(ui);
    var buf: [8]u8 = undefined;
    for (m.all(), 0..) |*c, i| {
        const cx = left + c.x * k;
        const cy = up + c.y * k;
        const w = @max(3, @as(i32, c.w) * k - 2);
        const h = @max(3, @as(i32, c.h) * k - 2);
        const color = ink(c.job);
        const lamp = if (live) |l| l.colorOf(i) else null;
        const pressed = live != null and live.?.down.isSet(i);
        const face = if (pressed) style.bright else if (lamp) |shade| (if (shade == 0) style.raised else shade) else Screen.mix(style.deep, color, 3, 8);
        const marked = meant(x, m, i);
        if (marked) g.fine(cx - 2, cy - 2, w + 4, h + 4, if (x.chosen == i) style.cv else style.bright);
        switch (c.shape) {
            .pad, .button => {
                if (marked) g.fine(cx, cy, w, h, style.deep);
                g.fine(cx + 1, cy + 1, w - 2, h - 2, face);
            },
            .knob => {
                g.fine(cx, cy, w, h, style.deep);
                g.disc(@as(f32, @floatFromInt(cx)) + @as(f32, @floatFromInt(w)) / 2, @as(f32, @floatFromInt(cy)) + @as(f32, @floatFromInt(h)) / 2, @as(f32, @floatFromInt(@min(w, h))) / 2 - 1, face, 1);
            },
            .fader => {
                g.fine(cx, cy, w, h, style.panel);
                const middle = cx + @divTrunc(w, 2);
                g.fine(middle - 1, cy + 4, 2, h - 8, style.edge);
                g.fine(cx + 2, cy + @divTrunc(h, 3), w - 4, @max(3, @divTrunc(h, 10)), face);
            },
        }
        // Its number, or as much of its name as fits.
        const room = style.small(@divTrunc(w, 2) - 2);
        if (h >= 20 and room > 0) {
            const said = switch (Job.numbers(c.job)) {
                0 => if (c.job == .none) "" else if (room < nameOf(c.job).len) shortOf(c.job) else nameOf(c.job),
                1 => style.print(&buf, "{d}", .{@as(u32, c.job.at(0)) + 1}),
                else => if (c.job == .pad) "" else style.print(&buf, "{d}", .{@as(u32, c.job.at(0)) + 1}),
            };
            // What is lit has dark letters, and what is nearly dark has light ones.
            const shade = Model.parts(@truncate(face));
            const bright = (pressed or lamp != null and lamp.? > 0) and c.shape != .fader and shade[0] * 3 + shade[1] * 6 + shade[2] > 900;
            if (said.len <= room or Job.numbers(c.job) == 0 and room >= 3) g.center(.small, @divTrunc(cx + @divTrunc(w, 2), 2), @divTrunc(if (c.shape == .fader) cy + h - 12 else cy + @divTrunc(h, 2), 2), if (bright) style.back else if (lamp != null) style.bright else color, style.fit(said, room), 0);
        }
        ui.hit(@divTrunc(cx, 2), @divTrunc(cy, 2), @divTrunc(w, 2) + 1, @divTrunc(h, 2) + 1, .{ .maker = .{ .control = @intCast(i) } });
    }
}
fn stepper(ui: *Ui, x: i32, y: i32, w: i32, label: []const u8, on: bool, back: Press, on_: Press) void {
    const g = &ui.screen;
    g.rect(x, y, w, 18, style.panel);
    g.center(.small, x + @divTrunc(w, 2), y + 9, if (on) style.bright else style.dim, style.fit(label, style.small(w - 28)), 0);
    g.text(.small, x + 4, y + 4, style.dim, "<");
    g.text(.small, x + w - 10, y + 4, style.dim, ">");
    const half = @divTrunc(w, 2);
    ui.hit(x, y, half, 18, .{ .maker = back });
    ui.hit(x + half, y, w - half, 18, .{ .maker = on_ });
}
/// How tall it is.
fn drawControl(ui: *Ui, m: *const Model, own: bool, a: Area) i32 {
    const g = &ui.screen;
    const x = &ui.maker;
    var y = a.y - x.low;
    const chosen = x.chosen orelse Model.most;
    if (chosen >= m.count) {
        g.text(.small, a.x, y + 4, style.dim, "Click a control in the picture.");
        return 0;
    }
    const c = &m.controls[chosen];
    var n: usize = 0;
    for (0..m.count) |i| n += @intFromBool(meant(x, m, i));
    var buf: [96]u8 = undefined;
    var one: [16]u8 = undefined;
    const channel = @as(u32, c.at.channel) + 1;
    g.text(.small, a.x, y + 4, style.bright, switch (c.at.kind) {
        .note => style.print(&buf, "NOTE {d} · CHANNEL {d}", .{ c.at.number, channel }),
        .control => style.print(&buf, "CONTROL {d} · CHANNEL {d}", .{ c.at.number, channel }),
        .bend => style.print(&buf, "BEND · CHANNEL {d}", .{channel}),
        .pressure => style.print(&buf, "PRESSURE · CHANNEL {d}", .{channel}),
    });
    ui.small(a.x + a.w - 170, y, 104, 18, if (n > 1) style.print(&one, "ALL {d}", .{n}) else "ONLY THIS", style.bright, x.together, .{ .maker = .scope });
    ui.small(a.x + a.w - 62, y, 60, 18, "REMOVE", if (own) style.red else style.off, false, .{ .maker = .remove });
    y += 22;
    var upper: [16]u8 = undefined;
    stepper(ui, a.x, y, 78, std.ascii.upperString(&upper, @tagName(c.shape)), own, .{ .shape = -1 }, .{ .shape = 1 });
    stepper(ui, a.x + 82, y, 110, paintName(c.paint), own, .{ .paint = -1 }, .{ .paint = 1 });
    ui.small(a.x + 196, y, 60, 18, "TRY IT", if (c.paint == .none) style.off else style.teal, x.tries != null and since(x.tries.?) < 1.5, .{ .maker = .lamp });
    if (Job.turns(c.job)) stepper(ui, a.x + 260, y, 122, wayName(c.way), own, .{ .way = -1 }, .{ .way = 1 }) else if (c.paint == .onoff) for (0..2) |k| {
        const at = a.x + 260 + @as(i32, @intCast(k)) * 62;
        g.rect(at, y, 58, 18, style.panel);
        g.center(.small, at + 29, y + 9, if (own) style.bright else style.dim, style.print(&buf, "{s} {d}", .{ if (k == 0) "OFF" else "ON", c.span[k] }), 0);
        ui.hit(at, y, 58, 18, .{ .maker = .{ .span = @intCast(k) } });
    };
    y += 22;
    const words: [2][]const u8 = switch (c.job) {
        .pad => .{ "COLUMN", "ROW" },
        .send => .{ "TRACK", "RETURN" },
        .scene => .{ "ROW", "" },
        .knob => .{ "KNOB", "" },
        .dials => .{ ([_][]const u8{ "PAN", "SEND A", "SEND B", "DEVICE", "LEVEL", "CHANNEL", "OFF" })[@min(6, c.job.at(0))], "" },
        .board => .{ ([_][]const u8{ "LEVEL", "PAN", "SEND A", "SEND B", "STOP", "MUTE", "SOLO", "ARM" })[@min(7, c.job.at(0))], "" },
        else => .{ "TRACK", "" },
    };
    for (0..Job.numbers(c.job)) |k| {
        const i: u1 = @intCast(k);
        stepper(ui, a.x + @as(i32, i) * 130, y, 126, style.print(&buf, "{s} {d}{s}", .{ words[i], @as(u32, c.job.at(i)) + 1, if (n > 1) " .." else "" }), own, .{ .number = .{ .n = i, .by = -1 } }, .{ .number = .{ .n = i, .by = 1 } });
    }
    if (Job.numbers(c.job) == 0) g.text(.small, a.x, y + 4, style.dim, "WHAT IT DOES");
    y += 23;
    const w = @divTrunc(a.w, 4);
    for (std.enums.values(Job.Tag), 0..) |tag, i| {
        const column: i32 = @intCast(i % 4);
        ui.small(a.x + column * w, y, w - 3, 16, nameOf(tag), if (c.job == tag) ink(c.job) else if (own) style.dim else style.off, c.job == tag, .{ .maker = .{ .job = tag } });
        if (column == 3) y += 18;
    }
    return y + 18 + x.low - a.y;
}
fn drawDevice(ui: *Ui, m: *const Model, own: bool, a: Area, buf: []u8) i32 {
    const g = &ui.screen;
    const x = &ui.maker;
    var y = a.y - x.low;
    for ([_]Field{ .name, .hears, .tells, .greeting, .farewell, .mix, .alive, .names, .values }, [_][]const u8{ "NAME", "PORT FROM IT", "PORT TO IT", "HELLO", "GOODBYE", "ONE COLOR", "EACH SECOND", "NAME LINE", "VALUE LINE" }) |f, label| {
        box(ui, a, y, f, label, textOf(m, f), own);
        y += 22;
    }
    for ([_]Flag{ .flat, .whole, .loose }, [_][]const u8{ "PADS DO NOT FEEL HOW HARD THEY ARE HIT", "NOTHING ELSE FROM THIS PORT PLAYS A TRACK", "ANY CHANNEL WILL DO" }, [_]bool{ m.flat, m.whole, m.loose }) |f, label, on| {
        ui.small(a.x, y, 34, 18, if (on) "ON" else "OFF", if (own) style.teal else style.dim, on, .{ .maker = .{ .flag = f } });
        g.text(.small, a.x + 42, y + 4, style.dim, label);
        y += 22;
    }
    if (m.lines.names.len + m.lines.values.len > 0) {
        stepper(ui, a.x, y, 126, style.print(buf, "{d} LETTERS", .{m.lines.letters}), own, .{ .letters = -1 }, .{ .letters = 1 });
        stepper(ui, a.x + 130, y, 126, style.print(buf, "{d} CELLS", .{m.lines.cells}), own, .{ .cells = -1 }, .{ .cells = 1 });
        y += 22;
    }
    return y + x.low - a.y;
}
fn box(ui: *Ui, a: Area, y: i32, f: Field, label: []const u8, now: Text, own: bool) void {
    const g = &ui.screen;
    const x = &ui.maker;
    const writes = ui.typing == .surface and x.field == f;
    g.text(.small, a.x, y + 4, style.dim, label);
    const from = a.x + 84;
    g.rect(from, y, a.w - 86, 18, style.panel);
    if (writes) g.frame(from, y, a.w - 86, 18, style.cv);
    const room = style.small(a.w - 100);
    const said = if (writes) x.words.text() else now.text();
    // The end of what is written is always in sight.
    var skip: usize = if (writes) said.len -| (room - 1) else 0;
    while (skip < said.len and said[skip] & 0xc0 == 0x80) skip += 1;
    const shown = style.fit(said[skip..], room);
    g.text(.small, from + 6, y + 4, if (writes or own) style.bright else style.dim, shown);
    if (writes) g.rect(from + 7 + Screen.measure(.small, shown, 0), y + 3, 1, 12, style.cv);
    ui.hit(from, y, a.w - 86, 18, .{ .maker = .{ .text = f } });
}
fn drawMonitor(ui: *Ui, a: Area) i32 {
    const g = &ui.screen;
    const x = &ui.maker;
    ui.small(a.x, a.y, 74, 18, "WHO IS IT", if (outOf(ui) != null) style.teal else style.off, false, .{ .maker = .ask });
    ui.small(a.x + a.w - 60, a.y, 58, 18, "CLEAR", style.dim, false, .{ .maker = .clear });
    box(ui, a, a.y + 22, .say, "SEND", x.sent, true);
    var y = a.y + 48;
    if (slotOf(ui) == null) g.text(.small, a.x, y, style.dim, "Open this with SURFACE beside a device to see what it says.") else if (x.logged == 0) g.text(.small, a.x, y, style.dim, "Press or turn something.");
    // What came last stands on top.
    for (0..@min(x.logged, x.log.len)) |i| {
        if (y > a.y + a.h - 10) break;
        const l = &x.log[(x.logged - 1 - i) % x.log.len];
        g.text(.small, a.x, y, if (l.long) style.cv else if (i == 0) style.bright else style.dim, style.fit(l.bytes[0..l.len], style.small(a.w)));
        y += 14;
    }
    return 0;
}
fn since(then: u64) f64 {
    return @as(f64, @floatFromInt(Midi.now() -| then)) / Midi.second();
}
test {
    _ = @import("maker_tests.zig");
}
