# Copilot instructions

This repository is a self-contained Kindle e-ink dashboard written as a KOReader plugin (Lua/LuaJIT).

- Read `AGENTS.md` first: golden rules, repository map, architecture, KOReader gotchas and the verification checklist.
- For step-by-step tasks (set up a Kindle, add a feature, debug on the device, tune battery, prepare a release), use the `kindle-dashboard` skill in `.github/skills/kindle-dashboard/SKILL.md`.
- Never commit `.env`, `plugin/kindledash.koplugin/defaults.lua`, SSH keys or test output. The repository is public.
- Before calling a change done, run `scripts/test-emulator.sh` and look at the screenshots in `test-output/`.
