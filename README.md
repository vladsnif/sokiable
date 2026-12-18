<p align="center"><img src="docs/banner.png" alt="Sokiable: offline English dictionary for the Mac menu bar" width="840"></p>

# Sokiable

*Pronounced* **/sɔ.kiˈa.blɛ/** *— “so-kee-AH-bleh”.*

**An offline English dictionary in your Mac menu bar.** Select English text in any app, press
**⌃⌥T**, and a small panel shows the translation, the meaning of every word, and lets you save
new words to your own vocabulary list. Text in a screenshot or image works too (**⌃⌥O**).

The dictionary is built locally from Wiktionary, so lookups need no network and no API key.
Translate into any of **25 languages**: Ukrainian, German, Spanish, French, Italian, Portuguese,
Polish, Dutch, Swedish, Czech, Turkish, Russian, Chinese, Japanese, Korean, Arabic, Hindi, Greek,
Romanian, Hebrew, Danish, Finnish, Hungarian, Indonesian and Vietnamese. Pick one in the menu
(**Translate Into**). By default Sokiable uses the first of these in your macOS language list.

[Українською](README.uk.md)

![Select text, press ⌃⌥T](app/docs/demo.gif)

| Word | Sentence | Other languages |
|---|---|---|
| ![Word card](app/docs/panel-word.png) | ![Sentence breakdown](app/docs/panel-sentence.png) | ![Foreign text](app/docs/panel-foreign.png) |

## Features

- **Word or idiom → dictionary card:** senses with a translation for each, IPA, examples.
- **Sentence → translation plus breakdown:** every word reduced to its base form
  (`caused → cause`), phrasal verbs and idioms detected (`turned out → turn out`).
- **Text in other languages** (German, Portuguese, …) is detected and translated with
  Apple's on-device Translation framework. Text already in your chosen language goes into English.
- **OCR:** select any screen region with ⌃⌥O, or right-click an image → Services. Uses Apple Vision.
  No Screen Recording permission is needed: Sokiable uses the system ⌃⇧⌘4 capture.
- **Text-to-speech** with the best voice installed for the language.
- **Personal vocabulary:** saved words keep the sentence and app they came from, with CSV export.
- **Built-in flashcards** (⌃⌥R): review saved words with spaced repetition. Each card shows the
  word in the sentence you found it in; grade yourself Again / Hard / Good / Easy and Sokiable
  schedules the next review (1 day, 3 days, a week, a month…). No extra app needed.
- **Optional "Explain"** (⌘E) asks a local coding-agent CLI you already have:
  [Claude Code](https://docs.anthropic.com/en/docs/claude-code),
  [Codex](https://github.com/openai/codex) or
  [GitHub Copilot CLI](https://github.com/github/copilot-cli). Each CLI runs with no tools, no MCP servers and
  none of your own config. See [SECURITY.md](SECURITY.md).

## Install

**Recommended: build from source.** Then you know exactly what you run.

### Requirements

- macOS 15 or later
- Xcode 16+ or the Swift 6 toolchain
- Python 3 and ~1.3 GB of free disk space while building the dictionary
  (~450 MB once built)

### Build

```bash
git clone https://github.com/vladsnif/sokiable.git && cd sokiable
scripts/fetch-dict.sh            # downloads Wiktionary data (~530 MB) and builds data/dict.sqlite (~50 s)
scripts/make-signing-cert.sh     # once: creates a free self-signed signing certificate (see below)
app/scripts/build-app.sh --run   # builds ~/Applications/Sokiable.app and launches it
```

To keep other translation languages, rebuild the dictionary with your own list
(Wiktionary codes; `all` keeps every language and makes the file much bigger):

```bash
python3 -I importer/build_dict.py data/raw/en.jsonl.gz data/dict.sqlite --langs uk,de,ka,be
```

To start Sokiable at login, turn on **Launch at Login** in its menu.

### Accessibility permission and signing

On first launch, give Sokiable **Accessibility** access: System Settings → Privacy & Security →
Accessibility. Without it the hotkey cannot read the selected text.

macOS ties that permission to the app's code signature. An ad-hoc signature changes with every
build, so the permission would be lost each time. That is why:

- **Official builds** are signed with one self-signed certificate, so the permission survives updates.
- **When you build from source**, run `scripts/make-signing-cert.sh` once. It creates a free
  `Sokiable Self-Signed` certificate in your login keychain (it does not change system trust), and
  `build-app.sh` uses it. Without it the build falls back to an ad-hoc signature and warns you.
  `build-app.sh` prefers `SOKIABLE_SIGN_IDENTITY`, then an Apple Development or Developer ID
  certificate if you have one, then the self-signed one.
- **If the permission is lost** (for example after switching certificates): open Accessibility
  settings, remove Sokiable with "−", run the app again and re-enable it.

### Prebuilt downloads

Get them on the [website](https://vladsnif.github.io/sokiable/) or the [Releases page](../../releases):
`Sokiable-macos.dmg` (also as `.zip`), `Sokiable-windows-x64.exe` and `SHA256SUMS`.
They include a ready dictionary built by CI from Wiktionary (CC BY-SA 4.0, see
[DATA_LICENSE.md](DATA_LICENSE.md)), so nothing else is needed. A `dict.sqlite` you put in
Application Support (`%LOCALAPPDATA%\Sokiable` on Windows) takes precedence over the bundled one.
The Windows exe carries the dictionary inside and unpacks it to `%LOCALAPPDATA%\Sokiable\bundled`
on first start (a few seconds, about 450 MB).

These builds are **not signed with a paid certificate and not notarized**: this is a free
open-source project and has no budget for Apple's or Microsoft's programs. So the system will warn you
the first time. You can verify what you downloaded instead:

```bash
gh attestation verify Sokiable-macos.dmg --repo vladsnif/sokiable
shasum -a 256 -c SHA256SUMS --ignore-missing
```

The attestation proves the file was built by this repository's GitHub workflow.

- **macOS, from Terminal (no warning):** files fetched by `curl` are not marked as downloaded from the
  web, so Gatekeeper does not stop the app. This installs or updates Sokiable in Applications and starts it:

  ```bash
  curl -fL -o /tmp/Sokiable.zip https://github.com/vladsnif/sokiable/releases/latest/download/Sokiable-macos.zip \
    && (pkill -x Sokiable || true) && rm -rf /Applications/Sokiable.app \
    && ditto -xk /tmp/Sokiable.zip /Applications && rm /tmp/Sokiable.zip \
    && open /Applications/Sokiable.app
  ```

- **macOS, from the DMG:** open the DMG, drag `Sokiable.app` to Applications, try to open it, then go to
  System Settings → Privacy & Security and click **Open Anyway** next to the Sokiable message.
- **Windows:** run `Sokiable-windows-x64.exe` and in the SmartScreen dialog click
  **More info → Run anyway**.

Please do not turn off Gatekeeper or SmartScreen for the whole system.

Check the official macOS signature (the fingerprint is the SHA-256 of the signing certificate):

```bash
codesign -dvv ~/Applications/Sokiable.app 2>&1 | grep -E "Identifier|Authority"
# Identifier=local.sokiable.app
# Authority=Sokiable Self-Signed
codesign -d --extract-certificates=/tmp/sokiable-cert- ~/Applications/Sokiable.app 2>/dev/null
openssl x509 -inform der -in /tmp/sokiable-cert-0 -noout -fingerprint -sha256
```

Official certificate SHA-256 fingerprint:

`DE:EA:75:CA:44:AB:8D:FB:BF:03:EC:5A:9D:57:D3:1F:8B:A6:05:1B:CB:E8:7E:02:07:42:7F:EB:00:A6:08:CA`

## Usage

| Action | Result |
|---|---|
| ⌃⌥T | look up the selected text |
| ⌃⌥O | select a screen region → OCR → look up |
| ⌃⌥R | review saved words (flashcards). Space shows the answer, 1–4 grade it |
| Right-click → Services → "Sokiable: Translate" | same as ⌃⌥T. You can bind your own shortcut in Keyboard → Shortcuts → Services |
| Right-click an image → Services → "Sokiable: Translate Text in Image" | OCR an image |
| In the panel: ⌘R / ⌘D / ⌘E / Esc | speak / save word / explain / close |
| Click a word in the breakdown | speak it slowly |

For better voices, download Premium or Enhanced voices in System Settings → Accessibility →
Spoken Content → System voice → Manage Voices.

## Command-line checks

```bash
~/Applications/Sokiable.app/Contents/MacOS/Sokiable --lookup "She gave up smoking."
~/Applications/Sokiable.app/Contents/MacOS/Sokiable --lang ja --lookup "appropriate"   # any language, one run
~/Applications/Sokiable.app/Contents/MacOS/Sokiable --ocr screenshot.png
~/Applications/Sokiable.app/Contents/MacOS/Sokiable --snapshot out.png "colourful"
~/Applications/Sokiable.app/Contents/MacOS/Sokiable --explain claude "ran into"   # claude | codex | copilot
~/Applications/Sokiable.app/Contents/MacOS/Sokiable --login-item status           # on | off | status
```

## Windows (preview)

A Windows port lives in [`windows/`](windows): the same dictionary, lookup rules, saved words and flashcards, as a tray app in C#/.NET 10 (WPF).
It is new and not yet tested on real hardware: reports are welcome.

| Mac | Windows |
|---|---|
| ⌃⌥T translate selection | Ctrl+Alt+T |
| ⌃⌥O translate screen region | Ctrl+Alt+O (opens the Win+Shift+S snipping overlay) |
| ⌃⌥R review words | Ctrl+Alt+R, or click the tray icon |
| ⌘R / ⌘E / ⌘D in the panel | Ctrl+R / Ctrl+E / Ctrl+D |

Text recognition and speech use Windows' built-in engines (Windows 10 2004 or newer).
Not there yet: whole-sentence machine translation (Explain gives one) and Copilot as an explain agent.

**Get it.** Download [`Sokiable-windows-x64.exe`](https://github.com/vladsnif/sokiable/releases/latest/download/Sokiable-windows-x64.exe) from the latest release: one file with the dictionary inside. Or build it:

```powershell
dotnet publish windows/Sokiable.App -c Release -r win-x64 --self-contained -p:PublishSingleFile=true -o out
```

**Dictionary.** Sokiable reads `%LOCALAPPDATA%\Sokiable\dict.sqlite` if it exists, otherwise a `dict.sqlite` next to `Sokiable.exe`, otherwise the copy built into the release exe. To use your own build, copy it to the first place, or build it on Windows (needs Python 3):

```powershell
powershell -ExecutionPolicy Bypass -File scripts\fetch-dict.ps1
```

## How it works

```
importer/build_dict.py     Wiktionary JSONL → SQLite: entries, senses, translations, inflected forms
importer/lookup.py         Python prototype of the analysis (with a coverage report)
app/Sources/Sokiable/
  Dictionary.swift         tokenization and lemmas (NaturalLanguage), phrase matching, language detection
  Input.swift              global hotkeys, reading the selection (Accessibility, ⌘C fallback), Services, OCR
  Panel.swift              floating SwiftUI panel, Apple Translation
  Services.swift           personal vocabulary (SQLite), Explain via local agent CLIs
  Speech.swift             AVSpeechSynthesizer voice selection
  Language.swift           target language setting
  Review.swift             flashcards and the spaced-repetition scheduler
scripts/make-demo-gif.sh   re-renders app/docs/demo.gif from the real panels
```

## License

- Code: [MIT](LICENSE)
- Dictionary data: Wiktionary via [kaikki.org](https://kaikki.org), CC BY-SA 4.0. It is not stored in
  this repository: release packages include a copy built by CI, and `scripts/fetch-dict.*` builds
  your own. See [DATA_LICENSE.md](DATA_LICENSE.md).
