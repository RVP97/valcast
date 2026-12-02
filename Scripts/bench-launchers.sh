#!/bin/bash
# Measure the launchers installed on this Mac: idle memory, bundle size and, with --launch, cold
# launch time and fresh idle memory. Prints a markdown table and writes JSON. No dependencies beyond
# what macOS ships. See docs/development.md#benchmarking-launchers.
set -euo pipefail
cd "$(dirname "$0")/.." || exit 1

usage() {
    cat <<'EOF'
Usage: Scripts/bench-launchers.sh [--launch] [--runs N] [--settle S] [--json PATH] [--app NAME=PATH]…

  (default)        idle memory of the launchers already running, and every bundle's size
  --launch         also quit and relaunch each installed launcher (not Spotlight) to time a cold
                   launch, then measure it freshly launched and idle; each is left as it was found
  --runs N         launches per launcher, the median is reported (default 3)
  --settle S       seconds to let a fresh launch go idle before measuring memory (default 10)
  --json PATH      where to write the results (default build/bench/launchers.json)
  --app NAME=PATH  measure another app bundle too, or replace a default's path (repeatable)
EOF
}

launch=0 runs=3 settle=10 json=build/bench/launchers.json
names=(Valcast Raycast Alfred Spotlight)
paths=(/Applications/Valcast.app /Applications/Raycast.app "/Applications/Alfred 5.app"
    /System/Library/CoreServices/Spotlight.app)

while [ $# -gt 0 ]; do
    case "$1" in
        --launch) launch=1;;
        --runs) runs=$2; shift;;
        --settle) settle=$2; shift;;
        --json) json=$2; shift;;
        --app)
            name=${2%%=*} path=${2#*=} replaced=0
            for i in "${!names[@]}"; do
                if [ "${names[$i]}" = "$name" ]; then paths[i]=$path; replaced=1; fi
            done
            if [ "$replaced" -eq 0 ]; then names+=("$name"); paths+=("$path"); fi
            shift;;
        -h|--help) usage; exit 0;;
        *) usage >&2; exit 2;;
    esac
    shift
done
[ -d "/Applications/Alfred 5.app" ] || [ ! -d "/Applications/Alfred 4.app" ] ||
    for i in "${!names[@]}"; do
        [ "${paths[$i]}" = "/Applications/Alfred 5.app" ] && paths[i]="/Applications/Alfred 4.app"
    done

now() { perl -MTime::HiRes=time -e 'printf "%.3f\n", time'; }

# Every process whose executable lives inside the bundle, so helpers count toward their app.
pids_of() {
    ps -axo pid=,comm= | awk -v prefix="$1/" 'index($0, prefix) { print $1 }'
}

footprint_bytes() {
    local total=0 pid bytes
    for pid in "$@"; do
        bytes=$(footprint -f bytes "$pid" 2>/dev/null |
            awk '/Footprint:/ { for (i = 1; i <= NF; i++) if ($i == "Footprint:") print $(i + 1) }' |
            head -1)
        total=$((total + ${bytes:-0}))
    done
    echo "$total"
}

rss_bytes() {
    [ $# -gt 0 ] || { echo 0; return; }
    ps -o rss= -p "$(IFS=,; echo "$*")" | awk '{ kb += $1 } END { printf "%d\n", kb * 1024 }'
}

# `ps` prints CPU time as [[dd-]hh:]mm:ss.cc.
cpu_seconds() {
    ps -o time= -p "$1" 2>/dev/null | awk -F: '{ s = 0; for (i = 1; i <= NF; i++) s = s * 60 + $i; print s }'
}

main_pid() {
    local executable
    executable=$(defaults read "$1/Contents/Info" CFBundleExecutable 2>/dev/null) || return 0
    ps -axo pid=,comm= | awk -v exe="$1/Contents/MacOS/$executable" '$2 == exe { print $1; exit }'
}

quit_app() {
    osascript -e "quit app \"$1\"" >/dev/null 2>&1 || true
    local deadline=$(($(date +%s) + 10)) pids
    while :; do
        pids=$(pids_of "$1")
        [ -z "$pids" ] && return 0
        if [ "$(date +%s)" -ge "$deadline" ]; then
            # shellcheck disable=SC2086
            kill $pids 2>/dev/null || true
            sleep 1
            return 0
        fi
        sleep 0.2
    done
}

# From `open` until the main process's CPU time stops moving for half a second: launched and idle.
time_launch() {
    local app=$1 start pid="" cpu last_cpu="" last_change quiet=0.5 deadline
    start=$(now)
    open -g "$app"
    deadline=$(($(date +%s) + 60))
    while [ -z "$pid" ]; do
        pid=$(main_pid "$app")
        [ "$(date +%s)" -ge "$deadline" ] && { echo ""; return; }
        [ -z "$pid" ] && sleep 0.02
    done
    last_change=$(now)
    while :; do
        cpu=$(cpu_seconds "$pid")
        local t
        t=$(now)
        if [ "$cpu" != "$last_cpu" ]; then
            last_cpu=$cpu last_change=$t
        elif awk -v a="$t" -v b="$last_change" -v q="$quiet" 'BEGIN { exit !(a - b >= q) }'; then
            break
        fi
        [ "$(date +%s)" -ge "$deadline" ] && break
        sleep 0.05
    done
    awk -v a="$last_change" -v b="$start" 'BEGIN { printf "%d\n", (a - b) * 1000 }'
}

median() {
    printf '%s\n' "$@" | sort -n | awk '{ v[NR] = $1 } END { if (NR) print v[int((NR + 1) / 2)] }'
}

mb() { awk -v b="$1" 'BEGIN { if (b == "" || b == 0) print "–"; else printf "%.1f MB\n", b / 1048576 }'; }

json_str() { printf '"%s"' "$(printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g')"; }
json_num() { if [ -z "$1" ] || [ "$1" = 0 ]; then printf 'null'; else printf '%s' "$1"; fi; }

mkdir -p "$(dirname "$json")"
rows=() entries=()
for i in "${!names[@]}"; do
    name=${names[$i]} app=${paths[$i]}
    if [ ! -d "$app" ]; then
        rows+=("| $name | not installed | – | – | – | – | – |")
        entries+=("{\"name\":$(json_str "$name"),\"installed\":false}")
        continue
    fi
    version=$(defaults read "$app/Contents/Info" CFBundleShortVersionString 2>/dev/null || echo "?")
    bundle_bytes=$(($(du -sk "$app" | cut -f1) * 1024))
    # shellcheck disable=SC2207
    running_pids=($(pids_of "$app"))
    idle_fp=0 idle_rss=0
    if [ ${#running_pids[@]} -gt 0 ]; then
        idle_fp=$(footprint_bytes "${running_pids[@]}")
        idle_rss=$(rss_bytes "${running_pids[@]}")
    fi

    fresh_fp=0 launch_ms=""
    if [ "$launch" -eq 1 ] && [ "$name" != Spotlight ]; then
        was_running=${#running_pids[@]}
        times=()
        for _ in $(seq "$runs"); do
            quit_app "$app"
            sleep 1
            ms=$(time_launch "$app")
            [ -n "$ms" ] && times+=("$ms")
        done
        [ ${#times[@]} -gt 0 ] && launch_ms=$(median "${times[@]}")
        sleep "$settle"
        # shellcheck disable=SC2207
        fresh_pids=($(pids_of "$app"))
        [ ${#fresh_pids[@]} -gt 0 ] && fresh_fp=$(footprint_bytes "${fresh_pids[@]}")
        [ "$was_running" -eq 0 ] && quit_app "$app"
    fi

    launch_cell=${launch_ms:+$launch_ms ms}
    rows+=("| $name | $version | $(mb "$idle_fp") | $(mb "$idle_rss") | $(mb "$fresh_fp") | ${launch_cell:-–} | $(mb "$bundle_bytes") |")
    entries+=("{\"name\":$(json_str "$name"),\"installed\":true,\"version\":$(json_str "$version"),\"path\":$(json_str "$app"),\"running\":$([ ${#running_pids[@]} -gt 0 ] && echo true || echo false),\"idle_footprint_bytes\":$(json_num "$idle_fp"),\"idle_rss_bytes\":$(json_num "$idle_rss"),\"fresh_footprint_bytes\":$(json_num "$fresh_fp"),\"launch_to_idle_ms\":$(json_num "$launch_ms"),\"bundle_bytes\":$bundle_bytes}")
done

machine=$(sysctl -n machdep.cpu.brand_string)
macos=$(sw_vers -productVersion)
memory=$(($(sysctl -n hw.memsize) / 1073741824))
date=$(date -u +%Y-%m-%dT%H:%M:%SZ)

echo "Measured $date on $machine, ${memory} GB, macOS $macos."
echo
echo "| Launcher | Version | Idle footprint | Idle RSS | Fresh footprint | Launch to idle | Bundle |"
echo "| -------- | ------- | -------------- | -------- | --------------- | -------------- | ------ |"
printf '%s\n' "${rows[@]}"
echo
echo "Idle: as found running. Fresh: ${settle}s after a --launch. Launch: median of $runs runs."

{
    printf '{"date":%s,"machine":%s,"memory_gb":%s,"macos":%s,"runs":%s,"settle_seconds":%s,"launchers":[' \
        "$(json_str "$date")" "$(json_str "$machine")" "$memory" "$(json_str "$macos")" "$runs" "$settle"
    (IFS=,; printf '%s' "${entries[*]}")
    printf ']}\n'
} > "$json"
echo "Wrote $json"
