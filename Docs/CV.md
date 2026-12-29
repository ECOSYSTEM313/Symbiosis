# CV In, CV Out and oscillator tuning

To play the rack from a modular system, start with [CV In](#play-the-rack-from-an-external-sequencer).
To [tune a hardware oscillator](#tune-an-oscillator), set up and measure the
pitch output first.

Use **Modules → Utilities → CV Out** in Rack for each signal you want to send. A module
writes to one of eight buses, A through H. **AUDIO → CV** connects those
letters to individual line outputs on the same interface that plays the song.

[Open CV Practice](CV%20Practice.symbiosis) to inspect the wiring with
everything disarmed. The project has an empty MIDI clip, one voice and six
CV Out modules. It produces no sound at the master.

![CV Practice in Rack with the calibration panel open on a simulated interface](../src/app/assets/cv-out.png)

## Before you connect anything

**Keep the selected outputs disconnected from speakers, headphones and
instruments during the meter tests.** Check the cabling and every route inside
the interface, including headphone mixes and monitor mirrors. Use the
manufacturer's instructions for DC coupling, the correct cable and testing
with a DC voltmeter. The software cannot identify what is plugged into a
jack or inspect an interface's internal mixer.

Channel numbers on the computer can differ from the labels on the panel.
For example, the [ES-9 manual, page 6](https://www.expert-sleepers.co.uk/downloads/manuals/es9_user_manual_1.3.pdf#page=6)
describes a default headphone mix that includes 3/4 and modular outputs on
9–16. Symbiosis excludes 1–8 on devices it recognizes as ES-9s. Users can
change that device's internal routing. Verify it even if the numbers match.

## Set up the interface

1. Stop playback and recording. In **AUDIO**, set **PLAYS THROUGH** to a
   named external interface. Use another device for macOS sound and alert
   outputs. Match the project and interface sample rates.
2. Open **CV** and click **USE FOR CV**. Choose a bus and use the arrows to
   assign a spare physical output. Repeat for the other buses. Leave unused
   buses at **OFF**. Pick all the channels before arming any of them.
3. Check the DC capability, gain setting and actual routing of every chosen
   output. Click **I VERIFIED THE DC OUTPUTS**. This reserves those sockets.
   Keep the entire stereo pair free of master, click, browser, direct audio
   and cue assignments. Two CV buses may use the two sides of a pair.

Symbiosis checks the selected device identity, output count, active streams,
reported terminal types, channel labels and one-to-one channel map. It
accepts eligible line channels from 3 through 64 on USB, Thunderbolt,
FireWire and PCI interfaces. It excludes the preferred stereo pair, known
speaker, headphone and digital destinations, virtual and aggregate devices,
Bluetooth and displays. An interface with ambiguous channel information may
have no eligible outputs. See [Apple's AUHAL note](https://developer.apple.com/library/archive/technotes/tn2091/)
for how device and application channels relate.

## Measure each jack

1. Connect only the meter to the selected line. **TEST -50%** and
   **TEST +50%** send raw negative and positive half-scale samples for up to
   five seconds each. They bypass the musical voltage limits because the
   conversion is still unknown. They require stopped playback and all buses
   disarmed. Clicking a test again stops it. Changing the bus or leaving
   setup cancels a running test and clears verification.
2. Enter each signed reading in millivolts with the step buttons. For
   example, a reading of −4.975 V goes in as −4975 mV. Use your own readings.
   If a value drifts toward zero or you cannot verify polarity, stop here.
3. Set **LOW LIMIT** and **HIGH LIMIT** within both the measured range and
   the receiving instrument's documented input range. Use zero as the low
   limit for a unipolar destination. The closed interval must contain zero.
   Symbiosis rejects reversed readings, excess offset, impossible limits and
   settings outside ±10 V. A clipped pitch signal will stop tracking.
4. With only the meter attached, arm one bus, verify zero at rest and test
   its working levels. For pitch, check that notes an octave apart differ by
   one volt. Stop playback and use **CV ALL OFF** before changing cables.
   Check the receiving module and connect it only after these checks.
   Verify and arm the intended buses again for the performance.

The conversion uses a straight line through the two measurements. The
average is the output offset in mV. The positive reading minus the negative
reading gives mV per full-scale sample. Both measurements must have a
magnitude of 250–6000 mV. Offset must be within 100 mV and 5% of the span.
Repeat calibration after changing levels, cabling or interface configuration.

## Play the practice rack

Start the transport and play notes on the **Modular CV** track or record your
own clip. Each row below is an independent CV Out module.

| Bus | Mode | Signal |
| --- | --- | --- |
| A | Pitch | 1 V per octave. **ROOT** sets the MIDI note at 0 V, initially 60. |
| B | Gate | High while the selected voice's gate is at least 0.5. |
| C | Mod | Mod wheel from Voices, multiplied by **LEVEL V**. Try a bipolar LFO here. |
| D | Clock | Four pulses per quarter note. **PPQN** ranges from 1 to 48. |
| E | Run | High during playback. |
| F | Reset | A 5 ms pulse on start, timeline jumps and loop returns. |

Use matching **VOICE** numbers for pitch and gate. **LEVEL V** sets the
high level for gate, clock, run and reset. The default is 5 V. The output
limits apply to every mode. Clock follows the tempo map including ramps.
If two modules claim the same letter, the bus returns toward zero until the
conflict clears.

## Play the rack from an external sequencer

[CV In Practice](CV%20In%20Practice.symbiosis) takes pitch on input 1 and
gate on input 2. A gate opens the envelope and amp so you can hear the sine
oscillator. Start with the volume low. The rack needs no CV outputs. Its
empty clip stays silent without live input.

![Simulated inputs driving an oscillator, envelope and amp in CV In Practice](../src/app/assets/cv-in.png)

1. Check the input specifications and the instrument's output range before
   connecting any cables. **Pitch, sustained gates and slow modulation need
   DC-coupled inputs.** Disable DC blocking on those channels and remove
   them from direct monitoring. A DC-capable output tells you nothing about
   the inputs. For example, the [ES-9 manual, pages 6 and 9](https://expert-sleepers.co.uk/downloads/manuals/es9_user_manual_1.3.pdf#page=6)
   describes inputs at roughly ±10 V full scale and a switchable DC filter.
2. Stop playback and recording. In **AUDIO → CV → IN + TUNE**, select the
   external interface by name under **LISTENS TO**. Click **ENABLE CV IN**.
   Allow audio input access when macOS asks. An input-only device works.
   **MONO RETURN** selects the oscillator tuning input independently of
   the channels in the rack.
3. In **Modules → Utilities**, add **CV In** for each signal. Choose its
   **INPUT** from 1–64. Set **FULL V** to the number of volts at positive
   full scale at your chosen gain. **ZERO mV** adds a signed correction.
   The header shows the channel, current voltage and **GATE** when open.
   **PEAK** indicates an input at or near full scale. For example, if a
   known 0 V source reads 0.012 V with zero trim, set **ZERO mV** to −12.
   Shift-drag for fine changes. Check a second known voltage to verify
   the scale. These settings act on digitized samples. They cannot protect
   the physical input from excess voltage.
4. Connect each output to a rack jack. Use **DISABLE CV IN** to disconnect
   the control signals. A device change or project replacement also clears
   input permission. A gap in the stream suppresses the controls until
   fresh samples arrive. An unplugged analog cable can still read as 0 V
   or noise while its interface is running.

| Jack | What the rack receives |
| --- | --- |
| Pitch | 1 V/octave with **ROOT** as the MIDI note at 0 V, initially 60. |
| Gate | Opens at **GATE V** and closes at half that value to prevent chatter. |
| Mod | Bipolar, with ±**RANGE V** giving ±1. Larger values are clipped. |
| Env | Smoothed magnitude of Mod, with separate **ATK MS** and **REL MS**. |
| Volts | The signed sample multiplied by **FULL V**, plus **ZERO mV** in volts. |

### Modulate a built-in control

Open [CV Modulation](CV%20Modulation.symbiosis) and hold a note on a MIDI keyboard. The internal LFO already moves two controls. Once you have configured CV In above, its **Mod** output also moves the filter's **RESO** knob. Click the yellow dot on **RESO** to see the connection and adjust **DEPTH**. Try a negative value to reverse the response.

Use **CABLES → PARAM CV** in Rack to compare the internal LFO with the live input. Switch a route off to hear the base setting again. This preserves its endpoints and depth. To use another control, drag **Mod** or **Env** from CV In onto a highlighted knob or choice. Live input is disabled when opening a project and during offline export.

## Tune an oscillator

![IN + TUNE showing a simulated pitch correction ready for review](../src/app/assets/cv-tune.png)

This measures one **1 V/octave** oscillator and its pitch output together.
A voltmeter is still required for the electrical setup above. The input here
carries audio, so a normal line input can serve as the return.

1. Finish the meter tests, use **ALL OFF**, and disconnect the meter.
   Connect the verified pitch output to the oscillator's pitch input. Use a
   modular output module to bring the oscillator audio down to the interface's
   line level. See the [CV Tools hardware guidance](https://help.ableton.com/hc/en-us/articles/360004966139-CV-Tools-Overview-Technical-FAQ).
   Keep the return out of monitor mixes. Use a single sustained tone with
   modulation off and allow the oscillator to warm up.
2. Stop playback and recording. Leave every bus disarmed. Select the bus,
   recheck its route and verify the DC outputs. Its measured limits must
   cover 0 to +1 V. Under **IN + TUNE**, enable the named input, select the
   **MONO RETURN** and check for **SIGNAL**. Reduce the return level if it
   reads **PEAK**.
3. Set **ROOT** to the same MIDI note as CV Out, between 13 and 93.
   Tune the oscillator within 45 cents of that note at 0 V using A4 = 440 Hz.
   Click **START TUNE**. Symbiosis sends 0, +0.5 and +1 V, then checks a
   corrected note three semitones above the root. The four stages take
   about 2.6 seconds. The selected return is muted in the rack during the
   sweep. **ALL OFF**, leaving setup, starting playback or losing the
   return cancels measurement.
4. Review the proposed volts per octave, offset and verification error.
   **APPLY** stores the correction for that physical output on this Mac.
   **DISCARD** keeps any previous correction. **CLEAR FIT** removes it.
   Only Pitch uses the correction. All modes retain their voltage limits.
   Return to **OUT SETUP** and arm the bus when ready to play.

The sweep rejects silence, clipping, unstable notes, slopes outside
0.9–1.1 V/octave, offsets beyond ±50 mV and midpoint or verification errors
above four cents. The verification error describes one test note. Check
other octaves by ear or with **North Tuner**. Changing either meter reading
clears the saved correction. Clear it and tune again when you change
oscillators, channel gain or pitch settings.

## Stop and recall

- Transport stop returns an armed line to calibrated zero over 3 ms.
  **CV ALL OFF** immediately cuts the digital signal and clears verification.
  It remains available on the locked stage. A disarmed interface can still
  have its own analog offset. CV In has its own **DISABLE CV IN** button.
- Device or routing faults disarm CV. The audio fallback receives no CV.
  Reconnect, check the device and verify again. A confirmed socket stays
  reserved for this open device even after disarming. To use it for audio,
  disconnect the modular cable first and change the bus assignment to **OFF**.
- The audio preferences on this Mac remember one CV interface, its bus
  assignments, measured levels and accepted oscillator corrections. Songs
  and presets carry the module settings. They cannot grant permission to
  use the hardware. A project or version change that rebuilds the rack
  requires fresh verification.
- Songs with muted cables or CV routed directly to device controls use native
  format 22. Other songs using CV In, CV Out or a legacy voltage cable on
  **Audio out** still use format 21. Old cables remain visible as inactive inputs.
  Repatch them to **CV Out**. Physical audio receives a 5 Hz DC blocker and
  a sample ceiling before CV is written. CV Out never goes to the master,
  headphone mixes, recordings of the digital mix or exported files.
  To capture an instrument played by CV In, record its audio live.

## Verification status

Run `zig build test-app -- 'CV'` for the simulated checks. They cover
timing, level conversion, gate thresholds, input loss, route conflicts,
project recall, locked controls and export isolation. A simulated oscillator
feeds audio back through the input buffers to check the sweep, verification,
review and application of a measured pitch correction. Physical levels,
routing, latency and tracking still need a compatible interface, a meter and
a real oscillator.
