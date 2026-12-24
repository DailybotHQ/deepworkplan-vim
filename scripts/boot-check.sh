#!/usr/bin/env bash
# Boot check: start a configuration the way a person does, headless, and fail
# when anything is wrong. The smokes run in scratch directories; this one
# uses the data and state directories of whoever runs it, so it also sees
# what another setup left there.
#
#   1. with no argument: the explorer, the start page and the health report,
#      which is the self-check that closes an installation;
#   2. with a file: it opens, highlights and saves.
#
# Usage: bash scripts/boot-check.sh [configuration directory]
#   Default: the checkout this script is in.
# Needs: bash, Neovim 0.12 or newer.
# Exit: 0 it boots clean, 1 it does not, 2 it cannot run.
set -euo pipefail

target="${1:-$(dirname "${BASH_SOURCE[0]}")/..}"
command -v nvim >/dev/null 2>&1 || {
	echo "boot-check: nvim not found on PATH" >&2
	exit 2
}
[ -f "$target/init.lua" ] || {
	echo "boot-check: no init.lua in $target" >&2
	exit 2
}
target="$(cd "$target" && pwd -P)"

scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
mkdir "$scratch/config"
ln -s "$target" "$scratch/config/nvim"
printf 'local answer = 41\n' >"$scratch/file.lua"
unset NVIM_APPNAME VIMINIT EXINIT
boot() { # <nvim arguments...>
	(cd "$scratch" && XDG_CONFIG_HOME="$scratch/config" nvim --headless "$@" </dev/null 2>&1)
}
fail() {
	echo "boot-check: FAILED ($1)" >&2
	printf '%s\n' "$output" | sed 's/^/  /' | head -n 40 >&2
	exit 1
}

output="$(boot -c 'lua if not pcall(function() require("dwpvim.health").self_check() end) then vim.cmd("cquit 1") end')" ||
	fail "the self-check"
output="$(boot file.lua -c 'lua assert(vim.treesitter.highlighter.active[vim.api.nvim_get_current_buf()] or vim.bo.syntax == "lua", "no highlighting") vim.cmd("substitute/41/42/ | wqall")' -c 'cquit 1')" ||
	fail "opening a file"
[ "$(cat "$scratch/file.lua")" = "local answer = 42" ] || fail "the file was not saved"
echo "boot-check: OK ($target boots clean)"
