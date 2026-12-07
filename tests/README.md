# tests/ — what is tested and how

Every suite runs from the repository root with `bash`, `git` and Neovim.

- `provenance/run.sh` — the self-test of `scripts/check-provenance.sh`, the
  clean-room gate. Throwaway repositories prove every rule: an imported line
  fails, a short or punctuation-only line passes, an allow entry passes, a
  stale one fails, vendored skills, `LICENSE`, binary and untracked files are
  not checked, and a missing import commit is a usage error.
- `hygiene/run.sh` — the self-test of `scripts/check-public-hygiene.sh`.
- `installer/` — the compatibility harness over the real `install.sh`. It is
  being adapted on this branch to the installer without plugins.
- `smoke/` — headless Neovim smokes. The runner is being rebuilt on this
  branch for the editor without plugins.

Run one suite with `bash tests/<suite>/run.sh`. A suite is green only when it
exits 0 and prints its `OK` line.
