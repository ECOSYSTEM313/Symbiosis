# Nearby: Bluetooth, Ethernet, Wi-Fi and USB

Symbiosis reaches instruments, controllers, [tablets](TABLETS.md) and other computers without a MIDI cable. Open **MIDI**, then **NEARBY**.

| Way | What goes over it |
| --- | --- |
| Bluetooth LE MIDI | Notes, clock and SysEx with any instrument that follows the standard |
| Bluetooth LE, Symbiosis control | Knobs, faders, steps, scenes and transport, with names and values coming back |
| Ethernet or Wi-Fi, Symbiosis control | The same, and short MIDI messages |
| USB, Symbiosis control | The same, with a tablet or phone |
| Ethernet or Wi-Fi, song clock | Tempo, song position, play and stop from a leader to computers that run Symbiosis |
| Ethernet or Wi-Fi, [jam](#jam) | Tempo, beat, play and stop between computers, with no leader |

This page is for those who build a controller. The [guide](GUIDE.md#nearby) explains the panel. The code is in [src/control](../src/control) and has no dependencies besides libc for the network part.

## What was tried, and what was not

The messages, the clock and the network ran between two sides on one computer, over its loopback interface. The Bluetooth part ran against stand-ins for the objects of macOS, and every method it calls was found in the installed framework. The board code compiles for Cortex-M4 and RISC-V, and a C program that links it ran on a Mac.

Still open:

- No Bluetooth instrument or board was connected. The permission prompt of macOS was not seen either.
- No second computer, switch or Wi-Fi network was used, for the clock or for a jam. How tight the clock stays on real Wi-Fi is not measured.
- Symbiosis hands the MIDI of a device over to macOS and keeps its own connection open for control. Apple's header describes closing that connection at the end of the hand-over. A device with both services is the first thing to try.
- No tablet hung on a USB cable. The services of Apple and Android were played by stand-ins.
- The network side of the C kit was run from Zig tests, not from a C program on a board.
- The Linux and Windows players do not use any of this yet.

## Trust

**On the network, whoever gives orders or gives the clock has to show that they know a code. Nothing is encrypted.** The controller makes the code once and shows it. Somebody types it into **NEARBY** on the computer. It never travels. So a stranger on the network can neither pretend to be your controller nor give orders to it, nor slip words into a connection, but can read what is said. A stranger can also get in the way: hold a controller's number while it is switched off, or cut a connection. Symbiosis makes that harder: a controller or leader that it knows only counts from the address where it was found, and one address can take at most four places in the list. So a device whose address changes is found again only after about six seconds.

A computer that leads shows a code too, and a follower types it once. It takes the clock and the pulses only with the leader's mark, and the leader sends them only to who has marked the question with the same code. Somebody who records packets and sends them again can still take up places among the followers, but moves no clock.

The network is off until someone switches it on, and it opens no way in for orders: Symbiosis calls the controllers that somebody chose in the list, and accepts no connections itself. The one exception is a [jam](#jam), which has no code. Controllers do listen, and so does the [tablet app](TABLETS.md#trust).

Bluetooth uses whatever pairing the device asks for. The control service itself does not require any, and no code.

### The handshake

It happens over TCP and the USB cable, in front of the frames below. Each message has its length in front, like a frame.

1. The controller says `SYMP`, a byte `01` and 16 random bytes `nc`.
2. The computer answers with 16 random bytes `nh` and the proof `"computer"`.
3. The controller checks it, and answers with the proof `"controller"`. A wrong proof ends the connection without an answer.

A proof is the first 16 bytes of HMAC-SHA-256 over the words, a zero byte, `nc` and `nh`, keyed with the twelve characters of the code. After that each direction has its own key, made the same way from `from the computer` or `from the controller`, and every frame is followed by 10 bytes of HMAC-SHA-256 over the number of the frame in that direction, as u64 from 0, and the frame. The length counts them. [seal.zig](../src/control/seal.zig) is the whole of it, and needs no allocation and no system calls.

## Frames

A frame carries messages in either direction. All numbers are little-endian, booleans are one byte, and the fields of a message follow each other without gaps.

```
frame    counter:u8  message...
message  kind:u8  length:u8  body[length]
```

- The counter goes up by one with every frame, separately for each direction, and wraps at 256. It begins at 0 with a new connection.
- Skip a kind that you do not know, and ignore bytes behind the fields that you know. That is how later versions add things.
- A frame has 20 to 244 bytes at the most, depending on what the connection carries.
- If a frame is missing, send `again`. Symbiosis then says everything once more.

### From the controller

| Kind | Name | Body |
| --- | --- | --- |
| `01` | hello | version u8 = 1, oldest usable version u8 = 1, wants u8 |
| `02` | again | |
| `03` | name | UTF-8, what the list shall call the controller. Optional, right after hello |
| `10` | press | 0 play, 1 stop, 2 toggle, 3 panic, 4 previous track, 5 next track, 6 launch, 7 step sequencer |
| `11` | scene | index u8, 0 to 15 |
| `12` | set | bank u8, slot u8, value u16 |
| `13` | turn | bank u8, slot u8, steps i16. 128 steps are the whole way |
| `14` | level | channel u32, value u16 |
| `15` | nudge | channel u32, steps i8 |
| `16` | mute | channel u32 |
| `17` | select | channel u32 |
| `18` | bank | index u8, 0 to 3 |
| `19` | mixer bank | by i8 |
| `1a` | step | place u16, step u8, 0 to 15 |
| `1b` | step page | by i8 |
| `1c` | lane | by i8 |
| `20` | midi | status u8, data u8, data u8. Unused bytes are 0 |

`wants` has one bit for each part that the controller can show: 1 knobs, 2 mixer, 4 steps, 8 names, 16 meters. The state of the song always comes.

### From Symbiosis

| Kind | Name | Body |
| --- | --- | --- |
| `81` | welcome | version u8, accepted u8 |
| `82` | host | UTF-8, the name of this computer |
| `90` | song | playing u8, muted u8, track u16, its channel u32, master channel u32 |
| `91` | levels | track u16, master u16 |
| `92` | scenes | filled u16, playing u8 |
| `93` | banks | knobs u8, mixer u8, number of mixer banks u8 |
| `94` | slot | index u8, kind u8 (0 empty, 1 knob, 2 fader, 3 button), value u16 |
| `95` | strip | index u8, channel u32, level u16, muted u8 |
| `96` | steps | place u16, enabled u8, page u8, pages u8, usable u16, on u16 |
| `97` | cursor | step u8 |
| `98` | meters | output u8, input u8. 100 is full scale |
| `9f` | text | what u8, whole length u8, offset u8, bytes |

Values run from 0 to 65535. 255 stands for no scene and no step. Texts are UTF-8 with up to 48 bytes and may come in pieces: 0 track, 1 knob bank, 2 lane, 3 to 10 names of the knobs, 11 to 18 their values, 19 to 26 names of the mixer strips.

### Rules that keep both sides together

- The controller says what somebody wants, and Symbiosis says how things are. Show what comes back.
- Only differences are sent. A slow connection skips values in between and ends at the right one.
- After `set` or `level`, that control gets nothing back for 400 ms, so a motor fader does not fight the finger. Then the true value comes. A changed mute lamp does not wait.
- `place` belongs to the clip, page and sound that the steps show. Return the last one you received with each `step`. Symbiosis ignores a step whose place is out of date, so a late press cannot change another clip.
- While the view is locked, steps are ignored. Knobs, mixer and transport go on.
- Notes that a controller holds end when its connection is lost.

## Bluetooth LE

| | UUID | Property |
| --- | --- | --- |
| Control service | `4AD2E086-AA07-437C-BBBF-E5861ABF1A50` | |
| Events, from the board | `159D36C7-37F5-4245-B223-59A4E4C67E41` | Notify |
| Mirror, to the board | `D56149CC-B5DD-4612-AB21-B77FD8439518` | Write without response |
| MIDI service (standard) | `03B80E5A-EDE8-4B33-A751-6CE34EC4C700` | |
| MIDI data (standard) | `7772E5DB-3868-4112-A1A9-F2669D106BF3` | Read, notify, write without response |

One value holds one frame. The board is the peripheral and advertises one or both services. It sends `hello` once Symbiosis has subscribed to the events. Send notes over the MIDI service, since macOS turns that into a normal MIDI port.

The hand-over of MIDI to macOS needs macOS 13. On macOS 12, connect the instrument in **Audio MIDI Setup > MIDI Studio > Bluetooth**.

## Ethernet and Wi-Fi

IPv4 only. All devices have to be in the same network, on one switch or one Wi-Fi. Guest networks and some access points keep devices apart from each other, and then nobody is found.

**Finding.** Everyone sends a datagram to the broadcast address, port 47813, about once a second. Datagrams begin with `SYM1`, followed by a frame. A device that was not heard for six seconds is gone.

| Kind | Name | Body |
| --- | --- | --- |
| `01` | announce | id u64, leads u8, UDP port u16, TCP port of the controller u16 or 0, name |
| `02` | ping | id u64, follow u8, lost u8, t0 u64 |
| `03` | pong | id u64, leads u8, t0 u64, t1 u64, t2 u64 |
| `04` | pulses | id u64, number of the first u32, then 12 bytes for each pulse |
| `05` | bye | id u64 |

A ping that asks to follow, and the pong and pulses of a leader, have 10 more bytes behind the frame: HMAC-SHA-256 over all the bytes before them, `SYM1` included, cut off. The key is HMAC-SHA-256 with the code over `clock` and the id of the leader as u64. Without a mark that fits, a ping adds no follower, and a pong or pulses are not taken. A follower also takes a pong only for a question that it has asked and not heard answered.

The id must stay the same for the life of a board, or Symbiosis does not know it again.

**Bonjour.** iPadOS does not let apps send broadcasts without a permission from Apple. Controllers can register `_symbiosis._tcp` instead. The TXT record holds `id=` and the id in 16 hexadecimal digits. This only works with a Mac on the other side.

**Control.** The controller listens on the TCP port that it announced. Each frame has its length in front, in one byte. After the [handshake](#the-handshake) the controller sends `hello`.

**Clock.** One computer leads and up to 16 follow. The leader sends the pulses of its MIDI clock, 24 for each beat, with the time at which each one is heard. Song position, start, continue and stop go the same way. A pulse is a time u64 in nanoseconds, a MIDI status u8, a flag u8 for pulses that only tell a newcomer where the song is, and a song position u16.

- Each pulse travels in up to 16 packets, so lost ones rarely matter. After a longer gap, the follower asks for the position.
- Pings compare the two clocks, and the quickest answers count. The follower plays each pulse when it is due by its own clock, so an uneven network does not move the beat.
- **LATER BY** has no effect on this clock.

This clock has a leader and carries the place in the song. If nobody should lead, use a [jam](#jam).

## Jam

A jam shares tempo, beat and, if switched on, play and stop. Nobody leads, and there is no code: anyone on the network can join and change them. Encryption and a code are both missing on purpose, so that a second computer only needs one button. It is off until someone switches it on. It can never reach the song itself.

Datagrams begin with `SYMJ`, a byte `01`, a kind and the sender's id as u64. Numbers are little-endian. Times are in the sender's own clock.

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
- Each pair measures the difference of its clocks with pings, the same way as above. The estimate also allows for the drift between the two.

The code is [jam.zig](../src/control/jam.zig) for the network and [rack/jam.zig](../src/rack/jam.zig) for the engine. The audio thread only takes and leaves whole snapshots, without a lock.

## USB

There is no protocol of its own for the cable. While **NETWORK** is on, Symbiosis asks every second or so which tablets hang on this computer. It asks `usbmuxd`, the service of macOS for iPads and iPhones, and `adb` on port 5037, if somebody has started that. If you connect one, that service opens a way to TCP port 47813 on the tablet. From there on, the bytes are the same as on the network. The id is made from the serial number of the device, so the same tablet comes back.

## Firmware

```
zig build control-kit -Dtarget=thumb-freestanding-eabihf -Dcpu=cortex_m4 -Doptimize=ReleaseSmall
```

This writes `zig-out/lib/symbiosis-control.o`. Link it with your firmware and include [symbiosis_control.h](../src/control/symbiosis_control.h). `symbiosis_control_name` says what the list shall call it. The kit allocates nothing, makes no system calls and expects to be called from one task. The radio or the network stack stays yours. Over Bluetooth use `symbiosis_control_begin`, `_receive` and `_next`. Over the network use `symbiosis_lan_begin`, `_receive` and `_next` instead, which do the [handshake](#the-handshake) and the marks. `symbiosis_lan_code` makes the code that the board shows. The board needs random bytes for the code and for every connection, from the generator of its chip.

```c
#include "symbiosis_control.h"

static void flush(void) {
    uint8_t frame[SYMBIOSIS_CONTROL_MOST];
    size_t n;
    while (radio_has_room() && (n = symbiosis_control_next(frame, radio_payload())) > 0)
        radio_notify(frame, n);
}
void on_subscribed(void) {
    symbiosis_control_begin(SYMBIOSIS_WANTS_KNOBS | SYMBIOSIS_WANTS_NAMES);
    flush();
}
void on_written(const uint8_t *frame, size_t n) {
    symbiosis_control_receive(frame, n);
    for (int part; (part = symbiosis_control_changed()) >= 0;) draw(part);
    flush();
}
void on_knob(uint8_t slot, int16_t steps) {
    symbiosis_control_turn(slot, steps);
    flush();
}
void on_disconnected(void) { symbiosis_control_end(); }
```

`radio_has_room`, `radio_payload`, `radio_notify` and `draw` are yours. `radio_payload` is the ATT MTU minus 3.

## Tests

- `zig build test-control`: frames, lost and broken input, clocks, two sides on the loopback interface, two jams against each other, and the services for USB as stand-ins.
- `zig build test-tablet`: a tablet that takes over a real song.
- `zig build test-app -- earby`: a controller that plays a real song, the Bluetooth part against stand-ins, saved devices and the panel.
