#!/usr/bin/env bash
# Self-test of scripts/check-docs.sh: each rule with a planted fault, in a
# throwaway repository.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
box="$(mktemp -d "${TMPDIR:-/tmp}/dwpvim-docs.XXXXXX")"
trap 'rm -rf "$box"' EXIT
git init -q "$box"
mkdir -p "$box/docs" "$box/.agents/skills/x"
count=0

# try <0|1> <text the output must have> <what it proves>; the page is on stdin.
try() {
	local rc=0 out
	cat > "$box/page.md"
	out="$(bash "$here/scripts/check-docs.sh" "$box" 2>&1)" || rc=$?
	if [ "$rc" != "$1" ] || [[ "$out" != *"$2"* ]]; then
		printf 'docs: FAIL: %s (exit %s)\n%s\n' "$3" "$rc" "$out" >&2
		exit 1
	fi
	count=$((count + 1))
}

printf '# Other\n\n## A heading: `x` & more\n' > "$box/docs/other.md"
printf '[gone](nowhere.md) telescope\n' > "$box/.agents/skills/x/SKILL.md"
printf '## v1\n\ntelescope\n' > "$box/CHANGELOG.md"
printf '# P\n\n## What version 1 had\n\ntelescope\n' > "$box/docs/PLUGINS.md"

try 0 'OK (4 files, 3 relative links)' 'good links, and what is not searched' <<'M'
[a](docs/other.md) [b](docs/other.md#a-heading-x--more) [c](docs) [web](https://example.com/x)
M
try 1 'page.md:1: a link to nothing: docs/no.md' 'a broken link' <<<'[a](docs/no.md)'
try 1 'no such heading: docs/other.md#no' 'a broken anchor' <<<'[a](docs/other.md#no)'
try 1 'a link to nothing: no.png' 'a missing image' <<<'<img src="no.png">'
try 0 'OK' 'a link inside code is an example' <<'M'
`[a](no.md)`

```text
[a](no.md)
```
M
try 1 'a placeholder' 'a placeholder' <<<"[TO""DO: write this]"
try 1 "only version 1 had 'nvim-tree'" 'a retired plugin' <<<'The tree is nvim-tree.'
try 1 "only version 1 had 'luac5.4'" 'a retired tool, in a code block too' <<'M'
```bash
luac5.4 -p x.lua
```
M
try 0 'OK' 'a retired name that the line dates' <<<'The plan sidebar of v1 is gone.'
rc=0
bash "$here/scripts/check-docs.sh" "$box/docs/none" > /dev/null 2>&1 || rc=$?
[ "$rc" = 2 ] || { echo "docs: FAIL: a folder that is no repository (exit $rc)" >&2; exit 1; }
echo "docs: OK ($((count + 1)) assertions)"
