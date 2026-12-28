//! AUDIO → CV. Only the page and bus selection live here. Channel assignments and
//! calibration belong to this Mac, and arming goes through Interface.
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Interface = @import("../interface.zig");
const Cv = Interface.Cv;
const style = @import("style.zig");
const Area = style.Area;

fn button(ui: *Ui, x: i32, y: i32, w: i32, label: []const u8, color: u32, lit: bool, enabled: bool, action: Cv.Action) void {
    if (enabled) return ui.small(x, y, w, 24, label, color, lit, .{ .wire = .{ .cv = action } });
    // Disabled controls have no hit area. Keep the labels in place so that
    // setting up a channel never moves ARM or TEST under the pointer.
    ui.screen.frame(x, y, w, 24, if (lit) color else style.edge);
    ui.screen.center(.small, x + @divTrunc(w, 2), y + 12, if (lit) color else style.dim, label, 0);
}

const buses = "ABCDEFGH";

pub fn draw(ui: *Ui, s: *const Session, a: Area, right: Area) void {
    const g = &ui.screen;
    const bus = ui.wires.cv_bus;
    const empty = Cv{};
    const c = if (ui.interface) |x| &x.cv else &empty;
    const bound = if (ui.interface) |x| c.uid.len > 0 and c.uid.is(&x.wish.uid[1]) and x.state == .open and x.now != null and c.uid.is(&x.now.?.uid) else false;
    const channel = if (bound) c.channels[bus] else 0;
    const armed = c.armed >> bus & 1 != 0;
    const stopped = !s.engine.playing.load(.acquire) and !s.recording();
    const tune = ui.wires.cv_tune;
    const editable = stopped and bound and !armed and c.tuning == null;
    const routing = editable and c.armed == 0 and c.result == null;
    const assigned = channel >= 3 and channel <= c.calibration.len;
    const calibration = if (assigned) c.calibration[channel - 1] else Cv.Calibration{};
    const live = c.probe != null or c.armed != 0 or c.tuning != null;
    var buf: [128]u8 = undefined;

    const x = a.x + 12;
    const y = a.y;
    if (ui.interface == null) g.text(.body, x, y + 24, style.dim, "No audio interface is open.");
    button(ui, x + 236, y + 20, 138, if (bound) "CV DEVICE LINKED" else "USE FOR CV", style.cv, bound, stopped and ui.interface != null and !bound, .bind);
    g.text(.body, x, y + 51, style.cv, "Disconnect speakers and headphones from CV outputs.");
    g.text(.body, x, y + 68, style.bright, if (tune) "1 V/oct only. Return oscillator audio at line level." else "Verify DC-coupled line outputs. Test with a meter only.");
    button(ui, x, y + 88, 230, if (c.confirmed) "DC OUTPUTS VERIFIED" else "I VERIFIED THE DC OUTPUTS", style.teal, c.confirmed, editable and assigned and !c.confirmed, .confirm);
    button(ui, x + 236, y + 88, 138, "ALL OFF", style.red, live, ui.interface != null, .clear);
    for (buses, 0..) |letter, i| {
        const index: u3 = @intCast(i);
        const on = c.armed >> index & 1 != 0 or c.tuning == index;
        const line = if (bound) c.channels[i] else 0;
        const label = if (line > 0) style.print(&buf, "{c} {d}", .{ letter, line }) else buses[i..][0..1];
        const bx = x + @as(i32, @intCast(i)) * 47;
        ui.small(bx, y + 124, 44, 25, label, if (on) style.red else style.cv, index == bus, .{ .wire = .{ .cv_bus = index } });
        if (on) g.rect(bx, y + 151, 44, 3, style.red);
    }
    const output = if (assigned) style.print(&buf, "BUS {c}  →  OUT {d}", .{ buses[bus], channel }) else style.print(&buf, "BUS {c}  →  OFF", .{buses[bus]});
    button(ui, x, y + 169, 34, "←", style.bright, false, routing, .{ .channel = .{ .bus = bus, .by = -1 } });
    g.center(.body, x + 115, y + 181, if (assigned) style.bright else style.dim, output, 0);
    button(ui, x + 196, y + 169, 34, "→", style.bright, false, routing, .{ .channel = .{ .bus = bus, .by = 1 } });
    button(ui, x + 236, y + 169, 138, style.print(&buf, "{s} {c}", .{ if (armed) "DISARM" else "ARM", buses[bus] }), style.red, armed, armed or (editable and assigned and c.confirmed and c.probe == null and c.result == null and calibration.valid()), .{ .arm = bus });

    ui.small(right.x + 126, y + 5, 80, 18, "OUT SETUP", style.cv, !tune, .{ .wire = .{ .cv_tune = false } });
    ui.small(right.x + 210, y + 5, 80, 18, "IN + TUNE", style.cv, tune, .{ .wire = .{ .cv_tune = true } });
    const title = if (bound) style.print(&buf, "CV OUT   /   {s}", .{ui.interface.?.wish.name[1].text()}) else "NO CV OUTPUT DEVICE";
    g.text(.small, right.x + 306, y + 10, if (bound) style.cv else style.dim, style.fit(title, style.small(right.w - 316)));
    if (tune) return oscillator(ui, c, stopped, channel, calibration, right);
    const edit = editable and assigned and c.result == null;
    const testable = edit and c.confirmed and c.armed == 0;
    inline for (.{ Cv.Field.minus, Cv.Field.plus, Cv.Field.low, Cv.Field.high }, 0..) |field, i| {
        const row = y + 34 + @as(i32, i) * 34 + (if (i >= 2) 12 else 0);
        const value = @field(calibration, @tagName(field));
        if (i == 2) g.rect(right.x + 4, row - 12, right.w - 16, 1, style.edge);
        if (i < 2) {
            const sending = if (c.probe) |p| p.bus == bus and p.positive == (i == 1) else false;
            button(ui, right.x + 4, row, 94, if (i == 0) "TEST -50%" else "TEST +50%", if (sending) style.red else style.cv, sending, testable, .{ .probe = .{ .bus = bus, .positive = i == 1 } });
        } else g.center(.small, right.x + 51, row + 12, style.bright, if (i == 2) "LOW LIMIT" else "HIGH LIMIT", 0);
        const width = @divTrunc(right.w - 220, 8);
        const center = right.x + 106 + 4 * width + 50;
        g.center(.body, center, row + 12, if (assigned) style.bright else style.dim, if (assigned) style.print(&buf, "{d} mV", .{value}) else "— mV", 0);
        for ([_]i32{ -1000, -100, -10, -1, 1, 10, 100, 1000 }, 0..) |step, k| {
            const bx = right.x + 106 + @as(i32, @intCast(k)) * width + @as(i32, if (step > 0) 100 else 0);
            button(ui, bx, row, width - 4, style.print(&buf, "{s}{d}", .{ if (step > 0) "+" else "", step }), style.bright, false, edit, .{ .adjust = .{ .bus = bus, .field = field, .by = step } });
        }
    }
    const status = if (c.probe) |p|
        style.print(&buf, "TEST ACTIVE    Bus {c}   Out {d}    {s}50% for up to 5 s. ALL OFF ends it now.", .{ buses[p.bus], c.channels[p.bus], if (p.positive) "+" else "-" })
    else if (!stopped)
        "Stop playback before setting up CV. DISARM and ALL OFF remain available."
    else if (!bound)
        "Choose an interface by name under PLAYS THROUGH, then select USE FOR CV."
    else if (c.result != null)
        "Review the pending pitch correction in IN + TUNE before changing the output."
    else if (!assigned and c.armed != 0)
        "Disarm all buses to assign another output."
    else if (!assigned)
        "Select a bus and use the arrows to assign a spare physical output."
    else if (armed)
        "Armed for playback. Disarm this bus before changing its settings."
    else if (!c.confirmed)
        "Check the selected outputs and verify them before testing or arming."
    else if (calibration.minus != 0 and calibration.plus != 0 and !calibration.valid())
        "Check both signed readings and keep limits within the measured range."
    else if (c.armed != 0)
        "Disarm all buses before testing. Limits apply during playback."
    else
        "Enter both signed readings in mV. Each test lasts 5 s. Limits apply during playback.";
    g.text(.body, right.x + 6, y + 189, if (c.probe != null) style.red else style.bright, style.fit(status, style.body(right.w - 18)));
}

/// The input meter shows the selected oscillator return, independently of
/// the audio monitor mix. Only changes of state need to redraw the panel.
pub fn signal(peak: f32) u32 {
    return if (peak >= 0.98) style.red else if (peak >= 0.003) style.teal else style.dim;
}

fn oscillator(ui: *Ui, c: *const Cv, stopped: bool, channel: u8, calibration: Cv.Calibration, a: Area) void {
    const g = &ui.screen;
    const x = a.x + 4;
    const y = a.y;
    const w = a.w - 16;
    const bus = ui.wires.cv_bus;
    const busy = c.tuning != null;
    const setup = stopped and !busy and c.armed == 0 and c.probe == null;
    const assigned = channel >= 3 and channel <= c.fits.len;
    const ready = assigned and c.confirmed and calibration.valid() and calibration.high >= 1000;
    const pending = c.result != null and c.tuned_bus == bus;
    const saved = if (assigned) c.fits[channel - 1] else null;
    const fit = if (pending) c.result else saved;
    const right = x + w - 194;
    var buf: [160]u8 = undefined;
    if (ui.interface) |device| Ui.Wires.listen(ui, device, x - 4, y + 30, w - 330);
    button(ui, right - 134, y + 46, 124, if (c.receiving) "DISABLE CV IN" else "ENABLE CV IN", style.teal, c.receiving, !busy and ui.interface != null, .receive);
    if (c.receiving and c.input > 0 and c.input <= ui.wires.loud.len) {
        const color = signal(ui.wires.loud[c.input - 1]);
        g.center(.small, right + 97, y + 37, color, if (color == style.red) "PEAK" else if (color == style.teal) "SIGNAL" else "QUIET", 0);
    }
    const pick = stopped and !busy and c.receiving and c.result == null;
    button(ui, right, y + 46, 32, "←", style.bright, false, pick, .{ .input = -1 });
    g.center(.body, right + 97, y + 58, style.bright, style.print(&buf, "MONO RETURN {d}", .{c.input}), 0);
    button(ui, right + 162, y + 46, 32, "→", style.bright, false, pick, .{ .input = 1 });

    const root = style.print(&buf, "ROOT {d}   {s}{d}", .{ c.root, Ui.notes.names[c.root % 12], @as(i32, c.root / 12) - 1 });
    button(ui, x, y + 82, 32, "←", style.bright, false, setup and c.result == null and c.root > 13, .{ .root = -1 });
    g.center(.body, x + 97, y + 94, style.bright, root, 0);
    button(ui, x + 162, y + 82, 32, "→", style.bright, false, setup and c.result == null and c.root < 93, .{ .root = 1 });
    button(ui, x + 204, y + 82, w - 408, if (busy) "TUNING    0 TO +1 V" else "START TUNE    0 TO +1 V", if (busy) style.red else style.cv, busy, setup and ready and c.receiving and c.rx_run != 0 and c.result == null, .{ .tune = bus });
    if (pending) {
        button(ui, right, y + 82, 94, "APPLY", style.teal, true, setup and ready, .{ .apply = bus });
        button(ui, right + 100, y + 82, 94, "DISCARD", style.bright, false, !busy, .discard);
    } else button(ui, right, y + 82, 194, "CLEAR FIT", style.bright, false, setup and saved != null and c.result == null, .{ .forget = bus });

    const phase: usize = switch (c.state) {
        .zero => 1,
        .middle => 2,
        .octave => 3,
        .verify => 4,
        else => 0,
    };
    const span = @divTrunc(w + 4, 4);
    for ([_][]const u8{ "1    0 V", "2    +0.5 V", "3    +1 V", "4    VERIFY" }, 1..) |name, i| {
        const left = x + @as(i32, @intCast(i - 1)) * span;
        const color: u32 = if (busy and phase == i) style.cv else if (pending or (busy and phase > i)) style.teal else style.dim;
        g.rect(left, y + 120, span - 4, 2, if (color == style.dim) style.edge else color);
        g.center(.small, left + @divTrunc(span - 4, 2), y + 136, color, name, 0);
    }

    const info = if (fit) |f| style.print(&buf, "{s}   OUT {d}     {d:.5} V/oct     Offset {d:.2} mV     Error {d:.2} cents", .{
        if (pending) "REVIEW" else "SAVED", channel, f.scale, f.offset * 1000, f.cents,
    }) else "For tuning, match ROOT to CV Out and return a steady oscillator tone at line level.";
    g.text(.body, x, y + 155, if (pending) style.teal else style.bright, style.fit(info, style.body(w)));

    const failed: ?[]const u8 = switch (c.state) {
        .silent => "No tone detected. Check the line return and its level.",
        .unstable => "Unstable pitch. Use one steady tone with modulation off.",
        .clipped => "The return clipped. Reduce the input level.",
        .range => "Check the 1 V/oct connection and tune the oscillator to ROOT at 0 V.",
        .nonlinear => "Tracking failed verification. Check oscillator stability and voltage calibration.",
        else => null,
    };
    const status = if (busy)
        "Measuring pitch. Keep the oscillator steady. ALL OFF cancels the sweep."
    else if (pending)
        "APPLY saves this pitch correction for the output. DISCARD keeps the previous setting."
    else if (c.result != null)
        style.print(&buf, "Select bus {c} to review its pitch correction.", .{buses[c.tuned_bus]})
    else if (!stopped or c.armed != 0)
        "Stop playback and disarm all outputs before tuning."
    else if (failed) |message|
        message
    else if (!c.receiving)
        "Choose an external line input by name in LISTENS TO, then enable CV IN."
    else if (c.rx_run == 0)
        "Waiting for a live input. Check permission and the selected device."
    else if (!ready)
        "For tuning, verify a bus in OUT SETUP with measured limits covering 0 to +1 V."
    else
        "Check the selected output and mono return. START TUNE sends a 0 to +1 V sweep.";
    g.text(.body, x, y + 187, if (busy) style.cv else if (failed != null) style.red else style.bright, style.fit(status, style.body(w)));
}
