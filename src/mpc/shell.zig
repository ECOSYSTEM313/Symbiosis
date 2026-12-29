//! One plug-in as an MPC sees it. What makes the sound is a `Device`, and this translates
//! between the two. The screen of the MPC changes knobs, saves and loads while the audio
//! thread plays, so everything they share is one value at a time.
//!
//! The first setting is always the level. An MPC pushes setting 0 to one of its ends and
//! back each time it begins to play, and of all settings the level bears that best: it
//! glides, and has the old value again long before it gets anywhere.
const std = @import("std");
const abi = @import("abi.zig");
const Calm = @import("../rack/calm.zig");
const Atomic = std.atomic.Value;
const op = abi.op;

/// Where the song of the MPC is as a buffer begins. The place is in beats.
pub const Song = struct { playing: bool = false, beat: f64 = 0, tempo: f64 = 120 };
/// What a device has to have:
///   about: struct { word, name, id, instrument }
///   create(alloc, rate) !*Device, destroy(), prepare(rate) !void
///   count() usize, name(k), share(k), set(k, share), say(k, share, *[24]u8), moves(k)
///   late() u32, message(frame, [3]u8), run(Song, in, out)
///   save(*Writer) !void, load(text) !void, tend()
pub const maker = "Symbiosis";
/// 0.1.0 as VST writes it.
pub const version = 100;
const head = "Symbiosis MPC 1\n";

/// The level, in decibels. At the very bottom it is silent.
const lowest = -60;
const highest = 12;
pub const whole: f32 = -lowest / @as(f32, highest - lowest);
pub fn gainAt(share: f32) f32 {
    if (share <= 0) return 0;
    if (@abs(share - whole) < 1e-4) return 1;
    return @exp((lowest + @min(share, 1) * (highest - lowest)) * (std.math.ln10 / 20.0));
}
/// So many frames share one step of the level.
const piece = 32;

pub fn Shell(comptime Device: type) type {
    return struct {
        const Self = @This();
        effect: abi.Effect,
        host: ?*const abi.Ask,
        alloc: std.mem.Allocator,
        device: *Device,
        rate: f64 = 44100,
        level: Atomic(f32) = .init(whole),
        /// What the host was given the last time it saved. It reads that after the call.
        saved: []u8 = &.{},
        // Audio thread.
        gain: f32 = -1,

        pub fn create(alloc: std.mem.Allocator, host: ?*const abi.Ask) !*abi.Effect {
            const s = try alloc.create(Self);
            errdefer alloc.destroy(s);
            const device = try Device.create(alloc, 44100);
            const about = Device.about;
            s.* = .{
                .host = host,
                .alloc = alloc,
                .device = device,
                .effect = .{
                    .ask = ask,
                    .set = set,
                    .get = get,
                    .process = process,
                    .programs = 1,
                    .params = @intCast(device.count() + 1),
                    .inputs = if (about.instrument) 0 else 2,
                    .outputs = 2,
                    .flags = abi.Flags.replaces | abi.Flags.chunks | if (about.instrument) abi.Flags.synth else 0,
                    .late = @intCast(device.late()),
                    .object = s,
                    .id = @bitCast(std.mem.readInt(u32, &about.id, .big)),
                    .version = version,
                },
            };
            return &s.effect;
        }
        fn of(e: ?*abi.Effect) ?*Self {
            return @ptrCast(@alignCast((e orelse return null).object orelse return null));
        }
        fn destroy(s: *Self) void {
            const alloc = s.alloc;
            s.effect.object = null;
            s.device.destroy();
            alloc.free(s.saved);
            alloc.destroy(s);
        }

        pub fn share(s: *const Self, k: usize) f32 {
            if (k == 0) return s.level.load(.monotonic);
            return if (k <= s.device.count()) s.device.share(k - 1) else 0;
        }
        pub fn say(s: *Self, k: usize, x: f32, buf: *[24]u8) []const u8 {
            if (k > 0) return s.device.say(k - 1, x, buf);
            const gain = gainAt(x);
            if (gain == 0) return "-inf dB";
            const db = 20 * std.math.log10(gain);
            return std.fmt.bufPrint(buf, "{d:.1} dB", .{if (@abs(db) < 0.05) 0 else db}) catch "";
        }
        fn set(e: ?*abi.Effect, index: i32, x: f32) callconv(.c) void {
            const s = of(e) orelse return;
            if (index < 0 or index > s.device.count() or !std.math.isFinite(x)) return;
            const v = std.math.clamp(x, 0, 1);
            if (index == 0) return s.level.store(v, .monotonic);
            s.device.set(@intCast(index - 1), v);
            if (!s.device.moves(@intCast(index - 1))) s.effect.late = @intCast(s.device.late());
        }
        fn get(e: ?*abi.Effect, index: i32) callconv(.c) f32 {
            const s = of(e) orelse return 0;
            return if (index < 0) 0 else s.share(@intCast(index));
        }

        fn write(s: *Self) !void {
            var out: std.Io.Writer.Allocating = .init(s.alloc);
            errdefer out.deinit();
            try out.writer.print("{s}{s}\n{d}\n", .{ head, Device.about.word, s.level.load(.monotonic) });
            try s.device.save(&out.writer);
            const text = try out.toOwnedSlice();
            s.alloc.free(s.saved);
            s.saved = text;
        }
        fn read(s: *Self, text: []const u8) !void {
            const rest = std.mem.cutPrefix(u8, text, head) orelse return error.NotOurs;
            var lines = std.mem.splitScalar(u8, rest, '\n');
            if (!std.mem.eql(u8, lines.first(), Device.about.word)) return error.NotOurs;
            const level = try std.fmt.parseFloat(f32, lines.next() orelse return error.NotOurs);
            if (!(level >= 0 and level <= 1)) return error.NotOurs;
            try s.device.load(lines.rest());
            s.level.store(level, .monotonic);
            s.effect.late = @intCast(s.device.late());
        }

        fn ask(e: ?*abi.Effect, what: i32, index: i32, value: isize, ptr: ?*anyopaque, x: f32) callconv(.c) isize {
            const s = of(e) orelse return 0;
            const k: ?usize = if (index >= 0 and index < s.effect.params) @intCast(index) else null;
            var buf: [24]u8 = undefined;
            switch (what) {
                op.close => s.destroy(),
                op.set_rate => {
                    if (!(x >= 8000 and x <= 384000)) return 0;
                    s.device.prepare(x) catch return 0;
                    s.rate = x;
                    s.effect.late = @intCast(s.device.late());
                },
                op.resumes => {
                    s.gain = -1;
                    s.device.tend();
                    s.effect.late = @intCast(s.device.late());
                },
                op.program_name => put(ptr, "Start", 24),
                op.program_name_at => {
                    if (index != 0) return 0;
                    put(ptr, "Start", 24);
                    return 1;
                },
                op.param_label => put(ptr, "", 24),
                op.param_name => put(ptr, if (k) |i| if (i == 0) "LEVEL" else s.device.name(i - 1) else "", 63),
                op.param_text => {
                    s.device.tend();
                    put(ptr, if (k) |i| s.say(i, s.share(i), &buf) else "", 24);
                },
                op.automatable => return @intFromBool(if (k) |i| i == 0 or s.device.moves(i - 1) else false),
                op.get_chunk => {
                    const to: *?[*]u8 = @ptrCast(@alignCast(ptr orelse return 0));
                    s.device.tend();
                    s.write() catch return 0;
                    to.* = s.saved.ptr;
                    return @intCast(s.saved.len);
                },
                op.set_chunk => {
                    const from: [*]const u8 = @ptrCast(ptr orelse return 0);
                    if (value <= 0) return 0;
                    s.read(from[0..@intCast(value)]) catch return 0;
                    return 1;
                },
                op.events => {
                    if (!Device.about.instrument) return 0;
                    const all: *const abi.Events = @ptrCast(@alignCast(ptr orelse return 0));
                    const list: [*]const ?*const abi.Event = &all.list;
                    for (list[0..@intCast(@max(0, all.count))]) |event| {
                        const v = event orelse continue;
                        if (v.type == 1) s.device.message(@intCast(@max(0, v.frame)), v.data[0..3].*);
                    }
                    return 1;
                },
                op.input_pin, op.output_pin => {
                    const many = if (what == op.input_pin) s.effect.inputs else s.effect.outputs;
                    if (index < 0 or index >= many) return 0;
                    const pin: *abi.Pin = @ptrCast(@alignCast(ptr orelse return 0));
                    pin.* = .{ .flags = if (index == 0) 3 else 1 };
                    const side = if (index == 0) "Left" else "Right";
                    @memcpy(pin.label[0..side.len], side);
                    pin.short[0] = side[0];
                    return 1;
                },
                op.category => return if (Device.about.instrument) 2 else 1,
                op.name, op.product => {
                    put(ptr, Device.about.name, 32);
                    return 1;
                },
                op.maker => {
                    put(ptr, maker, 64);
                    return 1;
                },
                op.its_version => return version,
                op.can => {
                    const word = std.mem.span(@as([*:0]const u8, @ptrCast(ptr orelse return 0)));
                    for ([_][]const u8{ "receiveVstEvents", "receiveVstMidiEvent" }) |w| if (std.mem.eql(u8, word, w)) return if (Device.about.instrument) 1 else -1;
                    if (std.mem.eql(u8, word, "receiveVstTimeInfo")) return 1;
                    // The MPC does that better, since it knows the sound that went in.
                    for ([_][]const u8{ "bypass", "offline", "sendVstEvents", "sendVstMidiEvent" }) |w| if (std.mem.eql(u8, word, w)) return -1;
                },
                // Echoes and long notes may go on for a while.
                op.tail => return @trunc(s.rate * 20),
                op.interface => return abi.version,
                op.precision => return @intFromBool(value == 0),
                op.midi_inputs => return if (Device.about.instrument) 16 else 0,
                else => {},
            }
            return 0;
        }
        fn put(to: ?*anyopaque, text: []const u8, most: usize) void {
            const p: [*]u8 = @ptrCast(to orelse return);
            const n = @min(text.len, most);
            @memcpy(p[0..n], text[0..n]);
            p[n] = 0;
        }

        fn song(s: *Self) Song {
            const h = s.host orelse return .{};
            const at = h(&s.effect, abi.host.time, 0, abi.Time.has_beat | abi.Time.has_tempo, null, 0);
            if (at == 0) return .{};
            const t: *const abi.Time = @ptrFromInt(@as(usize, @bitCast(at)));
            return .{
                .playing = t.flags & abi.Time.playing != 0,
                .beat = if (t.flags & abi.Time.has_beat != 0 and std.math.isFinite(t.beat)) t.beat else 0,
                .tempo = if (t.flags & abi.Time.has_tempo != 0 and t.tempo >= 1 and t.tempo <= 1000) t.tempo else 120,
            };
        }
        /// What goes in and what comes out may lie in the same place.
        fn process(e: ?*abi.Effect, ins: ?[*]const ?[*]f32, outs: ?[*]const ?[*]f32, count: i32) callconv(.c) void {
            const s = of(e) orelse return;
            const to = outs orelse return;
            if (count <= 0) return;
            const n: usize = @intCast(count);
            const left = to[0] orelse return;
            const right = to[1] orelse left;
            const calm = Calm.hold();
            defer calm.drop();
            const from: [2]?[*]const f32 = if (Device.about.instrument) .{ null, null } else if (ins) |x| .{ x[0], x[1] orelse x[0] } else .{ null, null };
            s.device.run(s.song(), n, from, .{ left, right });
            const target = gainAt(s.level.load(.monotonic));
            if (s.gain < 0) s.gain = target;
            if (s.gain == 1 and target == 1) return;
            var at: usize = 0;
            while (at < n) {
                const m = @min(piece, n - at);
                // Eight milliseconds to get most of the way.
                const reach = 1 - @exp(-@as(f32, @floatFromInt(m)) / @as(f32, @floatCast(s.rate * 0.008)));
                const next = if (@abs(target - s.gain) < 1e-4) target else s.gain + (target - s.gain) * reach;
                const step = (next - s.gain) / @as(f32, @floatFromInt(m));
                for (left[at..][0..m], 0..) |*y, i| y.* *= s.gain + step * @as(f32, @floatFromInt(i + 1));
                if (left != right) for (right[at..][0..m], 0..) |*y, i| {
                    y.* *= s.gain + step * @as(f32, @floatFromInt(i + 1));
                };
                s.gain = next;
                at += m;
            }
        }
    };
}
