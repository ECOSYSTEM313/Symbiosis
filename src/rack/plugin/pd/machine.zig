//! One patch that runs in Pure Data, https://github.com/pure-data/pure-data
//!
//! Pd itself is the official release and stays as it is. All that it needs to be a
//! guest here is on this side: its memory comes from memory.zig, and every call with
//! which it would open a file, reach the network or start a program ends in one of the
//! functions below, because it is compiled with other names for them (see build.zig).
//! Whoever is inside a patch holds its lock, so there is one thread at a time in each,
//! and as many patches as there are threads.
const std = @import("std");
const builtin = @import("builtin");
pub const Pool = @import("memory.zig");
const Ring = @import("../../ring.zig").Ring;
const Label = @import("../../label.zig");
const Parameter = @import("../common.zig").Parameter;
const Atomic = std.atomic.Value;
const c = std.c;
const Machine = @This();
/// Whether this program has Pd inside.
pub const possible = @import("options").pd;
pub const block = 64;

const Class = opaque {};
const Clock = extern struct { time: f64, owner: ?*anyopaque, call: ?*const anyopaque, next: ?*Clock };
const Instance = extern struct { time: f64, clocks: ?*Clock };
const Symbol = extern struct { name: [*:0]const u8, thing: ?*Object, next: ?*Symbol };
const Object = extern struct { class: *Class };
/// Anything that lies in a patch.
const Thing = extern struct { class: *Class, next: ?*Thing };
const Atom = extern struct {
    const is_float = 1;
    const is_symbol = 2;
    type: c_int,
    word: extern union { float: f32, symbol: *Symbol, any: ?*anyopaque },
    fn number(a: *const Atom) f32 {
        return switch (a.type) {
            Atom.is_float => a.word.float,
            // Very large and very small limits are written as words.
            Atom.is_symbol => std.fmt.parseFloat(f32, std.mem.span(a.word.symbol.name)) catch 0,
            else => 0,
        };
    }
    fn text(a: *const Atom) []const u8 {
        return if (a.type == Atom.is_symbol) std.mem.span(a.word.symbol.name) else "";
    }
};
const Text = extern struct { thing: Thing, binbuf: ?*anyopaque, outlet: ?*anyopaque, inlet: ?*anyopaque, x: c_short, y: c_short, width: c_short, type: c_ushort };
/// The beginning of a patch, a subpatch or an abstraction.
const Canvas = extern struct { text: Text, list: ?*Thing };
const Gui = extern struct {
    text: Text,
    canvas: ?*anyopaque,
    draw: ?*const anyopaque,
    h: c_int,
    w: c_int,
    private: ?*anyopaque,
    ldx: c_int,
    ldy: c_int,
    font: [1000]u8,
    style: c_uint,
    size: c_int,
    init: c_uint,
    colors: [3]c_uint,
    names: [6]?*Symbol,
    places: [2]c_int,
};
const Slider = extern struct { gui: Gui, at: c_int, whole: c_int, log: c_int, steady: c_int, min: f64, max: f64, k: f64, value: f32, stands: c_int };
const Radio = extern struct { gui: Gui, on: c_int, old: c_int, change: c_int, number: c_int };
const Toggle = extern struct { gui: Gui, on: f32, nonzero: f32 };
const Number = extern struct { gui: Gui, clocks: [2]?*anyopaque, value: f32 };
const Button = extern struct { gui: Gui, flashed: c_int };
/// Many of the same patch. The first one stands for all of them.
const Clone = extern struct { text: Text, canvas: ?*Canvas, n: c_int, all: ?[*]extern struct { canvas: ?*Canvas, on: c_int } };

pub extern fn sys_get_dllextensions() [*:null]const ?[*:0]const u8;
extern fn pdinstance_new() ?*Instance;
extern fn pdinstance_free(*Instance) void;
extern fn pd_setinstance(*Instance) void;
extern fn pd_getinstance() ?*Instance;
extern var pd_maininstance: Instance;
extern fn pd_init() void;
extern fn sys_lock() void;
extern fn sys_unlock() void;
extern fn sys_setchsr(c_int, c_int, c_int) void;
extern fn sched_set_using_audio(c_int) void;
extern fn sched_tick() void;
extern fn sys_pollgui() c_int;
extern fn get_sys_soundin() [*]f32;
extern fn get_sys_soundout() [*]f32;
extern fn gensym([*:0]const u8) *Symbol;
extern fn glob_evalfile(?*anyopaque, *Symbol, *Symbol) ?*Object;
extern fn glob_addtopath(?*anyopaque, *Symbol, f32) void;
extern fn pd_free(*Object) void;
extern fn pd_new(*Class) ?*anyopaque;
extern fn pd_float(*anyopaque, f32) void;
extern fn pd_bang(*anyopaque) void;
extern fn pd_typedmess(*Object, *Symbol, c_int, [*]const Atom) void;
extern fn class_new(*Symbol, ?*const anyopaque, ?*const anyopaque, usize, c_int, c_int, ...) *Class;
extern fn class_addmethod(*Class, *const anyopaque, *Symbol, c_int, ...) void;
extern fn class_addbang(*Class, *const anyopaque) void;
extern fn class_doaddfloat(*Class, *const anyopaque) void;
extern fn class_getname(*const Class) [*:0]const u8;
extern fn inlet_new(*Text, *anyopaque, ?*Symbol, ?*Symbol) ?*anyopaque;
extern fn outlet_new(*Text, ?*Symbol) ?*anyopaque;
extern fn outlet_bang(?*anyopaque) void;
extern fn canvas_isabstraction(*const Canvas) c_int;
extern fn glist_isgraph(*const Canvas) c_int;
extern fn gobj_save(*Thing, *anyopaque) void;
extern fn pd_checkobject(*Thing) ?*Text;
extern fn obj_ninlets(*const Text) c_int;
extern fn obj_noutlets(*const Text) c_int;
extern fn obj_issignalinlet(*const Text, c_int) c_int;
extern fn obj_issignaloutlet(*const Text, c_int) c_int;
extern fn pd_symbol(*anyopaque, *Symbol) void;
extern fn atom_string(*const Atom, [*]u8, c_uint) void;
extern fn canvas_update_dsp() void;
extern fn binbuf_new() *anyopaque;
extern fn binbuf_free(*anyopaque) void;
extern fn binbuf_getnatom(*const anyopaque) c_int;
extern fn binbuf_getvec(*const anyopaque) ?[*]Atom;
extern var canvas_class: *Class;
extern var glob_pdobject: *Class;
extern var sys_printhook: ?*const fn ([*:0]const u8) callconv(.c) void;
extern var sys_printtostderr: c_int;
extern var sys_usestdpath: c_int;
extern var sys_libdir: ?*Symbol;
extern fn inmidi_noteon(c_int, c_int, c_int, c_int) void;
extern fn inmidi_controlchange(c_int, c_int, c_int, c_int) void;
extern fn inmidi_programchange(c_int, c_int, c_int) void;
extern fn inmidi_pitchbend(c_int, c_int, c_int) void;
extern fn inmidi_aftertouch(c_int, c_int, c_int) void;
extern fn inmidi_polyaftertouch(c_int, c_int, c_int, c_int) void;
extern fn inmidi_realtimein(c_int, c_int) void;
// Objects that come with Pd and that its makers wrote in C as well.
extern fn bob_tilde_setup() void;
extern fn bonk_tilde_setup() void;
extern fn choice_setup() void;
extern fn fiddle_tilde_setup() void;
extern fn loop_tilde_setup() void;
extern fn lrshift_tilde_setup() void;
extern fn pique_setup() void;
extern fn sigmund_tilde_setup() void;

/// Everything that is about all patches: which there are, and whose turn it is to open
/// or close one.
const House = struct {
    var opening: std.atomic.Mutex = .unlocked;
    var ready = false;
    /// Those that a thread of Pd may ask for.
    var lock: Atomic(bool) = .init(false);
    var all: [max]?*Machine = @splat(null);
    const max = 256;
    /// Where the patches are that come with Pd, for all of them.
    var extra: [512]u8 = undefined;
    var extra_len: usize = 0;

    fn take() void {
        while (!opening.tryLock()) std.Thread.yield() catch {};
    }
    fn give() void {
        opening.unlock();
    }
    fn hold() void {
        while (lock.swap(true, .acquire)) std.atomic.spinLoopHint();
    }
    fn let() void {
        lock.store(false, .release);
    }
    fn begin() void {
        if (ready) return;
        ready = true;
        alone = true;
        defer alone = false;
        sys_printhook = &print;
        sys_printtostderr = 0;
        sys_usestdpath = 0;
        pd_init();
        pd_setinstance(&pd_maininstance);
        sys_libdir = gensym("");
        sys_lock();
        defer sys_unlock();
        // The endings that libraries can have. Pd makes this list when the first unknown
        // object comes up, out of the memory of the patch that has it. Once that patch was
        // closed, the next unknown object read a list that was gone. So it is made here,
        // where there is no patch yet.
        _ = sys_get_dllextensions();
        for ([_]*const fn () callconv(.c) void{ bob_tilde_setup, bonk_tilde_setup, choice_setup, fiddle_tilde_setup, loop_tilde_setup, lrshift_tilde_setup, pique_setup, sigmund_tilde_setup }) |f| f();
        // What is made later under the same name is what a patch gets.
        Until.class = class_new(gensym("until"), &Until.make, null, @sizeOf(Until), 0, 0);
        class_addbang(Until.class, &Until.bang);
        class_doaddfloat(Until.class, &Until.float);
        class_addmethod(Until.class, &Until.stop, gensym("bang2"), 0);
        // One patch must not end the program, nor open others in it.
        for ([_][*:0]const u8{ "quit", "exit", "verifyquit", "init", "vis", "menunew", "open", "fast-forward", "watchdog", "ping" }) |word| class_addmethod(glob_pdobject, &ignore, gensym(word), 10, @as(c_int, 0));
        unpackExtra() catch {
            extra_len = 0;
        };
    }
    fn unpackExtra() !void {
        const made = try temporary(&extra);
        extra_len = made.len;
        inline for (extras) |name| try writeFile(made, name, @embedFile("pd-extra-" ++ name));
    }
};
const extras = [_][]const u8{ "complex-mod~.pd", "hilbert~.pd", "output~.pd", "rev1-final.pd", "rev1-stage.pd", "rev1~.pd", "rev2~.pd", "rev3~.pd" };
/// A patch that comes with Pd, for whoever only reads what a patch is made of.
pub fn extraText(name: []const u8) ?[]const u8 {
    if (!possible) return null;
    inline for (extras) |x| if (std.mem.eql(u8, x, name)) return @embedFile("pd-extra-" ++ x);
    return null;
}
fn ignore(_: ?*anyopaque, _: ?*Symbol, _: c_int, _: ?[*]const Atom) callconv(.c) void {}

/// A folder that only this user can look into.
pub fn temporary(buf: []u8) ![:0]u8 {
    if (!possible) return error.NoFolder;
    const root = if (c.getenv("TMPDIR")) |t| std.mem.trimEnd(u8, std.mem.span(t), "/") else "/tmp";
    var seed: [8]u8 = undefined;
    std.Io.Threaded.global_single_threaded.io().random(&seed);
    const path = try std.fmt.bufPrintSentinel(buf, "{s}/symbiosis-pd-{x}", .{ root, &seed }, 0);
    if (c.mkdir(path, 0o700) != 0) return error.NoFolder;
    // The system may have it somewhere else than it says.
    var real: [std.fs.max_path_bytes]u8 = undefined;
    const is = std.mem.span(c.realpath(path, &real) orelse return error.NoFolder);
    return std.fmt.bufPrintSentinel(buf, "{s}", .{is}, 0);
}
/// Puts a file there, with the folders in its name.
pub fn writeFile(folder: []const u8, name: []const u8, data: []const u8) !void {
    const io = std.Io.Threaded.global_single_threaded.io();
    var dir = try std.Io.Dir.cwd().openDir(io, folder, .{});
    defer dir.close(io);
    if (std.fs.path.dirname(name)) |inner| try dir.createDirPath(io, inner);
    try dir.writeFile(io, .{ .sub_path = name, .data = data });
}
pub fn removeFolder(path: []const u8) void {
    // Only what `temporary` has made.
    if (std.mem.find(u8, std.fs.path.basename(path), "symbiosis-pd-") != 0) return;
    std.Io.Dir.cwd().deleteTree(std.Io.Threaded.global_single_threaded.io(), path) catch {};
}

/// The object of Pd that repeats until it is told to stop. This one also stops when it
/// takes too long, for the sound of everything else waits for it.
const Until = extern struct {
    text: Text,
    runs: c_int,
    var class: *Class = undefined;
    fn make() callconv(.c) ?*anyopaque {
        const x: *Until = @ptrCast(@alignCast(pd_new(class) orelse return null));
        _ = inlet_new(&x.text, x, gensym("bang"), gensym("bang2"));
        _ = outlet_new(&x.text, gensym("bang"));
        x.runs = 0;
        return x;
    }
    fn bang(x: *Until) callconv(.c) void {
        x.repeat(std.math.maxInt(u64));
    }
    fn float(x: *Until, n: f32) callconv(.c) void {
        x.repeat(if (n >= 1) @intFromFloat(@min(n, 1e15)) else 0);
    }
    fn stop(x: *Until) callconv(.c) void {
        x.runs = 0;
    }
    fn repeat(x: *Until, times: u64) void {
        x.runs = 1;
        var left = times;
        while (x.runs != 0 and left > 0) : (left -= 1) {
            if (left & 31 == 0) if (at) |m| if (m.over()) break;
            outlet_bang(x.text.outlet);
        }
    }
};

/// The patch that this thread is in.
threadlocal var at: ?*Machine = null;
/// The same for threads that Pd has started itself.
fn whose() ?*Machine {
    if (at) |m| return m;
    const pd = pd_getinstance() orelse return null;
    House.hold();
    defer House.let();
    for (House.all) |m| if (m != null and m.?.pd == pd) return m;
    return null;
}

/// Something in the patch that a knob can turn.
pub const Knob = struct {
    kind: enum { slider, number, atom, toggle, button, radio },
    object: *Text,
    parameter: Parameter,
    /// Audio thread: what was last seen or sent.
    seen: f32 = 0,
    gone: bool = false,

    fn read(k: *const Knob) f32 {
        return switch (k.kind) {
            .slider => @as(*const Slider, @ptrCast(@alignCast(k.object))).value,
            .number => @as(*const Number, @ptrCast(@alignCast(k.object))).value,
            .toggle => if (@as(*const Toggle, @ptrCast(@alignCast(k.object))).on != 0) 1 else 0,
            .radio => @floatFromInt(@as(*const Radio, @ptrCast(@alignCast(k.object))).on),
            .atom => blk: {
                const b = k.object.binbuf orelse break :blk 0;
                if (binbuf_getnatom(b) < 1) break :blk 0;
                break :blk binbuf_getvec(b).?[0].number();
            },
            .button => k.seen,
        };
    }
    fn send(k: *Knob, v: f32) void {
        switch (k.kind) {
            .button => if (v >= 0.5 and k.seen < 0.5) pd_bang(k.object),
            .toggle => {
                const t: *const Toggle = @ptrCast(@alignCast(k.object));
                pd_float(k.object, if (v >= 0.5) (if (t.nonzero != 0) t.nonzero else 1) else 0);
            },
            .radio => pd_float(k.object, @round(v)),
            else => pd_float(k.object, v),
        }
        k.seen = v;
    }
};
pub const most = 256;
/// What the patch wrote, and whether something is wrong.
pub const Line = struct {
    pub const Kind = enum { says, wrong, wants };
    kind: Kind = .says,
    len: u8 = 0,
    bytes: [200]u8 = undefined,
    pub fn text(l: *const Line) []const u8 {
        return l.bytes[0..l.len];
    }
    pub fn of(kind: Kind, said: []const u8) Line {
        var l = Line{ .kind = kind };
        var n = @min(said.len, l.bytes.len);
        // Not in the middle of a letter.
        while (n < said.len and n > 0 and said[n] & 0xc0 == 0x80) n -= 1;
        for (l.bytes[0..n], said[0..n]) |*to, x| to.* = if (x < ' ') ' ' else x;
        l.len = @intCast(n);
        return l;
    }
};
/// A file below the folder of the patch that it has opened.
pub const Name = struct {
    len: u16,
    bytes: [510]u8,
    pub fn text(n: *const Name) []const u8 {
        return n.bytes[0..n.len];
    }
};
/// What a patch plays itself. The three bytes of a MIDI message.
pub const Hear = struct { context: *anyopaque, call: *const fn (*anyopaque, [3]u8) void };
pub const Place = struct {
    /// The folder with the patch, and its name in there.
    folder: []const u8,
    name: []const u8,
    rate: f64,
    hear: Hear,
    /// It may take its time.
    offline: bool = false,
    /// It may write files and use the network.
    free: bool = false,
};

alloc: std.mem.Allocator,
pool: Pool,
pd: *Instance,
canvas: ?*Object = null,
knobs: []Knob = &.{},
/// Pairs of channels that the patch uses, once `sounds` has said so.
ins: u8 = 1,
outs: u8 = 1,
rate: f64,
offline: bool,
hear: Hear,
/// Below here it may read. What it reads there is told through `names`.
folder: [std.fs.max_path_bytes]u8 = undefined,
folder_len: usize,
/// The user has said that it may do more.
free: Atomic(bool),
/// Somebody else than the user would have to say so.
asked: Atomic(bool) = .init(false),
lines: Ring(Line, 128) = .{},
names: Ring(Name, 128) = .{},
last: Name = .{ .len = 0, .bytes = undefined },
/// A line that is not finished.
said: [200]u8 = undefined,
said_len: usize = 0,
unknown: ?Line = null,
// Whoever is inside.
began: u64 = 0,
/// How long one block may take before what repeats without end is put off, in
/// nanoseconds. A patch that does so again and again gets less.
patience: u64 = longest,
calm: u32 = 0,
broken: bool = false,
/// Where the time of Pd is once this block is over.
end: f64 = 0,
/// Blocks in which something had to be stopped.
stopped: Atomic(u32) = .init(0),
was: struct { playing: ?bool = null, tempo: f64 = 0, clock: f64 = 0 } = .{},
/// The part of the patch that somebody looks at. It belongs to whoever is inside.
sight: struct { canvas: ?*Canvas = null, count: usize = 0, eyes: [most_eyes]Eye = undefined, serial: u32 = 0, turn: u32 = 0 } = .{},
/// Somebody wants to know what its boxes show, and what they show now.
looked: Atomic(bool) = .init(false),
showing: Ring(Shown, 256) = .{},
/// What is done to them.
deeds: Ring(Deed, 64) = .{},

const longest = 10 * std.time.ns_per_ms;
const shortest = std.time.ns_per_ms / 8;
const at_start = 2 * std.time.ns_per_s;

/// Any thread but that of the audio device.
pub fn open(alloc: std.mem.Allocator, p: *const Place) !*Machine {
    if (!possible) return error.PluginMissing;
    if (p.folder.len + 1 >= std.fs.max_path_bytes or p.folder.len + p.name.len > 900) return error.PluginMissing;
    const m = try alloc.create(Machine);
    errdefer alloc.destroy(m);
    House.take();
    defer House.give();
    House.begin();
    // What all patches share must not lie in the memory of one.
    Pool.at = null;
    m.* = .{ .alloc = alloc, .pool = undefined, .pd = undefined, .rate = p.rate, .offline = p.offline, .hear = p.hear, .folder_len = p.folder.len, .free = .init(p.free) };
    @memcpy(m.folder[0..p.folder.len], p.folder);
    try m.pool.init();
    errdefer m.pool.deinit();
    const before = at;
    at = m;
    defer at = before;
    m.began = now();
    alone = true;
    const made = pdinstance_new();
    alone = false;
    m.pd = made orelse return error.OutOfMemory;
    defer pd_setinstance(&pd_maininstance);
    House.hold();
    const slot = for (&House.all) |*x| {
        if (x.* == null) break x;
    } else {
        House.let();
        alone = true;
        defer alone = false;
        pdinstance_free(m.pd);
        return error.TooManyPatches;
    };
    slot.* = m;
    House.let();
    errdefer m.leaveHouse();
    m.enter();
    defer m.leave();
    if (House.extra_len > 0) glob_addtopath(null, try symbol(House.extra[0..House.extra_len]), 0);
    sched_set_using_audio(2);
    sys_setchsr(2 * inputs, 2, @intFromFloat(p.rate));
    m.began = now();
    m.canvas = glob_evalfile(null, try symbol(p.name), try symbol(p.folder));
    m.settle();
    if (m.canvas == null) return error.PluginMissing;
    try m.collect();
    return m;
}
fn leaveHouse(m: *Machine) void {
    House.hold();
    for (&House.all) |*x| if (x.* == m) {
        x.* = null;
    };
    House.let();
    Pool.at = null;
    alone = true;
    defer alone = false;
    pdinstance_free(m.pd);
}
/// The main sound, the side and the other inputs that a module has.
pub const inputs = 2 + @import("../common.zig").more_ins;
/// Once it is known how many sounds go in and out: it starts to play.
pub fn sounds(m: *Machine, ins: usize, outs: usize) void {
    if (!possible) unreachable;
    m.enter();
    defer m.leave();
    m.ins = @intCast(ins);
    m.outs = @intCast(outs);
    sys_setchsr(@intCast(2 * ins), @intCast(2 * outs), @intFromFloat(m.rate));
    m.message("pd", "dsp", &.{1});
}
pub fn close(m: *Machine) void {
    if (!possible) unreachable;
    House.take();
    defer House.give();
    {
        const before = at;
        at = m;
        defer at = before;
        m.began = now();
        // Closing a large patch takes a while, and the others do not wait for that.
        m.enter();
        if (m.canvas) |x| pd_free(x);
        m.canvas = null;
        m.leave();
        at = m;
        m.leaveHouse();
    }
    const alloc = m.alloc;
    alloc.free(m.knobs);
    m.pool.deinit();
    alloc.destroy(m);
}
fn symbol(text: []const u8) !*Symbol {
    var buf: [1024]u8 = undefined;
    return gensym(try std.fmt.bufPrintSentinel(&buf, "{s}", .{text}, 0));
}

/// Everything between this and `leave` happens in this patch.
pub fn enter(m: *Machine) void {
    if (!possible) unreachable;
    at = m;
    Pool.at = &m.pool;
    pd_setinstance(m.pd);
    sys_lock();
}
pub fn leave(_: *Machine) void {
    if (!possible) unreachable;
    sys_unlock();
    Pool.at = null;
    at = null;
}
fn now() u64 {
    var t: c.timespec = undefined;
    _ = c.clock_gettime(.MONOTONIC, &t);
    return @as(u64, @intCast(t.sec)) * std.time.ns_per_s + @as(u64, @intCast(t.nsec));
}
/// Whether what goes on now has taken too long.
fn over(m: *Machine) bool {
    if (!m.broken and now() - m.began > if (m.offline or m.canvas == null) at_start else m.patience) m.broken = true;
    return m.broken;
}
/// After something that could have run without an end.
fn settle(m: *Machine) void {
    if (m.broken) {
        m.broken = false;
        m.calm = 0;
        m.patience = @max(shortest, m.patience / 4);
        const n = m.stopped.fetchAdd(1, .monotonic);
        if (n % 1500 == 0) _ = m.lines.push(.of(.wrong, "Something in this patch repeats without an end. It was stopped, so that the sound can go on."));
        return;
    }
    if (m.patience == longest) return;
    m.calm += 1;
    if (m.calm < 2000) return;
    m.calm = 0;
    m.patience = @min(longest, m.patience * 4);
}
/// Pd comes by here after 5000 things that were due at the same moment. If they took too
/// long, the others are due in the next block.
fn breathe() callconv(.c) c_int {
    const m = at orelse return 0;
    if (!m.over()) return 0;
    var next = m.pd.clocks;
    while (next) |x| : (next = x.next) {
        if (x.time >= m.end) break;
        x.time = m.end;
    }
    return 0;
}
/// Audio thread, inside: one block of 64 frames. `ins` and `outs` hold as many pairs as
/// the patch wants.
pub fn tick(m: *Machine) void {
    if (!possible) unreachable;
    // A little later than Pd itself says, because it adds this up in the same way.
    m.end = m.pd.time + @as(f64, block) / m.rate * (32.0 * 441.0 * 1000.0) * (1 + 1e-6);
    if (m.free.load(.monotonic)) _ = sys_pollgui();
    sched_tick();
    m.settle();
}
/// Audio thread, inside, before the notes of a block.
pub fn start(m: *Machine) void {
    m.began = now();
}
pub fn into(m: *const Machine, pair: usize) [2]*[block]f32 {
    if (!possible) unreachable;
    std.debug.assert(pair < m.ins);
    return channels(get_sys_soundin(), pair);
}
pub fn from(m: *const Machine, pair: usize) [2]*[block]f32 {
    if (!possible) unreachable;
    std.debug.assert(pair < m.outs);
    return channels(get_sys_soundout(), pair);
}
fn channels(all: [*]f32, pair: usize) [2]*[block]f32 {
    return .{ all[2 * pair * block ..][0..block], all[(2 * pair + 1) * block ..][0..block] };
}
/// Pd adds to it.
pub fn hush(m: *const Machine) void {
    if (!possible) unreachable;
    @memset(get_sys_soundout()[0 .. @as(usize, 2) * m.outs * block], 0);
}

/// Inside: a message to everything in the patch that receives under this name.
pub fn message(_: *Machine, to: [*:0]const u8, word: [*:0]const u8, values: []const f64) void {
    const thing = gensym(to).thing orelse return;
    var atoms: [4]Atom = undefined;
    for (atoms[0..values.len], values) |*a, v| a.* = .{ .type = Atom.is_float, .word = .{ .float = @floatCast(v) } };
    pd_typedmess(thing, gensym(word), @intCast(values.len), &atoms);
}
/// Audio thread, inside: where the song is.
pub fn song(m: *Machine, playing: bool, tempo: f64, beat: f64, second: f64, jumped: bool) void {
    if (!possible) unreachable;
    const began = m.was.playing == null;
    if (began or m.was.tempo != tempo) {
        m.message("playhead", "bpm", &.{tempo});
        m.was.tempo = tempo;
    }
    if (began or m.was.playing.? != playing) {
        m.message("playhead", "playing", &.{@floatFromInt(@intFromBool(playing))});
        if (playing) inmidi_realtimein(0, if (beat < 0.02) 0xfa else 0xfb) else if (!began) inmidi_realtimein(0, 0xfc);
        m.was.clock = @ceil(beat * 24 - 1e-6);
    } else if (jumped) m.was.clock = @ceil(beat * 24 - 1e-6);
    m.was.playing = playing;
    if (!playing) {
        if (began or jumped) m.message("playhead", "position", &.{ beat, second });
        return;
    }
    m.message("playhead", "position", &.{ beat, second });
    // MIDI has 24 clocks in a quarter. Each comes with the block that it is in.
    const until = beat * 24 + 24 * tempo / 60 * block / m.rate;
    var n: usize = 0;
    while (m.was.clock < until and n < 8) : (n += 1) {
        inmidi_realtimein(0, 0xf8);
        m.was.clock += 1;
    }
}
pub fn note(_: *Machine, channel: u4, pitch: u7, velocity: u7) void {
    if (!possible) unreachable;
    inmidi_noteon(0, channel, pitch, velocity);
}
pub fn control(_: *Machine, channel: u4, number: u7, v: u7) void {
    if (!possible) unreachable;
    inmidi_controlchange(0, channel, number, v);
}
/// From -1 to 1.
pub fn bend(_: *Machine, channel: u4, v: f32) void {
    if (!possible) unreachable;
    inmidi_pitchbend(0, channel, @intFromFloat(std.math.clamp(@round(8192 + v * 8192), 0, 16383)));
}
pub fn pressure(_: *Machine, channel: u4, pitch: ?u7, v: u7) void {
    if (!possible) unreachable;
    if (pitch) |k| inmidi_polyaftertouch(0, channel, k, v) else inmidi_aftertouch(0, channel, v);
}
/// Whether something in the patch listens to notes or other messages.
pub fn listens(m: *Machine) bool {
    if (!possible) unreachable;
    m.enter();
    defer m.leave();
    for ([_][*:0]const u8{ "#notein", "#ctlin", "#bendin", "#touchin", "#polytouchin", "#midiin" }) |name| if (gensym(name).thing != null) return true;
    return false;
}
/// Inside: a knob was turned. False if the object is no longer there.
pub fn turn(m: *Machine, i: usize, v: f32) bool {
    if (!possible) unreachable;
    if (!m.alive(i)) return false;
    m.knobs[i].send(v);
    return true;
}
/// Inside: where it is, if that has changed in the patch.
pub fn moved(m: *Machine, i: usize) ?f32 {
    if (!possible) unreachable;
    if (!m.alive(i)) return null;
    const k = &m.knobs[i];
    const v = k.read();
    if (v == k.seen or !std.math.isFinite(v)) return null;
    k.seen = v;
    return v;
}
/// A patch can take its own objects away.
fn alive(m: *Machine, i: usize) bool {
    const k = &m.knobs[i];
    if (!k.gone and m.pool.gone[i].load(.monotonic)) k.gone = true;
    return !k.gone;
}

pub const most_eyes = 512;
const Eye = struct { thing: *Thing, kind: enum { none, value, atom, flash } = .none, knob: ?u16 = null, last: u64 = 0, fresh: bool = true };
/// What a box shows now: a number, a word, or that it was pressed.
pub const Shown = struct {
    serial: u32,
    box: u16,
    value: f32 = 0,
    len: u8 = 0,
    bytes: [40]u8 = undefined,
    pub fn text(x: *const Shown) []const u8 {
        return x.bytes[0..x.len];
    }
};
/// What a hand does to a box, or to a cord between two of them.
pub const Deed = struct {
    serial: u32,
    box: u16 = 0,
    what: union(enum) {
        bang,
        value: f32,
        word: struct { len: u8, bytes: [40]u8 },
        cord: struct { on: bool, from: u16, out: u16, to: u16, in: u16 },
    },
};
/// What a box really is, which only the patch that runs can tell.
pub const Seen = struct {
    ins: u8 = 0,
    outs: u8 = 0,
    /// Which of them are sounds, one bit each.
    loud_ins: u32 = 0,
    loud_outs: u32 = 0,
    /// Pd does not know such an object.
    missing: bool = false,
    /// It is this one of the knobs.
    knob: ?u16 = null,
    /// It shows something that changes.
    shows: bool = false,
};
/// Main thread: looks at the boxes of the patch, or of one inside of it, and stays there.
/// Each number of the way says which box to go into. They come in the order of the file.
pub fn look(m: *Machine, alloc: std.mem.Allocator, way: []const u16) ![]Seen {
    if (!possible) unreachable;
    m.enter();
    defer m.leave();
    m.unsee();
    const canvas = m.canvasAt(way) orelse return error.NotThere;
    var all: std.ArrayList(Seen) = .empty;
    errdefer all.deinit(alloc);
    m.sight.canvas = canvas;
    var thing = canvas.list;
    while (thing) |t| : (thing = t.next) {
        if (all.items.len == 0xffff) break;
        var s = Seen{};
        var eye = Eye{ .thing = t };
        const name = std.mem.span(class_getname(t.class));
        if (pd_checkobject(t)) |x| {
            s.ins = @intCast(std.math.clamp(obj_ninlets(x), 0, 255));
            s.outs = @intCast(std.math.clamp(obj_noutlets(x), 0, 255));
            for (0..@min(32, s.ins)) |i| if (obj_issignalinlet(x, @intCast(i)) != 0) {
                s.loud_ins |= @as(u32, 1) << @intCast(i);
            };
            for (0..@min(32, s.outs)) |i| if (obj_issignaloutlet(x, @intCast(i)) != 0) {
                s.loud_outs |= @as(u32, 1) << @intCast(i);
            };
            // A comment is of the same sort, but nobody has asked for an object there.
            s.missing = std.mem.eql(u8, name, "text") and x.type & 3 == 1;
            for (m.knobs, 0..) |*k, i| if (k.object == x and !k.gone) {
                s.knob = @intCast(i);
            };
        }
        eye.kind = if (std.mem.eql(u8, name, "gatom")) .atom else if (std.mem.eql(u8, name, "bng")) .flash else if (std.meta.stringToEnum(enum { hsl, nbx, tgl, hradio }, name) != null) .value else .none;
        s.shows = eye.kind != .none;
        const i = all.items.len;
        if (i < most_eyes) {
            eye.knob = s.knob;
            // Knobs are watched already.
            if (s.knob == null) Pool.watch(t, most + i);
            m.sight.eyes[i] = eye;
            m.sight.count = i + 1;
        }
        try all.append(alloc, s);
    }
    return all.toOwnedSlice(alloc);
}
/// Main thread: nobody looks any more.
pub fn away(m: *Machine) void {
    m.enter();
    defer m.leave();
    m.unsee();
}
fn unsee(m: *Machine) void {
    // What was asked for before is about what was in sight before.
    m.start();
    m.obey();
    for (m.sight.eyes[0..m.sight.count], 0..) |*e, i| if (e.knob == null and !m.pool.gone[most + i].load(.monotonic)) Pool.unwatch(e.thing);
    for (m.pool.gone[most..]) |*x| x.store(false, .monotonic);
    m.sight.count = 0;
    m.sight.canvas = null;
    m.sight.serial +%= 1;
    while (m.showing.pop() != null) {}
}
/// Main thread: belongs to everything that is said about the boxes that were looked at.
pub fn serial(m: *const Machine) u32 {
    return m.sight.serial;
}
fn canvasAt(m: *Machine, way: []const u16) ?*Canvas {
    var c_: *Canvas = @ptrCast(@alignCast(m.canvas orelse return null));
    for (way) |n| {
        var thing = c_.list;
        for (0..n) |_| thing = (thing orelse return null).next;
        const t = thing orelse return null;
        if (t.class == canvas_class) {
            c_ = @ptrCast(@alignCast(t));
            continue;
        }
        if (!std.mem.eql(u8, std.mem.span(class_getname(t.class)), "clone")) return null;
        const x: *const Clone = @ptrCast(@alignCast(t));
        if (x.n < 1) return null;
        c_ = (x.all orelse return null)[0].canvas orelse return null;
    }
    return c_;
}
fn eyeAt(m: *Machine, i: usize) ?*Eye {
    if (i >= m.sight.count) return null;
    const e = &m.sight.eyes[i];
    if (if (e.knob) |k| !m.alive(k) else m.pool.gone[most + i].load(.monotonic)) return null;
    return e;
}
/// Audio thread, inside, before a block: does what was asked for.
pub fn obey(m: *Machine) void {
    if (!possible) unreachable;
    while (m.deeds.pop()) |d| {
        if (d.serial != m.sight.serial) continue;
        if (d.what == .cord) {
            const x = &d.what.cord;
            const canvas = m.sight.canvas orelse continue;
            // None of the two may be gone, or others would be at their places.
            for (0..m.sight.count) |i| {
                if (m.eyeAt(i) == null) break;
            } else {
                var atoms: [4]Atom = undefined;
                for (&atoms, [_]u16{ x.from, x.out, x.to, x.in }) |*a, v| a.* = .{ .type = Atom.is_float, .word = .{ .float = @floatFromInt(v) } };
                pd_typedmess(@ptrCast(canvas), gensym(if (x.on) "connect" else "disconnect"), 4, &atoms);
                canvas_update_dsp();
            }
            continue;
        }
        const e = m.eyeAt(d.box) orelse continue;
        switch (d.what) {
            .bang => pd_bang(e.thing),
            .value => |v| pd_float(e.thing, v),
            .word => |*w| pd_symbol(e.thing, symbol(w.bytes[0..w.len]) catch continue),
            .cord => unreachable,
        }
    }
}
/// Audio thread, inside, after a block: tells what the boxes show, if it is another thing
/// than before.
pub fn show(m: *Machine) void {
    if (!possible) unreachable;
    if (!m.looked.load(.monotonic)) return;
    m.sight.turn +%= 1;
    // About sixty times a second.
    if (m.sight.turn % 12 != 0) return;
    for (0..m.sight.count) |i| {
        if (m.sight.eyes[i].kind == .none) continue;
        const e = m.eyeAt(i) orelse continue;
        var x = Shown{ .serial = m.sight.serial, .box = @intCast(i) };
        const thing: *Text = @ptrCast(@alignCast(e.thing));
        switch (e.kind) {
            .none => unreachable,
            .value => x.value = (Knob{ .kind = switch (class_getname(e.thing.class)[0]) {
                'h' => if (class_getname(e.thing.class)[1] == 's') .slider else .radio,
                'n' => .number,
                else => .toggle,
            }, .object = thing, .parameter = undefined }).read(),
            .flash => x.value = if (@as(*const Button, @ptrCast(@alignCast(thing))).flashed != 0) 1 else 0,
            .atom => {
                const b = thing.binbuf orelse continue;
                const n: usize = @intCast(binbuf_getnatom(b));
                const atoms = (binbuf_getvec(b) orelse continue)[0..n];
                if (n == 1 and atoms[0].type == Atom.is_float) x.value = atoms[0].word.float else for (atoms) |*a| {
                    var buf: [1000]u8 = undefined;
                    atom_string(a, &buf, buf.len);
                    const word = std.mem.sliceTo(&buf, 0);
                    if (x.len > 0 and x.len < x.bytes.len) {
                        x.bytes[x.len] = ' ';
                        x.len += 1;
                    }
                    const room = @min(word.len, x.bytes.len - x.len);
                    @memcpy(x.bytes[x.len..][0..room], word[0..room]);
                    x.len += @intCast(room);
                    if (x.len == x.bytes.len) break;
                }
            },
        }
        var h = std.hash.Wyhash.init(@as(u32, @bitCast(x.value)));
        h.update(x.text());
        const now_ = h.final();
        if (!e.fresh and now_ == e.last) continue;
        if (!m.showing.push(x)) return;
        e.last = now_;
        e.fresh = false;
    }
}

/// Inside, on the main thread: everything on the patch and in its subpatches that a hand
/// could move, in the order in which one reads. What has a name comes first.
fn collect(m: *Machine) !void {
    const Found = struct {
        knob: Knob,
        name: Label,
        depth: usize,
        fn before(_: void, a: @This(), b: @This()) bool {
            const x = [_]i64{ @intFromBool(a.name.len == 0), @intCast(a.depth), @divFloor(a.knob.object.y, 12), a.knob.object.x };
            const y = [_]i64{ @intFromBool(b.name.len == 0), @intCast(b.depth), @divFloor(b.knob.object.y, 12), b.knob.object.x };
            return std.mem.order(i64, &x, &y) == .lt;
        }
    };
    var all: std.ArrayList(Found) = .empty;
    defer all.deinit(m.alloc);
    const text = binbuf_new();
    defer binbuf_free(text);
    var waiting: std.ArrayList(struct { *Canvas, usize }) = .empty;
    defer waiting.deinit(m.alloc);
    try waiting.append(m.alloc, .{ @ptrCast(@alignCast(m.canvas.?)), 0 });
    var next: usize = 0;
    while (next < waiting.items.len and next < 4096) : (next += 1) {
        const canvas, const depth = waiting.items[next];
        var thing = canvas.list;
        while (thing) |t| : (thing = t.next) {
            if (t.class == canvas_class) {
                const inner: *Canvas = @ptrCast(@alignCast(t));
                // Of a patch that is used in this one, only what it shows.
                if (canvas_isabstraction(inner) == 0 or glist_isgraph(inner) != 0) try waiting.append(m.alloc, .{ inner, depth + 1 });
                continue;
            }
            const word = std.mem.span(class_getname(t.class));
            if (std.meta.stringToEnum(enum { hsl, nbx, tgl, bng, hradio, gatom }, word) == null) continue;
            const from_ = binbuf_getnatom(text);
            gobj_save(t, text);
            const n: usize = @intCast(binbuf_getnatom(text) - from_);
            const atoms = binbuf_getvec(text).?[@intCast(from_)..][0..n];
            const found = describe(atoms) orelse continue;
            try all.append(m.alloc, .{ .knob = .{ .kind = found.kind, .object = @ptrCast(@alignCast(t)), .parameter = found.parameter }, .name = found.name, .depth = depth });
        }
    }
    std.mem.sort(Found, all.items, {}, Found.before);
    m.knobs = try m.alloc.alloc(Knob, @min(most, all.items.len));
    for (m.knobs, all.items[0..m.knobs.len], 0..) |*k, *f, i| {
        k.* = f.knob;
        const plain: Label = if (f.name.len > 0) f.name else .from(switch (k.kind) {
            .slider => "Slider",
            .number, .atom => "Number",
            .toggle => "Switch",
            .button => "Button",
            .radio => "Choice",
        });
        // The same name twice gets a number, and a song finds a knob by its name.
        var number: usize = 1;
        for (all.items[0..i]) |*other| if (std.meta.eql(other.name, f.name) and (f.name.len > 0 or alike(other.knob.kind, k.kind))) {
            number += 1;
        };
        var buf: [Label.room + 16]u8 = undefined;
        k.parameter.name = if (number == 1 and f.name.len > 0) plain else .from(std.fmt.bufPrint(&buf, "{s} {d}", .{ plain.text(), number }) catch plain.text());
        k.parameter.id = std.hash.Fnv1a_32.hash(k.parameter.name.text());
        k.seen = if (k.kind == .button) 0 else k.read();
        Pool.watch(k.object, i);
    }
}
fn alike(a: anytype, b: @TypeOf(a)) bool {
    return a == b or (a == .number or a == .atom) and (b == .number or b == .atom);
}
const Described = struct { kind: @FieldType(Knob, "kind"), parameter: Parameter, name: Label };
/// What an object writes into a file says what it is. Null for what has no ends.
fn describe(a: []const Atom) ?Described {
    if (a.len < 6) return null;
    var d = Described{ .kind = .slider, .parameter = .{ .id = 0 }, .name = .{} };
    const p = &d.parameter;
    if (std.mem.eql(u8, a[1].text(), "floatatom")) {
        // #X floatatom x y width low high place label receive send size
        if (a.len < 11) return null;
        d.kind = .atom;
        p.min = a[5].number();
        p.max = a[6].number();
        d.name = nameOf(&.{ a[8].text(), a[9].text(), a[10].text() });
    } else {
        const word = std.meta.stringToEnum(enum { hsl, vsl, nbx, tgl, bng, hradio, vradio }, a[4].text()) orelse return null;
        // Where the names are: send, receive and label.
        const names: usize = switch (word) {
            .hsl, .vsl, .nbx => 11,
            .tgl => 7,
            .bng => 9,
            .hradio, .vradio => 9,
        };
        if (a.len < names + 3) return null;
        d.name = nameOf(&.{ a[names + 2].text(), a[names + 1].text(), a[names].text() });
        switch (word) {
            .hsl, .vsl, .nbx => {
                d.kind = if (word == .nbx) .number else .slider;
                p.min = a[7].number();
                p.max = a[8].number();
                p.log = a[9].number() != 0 and p.min > 0 and p.max > 0;
            },
            .tgl, .bng => {
                d.kind = if (word == .tgl) .toggle else .button;
                p.steps = 1;
            },
            .hradio, .vradio => {
                d.kind = .radio;
                p.max = a[8].number() - 1;
                p.steps = @intFromFloat(std.math.clamp(p.max, 0, 4096));
            },
        }
    }
    // Without ends a knob would not know where to go.
    if (p.min == p.max or !(@abs(p.min) < 1e9 and @abs(p.max) < 1e9)) return null;
    return d;
}
/// The first that says something, in the way that one would write it.
fn nameOf(all: []const []const u8) Label {
    for (all) |whole| {
        var s = whole;
        for ([_][]const u8{ "\\$0", "$0", "#0" }) |local| if (std.mem.startsWith(u8, s, local)) {
            s = s[local.len..];
        };
        s = std.mem.trim(u8, s, "-_ ");
        if (s.len == 0 or std.mem.eql(u8, s, "empty")) continue;
        var buf: [Label.room]u8 = undefined;
        var n: usize = 0;
        for (s) |x| {
            if (x == '\\') continue;
            if (n == buf.len) break;
            buf[n] = if (x == '_') ' ' else x;
            n += 1;
        }
        return .from(buf[0..n]);
    }
    return .{};
}

fn print(text: [*:0]const u8) callconv(.c) void {
    const m = at orelse return;
    for (std.mem.span(text)) |x| {
        if (x == '\n') {
            const line = m.said[0..m.said_len];
            const wrong = std.mem.startsWith(u8, line, "error: ");
            const own = std.mem.trim(u8, if (wrong) line[7..] else line, " ");
            m.write(wrong, own);
            m.said_len = 0;
        } else if (m.said_len < m.said.len) {
            m.said[m.said_len] = x;
            m.said_len += 1;
        }
    }
}

/// One line of Pd. What it says about an object that it does not know comes in two.
fn write(m: *Machine, wrong: bool, line: []const u8) void {
    if (line.len == 0) return;
    const head = "verbose(0): ";
    if (std.mem.startsWith(u8, line, head)) {
        m.unknown = .of(.says, line[head.len..]);
        return;
    }
    if (m.unknown) |x| {
        m.unknown = null;
        if (std.mem.eql(u8, line, "... couldn't create")) {
            var buf: [240]u8 = undefined;
            _ = m.lines.push(.of(.wrong, std.fmt.bufPrint(&buf, "There is no {s} here. Externals of Pd cannot be loaded.", .{x.text()}) catch line));
            return;
        }
        _ = m.lines.push(x);
    }
    _ = m.lines.push(.of(if (wrong) .wrong else .says, line));
}

// What all patches share. Pd was made for one at a time, so a few things would end up in
// the memory of one of them although the others need them longer.
extern "c" fn pthread_rwlock_rdlock(*anyopaque) c_int;
extern "c" fn pthread_rwlock_tryrdlock(*anyopaque) c_int;
extern "c" fn pthread_rwlock_wrlock(*anyopaque) c_int;
extern "c" fn pthread_rwlock_unlock(*anyopaque) c_int;
/// Set while a patch comes or goes, which nobody may see from inside another one.
threadlocal var alone: bool = false;
/// This thread makes an object that Pd does not know yet.
threadlocal var looks_up: bool = false;
var looking: Atomic(bool) = .init(false);
var tables: ?*anyopaque = null;
fn shareTables(lock: *anyopaque) callconv(.c) c_int {
    return pthread_rwlock_rdlock(lock);
}
fn tryTables(lock: *anyopaque) callconv(.c) c_int {
    return pthread_rwlock_tryrdlock(lock);
}
/// Pd would keep everybody out for as long as it loads a patch that is used in another.
/// It is enough if nobody else does the same.
fn ownTables(lock: *anyopaque) callconv(.c) c_int {
    tables = lock;
    if (alone) return pthread_rwlock_wrlock(lock);
    while (looking.swap(true, .acquire)) std.Thread.yield() catch {};
    looks_up = true;
    return pthread_rwlock_rdlock(lock);
}
fn leaveTables(lock: *anyopaque) callconv(.c) c_int {
    if (looks_up) {
        looks_up = false;
        looking.store(false, .release);
    }
    return pthread_rwlock_unlock(lock);
}
/// Only then does it change what the others look at.
fn newClass(name: *Symbol, make: ?*const anyopaque, free_: ?*const anyopaque, size: usize, flags: c_int, takes: c_int) callconv(.c) *Class {
    const lock = tables.?;
    _ = pthread_rwlock_unlock(lock);
    _ = pthread_rwlock_wrlock(lock);
    const own = Pool.at;
    Pool.at = null;
    defer {
        Pool.at = own;
        _ = pthread_rwlock_unlock(lock);
        _ = pthread_rwlock_rdlock(lock);
    }
    return class_new(name, make, free_, size, flags, takes, @as(c_int, 0));
}
/// A name for as long as the program runs.
fn lastingName(text: [*:0]const u8) callconv(.c) *Symbol {
    const State = struct {
        var lock: Atomic(bool) = .init(false);
    };
    while (State.lock.swap(true, .acquire)) std.atomic.spinLoopHint();
    defer State.lock.store(false, .release);
    const own = Pool.at;
    const pd = pd_getinstance();
    Pool.at = null;
    pd_setinstance(&pd_maininstance);
    defer {
        Pool.at = own;
        if (pd) |x| pd_setinstance(x);
    }
    return gensym(text);
}
fn lasting(n: usize) callconv(.c) ?*anyopaque {
    const own = Pool.at;
    Pool.at = null;
    defer Pool.at = own;
    return Pool.get(n);
}

// What Pd asks the computer for.
/// Where a path leads, without `.` and `..`. One from nowhere begins at the folder.
fn straight(folder: []const u8, path: []const u8, buf: *[std.fs.max_path_bytes]u8) ?[:0]const u8 {
    if (path.len == 0) return null;
    var n: usize = 0;
    if (path[0] != '/') {
        @memcpy(buf[0..folder.len], folder);
        n = folder.len;
    }
    if (n + path.len + 2 > buf.len) return null;
    var parts = std.mem.tokenizeScalar(u8, path, '/');
    while (parts.next()) |x| {
        if (std.mem.eql(u8, x, ".")) continue;
        if (std.mem.eql(u8, x, "..")) {
            n = std.mem.findScalarLast(u8, buf[0..n], '/') orelse return null;
            continue;
        }
        buf[n] = '/';
        @memcpy(buf[n + 1 ..][0..x.len], x);
        n += 1 + x.len;
    }
    if (n == 0) return null;
    buf[n] = 0;
    return buf[0..n :0];
}
fn below(path: []const u8, folder: []const u8) ?[]const u8 {
    if (folder.len == 0 or path.len <= folder.len + 1 or path[folder.len] != '/' or !std.mem.startsWith(u8, path, folder)) return null;
    return path[folder.len + 1 ..];
}
fn refuse(e: c.E) void {
    c._errno().* = @backingInt(e);
}
fn may(m: *Machine, what: []const u8, whole: []const u8) bool {
    if (m.free.load(.monotonic)) return true;
    m.asked.store(true, .release);
    var buf: [200]u8 = undefined;
    // Its own folder needs no name, and it may only be there for as long as it plays.
    const path = below(whole, m.folder[0..m.folder_len]) orelse whole;
    const shown = path[path.len - @min(path.len, 120) ..];
    _ = m.lines.push(.of(.wants, std.fmt.bufPrint(&buf, "{s}{s}{s}", .{ what, if (shown.len < path.len) " …" else if (path.len > 0) " " else "", shown }) catch what));
    return false;
}
/// The path if the patch may open it.
fn gate(path: [*:0]const u8, writes: bool, buf: *[std.fs.max_path_bytes]u8) ?[:0]const u8 {
    const m = whose() orelse {
        refuse(.ACCES);
        return null;
    };
    const to = straight(m.folder[0..m.folder_len], std.mem.span(path), buf) orelse {
        refuse(.NOENT);
        return null;
    };
    if (!writes) {
        if (below(to, m.folder[0..m.folder_len])) |name| {
            m.tell(name, to);
            return to;
        }
        if (below(to, House.extra[0..House.extra_len]) != null) return to;
        // Pd looks for objects in many places. Only what is there is worth a question.
        if (c.access(to, 0) != 0) {
            refuse(.NOENT);
            return null;
        }
    }
    if (m.may(if (writes) "It wants to write" else "It wants to read", to)) return to;
    refuse(.ACCES);
    return null;
}
/// What the song has to keep.
fn tell(m: *Machine, name: []const u8, path: [:0]const u8) void {
    if (name.len > m.last.bytes.len or std.mem.eql(u8, name, m.last.text()) or c.access(path, 0) != 0) return;
    m.last.len = @intCast(name.len);
    @memcpy(m.last.bytes[0..name.len], name);
    _ = m.names.push(m.last);
}
fn doOpen(path: [*:0]const u8, flags: c_int) callconv(.c) c_int {
    var buf: [std.fs.max_path_bytes]u8 = undefined;
    const how: c.O = @bitCast(@as(u32, @bitCast(flags)));
    const to = gate(path, how.ACCMODE != .RDONLY or how.CREAT or how.TRUNC, &buf) orelse return -1;
    return c.open(to, how, @as(c_uint, 0o644));
}
fn doFopen(path: [*:0]const u8, mode: [*:0]const u8) callconv(.c) ?*anyopaque {
    var buf: [std.fs.max_path_bytes]u8 = undefined;
    const to = gate(path, mode[0] != 'r' or std.mem.findScalar(u8, std.mem.span(mode), '+') != null, &buf) orelse return null;
    return fopen(to, mode);
}
extern "c" fn fopen([*:0]const u8, [*:0]const u8) ?*anyopaque;
extern "c" fn remove([*:0]const u8) c_int;
fn doMkdir(path: [*:0]const u8, mode: c.mode_t) callconv(.c) c_int {
    var buf: [std.fs.max_path_bytes]u8 = undefined;
    return c.mkdir(gate(path, true, &buf) orelse return -1, mode);
}
fn doRemove(path: [*:0]const u8) callconv(.c) c_int {
    var buf: [std.fs.max_path_bytes]u8 = undefined;
    return remove(gate(path, true, &buf) orelse return -1);
}
fn doRename(path: [*:0]const u8, to: [*:0]const u8) callconv(.c) c_int {
    var a: [std.fs.max_path_bytes]u8 = undefined;
    var b: [std.fs.max_path_bytes]u8 = undefined;
    const x = gate(path, true, &a) orelse return -1;
    return c.rename(x, gate(to, true, &b) orelse return -1);
}
fn doSocket(domain: c_uint, kind: c_uint, protocol: c_uint) callconv(.c) c_int {
    const m = whose();
    if (m != null and m.?.may("It wants to use the network", "")) return c.socket(domain, kind, protocol);
    refuse(.ACCES);
    return -1;
}
/// These would be about the whole program.
fn never() callconv(.c) c_int {
    refuse(.ACCES);
    return -1;
}

fn outNote(_: c_int, channel: c_int, pitch: c_int, velocity: c_int) callconv(.c) void {
    out(0x90, channel, pitch, velocity);
}
fn outControl(_: c_int, channel: c_int, number: c_int, v: c_int) callconv(.c) void {
    out(0xb0, channel, number, v);
}
fn outProgram(_: c_int, channel: c_int, v: c_int) callconv(.c) void {
    out(0xc0, channel, v, 0);
}
fn outBend(_: c_int, channel: c_int, v: c_int) callconv(.c) void {
    const x = std.math.clamp(v, 0, 16383);
    out(0xe0, channel, x & 127, x >> 7);
}
fn outTouch(_: c_int, channel: c_int, v: c_int) callconv(.c) void {
    out(0xd0, channel, v, 0);
}
fn outPolyTouch(_: c_int, channel: c_int, pitch: c_int, v: c_int) callconv(.c) void {
    out(0xa0, channel, pitch, v);
}
fn out(kind: u8, channel: c_int, a: c_int, b: c_int) void {
    const m = at orelse return;
    m.hear.call(m.hear.context, .{ kind | @as(u8, @intCast(channel & 15)), @intCast(std.math.clamp(a, 0, 127)), @intCast(std.math.clamp(b, 0, 127)) });
}
fn nothing() callconv(.c) void {}
fn yes() callconv(.c) c_int {
    return 1;
}
fn noDevices(ins: *c_int, _: ?*c_int, outs: *c_int, _: ?*c_int) callconv(.c) void {
    ins.* = 0;
    outs.* = 0;
}
fn noApis(buf: [*]u8) callconv(.c) void {
    buf[0..3].* = "{}\x00".*;
}
fn copy(from_: ?*const anyopaque, n: usize) callconv(.c) ?*anyopaque {
    const to = Pool.get(n) orelse return null;
    if (n > 0) @memcpy(@as([*]u8, @ptrCast(to))[0..n], @as([*]const u8, @ptrCast(from_.?))[0..n]);
    return to;
}
fn get(n: usize) callconv(.c) ?*anyopaque {
    return Pool.get(n);
}
fn resize(old: ?*anyopaque, _: usize, n: usize) callconv(.c) ?*anyopaque {
    return Pool.resize(old, n);
}
fn drop(old: ?*anyopaque, _: usize) callconv(.c) void {
    Pool.drop(old);
}
var midi_api: c_int = 0;

comptime {
    if (possible) {
        for (.{
            .{ "getbytes", &get },
            .{ "getzbytes", &get },
            .{ "copybytes", &copy },
            .{ "resizebytes", &resize },
            .{ "freebytes", &drop },
            .{ "symbiosis_pd_breathe", &breathe },
            .{ "symbiosis_pd_rdlock", &shareTables },
            .{ "symbiosis_pd_tryrdlock", &tryTables },
            .{ "symbiosis_pd_wrlock", &ownTables },
            .{ "symbiosis_pd_unlock", &leaveTables },
            .{ "symbiosis_pd_class_new", &newClass },
            .{ "symbiosis_pd_gensym", &lastingName },
            .{ "symbiosis_pd_getbytes", &lasting },
            .{ "symbiosis_pd_open", &doOpen },
            .{ "symbiosis_pd_fopen", &doFopen },
            .{ "symbiosis_pd_mkdir", &doMkdir },
            .{ "symbiosis_pd_remove", &doRemove },
            .{ "symbiosis_pd_rename", &doRename },
            .{ "symbiosis_pd_socket", &doSocket },
            .{ "symbiosis_pd_chdir", &never },
            .{ "symbiosis_pd_fork", &never },
            .{ "symbiosis_pd_execl", &never },
            .{ "outmidi_noteon", &outNote },
            .{ "outmidi_controlchange", &outControl },
            .{ "outmidi_programchange", &outProgram },
            .{ "outmidi_pitchbend", &outBend },
            .{ "outmidi_aftertouch", &outTouch },
            .{ "outmidi_polyaftertouch", &outPolyTouch },
            .{ "sys_get_midi_params", &noDevices },
            .{ "sys_get_midi_apis", &noApis },
            .{ "sys_oktoloadfiles", &yes },
            .{ "sys_mididevnametonumber", &yes },
        }) |x| @export(x[1], .{ .name = x[0] });
        // Pd would talk to MIDI devices here, or keep what somebody has set.
        for (.{ "outmidi_byte", "sys_listmididevs", "sys_open_midi", "sys_close_midi", "sys_reopen_midi", "sys_initmidiqueue", "sys_pollmidiqueue", "sys_setmiditimediff", "glob_midi_setapi", "glob_midi_properties", "glob_midi_dialog", "glob_rescanmidi", "sys_mididevnumbertoname", "sys_set_midi_api", "sys_gui_midipreferences", "glob_loadpreferences", "glob_savepreferences", "glob_forgetpreferences", "sys_loadpreferences", "sys_savepreferences" }) |name| @export(&nothing, .{ .name = name });
        @export(&midi_api, .{ .name = "sys_midiapi" });
    }
}
