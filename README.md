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

## Requirements

- macOS 15 or later
- Xcode 16+ or the Swift 6 toolchain
- Python 3 and ~1.3 GB of free disk space while building the dictionary
  (~450 MB once built)

## Build

```bash
git clone https://github.com/vladsnif/sokiable.git && cd sokiable
scripts/fetch-dict.sh            # downloads Wiktionary data (~530 MB) and builds data/dict.sqlite (~50 s)
app/scripts/build-app.sh --run   # builds ~/Applications/Sokiable.app and launches it
```

To keep other translation languages, rebuild the dictionary with your own list
(Wiktionary codes; `all` keeps every language and makes the file much bigger):

```bash
python3 -I importer/build_dict.py data/raw/en.jsonl.gz data/dict.sqlite --langs uk,de,ka,be
```

On first launch, give Sokiable **Accessibility** access: System Settings → Privacy & Security →
Accessibility. Without it the hotkey cannot read the selected text.

If you have an Apple Development certificate, the build script signs with it, and the permission
survives rebuilds. With an ad-hoc signature, macOS asks again after every rebuild.

To start Sokiable at login, turn on **Launch at Login** in its menu.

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

**Get it.** Download `Sokiable-windows-x64` from the latest run of the [Windows workflow](../../actions/workflows/windows.yml), or build it:

```powershell
dotnet publish windows/Sokiable.App -c Release -r win-x64 --self-contained -p:PublishSingleFile=true -o out
```

**Dictionary.** Sokiable reads `%LOCALAPPDATA%\Sokiable\dict.sqlite`. Copy the file you built on a Mac there, or build it on Windows (needs Python 3):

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
- Dictionary data: Wiktionary via [kaikki.org](https://kaikki.org), CC BY-SA 4.0. It is downloaded
  at build time and not stored in this repository. See [DATA_LICENSE.md](DATA_LICENSE.md).
