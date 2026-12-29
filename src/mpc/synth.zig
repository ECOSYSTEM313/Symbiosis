//! An instrument of Symbiosis: a song with one track, on which it stands, as the plug-ins
//! for other programs have it. See `plug/core.zig`.
const std = @import("std");
const Core = @import("../plug/core.zig");
const Shelf = @import("../plug/shelf.zig");
const List = @import("list.zig");
const Song = @import("shell.zig").Song;

pub fn Synth(comptime word: []const u8) type {
    return struct {
        const Self = @This();
        pub const about = List.aboutOf(word);
        alloc: std.mem.Allocator,
        core: *Core,

        pub fn create(alloc: std.mem.Allocator, rate: f64) !*Self {
            const s = try alloc.create(Self);
            errdefer alloc.destroy(s);
            s.* = .{ .alloc = alloc, .core = try .create(alloc, Shelf.byWord(word).?, rate) };
            // An MPC tells of each turn of a knob once, on whatever thread it is on.
            s.core.trusts = true;
            return s;
        }
        pub fn destroy(s: *Self) void {
            s.core.destroy();
            s.alloc.destroy(s);
        }
        pub fn prepare(s: *Self, rate: f64) !void {
            try s.core.prepare(rate);
        }
        pub fn count(s: *const Self) usize {
            return s.core.params.len;
        }
        pub fn name(s: *const Self, k: usize) []const u8 {
            return s.core.params[k].name.text();
        }
        pub fn share(s: *const Self, k: usize) f32 {
            return s.core.shareOf(k);
        }
        pub fn set(s: *Self, k: usize, x: f32) void {
            s.core.ask(k, x);
        }
        pub fn say(s: *const Self, k: usize, x: f32, buf: *[24]u8) []const u8 {
            return s.core.say(k, x, buf[0..16]);
        }
        pub fn moves(s: *const Self, k: usize) bool {
            return !s.core.params[k].about.fixed;
        }
        pub fn late(s: *const Self) u32 {
            return s.core.behind();
        }
        pub fn message(s: *Self, frame: usize, data: [3]u8) void {
            s.core.message(frame, data);
        }
        /// The screen thread comes by again and again.
        pub fn tend(s: *Self) void {
            s.core.seize();
            defer s.core.free();
            s.core.pulse(false);
        }
        pub fn save(s: *Self, out: *std.Io.Writer) !void {
            s.tend();
            const text = try s.core.save(s.alloc);
            defer s.alloc.free(text);
            try out.writeAll(text);
        }
        pub fn load(s: *Self, text: []const u8) !void {
            try s.core.load(text);
        }
        pub fn run(s: *Self, song: Song, frames: usize, _: [2]?[*]const f32, out: [2][*]f32) void {
            s.core.run(frames, .{ .playing = song.playing, .beat = song.beat, .tempo = song.tempo }, &.{}, &.{ out[0], out[1] });
        }
    };
}
