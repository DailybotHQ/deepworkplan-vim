# Standards — deepworkplan-vim

## Language and communication

- All code, comments, and documentation in **English**.
- Commit messages: **Conventional Commits** (`feat:`, `fix:`, `perf:`, `docs:`,
  `refactor:`, `test:`, `chore:`, `ci:`). The release workflow parses the
  prefix (SemVer) — `feat:` bumps minor, `fix:`/`perf:` and everything else
  patch, a `BREAKING CHANGE` footer or `!:` major. A merge publishes a release only when `addon/surface.json` names a new version (see CONTRIBUTING.md → Releases); `[skip release]` in the body also publishes nothing.

## Formatting (`.editorconfig` is the source of truth)

- UTF-8, LF, final newline, trailing whitespace trimmed.
- Indent: tabs in Lua and shell scripts; 2 spaces everywhere else. Max line
  100, except `*.lua` (120). Markdown keeps its trailing whitespace, where
  two spaces are a line break.
- Markdown: keep sentences tight; this repo's docs are read by agents under
  token pressure.

## Lua (config tree)

- Modules live under `lua/dwpvim/` and require only `dwpvim.*` and the built-ins
  of Neovim; nothing else runs at boot ([ARCHITECTURE.md](ARCHITECTURE.md)).
- **Mapping changes are contract changes:** anything that registers a mapping
  keeps `docs/KEYBINDINGS.md` equal to the live mappings in the same change.

## Shell (`scripts/`, `tests/`, the installer, the container)

- `#!/usr/bin/env bash` + `set -euo pipefail` on every entry point, written
  for bash 3.2.
- Quote all variable expansions in paths; guard destructive operations
  (`rm`, `rm -rf`, `mv` over existing targets) with existence/link checks.
- User-facing failure = a message to stderr with a non-zero exit; no
  silent partial states.
- Never pipe a remote installer into a shell; downloads are verified
  (checksum) before execution.

## Installer (`install.sh`)

- Idempotent: a rerun must converge, not duplicate or destroy.
- The user's previous config is moved aside to `previous-deepworkplan-vim`,
  never deleted.
- `sudo` is used only for package installation (apt/dnf/pacman), never for
  config writes.
- All three platform families (pacman/apt/dnf, Homebrew, winget) are first
  class; a change reasoning about only one family is incomplete.

## Provenance (the clean-room rule)

- v2 shares no code with mu-vim. No file that descends from the mu-vim import
  (commit `794cdd8`) is opened from history to write v2: the specification in
  `docs/` and the tests are the source.
- `bash scripts/check-provenance.sh` fails when a tracked text file shares a
  non-trivial line with that import. Run it after every change that adds or
  edits a file.
- An exception goes in `.provenance-allow` as `<line><TAB><reason>`, only for
  a generic idiom (a shell, YAML or EditorConfig line anyone would write) and
  never for a line of mu-vim. An exception with no hit is stale and fails.
- The gate proves that no line is identical. That nothing was copied and then
  changed is this rule, which no script can prove.

## Security invariants (hard rules)

- Never commit secrets or private hostnames; `.env.example` files carry
  placeholders only.
- Never bake SSH **private** host keys into any image.
- `~/.ssh` stays mounted read-only; SSH publishes on loopback only.
- Keep `LICENSE` (MIT) and `CREDITS.md` (the mention of mu-vim) intact in every
  change, and the provenance gate green: the license rests on it.
- Do not require Dailybot-only paths or internal-only tooling; do not flip coding-CLI build
  args away from default `false`.

## Docs hygiene

- Update `docs/` when a command, module, or convention changes; [README.md](README.md)
  says what each file covers. `bash scripts/check-docs.sh` checks the links and
  that nothing of v1 is presented as current.
- No placeholder text ships (`[TODO]`, `<your command here>`).
- Cross-link instead of duplicating: commands live in
  [DEVELOPMENT_COMMANDS.md](DEVELOPMENT_COMMANDS.md), gates in
  [TESTING_GUIDE.md](TESTING_GUIDE.md).
