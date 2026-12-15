#!/usr/bin/env bash
# Decide whether the commit at HEAD is a release, and which one.
#
# addon/surface.json names the release the tree describes. When a tag of that
# name exists on another commit there is nothing to release: documentation, CI
# and dependency changes end here. Otherwise it must be the version that the
# commits since the last release tag compute, and CHANGELOG.md must have its
# section. The types: a `!` after the type or a BREAKING CHANGE footer is a
# major version, `feat` a minor one, everything else a patch.
#
# Usage: scripts/release-plan.sh
#   Prints two lines, as GitHub wants them in $GITHUB_OUTPUT:
#     publish=true|false
#     tag=vX.Y.Z
#   and says why on stderr.
# Needs: git with the history and the tags, python3.
# Exit: 0 decided, 1 the tree describes a release that cannot be.
set -euo pipefail

cd "$(git rev-parse --show-toplevel)"
say() { echo "release-plan: $*" >&2; }
answer() { printf 'publish=%s\ntag=%s\n' "$1" "$tag"; }

tag="$(python3 -c 'import json; print(json.load(open("addon/surface.json"))["version"])')"
[[ "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || {
	say "addon/surface.json names no release: '$tag'"
	exit 1
}

if at="$(git rev-parse -q --verify "refs/tags/$tag^{commit}")"; then
	if [ "$at" = "$(git rev-parse HEAD)" ]; then
		# An earlier run stopped between the tag and the release.
		say "$tag is this commit; its release is finished when it is missing"
		answer true
	else
		say "$tag is released already and the tree describes no newer one: nothing to publish"
		answer false
	fi
	exit 0
fi

last="$(git tag --merged HEAD --list 'v[0-9]*' --sort=-v:refname | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | head -n 1 || true)"
[ -n "$last" ] || {
	say "there is no release tag in the history of HEAD"
	exit 1
}
case "$(git log -1 --format=%B)" in
	*'[skip release]'*)
		say "the commit says [skip release]"
		answer false
		exit 0
		;;
esac

level='patch'
breaking='^[a-z]+(\([^)]*\))?!:'
feature='^feat(\([^)]*\))?:'
while IFS= read -r subject; do
	if [[ "$subject" =~ $breaking ]]; then
		level=major
		break
	elif [[ "$subject" =~ $feature ]]; then
		level=minor
	fi
done < <(git log --format=%s "$last..HEAD")
bodies="$(git log --format=%B "$last..HEAD")"
if grep -qE '^BREAKING[ -]CHANGE: ' <<<"$bodies"; then
	level=major
fi
IFS=. read -r major minor patch <<<"${last#v}"
case "$level" in
	major) next="v$((major + 1)).0.0" ;;
	minor) next="v$major.$((minor + 1)).0" ;;
	*) next="v$major.$minor.$((patch + 1))" ;;
esac

if [ "$next" != "$tag" ]; then
	say "the commits since $last make a $level version, $next, and addon/surface.json names $tag"
	exit 1
fi
bash scripts/release-notes.sh "$tag" >/dev/null || exit 1
say "$tag: a $level version after $last"
answer true
