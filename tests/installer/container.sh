#!/usr/bin/env bash
# tests/installer/container.sh — the installation of an image, in a real image.
#
# Runs install.sh as a Dockerfile does: in a Debian container, as a non-root
# user, without a terminal, with the container-mode options:
#   --version <this release> --nvim <Neovim> --skip-packages --strict
# The image holds git, curl and tar, and nothing else the editor could want:
# no Lua, no compiler, no Node.js. The repository source is a bare clone of
# the working tree under test carrying the release tag, so nothing is fetched from
# this repository's remote; Neovim (sha256-verified) comes from the network,
# as in a real build. Afterwards the installed editor opens a file, and the
# uninstaller is asked to run without a terminal.
#
# Needs Docker (or Podman via DOCKER=podman) and network. Writes only to a
# fresh mktemp -d directory, left in place. Env: DWP_VIM_TEST_NVIM (Neovim
# release, default 0.12.5), DWP_VIM_TEST_IMAGE (base image), GITHUB_TOKEN
# (optional, passed through for the Neovim release API).
set -euo pipefail
cd "$(dirname "$0")/../.." || exit 1
. tests/installer/snapshot.sh
DOCKER="${DOCKER:-docker}"
NVIM="${DWP_VIM_TEST_NVIM:-0.12.5}"
IMAGE="${DWP_VIM_TEST_IMAGE:-debian:trixie-20261123-slim@sha256:8aa5a7bf5a1955bddbe7d74fcdd0b91ab30e74362a8b73af672b0481b35b44a0}"

command -v "$DOCKER" >/dev/null 2>&1 || { echo "container.sh: $DOCKER not found" >&2; exit 2; }
RELEASE_REF="$(sed -n 's/^RELEASE_REF="\(.*\)"$/\1/p' install.sh)"
[ -n "$RELEASE_REF" ] || { echo "container.sh: install.sh has no RELEASE_REF line" >&2; exit 2; }

W="$(mktemp -d "${TMPDIR:-/tmp}/dwp-vim-container.XXXXXX")" || exit 1
git init -q --bare -b main "$W/src.git"
tree="$(snapshot_tree "$W/src.git")"
tgit() { git -C "$W/src.git" -c user.name=t -c user.email=t@example.com "$@"; }
tgit update-ref refs/heads/main "$(tgit commit-tree "$tree" -m "release $RELEASE_REF")"
tgit tag -a "$RELEASE_REF" -m "container test release $RELEASE_REF" main
cp install.sh "$W/install.sh"
chmod -R a+rX "$W"
echo "== container install: $RELEASE_REF (the working tree), Neovim $NVIM, image ${IMAGE%%@*}"

LOG="$W/container.log"
RC=0
"$DOCKER" run --rm -i \
  -e "RELEASE_VERSION=${RELEASE_REF#v}" -e "NVIM=$NVIM" -e GITHUB_TOKEN \
  -v "$W:/fixture:ro" \
  "$IMAGE" bash -euo pipefail -s >"$LOG" 2>&1 <<'IN_CONTAINER' || RC=$?
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq --no-install-recommends git curl ca-certificates tar gzip >/dev/null
useradd -m -s /bin/bash dev
runuser -u dev -- env RELEASE_VERSION="$RELEASE_VERSION" NVIM="$NVIM" DWP_TEST_TOKEN="${GITHUB_TOKEN:-}" \
  bash -euo pipefail -c '
  # The token reaches only the install step (its Neovim release lookup).
  tok="$DWP_TEST_TOKEN"
  unset DWP_TEST_TOKEN
  # The source must belong to this user (git refuses foreign-owned repos).
  cp -R /fixture/src.git "$HOME/src.git"
  DWP_VIM_SOURCE="$HOME/src.git" GITHUB_TOKEN="$tok" \
    bash /fixture/install.sh --version "$RELEASE_VERSION" --nvim "$NVIM" --skip-packages --strict
  echo "CHECK user=$(id -un) uid=$(id -u)"
  echo "CHECK tty=$( [ -t 0 ] && echo yes || echo no )"
  echo "CHECK tag=$(git -C "$HOME/.config/nvim" describe --tags --exact-match HEAD)"
  echo "CHECK nvim=$("$HOME/.local/bin/nvim" --version | head -n 1)"
  echo "CHECK lua=$(command -v lua lua5.4 luajit || echo none)"
  echo "hello" >"$HOME/a.txt"
  "$HOME/.local/bin/nvim" --headless "$HOME/a.txt" -c "call setline(1, g:colors_name)" -c "wq"
  echo "CHECK edited=$(cat "$HOME/a.txt")"
  echo "CHECK plugins=$(ls -A "$HOME/.local/share/nvim/site" 2>/dev/null | wc -l | tr -d " ")"
  PATH="$HOME/.local/bin:$PATH" bash "$HOME/.config/nvim/scripts/boot-check.sh"
  rc=0
  bash "$HOME/.config/nvim/uninstall.sh" || rc=$?
  echo "CHECK uninstall=$rc kept=$( [ -f "$HOME/.config/nvim/init.lua" ] && echo yes || echo no )"
'
IN_CONTAINER

fails=0
want() { # want <label> <fixed string>
  if grep -qF -- "$2" "$LOG"; then echo "  ok   $1"; else echo "  FAIL $1 (missing: $2)"; fails=$((fails + 1)); fi
}
want "exit 0"                  "CHECK user=dev"
want "non-root user"           "uid=1000"
want "no terminal"             "CHECK tty=no"
want "version resolved"        "DeepWorkPlan Vim $RELEASE_REF (resolved from '${RELEASE_REF#v}' via --version)"
want "Neovim sha256-verified"  "Neovim v$NVIM installed at /home/dev/.local/opt/nvim-v$NVIM, linked as /home/dev/.local/bin/nvim (sha256 verified)"
want "self-check"             "Self-check passed (Neovim $NVIM, :checkhealth dwpvim)"
want "no Lua interpreter"      "CHECK lua=none"
want "the editor edits"        "CHECK edited=dwp"
want "boot check"              "boot-check: OK"
want "no plugin on disk"       "CHECK plugins=0"
want "uninstall needs a terminal" "CHECK uninstall=1 kept=yes"
want "on the release tag"      "CHECK tag=$RELEASE_REF"
want "nvim on the version"     "CHECK nvim=NVIM v$NVIM"
[ "$RC" -eq 0 ] || { echo "  FAIL container exit status $RC"; fails=$((fails + 1)); }
if [ "$fails" -ne 0 ]; then
  echo "---- container log ($LOG) ----"
  tail -n 60 "$LOG"
  echo "CONTAINER INSTALL: FAILED ($fails)"
  exit 1
fi
grep -E '^(==>|CHECK)' "$LOG" | sed 's/^/  /'
echo "CONTAINER INSTALL: OK ($RELEASE_REF, Neovim $NVIM, non-root, no TTY, --skip-packages --strict)"
