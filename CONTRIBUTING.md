# Contributing

Thanks for helping. Sokiable is a free, offline dictionary for macOS (Swift) and Windows (.NET).
Read [AGENTS.md](AGENTS.md) first: it has the repository map, style rules, security invariants
and the definition of done. Those rules apply to people and to coding agents alike.

## Build and run

```bash
# macOS (Swift 6 toolchain or Xcode 16+)
scripts/fetch-dict.sh            # once: about 530 MB download, builds data/dict.sqlite
scripts/make-signing-cert.sh     # once: free local certificate, keeps the Accessibility permission across rebuilds
app/scripts/build-app.sh --run

# Windows (.NET 10)
dotnet test windows/Sokiable.Core.Tests
dotnet publish windows/Sokiable.App -c Release -r win-x64 --self-contained -p:PublishSingleFile=true -o out
```

## Checks before a PR

Run what applies to your change and list the commands and results in the PR:

- `cd app && swift build -c release && swift test`
- `dotnet format windows/Sokiable.sln --verify-no-changes` and `dotnet test windows/Sokiable.Core.Tests`
- `scripts/check.sh`, if it exists on your branch (it runs the linters and tests together)

If you could not run something (for example there is no `dotnet` on your machine), say so plainly.

## Pull requests

- One topic per PR, from a branch named `chore/<topic>`, `fix/<topic>` or `feat/<topic>`. Do not push to `main`.
- Keep formatting changes and logic changes in separate commits.
- **Platform parity:** a logic change in Swift needs the matching change in `Sokiable.Core`, and the
  other way round. If it cannot be mirrored, explain why in the PR.
- Do not weaken the "Explain" isolation (see AGENTS.md and [SECURITY.md](SECURITY.md)).
- Do not commit dictionary data (`data/`, `*.sqlite`, `*.jsonl*`).
- Pin third-party GitHub Actions by full SHA with a version comment.
- No paid services or certificates: the project is free and stays that way.

## Security problems

Do not open a public issue. Follow [SECURITY.md](SECURITY.md).
