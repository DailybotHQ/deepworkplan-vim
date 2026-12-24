# Contributing to DeepWorkPlan Vim

Thanks for helping. This is one curated Neovim configuration (MIT; its
history is in [CREDITS.md](CREDITS.md)); changes are welcome
when they keep it fast, consent-first and usable by both people and coding
agents. AI agents start at [AGENTS.md](AGENTS.md), which links every guide.

By participating you agree to the [Code of Conduct](CODE_OF_CONDUCT.md).
Security problems go through [SECURITY.md](SECURITY.md), never a public issue.

## Development setup

Host tools for the gates (no container needed):

| Tool | Used by |
|---|---|
| `bash` (3.2 or newer), `git`, `grep`, coreutils | everything |
| Neovim 0.12+ (`nvim` on PATH) | lint, smoke suite, startup budgets, boot check |
| `python3` | startup budgets, docs check, release self-test, the fake language server |
| `ruby` | the workflow check |
| `curl`, `tar`, `script` (util-linux or BSD/macOS) | installer harness |
| Docker and network | the two container tests only |

Optional: the contributor container (`bash dev.sh up`, see
[docker/README.md](docker/README.md)).

To try your branch as your editor, clone it to `~/.config/nvim` (back up
your own config first) or use `NVIM_APPNAME`:

```bash
git clone <your-fork> ~/.config/dwpvim-dev && NVIM_APPNAME=dwpvim-dev nvim
```

## Pull requests only

Nothing reaches `main` except through a pull request, for people and for
agents alike. No direct pushes, no force-pushes, no history rewrites.

1. Branch from `main` (`feat/…`, `fix/…`, `chore/…`, `docs/…`); one concern per
   branch.
2. Run the [gate](#the-gate) locally. The smoke suite and the boot check must
   pass; keymap changes update `docs/KEYBINDINGS.md` in the same change.
3. Open a pull request with a **Conventional Commit title** (`feat: …`,
   `fix: …`): the release flow reads commit prefixes, so a squash merge turns the
   title into the release note. Fill in the template, with the gate results.
4. CI runs on the pull request. **`CI gate` is the one required check** — it
   passes only when every other job did
   ([which ones](docs/BRANCH_PROTECTION.md)).
   Fix failures on the branch; never merge around a red gate.
5. The owner ([CODEOWNERS](.github/CODEOWNERS)) reviews and merges. Before
   asking, review your own diff; the local AI Diff Reviewer
   (`.agents/skills/ai-diff-reviewer/`) is available for that.

The rules are enforced by a GitHub ruleset the owner applies once:
[docs/BRANCH_PROTECTION.md](docs/BRANCH_PROTECTION.md).

## The gate

Run the gates before you open a pull request. CI runs the same commands, and
branch protection requires them:

```bash
bash scripts/check-public-hygiene.sh && bash tests/hygiene/run.sh
bash scripts/check-provenance.sh && bash tests/provenance/run.sh
bash scripts/check-docs.sh && bash tests/docs/run.sh
bash scripts/lint.sh
bash scripts/check-workflows.sh && bash tests/release/run.sh
bash tests/smoke/run.sh
bash tests/perf/startup.sh
bash tests/installer/run.sh
bash tests/installer/container.sh   # needs Docker and network; CI runs it too
```

Scoped variants, and which change needs which test in the same commit, are in
[docs/TESTING_GUIDE.md](docs/TESTING_GUIDE.md). A keymap change updates
`docs/KEYBINDINGS.md`; an `install.sh` change updates `install.script.sha256` in
`addon/surface.json`.

**Write it new.** Version 2 shares no code with version 1 or with mu-vim, and its
license rests on that. Do not copy from either; `scripts/check-provenance.sh` fails
on an identical line ([the rule](docs/STANDARDS.md#provenance-the-clean-room-rule)).

## Public hygiene

This repository is public. Never commit secrets, personal absolute paths,
private repository or internal tool names, non-public email addresses,
customer data or internal hostnames. `scripts/check-public-hygiene.sh`
enforces the rules; a deliberate exception goes in `.public-hygiene-allow`
with a reason (secret-shaped test fixtures must be obviously fake).

## Commits

[Conventional Commits](https://www.conventionalcommits.org/):
`<type>(<optional scope>): <description>`, in English, imperative mood.
Types: `feat`, `fix`, `perf`, `docs`, `style`, `refactor`, `test`, `ci`,
`chore`. The type drives the release bump (SemVer): `feat` → minor,
`fix`/`perf` and every other type → patch,
a `BREAKING CHANGE` footer or `type!:` → major.

A DCO sign-off is **not** required.

## Pull requests

1. Branch from `main` (`feat/…`, `fix/…`, `docs/…`).
2. Keep one concern per PR; run the gate; fill in the PR template
   (summary, linked issue, test evidence, the no-secrets checklist).
3. CI must be green and one maintainer review is required; head branches
   are deleted on merge.
4. Never rewrite published history (`main`, tags).

## Releases

A merge to `main` publishes a release only when the tree describes a new
one: while `addon/surface.json` names an already-released version (docs, CI,
dependency merges), the release run ends with a notice and publishes
nothing. `[skip release]` in the merge commit body also skips it. A release PR:

1. Renames `## [Unreleased]` in [CHANGELOG.md](CHANGELOG.md) to
   `## [vX.Y.Z] - YYYY-MM-DD` (the version the commit types compute) and
   adds a fresh `## [Unreleased]`.
2. Sets `version` and every tag in `install` of `addon/surface.json` to
   `vX.Y.Z`; sets `RELEASE_REF` and the release named in the header of
   `install.sh` to `vX.Y.Z` (then `install.script.sha256` to the new
   `sha256(install.sh)`); and moves the README's and AGENTS' tag pins. The
   smoke suite fails until all of them agree.
3. Merges without `[skip release]`.

`scripts/release-plan.sh` refuses a release whose surface version differs from
the one the commit types compute, or whose CHANGELOG section is missing. A
major version needs a `!` after the type or a `BREAKING CHANGE:` footer in a
commit that reaches `main`: with a squash merge that is the title or the body of
the pull request. The workflow then creates an annotated tag, publishes the
CHANGELOG section as the notes and attaches the source archive, `install.sh`,
`install.sh.sha256`, `surface.json` and `SHA256SUMS`. Only `main` publishes;
re-running a run whose publish step failed finishes the same release. When `main`
has moved on since, a push only warns about the tag without a release: run the
workflow from the Actions tab with `publish` ticked to finish it. Without that tick
a run by hand only reports.

## License

By contributing you agree that your contributions are licensed under
[MIT](LICENSE), the license of this project.
