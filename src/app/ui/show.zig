//! One running order across the timeline. Choosing a cue never starts it.
//! Only the launch gesture hands a copy to the audio thread.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Timeline = Session.Timeline;
const SetList = Timeline.SetList;
const Cue = SetList.Cue;
const Label = @import("../../rack/label.zig");
const Sections = @import("show_sections.zig");
pub const Preflight = @import("show_preflight.zig");
const style = @import("style.zig");
const Show = @This();
const Control = Session.Remote.Show;

pub const Field = enum { title, key, cue };
pub const Edit = struct { id: u32, field: Field, replace: bool = true };
pub const Action = union(enum) {
    open,
    close,
    preflight,
    recheck,
    add,
    marks,
    remove,
    repeat,
    up,
    down,
    count,
    transition,
    backup_track,
    lyrics,
    select: u32,
    launch: u32,
    control: Control,
    edit: Field,
};

on: bool = false,
selected: u32 = 0,
top: usize = 0,
lyrics: bool = false,
report: ?Preflight = null,

pub fn open(ui: *Ui, s: *Session) void {
    if (ui.navigationBlocked() or ui.set_list.on) return;
    ui.finish(s, true);
    ui.empty(s);
    Ui.Stage.close(ui);
    ui.set_list.on = true;
    focus(ui, s, index(ui, s));
}
fn close(ui: *Ui, s: *Session) void {
    if (ui.navigationBlocked()) return;
    if (s.engine.backup.load(.acquire) != 0) {
        ui.status = "Return to the live mix or stop before leaving the stage.";
        return;
    }
    if (ui.map.on) Ui.Map.flip(ui);
    dismissReport(ui);
    ui.set_list.on = false;
    Ui.Stage.close(ui);
    if (s.engine.queued_section.load(.acquire) != 0 and s.engine.where() == null) {
        s.engine.perform(false);
    } else s.engine.releaseSection();
}
pub fn index(ui: *const Ui, s: *const Session) usize {
    return s.time.set.index(ui.set_list.selected) orelse 0;
}

/// Both the operator and performer read the same cue decisions. Only the
/// launched row owns the transport's ending and backup, even when the words
/// and section cues move on during CONTINUE.
pub const Cues = struct {
    current: ?usize,
    tick: i64,
    launched: ?usize,
    queued: ?usize,
    on_air: bool,
    next: usize,
    following: enum { next, selected, queued } = .next,

    pub fn label(c: Cues) []const u8 {
        return switch (c.following) {
            .next => "NEXT",
            .selected => "SELECTED",
            .queued => "QUEUED",
        };
    }
};

pub fn cues(owner: *const Ui, s: *const Session) Cues {
    const set = &s.time.set;
    const rows = set.all();
    const launched = set.index(s.engine.on_stage.load(.acquire));
    const queued = set.index(s.engine.queued_section.load(.acquire));
    const selected: ?usize = if (owner.set_list.on and rows.len > 0) index(owner, s) else null;
    // A launch from normal timeline playback waits for the bar just as a
    // second section launch does. During a count-in the clock has no position.
    const on_air = launched != null or (s.engine.playing.load(.acquire) and s.engine.where() != null);
    var tick: i64 = @max(0, Timeline.place(s));
    var current = launched;
    if (!on_air) {
        // In a count-in, the launch takes precedence over a later selection.
        current = queued orelse selected;
        if (current) |i| tick = rows[i].at;
    }
    if (current == null or (launched != null and rows[launched.?].transition == .through)) {
        // Running order and timeline order may differ. Strictly later starts
        // preserve an explicit reprise over another row at the same tick.
        for (rows, 0..) |*row, i| {
            if (row.at <= tick and (current == null or row.at > rows[current.?].at)) current = i;
        }
    }
    var result = Cues{
        .current = current,
        .tick = tick,
        .launched = launched,
        .queued = queued,
        .on_air = on_air,
        .next = if (current) |i| i + 1 else 0,
    };
    if (queued != null and on_air) {
        // Re-launching the current row also schedules a jump at the next bar.
        result.next = queued.?;
        result.following = .queued;
    } else if (selected != null and selected != current and selected != launched) {
        result.next = selected.?;
        result.following = .selected;
    }
    return result;
}

pub const row_h = 54;
pub fn visible(ui: *const Ui) usize {
    return @intCast(@max(1, @divFloor(ui.screen.h - 262, row_h)));
}
fn focus(ui: *Ui, s: *const Session, at: usize) void {
    const rows = s.time.set.all();
    const i = @min(at, rows.len -| 1);
    ui.set_list.selected = if (rows.len == 0) 0 else rows[i].id;
    ui.set_list.top = std.math.clamp(ui.set_list.top, i + 1 -| visible(ui), i);
}
pub fn wheel(ui: *Ui, s: *const Session, dy: i32) void {
    if (ui.set_list.report != null) return;
    const top: i64 = @intCast(ui.set_list.top);
    ui.set_list.top = @intCast(std.math.clamp(top + std.math.clamp(dy, -4, 4), 0, @as(i64, @intCast(s.time.set.all().len -| visible(ui)))));
}
pub fn end(s: *const Session, at: i64) i64 {
    var last: i64 = Timeline.longest + 1;
    if (Timeline.nextMark(s, at, 1)) |i| last = s.time.marks.items[i].at;
    for (s.time.set.all()) |*other| if (other.at > at) {
        last = @min(last, other.at);
    };
    if (last > Timeline.longest) last = Timeline.end(s);
    return last;
}

/// A pedal can launch while somebody is typing. The field is hidden during the show, and
/// it must not swallow the key that stops it.
fn typed(ui: *Ui, s: *Session) void {
    if (ui.typing == .set_entry) ui.finish(s, true);
}
pub fn launch(ui: *Ui, s: *Session, id: u32) void {
    const i = s.time.set.index(id) orelse return;
    typed(ui, s);
    dismissReport(ui);
    if (Sections.blocker(s)) |reason| {
        ui.status = switch (reason) {
            .recording => "Finish recording before launching a section.",
            .external_clock => "The external MIDI clock owns the playhead. Turn off EXT to launch sections.",
        };
        return;
    }
    const item = &s.time.set.all()[i];
    const to = Sections.launchEnd(s, item) orelse {
        ui.status = "This section needs a later marker or a longer timeline.";
        return;
    };
    focus(ui, s, i);
    s.backAll();
    const playing = s.engine.playing.load(.acquire) and s.engine.where() != null;
    s.engine.launchSection(.{ .id = id, .from = @intCast(item.at), .to = @intCast(to), .count = item.count, .stop = item.transition == .stop });
    ui.status = if (playing) "Queued for the next bar or section boundary." else "";
}

/// A fallback is a muted audio track with a direct route to the master.
/// Never open an unrelated channel when its recording or routing is gone.
pub fn direct(s: *const Session, i: usize) bool {
    const x = &s.strips.items[i];
    if (x.sort() != .audio or x.under != 0 or x.leader != 0 or x.module.state.tape.deck_number != null) return false;
    for (s.patch.cables.items) |c| if (c.from == x.channel.id and c.output == 0 and c.to == s.out.id) return true;
    return false;
}
pub fn backupIndex(s: *const Session, item: *const Cue) ?usize {
    if (item.backup == 0) return null;
    for (s.strips.items, 0..) |*x, i| if (x.module.id == item.backup and direct(s, i)) return i;
    return null;
}
pub fn ready(s: *const Session, i: usize, tick: i64) bool {
    return s.follows(i) and prepared(s, i, tick);
}
/// The same for a section that is still to be launched. A launch gives every track
/// back to the timeline first, whatever it plays or rests from now.
pub fn prepared(s: *const Session, i: usize, tick: i64) bool {
    const x = &s.strips.items[i];
    if (x.channel.get(2) == 0 or x.channel.get(0) == 0 or !(s.follows(i) or s.astray(i))) return false;
    const b = Timeline.under(s, i, tick) orelse return false;
    return readyIn(s, b, tick);
}
/// The live switch and the preflight boundary checks use the same take.
pub fn readyIn(s: *const Session, b: *const Timeline.Block, tick: i64) bool {
    const slot = &b.leaf.slot;
    if (slot.body != .sound) return false;
    // The take selected for editing can differ from the take playing here.
    const clip = &slot.body.sound;
    const length = clip.length();
    const elapsed = tick - b.origin();
    if (length <= 0 or elapsed < 0 or (!clip.loop and elapsed >= length)) return false;
    const local = @mod(elapsed, length);
    const part = clip.comp.partAt(if (clip.reverse) length - 1 - local else local);
    const which = clip.comp.parts[part].take;
    if (which >= clip.comp.count) return false;
    const take = &clip.comp.takes[which];
    if (!take.here() or take.muted) return false;

    // The clip can extend beyond its recording. For raw audio use elapsed
    // seconds expressed as ticks at 60 BPM, including any tempo ramps.
    const raw = clip.warp == .off and s.engine.measured.load(.monotonic) == 0;
    const bpm: f64 = if (raw) 60 else s.engine.speed();
    const start: f64 = @floatFromInt(tick - local);
    const pos: f64 = if (raw) s.engine.course().seconds(start, @floatFromInt(tick)) * 960 else @floatFromInt(local);
    const first = clip.tickAt(take, bpm, 0);
    const last = clip.tickAt(take, bpm, @floatFromInt(take.sound.?.frames.len));
    if (!clip.reverse) return pos >= first and pos < last;
    // Tape starts a reversed single take from the end of the recording
    // when it is shorter than the clip. A comp keeps its sections in place.
    const full: f64 = @floatFromInt(length);
    const span = if (raw) s.engine.course().seconds(start, start + full) * 960 else full;
    const at = (if (clip.sections() == 1) @min(last, span) else span) - pos;
    return at <= last and at > first;
}
fn backup(ui: *Ui, s: *Session) void {
    const e = &s.engine;
    if (e.backup.swap(0, .acq_rel) != 0) {
        ui.status = "Live mix restored.";
        return;
    }
    const id = e.on_stage.load(.acquire);
    const row = s.time.set.index(id) orelse {
        ui.status = "Launch a section before switching to its backup.";
        return;
    };
    const i = backupIndex(s, &s.time.set.all()[row]) orelse {
        ui.status = "Assign a muted audio track routed directly to the master.";
        return;
    };
    if (!ready(s, i, Timeline.place(s))) {
        ui.status = "Backup unavailable. Check the recording at this position, its mute, and its level.";
        return;
    }
    e.backup.store(@as(u64, id) << 32 | s.strips.items[i].channel.id, .release);
    ui.status = "Backup is playing. Press LIVE MIX to return.";
}
pub fn control(ui: *Ui, s: *Session, op: Control) void {
    typed(ui, s);
    dismissReport(ui);
    const i = index(ui, s);
    switch (op) {
        .previous => focus(ui, s, i -| 1),
        .next => focus(ui, s, i + 1),
        .launch => if (s.time.set.all().len != 0) launch(ui, s, s.time.set.all()[i].id),
        .stop => {
            if (s.engine.playing.load(.acquire)) s.toggle() else s.engine.releaseSection();
            ui.status = "Stopped.";
        },
        .backup => backup(ui, s),
    }
}
pub fn finish(ui: *Ui, s: *Session, edit: Edit) void {
    const i = s.time.set.index(edit.id) orelse return;
    const row = &s.time.set.items()[i];
    switch (edit.field) {
        inline else => |field| @field(row, @tagName(field)) = ui.text,
    }
}
fn append(ui: *Ui, s: *Session, at: i64, title: Label) ?usize {
    return s.time.set.add(at, title) catch {
        ui.status = "The set list holds 128 sections.";
        return null;
    };
}
fn dismissReport(ui: *Ui) void {
    if (ui.set_list.report == null) return;
    ui.set_list.report = null;
    ui.count = 0;
}
pub fn press(ui: *Ui, s: *Session, action: Action) void {
    if (action == .preflight or action == .recheck) {
        if (ui.map.on or !ui.set_list.on) return;
        if (action == .preflight and ui.set_list.report != null) return dismissReport(ui);
        ui.set_list.report = Preflight.inspect(ui, s, Preflight.Power.read());
        ui.count = 0;
        ui.status = "";
        return;
    }
    if (ui.set_list.report != null) switch (action) {
        .select, .control, .launch => dismissReport(ui),
        else => return,
    };
    const set = &s.time.set;
    const i = index(ui, s);
    switch (action) {
        .open => return open(ui, s),
        .close => return close(ui, s),
        .select => |id| return focus(ui, s, set.index(id) orelse return),
        .control => |op| return control(ui, s, op),
        .launch => |id| return launch(ui, s, id),
        .lyrics => {
            ui.set_list.lyrics = !ui.set_list.lyrics;
            return;
        },
        else => {},
    }
    if (ui.map.on) {
        ui.status = "End MAP before editing the running order.";
        return;
    }
    if (ui.view_locked or s.engine.on_stage.load(.acquire) != 0 or s.engine.queued_section.load(.acquire) != 0) {
        ui.status = "Stop the show and unlock the view to edit the running order.";
        return;
    }
    switch (action) {
        .add => {
            const at = Timeline.place(s);
            const name = for (s.time.marks.items) |m| {
                if (m.at == at) break m.name;
            } else Label{};
            focus(ui, s, append(ui, s, at, name) orelse return);
        },
        .marks => {
            const before = set.all().len;
            for (s.time.marks.items) |m| {
                for (set.all()) |row| {
                    if (row.at == m.at) break;
                } else _ = append(ui, s, m.at, m.name) orelse break;
            }
            if (set.all().len == before and before < SetList.most) ui.status = "No new timeline markers. Use + HERE at the playhead.";
            if (set.all().len > before) focus(ui, s, before);
        },
        else => {
            if (i >= set.all().len) return;
            const row = &set.items()[i];
            switch (action) {
                .edit => |field| {
                    ui.set_list.lyrics = false;
                    ui.typing = .{ .set_entry = .{ .id = row.id, .field = field } };
                    ui.text = switch (field) {
                        inline else => |f| @field(row, @tagName(f)),
                    };
                },
                .remove => {
                    s.remote.remove(.{ .section = row.id });
                    set.remove(i);
                    focus(ui, s, i);
                },
                .repeat => {
                    const k = append(ui, s, row.at, row.title) orelse return;
                    const id = set.items()[k].id;
                    set.items()[k] = row.*;
                    set.items()[k].id = id;
                    set.move(k, i + 1);
                    focus(ui, s, i + 1);
                },
                .up, .down => {
                    const to = if (action == .up) i -| 1 else @min(i + 1, set.all().len - 1);
                    set.move(i, to);
                    focus(ui, s, to);
                },
                .count => row.count = (row.count + 1) % (Timeline.Click.most + 1),
                .transition => row.transition = switch (row.transition) {
                    .through => .loop,
                    .loop => .stop,
                    .stop => .through,
                },
                .backup_track => {
                    const start = if (backupIndex(s, row)) |k| k + 1 else 0;
                    row.backup = 0;
                    for (start..s.strips.items.len) |k| if (direct(s, k) and s.strips.items[k].channel.get(2) != 0) {
                        row.backup = s.strips.items[k].module.id;
                        break;
                    };
                    if (row.backup == 0 and start == 0) ui.status = "Add a muted stereo audio track directly to the master first.";
                },
                else => unreachable,
            }
        },
    }
}

pub fn command(ui: *Ui, s: *Session, what: Ui.Command) bool {
    ui.finish(s, true);
    defer ui.mark(s);
    if (ui.set_list.report != null) switch (what) {
        .view_lock => {},
        .map, .set_list, .studio_view, .clip_view, .session_view, .dj_view, .page, .rack, .lab, .stage => dismissReport(ui),
        else => {
            ui.status = "Return to the set list before editing.";
            return true;
        },
    };
    switch (what) {
        .view_lock => {
            if (ui.map.on) Ui.Map.flip(ui);
            Ui.Workspace.toggle(ui);
        },
        .map => if (!ui.navigationBlocked()) Ui.Map.flip(ui),
        .set_list => close(ui, s),
        .delete => if (ui.map.on) {
            _ = Ui.Map.unlink(ui, s);
        } else press(ui, s, .remove),
        .duplicate => press(ui, s, .repeat),
        .rename => press(ui, s, .{ .edit = .title }),
        .undo, .redo => if (!ui.view_locked and s.engine.on_stage.load(.acquire) == 0 and s.engine.queued_section.load(.acquire) == 0) {
            _ = (if (what == .undo) s.history.undo(s) else s.history.redo(s)) catch |err| {
                ui.say(err);
                return true;
            };
            focus(ui, s, index(ui, s));
        },
        .studio_view, .clip_view, .session_view, .dj_view, .page, .rack, .lab, .stage => {
            close(ui, s);
            return ui.set_list.on;
        },
        else => ui.status = "Leave the stage to edit the song.",
    }
    return true;
}
pub fn key(ui: *Ui, s: *Session, ch: u16, mods: Ui.Mods) void {
    if (ui.map.on) {
        if (ch == 0x1b or ch == 'm' or ch == 'M') Ui.Map.flip(ui);
        if (ch == 0x7f) _ = Ui.Map.unlink(ui, s);
        // Stopping comes before everything else.
        if (ch == ' ' and s.engine.playing.load(.acquire)) control(ui, s, .stop);
        return;
    }
    if (ui.set_list.report) |*report| switch (ch) {
        0x1b, 'p', 'P' => return dismissReport(ui),
        'r', 'R' => return press(ui, s, .recheck),
        'j', 'J' => {
            for (std.enums.values(Preflight.Item)) |item| if (report.row(item).section) |id| {
                return press(ui, s, .{ .select = id });
            };
            return;
        },
        0xf700...0xf703 => if (mods.shift) return,
        '\r', 3, ' ', 'b', 'B', '1'...'9' => {},
        else => return,
    };
    switch (ch) {
        0x1b => close(ui, s),
        'p', 'P' => press(ui, s, .preflight),
        0xf700, 0xf702 => if (mods.shift) press(ui, s, .up) else control(ui, s, .previous),
        0xf701, 0xf703 => if (mods.shift) press(ui, s, .down) else control(ui, s, .next),
        '\r', 3 => control(ui, s, .launch),
        ' ' => control(ui, s, if (s.engine.playing.load(.acquire)) .stop else .launch),
        'b', 'B' => control(ui, s, .backup),
        'a', 'A' => press(ui, s, if (mods.shift) .marks else .add),
        'd', 'D' => press(ui, s, .repeat),
        'n', 'N' => press(ui, s, .{ .edit = .title }),
        'k', 'K' => press(ui, s, .{ .edit = .key }),
        'c', 'C' => press(ui, s, .{ .edit = .cue }),
        't', 'T' => press(ui, s, .transition),
        'i', 'I' => press(ui, s, .count),
        'f', 'F' => press(ui, s, .backup_track),
        'l', 'L' => press(ui, s, .lyrics),
        'm', 'M' => if (!ui.navigationBlocked()) Ui.Map.flip(ui),
        0x7f => press(ui, s, .remove),
        '1'...'9' => {
            const pos = ch - '1';
            if (pos < s.time.set.all().len) launch(ui, s, s.time.set.all()[pos].id);
        },
        else => {},
    }
}

pub const draw = @import("show_draw.zig").draw;
