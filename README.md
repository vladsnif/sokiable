# Sokiable

**An offline English dictionary in your Mac menu bar.** Select English text in any app, press
**⌃⌥T**, and a small panel shows the translation, the meaning of every word, and lets you save
new words to your own vocabulary list. Text in a screenshot or image works too (**⌃⌥O**).

The dictionary is built locally from Wiktionary, so lookups need no network and no API key.
Translation target today: **Ukrainian**.

[Українською](README.uk.md)

| Word | Sentence | Other languages |
|---|---|---|
| ![Word card](app/docs/panel-word.png) | ![Sentence breakdown](app/docs/panel-sentence.png) | ![Foreign text](app/docs/panel-foreign.png) |

## Features

- **Word or idiom → dictionary card:** senses with a translation for each, IPA, examples.
- **Sentence → translation plus breakdown:** every word reduced to its base form
  (`caused → cause`), phrasal verbs and idioms detected (`turned out → turn out`).
- **Text in other languages** (German, Portuguese, …) is detected and translated with
  Apple's on-device Translation framework.
- **OCR:** select any screen region with ⌃⌥O, or right-click an image → Services. Uses Apple Vision.
  No Screen Recording permission is needed: Sokiable uses the system ⌃⇧⌘4 capture.
- **Text-to-speech** with the best voice installed for the language.
- **Personal vocabulary:** saved words keep the sentence and app they came from, with CSV export.
- **Optional "Explain"** (⌘E) asks a local coding-agent CLI you already have:
  [Claude Code](https://docs.anthropic.com/en/docs/claude-code),
  [Codex](https://github.com/openai/codex) or
  [GitHub Copilot CLI](https://github.com/github/copilot-cli). It runs with all tools disabled.

## Requirements

- macOS 15 or later
- Xcode 16+ or the Swift 6 toolchain
- Python 3 and ~1.3 GB of free disk space while building the dictionary
  (~340 MB once built)

## Build

```bash
git clone https://github.com/vladsnif/sokiable.git && cd sokiable
scripts/fetch-dict.sh            # downloads Wiktionary data (~530 MB) and builds data/dict.sqlite (~40 s)
app/scripts/build-app.sh --run   # builds ~/Applications/Sokiable.app and launches it
```

On first launch, give Sokiable **Accessibility** access: System Settings → Privacy & Security →
Accessibility. Without it the hotkey cannot read the selected text.

If you have an Apple Development certificate, the build script signs with it, and the permission
survives rebuilds. With an ad-hoc signature, macOS asks again after every rebuild.

To start Sokiable at login, turn on **«Запускати при вході в систему»** (Launch at login) in its menu.

## Usage

| Action | Result |
|---|---|
| ⌃⌥T | look up the selected text |
| ⌃⌥O | select a screen region → OCR → look up |
| Right-click → Services → "Sokiable: перекласти" | same as ⌃⌥T. You can bind your own shortcut in Keyboard → Shortcuts → Services |
| Right-click an image → Services → "Sokiable: розпізнати текст…" | OCR an image |
| In the panel: ⌘R / ⌘D / ⌘E / Esc | speak / save word / explain / close |
| Click a word in the breakdown | speak it slowly |

For better voices, download Premium or Enhanced voices in System Settings → Accessibility →
Spoken Content → System voice → Manage Voices.

## Command-line checks

```bash
~/Applications/Sokiable.app/Contents/MacOS/Sokiable --lookup "She gave up smoking."
~/Applications/Sokiable.app/Contents/MacOS/Sokiable --ocr screenshot.png
~/Applications/Sokiable.app/Contents/MacOS/Sokiable --snapshot out.png "colourful"
~/Applications/Sokiable.app/Contents/MacOS/Sokiable --explain claude "ran into"   # claude | codex | copilot
~/Applications/Sokiable.app/Contents/MacOS/Sokiable --login-item status           # on | off | status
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
```

The UI is in Ukrainian for now.

## License

- Code: [MIT](LICENSE)
- Dictionary data: Wiktionary via [kaikki.org](https://kaikki.org), CC BY-SA 4.0. It is downloaded
  at build time and not stored in this repository. See [DATA_LICENSE.md](DATA_LICENSE.md).
