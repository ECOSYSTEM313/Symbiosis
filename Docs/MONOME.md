# Playing Symbiosis with monome Grid and Arc

Use Grid to launch clips and Arc to mix the first four tracks. The [macOS bridge](Connect%20monome.command) connects one selected serialosc device to a pair of virtual MIDI endpoints. The controller keeps its current OSC prefix and rotation.

## Connect

1. Install [serialosc for macOS](https://github.com/monome/serialosc/releases) and the Apple Command Line Tools. Connect the controller by USB and close any other program using it.
2. Double-click **Connect monome.command** in Docs. Terminal lists local devices. Type the number beside the one you want and press Return. An empty answer cancels.
3. Open Symbiosis. In **MIDI**, enable **MAP** for the matching input and **LIGHTS** for its output. Choose the profile below if automatic detection is off.
4. Keep the Terminal window open. For Grid and Arc together, run the launcher again in another Terminal window and choose the other device.

| Controller | Port in Symbiosis | Surface profile | Controls |
|---|---|---|---|
| Grid 64 | Symbiosis monome grid | monome grid | 8 tracks by 8 scenes |
| Grid 128 | Symbiosis monome grid 128 | monome grid 128 | 16 tracks by 8 scenes |
| Grid 256 | Symbiosis monome grid 128 | monome grid 128 | Upper eight rows by default. Use `--lower` to choose the lower eight. |
| Arc | Symbiosis monome arc | monome arc | Turn for volume. Where encoder presses are available, press to mute. Two-ring units control tracks 1–2. Four-ring units control tracks 1–4. |

A Grid column represents a track. The top row launches the first scene's clips individually. The bridge turns an 8 × 16 portrait layout clockwise into the same logical 16 × 8 surface. LED brightness follows the DAW. On a classic on/off Grid, use `--binary`.

**Disconnect** by pressing **Control + C** in the corresponding Terminal window. The bridge releases held controls, clears the LEDs it used and restores the previous serialosc port while it still owns the connection. A new owner keeps its route. After an unplug or a force quit, reconnect the device and run the launcher again.

## Terminal options

Run these commands from the Symbiosis project folder. Replace `SERIAL` with an ID from the list. The list command leaves all routes unchanged.

```sh
"Docs/Connect monome.command" --list
"Docs/Connect monome.command" --connect SERIAL
"Docs/Connect monome.command" --binary
"Docs/Connect monome.command" --lower
```

The bridge communicates only over IPv4 loopback. Discovery uses the [serialosc protocol](https://monome.org/docs/serialosc/osc/) on UDP port 12002. Device messages must come from the selected device's port. A device currently routed to another machine is left alone.

## MIDI map and checks

All MIDI messages use channel 1. Grid notes start at zero at the upper left of the chosen region and advance by row, with a stride of 8 or 16. A press sends velocity 127. A release sends Note Off. DAW Note On velocities map to 16 LED levels, including off. Arc turns send relative two's-complement CC 16–19. Arc pushes use notes 20–23. Feedback on CC 16–19 is absolute, from 0 to 127, and lights the ring.

Run the offline check without a controller or serialosc service.

```sh
"Docs/Connect monome.command" --self-test
```

The check exercises discovery messages, key and encoder routing, LED packets, malformed input and releases. Hardware behavior remains unverified. For the first live pass, test the four Grid corners, a queued clip, one turn and press per Arc ring, and the return to your previous serialosc route after Control + C.
