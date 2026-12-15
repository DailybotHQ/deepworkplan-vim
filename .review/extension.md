# Review overrides for deepworkplan-vim

This repository is a public Neovim configuration: native Lua under `lua/dwpvim/`
with no plugins, an installer and an uninstaller in bash (`install.sh`,
`uninstall.sh`), and a Docker and Herdr contributor container (`dev.sh`,
`docker/local/`). The installer runs on the machines of users, **with sudo** for
packages, the editor deletes and discards files, and the container mounts the
`~/.ssh` of the host read-only. Good review here is strict about paths, git
writes, secrets and SSH, and relaxed about Lua style.

## Severity overrides for this codebase

- **Always `critical`:** a secret or a private hostname committed anywhere,
  real values in `docker/local/.env.example`, or the address of a peer in
  `dev.sh` or `docker/`.
- **Always `critical`:** weakening the read-only mount of the host SSH folder,
  publishing SSH beyond loopback, or baking a **private** SSH host key into the
  image (`docker/local/docker-compose.yaml`, `docker/local/dwpvim/`).
- **Always `critical`:** a path bug that can destroy data of the user in
  `install.sh`, `uninstall.sh` or the entrypoint: a missing guard, a move over an
  existing target, a removal without a typed yes, a rerun that does not
  converge.
- **Always `critical`:** in the editor, a deletion, an overwrite or a discard
  that does not go through `lua/dwpvim/confirm.lua`, or a git write that touches
  more than one path or one hunk.
- **Always `critical`:** a download that runs without a checksum, or piped into a
  shell, on any path.
- **Always `critical`:** a setting of a project file (`.dwpvim.json`) that can name
  a program to run.
- **Escalate to `warning`:** anything that breaks the boot rules: a plugin, a
  module outside `dwpvim.*` and Neovim, a feature module loaded at boot, a
  process or a file read on the boot path or in a redraw, a synchronous process
  on a key ([docs/PERFORMANCE.md](../docs/PERFORMANCE.md)).
- **Escalate to `warning`:** a mapping that changes without
  `docs/KEYBINDINGS.md`, or a setting without `docs/CONFIGURATION.md`.
- **Escalate to `warning`:** unquoted or unvalidated variables in shell paths,
  and constructs that bash 3.2 does not have.
- **Escalate to `warning`:** hazards in `.github/workflows/`: wider permissions,
  an action that is not pinned by commit, an expression expanded inside `run`,
  or a change of what `scripts/release-plan.sh` calls a release.
- **De-escalate to `info`:** Lua style. Flag bugs only.

## Don't comment on

- The absence of plugins, of a plan view or of a formatter: decisions of the
  owner ([docs/PRODUCT_SPEC.md](../docs/PRODUCT_SPEC.md#non-goals)).
- Vendored files under `.agents/skills/`; they are changed upstream.
- Long `tests/smoke/` files: one file per area, on purpose.

## Repo-specific conventions

- **Language:** code, comments and documents in English; conventional commits,
  which `scripts/release-plan.sh` reads.
- **License and provenance:** the MIT `LICENSE` and the mention of mu-vim in
  `CREDITS.md` survive every change, and `scripts/check-provenance.sh` stays
  green. Dropping either, weakening the gate, or an entry of
  `.provenance-allow` that is no generic idiom is `critical`.
- **Formatting:** `.editorconfig`: tabs in Lua and shell, 2 spaces elsewhere;
  `install.sh` and `tests/installer/` use 2 spaces.
- **Herdr mesh:** a message with the `[herdr-mesh]` stamp lets the receiver reply
  now. Code or text that blurs an ask and a reply in `dev.sh ask` is a bug.
- **Coding CLIs are opt-in:** the `INSTALL_*_CLI` build arguments default to
  **false**, and nothing depends on one CLI or on Dailybot.

## Test-strategy expectations

- The pairs of source and test are in
  [docs/TESTING_GUIDE.md](../docs/TESTING_GUIDE.md#source-to-test-mapping); a
  behavior that changes without its smoke is a finding.
- An operation that destroys something is tested with both answers of its
  confirmation.
- An installer change reasons about pacman, apt, dnf and Homebrew, and about a
  rerun; `bash tests/installer/run.sh` covers them with shims.
