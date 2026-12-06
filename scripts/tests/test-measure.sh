#!/usr/bin/env bash
# Tests scripts/measure.sh: summarise_samples with canned samples, usage and
# the missing-process failure. Never samples a real app.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib.sh
. "$here/lib.sh"
script="$here/../measure.sh"

# shellcheck disable=SC1090
MEASURE_LIB_ONLY=1 . "$script"

row=$(printf '0.0 12M 0\n0.0 12M 0\n0.0 12M 0\n' | summarise_samples idle)
assert_eq '| idle | 0.00 | 0.00 | 0.0 | 12 | PASS |' "$row" "all-zero samples"

row=$(printf '0.4 98M 0\n0.8 101M 3\n' | summarise_samples busy)
assert_eq '| busy | 0.60 | 0.80 | 3.0 | 101 | FAIL |' "$row" "over every mark"

# Units: K and G convert to MB; top's trailing +/- is ignored.
row=$(printf '0.1 51200K 5+\n0.1 1G 5\n' | summarise_samples units)
assert_eq '| units | 0.10 | 0.10 | 0.0 | 1024 | FAIL |' "$row" "K and G units"
row=$(printf '0.1 51200K 5+\n' | summarise_samples units)
assert_eq '| units | 0.10 | 0.10 | 0.0 | 50 | PASS |' "$row" "K unit, +suffix"

# idlew is cumulative (measured): rate = (last - baseline) / samples at 1 s each.
# Baseline 10 comes from the dropped first sample; 3 samples, 13 - 10 = 3 -> 1.0.
row=$(printf '0.0 10M 11\n0.0 10M 12\n0.0 10M 13\n' | summarise_samples cum 10)
assert_eq '| cum | 0.00 | 0.00 | 1.0 | 10 | FAIL |' "$row" "cumulative idlew, exactly 1/s fails"
row=$(printf '0.0 10M 11\n0.0 10M 12\n0.0 10M 12\n' | summarise_samples cum 10)
assert_eq '| cum | 0.00 | 0.00 | 0.7 | 10 | PASS |' "$row" "cumulative idlew below 1/s"

row=$(printf '0.0 10M 0\n' | summarise_samples lbl "" " (powermetrics)")
assert_eq '| lbl (powermetrics) | 0.00 | 0.00 | 0.0 | 10 | PASS |' "$row" "suffix"

# powermetrics parsing: names with spaces match; no match fails (no zero).
r=$(printf 'Name ID CPU\nMy App 777 1.0 0.5 0.0 2.0 1.0\nMy App 777 1.0 0.5 0.0 4.0 1.0\n' | pm_wakeups 777)
assert_eq 3.000 "$r" "pm_wakeups mean, spaced name"
rc=0; r=$(printf 'Other 12 1.0 0.5 0.0 2.0 1.0\nNachtlicht 5 x\n' | pm_wakeups 777) || rc=$?
assert_eq 1 "$rc" "pm_wakeups no match exits 1"
assert_eq "" "$r" "pm_wakeups no match prints nothing"

# Missing process: exit 1 and the hint on stderr.
name="nachtlicht-measure-test-$$"
rc=0
err=$(bash "$script" --process "$name" --seconds 2 2>&1 >/dev/null) || rc=$?
assert_eq 1 "$rc" "missing process exit code"
case "$err" in *"Start the app first"*) ;; *) fail "missing hint: $err" ;; esac

# Usage errors exit 2; help exits 0.
rc=0; bash "$script" --bogus >/dev/null 2>&1 || rc=$?
assert_eq 2 "$rc" "unknown flag"
rc=0; bash "$script" --seconds abc >/dev/null 2>&1 || rc=$?
assert_eq 2 "$rc" "non-numeric seconds"
rc=0; bash "$script" --seconds 0 >/dev/null 2>&1 || rc=$?
assert_eq 2 "$rc" "zero seconds"
rc=0; bash "$script" -h >/dev/null 2>&1 || rc=$?
assert_eq 0 "$rc" "help"
echo "ok"
