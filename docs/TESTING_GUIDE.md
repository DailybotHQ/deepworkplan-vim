# Testing guide — deepworkplan-vim

## Posture

The test layer is being rebuilt on this branch for v2, the editor without
plugins. Verified now: the provenance gate and its self-test, the public
hygiene check and its self-test. Being adapted: the installer harness. Being
rebuilt: the smoke suite and the boot check. Each row below says which.

## Commands (current)

Every command runs from the repository root.

| Command | Scope | Status |
|---|---|---|
| `bash tests/provenance/run.sh` | full — self-test of the provenance gate: throwaway repositories prove each rule; 15 assertions | **verified on host** |
| `bash scripts/check-provenance.sh` | full — the clean-room gate: no tracked text file (except vendored `.agents/skills/` and `LICENSE`) shares a non-trivial line with the mu-vim import at commit `794cdd8`; exceptions in `.provenance-allow`, a stale one fails; needs the history of the repository | **verified on host** |
| `bash tests/hygiene/run.sh` | full — self-test of the public-hygiene check: planted fakes in throwaway repositories prove every rule | **verified on host** |
| `bash scripts/check-public-hygiene.sh` | full — no personal paths, private names, non-public emails or secret shapes in tracked files except vendored `.agents/skills/`; exceptions in `.public-hygiene-allow`, a stale one fails | **verified on host** |
| `bash tests/installer/run.sh` | the compatibility harness over the real `install.sh`; its scenarios still reference the removed Lua installer | **being adapted — not verified** |
| `bash tests/smoke/run.sh` | headless Neovim smokes | **being rebuilt — not verified** |
| `bash scripts/boot-check.sh` | boots the real config with its plugins | **being adapted — not verified** |
| `bash tests/installer/container.sh` | the image one-liner in Debian as a non-root user; needs Docker and network | **being adapted — not verified** |

Scripts stay compatible with bash 3.2. The provenance gate needs git; nothing
else among the verified commands needs more than bash and grep.

## Invocation

One suite, one command: `bash tests/<suite>/run.sh`. A suite is green only when
it exits 0 and prints its `OK` line. The provenance gate prints
`check-provenance: OK` with its counts, or every finding as `path:line: text`.

## Source-to-test mapping

`scripts/check-provenance.sh` ⇄ `tests/provenance/run.sh`: a rule change ships
with a planted case in the self-test in the same change. Every tracked file ⇄
`scripts/check-provenance.sh`: run it after adding or editing files; a line
that matches the mu-vim import is rewritten, or allowed in `.provenance-allow`
with its reason.

`scripts/check-public-hygiene.sh` ⇄ `tests/hygiene/run.sh`: a rule change ships
with a planted case in the self-test in the same change. Every tracked file ⇄
the hygiene check: run it after adding or renaming files, not only after
editing them.

`install.sh` ⇄ `tests/installer/run.sh`: a change to the installer needs its
harness green in the same change once the harness is adapted.

## Consumer policy

There is no affected-tests tooling. The consumers of this repository's
behavior are the muscle memory of end users and the agents that rely on the
mapping contract (`docs/KEYBINDINGS.md`). When in doubt, run every verified
command.

## Escalation paths (always-full triggers)

- Any change under `tests/provenance/` or `scripts/check-provenance.sh` → the
  provenance self-test and the gate.
- Any change under `tests/hygiene/` or `scripts/check-public-hygiene.sh` → the
  hygiene self-test and the check.
- Any change to `install.sh` → the installer harness.
- Any shell script → `bash -n` on that script.

## Fallback statement

When scoping is uncertain or a gate's precondition is missing (a shallow clone
without the import commit, no Docker), run every verified command above and
record what could not run.
