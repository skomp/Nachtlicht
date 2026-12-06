#!/usr/bin/env bash
# Samples CPU, wake-ups and resident memory of a RUNNING Nachtlicht and prints
# one Markdown table row. Run it yourself against a live app; see
# docs/performance.md.
set -euo pipefail

usage() {
    cat <<'USAGE'
usage: measure.sh [--seconds N] [--process NAME] [--extended] [--label TEXT]

Sample a running Nachtlicht once a second and print one Markdown row:
  | label | mean CPU % | max CPU % | wake-ups/s | max RSS MB | PASS/FAIL |
PASS means CPU < 0.5, wake-ups < 1 and RSS < 100.

  --seconds N      Sampling time in seconds (default 120).
  --process NAME   Process name (default Nachtlicht).
  --extended       Same as --process NachtlichtExtended.
  --label TEXT     First column of the row (default: the process name).
  -h, --help       Show this help.

Wake-ups come from top's idlew column. Run with sudo to take them from
powermetrics instead; the row is then marked (powermetrics).
USAGE
}

# summarise_samples <label> [idlew-baseline] [label-suffix]
# Reads "cpu mem idlew" lines (one per second, first top sample already
# dropped) on stdin and prints the table row. top's idlew is a cumulative
# count, so wake-ups/s = (last idlew - baseline) / number of samples. The
# baseline is the idlew of the dropped first sample; it defaults to the idlew
# of the first line, which then counts one interval fewer.
summarise_samples() {
    local label=$1 base=${2:-} suffix=${3:-}
    awk -v label="$label" -v base="$base" -v suffix="$suffix" '
        function num(s) { sub(/[^0-9.]+$/, "", s); return s + 0 }
        function mb(s,   u, v) {
            u = s; sub(/[0-9.]+/, "", u); v = num(s)
            if (u ~ /^[Kk]/) return v / 1024
            if (u ~ /^[Gg]/) return v * 1024
            if (u ~ /^[Bb]/) return v / 1048576
            return v
        }
        NF >= 3 {
            n++
            c = num($1); sum += c; if (c > maxc) maxc = c
            m = mb($2); if (m > maxm) maxm = m
            w = num($3)
            if (n == 1) first = w
            last = w
        }
        END {
            if (n == 0) { print "no samples" > "/dev/stderr"; exit 1 }
            if (base == "") { b = first; d = n - 1 } else { b = base + 0; d = n }
            wake = (d > 0) ? (last - b) / d : 0
            if (wake < 0) wake = 0
            mean = sum / n
            ok = (mean < 0.5 && wake < 1 && maxm < 100)
            printf "| %s%s | %.2f | %.2f | %.1f | %.0f | %s |\n", \
                label, suffix, mean, maxc, wake, maxm, ok ? "PASS" : "FAIL"
        }'
}

# pm_wakeups <pid>: reads powermetrics --samplers tasks text on stdin and
# prints the mean interrupt wake-ups/s for the pid; prints nothing and returns
# 1 when no row matches. A row matches when some field after the first equals
# the pid and every field after it is numeric, so names with spaces work.
# Which numeric column is "Intr wakeups" is unverified (needs sudo): it takes
# the second-to-last field.
pm_wakeups() {
    awk -v pid="$1" '
        {
            for (i = 2; i <= NF - 2; i++) {
                if ($i != pid) continue
                ok = 1
                for (j = i + 1; j <= NF; j++) if ($j !~ /^[0-9]+(\.[0-9]+)?$/) ok = 0
                if (ok) { s += $(NF - 1); n++; break }
            }
        }
        END { if (n) printf "%.3f\n", s / n; else exit 1 }'
}

[ -z "${MEASURE_LIB_ONLY:-}" ] || return 0

seconds=120
process=Nachtlicht
label=""
while [ "$#" -gt 0 ]; do
    case "$1" in
        -h | --help) usage; exit 0 ;;
        --seconds | --process | --label)
            [ "$#" -ge 2 ] || { usage >&2; exit 2; }
            case "$1" in
                --seconds) seconds=$2 ;;
                --process) process=$2 ;;
                --label) label=$2 ;;
            esac
            shift 2 ;;
        --extended) process=NachtlichtExtended; shift ;;
        *) usage >&2; exit 2 ;;
    esac
done
case "$seconds" in
    "" | *[!0-9]*) echo "measure.sh: --seconds must be a positive integer" >&2; exit 2 ;;
esac
if [ "$seconds" -lt 1 ]; then
    echo "measure.sh: --seconds must be a positive integer" >&2; exit 2
fi
[ -n "$label" ] || label=$process

pid=$(pgrep -x "$process" | head -n 1 || true)
if [ -z "$pid" ]; then
    echo "measure.sh: $process is not running. Start the app first." >&2
    exit 1
fi

suffix=""
wake_file=""
pm_pid=""
if [ "$(id -u)" -eq 0 ]; then
    suffix=" (powermetrics)"
    wake_file=$(mktemp "${TMPDIR:-/tmp}/measure-pm.XXXXXX")
    trap 'rm -f "$wake_file"; [ -z "$pm_pid" ] || kill "$pm_pid" 2>/dev/null || true' EXIT
    powermetrics --samplers tasks --show-process-energy -i 1000 -n "$seconds" \
        >"$wake_file" 2>/dev/null &
    pm_pid=$!
fi

# top prints a header block per sample, then the process row "pid cpu mem idlew".
samples=$(top -l "$((seconds + 1))" -s 1 -pid "$pid" -stats pid,cpu,mem,idlew \
    | awk -v pid="$pid" '$1 == pid { print $2, $3, $4 }')
if [ -z "$samples" ]; then
    echo "measure.sh: no samples; did $process exit?" >&2
    exit 1
fi
base=$(printf '%s\n' "$samples" | head -n 1 | awk '{ sub(/[^0-9.]+$/, "", $3); print $3 }')
rows=$(printf '%s\n' "$samples" | tail -n +2)

pm_rate=""
if [ -n "$pm_pid" ]; then
    wait "$pm_pid" 2>/dev/null || true
    pm_rate=$(pm_wakeups "$pid" <"$wake_file" || true)
fi
if [ -n "$pm_rate" ]; then
    # Feed it through the same function as a cumulative count (w * sample number).
    printf '%s\n' "$rows" | awk -v w="$pm_rate" '{ print $1, $2, w * NR }' |
        summarise_samples "$label" 0 "$suffix"
else
    if [ -n "$pm_pid" ]; then
        echo "measure.sh: powermetrics output had no row for pid $pid; using top idlew" >&2
        suffix=" (top idlew, powermetrics found no rows)"
    fi
    printf '%s\n' "$rows" | summarise_samples "$label" "$base" "$suffix"
fi
