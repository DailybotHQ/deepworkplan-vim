# AGENTS.md — DeepWorkPlan Vim

Public Neovim configuration. Language: English. Conventional commits. MIT.

DWP standard: 8.0.0 (onboarded 2026-10-03; upgraded 2026-10-03, 2026-10-09, 2026-10-11, 2026-10-12, 2026-10-13, 2026-10-25, 2026-11-15, 2026-11-16, 2026-11-17, 2026-11-19 and 2026-12-06; skill 8.1.4, vendored 2026-12-06; herdr-peers skill v2.4.2 vendored 2026-12-06)

## Product

DeepWorkPlan Vim is the terminal editor for [Deep Work Plan](https://deepworkplan.com). Host install: download `https://deepworkplan.com/vim/install.sh` (or the release asset), verify it against `install.sh.sha256` / `SHA256SUMS`, then `bash install.sh` — it installs its own release tag (README → Install); or manually: clone the tag to `~/.config/nvim`. Uninstall: `bash ~/.config/nvim/uninstall.sh`. Never spell a download piped into a shell in this repo (`scripts/check-public-hygiene.sh` rejects it). This repo **is** the config: in the contributor container `/workspace` is linked to `~/.config/nvim` at start; never clone a second copy of the repo inside the container — `/workspace` is the only working tree.

Position: DeepWorkPlan's editor — offered as the optional `vim` addon of DWP v7 and v8 (pinned by tag, never required; the editor never requires DWP either). That line is about the *editor* as an onboard addon upstream; the harness in this repo runs skill 8.1.4 per the provenance line above; the addon registry and the benchmark flags (`benchmark.enabled`, `benchmark.learnings`: a plan then closes with `analysis_results/learnings.json` and `DWP_REPORT.md`) live in the tracked `.dwp/config.json`.

## Product focus

A fast **terminal editor** to walk a repository, see which files changed, read
each diff and approve or discard it: friendly, lightweight, **agent-first**, with
zero plugins and the file explorer at its center. It reads no plans. Judge every
change against it: if it does not serve one of the six pillars
([Product spec](docs/PRODUCT_SPEC.md#product-focus),
[Capability map](docs/ARCHITECTURE.md#capability-map)), it needs a reason.

## Documentation index

| Guide | Purpose |
|---|---|
| [docs/PRODUCT_SPEC.md](docs/PRODUCT_SPEC.md) | What the editor is, who it serves, non-goals |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | Boot chain, module map, container, tests, release |
| [docs/STANDARDS.md](docs/STANDARDS.md) | Language, commits, Lua/shell conventions, hard rules |
| [docs/TESTING_GUIDE.md](docs/TESTING_GUIDE.md) | Gates, source-to-test mapping, fallback |
| [docs/DESIGN.md](docs/DESIGN.md) | Layout, highlight roles, confirmations, wording; read before editing UI |
| [docs/KEYBINDINGS.md](docs/KEYBINDINGS.md) | Every key: the mapping contract, proven by a smoke |
| [docs/CONFIGURATION.md](docs/CONFIGURATION.md) | `dwpvim.json` and `.dwpvim.json`: every setting |
| [docs/PLUGINS.md](docs/PLUGINS.md) | Why there are no plugins, the tools of the system, how to add a plugin |
| [docs/DEVELOPMENT_COMMANDS.md](docs/DEVELOPMENT_COMMANDS.md) | Every command verbatim, with preconditions |
| [docs/SECURITY.md](docs/SECURITY.md) | Secrets, SSH surface, installer safety, mesh trust |
| [docs/PERFORMANCE.md](docs/PERFORMANCE.md) | Startup budget, hot paths |
| [docs/AI_AGENT_ONBOARDING.md](docs/AI_AGENT_ONBOARDING.md) | First-session checklist |
| [docs/AI_AGENT_COLLAB.md](docs/AI_AGENT_COLLAB.md) | Handoffs, reporting, review, mesh etiquette |
| [lua/](lua/README.md) · [docker/](docker/README.md) · [tests/](tests/README.md) · [addon/](addon/README.md) | Per-module docs (`addon/` = the machine-readable addon surface) |
| [CHANGELOG.md](CHANGELOG.md) | What each release tag ships (Keep a Changelog; the release notes) |
| [CONTRIBUTING.md](CONTRIBUTING.md) · [SECURITY.md](SECURITY.md) · [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md) | Setup, gate, commits, PR and release flow · private vulnerability reporting · Contributor Covenant 2.1 |
| [.agents/docs/skills_agents_catalog.md](.agents/docs/skills_agents_catalog.md) · [COMMANDS_REFERENCE.md](.agents/docs/COMMANDS_REFERENCE.md) | Skills/agents/commands catalogs |

Repo shape: `init.lua` + `lua/dwpvim/` (the editor; `colors/` makes its themes
reachable) · `dwpvim.json` (the settings sample) · `install.sh` /
`uninstall.sh` · `dev.sh` + `docker/local` (contributor container + Herdr) ·
`tests/` (smokes, startup budgets, installer and container harnesses,
self-tests of the gates) · `scripts/` (the gates, the release scripts) ·
`addon/` (machine-readable addon surface) · `.github/` (CI, auto-release,
templates, Dependabot) · `assets/` (README logo) · `.agents/` (harness) · `.dwp/`
(plan output, gitignored; `config.json` = tracked addon registry) · `tmp/`
(scratch, gitignored).

## Deep Work Plans — invocation

Structured work runs through the local DWP flows (`.agents/commands/dwp-*`
delegators; the flows live in `.agents/skills/deepworkplan/` — discovery is
local, no network service is consulted):

| Intent | Route |
|---|---|
| "plan this work", "create a plan" | `/dwp-create` |
| "execute / run the plan" | `/dwp-execute` |
| "continue / resume the interrupted plan" | `/dwp-resume` |
| "plan status", "what's left" | `/dwp-status` (read-only) |
| "verify the repo / the plan" | `/dwp-verify` (read-only) |
| ordinary direct edit ("fix this", "rename that") | done directly — never silently becomes a plan |

Hosts without slash commands invoke the same flows by name
(`#deepworkplan-create` or plain text). `trust`/`auto` authorizes unattended
continuation within the requested flow; it is not a flow selector, and
read-only routes stay read-only.

## Local container

| Item | Value |
|------|--------|
| User | `dev` (uid 1000) |
| Workdir | `/workspace` (this git tree, also `~/.config/nvim`) |
| Editor | the working tree, on a pinned Neovim 0.12.5 (`/usr/local/bin/nvim`, `EDITOR=nvim`) |
| Herdr SSH | `127.0.0.1:22035` |
| Launcher | `bash dev.sh` — `up` `down` `shell` `build` `rebuild` `agents` `ask` |

Coding CLIs (`INSTALL_CLAUDE_CLI`, `INSTALL_CODEX_CLI`, `INSTALL_OPENCODE_CLI`,
`INSTALL_PI_CLI` in `docker/local/.env`) default **false**; their logins live in
a volume. Herdr is always installed.

### Mesh

```bash
bash dev.sh agents
bash dev.sh ask <#> "Prompt..."
bash dev.sh ask <machine-id> <pane> "<prompt>"
```

Address is **machine id + pane id**. `#` dies with that listing. First hop includes `[herdr-mesh]` grant: the receiver is **authorized to reply now**, must send the reply itself, must not ask a person. A body that already has the stamp is a reply — do not answer it.

Peers from inside the container use `host.docker.internal` plus the published SSH port. Trust ED25519 host keys before `herdr agent list`.

Install Herdr on the host: https://herdr.dev/docs/install/ — show the command; do not pipe an installer without consent.

## Quick Commands

| Purpose | Command | Scope |
|---|---|---|
| Syntax-check Lua and shell | `bash scripts/lint.sh` | full — host-runnable (bash + git + nvim 0.12+): every Lua file under `lua/` and `tests/` parses through Neovim itself (`loadfile`), every shell script of the repository passes `bash -n`; scoped: `bash scripts/lint.sh <path>...` |
| Smokes | `bash tests/smoke/run.sh` | full — host-runnable (bash + nvim 0.12+); headless Neovim over the real configuration, each smoke in hermetic scratch directories; the smokes are listed in `tests/smoke/README.md`; scoped by name: `bash tests/smoke/run.sh boot` |
| Startup budgets | `bash tests/perf/startup.sh` | full — host-runnable (bash + nvim 0.12+ + python3); median startup overhead over bare Neovim, at most 30 ms opening a file and 45 ms with no argument; `--runs N`, `--json` |
| Boot check | `bash scripts/boot-check.sh [dir]` | full — host-runnable; the configuration boots clean with the data directory of whoever runs it, and a file opens and saves |
| Workflow check | `bash scripts/check-workflows.sh` | full — host-runnable (bash + ruby) |
| Release scripts | `bash tests/release/run.sh` | full — host-runnable (bash + git + python3); which commit is a release, and its assets |
| Docs check | `bash scripts/check-docs.sh` | full — host-runnable (bash + git + python3, offline); links and anchors resolve, no placeholder, nothing of version 1 presented as current; self-test: `bash tests/docs/run.sh` |
| Provenance check | `bash scripts/check-provenance.sh` | full — host-runnable (bash + git + grep, offline); no tracked text file except vendored `.agents/skills/` and `LICENSE` shares a non-trivial line with the mu-vim import at commit `794cdd8`; exceptions in `.provenance-allow`, a stale one fails |
| Public-hygiene check | `bash scripts/check-public-hygiene.sh` | full — host-runnable (bash + git + grep, offline); tracked files minus vendored `.agents/skills/`: personal paths, private org/repo/tool names, non-public emails, secret shapes; exceptions with reasons in `.public-hygiene-allow` |
| Hygiene check self-test | `bash tests/hygiene/run.sh` | full — host-runnable; planted fakes in throwaway repos prove every rule, allow scoping, stale/reasonless entries, redaction |
| Contributor container | `bash tests/container/run.sh` | full — needs Docker + network; builds the image, boot smoke inside, Herdr, SSH on loopback, what survives a new container; scoped, no Docker: `bash tests/container/run.sh mesh` |
| Container install | `bash tests/installer/container.sh` | full — needs Docker + network; installs the working tree in Debian, non-root, no TTY, with the real Neovim (`--nvim 0.12.5 --skip-packages --strict`) |
| Installer harness | `bash tests/installer/run.sh` | full — host-runnable (bash + git + coreutils + curl + tar + `script`); the real `install.sh` and `uninstall.sh` over PATH shims: managers and sudo, versions, consent and backup, updates (v1 included), `--nvim`, `--strict`, uninstaller guards; scoped by pattern: `bash tests/installer/run.sh 'update*'` |

Gates are selected from the touched surface, with the full set above as the fallback. They need bash, git, Neovim 0.12+ and python3; the workflow check needs ruby, and the container tests need Docker and network.

## Installed DWP addons

- **AI Diff Reviewer (local, required baseline)** — vendored skill at
  `.agents/skills/ai-diff-reviewer/` (v3.4.3) + repo-tailored
  [`.review/extension.md`](./.review/extension.md). **Flow A (local-only)** is
  active: every plan's Final Review security pass runs the local review over
  the accumulated change set, driven by the coding agent running the plan.
  The CI surface (Flow B) was declined for now —
  it can be added later via the skill's `setup` sub-skill.
- **Dailybot (optional, team reporting)** — vendored skill at
  `.agents/skills/dailybot/` (v3.25.6). Four lifecycle events fire as
  best-effort reports when a plan starts (kickoff), a significant task ships,
  a run blocks, and on completion (the only milestone): kickoff, significant
  task, blocked, completion. Reporting **never blocks work** — if Dailybot is
  absent, unauthenticated, or `.dailybot/disabled` exists, skip silently.
  Auth belongs to the Dailybot skill's own flow (`dailybot login`), never to
  an agent prompt. Reports describe outcomes for the team, never plan IDs,
  task numbers, file paths, or git stats. **Deterministic hooks are active**
  (`.agents/settings.json`: `session-start` / `activity` / `stop`; local-only,
  always exit 0) — answer a hook reminder with a report or
  `dailybot hook dismiss`, never silently, never blocking.

- **Dependency upgrade (accepted)** — `/lib-upgrade` delegates to the pack's
  flow; installing the command updates no dependency. The editor has
  none to upgrade; the pins are GitHub Actions and the container image.
- **Design system (accepted, cli-output)** — [docs/DESIGN.md](docs/DESIGN.md)
  fixes the layout, the highlight roles and the wording of the terminal UI.
- **Herdr (accepted, repo-local)** — vendored skill at
  `.agents/skills/herdr-peers/` (v2.4.2, protocol 2, tag-pinned in
  `skills-lock.json`): the delegation transport for plans that hand work to
  another pane or machine, plus native debates; `autopilot` is an optional
  daemon **only a human starts** — never a message, peer or plan — and 2.x
  adds lead appointment (`--appoint`), the opt-in, fail-closed autopilot
  brain (`--brain`, needs ak ≥ 1.3.0) and the plan-queue consumer for the
  pack's `.dwp/queue.json`; 2.1.0 adds the fleet UI views (Attention, Active,
  Waiting, Done, All), denies permission prompts the daemon cannot accept and
  reads the v8 blocker classes, and 2.2.0 adds revive (`autopilot --loop
  --revive`: one fresh, capped agent for a plan whose lead and successors
  are all gone, still started only by a human; 2.2.1 refuses `--revive`
  without coding-agents-kit ≥ 1.3.0, as `--brain` already did); 2.4.0 keeps
  protocol 2 and adds per-agent account/usage in `plans-v1`/`fleet-v1` (from
  `ak ps`), `pending[]` plans, `autopilot --handoff` and `--adopt`, and the
  `plan-event-v1` events. The editor itself uses none of it. When `herdr-peers`
  is not on `PATH`, call `.agents/skills/herdr-peers/scripts/herdr-peers`.
  Herdr itself stays machine-level; never required.
- **Machine offers unaccepted for this round** — the host AgentKit,
  Vim install and dck migration are not enabled by this harness upgrade. The
  custom contributor container remains maintained; no host editor is replaced.

## Working principles

Defaults within the current request — they never override host permissions, a
narrower scope, plan gates, or this repository's rules above.

- **Own the outcome.** Carry authorized work through investigation, execution, and validation.
- **Be resourceful before asking.** Inspect the repo, docs, and vendored skills first.
- **Decide routine matters independently**; state consequential assumptions.
- **Ask when judgment or authorization is missing** — bring options and a recommendation.
- **Make approvals concrete.** Finish authorized preparation, then present a reviewable result.
- **Work through obstacles**; respect stop conditions and escalate when blocked.
- **Respect intent and scope.** An analysis request stays analysis.
- **Apply proportionate rigor** — match validation to impact.
- **Communicate directly and precisely**; distinguish facts from assumptions.
- **Verify before declaring completion.** Never claim a check that did not run.

## Pull requests only (MANDATORY)

Every change reaches `main` through a pull request validated by CI. As an
agent: work on a branch (never on `main`), keep to one concern per branch, run
the gate (`bash tests/smoke/run.sh`, `bash scripts/boot-check.sh`,
`bash scripts/check-docs.sh`, `bash scripts/check-public-hygiene.sh`,
`bash scripts/check-provenance.sh`), and open a pull request with a
Conventional Commit title once the owner authorizes publishing. **Never** push to
`main`, force-push, merge your own pull request, or bypass the `CI gate`; the
owner reviews and merges. Process: [CONTRIBUTING.md](CONTRIBUTING.md#pull-requests-only),
enforcement: [docs/BRANCH_PROTECTION.md](docs/BRANCH_PROTECTION.md).

## Do not

- Commit secrets or private hostnames
- Bake SSH host private keys into the image
- Require Dailybot-only paths or internal-only tooling
- Commit private context (internal repo or tool names, personal paths, non-public emails) — `scripts/check-public-hygiene.sh` enforces it
- Change `LICENSE` (MIT), or drop the mention of mu-vim in [CREDITS.md](./CREDITS.md)
- Copy a line of version 1 or of mu-vim: `scripts/check-provenance.sh` fails, and the license rests on it
