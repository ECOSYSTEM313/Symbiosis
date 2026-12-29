#!/bin/bash
# PortMaster launches this beside the symbiosis directory.
base=$(cd -- "$(dirname -- "$0")" && pwd) || exit 1
XDG_DATA_HOME=${XDG_DATA_HOME:-$HOME/.local/share}
for controlfolder in /opt/system/Tools/PortMaster /opt/tools/PortMaster "$XDG_DATA_HOME/PortMaster" /roms/ports/PortMaster; do
    if [[ -r "$controlfolder/control.txt" ]]; then
        source "$controlfolder/control.txt"
        if [[ -f "$controlfolder/mod_${CFW_NAME}.txt" ]]; then
            source "$controlfolder/mod_${CFW_NAME}.txt"
        fi
        get_controls
        if [[ -n "$sdl_controllerconfig" ]]; then
            export SDL_GAMECONTROLLERCONFIG="$sdl_controllerconfig"
        fi
        break
    fi
done

GAMEDIR="$base/symbiosis"
if [[ ! -d "$GAMEDIR" && -n "$directory" ]]; then GAMEDIR="/$directory/ports/symbiosis"; fi
cd -- "$GAMEDIR" || exit 1
exec >log.txt 2>&1
fail() { echo "$1"; exit 1; }

# Parse settings as data. A project with spaces or shell characters is one filename.
device=default
rate=48000
frames=512
song="projects/FM-1 Studio.symbiosis"
save=1
paused=1
if [[ -f settings.ini ]]; then
    while IFS= read -r line || [[ -n $line ]]; do
        line=${line%$'\r'}
        case "$line" in
            ''|'#'*) continue ;;
            ALSA_DEVICE=*) device=${line#*=} ;;
            RATE=*) rate=${line#*=} ;;
            FRAMES=*) frames=${line#*=} ;;
            SONG=*) song=${line#*=} ;;
            SAVE=*) save=${line#*=} ;;
            PAUSED=*) paused=${line#*=} ;;
            *) fail "Unknown setting in settings.ini: $line" ;;
        esac
    done <settings.ini
fi
[[ $rate =~ ^[0-9]+$ && $frames =~ ^[0-9]+$ && -n $device ]] || fail "Invalid ALSA settings."
[[ $save =~ ^[01]$ && $paused =~ ^[01]$ ]] || fail "SAVE and PAUSED take 0 or 1."
[[ $song == *.symbiosis && -f "$song" ]] || fail "Project not found: $song"
[[ $song == /* ]] || song="./$song"
args=(--handheld --system alsa --device "$device" --rate "$rate" --frames "$frames")
if [[ $paused == 1 ]]; then args+=(--paused); fi
if [[ $save == 1 ]]; then
    mkdir -p takes || fail "Cannot create the takes directory."
    target="takes/Take-$(date +%Y%m%d-%H%M%S)-$$"
    # Many handhelds have no battery-backed clock.
    attempt=0
    while [[ -e "$target-$attempt.symbiosis" ]]; do ((attempt+=1)); done
    args+=(--save-copy "$target-$attempt.symbiosis")
fi
player="$GAMEDIR/symbiosis-player.aarch64"
[[ -x "$player" ]] || chmod +x "$player" || fail "Cannot mark player executable."
if type pm_finish >/dev/null 2>&1; then trap 'pm_finish' EXIT; fi
if type pm_platform_helper >/dev/null 2>&1; then pm_platform_helper "$player"; fi
"$player" "${args[@]}" "$song"
exit $?
