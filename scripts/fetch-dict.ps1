# Windows: downloads the English Wiktionary extract (~530 MB), builds the dictionary (~450 MB)
# and installs it where Sokiable looks: %LOCALAPPDATA%\Sokiable\dict.sqlite. Needs Python 3.
# Data: Wiktionary via kaikki.org, CC BY-SA 4.0 (see DATA_LICENSE.md).
$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $PSScriptRoot
$Url = "https://kaikki.org/dictionary/English/kaikki.org-dictionary-English.jsonl.gz"
$Raw = Join-Path $Root "data\raw\en.jsonl.gz"
$Dict = Join-Path $Root "data\dict.sqlite"
$Target = Join-Path $env:LOCALAPPDATA "Sokiable"

New-Item -ItemType Directory -Force (Split-Path $Raw) | Out-Null
if (-not (Test-Path $Raw)) {
    Write-Host "Downloading $Url"
    Invoke-WebRequest -Uri $Url -OutFile "$Raw.part"
    Move-Item "$Raw.part" $Raw
}
$python = (Get-Command python -ErrorAction SilentlyContinue) ?? (Get-Command py -ErrorAction SilentlyContinue)
if (-not $python) { throw "Python 3 is needed: https://www.python.org/downloads/" }
& $python.Source -I (Join-Path $Root "importer\build_dict.py") $Raw $Dict
New-Item -ItemType Directory -Force $Target | Out-Null
Copy-Item $Dict (Join-Path $Target "dict.sqlite") -Force
Write-Host "Installed $(Join-Path $Target 'dict.sqlite')"
