#!/usr/bin/env bash
# Documentation check. Every Markdown file outside the vendored skills, and the
# issue templates:
#
#   - each relative link leads to a tracked file or folder, and each #anchor to
#     a heading of the file it names;
#   - no placeholder and no status line of the build of version 2 remains;
#   - nothing that only version 1 had (its plugins, its Lua installer, its plan
#     views) is presented as current. A line may name one when the same line
#     says that it is of version 1 (`v1` or `version 1`). CHANGELOG.md and the
#     retired section of docs/PLUGINS.md are history and are not searched.
#
# Offline: bash, git and python3. tests/docs/run.sh is its self-test.
#
# Usage: scripts/check-docs.sh [repo-root]
# Exit: 0 clean, 1 findings, 2 usage error.
set -euo pipefail

root="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
git -C "$root" rev-parse --git-dir > /dev/null 2>&1 || {
	echo "check-docs: not a git repository: $root" >&2
	exit 2
}

python3 - "$root" <<'PY'
import os, re, subprocess, sys

root = sys.argv[1]
listed = subprocess.run(["git", "-C", root, "ls-files", "-z", "--cached", "--others", "--exclude-standard"],
                        capture_output=True, text=True, check=True).stdout.split("\0")
tracked = {p for p in listed if p and os.path.lexists(os.path.join(root, p))}
folders = {"."} | {p.rsplit("/", n)[0] for p in tracked for n in range(1, p.count("/") + 1)}
docs = sorted(p for p in tracked
              if (p.endswith(".md") or p.startswith(".github/ISSUE_TEMPLATE/"))
              and not p.startswith(".agents/skills/") and not os.path.islink(os.path.join(root, p)))

PLACEHOLDER = re.compile(r"\[(?:TODO|TBD|FIXME|AUTHOR)\b[^\]]*\](?!`)|\bLorem ipsum\b|v2 target|being (?:re)?built on this branch"
                         r"|being adapted|PLAN_\d{3}", re.I)
RETIRED = re.compile(
    r"\b(?:pckr|mason(?:-lspconfig)?|nvim-tree|telescope|nvim-cmp|luasnip|diffview|fugitive|signify|bufferline|lualine"
    r"|alpha-nvim|nvim-treesitter|lspconfig|formatter\.nvim|vim-polyglot)\b"
    r"|\bluac?5\.\d|\bluac\b|\b(?:install|delete|plugins|plugin_specs|lockfile)\.lua\b|update-plugin-lock|plugin lock"
    r"|CheatSheet|PLANS_SIDEBAR|DwpPlans|DwpLanes|DwpCommands|plans? (?:sidebar|browser|reader)|lanes view"
    r"|contract\.go|mappings_test|\bgo test\b|tests/run\.sh"
    r"|\b(?:utilities|snippets|dicts)/|lua/(?:mapping|setUp|scheme|lsp|dwp)/", re.I)
VERSION_1 = re.compile(r"\bv1\b|\bversion 1\b", re.I)

def read(path):
    with open(os.path.join(root, path), encoding="utf-8") as f:
        return f.read().splitlines()

def prose(lines):
    """(number, line) outside the fenced blocks."""
    fence = None
    for number, line in enumerate(lines, 1):
        mark = re.match(r"\s*(```+|~~~+)", line)
        if mark and (fence is None or line.strip().startswith(fence)):
            fence = None if fence else mark.group(1)
        elif fence is None:
            yield number, line

def anchors(path):
    found, seen = set(), {}
    for _, line in prose(read(path)):
        heading = re.match(r"#{1,6}\s+(.*?)\s*#*$", line)
        if heading:
            text = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", heading.group(1))
            slug = re.sub(r"[^\w\- ]", "", text.lower()).replace(" ", "-")
            count = seen.get(slug, 0)
            seen[slug] = count + 1
            found.add(f"{slug}-{count}" if count else slug)
        found.update(re.findall(r'<a (?:id|name)="([^"]+)"', line))
    return found

problems, links = [], 0
for path in docs:
    lines = read(path)
    for number, line in prose(lines):
        bare = re.sub(r"`[^`]*`", "", line)
        for target in re.findall(r"\]\(<?([^)\s>]+)>?[^)]*\)", bare) + re.findall(r'(?:src|href|srcset)="([^"]+)"', bare):
            if re.match(r"[a-z][a-z0-9+.-]*:|//", target, re.I):
                continue
            links += 1
            name, _, anchor = target.partition("#")
            there = os.path.normpath(os.path.join(os.path.dirname(path), name)) if name else path
            if there not in tracked and there not in folders:
                problems.append(f"{path}:{number}: a link to nothing: {target}")
            elif anchor and there.endswith(".md") and anchor not in anchors(there):
                problems.append(f"{path}:{number}: no such heading: {target}")
    if path == "CHANGELOG.md":
        continue
    retired = False
    for number, line in enumerate(lines, 1):
        if line.startswith("## "):
            retired = path == "docs/PLUGINS.md" and "version 1" in line.lower()
        if PLACEHOLDER.search(line):
            problems.append(f"{path}:{number}: a placeholder: {line.strip()[:90]}")
        term = RETIRED.search(line)
        if term and not retired and not VERSION_1.search(line):
            problems.append(f"{path}:{number}: only version 1 had {term.group(0)!r}: {line.strip()[:80]}")

for problem in problems:
    print(f"check-docs: {problem}", file=sys.stderr)
if not docs:
    print("check-docs: no Markdown file", file=sys.stderr)
    sys.exit(2)
if problems:
    print(f"check-docs: FAIL ({len(problems)} finding(s))", file=sys.stderr)
    sys.exit(1)
print(f"check-docs: OK ({len(docs)} files, {links} relative links)")
PY
