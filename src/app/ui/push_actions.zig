//! Discrete commands on the original Push. None of these launches a clip.
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Track = @import("../../rack/track.zig");
const Curves = Track.Curves;

fn busy(ui: *Ui, s: *const Session) bool {
    if (s.recording() or s.hands.writing() or s.trail.on()) {
        ui.status = "Finish recording or writing automation first.";
        return true;
    }
    if (s.looking or ui.drag != .none or ui.typing != .none or ui.warp_edit != null or
        ui.preferences.current != null or ui.timeline.pending != null or ui.retrace != null)
    {
        ui.status = "Finish the current edit or preview first.";
        return true;
    }
    return false;
}

pub fn master(ui: *Ui, s: *Session) void {
    if (ui.navigationBlocked() or busy(ui, s) or ui.recall != null) return;
    ui.select(s, if (ui.master) s.open.strip else s.strips.items.len);
    ui.focus = .track;
}

/// Reveal the selected clip without pressing its launch pad. Leave the
/// session grid visible so a performance can continue from the same row.
pub fn clip(ui: *Ui, s: *Session, shift: bool) void {
    if (ui.navigationBlocked() or busy(ui, s) or ui.recall != null) return;
    if (ui.master or s.opened() == null) {
        ui.status = "Select a clip with Select and a pad.";
        return;
    }
    if (shift and s.sound() == null) {
        ui.status = "Shift + Clip needs an audio clip for Starling Melody.";
        return;
    }
    if (ui.view != .grid and ui.view != .timeline) ui.visit(s, if (s.time.front) .timeline else .grid);
    ui.tab = .clip;
    ui.low = true;
    ui.focus = if (s.time.front) .timeline else .clip;
    if (ui.view == .grid and !ui.expandedClip()) Ui.grid.reveal(ui, s);
    if (shift) Ui.Birds.press(ui, s, .melody);
}

/// Shift + New snapshots recent MIDI. Only a second press on the same
/// track in New Clip mode can commit. Never accept a pending audio preview.
pub fn capture(ui: *Ui, s: *Session) void {
    if (ui.navigationBlocked() or busy(ui, s)) return;
    if (ui.master or s.strip().sort() != .midi or s.time.front) {
        ui.status = "Select a MIDI track in Session for Shift + New.";
        return;
    }
    if (ui.recall) |take| {
        if (take.editing or take.options.mode != .new or take.track != s.strip().module.id) {
            ui.status = "Shift + New only keeps a new clip on its original track.";
            return;
        }
        s.history.mark(s) catch |e| return ui.say(e);
        Ui.Recall.press(ui, s, .open);
        if (ui.recall == null) ui.mark(s);
    } else {
        Ui.Recall.press(ui, s, .open);
        if (ui.recall != null) ui.status = "Review the take. Shift + New again saves it to an empty slot.";
    }
}

/// Stamp each lane twice, preserving its knob or MIDI wheel identity. A
/// lane holds its outside values to the loop edges. Anchor just the seam
/// when those values differ, avoiding a long ramp through a silent gap.
fn twice(out: *Curves, src: *const Curves, length: u32) error{ Hidden, Full }!void {
    out.* = .{ .knobs = src.knobs };
    var i: usize = 0;
    while (src.from(i)) |lane| : (i += lane.len) {
        const first = lane[0];
        const last = lane[lane.len - 1];
        if (last.at >= length) return error.Hidden;
        const jump = last.value != first.value;
        const end = jump and last.at < length - 1 and !first.wheel.steps();
        const start = jump and first.at != 0;
        const needed = 2 * lane.len + @intFromBool(end) + @intFromBool(start);
        if (out.count + needed > Curves.most) return error.Full;
        @memcpy(out.points[out.count..][0..lane.len], lane);
        out.count += lane.len;
        if (end) {
            out.points[out.count] = .{ .at = length - 1, .wheel = first.wheel, .value = last.value };
            out.count += 1;
        }
        if (start) {
            out.points[out.count] = .{ .at = length, .wheel = first.wheel, .value = first.value };
            out.count += 1;
        }
        for (lane) |point| {
            out.points[out.count] = point;
            out.points[out.count].at += length;
            out.count += 1;
        }
    }
}

/// Double extends this MIDI loop in place. Duplicate + pad still copies a
/// clip to another scene. Validate every lane before touching the source.
pub fn double(ui: *Ui, s: *Session) void {
    if (busy(ui, s) or ui.recall != null) return;
    if (ui.master or s.time.front or s.slot() == null) {
        ui.status = "Double needs a MIDI clip in Session.";
        return;
    }
    if (s.opened().?.link != 0) {
        ui.status = "Unlink this clip before doubling it.";
        return;
    }
    const c = &s.slot().?.clip;
    if (c.steps > Track.Clip.max_steps / 2 or c.count > Track.Clip.max_played / 2) {
        ui.status = "The doubled clip would exceed the length or note limit.";
        return;
    }
    // Track.Clip.place repeats a complete native pattern automatically.
    // A shortened pattern would continue past its original restart point.
    if (c.sequencer and c.steps % c.settings.steps() != 0) {
        ui.status = "Double needs a whole number of sequencer patterns.";
        return;
    }
    const length: u32 = @intCast(c.length());
    for (c.notes()) |note| {
        if (note.start >= length or note.length > length - note.start) {
            ui.status = "A note reaches beyond this loop. Extend the clip before doubling.";
            return;
        }
    }
    var curves: Curves = undefined;
    twice(&curves, &c.curves, length) catch |e| {
        ui.status = switch (e) {
            error.Hidden => "Automation continues beyond this loop. Extend the clip before doubling.",
            error.Full => "The doubled clip would exceed the automation limit.",
        };
        return;
    };
    // Finish any pending encoder gesture before the separate undo step.
    s.history.mark(s) catch |e| return ui.say(e);
    for (c.notes(), c.played[c.count..][0..c.count]) |note, *copy| {
        copy.* = note; // Per-note expression uses immutable shared slices.
        copy.start += length;
        copy.marked = false;
    }
    c.count *= 2;
    c.curves = curves;
    c.steps *= 2;
    c.version +%= 1;
    s.commit();
    ui.status = "Doubled the MIDI loop. Undo restores the original.";
    ui.mark(s);
}
