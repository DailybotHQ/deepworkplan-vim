#!/usr/bin/env bash
# tests/installer/run.sh — the installer harness.
#
# Host-runnable: bash, git, coreutils, curl, tar and `script` (util-linux or
# BSD). No Docker, no network, no Neovim. Every scenario runs the REAL
# install.sh or uninstall.sh of this working tree against a synthetic $HOME,
# with PATH shims that record what would reach a package manager or Neovim.
#
# PATH layout per scenario:   $NEUTRAL_DIR : $T/bin : $BASE_BIN
#   NEUTRAL_DIR — uname/id/sudo shims only (always visible).
#   $T/bin      — the scenario's writable bin: the ONE manager shim it
#                 simulates, plus curl/nvim stubs when "installed".
#   BASE_BIN    — real bash/git/coreutils, minus managers, curl and nvim.
set -u
cd "$(dirname "$0")/../.." || exit 1
REPO="$(pwd)"
. tests/installer/snapshot.sh
SHIMS="$REPO/tests/installer/shims"

TOTAL_PASS=0; TOTAL_FAIL=0; SCEN_FAILS=0; SCEN=""

wg() { # wg <label> <pattern> <file> — pattern must appear
  if grep -qF -- "$2" "$3" 2>/dev/null; then return 0; fi
  echo "   !! $SCEN/$1: pattern not found ($2) in $3"
  SCEN_FAILS=$((SCEN_FAILS+1))
}
wng() { # wng <label> <pattern> <file> — pattern must NOT appear
  if grep -qF -- "$2" "$3" 2>/dev/null; then
    echo "   !! $SCEN/$1: unexpected pattern found ($2) in $3"
    SCEN_FAILS=$((SCEN_FAILS+1))
  fi
}
wx() { # wx <label> <test-expr...>
  local label="$1"; shift
  if "$@"; then return 0; fi
  echo "   !! $SCEN: $label"
  SCEN_FAILS=$((SCEN_FAILS+1))
}

run_scenario() { # run_scenario <name> <fn> [tag]
  local name="$1" fn="$2" tag="${3:-}"
  local fails_file="$WORK/last_fails"
  : >"$fails_file"
  (
    SCEN="$name"; SCEN_FAILS=0
    "$fn"
    echo "$SCEN_FAILS" >"$fails_file"
  )
  local fails; fails="$(cat "$fails_file" 2>/dev/null || echo 1)"
  case "$fails" in
    ''|*[!0-9]*) fails=1 ;;
  esac
  if [ "$fails" -eq 0 ]; then
    TOTAL_PASS=$((TOTAL_PASS+1))
    echo "-- $name: PASS${tag:+ $tag}"
  else
    TOTAL_FAIL=$((TOTAL_FAIL+1))
    echo "-- $name: FAIL ($fails assertion(s))${tag:+ $tag}"
  fi
}

# --- shared setup -----------------------------------------------------------

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

fgit() { git -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false -c tag.gpgsign=false -c core.hooksPath=/dev/null "$@"; }

# The remote: a small version 1 (v1.1.4), then the working tree under test as
# the release install.sh names, then one newer release on main. The name of
# the folder holds 'deepworkplan-vim', as the URL of the project does.
FIXTURE="$WORK/fixture-deepworkplan-vim"
git init -q -b main "$FIXTURE"
RELEASE_REF="$(sed -n 's/^RELEASE_REF="\(.*\)"$/\1/p' "$REPO/install.sh")"
[ -n "$RELEASE_REF" ] || { echo "install.sh has no RELEASE_REF line" >&2; exit 1; }
RELEASE="${RELEASE_REF#v}"
NEWER="${RELEASE%%.*}.9999.0"
mkdir -p "$FIXTURE/lua"
echo "-- v1" >"$FIXTURE/install.lua"
echo "-- v1" >"$FIXTURE/lua/plugins.lua"
echo "-- v1" >"$FIXTURE/init.lua"
echo '{ "plans": {} }' >"$FIXTURE/dwpvim.json"
fgit -C "$FIXTURE" add -A
fgit -C "$FIXTURE" commit -q -m "v1"
fgit -C "$FIXTURE" tag -a v1.1.4 -m v1.1.4
# The working tree under test, uncommitted work included.
tree="$(snapshot_tree "$FIXTURE/.git")" || { echo "installer harness: could not snapshot the working tree" >&2; exit 1; }
fgit -C "$FIXTURE" reset -q --hard "$(fgit -C "$FIXTURE" commit-tree "$tree" -p HEAD -m "release $RELEASE_REF")"
fgit -C "$FIXTURE" tag -a "$RELEASE_REF" -m "fixture release $RELEASE_REF"
echo newer >"$FIXTURE/NEWER"
fgit -C "$FIXTURE" add NEWER
fgit -C "$FIXTURE" commit -q -m "newer"
fgit -C "$FIXTURE" tag "v$NEWER"
# A pre-release newer than everything: `latest` and `>=` must ignore it.
fgit -C "$FIXTURE" tag v99.0.0-rc.1

# Neovim release fixture for --nvim: a tarball whose bin/nvim answers
# --version like Neovim 0.12.5 and otherwise behaves like the nvim shim,
# plus GitHub-style release JSON (asset digest) — good, bad and missing.
NVIM_FIX="$WORK/nvim-release"
mkdir -p "$NVIM_FIX/build/nvim-linux-x86_64/bin" "$NVIM_FIX/dl/v0.12.5" \
  "$NVIM_FIX/api-good" "$NVIM_FIX/api-bad" "$NVIM_FIX/api-none"
cat >"$NVIM_FIX/build/nvim-linux-x86_64/bin/nvim" <<EOF
#!/usr/bin/env bash
if [ "\${1:-}" = "--version" ]; then printf 'NVIM v0.12.5\nBuild type: Release\n'; exit 0; fi
exec "$SHIMS/nvim" "\$@"
EOF
chmod 755 "$NVIM_FIX/build/nvim-linux-x86_64/bin/nvim"
tar -czf "$NVIM_FIX/dl/v0.12.5/nvim-linux-x86_64.tar.gz" -C "$NVIM_FIX/build" nvim-linux-x86_64
if command -v sha256sum >/dev/null 2>&1; then
  NVIM_FIX_SHA="$(sha256sum "$NVIM_FIX/dl/v0.12.5/nvim-linux-x86_64.tar.gz" | { read -r h _; printf '%s' "$h"; })"
else
  NVIM_FIX_SHA="$(shasum -a 256 "$NVIM_FIX/dl/v0.12.5/nvim-linux-x86_64.tar.gz" | { read -r h _; printf '%s' "$h"; })"
fi
nvim_api_json() { # nvim_api_json <digest-or-empty>
  printf '{\n  "tag_name": "v0.12.5",\n  "name": "Nvim 0.12.5",\n  "assets": [\n'
  printf '    {\n      "name": "nvim-linux-arm64.tar.gz",\n      "uploader": {"login": "github-actions[bot]"},\n      "digest": "sha256:%s"\n    },\n' "1111111111111111111111111111111111111111111111111111111111111111"
  if [ -n "$1" ]; then
    printf '    {\n      "name": "nvim-linux-x86_64.tar.gz",\n      "uploader": {"login": "github-actions[bot]"},\n      "digest": "sha256:%s"\n    }\n' "$1"
  fi
  printf '  ]\n}\n'
}
nvim_api_json "$NVIM_FIX_SHA" >"$NVIM_FIX/api-good/v0.12.5"
nvim_api_json "0000000000000000000000000000000000000000000000000000000000000000" >"$NVIM_FIX/api-bad/v0.12.5"
nvim_api_json "" >"$NVIM_FIX/api-none/v0.12.5"
mkdir -p "$NVIM_FIX/api-nodigest"
printf '{\n  "tag_name": "v0.12.5",\n  "assets": [\n    {\n      "name": "nvim-linux-x86_64.tar.gz",\n      "uploader": {"login": "github-actions[bot]"},\n      "digest": null\n    }\n  ]\n}\n' >"$NVIM_FIX/api-nodigest/v0.12.5"

# NEUTRAL_DIR: shims visible in every scenario (OS identity only).
NEUTRAL_DIR="$WORK/neutral-bin"
mkdir -p "$NEUTRAL_DIR"
install -m 755 "$SHIMS/uname" "$SHIMS/id" "$SHIMS/sudo" "$NEUTRAL_DIR/"

# BASE_BIN: the real tools the scripts need, minus everything the scenarios
# fake (managers, curl, nvim).
BASE_BIN="$WORK/base-bin"
mkdir -p "$BASE_BIN"
for t in bash sh git mkdir mv rm ls grep dirname basename mktemp env timeout cat chmod; do
  p="$(command -v "$t" 2>/dev/null)" && ln -s "$p" "$BASE_BIN/$t"
done

# pty_answer <input> <command-string> — run the command on a pseudo-terminal
# with <input> typed into it; the exit status is the command's.
# util-linux script: -qec runs the command and forwards its exit status.
# BSD script (macOS): there is no -c; and when stdin reaches end-of-input it
# forwards ^D, which can overtake the typed answer — so stdin is held open
# until the command has exited (bounded at 60 s).
pty_answer() {
  local input="$1" cmd="$2" done_flag n
  if script -qec true /dev/null >/dev/null 2>&1; then
    printf '%s' "$input" | script -qec "$cmd" /dev/null
    return
  fi
  done_flag="$WORK/pty_done.$$.$RANDOM"   # inside $WORK: the EXIT trap removes it
  { printf '%s' "$input"
    n=0
    while [ ! -e "$done_flag" ] && [ "$n" -lt 300 ]; do sleep 0.2; n=$((n+1)); done
  } | { script -q /dev/null bash -c "$cmd"; rc=$?; : >"$done_flag"; exit "$rc"; }
  local status=$?
  rm -f "$done_flag"
  return "$status"
}

# no_tty <command...> — run it in a session without a controlling terminal, so
# /dev/tty does not open even when a person runs this harness in one.
no_tty() {
  if command -v setsid >/dev/null 2>&1; then
    setsid "$@"
  else
    perl -e 'use POSIX; POSIX::setsid(); exec @ARGV or die' "$@"
  fi
}

scen_root() { # scen_root [tool...] — a new root; the named stubs are "installed"
  local T t; T="$(mktemp -d "$WORK/scenario.XXXXXX")"
  mkdir -p "$T/home/.config" "$T/bin"
  : >"$T/shim.log"
  for t in "$@"; do install -m 755 "$SHIMS/$t" "$T/bin/$t"; done
  printf '%s' "$T"
}

# git may only reach the local fixture (GIT_ALLOW_PROTOCOL=file), so no
# scenario can silently depend on the network.
scen_env() { # scen_env <T> — sets ENV
  ENV=(env -i "HOME=$1/home" "PATH=$NEUTRAL_DIR:$1/bin:$BASE_BIN" "SHIM_LOG=$1/shim.log"
    GIT_ALLOW_PROTOCOL=file GIT_CONFIG_NOSYSTEM=1 "DWP_VIM_SOURCE=$FIXTURE")
}

# run_install <T> <out-file> [VAR=value...] [-- install.sh args...] — sets RC
run_install() {
  local T="$1" out="$2" ENV; shift 2
  scen_env "$T"
  while [ "$#" -gt 0 ] && [ "$1" != "--" ]; do ENV+=("$1"); shift; done
  [ "${1:-}" = "--" ] && shift
  RC=0
  no_tty "${ENV[@]}" bash "$REPO/install.sh" "$@" </dev/null >"$out" 2>&1 || RC=$?
}

# The script arrives through a PIPE, as when a download is piped into bash:
# nothing in it may consume stdin.
run_install_piped() { # run_install_piped <T> <out-file> [install.sh args...] — sets RC
  local T="$1" out="$2" ENV; shift 2
  scen_env "$T"
  RC=0
  cat "$REPO/install.sh" | no_tty "${ENV[@]}" bash -s -- "$@" >"$out" 2>&1 || RC=$?
}

run_uninstall() { # run_uninstall <T> <out-file> [args...] — no terminal; sets RC
  local T="$1" out="$2" ENV; shift 2
  scen_env "$T"
  RC=0
  no_tty "${ENV[@]}" bash "$REPO/uninstall.sh" "$@" </dev/null >"$out" 2>&1 || RC=$?
}

# on_terminal <T> <answers> <out-file> <script> [VAR=value...] — sets RC
on_terminal() {
  local T="$1" answers="$2" out="$3" script="$4" ENV; shift 4
  scen_env "$T"
  RC=0
  pty_answer "$answers" "${ENV[*]} $* bash $script" >"$out" 2>&1 || RC=$?
}

real_tools() { # real_tools <bin-dir> <tool...> — link the host's real tools
  local dir="$1" t p; shift
  for t in "$@"; do
    p="$(command -v "$t" 2>/dev/null)" && ln -sf "$p" "$dir/$t"
  done
}

head_of() { git -C "$1" rev-parse HEAD; }
commit_of() { git -C "$FIXTURE" rev-parse "$1^{commit}"; }
foreign() { # foreign <T> — somebody's own config
  mkdir -p "$1/home/.config/nvim"
  echo "mine" >"$1/home/.config/nvim/init.vim"
}

# --- install ----------------------------------------------------------------

manager_leg() { # manager_leg <manager> <uid> <expected line> — curl is missing
  T="$(scen_root "$1" nvim)"
  run_install "$T" "$T/out.log" FAKE_UID="$2"
  wg "installs curl" "$3" "$T/shim.log"
  wx "no Lua interpreter" test -z "$(grep "^$1 .*lua" "$T/shim.log")"
  wg "completion line" "DeepWorkPlan Vim is installed at $T/home/.config/nvim" "$T/out.log"
  wx "exit 0" test "$RC" -eq 0
}
scenario_fresh_apt() {
  manager_leg apt-get 1000 "apt-get install -y curl"
  wg "update first" "apt-get update" "$T/shim.log"
  wg "sudo for a user" "sudo apt-get install" "$T/shim.log"
}
scenario_fresh_dnf() {
  manager_leg dnf 0 "dnf install -y curl"
  wng "no sudo for root" "sudo" "$T/shim.log"
}
scenario_fresh_pacman() { manager_leg pacman 1000 "sudo pacman -S --needed --noconfirm curl"; }
scenario_fresh_brew() {
  manager_leg brew 1000 "brew install curl"
  wng "brew never sudo" "sudo" "$T/shim.log"
}

scenario_fresh_default() {
  # With nothing asked: the release of the script, detached, checked, and
  # nothing but the clone.
  local T; T="$(scen_root curl nvim)"
  run_install "$T" "$T/out.log"
  wx "exit 0" test "$RC" -eq 0
  wx "on the release, not on main" test "$(head_of "$T/home/.config/nvim")" = "$(commit_of "$RELEASE_REF")"
  wg "version row" "Version       $RELEASE_REF" "$T/out.log"
  wg "self-check" "Self-check passed (Neovim 0.12.5" "$T/out.log"
  wg "removal row" "uninstall.sh" "$T/out.log"
  wng "nothing to bootstrap" "lugin" "$T/out.log"
  wng "no detached-HEAD advice" "detached HEAD" "$T/out.log"
  wx "one Neovim run" test "$(grep -c '^nvim --headless' "$T/shim.log")" -eq 1
  wx "no data directory" test ! -e "$T/home/.local/share/nvim"
  wx "no backup" test ! -e "$T/home/.config/previous-deepworkplan-vim"
  wx "settings are the sample" test -z "$(git -C "$T/home/.config/nvim" status --porcelain)"
}

scenario_piped_fresh() {
  local T; T="$(scen_root curl nvim)"
  run_install_piped "$T" "$T/out.log" --version latest
  wx "exit 0" test "$RC" -eq 0
  wx "the newest stable release" test "$(head_of "$T/home/.config/nvim")" = "$(commit_of "v$NEWER")"
  wg "nvim read no script" "nvim-stdin 0" "$T/shim.log"
}

scenario_custom_dir() {
  # XDG_CONFIG_HOME and NVIM_APPNAME make Neovim read the destination.
  local T; T="$(scen_root curl nvim)"
  run_install "$T" "$T/out.log" DWP_VIM_DIR="$T/home/.config/dwpvim"
  wg "self-check of the destination" "nvim-env XDG_CONFIG_HOME=$T/home/.config NVIM_APPNAME=dwpvim" "$T/shim.log"
  wg "custom destination" "installed at $T/home/.config/dwpvim" "$T/out.log"
  wx "exit 0" test "$RC" -eq 0
  wx "the default one is free" test ! -e "$T/home/.config/nvim"
}

scenario_skip_packages() {
  local T; T="$(scen_root apt-get)"
  run_install "$T" "$T/out.log" DWP_VIM_SKIP_PACKAGES=1
  wg "missing tool named" "missing: curl" "$T/out.log"
  wx "missing: non-zero" test "$RC" -ne 0
  wx "nothing cloned" test ! -e "$T/home/.config/nvim"
  wng "no manager" "apt-get" "$T/shim.log"
  T="$(scen_root apt-get curl nvim)"
  run_install "$T" "$T/out.log" -- --skip-packages
  wx "present: exit 0" test "$RC" -eq 0
  wng "present: no manager" "apt-get" "$T/shim.log"
  T="$(scen_root apt-get nvim)"
  run_install "$T" "$T/out.log" DWP_VIM_SKIP_PACKAGES=Off
  wg "off is off" "apt-get install -y curl" "$T/shim.log"
  run_install "$T" "$T/both.log" -- --skip-packages --tools
  wg "with --tools refused" "choose one" "$T/both.log"
  wx "refused: exit 2" test "$RC" -eq 2
}

scenario_no_manager() {
  local T; T="$(scen_root nvim)"
  run_install "$T" "$T/out.log"
  wg "said" "no supported package manager found" "$T/out.log"
  wx "non-zero" test "$RC" -ne 0
}

scenario_tools() {
  local T; T="$(scen_root apt-get curl nvim)"
  run_install "$T" "$T/out.log" -- --tools
  wg "Debian's names" "apt-get install -y ripgrep fd-find" "$T/shim.log"
  wx "exit 0" test "$RC" -eq 0
  T="$(scen_root brew curl nvim)"
  run_install "$T" "$T/out.log" DWP_VIM_TOOLS=1
  wg "Homebrew's names" "brew install ripgrep fd" "$T/shim.log"
  # Best effort, also with --strict: a package that fails is named.
  T="$(scen_root pacman curl nvim)"
  run_install "$T" "$T/out.log" SHIM_MANAGER_RC=1 -- --tools --strict
  wg "failure named" "NOTE: could not install ripgrep fd" "$T/out.log"
  wx "failure: exit 0" test "$RC" -eq 0
  # Nothing to do when both are there.
  T="$(scen_root brew curl nvim)"
  cp "$SHIMS/curl" "$T/bin/rg"; cp "$SHIMS/curl" "$T/bin/fdfind"
  run_install "$T" "$T/out.log" -- --tools
  wg "already there" "ripgrep and fd are already there" "$T/out.log"
  wng "no manager" "brew" "$T/shim.log"
}

scenario_lsp() {
  local T; T="$(scen_root pacman curl nvim)"
  cp "$SHIMS/curl" "$T/bin/marksman"
  run_install "$T" "$T/out.log" SHIM_MANAGER_FAILS=taplo-cli -- --lsp
  wx "exit 0" test "$RC" -eq 0
  wx "one by one, all but the one present" test "$(grep -c '^pacman -S ' "$T/shim.log")" -eq 8
  wg "one fails" "NOTE: could not install taplo-cli" "$T/out.log"
  wg "the next still runs" "pacman -S --needed --noconfirm rust-analyzer" "$T/shim.log"
  wg "present one kept" "marksman is already there" "$T/out.log"
  T="$(scen_root apt-get curl nvim)"
  run_install "$T" "$T/out.log"
  wng "off by default" "apt-get" "$T/shim.log"
  # Every command the installer knows is one of the registry of the editor.
  local command n=0
  while read -r command; do
    n=$((n+1))
    wx "$command is in servers.lua" grep -qF "command = { \"$command\"" "$REPO/lua/dwpvim/lsp/servers.lua"
  done < <(sed -n '/^server_packages() {/,/^}/p' "$REPO/install.sh" | sed -n 's/^\(echo "\)*\([a-z-]*\) [a-z-]*$/\2/p')
  wx "commands were compared" test "$n" -ge 17
}

scenario_self_check() {
  # A failed check is a warning with its lines; --strict makes it fatal.
  local T; T="$(scen_root curl nvim)"
  run_install "$T" "$T/out.log" SHIM_NVIM_RC=1
  wg "warned" "WARNING: the self-check of the installed editor failed" "$T/out.log"
  wg "its lines" "simulated problem" "$T/out.log"
  wx "warning: exit 0" test "$RC" -eq 0
  run_install "$T" "$T/strict.log" SHIM_NVIM_RC=1 -- --strict
  wg "strict" "--strict: the self-check of the installed editor failed (exit status 1)" "$T/strict.log"
  wx "strict: non-zero" test "$RC" -ne 0
  wng "strict: no success banner" "is installed at" "$T/strict.log"
  run_install "$T" "$T/old.log" SHIM_NVIM_VERSION=0.11.6 -- --strict
  wg "too old" "Neovim 0.11.6 is too old" "$T/old.log"
  wx "too old: non-zero" test "$RC" -ne 0
  T="$(scen_root curl)"
  run_install "$T" "$T/none.log"
  wg "no Neovim" "WARNING: Neovim is not on PATH" "$T/none.log"
  wx "no Neovim: exit 0" test "$RC" -eq 0
  run_install "$T" "$T/none.log" DWP_VIM_STRICT=yes
  wx "no Neovim, strict: non-zero" test "$RC" -ne 0
}

# --- versions and options ---------------------------------------------------

scenario_versions() {
  local T D; T="$(scen_root curl nvim)"; D="$T/home/.config/nvim"
  run_install "$T" "$T/a.log" DWP_VIM_VERSION="$RELEASE_REF"
  wg "v-prefixed, resolved" "DeepWorkPlan Vim $RELEASE_REF (resolved from '$RELEASE_REF' via DWP_VIM_VERSION)" "$T/a.log"
  wx "exact" test "$(head_of "$D")" = "$(commit_of "$RELEASE_REF")"
  run_install "$T" "$T/b.log" -- --version ">=$RELEASE"
  wx "floor: the newest" test "$(head_of "$D")" = "$(commit_of "v$NEWER")"
  run_install "$T" "$T/c.log" -- --version "$RELEASE" --ref "$RELEASE_REF"
  wg "back to an older release" "back to release $RELEASE_REF" "$T/c.log"
  wx "back: exit 0" test "$RC" -eq 0
  wx "back: there" test "$(head_of "$D")" = "$(commit_of "$RELEASE_REF")"
  T="$(scen_root curl nvim)"
  run_install "$T" "$T/d.log" -- --version 98.7.6
  wg "missing: named with the newest" "release v98.7.6 does not exist — newest releases: v$NEWER" "$T/d.log"
  wx "missing: non-zero" test "$RC" -ne 0
  run_install "$T" "$T/e.log" -- --version '>=99.0.0'
  wg "floor too high" "no stable release at or above 99.0.0" "$T/e.log"
  wx "nothing cloned" test ! -e "$T/home/.config/nvim"
}

scenario_version_one_refused() {
  # A release before 2.0.0 needs its own installer: nothing is touched.
  local T a; T="$(scen_root curl nvim)"
  foreign "$T"
  for a in "--version=1.1.4" "--ref=v1.1.4"; do
    run_install "$T" "$T/out.log" DWP_VIM_YES=1 -- "$a"
    wg "$a: refused" "older than 2.0.0 and needs its own installer" "$T/out.log"
    wx "$a: non-zero" test "$RC" -ne 0
  done
  wx "config intact" test "$(cat "$T/home/.config/nvim/init.vim")" = mine
  # A branch that holds version 1 cannot be told by its name.
  T="$(scen_root curl nvim)"
  git clone -q "$FIXTURE" "$T/src-deepworkplan-vim"
  git -C "$T/src-deepworkplan-vim" branch old v1.1.4
  git clone -q "$FIXTURE" "$T/home/.config/nvim"
  local before; before="$(head_of "$T/home/.config/nvim")"
  run_install "$T" "$T/out.log" DWP_VIM_SOURCE="$T/src-deepworkplan-vim" -- --ref old
  wg "branch: refused" "'old' holds no DeepWorkPlan Vim 2.0.0 or newer — nothing was changed" "$T/out.log"
  wx "branch: unchanged" test "$(head_of "$T/home/.config/nvim")" = "$before"
}

scenario_version_conflicts() {
  local T; T="$(scen_root curl nvim)"
  run_install "$T" "$T/a.log" -- --ref main --version "$RELEASE"
  wg "flags disagree" "--version ($RELEASE) and --ref (main) disagree" "$T/a.log"
  wx "flags: exit 2" test "$RC" -eq 2
  run_install "$T" "$T/b.log" DWP_VIM_REF=main DWP_VIM_VERSION="$RELEASE"
  wg "env disagrees" "DWP_VIM_VERSION ($RELEASE) and DWP_VIM_REF (main) disagree" "$T/b.log"
  wx "env: exit 2" test "$RC" -eq 2
  run_install "$T" "$T/c.log" DWP_VIM_REF=main -- --version "$RELEASE"
  wx "a flag beats the env" test "$(head_of "$T/home/.config/nvim")" = "$(commit_of "$RELEASE_REF")"
}

scenario_bad_values() {
  # Nothing unexpected reaches git, a URL or a path.
  local T a; T="$(scen_root curl nvim)"
  for a in --version=1.2 --version=--upload-pack=x '--version=>=1.2.3;id' --version=latest-ish --version=v1.2.3.4 \
    --version= '--ref=-x' '--ref=a b' --nvim=12 --nvim=0.12 --dir=-x "--dir=$T/home" --dir=/ --frobnicate extra; do
    run_install "$T" "$T/out.log" -- "$a"
    wx "'$a': exit 2 (got $RC)" test "$RC" -eq 2
  done
  run_install "$T" "$T/out.log" -- --dir --yes
  wg "an option is no value" "--dir needs a value (got the option '--yes')" "$T/out.log"
  run_install "$T" "$T/out.log" DWP_VIM_YES=N
  wg "no guess at a switch" "DWP_VIM_YES='N' is not a switch value" "$T/out.log"
  wx "switch: exit 2" test "$RC" -eq 2
  wx "nothing cloned" test ! -e "$T/home/.config/nvim"
  run_install "$T" "$T/help.log" -- --help
  wg "help lists --lsp" "--lsp" "$T/help.log"
  wx "help: exit 0" test "$RC" -eq 0
  wx "help installs nothing" test ! -e "$T/home/.config/nvim"
  # A token that carries a curl option is dropped.
  run_install "$T" "$T/token.log" GITHUB_TOKEN='x"
output = /tmp/pwned'
  wg "hostile token ignored" "GITHUB_TOKEN has unexpected characters — ignored" "$T/token.log"
  wng "token not passed on" "nvim-token set" "$T/shim.log"
}

scenario_relative_dir() {
  local T ENV; T="$(scen_root curl nvim)"
  scen_env "$T"
  RC=0
  (cd "$T/home" && no_tty "${ENV[@]}" bash "$REPO/install.sh" --dir rel-nvim </dev/null >"$T/out.log" 2>&1) || RC=$?
  wx "made absolute" grep -qE 'is installed at /.*/rel-nvim$' "$T/out.log"
  wx "exit 0" test "$RC" -eq 0
}

scenario_unsupported_os() {
  local T; T="$(scen_root)"
  run_install "$T" "$T/a.log" FAKE_UNAME="MINGW64_NT-10.0-19045"
  wg "Windows: instructions" "winget install -e --id Neovim.Neovim" "$T/a.log"
  wx "Windows: non-zero" test "$RC" -ne 0
  run_install "$T" "$T/b.log" FAKE_UNAME="Haiku"
  wg "unknown" "unsupported OS: Haiku" "$T/b.log"
  wx "unknown: non-zero" test "$RC" -ne 0
}

# --- Neovim -----------------------------------------------------------------

NVIM_TOOLS="curl tar gzip sha256sum shasum perl mktemp rmdir ln"

scenario_nvim_unverified() {
  # A wrong checksum, none, or no such asset: nothing is installed.
  local T api want; T="$(scen_root)"
  real_tools "$T/bin" $NVIM_TOOLS
  while IFS='|' read -r api want; do
    run_install "$T" "$T/out.log" DWP_VIM_NVIM_DOWNLOAD_BASE="file://$NVIM_FIX/dl" \
      DWP_VIM_NVIM_API_BASE="file://$NVIM_FIX/$api" -- --nvim 0.12.5 --skip-packages
    wg "$api: named" "$want" "$T/out.log"
    wx "$api: non-zero" test "$RC" -ne 0
    wx "$api: no staging left" test -z "$(ls -A "$T/home/.local/opt" 2>/dev/null)"
  done <<'CASES'
api-bad|checksum mismatch for nvim-linux-x86_64.tar.gz
api-nodigest|no published sha256 for nvim-linux-x86_64.tar.gz
api-none|publishes no nvim-linux-x86_64.tar.gz
CASES
  # The address of a mirror may carry a password; it is never printed.
  run_install "$T" "$T/secret.log" DWP_VIM_NVIM_DOWNLOAD_BASE="file://me:s3cret@$NVIM_FIX/dl" \
    DWP_VIM_NVIM_API_BASE="file://me:s3cret@$NVIM_FIX/none" -- --nvim 0.12.5 --skip-packages
  wg "mirror named" "trusts the mirror file://" "$T/secret.log"
  wng "no password" "s3cret" "$T/secret.log"
  wx "nothing installed" test ! -e "$T/home/.local/bin/nvim"
  wx "nothing cloned" test ! -e "$T/home/.config/nvim"
}

scenario_nvim_install() {
  local T; T="$(scen_root)"
  real_tools "$T/bin" $NVIM_TOOLS
  # An older nvim that is no link is moved aside, not overwritten.
  mkdir -p "$T/home/.local/bin"
  printf '#!/bin/sh\necho old\n' >"$T/home/.local/bin/nvim"
  run_install "$T" "$T/out.log" DWP_VIM_NVIM_DOWNLOAD_BASE="file://$NVIM_FIX/dl" \
    DWP_VIM_NVIM_API_BASE="file://$NVIM_FIX/api-good" -- --nvim 0.12.5 --skip-packages --strict
  wg "verified" "(sha256 verified)" "$T/out.log"
  wg "mirror noted" "NOTE: --nvim trusts the mirror" "$T/out.log"
  wx "linked" test "$(readlink "$T/home/.local/bin/nvim")" = "$T/home/.local/opt/nvim-v0.12.5/bin/nvim"
  wx "old one aside" test -n "$(compgen -G "$T/home/.local/bin/nvim.previous.*")"
  wg "checked with it" "Self-check passed (Neovim 0.12.5" "$T/out.log"
  wg "PATH hint" "add $T/home/.local/bin to your PATH" "$T/out.log"
  wx "exit 0" test "$RC" -eq 0
  run_install "$T" "$T/again.log" DWP_VIM_NVIM_DOWNLOAD_BASE="file://$NVIM_FIX/dl" \
    DWP_VIM_NVIM_API_BASE="file://$NVIM_FIX/api-bad" -- --nvim v0.12.5 --skip-packages
  wg "a rerun downloads nothing" "Neovim v0.12.5 already at" "$T/again.log"
  wx "rerun: exit 0" test "$RC" -eq 0
}

# --- an existing configuration ----------------------------------------------

scenario_foreign_no_terminal() {
  local T how; T="$(scen_root curl nvim)"
  foreign "$T"
  for how in run_install run_install_piped; do
    "$how" "$T" "$T/out.log"
    wg "$how: found" "An existing Neovim config was found" "$T/out.log"
    wg "$how: cannot ask" "ran without a terminal" "$T/out.log"
    wx "$how: non-zero" test "$RC" -ne 0
  done
  wx "intact" test "$(cat "$T/home/.config/nvim/init.vim")" = mine
  wx "no backup" test ! -e "$T/home/.config/previous-deepworkplan-vim"
}

scenario_foreign_asked() {
  local T; T="$(scen_root curl nvim)"
  foreign "$T"
  on_terminal "$T" $'n\n' "$T/no.log" "$REPO/install.sh"
  wg "no: aborted" "aborted — nothing was touched" "$T/no.log"
  wx "no: intact" test "$(cat "$T/home/.config/nvim/init.vim")" = mine
  on_terminal "$T" $'y\n' "$T/yes.log" "$REPO/install.sh"
  wx "yes: exit 0" test "$RC" -eq 0
  wx "yes: backup" test "$(cat "$T/home/.config/previous-deepworkplan-vim/init.vim")" = mine
  wx "yes: installed" test -f "$T/home/.config/nvim/lua/dwpvim/init.lua"
}

scenario_foreign_yes_flag() {
  local T; T="$(scen_root curl nvim)"
  foreign "$T"
  run_install "$T" "$T/out.log" DWP_VIM_YES=1
  wg "announced" "--yes was given: moving it aside without asking" "$T/out.log"
  wx "exit 0" test "$RC" -eq 0
  wx "backup" test "$(cat "$T/home/.config/previous-deepworkplan-vim/init.vim")" = mine
  # A second one never overwrites the first backup.
  T="$(scen_root curl nvim)"
  foreign "$T"
  mkdir -p "$T/home/.config/previous-deepworkplan-vim"
  run_install "$T" "$T/out.log" -- --yes
  wg "collision" "already exists — move or remove one of them and rerun. Nothing was touched." "$T/out.log"
  wx "collision: non-zero" test "$RC" -ne 0
  wx "collision: intact" test "$(cat "$T/home/.config/nvim/init.vim")" = mine
}

scenario_dest_is_file() {
  local T; T="$(scen_root curl nvim)"
  : >"$T/home/.config/nvim"
  run_install "$T" "$T/out.log"
  wg "said" "exists and is not a directory" "$T/out.log"
  wx "non-zero" test "$RC" -ne 0
}

# --- updates ----------------------------------------------------------------

scenario_update() {
  # In place, without a question, from the source and not from the origin.
  local T D; T="$(scen_root curl nvim)"; D="$T/home/.config/nvim"
  run_install "$T" "$T/a.log"
  git -C "$D" remote set-url origin "$T/dead-deepworkplan-vim"
  git -C "$D" tag -f "v$NEWER" >/dev/null # the user's own tag of that name
  run_install "$T" "$T/b.log" -- --version "$NEWER"
  wx "exit 0" test "$RC" -eq 0
  wg "in place" "Existing DeepWorkPlan Vim install at $D — updating to 'v$NEWER'" "$T/b.log"
  wx "there" test "$(head_of "$D")" = "$(commit_of "v$NEWER")"
  wx "the own tag stays" test "$(git -C "$D" rev-parse "v$NEWER")" = "$(commit_of "$RELEASE_REF")"
  wng "no question" "Move it to" "$T/b.log"
  run_install "$T" "$T/c.log" -- --version "$NEWER"
  wx "again: exit 0" test "$RC" -eq 0
  run_install "$T" "$T/d.log" DWP_VIM_SOURCE="$T/none"
  wg "offline: named" "could not fetch '$RELEASE_REF' from $T/none" "$T/d.log"
  wx "offline: non-zero" test "$RC" -ne 0
  wx "offline: unchanged" test "$(head_of "$D")" = "$(commit_of "v$NEWER")"
  # Without DWP_VIM_SOURCE it is the repository of the project.
  git -C "$D" remote set-url origin "$FIXTURE"
  run_install "$T" "$T/e.log" DWP_VIM_SOURCE=
  wg "canonical source" "from https://github.com/DailybotHQ/deepworkplan-vim.git" "$T/e.log"
}

scenario_update_main() {
  local T D; T="$(scen_root curl nvim)"; D="$T/home/.config/nvim"
  git clone -q "$FIXTURE" "$D"
  git -C "$D" reset -q --hard "$RELEASE_REF"
  run_install "$T" "$T/out.log" DWP_VIM_REF=main
  wx "exit 0" test "$RC" -eq 0
  wx "on the branch" test "$(git -C "$D" symbolic-ref HEAD)" = refs/heads/main
  wx "fast-forwarded" test "$(head_of "$D")" = "$(commit_of main)"
  fgit -C "$D" reset -q --hard "$RELEASE_REF"
  fgit -C "$D" commit -q --allow-empty -m mine
  local mine; mine="$(head_of "$D")"
  run_install "$T" "$T/div.log" DWP_VIM_REF=main
  wg "diverged: skipped" "update skipped" "$T/div.log"
  wx "diverged: non-zero" test "$RC" -ne 0
  wx "diverged: intact" test "$(head_of "$D")" = "$mine"
}

scenario_update_local_commit() {
  local T D mine; T="$(scen_root curl nvim)"; D="$T/home/.config/nvim"
  git clone -q "$FIXTURE" "$D"
  fgit -C "$D" commit -q --allow-empty -m mine
  mine="$(head_of "$D")"
  run_install "$T" "$T/out.log"
  wg "skipped" "update skipped" "$T/out.log"
  wx "non-zero" test "$RC" -ne 0
  wx "intact" test "$(head_of "$D")" = "$mine"
}

scenario_update_to_ref() {
  # A branch or a commit: no commit of the user is left without a name, and a
  # refusal comes before the first change.
  local T D mine; T="$(scen_root curl nvim)"; D="$T/home/.config/nvim"
  run_install "$T" "$T/a.log"
  fgit -C "$D" commit -q --allow-empty -m mine
  mine="$(head_of "$D")"
  for ref in main "$(commit_of main)"; do
    run_install "$T" "$T/b.log" DWP_VIM_REF="$ref"
    wg "detached commit: skipped" "update skipped" "$T/b.log"
    wx "detached commit: non-zero" test "$RC" -ne 0
    wx "detached commit: intact" test "$(head_of "$D")" = "$mine"
  done
  # What the message says works, for a commit and for a release.
  git -C "$D" switch -q -c my-changes; git -C "$D" switch -q --detach
  run_install "$T" "$T/c.log" DWP_VIM_REF="$(commit_of main)"
  wx "on a branch of the user: exit 0" test "$RC" -eq 0
  wx "there" test "$(head_of "$D")" = "$(commit_of main)"
  git -C "$D" checkout -q --detach my-changes
  run_install "$T" "$T/d.log"
  wx "release: exit 0" test "$RC" -eq 0
  wx "the commit stays" test "$(git -C "$D" rev-parse my-changes)" = "$mine"
  # Another branch is checked out and the local main has its own commit.
  git -C "$D" switch -q my-changes
  git -C "$D" branch -f main my-changes
  run_install "$T" "$T/e.log" DWP_VIM_REF=main
  wg "diverged: skipped" "the branch 'main'" "$T/e.log"
  wx "diverged: the branch did not change" test "$(git -C "$D" symbolic-ref --short HEAD)" = my-changes
  # A branch that is new at the source.
  fgit -C "$FIXTURE" branch feat/new "v$NEWER"
  run_install "$T" "$T/f.log" DWP_VIM_REF=feat/new
  fgit -C "$FIXTURE" branch -q -D feat/new
  wx "new branch: exit 0" test "$RC" -eq 0
  wx "new branch: there" test "$(head_of "$D")" = "$(commit_of "v$NEWER")"
}

scenario_update_between_refs() {
  # Commits that came from the source are never taken for work of the user,
  # whatever happens to their branch there.
  local T D; T="$(scen_root curl nvim)"; D="$T/home/.config/nvim"
  local F="$T/source-deepworkplan-vim"
  git clone -q --bare "$FIXTURE" "$F"
  upstream() { # upstream <branch> <message> — a new commit on top of the release
    local id; id="$(fgit -C "$F" commit-tree "$RELEASE_REF^{tree}" -p "$RELEASE_REF^{commit}" -m "$2")"
    git -C "$F" update-ref "refs/heads/$1" "$id"
  }
  step() { # step <label> <ref or ""> <commit>
    run_install "$T" "$T/step.log" DWP_VIM_SOURCE="$F" DWP_VIM_REF="$2"
    wx "$1: exit 0" test "$RC" -eq 0
    wx "$1: there" test "$(head_of "$D")" = "$(git -C "$F" rev-parse "$3^{commit}")"
  }
  step "the release" "" "$RELEASE_REF"
  upstream feat/a one; step "a branch" feat/a feat/a
  upstream feat/b two; step "another branch" feat/b feat/b
  upstream feat/b three; step "a branch that was rewritten" feat/b feat/b
  fgit -C "$F" update-ref refs/heads/main "$(fgit -C "$F" commit-tree "main^{tree}" -p main -m later)"
  # By its id, and once more after another one: still not work of the user.
  local id; id="$(git -C "$F" rev-parse feat/a)"
  git -C "$F" config uploadpack.allowAnySHA1InWant true
  upstream feat/a four
  local turn; for turn in 1 2; do
    step "a commit of the source, $turn" "$id" "$id"
    step "the release after it, $turn" "" "$RELEASE_REF"
  done
  step "main" main main
  step "back to the release" "" "$RELEASE_REF"
  # No housekeeping of git runs behind the installer.
  run_install "$T" "$T/quiet.log" DWP_VIM_SOURCE="$F" DWP_VIM_REF=main GIT_TRACE="$T/trace"
  wx "git was traced" grep -q "fetch" "$T/trace"
  wx "no background maintenance" sh -c '! grep -E "maintenance run|gc --auto" "$1"' sh "$T/trace"
  # An install of before, which remembers nothing, and followed main.
  git -C "$D" checkout -q --detach "$(git -C "$F" rev-parse main)"
  git -C "$D" for-each-ref --format="delete %(refname)" refs/dwp-vim/installed | git -C "$D" update-ref --stdin
  git -C "$D" update-ref -d refs/dwp-vim/main
  step "an older install that followed main" "" "$RELEASE_REF"
  # The work of the user still stops it.
  fgit -C "$D" commit -q --allow-empty -m mine
  run_install "$T" "$T/mine.log" DWP_VIM_SOURCE="$F" DWP_VIM_REF=feat/a
  wg "own commit: skipped" "update skipped" "$T/mine.log"
  # Also after a run that was told to stay on that very commit.
  local mine; mine="$(head_of "$D")"
  run_install "$T" "$T/pin.log" DWP_VIM_SOURCE="$F" DWP_VIM_REF="$mine"
  run_install "$T" "$T/after.log" DWP_VIM_SOURCE="$F" DWP_VIM_REF=
  wg "own commit, named: skipped" "update skipped" "$T/after.log"
  wx "own commit, named: still there" test "$(head_of "$D")" = "$mine"
}

scenario_config_home() {
  # Neovim reads $XDG_CONFIG_HOME/nvim, so that is the place.
  local T; T="$(scen_root curl nvim)"
  run_install "$T" "$T/a.log" XDG_CONFIG_HOME="$T/home/xdg"
  wx "installed there" test -f "$T/home/xdg/nvim/init.lua"
  wx "and not here" test ! -e "$T/home/.config/nvim"
  run_install "$T" "$T/b.log" XDG_CONFIG_HOME=relative
  wg "a relative one is named" "XDG_CONFIG_HOME is relative" "$T/b.log"
  wx "a relative one is ignored" test -f "$T/home/.config/nvim/init.lua"
  local ENV; scen_env "$T"
  no_tty "${ENV[@]}" XDG_CONFIG_HOME="$T/home/xdg" bash "$REPO/uninstall.sh" </dev/null >"$T/c.log" 2>&1
  wg "the uninstaller agrees" "  $T/home/xdg/nvim   (the configuration" "$T/c.log"
}

scenario_foreign_unknown_ref() {
  # A config does not move for a version that is not there.
  local T; T="$(scen_root curl nvim)"
  foreign "$T"
  run_install "$T" "$T/out.log" -- --yes --ref typo
  wx "non-zero" test "$RC" -ne 0
  wg "said" "there is no 'typo'" "$T/out.log"
  wx "intact" test "$(cat "$T/home/.config/nvim/init.vim")" = mine
  wx "no backup" test ! -e "$T/home/.config/previous-deepworkplan-vim"
}

scenario_update_settings_kept() {
  # dwpvim.json is tracked and it is the file of the user: an update keeps it,
  # whatever happens half-way.
  local T D kept; T="$(scen_root curl nvim)"; D="$T/home/.config/nvim"
  run_install "$T" "$T/a.log"
  echo '{ "explorer": { "width": 41 } }' >"$D/dwpvim.json"
  run_install "$T" "$T/b.log" -- --version "$NEWER"
  wx "exit 0" test "$RC" -eq 0
  wg "said" "Your dwpvim.json was kept" "$T/b.log"
  wx "kept" grep -q '"width": 41' "$D/dwpvim.json"
  wx "moved on" test "$(head_of "$D")" = "$(commit_of "v$NEWER")"
  kept="$D/.git/dwp-vim-settings.json"
  wx "nothing left aside" test ! -e "$kept"
  # The checkout fails: an untracked file stands where the release has one.
  git -C "$D" checkout -q "$RELEASE_REF" -- dwpvim.json
  run_install "$T" "$T/c.log"
  echo '{ "explorer": { "width": 42 } }' >"$D/dwpvim.json"
  echo mine >"$D/NEWER"
  run_install "$T" "$T/d.log" -- --version "$NEWER"
  wx "failed checkout: non-zero" test "$RC" -ne 0
  wx "failed checkout: kept" grep -q '"width": 42' "$D/dwpvim.json"
  wx "failed checkout: nothing aside" test ! -e "$kept"
  rm -f "$D/NEWER"
  # A link to a dotfiles folder stays a link.
  echo '{ "explorer": { "width": 43 } }' >"$T/home/dotfile.json"
  ln -sf "$T/home/dotfile.json" "$D/dwpvim.json"
  run_install "$T" "$T/e.log" -- --version "$NEWER"
  wx "link: exit 0" test "$RC" -eq 0
  wx "link: kept" test "$(readlink "$D/dwpvim.json")" = "$T/home/dotfile.json"
  # What an interrupted run left is never overwritten.
  echo old >"$kept"
  run_install "$T" "$T/f.log"
  wg "interrupted: stops" "an interrupted run put aside" "$T/f.log"
  wx "interrupted: intact" test "$(cat "$kept")" = old
  # Also when that run had reached the version already.
  run_install "$T" "$T/g.log" -- --version "$NEWER"
  wx "interrupted at the end: non-zero" test "$RC" -ne 0
  wg "interrupted at the end: stops" "an interrupted run put aside" "$T/g.log"
}

scenario_update_local_edits() {
  local T D before; T="$(scen_root curl nvim)"; D="$T/home/.config/nvim"
  git clone -q "$FIXTURE" "$D"
  before="$(head_of "$D")"
  echo "-- mine" >>"$D/init.lua"
  run_install "$T" "$T/out.log"
  wg "named" "it has local edits in 1 tracked file(s)" "$T/out.log"
  wg "stash advice" "stash" "$T/out.log"
  wng "no origin advice" "point origin at" "$T/out.log"
  wx "non-zero" test "$RC" -ne 0
  wx "unchanged" test "$(head_of "$D")" = "$before"
  wx "edit intact" grep -q -- "-- mine" "$D/init.lua"
  # Asked and answered: the checkout moves aside with its edit.
  on_terminal "$T" $'y\n' "$T/yes.log" "$REPO/install.sh"
  wx "yes: exit 0" test "$RC" -eq 0
  wx "yes: edit in the backup" grep -q -- "-- mine" "$T/home/.config/previous-deepworkplan-vim/init.lua"
  wx "yes: fresh" test "$(head_of "$D")" = "$(commit_of "$RELEASE_REF")"
  # An index that cannot be read is not a clean one.
  printf 'garbage' >"$D/.git/index"
  run_install "$T" "$T/index.log"
  wg "unreadable" "could not be inspected" "$T/index.log"
  wx "unreadable: non-zero" test "$RC" -ne 0
}

scenario_update_other_origin() {
  # An install that tracks another repository is not taken over, and its URL
  # is shown without anything that can be a credential.
  local T D url shown; T="$(scen_root curl nvim)"; D="$T/home/.config/nvim"
  git clone -q "$FIXTURE" "$D"
  while IFS='|' read -r url shown; do
    git -C "$D" remote set-url origin "$url"
    run_install "$T" "$T/out.log"
    wg "$shown" "it tracks a different repository (origin: $shown)" "$T/out.log"
    wng "no secret" "s3cret" "$T/out.log"
    wx "non-zero" test "$RC" -ne 0
  done <<'CASES'
https://example.com/someone/editor.git|https://example.com/someone/editor.git
https://user:s3cret@example.com/a/editor.git|https://example.com/a/editor.git
https://user:p@s3cret@example.com/a/editor.git|https://example.com/a/editor.git
https://s3cret@example.com/a@b/editor.git|https://example.com/a@b/editor.git
https://example.com/a/editor.git?token=s3cret|https://example.com/a/editor.git
git@example.com:a/editor.git|example.com:a/editor.git
CASES
  wx "unchanged" test "$(head_of "$D")" = "$(commit_of main)"
  # A mirror that is named as the source is ours.
  git clone -q --bare "$FIXTURE" "$T/m"
  git -C "$D" remote set-url origin "$T/m"
  run_install "$T" "$T/mirror.log" DWP_VIM_SOURCE="$T/m"
  wx "mirror: exit 0" test "$RC" -eq 0
}

scenario_upgrade_from_v1() {
  # In place; the settings and the data of version 1 stay, the latter named.
  local T D data; T="$(scen_root curl nvim)"; D="$T/home/.config/nvim"; data="$T/home/.local/share/nvim"
  git clone -q "$FIXTURE" "$D"
  git -C "$D" checkout -q v1.1.4
  echo '{ "plans": { "mine": 1 } }' >"$D/dwpvim.json"
  mkdir -p "$data/site/pack/pckr/opt/old-plugin" "$data/mason/bin"
  echo keep >"$data/site/pack/pckr/opt/old-plugin/init.lua"
  run_install "$T" "$T/out.log"
  wx "exit 0" test "$RC" -eq 0
  wx "on the release" test "$(head_of "$D")" = "$(commit_of "$RELEASE_REF")"
  wx "the files of v1 are gone" test ! -e "$D/install.lua"
  wx "settings kept" grep -q mine "$D/dwpvim.json"
  wg "plugins named" "  $data/site/pack/pckr" "$T/out.log"
  wg "servers named" "  $data/mason" "$T/out.log"
  wx "plugin data untouched" test "$(cat "$data/site/pack/pckr/opt/old-plugin/init.lua")" = keep
  wg "upgrade said" "This was an upgrade from version 1" "$T/out.log"
  run_install "$T" "$T/again.log"
  wng "said once" "This was an upgrade" "$T/again.log"
}

# --- uninstall --------------------------------------------------------------

scenario_uninstall_no_terminal() {
  local T; T="$(scen_root curl nvim)"
  run_install "$T" "$T/a.log"
  run_uninstall "$T" "$T/out.log"
  wg "lists" "  $T/home/.config/nvim   (the configuration" "$T/out.log"
  wg "says why" "there is no terminal to ask on — nothing was changed" "$T/out.log"
  wx "non-zero" test "$RC" -ne 0
  # Answers on stdin are no consent either.
  local ENV; scen_env "$T"
  RC=0
  yes | no_tty "${ENV[@]}" bash "$REPO/uninstall.sh" >"$T/yes.log" 2>&1 || RC=$?
  wx "yes on stdin: non-zero" test "$RC" -ne 0
  wx "still there" test -f "$T/home/.config/nvim/init.lua"
}

scenario_uninstall_asked() {
  local T D; T="$(scen_root curl nvim)"; D="$T/home/.config/nvim"
  foreign "$T"
  run_install "$T" "$T/a.log" DWP_VIM_YES=1
  mkdir -p "$T/home/.local/state/nvim/dwpvim"
  echo x >"$D/added"
  on_terminal "$T" $'\n' "$T/no.log" "$D/uninstall.sh"
  wg "Enter is no" "Nothing was changed." "$T/no.log"
  wg "added file counted" "1 file(s) in it were changed or added" "$T/no.log"
  wx "no: still there" test -f "$D/init.lua"
  # The installed copy removes itself, and the backup comes back.
  on_terminal "$T" $'y\ny\n' "$T/yes.log" "$D/uninstall.sh"
  wx "yes: exit 0" test "$RC" -eq 0
  wx "restored" test "$(cat "$D/init.vim")" = mine
  wx "backup moved" test ! -e "$T/home/.config/previous-deepworkplan-vim"
  wx "v2 is gone" test ! -e "$D/lua"
  wg "state named" "$T/home/.local/state/nvim/dwpvim" "$T/yes.log"
  wx "state stays" test -d "$T/home/.local/state/nvim/dwpvim"
}

scenario_uninstall_keeps_backup() {
  local T D; T="$(scen_root curl nvim)"; D="$T/home/.config/nvim"
  foreign "$T"
  run_install "$T" "$T/a.log" DWP_VIM_YES=1
  on_terminal "$T" $'y\nn\n' "$T/out.log" "$REPO/uninstall.sh"
  wx "exit 0" test "$RC" -eq 0
  wx "removed" test ! -e "$D"
  wx "backup stays" test "$(cat "$T/home/.config/previous-deepworkplan-vim/init.vim")" = mine
}

scenario_uninstall_guards() {
  # Only a DeepWorkPlan Vim, never the home, and a link is only a link.
  local T D; T="$(scen_root curl nvim)"; D="$T/home/.config/nvim"
  foreign "$T"
  on_terminal "$T" $'y\n' "$T/foreign.log" "$REPO/uninstall.sh"
  wg "foreign: refused" "does not hold a DeepWorkPlan Vim — nothing was changed" "$T/foreign.log"
  wx "foreign: non-zero" test "$RC" -ne 0
  wx "foreign: intact" test "$(cat "$D/init.vim")" = mine
  # A foreign folder inside a checkout of the project is still foreign.
  git clone -q "$FIXTURE" "$T/home/outer"
  mkdir "$T/home/outer/inner"; echo mine >"$T/home/outer/inner/init.vim"
  run_uninstall "$T" "$T/inner.log" --dir "$T/home/outer/inner"
  wg "inside a checkout: refused" "does not hold a DeepWorkPlan Vim" "$T/inner.log"
  run_uninstall "$T" "$T/home.log" --dir "$T/home"
  wg "home: refused" "refusing to remove" "$T/home.log"
  run_uninstall "$T" "$T/none.log" --dir "$T/home/none"
  wg "nothing there" "there is nothing at" "$T/none.log"
  run_uninstall "$T" "$T/opt.log" --frobnicate
  wx "unknown option: exit 2" test "$RC" -eq 2
  # Unpublished commits are announced.
  fgit -C "$T/home/outer" commit -q --allow-empty -m mine
  run_uninstall "$T" "$T/commits.log" --dir "$T/home/outer"
  wg "commits counted" "1 commit(s) in it are in no tag" "$T/commits.log"
  # So is everything else that only lives in there.
  echo x >>"$T/home/outer/init.lua"
  fgit -C "$T/home/outer" stash -q
  mkdir -p "$T/home/outer/tmp"; echo x >"$T/home/outer/tmp/notes"
  echo x >"$T/home/outer/.git/dwp-vim-settings.json"
  run_uninstall "$T" "$T/hidden.log" --dir "$T/home/outer"
  wg "stash counted" "1 stash(es)" "$T/hidden.log"
  wg "ignored counted" "ignored file(s) or folder(s)" "$T/hidden.log"
  wg "settings named" "dwp-vim-settings.json" "$T/hidden.log"
  rm "$T/home/outer/.git/dwp-vim-settings.json"
  # A link (the contributor container has one): the target stays.
  rm -rf "$D"
  ln -s "$T/home/outer" "$D"
  on_terminal "$T" $'y\n' "$T/link.log" "$REPO/uninstall.sh"
  wg "link: said" "only the link" "$T/link.log"
  wx "link: gone" test ! -L "$D"
  wx "link: target stays" test -f "$T/home/outer/init.lua"
}

scenario_uninstall_v1() {
  local T D; T="$(scen_root curl nvim)"; D="$T/home/.config/nvim"
  git clone -q "$FIXTURE" "$D"
  git -C "$D" checkout -q v1.1.4
  mkdir -p "$T/home/.local/share/nvim/mason"
  on_terminal "$T" $'y\n' "$T/out.log" "$REPO/uninstall.sh"
  wx "exit 0" test "$RC" -eq 0
  wx "removed" test ! -e "$D"
  wg "its servers named" "$T/home/.local/share/nvim/mason" "$T/out.log"
  wx "its servers stay" test -d "$T/home/.local/share/nvim/mason"
}

# --- run them all -----------------------------------------------------------

echo "== installer harness =="
EXPECTED="$(grep -c '^scenario_[a-z0-9_]*() {' "$REPO/tests/installer/run.sh")"
for fn in $(sed -n 's/^\(scenario_[a-z0-9_]*\)() {.*/\1/p' "$REPO/tests/installer/run.sh"); do
  # An argument is a pattern over the names.
  # shellcheck disable=SC2254
  case "${fn#scenario_}" in ${1:-*}) run_scenario "${fn#scenario_}" "$fn" ;; esac
done

TOTAL=$((TOTAL_PASS+TOTAL_FAIL))
if [ "$TOTAL_FAIL" -eq 0 ] && [ "$TOTAL" -gt 0 ] && { [ -n "${1:-}" ] || [ "$TOTAL" -eq "$EXPECTED" ]; }; then
  echo "INSTALLER HARNESS: OK ($TOTAL scenarios)"
  exit 0
fi
echo "INSTALLER HARNESS: FAILED (pass=$TOTAL_PASS fail=$TOTAL_FAIL of $TOTAL)"
exit 1
