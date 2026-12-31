# SynQ

Programs on one network share a tempo and a beat, and play and stop together if they like. Nobody leads. Written in Zig, with no dependencies besides the standard library and libc.

This folder stands on its own, so that it can be given to other programs. Nothing in it knows of Symbiosis. [MIT](LICENSE).

**Status: early.** Two sessions run against each other over the loopback interface in the tests. Two computers, a switch and Wi-Fi were not tried yet. It is for macOS and Linux; Windows has no sockets here yet. Names and packets can still change.

## Use it

Copy the folder, or name it as a dependency:

```zig
const synq = b.dependency("synq", .{ .target = target, .optimize = optimize });
exe.root_module.addImport("synq", synq.module("synq"));
```

```zig
const synq = @import("synq");

const session = try synq.Session.create(alloc, 120); // the tempo while nobody else is there
defer session.destroy(alloc);
try session.start(.{}); // stop() leaves

// In the audio callback. No locks, no memory, no system calls.
session.capture(); // once, before anything is asked
const beat = session.mine.line.beatAt(heard_at); // microseconds, when this buffer is heard
const others = session.mine.peers;
session.setTempo(128, heard_at);
session.setPlaying(true, heard_at);
session.commit(); // once, after the last change
```

- Times are microseconds of `synq.net.now() / 1000`. On a Mac that clock counts from the same moment as the host time of Core Audio. Pass the time at which a buffer is **heard**, with the latency of the output in it.
- `create`, `start`, `stop` and `destroy` belong to one thread, and `capture`, the changes and `commit` to the audio thread. Stop the audio thread from using the session before `destroy`.
- `place` puts a beat at a moment. It only works while nobody else is there.
- When to start, how to line up with a bar and what to do with a song position is up to the program.

`zig build test` runs the tests from this folder.

| File | What is in it |
| --- | --- |
| [session.zig](session.zig) | The session: who is there, what counts, and the way to the audio thread |
| [clock.zig](clock.zig) | How the clock of another computer stands to ours, with the drift between them |
| [net.zig](net.zig) | A clock, datagrams that never wait, and broadcasts |

## Trust

There is no code and no encryption, on purpose, so that a second computer only needs one button. Anyone on the network can join, change the tempo, and start and stop those who listen to that. Leave it off until somebody switches it on, and say so in your program.

Packets that are cut short or make no sense are dropped. A peer only counts from the address where it was found, one address can take at most four of the 16 places, and tempo, beats and times outside a sensible range are not taken.

## Packets

Datagrams begin with `SYNQ`, a byte `01`, a kind and the sender's id as u64. Numbers are little-endian. Times are in the sender's own clock.

| Kind | Name | Body after the id |
| --- | --- | --- |
| `01` | hello | UDP port u16. Broadcast to port 47814 once a second |
| `02` | ping | t0 u64, nanoseconds |
| `03` | pong | t0 u64, t1 u64, t2 u64 |
| `04` | state | tempo stamp, BPM f64, beat f64, its time i64 in microseconds, play stamp, playing u8, its time i64 |
| `05` | bye | |

A stamp is a change number u32, the id of who made the change u64 and its age i64 in microseconds. State goes to each of the others ten times a second, and at once after a change.

- The higher change number wins. With the same number the higher id wins. Among those who have changed nothing, the one who has been there longest wins, so a newcomer takes what is there.
- Who is left alone starts again from change number 0.
- Crystals drift apart, so everybody who has the same stamps follows the beat of the one with the lowest id. Nobody chooses that one, and if it goes, the next one is it.
- Each pair measures the difference of its clocks with pings. The quickest answers count, and the drift between the two is allowed for.
