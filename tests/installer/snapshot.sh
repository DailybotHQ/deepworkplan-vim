# shellcheck shell=bash
# tests/installer/snapshot.sh — sourced by run.sh and container.sh, from the
# root of this repository.
#
# snapshot_tree <git-dir> — write the working tree, uncommitted and untracked
# files included, as a tree object into another repository, and print its
# name. An index of its own and the object directory of the target keep this
# repository as it is. The target then needs nothing from here (repacked).
snapshot_tree() {
  local target="$1" objects tree index
  objects="$(cd "$(git rev-parse --git-path objects)" && pwd)" || return 1
  index="$(mktemp -d)/index"
  tree="$(
    export GIT_INDEX_FILE="$index" GIT_OBJECT_DIRECTORY="$target/objects" GIT_ALTERNATE_OBJECT_DIRECTORIES="$objects"
    git read-tree HEAD && git add -A && git write-tree
  )" || return 1
  rm -f "$index"
  rmdir "${index%/index}"
  # Borrow the objects of this repository, pack what the tree needs, let go.
  echo "$objects" >"$target/objects/info/alternates"
  git --git-dir="$target" update-ref refs/snapshot \
    "$(git --git-dir="$target" -c user.name=t -c user.email=t@example.com commit-tree "$tree" -m snapshot)" || return 1
  git --git-dir="$target" repack -q -a -d || return 1
  rm -f "$target/objects/info/alternates"
  git --git-dir="$target" update-ref -d refs/snapshot
  printf '%s' "$tree"
}
