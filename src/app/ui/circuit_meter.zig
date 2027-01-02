//! Studio's offline circuit test page. Only a confirmed run can touch audio.
//! The graph reuses a completed report even when the song starts again.
const std = @import("std");
const analog = @import("analog");
const Lab = analog.Lab;
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const style = @import("style.zig");
const Shapes = @import("shapes.zig");
const Self = @This();
const Area = style.Area;
const frequencies = [_]u16{ 50, 100, 250, 500, 1000, 2000, 4000, 8000 };
const levels = [_]f64{ 0.01, 0.1, 0.25, 0.5, 1, 2, 4 };
const resistances = [_]f64{ 1000, 4700, 10000, 22000, 47000, 100000 };
const capacitors = [_]f64{ 0, 1, 2.2, 4.7, 10, 22, 47, 100 };
const temps = [_]f64{ 0, 20, 27, 40, 55, 70 };
const factors = [_]u8{ 1, 2, 4 };

pub const Action = enum { board, diode_pair, bridge, hz, volts, oversample, resistor, capacitor, temperature, profile, bass, mid, treble, run, save };
visible: bool = false,
fixture: Lab.Fixture = .drawing,
freq: usize = 4,
drive: usize = 4,
factor: usize = 0,
r: usize = 2,
c: usize = 4,
temp: usize = 2,
profile: usize = 0,
bass: usize = 5,
mid: usize = 5,
treble: usize = 5,
result: ?Lab.Report = null,
fault: ?anyerror = null,
confirm_save: bool = false,

fn make(b: *const Self, board: *const analog.Board, list: *[analog.network.max_parts]analog.network.Part) Lab.Job {
    return .{
        .fixture = b.fixture,
        .hz = frequencies[b.freq],
        .peak = levels[b.drive],
        .parts = if (b.fixture == .drawing) board.netlist(list) else &.{},
        .factor = if (b.fixture == .diodes) factors[b.factor] else 1,
        .clipper = .{ .resistance = resistances[b.r], .capacitance = capacitors[b.c] * 1e-9, .temperature_c = temps[b.temp] },
        .bridge = .{
            .profile = @fromBackingInt(@intCast(b.profile)),
            .bass = @as(f64, @floatFromInt(b.bass)) / 10,
            .mid = @as(f64, @floatFromInt(b.mid)) / 10,
            .treble = @as(f64, @floatFromInt(b.treble)) / 10,
        },
    };
}
pub fn invalidate(b: *Self) void {
    b.result = null;
    b.fault = null;
    b.confirm_save = false;
}
pub fn press(b: *Self, ui: *Ui, s: *Session, action: Action) !void {
    const bench = &ui.lab.bench;
    var list: [analog.network.max_parts]analog.network.Part = undefined;
    if (action == .save) {
        const report = b.result orelse return;
        if (!b.confirm_save) {
            b.confirm_save = true;
            ui.status = "Select SAVE again to write the test report for this slot, replacing any earlier report.";
            return;
        }
        b.confirm_save = false;
        const io = ui.io orelse return error.NoPlace;
        if (ui.lab.shapes.folder.len == 0) return error.NoPlace;
        var name: [40]u8 = undefined;
        const file = try std.fmt.bufPrint(&name, "Bench-{d}.test.json", .{bench.slot});
        const alloc = s.engine.alloc;
        const json = try std.json.Stringify.valueAlloc(alloc, .{
            .version = @as(u8, 1),
            .rate_hz = @as(u32, Lab.rate),
            .job = b.make(&bench.board, &list),
            .report = report,
        }, .{ .whitespace = .indent_2 });
        defer alloc.free(json);
        _ = try Shapes.store(alloc, io, ui.lab.shapes.folder, file, json, 65536, true);
        ui.status = "Test report and electrical values saved to the local Proteins folder.";
        return;
    }
    b.invalidate();
    switch (action) {
        .board => b.fixture = .drawing,
        .diode_pair => b.fixture = .diodes,
        .bridge => b.fixture = .stack,
        .hz => b.freq = (b.freq + 1) % frequencies.len,
        .volts => b.drive = (b.drive + 1) % levels.len,
        .oversample => b.factor = (b.factor + 1) % factors.len,
        .resistor => b.r = (b.r + 1) % resistances.len,
        .capacitor => b.c = (b.c + 1) % capacitors.len,
        .temperature => b.temp = (b.temp + 1) % temps.len,
        .profile => b.profile = (b.profile + 1) % 3,
        .bass => b.bass = (b.bass + 1) % 11,
        .mid => b.mid = (b.mid + 1) % 11,
        .treble => b.treble = (b.treble + 1) % 11,
        .save => unreachable,
        .run => {
            const job = b.make(&bench.board, &list);
            if (job.fixture == .drawing) {
                // Validate before stopping the interface for a disconnected drawing.
                _ = analog.network.response(job.parts, @floatFromInt(job.hz)) catch |e| {
                    b.fault = e;
                    return e;
                };
            }
            const desk = ui.interface orelse return error.AudioDevice;
            const io = ui.io orelse return error.NoPlace;
            b.result = @import("../circuit_run.zig").run(s, desk, io, job) catch |e| {
                b.fault = e;
                ui.status = switch (e) {
                    error.Recording => "Finish recording and writing automation before testing.",
                    error.CircuitCVActive => "Turn off CV and calibration, then unassign reserved CV outputs before testing.",
                    error.ExternalTransport => "Disconnect external transport before testing.",
                    else => "Circuit test failed. Check the report and audio settings.",
                };
                return;
            };
            ui.status = "Circuit test complete. Press Play when you want the song to continue.";
        },
    }
}
fn btn(ui: *Ui, x: i32, y: i32, w: i32, label: []const u8, lit: bool, a: Action) void {
    ui.small(x, y, w, 22, label, if (a == .run) style.red else if (lit) style.teal else style.bright, lit, .{ .lab = .{ .bench = .{ .measure = a } } });
}
fn trace(ui: *Ui, x: f32, y: f32, xx: f32, yy: f32, color: u32) void {
    const scale = @import("../screen.zig").scale;
    ui.screen.line(x * scale, y * scale, xx * scale, yy * scale, 1.55 * scale, color);
}
fn fl(x: anytype) f32 {
    return @floatFromInt(x);
}
fn plot(b: *const Self, ui: *Ui, a: Area) void {
    const g = &ui.screen;
    g.rect(a.x, a.y, a.w, a.h, 0x0a141c);
    const y0 = a.y + @divTrunc(a.h, 2);
    for (1..16) |i| g.rect(a.x + @divTrunc(@as(i32, @intCast(i)) * a.w, 16), a.y, 1, a.h, style.edge);
    for (1..8) |i| g.rect(a.x, a.y + @divTrunc(@as(i32, @intCast(i)) * a.h, 8), a.w, 1, if (i == 4) style.dim else style.edge);
    const peak: f32 = @floatCast(levels[b.drive]);
    const height = 0.43 * fl(a.h) / @max(peak, @as(f32, @floatCast(if (b.result) |r| r.peak_v else 0)));
    var last_in = fl(y0);
    var last_out = fl(y0);
    var last_x = fl(a.x);
    for (0..Lab.points) |i| {
        const xx = fl(a.x) + fl(a.w - 1) * fl(i) / fl(Lab.points - 1);
        const input = fl(y0) - height * peak * @sin(std.math.tau * fl(frequencies[b.freq]) * fl(i) / Lab.rate);
        if (i != 0) trace(ui, last_x, last_in, xx, input, style.cv);
        last_in = input;
        if (b.result) |*report| {
            const y = fl(y0) - report.trace[i] * height;
            if (i != 0) trace(ui, last_x, last_out, xx, y, style.teal);
            last_out = y;
        }
        last_x = xx;
    }
}
pub fn draw(b: *const Self, ui: *Ui, m: Area) void {
    const g = &ui.screen;
    const x = m.x + 12;
    const y = m.y + 8;
    const w = m.w - 24;
    var buf: [176]u8 = undefined;
    ui.small(x, y, 68, 22, "DESIGN", style.dim, false, .{ .lab = .{ .bench = .testing } });
    btn(ui, x + 80, y, 83, "DRAWING", b.fixture == .drawing, .board);
    btn(ui, x + 167, y, 104, "DIODE PAIR", b.fixture == .diodes, .diode_pair);
    btn(ui, x + 275, y, 102, "TONE STACK", b.fixture == .stack, .bridge);
    if (b.result != null) btn(ui, x + w - 205, y, 75, style.print(&buf, "SAVE {d}", .{ui.lab.bench.slot}), b.confirm_save, .save);
    btn(ui, x + w - 121, y, 121, "STOP + TEST", false, .run);

    g.text(.body, x, y + 39, style.bright, "OFFLINE CIRCUIT TEST");
    g.text(.small, x + 204, y + 42, style.dim, "48 kHz   /   200 ms settle   /   100 ms capture");
    g.text(.small, x, y + 65, style.dim, style.fit(switch (b.fixture) {
        .drawing => "Studio drawing   /   ideal IN at node 1, high impedance OUT at node 2",
        .diodes => "Series resistor   /   shunt capacitor and opposing silicon diode pair",
        .stack => "Passive bridge   /   source impedance, three pots and a 1 MOhm load",
    }, style.small(w)));
    const cell = @divTrunc(w, 6);
    const r = y + 88;
    btn(ui, x, r, cell - 4, style.print(&buf, "{d} Hz", .{frequencies[b.freq]}), false, .hz);
    btn(ui, x + cell, r, cell - 4, style.print(&buf, "{d} Vpk", .{levels[b.drive]}), false, .volts);
    switch (b.fixture) {
        .drawing => g.text(.small, x + cell * 2 + 8, r + 5, style.teal, style.print(&buf, "{d} parts   /   current pin connections", .{ui.lab.bench.board.count})),
        .diodes => {
            btn(ui, x + cell * 2, r, cell - 4, style.print(&buf, "{d} R", .{resistances[b.r]}), false, .resistor);
            btn(ui, x + cell * 3, r, cell - 4, style.print(&buf, "{d} nF", .{capacitors[b.c]}), false, .capacitor);
            btn(ui, x + cell * 4, r, cell - 4, style.print(&buf, "{d} C", .{temps[b.temp]}), false, .temperature);
            btn(ui, x + cell * 5, r, cell - 4, style.print(&buf, "{d}x", .{factors[b.factor]}), false, .oversample);
        },
        .stack => {
            btn(ui, x + cell * 2, r, cell - 4, @tagName(@as(Lab.tone.Profile, @fromBackingInt(@intCast(b.profile)))), false, .profile);
            btn(ui, x + cell * 3, r, cell - 4, style.print(&buf, "Bass {d}", .{10 * b.bass}), false, .bass);
            btn(ui, x + cell * 4, r, cell - 4, style.print(&buf, "Mid {d}", .{10 * b.mid}), false, .mid);
            btn(ui, x + cell * 5, r, cell - 4, style.print(&buf, "Treble {d}", .{10 * b.treble}), false, .treble);
        },
    }
    g.text(.small, x, y + 126, style.cv, "INPUT");
    g.text(.small, x + 70, y + 126, style.teal, "OUTPUT");
    g.text(.small, x + 154, y + 126, style.dim, "4 ms   /   shared voltage scale");
    b.plot(ui, .{ .x = x, .y = y + 146, .w = w, .h = m.h - 249 });
    const line = m.y + m.h - 90;
    if (b.result) |report| {
        g.text(.body, x, line, style.bright, style.print(&buf, "RMS {d:.4} V      PEAK {d:.4} V      GAIN {d:.2} dB", .{ report.rms_v, report.peak_v, report.gain_db }));
        var check_buf: [64]u8 = undefined;
        const check = if (report.wdf_error_v) |err| (if (err < 1e-8) @as([]const u8, "WDF agrees") else "WDF mismatch") else if (b.fixture == .diodes) style.print(&check_buf, "Newton {d}", .{report.max_iterations}) else "";
        g.text(.small, x, line + 24, style.teal, style.print(&buf, "Phase {d:.2} deg    DC {d:.5} V    Residual {d:.3}%    {s}", .{ report.phase_deg, report.dc_v, report.residual_pct, check }));
    } else if (b.fault) |fault| {
        g.text(.body, x, line, style.red, @errorName(fault));
    } else g.text(.small, x, line, style.dim, "Choose a fixture and stimulus, then select STOP + TEST.");
    g.text(.small, x, line + 53, style.cv, style.fit("Stops transport and audio I/O during the test. Playback stays stopped.", style.small(w)));
}
