# Sokiable: notes for agents and contributors

Offline English dictionary with a hotkey popup. macOS (Swift) and Windows (.NET), same behavior.

## Repository map
- `app/` - macOS app, SwiftPM, one executable target `Sokiable` (`app/Sources/Sokiable`).
  `app/scripts/build-app.sh` builds and installs the .app.
- `windows/` - .NET 10: `Sokiable.Core` (logic), `Sokiable.App` (WPF), `Sokiable.Core.Tests`.
- `importer/` - Python: `build_dict.py` builds the SQLite dictionary, `lookup.py` queries it.
- `scripts/` - `fetch-dict.sh` / `fetch-dict.ps1` download the Wiktionary extract and build `data/`.
- `docs/PLAN.md` - the engineering plan; `.github/workflows/` - CI.

## Commands
- `cd app && swift build -c release` - build the macOS app.
- `app/scripts/build-app.sh` - build and install to `~/Applications` (`--run` relaunches it).
- `dotnet test windows/Sokiable.Core.Tests` - Windows core tests (`windows/` has no `.sln`).
- `scripts/check.sh` - all checks (swift lint/build/test, ruff/pytest, dotnet format/test); `--fast` = linters only.
  Enable the pre-commit hook once with `git config core.hooksPath .githooks` (it runs `check.sh --fast`).
- `scripts/fetch-dict.sh` - download about 530 MB and build `data/dict.sqlite`. Run it only when needed.

## Style
- Lines up to 120 characters, 4-space indent (2 for yml/json/csproj/props), LF, UTF-8, final newline.
- Comments explain why, not what.
- Keep formatting changes and logic changes in separate commits.

## Security invariants (do not weaken)
"Explain" runs a local AI CLI on text selected on any web page, so that text is untrusted data.
Each agent runs in a temp working directory with no tools, no MCP and no user config, and gets
the prompt through stdin (never argv). Keep these flags (`Services.swift`, `Explainer.cs`):
- Claude Code: `-p --model haiku --tools "" --strict-mcp-config --setting-sources ""
  --no-session-persistence` (macOS also passes `--system-prompt`).
- Codex: `exec --ignore-user-config --ignore-rules --skip-git-repo-check --ephemeral
  --sandbox read-only --color never --output-last-message <file> -`.
- Copilot (macOS only): `-s --no-color --available-tools "" --disable-builtin-mcps
  --no-custom-instructions --no-ask-user`, plus a fresh per-run `COPILOT_HOME` (mode 0700)
  that is deleted afterwards, because Copilot has no flag to skip user MCP servers and plugins.
- The answer is shown without clickable links (links are stripped in `Panel.swift`).
- CSV export prefixes cells starting with `=`, `+`, `-`, `@`, tab or `\r` so they are not formulas.

## Platform parity
A logic change in Swift needs the matching change in `Sokiable.Core`, and the other way round.
If it cannot be mirrored, say why in the PR.

## Do not
- Commit dictionary data: `data/`, `*.sqlite`, `*.jsonl*`.
- Add network calls to the app itself (only the fetch scripts download, and only the dictionary).
- Add dependencies without a clear need.
- Pin third-party GitHub Actions by tag: use the full SHA with a version comment,
  and set `permissions: contents: read` in every workflow.

## Definition of done
`scripts/check.sh` is green (build, tests and linters pass), and the PR lists the commands you ran
and their results (say plainly what you could not run).
