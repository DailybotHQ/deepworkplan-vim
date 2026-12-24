#!/usr/bin/env bash
# Self-test for scripts/check-provenance.sh — host-runnable (bash + git; no
# network). Each case builds a throwaway git repository in a temp directory,
# commits a fake import with lines long enough to count, and runs the real
# script against it through the override variables the script documents.
set -u
cd "$(dirname "$0")/../.." || exit 1
SCRIPT="$PWD/scripts/check-provenance.sh"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

pass=0
fail=0
ok() { # actual expected message
	if [ "$1" -eq "$2" ]; then pass=$((pass + 1)); else
		fail=$((fail + 1))
		echo "FAIL: $3 (exit $1, expected $2)"
	fi
}
has() { # haystack needle message
	case "$1" in
	*"$2"*) pass=$((pass + 1)) ;;
	*)
		fail=$((fail + 1))
		echo "FAIL: $3 (output lacks the expected text)"
		;;
	esac
}

n=0
imp=""
paths="lua/ README.md tools/"

seed() { # -> a throwaway repo whose HEAD is clean and whose parent is the import
	n=$((n + 1))
	r="$WORK/r$n"
	mkdir -p "$r/lua" "$r/tools"
	cat >"$r/lua/old.lua" <<'EOF'
local function imported_helper(x)
	return x
end
EOF
	cat >"$r/README.md" <<'EOF'
# A title

A line that is long enough to count as a reference line.
EOF
	printf '#!/usr/bin/env bash\nset -euo pipefail\n})])])])])\n' >"$r/tools/run.sh"
	git -C "$r" init -q
	git -C "$r" config user.email "provenance-selftest@example.com"
	git -C "$r" config user.name "Provenance self-test"
	git -C "$r" add -A
	git -C "$r" commit -qm import
	imp="$(git -C "$r" rev-parse HEAD)"
	git -C "$r" rm -rq lua README.md tools
	printf 'local function fresh(x)\n\treturn x + 1\nend\n' >"$r/new.lua"
	git -C "$r" add -A
	git -C "$r" commit -qm clean
}

run() { # repo -> OUT, RC
	OUT="$(DWP_PROVENANCE_IMPORT="$imp" DWP_PROVENANCE_PATHS="$paths" bash "$SCRIPT" "$1" 2>&1)"
	RC=$?
}

# 1. A clean tree passes.
seed
run "$r"
ok "$RC" 0 "a clean tree passes"
has "$OUT" "check-provenance: OK" "a clean tree reports OK"

# 2. An imported line in a tracked file fails with path, line and text.
printf 'local function imported_helper(x)\n' >"$r/planted.lua"
git -C "$r" add planted.lua
run "$r"
ok "$RC" 1 "an imported line in a tracked file fails"
has "$OUT" "planted.lua:1: local function imported_helper(x)" "the finding names path, line and text"

# 3. The same line with other indentation still fails.
printf '\t\tlocal function imported_helper(x)\n' >"$r/planted.lua"
git -C "$r" add planted.lua
run "$r"
ok "$RC" 1 "indentation does not hide an imported line"

# 4. An allow entry with a reason passes.
printf 'local function imported_helper(x)\ta generic idiom, not the expression of anyone\n' >"$r/.provenance-allow"
git -C "$r" add .provenance-allow
run "$r"
ok "$RC" 0 "an allow entry passes"
has "$OUT" "1 allowed line(s) in use" "the allowed line is counted"

# 5. A stale allow entry fails.
git -C "$r" rm -qf planted.lua
run "$r"
ok "$RC" 1 "a stale allow entry fails"
has "$OUT" "stale allow entry: local function imported_helper(x)" "the stale entry is named"

# 6. Short lines, punctuation-only lines and shebang lines never count.
seed
printf 'return x\n' >"$r/short.lua"
printf '#!/usr/bin/env bash\n' >"$r/script.sh"
printf '})])])])])\n' >"$r/brackets.txt"
git -C "$r" add short.lua script.sh brackets.txt
run "$r"
ok "$RC" 0 "short, punctuation-only and shebang lines pass"

# 7. An imported prose line fails too.
printf 'A line that is long enough to count as a reference line.\n' >"$r/note.md"
git -C "$r" add note.md
run "$r"
ok "$RC" 1 "an imported prose line fails"
git -C "$r" rm -qf note.md

# 8. Vendored skills and LICENSE are not candidates.
mkdir -p "$r/.agents/skills/fake"
printf 'local function imported_helper(x)\n' >"$r/.agents/skills/fake/y.lua"
printf 'local function imported_helper(x)\n' >"$r/LICENSE"
git -C "$r" add .agents LICENSE
run "$r"
ok "$RC" 0 "vendored skills and LICENSE are not checked"

# 9. Binary files and untracked files are not candidates.
printf 'local function imported_helper(x)\n\000binary\n' >"$r/bin.dat"
git -C "$r" add bin.dat
printf 'local function imported_helper(x)\n' >"$r/untracked.lua"
run "$r"
ok "$RC" 0 "binary and untracked files are not checked"

# 10. A missing import commit is a usage error with a clear message.
OUT="$(DWP_PROVENANCE_IMPORT=0000000000000000000000000000000000000000 bash "$SCRIPT" "$r" 2>&1)"
RC=$?
ok "$RC" 2 "a missing import commit is a usage error"
has "$OUT" "is not in this repository" "the missing import commit is explained"

echo "OK provenance self-test ($((pass + fail)) assertions)"
[ "$fail" -eq 0 ]
