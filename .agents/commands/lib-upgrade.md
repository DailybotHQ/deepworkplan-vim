---
name: lib-upgrade
description: Upgrade the pinned actions, images and tools through the DeepWorkPlan dependency-upgrade flow.
---

# /lib-upgrade

Invoke `.agents/skills/deepworkplan/addons/dependency-upgrade/SKILL.md`.
This command is inert: installation runs no dependency upgrade.

The editor itself has no dependencies to upgrade: no plugins, no package
manifest. What is pinned in this repository, and how it moves:

| Pin | Where | Gate |
|---|---|---|
| GitHub Actions (by commit) | `.github/workflows/` | `bash scripts/check-workflows.sh`, then CI |
| Neovim of CI (version and sha256) | `.github/actions/neovim/action.yml` | CI |
| Base image, Neovim, Herdr and the coding CLIs | `docker/local/dwpvim/Dockerfile` | `bash tests/container/run.sh` |
| Vendored skills | `skills-lock.json`, `.agents/skills/` | their own upgrade flow, never by hand |

Verify each new checksum against what upstream publishes. Change one pin at a
time, run its gate and revert a failure. A major version needs an explicit
approval. Present the diff and a report; do not commit or upgrade automatically.
