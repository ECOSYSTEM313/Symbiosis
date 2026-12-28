# Set List and Stage

A set lives on one Symbiosis timeline. Put the songs or sections side by side
in the project so their instruments, audio and mix are ready before you play.
Use [cross-project copy](../README.md#taking-tracks-and-devices-into-another-song)
to assemble material from different projects.

## Rehearse with the practice set

Open [Stage Practice](Stage%20Practice.symbiosis). Choose **View → Set List
and Stage** or press **⌥⌘0**. The practice set uses the metronome and an
empty instrument track so you can play along with your own parts.

1. Press **Return** on **Opening**. After a one-bar count, the tempo climbs
   from 90 to 126 BPM.
2. Select **Break** with the down arrow. Press **Return** while playing.
   The change waits for the next bar. The two-bar break loops until you move on.
3. Select **Return** and launch it. The tempo eases back. **Break reprise**
   goes back to the same music with a different cue.
4. Launch **Outro**. The last two bars play once and the transport stops.
   The **End** marker sets the stopping point.

![Symbiosis showing the stage with its running order and current cue](../src/app/assets/set-list.png)

## Check the set before a show

In Set List, press **P** or click **PREFLIGHT**. Finish MIDI mapping first.
The report opens on the operator's screen and works while the view is locked.
It takes a snapshot. Press **R** or click **RECHECK** after you reconnect
hardware, edit the song or repair a missing file.

![Preflight flags the ending of section 05 and the missing backup in section 02](../src/app/assets/set-preflight.png)

This example uses a copy of the practice set with two deliberate faults
and a simulated eight-output interface. The included project is unchanged.

**FIX** flags a problem such as a muted main output or a section that cannot
launch. **REVIEW** calls out conditions worth checking, including a fallback
output or a laptop running on battery. **INFO** covers optional features such
as an unassigned backup mix. The report never changes routing or starts a
sound test.

| Check | What to verify |
| --- | --- |
| Audio and routing | Confirm the active output, sample rate and buffer size. Check the master, click, cue mixes and direct outputs. A master level of zero is a **FIX**. Look for **CUT** or **DIM** in the mixer. |
| Stage MIDI | Check that the inputs used by mapped pedals and buttons are connected and have **MAP** enabled. Try each control. A mapping can fall back to another enabled port if its named input is missing. |
| Power | Check the Mac's power source. Confirm power to the interface, displays and controllers separately. |
| Transport and sections | Stop recording and turn off external MIDI clock following before launching. Check that loops and stops have a valid end. |
| Backup mixes | Check the assignment, mute, level, routing and playable audio at the start. Rehearse any reported gaps. |
| Audio files and plug-ins | Use **File → Find Missing Sounds** to relink recordings. Repeated uses of one missing file can count separately. Check unavailable devices, failed workers and older saved plug-in states. |

Click **SHOW ROW** beside a section problem or press **J** for the first
flagged section. This selects the row without launching it. **Esc** or
**P** returns to the set. Arrow keys and transport controls, including
mapped pedals and Mixer Space, return to the set and perform their normal
actions.

Preflight inspects the loaded project. It does not reopen files, call into
plug-ins or measure the sound coming out of your speakers. The gap check
samples block, take and loop boundaries up to the next section or marker,
including for **CONTINUE**. A silent recording can pass. Listen through
each backup, including any part you plan to use beyond the section.

## Give performers a separate screen

Choose **Window → Stage Display** (**⌥⌘6**). Move the window to the
performer's screen if needed. The display shows the current section, key,
tempo, bar and beat, cue and next or queued section. You can keep editing
or mixing in the project window. Use that window or your controller to
launch sections and control playback. The display is read-only. With Stage
Display in front, press **⌥⌘L** to guard against accidentally closing it
or recalling another layout. Press it again to unlock the display.

With Set List open and playback stopped, selecting a row prepares its cue,
bar and timed lyrics on both screens. During playback, the large cue stays
with the music. **SELECTED** is a suggestion for the next launch.
**QUEUED** means a launch is scheduled, even if you chose to repeat the
section already playing. During a count-in the display keeps the cue for
the section about to start.

Lyrics attached to timeline notes follow playback. If the timeline has no
timed words, select a grid clip with words before opening Stage Display.
It keeps following that clip when you select another one. If the selected
clip has no words, the display uses the first grid clip with words. To
choose another, close the display, select the clip and reopen it.

With plain project lyrics, open **View → Stage with the Words** (**⇧⌘0**)
in the project window and use the arrows to turn pages on both screens.
Click **LOCK** to keep that view open while you play. Click **LOCKED** or
press **⌥⌘L** to unlock before leaving with Esc. With no lyrics, the
performance cue fills the center of the display.

## Prepare a set

On the timeline use **+ MARK** where a song or section begins. Open **SET LIST**
and use **+ MARKS** to append each marker that has no matching entry. **+ HERE**
adds the current playhead position, or the transport start when stopped.
A set holds up to 128 entries.

Select a row to edit the **name**, **key** and **cue**. Type to replace the
field, press Return to keep the change, or Esc to cancel. The key is a reminder
for the players. It leaves the pitch of the instruments alone.

Use **MOVE UP**, **MOVE DOWN** and **DUPLICATE** to arrange the order. A
duplicate gets its own identity and can carry different text, a different
ending and a separate controller assignment. Moving a timeline marker moves
entries at that position. Deleting the marker keeps the entries at their last
position. Removing an entry leaves the timeline intact.

**IN** cycles through no count, one bar and two bars. The count uses the
meter map and the metronome output. Count-ins apply when starting from
rest. Launching during playback keeps the beat going.

| Ending | What happens |
| --- | --- |
| **CONTINUE** | Playback follows the underlying timeline until you intervene. |
| **LOOP** | The section repeats until you launch another section or stop. |
| **STOP** | Playback stops at the section end unless a new launch takes priority. |

A section ends at the next marker or section start in **timeline order**.
For the last one, the end of the last timeline block sets the boundary.
Add an end marker for any extra bars. A loop or stop needs at least 120 ticks.
The position of a row in the running order never changes a section's length.

During **CONTINUE**, cues follow section starts in timeline order. A
reprise keeps its own cue until playback reaches a later section. The
ending and backup assignment come from the section you launched. Crossing
another section's start only changes the displayed cue.

## Play and navigate

Select a row to prepare it. The large cue stays with the section on air.
Press **▶ GO** on a row to launch it directly. **LAUNCH** plays the selection.
A new launch during playback takes effect at the next bar or the current
loop or stop boundary, whichever comes first. The last request wins.
Launching returns tracks with arranged material to the timeline. The ordinary
timeline loop and start stay saved for when the show ends.

**LOCK** in the main window keeps the stage open and protects the running
order. It also blocks New, Open and DAWproject imports, including file drops.
You can still save, select, launch, stop, switch to backup and page through
lyrics. Quitting while a locked song plays asks first. Going to another project
version waits until the show has stopped and the view is unlocked. Files dropped
on the stage are refused. Stop the show and unlock to edit. **LYRICS** shows the project's words.
Lyrics attached to notes follow the timeline. **CUES** returns to the section text.

| Keyboard | Action |
| --- | --- |
| **Arrows** | Select the previous or next row |
| **Return** | Launch the selected row |
| **1–9** | Launch one of the first nine rows |
| **Space** | Stop playback or launch from rest |
| **B** | Switch to the backup mix or back to the live mix |
| **P** | Open or close preflight. **R** rechecks and **J** selects the first flagged section |
| **L** | Switch between cues and lyrics |
| **A**, **Shift+A** | Add the playhead position or add markers |
| **N**, **K**, **C** | Edit name, key or cue |
| **I**, **T**, **F** | Cycle count-in, ending or backup track |
| **Shift+arrows**, **D**, **Delete** | Move, duplicate or remove the selection |
| **M** | Enter or exit MIDI mapping |
| **⌥⌘L** | Lock or unlock the view |
| **Esc** | Cancel typing, leave mapping or leave the unlocked stage |

For hands-free control, turn on **MAP**, click a section or one of the five
bottom buttons, then move a pedal or press a controller button. End **MAP**
before playing. **Space** still stops a song that is running. Mapping a row launches that section even if you move it.
Mapping **NEXT** selects the next row and leaves the launch to you. Select a
mapped target in **MAP** and press Delete to unlink it.

Finish recording and turn off external MIDI clock following before launching.
A playing DJ deck is independent of the song transport. The stage **STOP**
control stops the song. Pause live decks separately.

## Rehearse the backup

1. Put a continuous stereo recording of the show on an audio track, aligned
   with the timeline. Route the track channel straight to the master, outside
   a group. Mute it and set a suitable level. Keep the channel mute free of
   automation.
2. Stop the show. On each section, cycle **BACKUP** to that track. Verify
   the material at the start and through the end of each section. Use
   **File → Find Missing Sounds…** for moved recordings.
3. Launch the section and press **BACKUP MIX**. Symbiosis brings up the
   assigned channel and fades the other mixer channels down. The master
   stays in the signal path. Press **LIVE MIX** to return. The original
   mute, solo and fader settings remain intact.
4. Test both directions in rehearsal, including late switches. The check
   looks at the playing take at the instant you switch. A later gap or
   silent passage in the recording will sound silent. A new section launch
   or a stop clears the backup. Return to the live mix or stop before
   leaving the stage.

## Save and verify

Save in `.symbiosis` format to keep the set and MIDI assignments. Projects
with set lists or stage mappings use format 20 or later. Earlier projects remain
readable. Undo, redo and project versions retain the running order. DAWproject
export transfers timeline markers and reports that stage settings stay local.

Run `zig build test-app -- preflight` for the operator checks. Run
`zig build test-app -- 'set list'` and `zig build test-app -- 'stage transport'`
for the software checks. They exercise 7/8 count-ins, tempo ramps, launches on
stop boundaries, simulated controller traffic and rendered audio. Rehearse the actual pedal, interface and monitor routing before a show.

Run `zig build test-app -- display` for window placement, layout recall and
pointer targeting. To rehearse with the displays you’ll use on stage, open
[Stage Practice](Stage%20Practice.symbiosis) and try these checks before the show.

1. Put **Stage Display** on the performer’s screen and **Mixer Window** on
   the operator’s screen. Save the layout in a free slot. Lock Stage and
   check that **⌘W** leaves it open.
2. While stopped, select **Break** in Set List. Check that Stage shows the
   cue for **Break**. Select **Opening**, focus the Mixer and press **Space**.
   Both screens should show **Opening** through the count-in.
3. During **Opening**, focus Set List and press **Return** on **Opening**
   again. Check that Stage shows **QUEUED** for the repeat until the next
   bar. Let playback continue into **Break** and check that the cue changes.
4. During rehearsal, disconnect the performer’s display. Check that you
   can reach the windows on the remaining screen. **Window → Bring All
   Windows Back** also recovers plug-in editors. Reconnect the display,
   unlock Stage and recall the saved layout.
