#!/usr/bin/env bash
# Single entry point for all checks; the commands mirror .github/workflows/*.yml.
#   scripts/check.sh          full run: lint, build, tests for Swift, Python and C#
#   scripts/check.sh --fast   linters only (used by .githooks/pre-commit)
# Exit code is non-zero if any part fails. A part whose toolchain is missing is skipped with a message.
# Python tools live in importer/.venv (gitignored), created on first use with the pinned versions.
set -u
cd "$(cd "$(dirname "$0")/.." && pwd)"

FAST=0
case "${1:-}" in
    "") ;;
    --fast) FAST=1 ;;
    *) echo "usage: scripts/check.sh [--fast]" >&2; exit 2 ;;
esac

RUFF_VERSION=0.8.6
PYTEST_VERSION=8.3.4
SUMMARY=()
FAILED=0

# step <part> <command...>: run one command, remember the result for the summary.
step() {
    local part=$1; shift
    echo "==> $part: $*"
    local t0=$SECONDS
    if "$@"; then
        SUMMARY+=("ok       $part ($((SECONDS - t0)) s)")
    else
        SUMMARY+=("FAILED   $part ($((SECONDS - t0)) s)")
        FAILED=1
    fi
}

skip() { echo "==> skipped: $2"; SUMMARY+=("skipped  $1 ($2)"); }

# --- Swift ---
if command -v swift >/dev/null 2>&1; then
    step "swift format lint" swift format lint --strict --configuration app/.swift-format --recursive \
        app/Sources app/Tests scripts/make-demo-gif.swift
    if [ $FAST -eq 0 ]; then
        step "swift build" swift build -c release --package-path app
        if [ -d app/Tests ]; then step "swift test" swift test --package-path app; fi
    fi
else
    skip "swift" "no swift"
fi

# --- Python ---
VENV=importer/.venv
if [ ! -x $VENV/bin/ruff ] || [ ! -x $VENV/bin/pytest ]; then
    if command -v python3 >/dev/null 2>&1; then
        echo "==> creating $VENV (ruff==$RUFF_VERSION pytest==$PYTEST_VERSION)"
        python3 -m venv $VENV && $VENV/bin/python -m pip install -q "ruff==$RUFF_VERSION" "pytest==$PYTEST_VERSION" \
            || { echo "venv setup failed"; rm -rf $VENV; }
    fi
fi
if [ -x $VENV/bin/ruff ] && [ -x $VENV/bin/pytest ]; then
    step "ruff check" $VENV/bin/ruff check importer
    step "ruff format" $VENV/bin/ruff format --check importer
    if [ $FAST -eq 0 ]; then step "pytest" $VENV/bin/python -m pytest importer -q; fi
else
    skip "python" "no ruff/pytest and could not create $VENV"
fi

# --- C# ---
if ! command -v dotnet >/dev/null 2>&1 && [ -x /opt/homebrew/opt/dotnet@10/bin/dotnet ]; then
    export PATH="/opt/homebrew/opt/dotnet@10/bin:$PATH"
    export DOTNET_ROOT=/opt/homebrew/opt/dotnet@10/libexec
fi
if command -v dotnet >/dev/null 2>&1; then
    export CI=true # windows/Directory.Build.props turns warnings into errors, as in CI
    step "dotnet restore" dotnet restore windows/Sokiable.sln --locked-mode
    step "dotnet format" dotnet format windows/Sokiable.sln --no-restore --verify-no-changes
    if [ $FAST -eq 0 ]; then step "dotnet test" dotnet test windows/Sokiable.Core.Tests --no-restore --nologo; fi
else
    skip "dotnet" "no dotnet"
fi

echo
echo "Summary:"
printf '  %s\n' "${SUMMARY[@]}"
if [ $FAILED -ne 0 ]; then echo "check: FAILED"; exit 1; fi
echo "check: OK"
