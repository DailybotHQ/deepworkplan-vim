# Testing guide — deepworkplan-vim

## Posture

The tests run the real configuration in a headless Neovim, the real installer in
synthetic homes, and the gates on planted faults. There are no mocks of the editor
and no test framework: bash, git, Neovim 0.12+ and python3 are enough. CI runs
every command below except the contributor container, of which it runs the mesh
part.

## Commands (current)

Every command runs from the repository root.

| Command | Scope | Status |
|---|---|---|
| `bash tests/provenance/run.sh` | full — self-test of the provenance gate: throwaway repositories prove each rule; 15 assertions | **verified on host** |
| `bash scripts/check-provenance.sh` | full — the clean-room gate: no tracked text file (except vendored `.agents/skills/` and `LICENSE`) shares a non-trivial line with the mu-vim import at commit `794cdd8`; exceptions in `.provenance-allow`, a stale one fails; needs the history of the repository | **verified on host** |
| `bash tests/hygiene/run.sh` | full — self-test of the public-hygiene check: planted fakes in throwaway repositories prove every rule | **verified on host** |
| `bash scripts/check-public-hygiene.sh` | full — no personal paths, private names, non-public emails or secret shapes in tracked files except vendored `.agents/skills/`; exceptions in `.public-hygiene-allow`, a stale one fails | **verified on host** |
| `bash scripts/check-docs.sh` | full — relative links and their headings resolve, no placeholder remains, nothing that only v1 had is presented as current; needs python3 | **verified on host** |
| `bash tests/docs/run.sh` | full — self-test of the docs check: each rule with a planted fault; 10 assertions | **verified on host** |
| `bash scripts/lint.sh` | full — every Lua file under `lua/` and `tests/` parses through Neovim itself (`loadfile`; no Lua interpreter), and every shell script of the repository passes `bash -n`; scoped: `bash scripts/lint.sh <path>...` | **verified on host** |
| `bash tests/smoke/run.sh` | full — headless Neovim over the real configuration, each smoke in hermetic scratch directories; one smoke per area, listed in [tests/smoke/README.md](../tests/smoke/README.md); scoped by name: `bash tests/smoke/run.sh boot keys` | **verified on host** |
| `bash tests/perf/startup.sh` | full — the startup budgets of [PERFORMANCE.md](PERFORMANCE.md): the median overhead over bare Neovim, opening a file (30 ms) and with no argument (45 ms); `--runs N`, `--json`; needs python3 | **verified on host** |
| `bash tests/installer/run.sh` | full — the real `install.sh` and `uninstall.sh` of the working tree in synthetic homes, with shims for the package managers and Neovim: [tests/installer/README.md](../tests/installer/README.md); needs bash, git, coreutils, curl, tar and `script`; scoped by a name pattern: `bash tests/installer/run.sh 'update*'` | **verified on host** |
| `bash scripts/boot-check.sh` | boots a configuration as a person does, with their own data directory: the self-check of the installer, then a file that opens, highlights and saves; default this checkout, or the directory given | **verified on host** |
| `bash scripts/check-workflows.sh` | full — the workflows parse, name only scripts that exist, expand no expression in a `run`, pin every action, and `CI gate` needs every job; needs ruby | **verified on host** |
| `bash tests/release/run.sh` | full — which commit is a release and which version it is, and the assets of a tag, in throwaway repositories; the workflow check with planted faults; 21 assertions | **verified on host** |
| `bash tests/installer/container.sh` | the installation of an image: Debian, a non-root user, no terminal, `--strict`, with the real Neovim; needs Docker and network | **verified on host** |
| `bash tests/container/run.sh` | the contributor container: builds the image, runs the boot smoke inside on the working tree, Herdr, SSH on loopback with keys only, what survives a new container; needs Docker and network; `mesh` runs the mesh commands of `dev.sh` alone, without Docker | **verified on host** |

Scripts stay compatible with bash 3.2. The provenance gate and the lint
script need git; the lint script and the smoke suite need Neovim 0.12 or
newer, and the startup gate needs python3 too; nothing else among the verified commands needs more than bash and
grep.

## Invocation

One suite, one command: `bash tests/<suite>/run.sh`. A suite is green only when
it exits 0 and prints its `OK` line. The provenance gate prints
`check-provenance: OK` with its counts, or every finding as `path:line: text`.
The lint script prints `lint: OK` with its counts. The smoke suite prints one
line per smoke (`boot: OK (N assertions)`) and `smokes: OK`, or
`smokes: FAILED` with the output of every failed smoke on stderr.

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

`scripts/check-docs.sh` ⇄ `tests/docs/run.sh`. Every Markdown file ⇄ the docs
check.

`init.lua` ⇄ `tests/smoke/boot.lua`: the boot chain, the options of
`lua/dwpvim/options.lua` and the loaded modules are asserted after boot; a new
option or a new boot-step module goes into both in the same change.

The boot path (`init.lua`, the modules it requires, what is scheduled after the
first frame) ⇄ `tests/perf/startup.sh`: run it before and after the change.

`docs/KEYBINDINGS.md` ⇄ `tests/smoke/keys.lua`: a mapping change is a contract
change. A row moves to the Live table when its chord is registered, and the
smoke fails when the table and the editor disagree.

`lua/dwpvim/palette.lua`, `lua/dwpvim/theme.lua` and the groups named in
[DESIGN.md](DESIGN.md) ⇄ `tests/smoke/theme.lua`: a new group goes into the
document and the theme together, and every role keeps its contrast.

`lua/dwpvim/statusline.lua`, `lua/dwpvim/tabline.lua` ⇄ the smokes of the same
names: the render over given facts, the live grid, and a spy that fails when a
redraw starts a process or reads a file.

`lua/dwpvim/explorer/`, `lua/dwpvim/confirm.lua`, `lua/dwpvim/float.lua` ⇄
`tests/smoke/explorer.lua`: each file operation is checked on disk with the
confirmation answered both ways; a new operation ships with both answers.

`lua/dwpvim/picker.lua` ⇄ `tests/smoke/picker.lua`: a change of the score adds
the case that motivated it. Time it by hand on 20,000 candidates; no smoke
asserts a time.

`lua/dwpvim/find.lua`, `lua/dwpvim/recent.lua` ⇄ `tests/smoke/find.lua`: each
source runs under a `PATH` that holds only its tool; a tool that is not
installed is printed as skipped, so run it where `rg` and `fd` both exist.

`lua/dwpvim/buffers.lua`, `windows.lua`, `terminal.lua` and `layout.lua` ⇄ the
smokes `buffers`, `windows` and `terminal`; a change of `layout.lua` also runs
`explorer`, `find` and `tabline`, which open files through it.

`lua/dwpvim/edit.lua` ⇄ `tests/smoke/edit.lua`.

Anything that deletes, overwrites, discards or opens a file, or that runs git, ⇄
`tests/smoke/safety.lua` as well: a new way to lose something or to run something
gets its case there.

`lua/dwpvim/lsp.lua`, `lua/dwpvim/lsp/servers.lua` ⇄ `tests/smoke/lsp.lua`,
which also proves the table of the language server keys in
`docs/KEYBINDINGS.md`. The fake server needs `python3`; without it that part is
printed as skipped.

`lua/dwpvim/git/{init,runner,status,signs}.lua` ⇄ `tests/smoke/git_status.lua`
with `explorer` and `statusline`, whose seams they feed. A change of
`runner.lua` runs every `git_*` smoke. They work in scratch repositories that
ignore the git settings of the person who runs them.

`lua/dwpvim/git/review.lua`, `lua/dwpvim/git/diff.lua` ⇄
`tests/smoke/git_review.lua`. A change of the dock in `layout.lua` runs
`explorer` and `git_review`.

`lua/dwpvim/git/hunks.lua` ⇄ `tests/smoke/git_hunks.lua`, with `git_review`
when the diff windows change.

`lua/dwpvim/git/{commit,log,blame,remote}.lua` ⇄ `tests/smoke/git_history.lua`.
Its remote is a repository in a scratch directory: no smoke reaches a network.

`lua/dwpvim/config.lua`, the root `dwpvim.json` and `docs/CONFIGURATION.md` ⇄
`tests/smoke/config.lua`, which also proves that the sample, the example of the
document and its table of keys agree with the schema. A new key changes all of
them.

`lua/dwpvim/start.lua` ⇄ `tests/smoke/start.lua`.

`install.sh` and `uninstall.sh` ⇄ `tests/installer/run.sh`: a change to one of
them needs the harness green in the same change. The server packages of `--lsp`
⇄ `lua/dwpvim/lsp/servers.lua`, which the harness compares. `health.self_check`
⇄ the last step of `install.sh` ⇄ `tests/smoke/boot.lua`.

`dev.sh` and `docker/` ⇄ `tests/container/run.sh`.

`addon/surface.json` ⇄ `tests/smoke/addon_surface.lua` ⇄ `install.sh` (its sha256,
its release and its options) and `CHANGELOG.md`.

`.github/workflows/` ⇄ `scripts/check-workflows.sh`; `scripts/release-*.sh` ⇄
`tests/release/run.sh`.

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
- Any change to `install.sh`, `uninstall.sh` or under `tests/installer/` → the
  installer harness; a change to `--nvim`, `--strict` or the self-check also →
  `bash tests/installer/container.sh`.
- Any Markdown file, or a file that is renamed → `bash scripts/check-docs.sh`.
- Any Lua file or shell script → `bash scripts/lint.sh`.
- Any change to `init.lua`, under `lua/`, or to `docs/KEYBINDINGS.md` →
  `bash tests/smoke/run.sh` (the whole suite: a mapping or an option touches
  both the boot and the keys smokes).

## Fallback statement

When scoping is uncertain or a gate's precondition is missing (a shallow clone
without the import commit, no Docker), run every verified command above and
record what could not run.
