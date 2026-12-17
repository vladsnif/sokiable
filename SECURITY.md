# Security

## Reporting a vulnerability

Please do not open a public issue for a security problem. Use GitHub's private flow:
open the repository's **Security** tab and choose **Report a vulnerability**
(<https://github.com/vladsnif/sokiable/security/advisories/new>).

Include the platform, the version or commit, and steps to reproduce. This is a free project
maintained in spare time, so there is no fixed response time, but reports are read and acknowledged.

## Threat model

Sokiable is offline except for two things: the dictionary download (`scripts/fetch-dict.*`) and the
optional "Explain" feature, which runs a local AI CLI the user already has installed.

**The main risk is untrusted text.** Text selected on any web page or in any app ends up in the prompt
of a local agent that runs with the user's privileges. The page author controls that text, so it may
contain prompt injection. What is done about it:

- Each agent runs in a fresh temporary working directory, with no tools, no MCP servers and no user
  config or settings. The prompt goes through stdin, never argv.
  - Claude Code: `--tools ""`, `--strict-mcp-config`, `--setting-sources ""`, `--no-session-persistence`.
  - Codex: `--ignore-user-config`, `--ignore-rules`, `--ephemeral`, `--sandbox read-only`.
  - Copilot (macOS): `--available-tools ""`, `--disable-builtin-mcps`, `--no-custom-instructions`, and a
    per-run `COPILOT_HOME` that is deleted afterwards (Copilot has no flag to skip user MCP servers).
- The answer is shown as text without clickable links, so injected links cannot be followed from the panel.
- CSV export prefixes cells that start with `=`, `+`, `-`, `@`, tab or carriage return, so they are not
  evaluated as formulas.
- The app itself makes no network calls. Only the fetch scripts download, and only the dictionary:
  https only, TLS 1.2+, the file must be valid gzip of a plausible size, and its SHA-256 is printed and
  stored in the database (`meta.source_sha256`). Set `SOKIABLE_DICT_SHA256` to refuse any other file.
  The checksum cannot be pinned in the repository because kaikki.org republishes the dump.
- Reading the selection falls back to a synthetic copy command. The previous clipboard is restored
  only if nobody else wrote to it in between, and the restore is marked as transient so clipboard
  managers and history skip it.

## Known limitations

- The word database (`user.sqlite`, with your saved words and reviews) is not encrypted.
- Selected text briefly passes through the clipboard when the app cannot read it by accessibility
  (macOS) or always (Windows). Clipboard managers that ignore the transient markers may record it.
- Release builds are not signed with a paid certificate or notarized: the project is free and has no
  budget for one. Build from source if you want to verify what you run.
- Official macOS builds use one self-signed certificate (`Sokiable Self-Signed`). It keeps the
  Accessibility permission across updates but is not trusted by macOS, so it proves nothing about the
  author. Trust in prebuilt files rests on the build provenance attestation
  (`gh attestation verify <file> --repo vladsnif/sokiable`) and the `SHA256SUMS` file, which show that
  a file came from this repository's workflow. If the certificate's private key leaked, an attacker
  could sign an app that inherits the permission: the key lives only in a repository secret.
- The "Explain" agents are third-party programs; their own behavior is outside this project's control.
