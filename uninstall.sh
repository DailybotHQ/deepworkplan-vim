#!/usr/bin/env bash
#
# DeepWorkPlan Vim — uninstaller.
#
#   bash ~/.config/nvim/uninstall.sh [--dir <path>]
#
# Removes the configuration directory, and only when it holds a DeepWorkPlan
# Vim. It lists what it will remove first, asks, and removes nothing without
# a typed yes: a run without a terminal changes nothing. When the installer
# had moved an earlier configuration aside, it offers to bring it back.
# Neovim stays, and so does every other file, which is named at the end.
#
set -euo pipefail

# One function, called on the last line: bash has read all of this file
# before the directory that holds it goes away.
main() {
	# The same directory as install.sh: a relative XDG_CONFIG_HOME does not count.
	local config_home="$HOME/.config"
	case "${XDG_CONFIG_HOME:-}" in /*) config_home="$XDG_CONFIG_HOME" ;; esac
	local dest="${DWP_VIM_DIR:-$config_home/nvim}"
	local backup="$HOME/.config/previous-deepworkplan-vim"

	say() { printf '%s\n' "$*"; }
	die() {
		printf 'uninstall.sh: %s\n' "$*" >&2
		exit 1
	}
	usage() {
		say "Usage: bash uninstall.sh [--dir <path>]"
		say ""
		say "  --dir <path>  the configuration directory (default ~/.config/nvim,"
		say "                or nvim in \$XDG_CONFIG_HOME)"
		say "                env: DWP_VIM_DIR"
		say "  -h, --help    show this help"
		say ""
		say "It lists what it removes and asks; without a terminal it changes nothing."
	}

	while [ "$#" -gt 0 ]; do
		case "$1" in
			--dir)
				[ -n "${2:-}" ] || die "--dir needs a path"
				dest="$2"
				shift 2
				;;
			--dir=*)
				dest="${1#*=}"
				shift
				;;
			-h | --help)
				usage
				exit 0
				;;
			*)
				usage >&2
				printf '\nuninstall.sh: unknown option: %s\n' "$1" >&2
				exit 2
				;;
		esac
	done

	case "$dest" in
		'' | -*) die "--dir needs a path (got '$dest')" ;;
		/*) ;;
		*) dest="$PWD/$dest" ;;
	esac
	while [ "$dest" != "/" ] && [ "${dest%/}" != "$dest" ]; do
		dest="${dest%/}"
	done

	# A typed yes, from the terminal and from nowhere else. 2: there is none.
	ask() {
		local answer=""
		# A real open: without a controlling terminal the node is readable,
		# and opening it fails.
		{ : </dev/tty; } 2>/dev/null || return 2
		printf '%s [y/N]: ' "$1" >/dev/tty
		IFS= read -r answer </dev/tty || return 1
		case "$answer" in
			[Yy] | [Yy][Ee][Ss]) return 0 ;;
			*) return 1 ;;
		esac
	}

	# The top of a git checkout, and not a folder inside another one.
	is_checkout() {
		local top
		top="$(git -C "$1" rev-parse --show-toplevel 2>/dev/null)" || return 1
		[ "$top" = "$(cd "$1" && pwd -P)" ]
	}
	# Version 2 by its boot chain next to this script; version 1, or a checkout
	# with files missing, only by where it came from.
	is_ours() {
		[ -f "$1/lua/dwpvim/init.lua" ] && [ -f "$1/uninstall.sh" ] && return 0
		is_checkout "$1" || return 1
		git -C "$1" remote get-url origin 2>/dev/null | grep -qi 'deepworkplan-vim'
	}

	if [ ! -e "$dest" ] && [ ! -L "$dest" ]; then
		die "there is nothing at $dest"
	fi
	[ -d "$dest" ] || die "$dest is not a directory — nothing was changed"
	local real
	real="$(cd "$dest" && pwd -P)"
	case "$real" in
		/ | "$(cd "$HOME" && pwd -P)") die "refusing to remove $real" ;;
	esac
	is_ours "$dest" || die "$dest does not hold a DeepWorkPlan Vim — nothing was changed"

	say "This removes:"
	if [ -L "$dest" ]; then
		say "  $dest   (only the link; $real stays)"
	else
		say "  $dest   (the configuration, with your dwpvim.json in it)"
		if is_checkout "$dest"; then
			local edits ignored stashes commits kept
			edits="$(git --no-optional-locks -C "$dest" status --porcelain 2>/dev/null | grep -c . || true)"
			commits="$(git -C "$dest" rev-list --count HEAD --branches --not --remotes --tags '--glob=refs/dwp-vim/*' 2>/dev/null || echo 0)"
			ignored="$(git --no-optional-locks -C "$dest" status --porcelain --ignored 2>/dev/null | grep -c '^!!' || true)"
			stashes="$(git -C "$dest" stash list 2>/dev/null | grep -c . || true)"
			kept="$(git -C "$dest" rev-parse --absolute-git-dir)/dwp-vim-settings.json"
			[ "$edits" = 0 ] || say "  ! $edits file(s) in it were changed or added, and go with it"
			[ "$commits" = 0 ] || say "  ! $commits commit(s) in it are in no tag and no remote branch, and go with it"
			[ "$stashes" = 0 ] || say "  ! $stashes stash(es) of changes go with it"
			[ "$ignored" = 0 ] || say "  ! $ignored ignored file(s) or folder(s) go with it (git status --ignored lists them)"
			[ ! -e "$kept" ] || say "  ! settings that an interrupted update put aside go with it: $kept"
		fi
	fi

	local answer=0
	ask "Remove it?" || answer=$?
	if [ "$answer" -eq 2 ]; then
		die "there is no terminal to ask on — nothing was changed. Run it in a terminal."
	fi
	if [ "$answer" -ne 0 ]; then
		say "Nothing was changed."
		exit 0
	fi
	# Out of the directory that goes away.
	cd /
	if [ -L "$dest" ]; then
		rm -f -- "$dest"
	else
		rm -rf -- "$dest"
	fi
	say "Removed $dest"

	if [ -d "$backup" ]; then
		if ask "Bring your earlier configuration back from $backup?"; then
			if [ -e "$dest" ] || [ -L "$dest" ]; then
				die "$dest appeared meanwhile — your earlier configuration is still at $backup"
			fi
			mv -- "$backup" "$dest" || die "could not move it — it is still at $backup"
			say "Restored $dest"
		else
			say "Your earlier configuration stays at $backup"
		fi
	fi

	# What stays, by name.
	local name left=() path
	name="$(basename "$dest")"
	for path in \
		"${XDG_STATE_HOME:-$HOME/.local/state}/$name/dwpvim" \
		"${XDG_DATA_HOME:-$HOME/.local/share}/$name/site/pack/pckr" \
		"${XDG_DATA_HOME:-$HOME/.local/share}/$name/pckr" \
		"${XDG_DATA_HOME:-$HOME/.local/share}/$name/mason" \
		"$HOME/.local/opt"/nvim-v*; do
		if [ -d "$path" ]; then left+=("$path"); fi
	done
	if [ "${#left[@]}" -gt 0 ]; then
		say ""
		say "These were left in place: the recent files, what version 1 installed, and"
		say "the Neovim that --nvim installed (linked as ~/.local/bin/nvim):"
		for path in "${left[@]}"; do say "  $path"; done
	fi
}

main "$@"
