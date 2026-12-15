# Installer harness

`run.sh` runs the **real `install.sh` and `uninstall.sh`** of the working tree,
uncommitted changes included, in synthetic homes. It needs bash, git,
coreutils, curl, tar and `script` (util-linux or BSD/macOS, for the scenarios
that answer a question); no Docker, no network, no Neovim, no Lua interpreter.

```bash
bash tests/installer/run.sh               # all; ends with INSTALLER HARNESS: OK (40 scenarios)
bash tests/installer/run.sh 'update*'     # the scenarios whose name matches
bash tests/installer/container.sh         # a real image; needs Docker and network
```

## How it works

- **The remote** is a local repository with three releases: a small version 1
  (`v1.1.4`), the working tree as the release that `install.sh` names, and a
  newer one on `main`. git may use the file protocol only, so nothing can
  reach the network.
- **The machine** is an empty environment with a PATH of shims: `uname`, `id`
  and `sudo` always; one package manager, `curl` and `nvim` when the scenario
  has them. They record what they are called with in `SHIM_LOG`.
- **The terminal**: a run without one gets a session of its own, so `/dev/tty`
  does not open even when a person runs the harness; a run with one gets a
  pseudo-terminal from `script`.

## Scenarios

| Scenario | Proves |
|---|---|
| `fresh_apt` | curl is installed after `apt-get update`, with sudo for a user |
| `fresh_dnf` | the same with dnf; no sudo for root |
| `fresh_pacman` | the same with pacman |
| `fresh_brew` | the same with Homebrew; never sudo |
| `fresh_default` | the release of the script, detached, checked, with nothing left behind but the clone |
| `piped_fresh` | the script read through a pipe installs `latest`, and Neovim reads none of it |
| `custom_dir` | the self-check runs against the destination |
| `skip_packages` | no package manager runs; a missing tool stops the run; `Off` is off; not with `--tools` |
| `no_manager` | a missing tool and no package manager: said |
| `tools` | `--tools`: the names of each manager, best effort even with `--strict` |
| `lsp` | `--lsp`: one by one, a failure is named, off by default, and the commands agree with the registry of the editor |
| `self_check` | a failed check, an old Neovim or none: a warning, and fatal with `--strict` |
| `versions` | exact, floor, back to an older release, missing ones |
| `version_one_refused` | a release before 2.0.0, and a branch that holds one, are refused before anything is touched |
| `version_conflicts` | a version and a ref that disagree; a flag beats the environment |
| `bad_values` | nothing unexpected reaches git, a URL or a path; `--help`; a hostile token |
| `relative_dir` | made absolute |
| `unsupported_os` | Windows gets instructions, others a refusal |
| `nvim_unverified` | wrong checksum, none, no such asset: nothing installed, nothing left |
| `nvim_install` | verified, linked, an older binary moved aside, a rerun downloads nothing |
| `config_home` | `XDG_CONFIG_HOME` decides the directory, as it does for Neovim; the uninstaller agrees |
| `foreign_unknown_ref` | a version that is not there: the configuration does not move |
| `foreign_no_terminal` | another configuration without a terminal: nothing touched |
| `foreign_asked` | asked: no keeps it, yes moves it to the backup |
| `foreign_yes_flag` | `--yes` moves it; an existing backup is never overwritten |
| `dest_is_file` | a file at the destination stops the run |
| `update` | in place from the source, never from the origin; the own tags stay; offline changes nothing |
| `update_main` | `DWP_VIM_REF=main` fast-forwards; a diverged branch stays |
| `update_local_commit` | a commit of the user stops the update |
| `update_to_ref` | a branch or a commit: no commit is left without a name, a refusal comes before the first change, a branch that is new at the source works |
| `update_between_refs` | branch to branch, a rewritten branch, main and back: what came from the source is not work of the user |
| `update_settings_kept` | an edited `dwpvim.json` survives: an update, a failed checkout, as a link, after an interrupted run |
| `update_local_edits` | other edits stop the update; asked, the checkout moves aside with them; an unreadable index is not a clean one |
| `update_other_origin` | another repository is not taken over; its URL is shown without credentials |
| `upgrade_from_v1` | in place; settings kept; the plugins and servers of version 1 untouched and named |
| `uninstall_no_terminal` | lists, and removes nothing; a piped yes does not count |
| `uninstall_asked` | Enter is no; yes removes it and the backup can come back; the recent files stay |
| `uninstall_keeps_backup` | declining the second question leaves the backup |
| `uninstall_guards` | another configuration, the home, a folder inside a checkout: refused; unpublished commits counted; a link is only unlinked |
| `uninstall_v1` | version 1 is removed; its servers stay and are named |

## What it does not prove

- No package is installed: the shims record the names. The names were checked
  against the repositories of Homebrew, Debian, Fedora and Arch by hand.
- Neovim is a shim. `container.sh` starts the real one, and
  `tests/smoke/boot.lua` proves the self-check.
- macOS and Windows are simulated through `uname`.

## Files

| File | What it is |
|---|---|
| `run.sh` | the harness |
| `container.sh` | the installation of an image, in Debian |
| `snapshot.sh` | the working tree as a commit of another repository; used by both |
| `shims/` | the shims; `_mk_manager_shim.sh` writes `dnf`, `pacman` and `brew` from `apt-get` |
