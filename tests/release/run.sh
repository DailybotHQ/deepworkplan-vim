#!/usr/bin/env bash
# Self-test of scripts/release-plan.sh and scripts/release-assets.sh, in
# throwaway repositories: which commit is a release, which one is not, which
# one is refused, and what the assets of a tag are. And of
# scripts/check-workflows.sh, with planted faults.
#
# Needs: bash, git, python3. Exit: 0 every case holds, 1 one does not.
set -uo pipefail
cd "$(dirname "$0")/../.." || exit 1
root="$PWD"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
passed=0 failed=0

g() { git -C "$repo" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false -c tag.gpgsign=false -c core.hooksPath=/dev/null "$@"; }
tree() { # <version of the surface> [version of the changelog]
	mkdir -p "$repo/addon" "$repo/scripts"
	printf '{ "version": "%s" }\n' "$1" >"$repo/addon/surface.json"
	printf '# Changelog\n\n## [Unreleased]\n\n## [%s] - 2026-01-01\n\n- Something.\n' "${2:-$1}" >"$repo/CHANGELOG.md"
	cp "$root"/scripts/release-*.sh "$repo/scripts/"
	echo "echo $1" >"$repo/install.sh"
}
commit() { # <message>
	g add -A
	g commit -q --allow-empty -m "$1"
}
start() { # a repository whose last release is v1.4.2
	repo="$(mktemp -d "$work/repo.XXXXXX")"
	git init -q -b main "$repo"
	tree v1.4.2
	commit "feat: the past"
	g tag v1.4.2
	g tag v9.0.0-rc.1 # no release
}
case_() { # <label> <want status> <want publish> <want tag or part of the message>
	local out status=0
	out="$(cd "$repo" && bash scripts/release-plan.sh 2>"$work/err")" || status=$?
	if [ "$status" = "$2" ] && { [ -z "$3" ] || [ "${out%%$'\n'*}" = "publish=$3" ]; } &&
		[[ "$out $(cat "$work/err")" == *"$4"* ]]; then
		passed=$((passed + 1))
	else
		failed=$((failed + 1))
		echo "  FAIL $1: status $status, $out, $(cat "$work/err")"
	fi
}

start; commit "docs: a word"
case_ "the tree describes the last release" 0 false "nothing to publish"
tree v1.4.3; commit "fix: a thing"
case_ "a patch" 0 true "tag=v1.4.3"
commit "feat(ui): a feature"
case_ "a feature needs a minor version" 1 "" "v1.5.0, and addon/surface.json names v1.4.3"
tree v1.5.0; commit "chore: release"
case_ "a minor version" 0 true "tag=v1.5.0"
commit "chore: last word

[skip release]"
case_ "skipped" 0 false "skip release"
start; tree v2.0.0; commit "feat!: another editor"
case_ "a major version, by the mark" 0 true "tag=v2.0.0"
start; tree v2.0.0; commit "feat(core)!: another editor"
case_ "by the mark after a scope" 0 true "tag=v2.0.0"
start; tree v2.0.0; commit "feat: another editor

BREAKING CHANGE: everything"
case_ "by the footer" 0 true "tag=v2.0.0"
start; tree v2.0.0; commit "feat: another editor"
case_ "a major version that no commit announces" 1 "" "v1.5.0, and addon/surface.json names v2.0.0"
start; tree v1.4.3 v1.4.2; commit "fix: a thing"
case_ "no section in the changelog" 1 "" "CHANGELOG has no section for v1.4.3"
start; tree latest; commit "fix: a thing"
case_ "no version" 1 "" "names no release"
start; tree v1.4.3; commit "fix: a thing"; g tag v1.4.3
case_ "tagged, and perhaps not published" 0 true "tag=v1.4.3"

# The assets come from the tag, and their checksums hold.
echo "changed later" >"$repo/install.sh"
(cd "$repo" && bash scripts/release-assets.sh v1.4.3 "$work/assets") >/dev/null 2>&1
if command -v sha256sum >/dev/null 2>&1; then check="sha256sum -c"; else check="shasum -a 256 -c"; fi
for sums in SHA256SUMS install.sh.sha256; do
	if (cd "$work/assets" && $check "$sums" >/dev/null 2>&1); then
		passed=$((passed + 1))
	else
		failed=$((failed + 1))
		echo "  FAIL $sums does not hold"
	fi
done
if [ "$(cat "$work/assets/install.sh")" = "echo v1.4.3" ] && [ -f "$work/assets/surface.json" ] &&
	[ -f "$work/assets/deepworkplan-vim-v1.4.3.tar.gz" ]; then
	passed=$((passed + 1))
else
	failed=$((failed + 1))
	echo "  FAIL the assets are not those of the tag"
fi

# scripts/check-workflows.sh over a copy of .github with one planted fault.
if command -v ruby >/dev/null 2>&1; then
	planted() { # <label> <file> <sed expression> <part of the message>
		local copy out status=0
		copy="$(mktemp -d "$work/flows.XXXXXX")"
		cp -R .github scripts tests "$copy/"
		sed "$3" ".github/$2" >"$copy/.github/$2"
		out="$(bash scripts/check-workflows.sh "$copy" 2>&1)" || status=$?
		if [ "$status" = 1 ] && [[ "$out" == *"$4"* ]]; then
			passed=$((passed + 1))
		else
			failed=$((failed + 1))
			echo "  FAIL $1: status $status, $out"
		fi
	}
	planted "a job with more rights" workflows/auto-release.yml 's/permissions: { contents: write }/permissions: write-all/' "does not know"
	planted "rights where none are due" workflows/ci.yml 's/^    name: Lint$/    permissions: { contents: write }/' "does not know"
	planted "an action by tag" workflows/ci.yml 's/@[0-9a-f]\{40\}/@v7/' "not pinned"
	planted "an expression in a composite action" actions/neovim/action.yml 's/set -euo pipefail/echo ${{ github.head_ref }}/' "an expression inside"
	planted "a job the gate forgets" workflows/ci.yml 's/needs: \[hygiene, /needs: [/' "does not need hygiene"
	planted "a script that is not there" workflows/ci.yml 's/lint\.sh/lent.sh/' "does not exist"
else
	echo "  skipped: the workflow check needs ruby"
fi

if [ "$failed" -ne 0 ]; then
	echo "release: FAILED ($failed of $((passed + failed)))"
	exit 1
fi
echo "release: OK ($passed assertions)"
