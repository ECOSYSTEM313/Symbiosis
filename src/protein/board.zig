//! Export the Lab compiler's resolved register program, including prev() cells
//! and stable knob assignments. The board tools never parse a second dialect.
const std = @import("std");
const Program = @import("code.zig");
const library = @import("library.zig");

pub fn main(init: std.process.Init) !void {
    const a = init.arena.allocator();
    const args = try init.minimal.args.toSlice(a);
    var buffer: [4096]u8 = undefined;
    var out = std.Io.File.stdout().writerStreaming(init.io, &buffer);
    const w = &out.interface;
    if (args.len == 1) {
        try std.json.Stringify.value(&library.all, .{}, w);
    } else for (args[1..]) |path| {
        const text = try std.Io.Dir.cwd().readFileAlloc(init.io, path, a, .limited(Program.most_text + 1));
        var fault: Program.Fault = .{};
        var p = Program.compile(a, text, &fault) catch |err| switch (err) {
            error.OutOfMemory => return err,
            error.Fault => {
                try std.json.Stringify.value(.{ .fault = fault.text(), .line = fault.line, .column = fault.column }, .{}, w);
                try w.writeByte('\n');
                continue;
            },
        };
        defer p.deinit();
        const Knob = struct { name: []const u8, low: f32, high: f32, start: f32, way: Program.Way, share: f32, reg: u16 };
        var controls: [Program.most_knobs]Knob = undefined;
        for (p.order[0..p.many], 0..) |slot, i| {
            const k = &p.knobs[slot];
            controls[i] = .{ .name = k.name.text(), .low = k.low, .high = k.high, .start = k.start, .way = k.way, .share = k.shareOf(k.start), .reg = Program.firstKnob(p.sort) + slot };
        }
        try std.json.Stringify.value(.{
            .title = p.title.text(),
            .sort = p.sort,
            .inputs = p.sort.inputs(),
            .controls = controls[0..p.many],
            .steps = p.steps,
            .constants = p.numbers,
            .out = p.out,
            .cells = p.cells,
        }, .{}, w);
        try w.writeByte('\n');
    }
    try w.flush();
}
