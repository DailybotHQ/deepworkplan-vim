#!/usr/bin/env bash
# Smoke suite: headless Neovim over the real configuration. A smoke is a
# tests/smoke/<name>.lua that asserts on the editor it booted (see
# tests/smoke/README.md). A smoke is green only when it prints its
# `OK <name>:` line, exits 0 and reports no Lua error on the command line.
#
# Usage: bash tests/smoke/run.sh [name...]
#   No argument runs every smoke except harness.lua, in name order.
#   Arguments select smokes by name; an unknown name fails before any runs.
# Needs: bash 3.2+, Neovim 0.12 or newer.
# Hermetic: every smoke runs with its own scratch configuration, state, cache
#   and data directories; the user's own Neovim state is never read or
#   written. The scratch configuration directory links `nvim` to this
#   repository, so the repository is the configuration. $XDG_DATA_DIRS is set
#   to the documented default, so a terminal that adds a site directory
#   cannot change the boot.
# Exit: 0 every smoke green, 1 a smoke failed, 2 a usage error.
set -euo pipefail

# The physical path of the repository: the smokes compare it with resolved paths.
repo="$(cd "$(dirname "$0")/../.." && pwd -P)"
suite="$repo/tests/smoke"

fail() { # message -> stderr, exit 2
	echo "smokes: $*" >&2
	exit 2
}

command -v nvim >/dev/null 2>&1 || fail "nvim not found on PATH"
version="$(nvim --version | head -n 1)"
if [[ "$version" =~ ^NVIM\ v([0-9]+)\.([0-9]+) ]] &&
	{ [ "${BASH_REMATCH[1]}" -gt 0 ] || [ "${BASH_REMATCH[2]}" -ge 12 ]; }; then
	:
else
	fail "Neovim 0.12 or newer is needed; found: $version"
fi
[ -f "$repo/init.lua" ] || fail "init.lua not found in $repo"

# Nothing of the user's environment may reach the boot.
unset NVIM_APPNAME VIMINIT EXINIT
export XDG_DATA_DIRS=/usr/local/share:/usr/share

smokes=()
if [ "$#" -eq 0 ]; then
	for file in "$suite"/*.lua; do
		[ -e "$file" ] || continue
		name="$(basename "$file" .lua)"
		[ "$name" = "harness" ] && continue
		smokes+=("$name")
	done
	if [ "${#smokes[@]}" -eq 0 ]; then
		fail "no smoke found under $suite"
	fi
else
	for name in "$@"; do
		name="${name%.lua}"
		if [ ! -f "$suite/$name.lua" ] || [ "$name" = "harness" ]; then
			fail "unknown smoke: $name"
		fi
		smokes+=("$name")
	done
fi

root="$(mktemp -d)"
trap '[ -d "$root" ] && rm -rf "$root"' EXIT

failed=0
for name in "${smokes[@]}"; do
	home="$root/$name"
	mkdir -p "$home/config" "$home/state" "$home/cache" "$home/data"
	ln -s "$repo" "$home/config/nvim"
	status=0
	output="$(cd "$repo" &&
		DWP_SMOKE_ROOT="$home" XDG_CONFIG_HOME="$home/config" XDG_DATA_HOME="$home/data" \
			XDG_STATE_HOME="$home/state" XDG_CACHE_HOME="$home/cache" \
			nvim --headless -u "$repo/init.lua" -c "luafile tests/smoke/$name.lua" +qa! 2>&1)" || status=$?

	# Neovim exits 0 after a Lua error on the command line, so the exit code
	# alone is not a pass: the OK line must be there and no error reported.
	if [ "$status" -eq 0 ] && grep -q "^OK $name: " <<<"$output" &&
		! grep -q "^Error in \|^[[:space:]]*E[0-9][0-9]*:" <<<"$output"; then
		detail="$(sed -n "s/^OK $name: \(.*\)$/\1/p" <<<"$output")"
		echo "$name: OK ($detail)"
	else
		failed=$((failed + 1))
		echo "$name: FAIL" >&2
		# What Neovim printed, indented, on stderr.
		while IFS= read -r line; do
			printf '    %s\n' "$line" >&2
		done <<<"$output"
		echo "    exit status: $status" >&2
	fi
done

total="${#smokes[@]}"
if [ "$failed" -eq 0 ]; then
	echo "smokes: OK ($total smoke$([ "$total" -eq 1 ] || echo s))"
else
	echo "smokes: FAILED ($failed of $total)" >&2
	exit 1
fi
