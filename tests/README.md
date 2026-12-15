# tests/ - what is tested and how

Every suite runs from the root of the repository with one command,
`bash tests/<suite>/run.sh`, and is green only when it exits 0 and prints its `OK`
line. Which change needs which suite:
[docs/TESTING_GUIDE.md](../docs/TESTING_GUIDE.md).

| Suite | What it runs |
|---|---|
| [`smoke/`](smoke/README.md) | The real configuration in a headless Neovim, one smoke per area, in scratch directories. |
| `perf/startup.sh` | The startup budgets against bare Neovim. |
| [`installer/`](installer/README.md) | `run.sh`: the real installer and uninstaller in synthetic homes. `container.sh`: an installation in Debian with the real Neovim. |
| `container/` | The contributor container: image, editor, Herdr, SSH. `run.sh mesh` needs no Docker. |
| `provenance/`, `hygiene/`, `docs/`, `release/` | The self-tests of the gates and of the release scripts, in throwaway repositories with planted faults. |
