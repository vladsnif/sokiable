<p align="center"><img src="docs/banner.png" alt="Sokiable: offline English dictionary for the Mac menu bar" width="840"></p>

# Sokiable

*Вимова:* **/sɔ.kiˈa.blɛ/** *(сокіа́бле)*

[English](README.md)

![Виділи текст, натисни ⌃⌥T](app/docs/demo.gif)

Офлайновий англійський словник у menu bar: виділяєш англійський текст у будь-якій програмі й бачиш переклад, розбір на лексеми та кнопку «у словник». Словник офлайновий (Wiktionary). Мову перекладу вибираєш у меню → Translate Into з 25 мов: українська, німецька, іспанська, французька, японська та інші. Локальний агент підключається лише на кнопку «Поясни»: Claude Code, Codex або GitHub Copilot, вибір у меню Sokiable → Explain With. Інтерфейс англійською.

## Встановлення

**Основний шлях: збірка з коду.** Так ти точно знаєш, що запускаєш.

```bash
scripts/fetch-dict.sh            # один раз: качає Wiktionary (~530 МБ) і будує словник (~50 с, ~450 МБ)
scripts/make-signing-cert.sh     # один раз: безкоштовний самопідписаний сертифікат
app/scripts/build-app.sh --run
```

Скрипт збирає `~/Applications/Sokiable.app`, копіює `dict.sqlite` у `~/Library/Application Support/Sokiable/` і реєструє пункти Services.

Щоб Sokiable стартував сам після перезавантаження Mac, увімкни в його меню Launch at Login.

Під час першого запуску дай Sokiable доступ у System Settings → Privacy & Security → Device Control and Data Access (у старіших macOS: Accessibility). Без нього хоткей не бачить виділений текст.

### Підпис і дозвіл Accessibility

macOS прив'язує дозвіл до підпису застосунку. Ad-hoc підпис змінюється з кожною збіркою, тож дозвіл зникав би щоразу. Тому офіційні збірки підписані одним самопідписаним сертифікатом, і дозвіл зберігається після оновлення. Хто збирає з коду, має один раз запустити `scripts/make-signing-cert.sh` (створює безкоштовний сертифікат `Sokiable Self-Signed` у login keychain, довіру в системі не змінює). Без нього збірка піде з ad-hoc підписом і попередить про це. Якщо дозвіл зник: у налаштуваннях Accessibility видали Sokiable кнопкою «−», запусти застосунок і ввімкни дозвіл знову.

### Готові збірки

На [сайті](https://vladsnif.github.io/sokiable/) і на сторінці [Releases](../../releases) лежать `Sokiable-macos.dmg` (і `.zip`) для macOS, `Sokiable-windows-x64.exe` для Windows і `SHA256SUMS`. Готовий словник (зібраний у CI з Wiktionary, CC BY-SA 4.0) уже всередині, більше нічого не треба. Власний `dict.sqlite` в Application Support (на Windows: `%LOCALAPPDATA%\Sokiable`) має перевагу над вбудованим. Exe для Windows несе словник у собі й під час першого запуску розпаковує його в `%LOCALAPPDATA%\Sokiable\bundled` (кілька секунд, близько 450 МБ). Вони **не підписані платним сертифікатом і не нотаризовані**: проєкт безкоштовний опенсорс і не має бюджету на програми Apple чи Microsoft. Тому система попередить під час першого запуску. Перевір файл:

```bash
gh attestation verify Sokiable-macos.dmg --repo vladsnif/sokiable
shasum -a 256 -c SHA256SUMS --ignore-missing
```

- **macOS через Термінал (без попередження):** файли, скачані через `curl`, не позначаються як завантажені з інтернету, тож Gatekeeper не зупиняє застосунок. Команда встановлює або оновлює Sokiable в Applications і запускає його:

  ```bash
  curl -fL -o /tmp/Sokiable.zip https://github.com/vladsnif/sokiable/releases/latest/download/Sokiable-macos.zip \
    && (pkill -x Sokiable || true) && rm -rf /Applications/Sokiable.app \
    && ditto -xk /tmp/Sokiable.zip /Applications && rm /tmp/Sokiable.zip \
    && open /Applications/Sokiable.app
  ```

- **macOS через DMG:** відкрий DMG, перетягни Sokiable в Applications, спробуй запустити, потім Системні параметри → Приватність і безпека → **Відкрити все одно**.
- **Windows:** запусти `Sokiable-windows-x64.exe`, у SmartScreen натисни **Докладніше → Виконати в будь-якому разі**.

Не вимикай Gatekeeper чи SmartScreen загалом. Підпис офіційної збірки macOS: `codesign -dvv ~/Applications/Sokiable.app` має показати `Authority=Sokiable Self-Signed`.

Відбиток SHA-256 сертифіката офіційних збірок: `DE:EA:75:CA:44:AB:8D:FB:BF:03:EC:5A:9D:57:D3:1F:8B:A6:05:1B:CB:E8:7E:02:07:42:7F:EB:00:A6:08:CA`.

## Як користуватися

| Дія | Що відбувається |
|---|---|
| ⌃⌥T | перекласти виділене (через Accessibility, запасний шлях ⌘C з відновленням буфера) |
| ⌃⌥O | виділити область екрана (системний ⌃⇧⌘4, тому дозвіл на запис екрана не потрібен) → OCR (Vision) → той самий розбір |
| ⌃⌥R | повторити збережені слова картками: пробіл показує відповідь, 1–4 оцінка (Again / Hard / Good / Easy), наступний показ Sokiable планує сам |
| ПКМ → Services → «Sokiable: Translate» | те саме з контекстного меню; шорткат можна призначити в Keyboard → Shortcuts → Services |
| ПКМ на картинці / файлі → Services → «Sokiable: Translate Text in Image» | OCR зображення |
| у панелі ⌘R / ⌘D / ⌘E / Esc | озвучити / зберегти слово / пояснити через вибраного агента / закрити |
| клік по слову в розборі | озвучити це слово повільно |

- 1 слово або ідіома → картка: значення, переклади до кожного значення, IPA, приклади.
- Речення → переклад Apple Translation + лексеми з лемами (`caused → cause`, ★ `turned out → turn out`).
- Збережені слова лежать у `user.sqlite` разом із реченням, звідки їх взято, і програмою-джерелом. Експорт у CSV є в меню. Повторювати їх можна прямо в Sokiable: ⌃⌥R або меню → Review Words.

## Перевірка без UI

```bash
~/Applications/Sokiable.app/Contents/MacOS/Sokiable --lookup "She gave up smoking."
~/Applications/Sokiable.app/Contents/MacOS/Sokiable --snapshot out.png "colourful"
~/Applications/Sokiable.app/Contents/MacOS/Sokiable --explain copilot "ran into"   # claude | codex | copilot
```

## Windows (попередня версія)

Порт для Windows лежить у [`windows/`](windows): той самий словник, розбір, збережені слова й картки, у вигляді застосунку в треї (C#/.NET 10, WPF). Ще не перевірений на справжньому залізі.

Гарячі клавіші: Ctrl+Alt+T (виділення), Ctrl+Alt+O (ділянка екрана через Win+Shift+S), Ctrl+Alt+R (картки). У панелі: Ctrl+R / Ctrl+E / Ctrl+D.

Завантаж [`Sokiable-windows-x64.exe`](https://github.com/vladsnif/sokiable/releases/latest/download/Sokiable-windows-x64.exe) з останнього релізу: один файл, словник усередині. Власний словник клади в `%LOCALAPPDATA%\Sokiable\dict.sqlite` (зібрати: `scripts\fetch-dict.ps1`, потрібен Python 3), він має перевагу над вбудованим.

## Файли

- `app/Sources/Sokiable/Dictionary.swift`: пошук і розбір (NLTagger + SQLite)
- `app/Sources/Sokiable/Input.swift`: хоткеї, читання виділення, Services, OCR
- `app/Sources/Sokiable/Panel.swift`: плаваюча панель (SwiftUI) і переклад
- `app/Sources/Sokiable/Services.swift`: особистий словник і агенти (`claude -p`, `codex exec`, `copilot`), усі без інструментів, без MCP-серверів і без користувацького конфігу (див. [SECURITY.md](SECURITY.md))
- `app/Sources/Sokiable/Speech.swift`: озвучення найкращим встановленим англійським голосом

Найкращі голоси (Premium/Enhanced) можна докачати в System Settings → Accessibility → Spoken Content → System voice → Manage Voices.

Код: MIT ([LICENSE](LICENSE)). Дані словника: Wiktionary через kaikki.org, ліцензія CC BY-SA 4.0 ([DATA_LICENSE.md](DATA_LICENSE.md)). У репозиторії їх немає: релізи містять копію, зібрану в CI, а `scripts/fetch-dict.*` збирає власну.
