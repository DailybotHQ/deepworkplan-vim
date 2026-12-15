#!/usr/bin/env bash
# Startup gate: the median startup overhead of this configuration over bare
# Neovim, against the budgets of docs/PERFORMANCE.md. The overhead is taken
# on one machine in one run, never as an absolute time, so a slow runner
# slows both legs alike.
#
# Usage: bash tests/perf/startup.sh [--runs N] [--json]
#   --runs N   measured runs per case (10 by default), after one warm-up
#   --json     print one JSON object instead of the table
# Needs: bash 3.2+, Neovim 0.12 or newer, python3.
# Hermetic: configuration, state, cache and data directories are scratch; the
#   user's own Neovim is never read or written.
# Exit: 0 within both budgets, 1 a budget exceeded, 2 a usage or run error.
set -euo pipefail

repo="$(cd "$(dirname "$0")/../.." && pwd -P)"
budget_file=30
budget_empty=45
runs=10
json=0

die() { # message -> stderr, exit 2
	echo "startup: $*" >&2
	exit 2
}

while [ "$#" -gt 0 ]; do
	case "$1" in
	--runs)
		[ "$#" -ge 2 ] || die "--runs needs a number"
		runs="$2"
		shift 2
		;;
	--json)
		json=1
		shift
		;;
	*) die "unknown argument: $1" ;;
	esac
done
[[ "$runs" =~ ^[1-9][0-9]*$ ]] || die "--runs needs a whole number above zero: $runs"
for tool in nvim python3; do
	command -v "$tool" >/dev/null 2>&1 || die "$tool not found on PATH"
done

unset NVIM_APPNAME VIMINIT EXINIT
export XDG_DATA_DIRS=/usr/local/share:/usr/share

root="$(mktemp -d)"
trap 'rm -rf "$root"' EXIT
for dir in config state cache data logs; do mkdir -p "$root/$dir"; done
ln -s "$repo" "$root/config/nvim"
export XDG_CONFIG_HOME="$root/config" XDG_STATE_HOME="$root/state"
export XDG_CACHE_HOME="$root/cache" XDG_DATA_HOME="$root/data"
cd "$repo"

# One run of one case; its log is logs/<case>.<run>.
measure() { # case run arguments...
	local log="$root/logs/$1.$2" status=0 output
	shift 2
	output="$(nvim --headless -i NONE --startuptime "$log" "$@" +qa! 2>&1)" || status=$?
	if [ "$status" -ne 0 ] || [ -n "$output" ]; then
		die "Neovim did not start cleanly (exit $status): $output"
	fi
}

# The cases take turns within a round, so a busy moment of the machine falls
# on every case and not on one. Round 0 is the warm-up.
run=0
while [ "$run" -le "$runs" ]; do
	measure clean_file "$run" --clean README.md
	measure config_file "$run" README.md
	measure clean_empty "$run" --clean
	measure config_empty "$run"
	run=$((run + 1))
done

python3 -I - "$root/logs" "$runs" "$budget_file" "$budget_empty" "$json" <<'PY'
import json
import re
import statistics
import sys

logs, runs, as_json = sys.argv[1], int(sys.argv[2]), sys.argv[5] == "1"
budgets = {"file": float(sys.argv[3]), "empty": float(sys.argv[4])}
CLOCK = re.compile(r"^(\d+\.\d+)  ")


def last_clock(path):
    clock = None
    with open(path, encoding="utf-8", errors="replace") as log:
        for line in log:
            found = CLOCK.match(line)
            if found:
                clock = float(found.group(1))
    if clock is None:
        print("startup: no clock entry in " + path, file=sys.stderr)
        sys.exit(2)
    return clock


report = {"runs": runs, "cases": {}, "ok": True}
for case, label in (("file", "opening a file"), ("empty", "no argument")):
    medians = {
        leg: statistics.median(last_clock(f"{logs}/{leg}_{case}.{n}") for n in range(1, runs + 1))
        for leg in ("clean", "config")
    }
    overhead = medians["config"] - medians["clean"]
    ok = overhead <= budgets[case]
    report["ok"] = report["ok"] and ok
    report["cases"][case] = {
        "clean_ms": round(medians["clean"], 1),
        "config_ms": round(medians["config"], 1),
        "overhead_ms": round(overhead, 1),
        "budget_ms": budgets[case],
        "ok": ok,
    }
    if not as_json:
        print(
            f"{label:<15} bare {medians['clean']:6.1f} ms   config {medians['config']:6.1f} ms   "
            f"overhead {overhead:+6.1f} ms   budget {budgets[case]:.0f} ms   {'OK' if ok else 'OVER'}"
        )
if as_json:
    print(json.dumps(report))
else:
    print(f"startup: {'OK' if report['ok'] else 'FAILED'} (medians of {runs} runs)")
sys.exit(0 if report["ok"] else 1)
PY
