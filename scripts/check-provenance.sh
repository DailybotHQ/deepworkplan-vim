#!/usr/bin/env bash
# Provenance check — the clean-room gate. Version 2 of this repository shares
# no code with mu-vim; this script keeps it true. Offline: bash + git + awk +
# grep.
#
# Compares every tracked text file (except the vendored skills under
# .agents/skills/ and LICENSE) with the files this repository once imported
# from mu-vim, and fails when a line of a tracked file is a non-trivial line
# of that import. A line is non-trivial when, trimmed and with its whitespace
# collapsed, it is at least 12 characters long and has a letter or a digit
# (shebang lines never count).
#
# What the gate proves: that no line is identical. That nothing was copied and
# then changed is a process rule (docs/STANDARDS.md), not something a script
# can prove.
#
# Exceptions live in .provenance-allow, one per line, tab-separated:
#   <the normalized line><TAB><reason>
# Every entry must match at least one hit (stale entries fail).
#
# Overrides, for the self-test: DWP_PROVENANCE_IMPORT (the import commit) and
# DWP_PROVENANCE_PATHS (space-separated path prefixes of that commit's tree).
#
# Usage: scripts/check-provenance.sh [repo-root]
# Exit: 0 clean, 1 findings, 2 usage error.
set -euo pipefail

# Bytewise processing: the imported files are not all valid UTF-8, and a line
# must compare the same on both sides whatever encoding a file uses.
export LC_ALL=C

root="${1:-$(git rev-parse --show-toplevel)}"
cd "$root"

import="${DWP_PROVENANCE_IMPORT:-794cdd8}"
paths="${DWP_PROVENANCE_PATHS:-lua/ utilities/ docker/ tests/ snippets/ dicts/ init.lua install.lua delete.lua dev.sh compose.yml CheatSheet.md .gitignore .editorconfig README.md .github/FUNDING.yml .github/workflows/auto-release.yml}"
allow_file=".provenance-allow"

if ! git rev-parse --verify --quiet "${import}^{commit}" >/dev/null; then
	echo "check-provenance: FAIL: import commit '${import}' is not in this repository" >&2
	echo "check-provenance: a shallow clone needs its history (git fetch --unshallow)" >&2
	exit 2
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

norm="$work/norm.awk"
cat >"$norm" <<'AWK'
{
	line = $0
	sub(/\r$/, "", line)
	gsub(/^[ \t]+|[ \t]+$/, "", line)
	gsub(/[ \t]+/, " ", line)
	if (line ~ /^#!/) next
	if (length(line) < 12) next
	if (line !~ /[A-Za-z0-9]/) next
	print line
}
AWK

# The reference: every non-trivial line of the imported files.
files="$work/files"
git ls-tree -r --name-only "$import" |
	awk -v prefixes="$paths" 'BEGIN { n = split(prefixes, a, " ") }
		{ for (i = 1; i <= n; i++) if (index($0, a[i]) == 1) { print; next } }' >"$files"
: >"$work/ref"
if [ -s "$files" ]; then
	specs=()
	while IFS= read -r line; do specs+=(":(literal)$line"); done <"$files"
	if ! git grep -I -h -e '' "$import" -- "${specs[@]}" >"$work/raw"; then
		echo "check-provenance: FAIL: could not read the imported files from ${import}" >&2
		exit 2
	fi
	awk -f "$norm" "$work/raw" | sort -u >"$work/ref"
fi
if [ ! -s "$work/ref" ]; then
	echo "check-provenance: FAIL: $import has no line to compare with under: $paths" >&2
	exit 2
fi
# A sentinel keeps the first input file non-empty for the decision below.
printf '\001reference\n' >>"$work/ref"

# The exceptions.
: >"$work/allow"
if [ -f "$allow_file" ]; then
	cat "$allow_file" >"$work/allow"
fi
printf '\001allow\n' >>"$work/allow"

# The candidates: every tracked text file with its path and line number.
: >"$work/cand"
while IFS= read -r -d '' f; do
	case "$f" in
	.agents/skills/* | LICENSE) continue ;;
	esac
	[ -f "$f" ] || continue
	grep -Iq -e '' "$f" 2>/dev/null || continue
	FILE="$f" awk '{
			line = $0
			sub(/\r$/, "", line)
			gsub(/^[ \t]+|[ \t]+$/, "", line)
			gsub(/[ \t]+/, " ", line)
			printf "%s\t%d\t%s\t%s\n", ENVIRON["FILE"], NR, line, $0
		}' "$f"
done < <(git ls-files -z) >>"$work/cand"

decide="$work/decide.awk"
cat >"$decide" <<'AWK'
FNR == 1 { file++ }
file == 1 {
	if (!($0 in ref)) nref++
	ref[$0] = 1
	next
}
file == 2 {
	tab = index($0, "\t")
	if (tab > 0 && substr($0, 1, tab - 1) != "") allow[substr($0, 1, tab - 1)] = 1
	next
}
{
	# path \t line \t normalized \t original
	seen++
	p = index($0, "\t")
	rest = substr($0, p + 1)
	l = index(rest, "\t")
	rest2 = substr(rest, l + 1)
	n = index(rest2, "\t")
	path = substr($0, 1, p - 1)
	lineno = substr(rest, 1, l - 1)
	text = substr(rest2, 1, n - 1)
	if (text in allow) {
		used[text] = 1
		allowed++
		next
	}
	if (text in ref) {
		bad++
		if (shown < 200) {
			shown++
			printf "check-provenance: %s:%s: %s\n", path, lineno, text
		}
	}
}
END {
	for (t in allow) {
		if (!(t in used)) {
			stale++
			printf "check-provenance: stale allow entry: %s\n", t
		}
	}
	if (bad + stale > 0) {
		if (bad > shown) printf "check-provenance: ... and %d more finding(s) not shown\n", bad - shown
		printf "check-provenance: FAIL (%d line(s) shared with the import, %d stale allow entry(ies))\n", bad, stale
		exit 1
	}
	printf "check-provenance: OK (%d tracked line(s) checked, %d reference line(s) from %s, %d allowed line(s) in use)\n", seen, nref, import, allowed
}
AWK

# At most the first 200 findings are printed, and iconv drops bytes that are
# not valid UTF-8, so the output is short and always readable.
status=0
awk -v import="$import" -f "$decide" "$work/ref" "$work/allow" "$work/cand" |
	iconv -f UTF-8 -t UTF-8 -c || status=$?
exit "$status"
