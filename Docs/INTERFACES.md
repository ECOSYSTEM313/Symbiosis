# Recording across audio interfaces on Mac

Open **Window → Studio Consoles** (**⌥⌘I**) and choose **Interfaces**. The same window is available in **Settings → Audio**. Choose a playback device in Audio settings first. You can keep the WING as your monitor mixer while recording from the other interfaces.

For a single WING, choose **WING RACK → AUDIO** for [mono or stereo USB recording ranges](CONSOLES.md#choose-usb-recording-channels) and [main and cue playback](CONSOLES.md#hear-playback-without-replacing-your-synth-inputs). **INTERFACES** creates mono tracks across a group. Keep the group selected when recording several interfaces together. **USE INPUT** on the desk page selects that single device.

For a single [Roland SH-4d](SH-4D.md), use **Settings → SH-4d** to add stereo pairs with part names or select its stereo output.

## Build the input list

1. **Start with the transport stopped.** In **Sources → Devices**, click **+** beside the interface you want as the main clock. Add up to seven others at the same sample rate, with up to 256 input channels total. Symbiosis keeps playback on your current output. Check it again if you disconnect that device.
2. **Already have a Mac aggregate?** Open **Mac Groups → Review** to see its saved order. Reconnect any missing devices. **Copy Order to Draft** copies the input order, skipping output-only devices. It leaves your existing aggregate intact. The first input device in the draft sets the clock. Check the primary shown in the review and use **^** to move a device earlier if needed. Changing order changes track input numbers.
3. **Choose clocking.** Leave **Auto Drift Correction** on for independent USB interfaces. Symbiosis asks Core Audio to correct the clocks of the followers. Switch to **Shared Hardware Clock** only after all devices have a common clock and report sync. This switch disables software drift correction. It does not configure a device's hardware clock source.
4. **Click Use Inputs.** With multiple devices, Symbiosis creates a private Core Audio aggregate. The old input stays selected until macOS confirms the new order, clock settings, rate and channel count. A single source uses the regular input selector. There is no automatic change to your Mac's system defaults.
5. **Choose what to record.** Select a row, then set **First** to the first local input and **Tracks** to the number of consecutive mono tracks. **Suggest**, **All** or **None** changes only the selected row. Check the suggested ranges against your actual patch. A device's full width still counts toward the next row's **DAW In** numbers. Press **Add … Mono Tracks** once. Existing track numbers are unchanged. The new tracks are unarmed with monitoring off. One Undo removes the batch.

![Studio Consoles showing a simulated 92-input studio with 54 selected recording tracks](../src/app/assets/interface-sources.png)

## Measure and correct a timing difference

1. With two or more inputs in the active group, choose **Alignment**. Pick a **Ref Input** on each device by its local number. Feed the same dry, continuously varying sound to those inputs. Keep it playing through the check.
2. Press **Check Signal**. Grant microphone access if macOS asks. Check that every reference meter moves without clipping. This check emits no test sound. It creates no extra monitoring path.
3. Press **Auto Align** while stopped. Symbiosis measures two independent 8,192-frame windows of the raw references. Both must produce a clear match and agree within one sample. Silence, ambiguous matches, interruptions and excessive delays leave the previous correction in place.
4. Check **Active Delay**. Earlier devices are held back to match the latest input. The same delay is applied to all channels of a device, before recording and software monitoring. The maximum spread is 2,048 input frames, about 42.7 ms at 48 kHz. **Driver In** shows the driver's estimate only. It is not added again to the measured difference.
5. Use **Stop Check** and record a short test. **Reset Delays** clears the additional holds. **Save** a preset to retain the measured values. Repeat the check after changing a buffer size, routing, sample rate or clock configuration.

![Simulated alignment with independent reference inputs and measured delays](../src/app/assets/interface-alignment.png)

Auto Align measures relative timing once on request. Core Audio manages ongoing drift in the independent-clock mode. This cannot repair a direct hardware monitor mix, predict absolute round-trip latency, or align unrelated performances.

## Recall a studio setup

Choose one of **12 slots** using the arrows. Click **Preset Name**, type a name, press Return, then **Save**. An occupied slot requires **Replace**. **Load** puts that slot in the draft for review. Press **Use Inputs** to activate it. The preset stores device IDs, order, widths, sample rate, clock mode, reference channels, alignment and track ranges. The active playback device, monitor pair and buffer settings stay in Audio settings. Manufacturer routing and preamp settings stay with the hardware.

Presets live on this Mac beside the audio preferences in `audio.json.inputs`. After a restart the last merged layout needs **Use Inputs** again. A disconnected source, changed width or mismatched rate prevents use of the group. Reconnect the devices, verify the channel assignments and reactivate it. **End Merge** returns to the previous single input. Selecting a single input from Audio settings also exits a merge. Check track numbers before monitoring or recording after any switch.

## Starter projects

Open a starter and use **Save As**. Set up the corresponding sources in the same order and press **Use Inputs**. These projects already contain the tracks. Pressing **Add** again would duplicate them. They contain no audio, arming, monitoring or machine-specific hardware IDs. All numbers below are mono DAW channels.

| Starter | Tracks | Active input numbers |
| --- | ---: | --- |
| [Model 24 + Scarlett 18i20](Consoles/Model%2024%20%2B%20Scarlett%2018i20.symbiosis) | 30 | 1–22 and 25–32 |
| [WING + Model 24 + Scarlett 18i20](Consoles/WING%20%2B%20Model%2024%20%2B%20Scarlett%2018i20.symbiosis) | 54 | 1–24, 49–70 and 73–80 |
| [Model 24 + Model 12](Consoles/Model%2024%20%2B%20Model%2012.symbiosis) | 32 | 1–22 and 25–34 |
| [Scarlett 16i16](Consoles/Scarlett%2016i16%20-%20Analog.symbiosis) | 6 | 1–6 |
| [Scarlett 18i16](Consoles/Scarlett%2018i16%20-%20Analog.symbiosis) | 8 | 1–8 |
| [Scarlett 18i20](Consoles/Scarlett%2018i20%20-%20Analog.symbiosis) | 8 | 1–8 |

The WING layout assumes the interface presents all 48 USB channels. Put the TASCAM desks in MULTI INPUT. The projects leave out TASCAM main-mix pairs and Scarlett digital or loopback inputs. The recorder currently holds up to **12 minutes per take**. Check memory and audio load before arming large track counts.

## A WING Rack, a Model 24 and a Scarlett

Check **SETUP → AUDIO → USB AUDIO** on the WING before building the group. The [WING manual, p. 47](https://cdn-media.empowertribe.com/25951c6f808c0a79abc407c07d5639d1/User-Manual_WING-series_2025-10-20.pdf#page=47) gives a range of 2×2 to 48×48. Changing this setting can shift every later device’s input numbers. Review and reactivate the group after a change. [USB DAW control](CONSOLES.md#control-symbiosis-from-the-wing) uses separate MIDI ports and takes no audio channels.

Start at **48 kHz** if all three devices and the current Model 24 song support it. Check the rate and the number of inputs on each device in **Audio MIDI Setup → Audio Devices**. Turn down the speakers and check one input per interface before arming the session.

For example, with a [WING Rack in 48×48 mode, a Model 24 in MULTI INPUT](CONSOLES.md) and a Scarlett 18i16 in ADAT mode, this order gives you 92 input channels.

| Device | Local input numbers | Numbers in the combined input |
| --- | --- | --- |
| WING Rack | USB 1–48 | 1–48 |
| Model 24 | Strips 1–22, main mix 23/24 | 49–70, main mix 71/72 |
| Scarlett 18i16 | Analog 1–8, loopback 9/10 | 73–80, loopback 81/82 |
| Same Scarlett | S/PDIF 11/12, ADAT 13–20 | 83/84, ADAT 85–92 |

For a stereo synth on Scarlett line inputs 5/6, select **77/78**. Count *all* inputs on preceding devices, including digital, virtual and unused channels. If the WING is your playback device, its own USB return numbers still apply. Check the map again after changing the order, sample rate or digital port mode.

## Clock drift, delay and monitoring

- **Independent USB clocks** can slowly drift apart at the same nominal sample rate. Use one device as the clock source and enable drift correction on the others. For a rig already synchronized by word clock, [Apple recommends](https://support.apple.com/en-us/102171) leaving drift correction off on the hardware-synced devices. If only some of the devices share a hardware clock, use Audio MIDI Setup to set drift correction individually, then select that aggregate as one input in Audio settings.
- **ADAT expansion** uses the receiving interface's USB channels. Count the expander once. For a one-way connection, run optical out from the preamp into the Scarlett, set the preamp clock to Internal and the Scarlett clock to ADAT, match their sample rates and verify sync. See [Focusrite's ADAT setup](https://support.focusrite.com/hc/en-gb/articles/360001464789-Connecting-an-external-preamp-to-your-interface-via-ADAT).
- **Relative input delay** can remain even with the clocks synchronized. Send the same dry, irregular sound, such as a short burst of noise from a synth, to a line input on each interface through identical mixer sends. Bypass effects, gates and lookahead processors. Pick those inputs as references. A sustained sine wave, a repeating beat or separate performances can give ambiguous results. If one device arrives 96 samples early at 48 kHz, delaying it by 2 ms lines it up with the later input. Verify with a short recording after changing the driver, buffer, rate or routing.
- **Monitor once.** To hear the aligned inputs through Symbiosis, turn down the corresponding direct paths in the hardware mixer. For direct hardware monitoring, leave track monitoring off. Software delay only affects signals passing through the DAW. Keep track monitoring off for loopback and main-mix captures that include the DAW return, to avoid feeding the mix back into itself.

## Focusrite Scarlett input map

Use the model **and generation** printed on the unit. These are local DAW channel numbers at **44.1 or 48 kHz**, with ADAT enabled and one optical input bank unless indicated. Select line mode for synths on switchable inputs.

| Model and manufacturer's guide | Analog | Loopback | S/PDIF | ADAT |
| --- | --- | --- | --- | --- |
| [16i16 Gen 4](https://userguides.focusrite.com/hc/en-gb/articles/21617018850194-Scarlett-16i16-4th-Gen-Specifications) | 1–6 | 7/8 | 9/10 | 11–18 |
| [18i16 Gen 4](https://userguides.focusrite.com/hc/en-gb/articles/21616759197458-Scarlett-18i16-4th-Gen-Specifications) | 1–8 | 9/10 | 11/12 | 13–20 |
| [18i20 Gen 4](https://userguides.focusrite.com/hc/en-gb/articles/21616107507218-Scarlett-18i20-4th-Gen-Specifications) | 1–8 | 9/10 | 11/12 | 13–20 |
| [18i20 Gen 4, Dual ADAT](https://userguides.focusrite.com/hc/en-gb/articles/21616107507218-Scarlett-18i20-4th-Gen-Specifications) | 1–8 | 9/10 | — | 11–26 |
| [18i20 Gen 3](https://fael-downloads-prod.focusrite.com/customer/prod/s3fs-public/downloads/Focusrite%20Control%20Scarlett%203rd%20Gen%20User%20Guide%20v2.pdf#page=13) | 1–8 | 9/10 | 11/12 | 13–20 |
| [18i8 Gen 3](https://fael-downloads-prod.focusrite.com/customer/prod/s3fs-public/downloads/Focusrite%20Control%20Scarlett%203rd%20Gen%20User%20Guide%20v2.pdf#page=13) | 1–8 | 11/12 | 9/10 | 13–20 |
| [18i20 Gen 2](https://fael-downloads-prod.focusrite.com/customer/prod/s3fs-public/focusrite/downloads/31605/scarlett-18i20-2nd-gen-user-guide.pdf#page=8), [18i8 Gen 2](https://fael-downloads-prod.focusrite.com/customer/prod/s3fs-public/focusrite/downloads/31604/scarlett-18i8-2nd-gen-user-guide.pdf#page=8), [18i6 Gen 1](https://fael-downloads-prod.focusrite.com/customer/prod/downloads/scarlett_18i6_user_guide_en.pdf#page=10) | 1–8 | — | 9/10 | 11–18 |

At 88.2 or 96 kHz each ADAT port carries up to four channels. Check the linked tables for high-rate modes. Set the [loopback mix in Focusrite Control 2](https://userguides.focusrite.com/hc/en-gb/articles/21616151554578-Using-Focusrite-Control-2-with-your-Scarlett-18i20-4th-Gen) before recording it. On older interfaces, check [Focusrite's macOS compatibility list](https://support.focusrite.com/hc/en-gb/articles/12033372452754-Focusrite-compatibility-on-macOS). The 18i6 can still pass audio on macOS Tahoe 26 even though Scarlett MixControl no longer runs there.

## Other interfaces

These examples describe the channels and controls available through the manufacturer's hardware and software. Save mixer scenes or routing presets there alongside your Symbiosis setup. A driver can change the source on a channel without changing its number.

| Family | What to check before recording |
| --- | --- |
| [Behringer U-PHORIA UMC1820](https://www.behringer.com/en/products/0805-AAN) | At 48 kHz with OPT I/O set to ADAT, analog is 1–8, coaxial S/PDIF is 9/10 and ADAT is 11–18. The 1–2 / 1–8 switch selects direct monitoring. |
| [Universal Audio Apollo Thunderbolt](https://help.uaudio.com/hc/en-us/articles/26817742017684-Multi-Unit-Cascading) | Let UA combine supported Apollo units first. Save the [UAD Console I/O Matrix](https://help.uaudio.com/hc/en-us/articles/25403673923220-I-O-Matrix-Settings-Panel) preset to preserve the channel order presented to Core Audio. |
| [RME Fireface UCX II](https://rme-audio.de/downloads/fface_ucx2_e.pdf#page=84) | In TotalMix FX, Loopback on a hardware output replaces the same-numbered input in the DAW. If a mic meters in TotalMix but the DAW hears a mix, check that button first. |
| [PreSonus Studio 1824c](https://www.presonus.com/products/studio-1824c) | Start with the eight analog inputs. ADAT adds up to eight more at 48 kHz. Check direct monitor mixes in [Universal Control](https://support.presonus.com/hc/en-us/articles/360062373791-Studio-Series-1824c-1810c-Universal-Control-Mixer-Guide). The [Studio Series loopback guide](https://support.presonus.com/hc/en-us/articles/5661104327181-Studio-Series-Overview-of-Loopback-recording-on-Windows-in-Studio-One) covers Windows. |
| [MOTU UltraLite-mk5](https://cdn-data.motu.com/manuals/usb-c-audio/UltraLite-mk5_User_Guide.pdf#page=53) | In CueMix 5 choose the source for Loopback 1–2. Confirm which mix or USB playback pair you are capturing. |
| TASCAM [Model 12](https://www.tascam.eu/en/docs/Model12_OM_EFS_RevH3.pdf#page=71), [Model 16](https://www.tascam.eu/en/docs/Model16_OM_EFS_RevC.pdf#page=58), [Model 2400](https://www.tascam.eu/en/docs/Model2400_OM_RevC.pdf#page=61) | In MULTI INPUT the main stereo pair is 11/12, 15/16 or 23/24 respectively. In STEREO MIX the main pair moves to 1/2. |
| [TASCAM US-16x08](https://www.tascam.eu/en/us-16x08) | Use 1–8 for microphones and 9–16 for line sources. Set 9 and 10 to LINE for synths or INST for guitar and bass. |
