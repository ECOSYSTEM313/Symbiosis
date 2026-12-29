//! Musical defaults for one row of the session grid. Only the defaults are
//! stored in the project. Playback gets its own value copy of the chord part.
const std = @import("std");
const Session = @import("session.zig");
const Harmony = @import("theory").Harmony;
const Scene = @This();

pub const Key = @import("clip").Pattern.Key;
key: ?Key = null,
tempo: ?f32 = null,
follow_chords: bool = false,

pub fn valid(row: Scene) bool {
    if (row.key) |k| if (!k.valid()) return false;
    if (row.tempo) |b| if (!(b >= Session.slowest and b <= Session.fastest)) return false;
    return true;
}

/// Preserve the seed's key so clearing an override or moving the clip out
/// of the scene doesn't have to regenerate (or discard) any edits.
pub fn apply(row: Scene, slot: *Session.Slot, song: *const Harmony) bool {
    if (slot.body != .notes) return false;
    const c = &slot.body.notes.clip;
    const follow = row.follow_chords and song.on();
    const key = row.key orelse if (follow) Key{ .tonic = song.home.tonic, .scale = song.home.scale } else null;
    var changed = false;
    if (key) |k| {
        if (c.native_key == null) {
            c.native_key = .{ .tonic = c.settings.root, .scale = c.settings.scale };
            changed = true;
        }
        changed = changed or c.settings.root != k.tonic or c.settings.scale != k.scale;
        c.settings.root = k.tonic;
        c.settings.scale = k.scale;
    } else if (c.native_key) |k| {
        c.settings.root = k.tonic;
        c.settings.scale = k.scale;
        c.native_key = null;
        changed = true;
    }
    if (follow) {
        if (!c.scene_chords.same(song)) {
            c.scene_chords = song.*;
            changed = true;
        }
    } else if (c.scene_chords.on()) {
        c.scene_chords = .{};
        changed = true;
    }
    if (changed) c.version +%= 1;
    return changed;
}
