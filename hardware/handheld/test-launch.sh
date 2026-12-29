#!/bin/bash
# Test argument forwarding and cleanup with a fake player and PortMaster.
set -eu
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$(dirname "$0")"
export XDG_DATA_HOME="$work/share"
pm="$XDG_DATA_HOME/PortMaster"
port="$work/ports with spaces"
app="$port/symbiosis"
mkdir -p "$pm" "$app/projects"
cp Symbiosis.sh "$port"
cp settings.ini "$app"
touch "$app/projects/FM-1 Studio.symbiosis"
cat >"$pm/control.txt" <<'STUB'
get_controls() { sdl_controllerconfig='example=controller'; }
pm_platform_helper() { echo "$1" >helper; }
pm_finish() { echo finished >finished; }
STUB
cat >"$app/symbiosis-player.aarch64" <<'STUB'
#!/bin/bash
printf '%s\n' "$SDL_GAMECONTROLLERCONFIG" "$@" >args
exit "${TEST_STATUS:-0}"
STUB
launch() { bash "$port/Symbiosis.sh"; }
launch
cd "$app"
grep -Fxq 'example=controller' args
grep -Fxq './projects/FM-1 Studio.symbiosis' args
grep -Fxq -- '--paused' args
grep -Eq '^takes/Take-.*\.symbiosis$' args
grep -Fq symbiosis-player.aarch64 helper
grep -Fxq finished finished
name='projects/unsafe $(touch DANGER) = title.symbiosis'
touch "$name"
printf 'SONG=%s\r\nSAVE=0\r\nPAUSED=0\r\nFRAMES=1024\r\nALSA_DEVICE=hw:0,0' "$name" >settings.ini
rm finished
rc=0
TEST_STATUS=8 launch || rc=$?
[[ $rc == 8 && ! -e DANGER && -e finished ]]
grep -Fxq "./$name" args
grep -Fxq '1024' args
grep -Fxq 'hw:0,0' args
if grep -Eq -- '--paused|--save-copy' args; then exit 1; fi
rm args
for invalid in 'FRAMES=abc' 'SONG=missing.symbiosis' 'SAVE=2' 'UNSUPPORTED=1'; do
    echo "$invalid" >settings.ini
    if launch; then exit 1; fi
    [[ ! -e args ]]
done
echo 'Handheld launcher checks passed.'
