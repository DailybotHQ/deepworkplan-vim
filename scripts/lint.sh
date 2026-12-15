#!/usr/bin/env bash
# Lint: every Lua file of the repository parses, and every shell script of
# the repository passes bash -n. The Lua files are checked with Neovim itself
# (loadfile), because the configuration runs on the Lua of Neovim; there is
# no separate Lua interpreter and no luac. The vendored skills under
# .agents/skills/ are never theirs to lint.
#
# Usage: bash scripts/lint.sh [path...]
#   No argument checks every tracked or untracked (not ignored) Lua file
#   under lua/ and tests/, and every shell script of the repository. Arguments
#   restrict the check to those files, whatever their directory.
# Needs: bash 3.2+, git, Neovim 0.12 or newer.
# Exit: 0 everything parses, 1 a syntax error, 2 a usage error.
set -euo pipefail

cd "$(dirname "$0")/.."

fail() { # message -> stderr, exit 2
	echo "lint: $*" >&2
	exit 2
}

command -v nvim >/dev/null 2>&1 || fail "nvim not found on PATH"

lua_files=()
shell_files=()
is_shell_script() { # path -> yes when its first line names a shell
	local first
	read -r first <"$1" 2>/dev/null || return 1
	[[ "$first" =~ ^#![[:space:]]*([^[:space:]]*/)?(env[[:space:]]+)?(ba|da|k|z)?sh([[:space:]]|$) ]]
}
add_file() { # path
	local path="$1"
	[ -f "$path" ] || return 0
	case "$path" in
	.agents/skills/*) return 0 ;;
	esac
	case "$path" in
	*.lua) lua_files+=("$path") ;;
	*.sh) shell_files+=("$path") ;;
	*)
		if is_shell_script "$path"; then
			shell_files+=("$path")
		fi
		;;
	esac
}

if [ "$#" -eq 0 ]; then
	# Tracked and untracked, not ignored: git knows what belongs to the tree.
	while IFS= read -r -d '' path; do
		add_file "$path"
	done < <(git ls-files -z --cached --others --exclude-standard)
else
	for path in "$@"; do
		[ -f "$path" ] || fail "no such file: $path"
		add_file "$path"
	done
fi

if [ "${#lua_files[@]}" -eq 0 ] && [ "${#shell_files[@]}" -eq 0 ]; then
	fail "no Lua file and no shell script to check"
fi

work="$(mktemp -d)"
trap '[ -d "$work" ] && rm -rf "$work"' EXIT

# The user's own Neovim state is never touched: the cache and state
# directories of the run are scratch ones.
export XDG_CACHE_HOME="$work/cache" XDG_STATE_HOME="$work/state" XDG_DATA_HOME="$work/data"

if [ "${#lua_files[@]}" -gt 0 ]; then
	cat >"$work/parse.lua" <<'LUA'
-- Syntax-check every Lua file named on the command line; stop at the first
-- syntax error and exit non-zero.
for _, path in ipairs(arg) do
	local compiled, err = loadfile(path)
	if compiled == nil then
		io.stderr:write(tostring(err), "\n")
		vim.cmd("cquit 1")
	end
end
LUA
	# Neovim prints the file and the line of the first syntax error.
	if ! nvim --clean --headless -i NONE -l "$work/parse.lua" "${lua_files[@]}"; then
		echo "lint: ${#lua_files[@]} Lua file(s) to check; a Lua file does not parse" >&2
		exit 1
	fi
fi

for path in "${shell_files[@]+"${shell_files[@]}"}"; do
	if ! bash -n "$path" 2>"$work/sh.err"; then
		sed 's/^/lint: /' "$work/sh.err" >&2
		exit 1
	fi
done

echo "lint: OK (${#lua_files[@]} Lua file(s), ${#shell_files[@]} shell script(s))"
