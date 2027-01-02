# Tablets and phones

Use an iPad, iPhone, Android device or Windows tablet to play the local Symbiosis instrument or control a project on the Mac. **Nearby** carries control messages and display state. The computer keeps the project and plays its audio through its own outputs.

![The tablet shows the song of a computer called Studio Mac: transport, track, master, scenes and keys](../src/app/assets/tablet-control.png)

This is a prototype. The [test summary](#what-was-tried-and-what-was-not) distinguishes software checks from physical tablet testing.

## Play

The bar on top chooses whose song your fingers are on.

- **THIS TABLET** is the song on the tablet. For now that is always the one that greets you in a new Symbiosis. Its tracks, scenes, mixer and steps work, but you cannot open or save projects yet.
- **The name of a computer** appears once that computer has connected, for up to four of them. The pages are the same, and everything on them now belongs to that computer. The song of the tablet plays on meanwhile.
- **KEYS** opens a large keyboard for all ten fingers. Slide from key to key. Further down on a key is louder. **OCT -** and **OCT +** move it, and the arrows choose the track.

![The large keyboard with a chord held, playing an instrument of the tablet](../src/app/assets/tablet-keys.png)

While a computer is shown, the button at the right of **KEYS** says where the keyboard sounds. With **PLAYS TABLET** you play the instrument on the tablet while the bar still shows the computer. Tap it to play the computer's open track.

## Take over a computer

1. Open Symbiosis on the tablet and leave it in front.
2. On the computer, open **MIDI**, then **NEARBY**, and switch on **NETWORK**.
3. Click **CONNECT** beside the tablet.
4. Type the code that the tablet shows in its bar, such as `7F3K-9QXM-2B8D`, and press **Return**. Capitals and dashes do not matter. You do this once.

The name of the tablet appears on the computer, and the name of the computer on the tablet. The computer keeps the tablet and its code in its list and connects again by itself. **PERFORM** has transport, track, master and scenes, **CONTROLS** the knobs of the [control surface](CONTROL.md), **MIXER** the faders and **STEPS** the pattern of the open clip. What you change can be undone on the computer.

### Over Wi-Fi

Use the same private network on both devices. Wi-Fi or Ethernet works for Windows. On Windows allow the app on the intended private network if the firewall prompts. On iPad allow local network access. Guest networks may block device discovery. The app announces its presence on UDP port 47813 and accepts the paired connection on its advertised TCP port. Keep the app in front during pairing.

### Over a USB cable

| Tablet | What it needs |
| --- | --- |
| iPad, iPhone on a Mac | The cable. Tap **Trust** on the tablet if it asks |
| Android | USB debugging in the developer options, and `adb start-server` on the computer. Symbiosis uses adb if it runs, but does not start it |
| Android without adb | **USB tethering** in the settings of the tablet. The cable is then a network of its own |

The row in **NEARBY** says **USB CABLE**. **NETWORK** has to be on here too, although nothing goes over the network. If the same tablet is also on the Wi-Fi, it may be listed twice. Connect one of the two.

## Trust

The tablet obeys only a computer that knows its code, and the computer obeys only a tablet that does. The code is made when the app first starts and never travels: each side proves that it has it, and every message after that carries a mark that only the two can make. A computer without the code gets nothing from the tablet and sees nothing of your touches. [Nearby](NEARBY.md#trust) has the details.

Nothing is encrypted, so whoever listens on the same network can read what the two say. The code appears on the screen while no computer is connected. Windows keeps the random identity and pairing seed under the current user’s `Software\Symbiosis\Tablet` registry key. Copying the executable to another folder leaves that identity in place.

## Build it

There is no download yet. Every build needs Zig 0.17.1 and this source.

### iPad and iPhone

You need a Mac with Xcode. The Command Line Tools have no SDK for iOS. iPadOS 15 or later is enough.

```sh
hardware/ios/install.py --simulator             # into the simulator that is open
xcrun devicectl list devices                    # what your iPad is called
hardware/ios/install.py --device "My iPad"
```

Apps on a device of your own need a certificate and a provisioning profile. Without a paid account, Xcode makes both:

1. Add your Apple Account in the settings of Xcode, and switch on Developer Mode on the iPad.
2. Make a new, empty app project. Choose your team, and a bundle identifier of your own.
3. Run that empty app on the iPad once.
4. Install Symbiosis with the same identifier: `hardware/ios/install.py --device "My iPad" --bundle YOUR.IDENTIFIER`

It takes the place of the empty app. A profile from a free account ends after seven days. Repeat steps 3 and 4 then.

`zig build tablet -Dtarget=aarch64-ios -Doptimize=ReleaseFast` only builds the app, unsigned, in `zig-out`.

### Android

You need the Android SDK with build-tools 35 or newer, one platform, and the NDK. Android 10 or later on a 64-bit ARM processor is enough. No Gradle and no Java source are involved.

```sh
hardware/android/package.py                     # zig-out/android/Symbiosis.apk
hardware/android/package.py --install           # and onto the connected tablet
```

It looks for the SDK in `ANDROID_HOME`, or takes `--sdk` and `--ndk`. The APK is signed with the debug key of Android unless you give another one with `--key`. For the library alone, use `zig build tablet -Dtarget=aarch64-linux-android -Doptimize=ReleaseFast -Dsdk=PATH_OF_THE_NDK`.

### Windows tablets

Run `python3 hardware/windows/package.py --zig CL1/Tools/zig` from the repository root on a Mac to build both portable ZIPs in `zig-out`. With Zig on your PATH, omit `--zig CL1/Tools/zig`. Each ZIP contains the executable, notices and a short pairing guide. Extract the one for your tablet. These local builds are unsigned.

For a single executable, choose the CPU of the tablet. These commands write to separate folders so that both builds can be kept together.

```sh
CL1/Tools/zig build tablet -Dtarget=x86_64-windows -Doptimize=ReleaseFast
CL1/Tools/zig build tablet -Dtarget=aarch64-windows -Doptimize=ReleaseFast -p zig-out/windows-arm64
```

Open **SymbiosisTablet.exe** from `zig-out/bin` for x64 or `zig-out/windows-arm64/bin` for Arm64. The window accepts touch, pen and mouse. It uses the default shared WASAPI output for the local instrument. If the output cannot open or disconnects, the title says so and paired computer control is still available. To change the local audio device, select the new default in Windows and reopen the app.

For remote control, follow [Take over a computer](#take-over-a-computer) above. Windows uses the network. Direct USB discovery is available for iOS and Android. For a live setup use local playback first, then **KEYS → PLAYS TABLET** to change the keyboard destination after pairing. The track controls always follow the selected computer.

### On a Mac, to try it

The iPad app also runs in a window on a Mac, with the Command Line Tools alone:

```sh
zig build tablet -Dtarget=aarch64-maccatalyst -Doptimize=ReleaseFast
open "zig-out/Symbiosis Tablet.app"
```

Always build with `ReleaseFast`. A debug build is too slow for the sound.

## How it is made

| Part | Where |
| --- | --- |
| Fingers, picture, keyboard, whose song | [src/tablet/tablet.zig](../src/tablet/tablet.zig) |
| iPadOS: UIKit and RemoteIO | [src/tablet/ios.zig](../src/tablet/ios.zig) |
| Android NativeActivity and AAudio | [src/tablet/android.zig](../src/tablet/android.zig) |
| Windows pointers, graphics and WASAPI | [Shell](../src/tablet/windows.c) and [audio and input adapter](../src/tablet/windows.zig) |
| Nearby sockets | [Shared station I/O](../src/control/station_io.zig) and [Winsock adapter](../src/control/station_windows.c) |
| What a computer shows and wants, for the same panel | [src/performance/remote.zig](../src/performance/remote.zig) |
| The tablet's side of the connection | [src/control/station.zig](../src/control/station.zig) |
| The computer's search on cables and by Bonjour | [src/control/finder.zig](../src/control/finder.zig) |

The rack, the instruments and the panel are the ones of the desktop app and the Linux player. Zig owns the instrument and touch logic. The Windows shell calls Win32 and Winsock through small C adapters. The [messages](NEARBY.md) are the same as for any other controller, so a tablet knows nothing that a box of your own could not know.

`zig build test-tablet` plays a tablet and a computer against each other. `zig build test-control` has the cables, with stand-ins for the services of Apple and Android.

## Check a real device

1. On **THIS TABLET**, play two notes. Slide one finger and lift the other. Check that only the intended notes end. Hold the same key with two fingers and lift one at a time.
2. Pair a Mac. Start and stop its project, launch a scene, change one mixer fader and toggle a step. Check the project on the Mac and verify the local song is unchanged.
3. Select the computer as the keyboard destination. Hold a key, change tabs, then release. Repeat while rotating, resizing, locking and disconnecting the device. Check that no note stays on and that touch positions still line up.
4. If two computers are paired, hold the same key on each and release them separately. Disconnect one computer. The other must remain playable.
5. With [WING USB DAW](CONSOLES.md#control-symbiosis-from-the-wing) in input-only mode, move one strip on the desk and confirm that the tablet and Mac show the same channel. Start from the desk and stop from the tablet. Disconnect USB MIDI while stopped, then restart from the tablet. Reconnect the desk and confirm that feedback remains off. Use the Mac’s built-in output for this check so disconnecting the console does not remove the playback device.

## What was tried, and what was not

The Zig sources can be checked without packaging. To check another platform change the target to `aarch64-linux-android` or `aarch64-windows`.

```sh
CL1/Tools/zig build check-tablet -Dtarget=aarch64-ios
CL1/Tools/zig build test-tablet test-control
CL1/Tools/zig build test-app -- WING
```

- The WING tests include a simulated console and an authenticated tablet session over loopback. That test exercises both controllers against one project with feedback off.
- Software tests cover two paired computers, same-note holds, reused pointer IDs, cancellation, transport, faders, reconnect handling and window sizes. A source check alone does not exercise device APIs.
- The Windows x64 and Arm64 executables were cross-compiled on a Mac. Pointer input, WASAPI playback and discovery still need a physical Windows test.
- The iPad app ran in a window on a Mac: picture, sound thread and a connection over the loopback interface. Nobody has listened to it or touched it there.
- iOS and Android passed the Zig target checks on a Mac without the mobile SDKs. Earlier link tests used SDK stand-ins. Real SDK packaging and on-device verification remain open.
- The scripts that sign, pack and install ran only in part, with stand-ins for the tools of Android.
- The cable was tried with stand-ins for both services. The real service of the Mac answered, with nothing connected to it.
- Battery, heat, delay of the sound and how many voices a tablet can play are not measured.

Still missing: opening and saving projects, microphone and MIDI inputs of the tablet, an icon, editing beyond the panel, and moving a song from the tablet to the computer.
