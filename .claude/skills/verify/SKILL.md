---
name: verify
description: Verify a Sokiable change before calling it done. Use after editing Swift, C# or Python code, to run scripts/check.sh and, for Explain changes, to try an agent from the terminal.
---

# Verify a change

## 1. Run the checks
- `scripts/check.sh` runs everything CI runs: swift format lint, release build and tests; ruff and
  pytest (in `importer/.venv`, created on first run with pinned versions); dotnet restore, format and
  tests. Parts whose toolchain is missing are skipped with a message; say so in the PR.
- `scripts/check.sh --fast` runs the linters only (also what `.githooks/pre-commit` runs).
- "Done" means a green `scripts/check.sh`. List the commands and results in the PR.

## 2. Build the .app (only when the change touches the UI or packaging)
`app/scripts/build-app.sh` builds and installs into `~/Applications`, so run it only when needed
(`--run` relaunches). For a quick local binary use `cd app && swift build -c release`; the binary is
`app/.build/release/Sokiable`.

## 3. Headless checks through the binary
These flags exist in `app/Sources/Sokiable/main.swift`:
- `Sokiable --lookup "She gave up smoking."` prints a lookup without UI (needs `data/dict.sqlite`;
  do not read `data/` directly).
- `Sokiable --lang de --lookup "..."` picks the target language for one run.
- `Sokiable --explain <claude|codex|copilot> "ran into"` runs the Explain agent once and prints the
  answer and the time. Use it after changing `Services.swift` or the agent flags.
- `--ocr <image>`, `--snapshot ...`, `--login-item ...` also exist; see `main.swift`.

## 4. If an agent CLI is not authorized
If `--explain` prints an ERROR about login or authorization, report it to the user and stop that
check. Do not work around it (no copied tokens, no weakening of the flags in `AGENTS.md`).
