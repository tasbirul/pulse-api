#!/bin/bash
# Report the health of a Linux host: CPU, memory, disks, load and the largest processes.
# Run with --help for the options and exit codes.
set -Eeuo pipefail
export LC_ALL=C

# Without this, a failing command would exit with 1, which means "warning".
trap 'echo "system_health: failed on line $LINENO" >&2; exit 3' ERR

WARN_PERCENT=${WARN_PERCENT:-80}
CRIT_PERCENT=${CRIT_PERCENT:-90}
# Load average per CPU core, times 100: 100 means every core is busy.
WARN_LOAD=${WARN_LOAD:-100}
CRIT_LOAD=${CRIT_LOAD:-200}
# A log file to append one line per run to. Empty means no log.
HEALTH_LOG=${HEALTH_LOG:-}
LOG_MAX_BYTES=${LOG_MAX_BYTES:-1048576}
LOG_KEEP=${LOG_KEEP:-5}

usage() {
    cat <<USAGE
Usage: system_health.sh [--cpu] [--mem] [--disk] [--json] [--help]

  --cpu    CPU use and load average
  --mem    memory use and the 5 processes using the most memory
  --disk   every mounted filesystem
  --json   print JSON
  --help   this text
With none of --cpu, --mem and --disk, everything is shown.

Exit code: 0 healthy, 1 warning, 2 critical, 3 the script itself failed.
Warning at ${WARN_PERCENT}% and critical at ${CRIT_PERCENT}% for CPU, memory and disks.
Load per core: warning at $WARN_LOAD%, critical at $CRIT_LOAD%.
Set HEALTH_LOG to a file to keep a log. It is rotated at $LOG_MAX_BYTES bytes, keeping $LOG_KEEP old files.
USAGE
}

worst=0
problems=()
summary=()

# check NAME VALUE WARN CRIT: set "state" and remember the worst result.
check() {
    state=ok
    local level=0
    if [ "$2" -ge "$4" ]; then
        state=critical level=2
    elif [ "$2" -ge "$3" ]; then
        state=warning level=1
    fi
    if [ "$level" -gt 0 ]; then
        problems+=("$state: $1 is at $2%")
    fi
    if [ "$level" -gt "$worst" ]; then
        worst=$level
    fi
}

# Print a value as a JSON string.
json_string() {
    local s=${1//\\/\\\\}
    s=${s//\"/\\\"}
    printf '"%s"' "${s//[[:cntrl:]]/ }"
}

# Join the arguments with commas.
join() {
    local IFS=,
    echo "$*"
}

# "total idle" CPU time since boot, from the first line of /proc/stat.
cpu_times() {
    awk '/^cpu / { print $2+$3+$4+$5+$6+$7+$8+$9, $5+$6 }' /proc/stat
}

collect_cpu() {
    local total1 idle1 total2 idle2 percent cores one five fifteen load_percent
    read -r total1 idle1 < <(cpu_times)
    sleep 1
    read -r total2 idle2 < <(cpu_times)
    percent=$((100 - 100 * (idle2 - idle1) / (total2 - total1)))
    check CPU "$percent" "$WARN_PERCENT" "$CRIT_PERCENT"
    text+="CPU:     ${percent}% used [$state]"$'\n'
    json+=("\"cpu\":{\"used_percent\":$percent,\"status\":\"$state\"}")
    summary+=("cpu=${percent}%")

    cores=$(nproc)
    read -r one five fifteen _ </proc/loadavg
    # The 5-minute figure, so a short spike does not count.
    load_percent=$(awk -v l="$five" -v c="$cores" 'BEGIN { printf "%d", 100 * l / c }')
    check "load per core" "$load_percent" "$WARN_LOAD" "$CRIT_LOAD"
    text+="Load:    $one $five $fifteen (1, 5, 15 min) on $cores cores [$state]"$'\n'
    json+=("\"load\":{\"1m\":$one,\"5m\":$five,\"15m\":$fifteen,\"cores\":$cores,\"status\":\"$state\"}")
    summary+=("load5=$five")
}

collect_memory() {
    local total available percent pid rss name
    local processes=()
    total=$(awk '/^MemTotal:/ { print int($2 / 1024) }' /proc/meminfo)
    # "Available" counts cache that the kernel can free, so it is not "used".
    available=$(awk '/^MemAvailable:/ { print int($2 / 1024) }' /proc/meminfo)
    percent=$((100 * (total - available) / total))
    check memory "$percent" "$WARN_PERCENT" "$CRIT_PERCENT"
    text+="Memory:  ${percent}% used, $available of $total MB available [$state]"$'\n'
    json+=("\"memory\":{\"used_percent\":$percent,\"total_mb\":$total,\"available_mb\":$available,\"status\":\"$state\"}")
    summary+=("mem=${percent}%")

    text+="Top 5 processes by memory:"$'\n'
    while read -r pid rss name; do
        text+="$(printf '  %7s %6s MB  %s' "$pid" "$((rss / 1024))" "$name")"$'\n'
        processes+=("{\"pid\":$pid,\"memory_mb\":$((rss / 1024)),\"name\":$(json_string "$name")}")
    done < <(ps -eo pid=,rss=,comm= --sort=-rss | awk 'NR <= 5')
    json+=("\"top_processes\":[$(join "${processes[@]}")]")
}

collect_disks() {
    local type percent mount fullest=0
    local disks=()
    text+="Filesystems:"$'\n'
    # Memory-backed and read-only image filesystems are left out, and so are Docker's
    # overlays, which repeat the disk they are on. An overlay at / is the root itself.
    while read -r _ type _ _ _ percent mount; do
        case "$type" in
            tmpfs | devtmpfs | squashfs | efivarfs) continue ;;
            overlay) [ "$mount" = / ] || continue ;;
        esac
        percent=${percent%\%}
        [[ $percent =~ ^[0-9]+$ ]] || continue
        check "disk $mount" "$percent" "$WARN_PERCENT" "$CRIT_PERCENT"
        text+="$(printf '  %3s%%  %-8s %s [%s]' "$percent" "$type" "$mount" "$state")"$'\n'
        disks+=("{\"mount\":$(json_string "$mount"),\"type\":\"$type\",\"used_percent\":$percent,\"status\":\"$state\"}")
        if [ "$percent" -gt "$fullest" ]; then fullest=$percent; fi
    # df exits with an error if one mount cannot be read; the others are still listed.
    done < <(df -PT 2>/dev/null | awk 'NR > 1' || true)
    if [ "${#disks[@]}" -eq 0 ]; then
        echo "system_health: df listed no filesystems" >&2
        exit 3
    fi
    json+=("\"disks\":[$(join "${disks[@]}")]")
    summary+=("fullest_disk=${fullest}%")
}

# Move log to log.1, log.1 to log.2 and so on, once the log is big enough.
rotate_log() {
    local i
    [ -f "$HEALTH_LOG" ] || return 0
    [ "$(stat -c %s "$HEALTH_LOG")" -ge "$LOG_MAX_BYTES" ] || return 0
    for ((i = LOG_KEEP - 1; i >= 1; i--)); do
        if [ -f "$HEALTH_LOG.$i" ]; then mv "$HEALTH_LOG.$i" "$HEALTH_LOG.$((i + 1))"; fi
    done
    mv "$HEALTH_LOG" "$HEALTH_LOG.1"
}

main() {
    local want_cpu=false want_mem=false want_disk=false as_json=false
    while [ $# -gt 0 ]; do
        case "$1" in
            --cpu) want_cpu=true ;;
            --mem) want_mem=true ;;
            --disk) want_disk=true ;;
            --json) as_json=true ;;
            --help)
                usage
                return 0
                ;;
            *)
                echo "system_health: unknown option: $1" >&2
                usage >&2
                exit 3
                ;;
        esac
        shift
    done
    if ! $want_cpu && ! $want_mem && ! $want_disk; then
        want_cpu=true want_mem=true want_disk=true
    fi

    text=""
    json=()
    if $want_cpu; then collect_cpu; fi
    if $want_mem; then collect_memory; fi
    if $want_disk; then collect_disks; fi

    local names=(healthy warning critical) now host
    now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
    host=$(uname -n)
    if $as_json; then
        echo "{\"time\":\"$now\",\"host\":$(json_string "$host"),\"status\":\"${names[worst]}\",$(join "${json[@]}")}"
    else
        printf 'Health of %s at %s: %s\n%s' "$host" "$now" "${names[worst]}" "$text"
    fi

    if [ -n "$HEALTH_LOG" ]; then
        rotate_log
        local line="$now ${names[worst]} ${summary[*]}"
        if [ "${#problems[@]}" -gt 0 ]; then line+=" | $(join "${problems[@]}")"; fi
        echo "$line" >>"$HEALTH_LOG"
    fi
    exit "$worst"
}

main "$@"
