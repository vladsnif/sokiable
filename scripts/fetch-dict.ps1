# Windows: downloads the English Wiktionary extract (~530 MB), builds the dictionary (~450 MB)
# and installs it where Sokiable looks: %LOCALAPPDATA%\Sokiable\dict.sqlite. Needs Python 3.
# Data: Wiktionary via kaikki.org, CC BY-SA 4.0 (see DATA_LICENSE.md).
$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $PSScriptRoot
# The dump changes whenever kaikki.org republishes it, so a checksum cannot be pinned in the repo. Instead:
# https only, a valid gzip of a plausible size, the SHA-256 printed and stored in the database (meta table),
# and SOKIABLE_DICT_SHA256=<hex> makes the script refuse a file with a different hash.
# Overrides: SOKIABLE_DICT_URL (https only), SOKIABLE_DICT_MIN_BYTES / SOKIABLE_DICT_MAX_BYTES (mainly for tests).
$Url = if ($env:SOKIABLE_DICT_URL) { $env:SOKIABLE_DICT_URL } else { "https://kaikki.org/dictionary/English/kaikki.org-dictionary-English.jsonl.gz" }
$MinBytes = if ($env:SOKIABLE_DICT_MIN_BYTES) { [int64]$env:SOKIABLE_DICT_MIN_BYTES } else { 300000000 }  # dump is ~530 MB
$MaxBytes = if ($env:SOKIABLE_DICT_MAX_BYTES) { [int64]$env:SOKIABLE_DICT_MAX_BYTES } else { 3000000000 }
if (-not $Url.StartsWith("https://")) { throw "SOKIABLE_DICT_URL must start with https://" }
$Raw = Join-Path $Root "data\raw\en.jsonl.gz"
$Dict = Join-Path $Root "data\dict.sqlite"
$Target = Join-Path $env:LOCALAPPDATA "Sokiable"

# Checks size, gzip integrity and the optional pinned hash. Returns the SHA-256 (lowercase hex).
function Test-Dump([string]$Path) {
    $size = (Get-Item $Path).Length
    if ($size -lt $MinBytes -or $size -gt $MaxBytes) {
        throw "$Path is $size bytes, expected between $MinBytes and $MaxBytes"
    }
    try {
        $in = [IO.File]::OpenRead($Path)
        try {
            $gz = [IO.Compression.GZipStream]::new($in, [IO.Compression.CompressionMode]::Decompress)
            $gz.CopyTo([IO.Stream]::Null)
        } finally { $in.Dispose() }
    } catch { throw "$Path is not a valid gzip file" }
    $sum = (Get-FileHash -Algorithm SHA256 $Path).Hash.ToLowerInvariant()
    if ($env:SOKIABLE_DICT_SHA256 -and $env:SOKIABLE_DICT_SHA256.ToLowerInvariant() -ne $sum) {
        throw "SHA-256 mismatch: got $sum, expected $($env:SOKIABLE_DICT_SHA256.ToLowerInvariant())"
    }
    return $sum
}

New-Item -ItemType Directory -Force (Split-Path $Raw) | Out-Null
if (-not (Test-Path $Raw)) {
    Write-Host "Downloading $Url"
    Remove-Item "$Raw.part" -ErrorAction SilentlyContinue
    # Invoke-WebRequest follows redirects; refuse any that leave https.
    $resp = Invoke-WebRequest -Uri $Url -OutFile "$Raw.part" -PassThru -MaximumRedirection 5
    if ($resp.BaseResponse.RequestMessage.RequestUri.Scheme -ne "https") {
        Remove-Item "$Raw.part" -ErrorAction SilentlyContinue
        throw "The download was redirected away from https"
    }
    try { $Sum = Test-Dump "$Raw.part" } catch { Remove-Item "$Raw.part" -ErrorAction SilentlyContinue; throw }
    Move-Item "$Raw.part" $Raw
} else {
    $Sum = Test-Dump $Raw
}
Write-Host "SHA-256 of the dump: $Sum"
$python = (Get-Command python -ErrorAction SilentlyContinue) ?? (Get-Command py -ErrorAction SilentlyContinue)
if (-not $python) { throw "Python 3 is needed: https://www.python.org/downloads/" }
& $python.Source -I (Join-Path $Root "importer\build_dict.py") $Raw $Dict --source-sha256 $Sum
New-Item -ItemType Directory -Force $Target | Out-Null
Copy-Item $Dict (Join-Path $Target "dict.sqlite") -Force
Write-Host "Installed $(Join-Path $Target 'dict.sqlite')"
