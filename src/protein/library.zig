//! Proteins to begin with. Each of them is only a text, so all of them can be opened,
//! changed and kept under another name.
const std = @import("std");
const blocks = @import("blocks.zig");
const Program = @import("code.zig");
const Trial = @import("trial.zig");

pub const Entry = struct { what: []const u8, text: []const u8 };
/// The first of each sort is the plain one, for whoever begins anew.
pub const all = [_]Entry{
    .{ .what = "Two waves that beat", .text =
    \\protein osc Tide Pool
    \\knob shape 0 to 1 at 0.4
    \\knob width 0.05 to 0.95 at 0.5
    \\knob detune 0 to 30 at 7
    \\
    \\# Two waves, a few cents apart
    \\note = pitch + fm
    \\one = mix(saw(note), pulse(note, width), shape)
    \\two = mix(saw(note + detune / 1200), pulse(note + detune / 1200, width), shape)
    \\out = (one + two) * 0.4
    },
    .{ .what = "A sine that bends another", .text =
    \\protein osc Glass Reed
    \\knob ratio 1 to 8 at 2 whole
    \\knob bite 0 to 2 at 0.6
    \\knob fall 20 to 4000 at 700 log
    \\knob edge 0 to 0.3 at 0.08
    \\
    \\note = pitch + fm
    \\# How bright it is falls with every note
    \\bright = decay(gate, fall) * bite + mod * 0.5
    \\# A little of itself comes back, one frame late
    \\reed = sine(note + octaves(ratio), prev(reed) * edge)
    \\out = sine(note, reed * bright * 0.5) * 0.6
    },
    .{ .what = "Seven saws, wide", .text =
    \\protein osc Starlings
    \\knob spread 0 to 80 at 24
    \\knob air 0 to 1 at 0.15
    \\knob floor_hz 20 to 600 at 90 log
    \\
    \\flock = swarm(pitch + fm, spread)
    \\wind = band(noise(), hz(pitch) * 4, 0.6) * air
    \\out = high1(flock + wind, floor_hz) * 0.8
    },
    .{ .what = "Struck, and lit by a lamp", .text =
    \\protein osc Firefly
    \\knob folds 0 to 1 at 0.35
    \\knob glow 30 to 2000 at 260 log
    \\knob ratio 1 to 7 at 3 whole
    \\knob bend 0 to 1 at 0.2
    \\
    \\note = pitch + fm
    \\hit = slope(gate, 1, 25)
    \\other = sine(note + octaves(ratio)) * bend * (hit + 0.2)
    \\# The harder it is folded, the more overtones there are
    \\wave = fold(sine(note, other * 0.3) * (1 + (folds + mod) * 5))
    \\out = lowgate(wave, hit * 1.5, glow) * 0.9
    },
    .{ .what = "A string that is plucked", .text =
    \\protein osc Spider Silk
    \\knob hold 0.9 to 0.999 at 0.99
    \\knob bright 500 to 14000 at 5000 log
    \\knob pick 1 to 30 at 6 log
    \\
    \\note = pitch + fm
    \\hit = noise() * decay(gate, pick)
    \\# Once around takes as long as one wave, but for the frame of prev
    \\around = delay(hit + prev(tail) * hold, 1000 / hz(note) - 0.03)
    \\tail = low1(around, max(bright, hz(note) * 2))
    \\out = high1(tail, 30) * 1.4
    },
    .{ .what = "Wood, glass or metal", .text =
    \\protein osc Basalt
    \\knob rings 40 to 6000 at 700 log
    \\knob metal 0 to 1 at 0.3
    \\knob hard 0.3 to 12 at 2 log
    \\
    \\root = hz(pitch + fm)
    \\strike = noise() * decay(gate, hard) * 14
    \\# From the overtones of a bar to those of a bell
    \\a = ring(strike, root, rings)
    \\b = ring(strike, root * mix(3.93, 2.41, metal), rings * 0.6)
    \\c = ring(strike, root * mix(9.2, 3.89, metal), rings * 0.35)
    \\out = tanh((a + b * 0.6 + c * 0.4) * 0.8)
    },
    .{ .what = "A saw that is cut off", .text =
    \\protein osc Swift
    \\knob sweep 0 to 3 at 1.4
    \\knob fall 20 to 4000 at 600 log
    \\knob start 0 to 3 at 0.2
    \\
    \\note = pitch + fm
    \\# How far above the note the other one is
    \\above = start + mod + decay(gate, fall) * sweep
    \\out = high1(sync(note + above, note), 20) * 0.6
    },
    .{ .what = "Tones that lie below", .text =
    \\protein osc Barrow
    \\knob second 1 to 12 at 2 whole
    \\knob third 1 to 12 at 3 whole
    \\knob fourth 1 to 12 at 5 whole
    \\knob below 0 to 1 at 0.6
    \\
    \\# Not two and three times as fast, but half and a third
    \\note = pitch + fm
    \\a = saw(note)
    \\b = saw(note - octaves(second))
    \\c = saw(note - octaves(third))
    \\d = saw(note - octaves(fourth))
    \\out = (a * (1 - below * 0.7) + (b + c + d) * below * 0.6) * 0.5
    },
    .{ .what = "A deep drum", .text =
    \\protein osc Boulder
    \\knob deep 30 to 90 at 48 log
    \\knob bend 0 to 5 at 2.6
    \\knob snap 5 to 120 at 34 log
    \\knob long 60 to 2500 at 420 log
    \\knob click 0 to 1 at 0.25
    \\knob drive 0 to 24 at 5
    \\
    \\# From high to low in a moment. The note moves it a little
    \\where = octaves(deep / 261.6) + pitch * 0.25 + fm + decay(gate, snap) * bend
    \\body = sine(where) * decay(gate, long)
    \\tick = high1(noise(), 2500) * decay(gate, 8) * click
    \\out = tanh((body + tick) * db(drive)) * 0.8
    },
    .{ .what = "Buzzing tubes from below", .text =
    \\protein osc Marsh Light
    \\knob first 1 to 24 at 2 whole
    \\knob second 1 to 24 at 3 whole
    \\knob below 0 to 1 at 0.6
    \\knob hold 0 to 1 at 0.5
    \\knob throat 200 to 6000 at 1400 log
    \\knob sing 0 to 0.8 at 0.45
    \\
    \\# Each tube waits for its share of the pushes. HOLD lets go of them
    \\note = pitch + fm
    \\a = tubes(note, 1, 0.5)
    \\b = tubes(note, first, hold + mod)
    \\c = tubes(note, second, hold + mod)
    \\buzz = a * (1 - below * 0.6) + (b + c) * below
    \\out = bridge(buzz * 0.4, throat, sing) * 0.7
    },
    .{ .what = "A lowpass to begin with", .text =
    \\protein filter Riverbed
    \\knob cut 30 to 16000 at 900 log
    \\knob res 0 to 1 at 0.3
    \\knob drive 0 to 24 at 3
    \\knob key 0 to 1 at 0.4
    \\
    \\# The jack and the note both move the cutoff, in octaves
    \\place = cut * db((cutoff * 4 + pitch * key + mod) * 6.0206)
    \\hot = tanh(in * db(drive)) / max(1, db(drive * 0.6))
    \\out = ladder(hot, place, res)
    },
    .{ .what = "Three stray circuits", .text =
    \\protein filter Strays
    \\knob circuit 0 to 2 at 0 whole
    \\knob cut 30 to 16000 at 700 log
    \\knob res 0 to 1 at 0.6
    \\knob drive 0 to 24 at 6
    \\knob key 0 to 1 at 0.4
    \\
    \\place = cut * db((cutoff * 4 + pitch * key + mod) * 6.0206)
    \\hot = in * db(drive)
    \\# 0 howls, 1 is dirty, 2 screams
    \\one = howl(hot, place, res)
    \\two = logic(hot, place, res)
    \\three = bridge(hot, place, res)
    \\out = high1(pick(circuit, one, two, three), 15) / max(1, db(drive * 0.7))
    },
    .{ .what = "Speaks from a to i", .text =
    \\protein filter Howler
    \\knob vowel 0 to 3 at 0
    \\knob sharp 0.5 to 0.99 at 0.92
    \\
    \\say = clip(vowel + cutoff * 3 + mod, 0, 3)
    \\from = floor(say)
    \\t = say - from
    \\# The first two formants of a, e, i and o
    \\first = mix(pick(from, 730, 530, 270, 570), pick(from, 530, 270, 570, 570), t)
    \\second = mix(pick(from, 1090, 1840, 2290, 840), pick(from, 1840, 2290, 840, 840), t)
    \\out = band(in, first, sharp) * 1.6 + band(in, second, sharp) + in * 0.03
    },
    .{ .what = "Rings along with the note", .text =
    \\protein filter Stalactites
    \\knob rings 20 to 4000 at 500 log
    \\knob apart 1 to 3 at 1.5
    \\knob wet 0 to 1 at 0.7
    \\
    \\root = hz(pitch + cutoff * 2 + mod)
    \\a = ring(in, root, rings)
    \\b = ring(in, root * apart, rings * 0.7)
    \\c = ring(in, root * apart * apart, rings * 0.5)
    \\out = mix(in, tanh((a + b + c) * 0.25), wet)
    },
    .{ .what = "Hollow, like a pipe", .text =
    \\protein filter Honeycomb
    \\knob back 0 to 0.98 at 0.8
    \\knob above -2 to 3 at 0
    \\knob dark 400 to 16000 at 6000 log
    \\
    \\tube = 1000 / hz(pitch + above + cutoff * 2 + mod)
    \\air = comb(low1(in, dark), clip(tube, 0.1, 60), back)
    \\out = tanh(air * (1.1 - back))
    },
    .{ .what = "An echo that gets darker", .text =
    \\protein effect Canyon Wren
    \\knob time 20 to 1500 at 380 log
    \\knob back 0 to 0.95 at 0.5
    \\knob dark 300 to 12000 at 2800 log
    \\knob wet 0 to 1 at 0.35
    \\
    \\# What comes back goes around through a filter
    \\sum = in + prev(tail) * back
    \\late = delay(sum, slew(time, 80))
    \\tail = tanh(low1(high1(late, 80), dark))
    \\out = mix(in, tail, wet)
    },
    .{ .what = "Slow, wide waves", .text =
    \\protein effect Kelp
    \\knob speed 0.05 to 6 at 0.5 log
    \\knob depth 0 to 8 at 3
    \\knob wet 0 to 1 at 0.5
    \\
    \\# The two sides move against each other
    \\sway = stereo(lfo(speed), lfo(speed, 0.25))
    \\late = delay(in, 12 + sway * depth)
    \\more = delay(in, 19 - sway * depth)
    \\out = mix(in, (late + more) * 0.6, wet)
    },
    .{ .what = "A small room", .text =
    \\protein effect Tide Cave
    \\knob size 0 to 0.97 at 0.8
    \\knob dark 500 to 12000 at 4500 log
    \\knob wet 0 to 1 at 0.3
    \\
    \\soft = low1(in, 9000)
    \\smear = diffuse(diffuse(diffuse(soft, 4.7), 7.3), 11.9)
    \\# Each side has walls of its own
    \\a = comb(smear, stereo(29.7, 31.1), size)
    \\b = comb(smear, stereo(37.1, 35.3), size)
    \\c = comb(smear, stereo(41.1, 43.7), size)
    \\room = low1((a + b + c) * 0.12, dark)
    \\out = mix(in, diffuse(high1(room, 60), 5.3), wet)
    },
    .{ .what = "Breaks a sound", .text =
    \\protein effect Barnacle
    \\knob drive 0 to 36 at 12
    \\knob bits 2 to 16 at 9
    \\knob rate 500 to 40000 at 14000 log
    \\knob wet 0 to 1 at 1
    \\
    \\hot = fold(in * db(drive))
    \\rough = thin(crush(hot, bits), rate)
    \\out = mix(in, high1(rough, 20) * 0.6, wet)
    },
    .{ .what = "Holds down what is loud", .text =
    \\protein effect Tortoise
    \\knob from -50 to 0 at -24
    \\knob ratio 1 to 20 at 4 log
    \\knob rise 0.2 to 100 at 10 log
    \\knob fall 20 to 1500 at 160 log
    \\knob gain 0 to 24 at 6
    \\
    \\# How far it is above the line, in decibels
    \\over = max(0, decibels(follow(in, 15)) - from)
    \\goal = over * (1 / ratio - 1)
    \\down = slew(goal, pick(goal < prev(down), fall, rise))
    \\out = in * db(down + gain)
    },
    .{ .what = "Shuts when it is quiet", .text =
    \\protein effect Clam
    \\knob from -70 to 0 at -36
    \\knob stay 5 to 1000 at 90 log
    \\knob down 0 to 90 at 60
    \\
    \\loud = decibels(follow(in, stay))
    \\# It shuts 4 dB lower than it opens, so that it does not flutter
    \\open = loud > from - prev(open) * 4
    \\out = in * db(slew(open - 1, 4) * down)
    },
    .{ .what = "Slides out of tune", .text =
    \\protein effect Mirage
    \\knob hz -400 to 400 at 35
    \\knob time 5 to 900 at 160 log
    \\knob back 0 to 0.9 at 0.55
    \\knob wet 0 to 1 at 0.5
    \\
    \\# Each time around, everything is a few hertz further
    \\moved = shift(in + prev(late) * back, hz + mod * 100)
    \\late = delay(tanh(moved), slew(time, 60))
    \\out = mix(in, late, wet)
    },
    .{ .what = "An echo that climbs", .text =
    \\protein effect Aurora
    \\knob up -12 to 12 at 12 whole
    \\knob time 30 to 900 at 240 log
    \\knob back 0 to 0.9 at 0.6
    \\knob wet 0 to 1 at 0.35
    \\
    \\smear = diffuse(diffuse(in + prev(high) * back, 13.7), 22.3)
    \\late = delay(smear, time)
    \\high = low1(high1(tune(late, up, 80), 120), 6000)
    \\out = mix(in, late + high * 0.5, wet)
    },
    .{ .what = "Holes that move", .text =
    \\protein effect Eel
    \\knob speed 0.03 to 8 at 0.3 log
    \\knob depth 0 to 3 at 1.6
    \\knob place 200 to 3000 at 800 log
    \\knob back 0 to 0.9 at 0.5
    \\
    \\hz_ = place * db(stereo(lfo(speed), lfo(speed, 0.2)) * depth * 6)
    \\# A lowpass twice minus the sound itself turns only its phase
    \\a = in + prev(d) * back
    \\b = low1(a, hz_) * 2 - a
    \\c = low1(b, hz_) * 2 - b
    \\e = low1(c, hz_) * 2 - c
    \\d = tanh(low1(e, hz_) * 2 - e)
    \\out = (in + d) * 0.6
    },
    .{ .what = "Chops in time", .text =
    \\protein effect Woodpecker
    \\knob hits 1 to 16 at 5 whole
    \\knob of 2 to 16 at 8 whole
    \\knob turned 0 to 15 at 0 whole
    \\knob long 10 to 600 at 120 log
    \\knob wet 0 to 1 at 1
    \\
    \\# Four times per beat, and only some of them open it
    \\tick = beat(0.25) < 0.5
    \\hit = euclid(tick, hits, of, turned)
    \\out = in * mix(1, slope(hit, 2, long), wet)
    },
    .{ .what = "A wave, a chance or both", .text =
    \\protein control Moth
    \\knob speed 0.05 to 20 at 1 log
    \\knob chance 0 to 1 at 0
    \\knob smooth 1 to 800 at 60 log
    \\knob depth 0 to 1 at 0.5
    \\
    \\# Each time around, another number
    \\turn = ramp(speed, gate)
    \\jump = random(turn < 0.5)
    \\out = slew(mix(lfo(speed), jump, chance), smooth) * depth
    },
    .{ .what = "A row of drum steps", .text =
    \\protein control Footprints
    \\knob long 0.05 to 0.95 at 0.5
    \\knob depth 0 to 1 at 1
    \\
    \\# A digit for each step: 0 rests, 1 plays, 2 is loud
    \\tick = beat(0.25) < long
    \\out = steps(tick, 2000, 1010, 2000, 1021) * depth
    },
    .{ .what = "Four steps in time", .text =
    \\protein control Four Stones
    \\knob one -1 to 1 at 0
    \\knob two -1 to 1 at 0.5
    \\knob three -1 to 1 at -0.25
    \\knob four -1 to 1 at 1
    \\knob beats 0.25 to 4 at 1
    \\knob glide 1 to 400 at 5 log
    \\
    \\place = floor(beat(beats) * 4)
    \\out = slew(pick(place, one, two, three, four), glide)
    },
    .{ .what = "Remembers its own notes", .text =
    \\protein control Magpie
    \\knob of 1 to 16 at 8 whole
    \\knob change 0 to 1 at 0.05
    \\knob beats 0.125 to 2 at 0.25 log
    \\knob glide 1 to 300 at 3 log
    \\knob range 0 to 2 at 1
    \\
    \\tick = beat(beats) < 0.5
    \\# In steps of a semitone
    \\note = floor(riff(tick, of, change) * range * 12 + 0.5) / 12
    \\out = slew(note, glide)
    },
    .{ .what = "Up and down, once or often", .text =
    \\protein control Tide Table
    \\knob rise 1 to 8000 at 300 log
    \\knob fall 1 to 8000 at 900 log
    \\knob again 0 to 1 at 0 whole
    \\knob round 0 to 1 at 0.3
    \\
    \\line = slope(gate, rise, fall, again)
    \\out = mix(line, line * line * (3 - 2 * line), round)
    },
    .{ .what = "Wanders and circles", .text =
    \\protein control Jellyfish
    \\knob speed 0.02 to 20 at 0.8 log
    \\knob wild 0 to 1 at 0.5
    \\knob depth 0 to 1 at 0.6
    \\
    \\out = mix(drift(speed), chaos(speed), wild) * depth
    },
    .{ .what = "Follows how loud it is", .text =
    \\protein control Bloodhound
    \\knob gain 0 to 24 at 6
    \\knob fall 10 to 2000 at 180 log
    \\
    \\out = min(1, follow(in * db(gain), fall))
    },
    .{ .what = "Swing a pair of steps", .text =
    \\protein control Shuffle S6 Lab
    \\knob beats 0 to 32 at 4
    \\knob speed 0.05 to 50 at 0.5 log
    \\knob pairs 1 to 16 at 8 whole
    \\knob swing -1 to 1 at 0.4
    \\knob width 0.01 to 1 at 0.5
    \\knob offset -1 to 1 at 0
    \\knob output 0 to 4 at 0 whole
    \\
    \\# Set BEATS to zero for a free clock that GATE restarts
    \\span = floor(beats * 8 + 0.5) / 8
    \\clock = mix(beat(span), ramp(speed, gate), span < 0.1)
    \\phase = wrap(clock + offset + pitch)
    \\amount = swing + mod
    \\bent = swingphase(phase, pairs, amount)
    \\step = wrap(bent * pairs * 2)
    \\hit = step < width
    \\even = hit * (wrap(bent * pairs) < 0.5)
    \\odd = hit - even
    \\# OUTPUT 0 phase, 1 gate, 2 even, 3 odd, 4 local step
    \\out = mix(pick(output, bent, hit, even, odd), step, output > 3.5)
    },
    .{ .what = "Repeat each slice", .text =
    \\protein control Stutter P4 Lab
    \\knob beats 0 to 32 at 4
    \\knob speed 0.05 to 50 at 0.5 log
    \\knob slices 1 to 32 at 4 whole
    \\knob repeats 1 to 16 at 2 whole
    \\knob reverse 0 to 1 at 0 whole
    \\knob width 0.01 to 1 at 0.5
    \\knob offset -1 to 1 at 0
    \\knob output 0 to 3 at 0 whole
    \\
    \\# Set BEATS to zero for a free clock that GATE restarts
    \\span = floor(beats * 8 + 0.5) / 8
    \\clock = mix(beat(span), ramp(speed, gate), span < 0.1)
    \\phase = wrap(clock + offset + pitch)
    \\times = clip(floor(repeats + mod * 15 + 0.5), 1, 16)
    \\local = stutter(phase, slices, times, reverse)
    \\# Reverse the read head while the gates keep going forward
    \\place = phase * slices
    \\part = wrap(place) * times
    \\hit = wrap(part) < width
    \\scan = (floor(place) + local) / slices
    \\accent = hit * (part < 1)
    \\# OUTPUT 0 ramp, 1 gate, 2 scan, 3 first gate per slice
    \\out = pick(output, local, hit, scan, accent)
    },
    .{ .what = "Rotate two voltages", .text =
    \\protein control Polar J2 Lab
    \\knob turn -1 to 1 at 0
    \\knob cv -1 to 1 at 1
    \\knob xgain -2 to 2 at 1
    \\knob ygain -2 to 2 at 1
    \\knob speed 0.02 to 20 at 0.25 log
    \\knob orbit 0 to 1 at 0.5
    \\knob output 0 to 3 at 0 whole
    \\
    \\# Set ORBIT to zero for just IN and PITCH. MOD turns the pair
    \\x = (in + orbit * lfo(speed, 0.25)) * xgain
    \\y = (pitch + orbit * lfo(speed)) * ygain
    \\angle = turn + mod * cv
    \\# OUTPUT 0 X, 1 Y, 2 radius, 3 angle in turns
    \\out = polar(x, y, angle, output)
    },
    .{ .what = "Clock eight held voltages", .text =
    \\protein control Shift R8 Lab
    \\knob beats 0 to 32 at 0.25
    \\knob speed 0.05 to 50 at 4 log
    \\knob tap 1 to 8 at 1 whole
    \\knob mode 0 to 2 at 0 whole
    \\knob reverse 0 to 1 at 0 whole
    \\knob feedback 0 to 1 at 0
    \\knob glide 0 to 2000 at 0
    \\knob motion 0 to 1 at 0.6
    \\
    \\# MODE 0 records, 1 loops the row, 2 holds every tap
    \\span = floor(beats * 8 + 0.5) / 8
    \\clock = mix(beat(span), ramp(speed, gate), span < 0.1)
    \\tick = max(gate, (clock > 0) * (clock < 0.1)) * (mode < 1.5)
    \\back = max(feedback + mod, mode > 0.5)
    \\# Set MOTION to zero to record only the input
    \\source = in + motion * lfo(0.43, 0.25)
    \\value = shiftreg(source, tick, tap, back, reverse)
    \\out = mix(value, slew(value, glide), glide > 0.5)
    },
    .{ .what = "Fan out a moving voltage", .text =
    \\protein control Fan Q7 Lab
    \\knob bias -1 to 1 at 0
    \\knob spread -1 to 1 at 0.5
    \\knob rotate 0 to 3 at 0 whole
    \\knob limit 0 to 4 at 0 whole
    \\knob a -1 to 1 at -0.75
    \\knob b -1 to 1 at -0.25
    \\knob c -1 to 1 at 0.25
    \\knob d -1 to 1 at 0.75
    \\
    \\# Hold GATE for just the input. PITCH rotates through A to D
    \\source = in + lfo(0.5) * 0.25 * (gate < 0.5)
    \\which = floor(wrap(pitch + rotate / 4) * 4)
    \\offset = pick(which, a, b, c, d)
    \\amount = spread + mod
    \\value = spreadcv(source, amount, offset, bias)
    \\# LIMIT 0 free, 1 bipolar, 2 positive, 3 wrap, 4 fold
    \\bounded = pick(limit, value, clip(value), clip(value, 0, 1), wrap(value))
    \\folded = 1 - abs(wrap(value / 2) * 2 - 1)
    \\out = mix(bounded, folded, limit > 3.5)
    },
    .{ .what = "Four echoes of a gate", .text =
    \\protein control Gate Echo D4 Lab
    \\knob time 1 to 2000 at 125 log
    \\knob dry 0 to 1 at 1 whole
    \\knob width 0.01 to 0.95 at 0.06
    \\knob beats 0 to 8 at 2
    \\knob output 0 to 4 at 4 whole
    \\
    \\# Set BEATS to zero for external gates alone. MOD shapes the pulse
    \\span = floor(beats * 8 + 0.5) / 8
    \\clock = beat(span)
    \\tick = (clock > 0) * (clock < clip(width + mod, 0.01, 0.95))
    \\hit = max(1 - (gate < 0.5), tick * (span > 0))
    \\one = gatedelay(hit, time)
    \\two = gatedelay(one, time)
    \\three = gatedelay(two, time)
    \\four = gatedelay(three, time)
    \\# OUTPUT 0 to 3 picks one tap. 4 combines them with DRY
    \\echoes = max(max(one, two), max(three, four))
    \\single = pick(output, one, two, three, four)
    \\out = mix(single, max(hit * dry, echoes), output > 3.5)
    },
    .{ .what = "Crush between two curves", .text =
    \\protein effect Compand C8 Lab
    \\knob curve -1 to 1 at 0.75
    \\knob law 0 to 1 at 0 whole
    \\knob bits 2 to 16 at 8 whole
    \\knob decode 0 to 1 at 1 whole
    \\knob wet 0 to 1 at 1
    \\
    \\# LAW 0 uses mu-law, 1 uses A-law
    \\amount = clip(curve + mod)
    \\encoded = compand(in, amount, law)
    \\# Reserve the two endpoints and skip quantization at 16 bits
    \\scale = 1 - db((1 - bits) * 6.0206)
    \\packed = crush(encoded * scale, bits) / scale
    \\code = mix(packed, encoded, bits > 15.5)
    \\inverse = -amount
    \\decoded = compand(code, inverse, law)
    \\out = mix(in, mix(code, decoded, decode), wet)
    },
    .{ .what = "A train of pulses", .text =
    \\protein control Burst C01 Lab
    \\knob hits 1 to 32 at 5 whole
    \\knob gap 1 to 2000 at 90 log
    \\knob width 0.01 to 0.95 at 0.4
    \\knob beats 0 to 8 at 2
    \\
    \\# Turn BEATS down to zero for external gates alone
    \\phase = beat(beats)
    \\clock = (phase > 0) * (phase < 0.03) * (beats > 0)
    \\start = max(clock, gate)
    \\duration = width * gap
    \\out = burst(start, hits, gap, duration)
    },
    .{ .what = "A tom with a pitch drop", .text =
    \\protein osc Clay Pot
    \\knob root 25 to 360 at 126 log
    \\knob bend 0 to 5 at 1.25
    \\knob hold 0 to 25 at 3
    \\knob fall 5 to 600 at 74 log
    \\knob tail 30 to 4000 at 430 log
    \\
    \\# HOLD sets how long the stick keeps the skin tight
    \\sweep = drop(gate, fall, hold)
    \\note = octaves(root / 261.6256) + pitch + fm + sweep * bend
    \\skin = sine(note) * decay(gate, tail)
    \\rim = sine(note + 0.69) * decay(gate, tail * 0.45)
    \\out = skin * 0.65 + rim * 0.24
    },
    .{ .what = "A cluster of handclaps", .text =
    \\protein osc Rain Clap
    \\knob hands 1 to 12 at 4 whole
    \\knob gap 3 to 45 at 11
    \\knob tone 600 to 4000 at 1350 log
    \\knob tail 30 to 1800 at 230 log
    \\
    \\# Each hand strikes the same band of noise
    \\hits = burst(gate, hands, gap)
    \\air = band(noise(), tone, 0.48)
    \\snap = decay(hits, 22)
    \\room = decay(gate, tail)
    \\out = tanh(air * (snap * 3 + room)) * 0.75
    },
    .{ .what = "Replay each attack", .text =
    \\protein effect Backscatter
    \\knob threshold 0.001 to 1 at 0.18 log
    \\knob quiet 1 to 150 at 24
    \\knob size 2 to 250 at 42 log
    \\knob reverse 0 to 1 at 1
    \\knob level 0 to 1 at 0.7
    \\
    \\# Put the attack in the loud middle of the grain
    \\hit = onset(in, threshold, quiet)
    \\ready = gatedelay(hit, size * 0.5)
    \\# REVERSE is the chance of reading a captured grain backwards
    \\back = (random(ready) * 0.5 + 0.5) < reverse
    \\piece = grain(in, ready, size, back)
    \\out = in + piece * level
    },
};
/// The plain one of each sort.
pub fn first(sort: blocks.Sort) *const Entry {
    return for (&all) |*x| {
        if (Program.head(x.text).?[0] == sort) break x;
    } else unreachable;
}
/// Only what has to be there, for whoever wants an empty sheet.
pub fn empty(sort: blocks.Sort) []const u8 {
    return switch (sort) {
        .osc => "protein osc New oscillator\n\nout = sine(pitch + fm) * 0.5\n",
        .filter => "protein filter New filter\nknob cut 30 to 16000 at 1000 log\n\nout = low(in, cut)\n",
        .effect => "protein effect New effect\n\nout = in\n",
        .control => "protein control New modulator\n\nout = lfo(1)\n",
    };
}
pub fn nameOf(text: []const u8) []const u8 {
    const h = Program.head(text) orelse return "Protein";
    return if (h[1].len > 0) h[1] else "Protein";
}
test "everything to begin with works, whatever its knobs say" {
    for (std.enums.values(blocks.Sort)) |sort| {
        _ = first(sort);
        try healthy(empty(sort));
    }
    for (&all) |*x| {
        try std.testing.expect(x.what.len > 0 and x.what.len <= 26);
        try healthy(x.text);
    }
}
fn healthy(text: []const u8) !void {
    var f = Program.Fault{};
    errdefer std.debug.print("{s}: {d}: {s}\n", .{ nameOf(text), f.line, f.text() });
    var p = try Program.compile(std.testing.allocator, text, &f);
    p.deinit();
    for ([_]f32{ 44100, 96000 }) |rate| {
        const t = try Trial.hold(std.testing.allocator, text, rate, null);
        errdefer std.debug.print("{t} peak {d} middle {d} most {d} at {?d} {s}\n", .{ t.finding, t.peak, t.middle, t.most, t.box, t.knobs.text() });
        try std.testing.expectEqual(Trial.Finding.fine, t.finding);
        try std.testing.expect(t.peak > 0.05);
    }
}
