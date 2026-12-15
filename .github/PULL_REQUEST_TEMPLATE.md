## Summary

<!-- What changes and why, in a few sentences. -->

## Linked issue

<!-- Closes #123, or "none" with a reason. -->

## Test evidence

<!-- Paste the result lines of the gates you ran (docs/TESTING_GUIDE.md). -->

- [ ] `bash scripts/check-public-hygiene.sh && bash tests/hygiene/run.sh`
- [ ] `bash scripts/check-provenance.sh` and `bash scripts/check-docs.sh`
- [ ] `bash scripts/lint.sh`
- [ ] `bash tests/smoke/run.sh`
- [ ] `bash tests/perf/startup.sh` (changes on the boot path)
- [ ] `bash tests/installer/run.sh` (installer changes)

## Checklist

- [ ] The title is a Conventional Commit (`feat: …`, `fix: …`, `feat!: …` when it breaks something) — with a squash merge it decides the version
- [ ] `CI gate` is green before asking for a merge
- [ ] No secrets, tokens, private hostnames, personal paths or other private context
- [ ] Conventional Commit messages; one concern per PR
- [ ] Tests updated in the same change (keymaps → `docs/KEYBINDINGS.md`, `install.sh` → `addon/surface.json` sha256)
- [ ] Docs updated (`README.md`, `docs/`, `CHANGELOG.md` under `[Unreleased]`)
- [ ] License (MIT) and `CREDITS.md` untouched; `bash scripts/check-provenance.sh` is green
- [ ] Release PR only: `addon/surface.json` (version, install tags), the CHANGELOG section and the README pin name the new tag
