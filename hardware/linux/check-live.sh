#!/bin/sh
# Run on a little-endian Linux test host with snd-aloop, ALSA sequencer,
# aplay and aseqsend. No physical ports or administrator privileges needed.
set -eu
player=${1:-symbiosis-player}
work=$(mktemp -d)
producer=
consumer=
clean() {
    if [ -n "$producer" ]; then kill "$producer" 2>/dev/null || true; fi
    if [ -n "$consumer" ]; then kill "$consumer" 2>/dev/null || true; fi
    rm -rf "$work"
}
trap clean EXIT
trap 'exit 1' INT TERM
fail() {
    echo "$1" >&2
    cat "$work/log" >&2
    exit 1
}
: >"$work/log"
grep -q '\[Loopback ' /proc/asound/cards || fail 'Expected snd-aloop with card ID Loopback'
# A stereo impulse (+.125, -.250), then silence, repeated
# for 512 periods. Pure binary data, no sample files required.
printf '\000\000\000\076\000\000\200\276' >"$work/pcm"
dd if=/dev/zero bs=4088 count=1 >>"$work/pcm" 2>/dev/null
for i in 1 2 3 4 5 6 7 8 9; do
    cat "$work/pcm" "$work/pcm" >"$work/next"
    mv "$work/next" "$work/pcm"
done
aplay -q -D hw:Loopback,0,1 -t raw -r 48000 -c 2 -f FLOAT_LE "$work/pcm" &
producer=$!
sleep 0.2
"$player" --system alsa --device hw:Loopback,0,0 --input hw:Loopback,1,1 \
    --paused --silent --monitor --record-input "$work/test.wav" --seconds 3 \
    --midi-in virtual --midi-out virtual --control-channel 16 --frames 512 >"$work/log" 2>&1 &
consumer=$!
for i in 1 2 3 4 5 6 7 8 9 10; do
    port=$(awk '/^MIDI In / {print $3; exit}' "$work/log")
    if [ -n "$port" ]; then break; fi
    sleep 0.1
done
[ -n "$port" ] || fail 'No virtual MIDI input'
aseqsend -p "$port" 'bf 1a 37'
wait "$consumer" || fail 'Player failed'
consumer=
grep -q '^MIDI received 1,' "$work/log" || fail 'Controller event missing'
grep -q '^Input peak 0.250,' "$work/log" || fail 'Input peak mismatch'
# Stereo float WAV header. Check size fields and exact channel order
# away from the start and end of the recording.
wav=$work/test.wav
size=$(wc -c <"$wav")
bytes=$(od -An -tu4 -j 54 -N 4 "$wav")
frames=$(od -An -tu4 -j 46 -N 4 "$wav")
[ "$size" -gt 900000 ] && [ "$size" -eq "$((bytes + 58))" ] && [ "$bytes" -eq "$((frames * 8))" ] || fail 'WAV size mismatch'
od -An -tx4 -j 96058 -N 16384 -v "$wav" | grep -q '3e000000 be800000' || fail 'Stereo pulse missing'
cat "$work/log"
echo 'Live audio, WAV and MIDI checks passed. Review the reported timing counters separately.'
