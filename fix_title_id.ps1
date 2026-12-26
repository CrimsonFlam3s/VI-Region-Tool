<#
 fix_title_id.ps1 - change the PPSA title ID inside decrypted PS5 save folders.
 Works on stock Windows 11 PowerShell. No Python needed.

 Edits (same-length swap, nothing else is touched):
   * chives.json         -> the "title_id" value
   * sce_sys\param.sfo   -> any text field containing a PPSAxxxxx ID

 Run (from PowerShell):
   powershell -ExecutionPolicy Bypass -File .\fix_title_id.ps1
   powershell -ExecutionPolicy Bypass -File .\fix_title_id.ps1 -Path "C:\path\to\folder"

 With no -Path it uses the folder the script is in. That can be one save folder
 or a folder that holds many save folders.
#>
param([string]$Path = $(if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }))

$ErrorActionPreference = 'Stop'
$Latin1 = [Text.Encoding]::GetEncoding(28591)   # 1 byte <-> 1 char, keeps bytes intact

$Known = @(
    @{ Id = 'PPSA01547'; Note = 'ID seen on the stock-console saves; EP1004 store pages (CA, GB, RO, CZ, TH...)' },
    @{ Id = 'PPSA38500'; Note = 'ID on the NZ / AU store pages; the jailbroken PS5 game' },
    @{ Id = 'PPSA29660'; Note = 'reported in the March 2026 database leak; region not confirmed' }
)

function Select-TitleId {
    Write-Host ''
    Write-Host 'Which title ID should the saves have?'
    for ($i = 0; $i -lt $Known.Count; $i++) {
        Write-Host ("  {0}) {1}  - {2}" -f ($i + 1), $Known[$i].Id, $Known[$i].Note)
    }
    Write-Host ("  {0}) type your own" -f ($Known.Count + 1))
    while ($true) {
        $raw = (Read-Host 'Choice').Trim()
        $n = 0
        if ([int]::TryParse($raw, [ref]$n)) {
            if ($n -ge 1 -and $n -le $Known.Count) { return $Known[$n - 1].Id }
            if ($n -eq $Known.Count + 1) { $raw = (Read-Host 'Type the ID (like PPSA12345)').Trim() }
        }
        $raw = $raw.ToUpper()
        if ($raw -match '^PPSA\d{5}$') { return $raw }
        Write-Host 'Not valid. Pick a number from the list, or an ID like PPSA12345.'
    }
}

function Get-SfoEntries([byte[]]$d) {
    if ($d.Length -lt 20 -or $d[0] -ne 0 -or $d[1] -ne 0x50 -or $d[2] -ne 0x53 -or $d[3] -ne 0x46) {
        throw 'not a PSF/SFO file (missing PSF header)'
    }
    $keyTable  = [BitConverter]::ToUInt32($d, 8)
    $dataTable = [BitConverter]::ToUInt32($d, 12)
    $count     = [BitConverter]::ToUInt32($d, 16)
    for ($i = 0; $i -lt $count; $i++) {
        $b    = 20 + $i * 16
        $kOff = [BitConverter]::ToUInt16($d, $b)
        $fmt  = [BitConverter]::ToUInt16($d, $b + 2)
        $len  = [BitConverter]::ToUInt32($d, $b + 4)
        $dOff = [BitConverter]::ToUInt32($d, $b + 12)
        $ks = $keyTable + $kOff
        $ke = $ks
        while ($d[$ke] -ne 0) { $ke++ }
        [pscustomobject]@{
            Key    = $Latin1.GetString($d, $ks, $ke - $ks)
            Fmt    = $fmt
            Start  = [int]($dataTable + $dOff)
            Length = [int]$len
        }
    }
}

function Test-TextFmt($fmt) { return ($fmt -eq 0x0004 -or $fmt -eq 0x0204) }

function Get-SfoIds([string]$file) {
    $d = [IO.File]::ReadAllBytes($file)
    $found = @()
    foreach ($e in @(Get-SfoEntries $d)) {
        if (-not (Test-TextFmt $e.Fmt)) { continue }
        $s = $Latin1.GetString($d, $e.Start, $e.Length)
        foreach ($m in [regex]::Matches($s, 'PPSA\d{5}')) { $found += ("{0}={1}" -f $e.Key, $m.Value) }
    }
    return $found
}

function Update-Sfo([string]$file, [string]$newId) {
    $d = [IO.File]::ReadAllBytes($file)
    $changed = 0
    foreach ($e in @(Get-SfoEntries $d)) {
        if (-not (Test-TextFmt $e.Fmt)) { continue }
        $s  = $Latin1.GetString($d, $e.Start, $e.Length)
        $s2 = [regex]::Replace($s, 'PPSA\d{5}', $newId)      # same length, safe in place
        if ($s2 -ne $s) {
            $bytes = $Latin1.GetBytes($s2)
            [Array]::Copy($bytes, 0, $d, $e.Start, $e.Length)
            $changed++
        }
    }
    if ($changed -gt 0) { [IO.File]::WriteAllBytes($file, $d) }
    return $changed
}

$jsonPattern = '("title_id"\s*:\s*")(PPSA\d{5})(")'

function Get-JsonIds([string]$file) {
    $s = $Latin1.GetString([IO.File]::ReadAllBytes($file))
    return @([regex]::Matches($s, $jsonPattern, 'IgnoreCase') | ForEach-Object { $_.Groups[2].Value })
}

function Update-Json([string]$file, [string]$newId) {
    $s = $Latin1.GetString([IO.File]::ReadAllBytes($file))
    $n = [regex]::Matches($s, $jsonPattern, 'IgnoreCase').Count
    if ($n -gt 0) {
        $s2 = [regex]::Replace($s, $jsonPattern, ('${1}' + $newId + '${3}'), 'IgnoreCase')
        if ($s2 -ne $s) { [IO.File]::WriteAllBytes($file, $Latin1.GetBytes($s2)) }
    }
    return $n
}

# ---------- main ----------
try {
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) { throw "Not a folder: $Path" }
    $root = (Resolve-Path -LiteralPath $Path).Path

    if (Test-Path -LiteralPath (Join-Path $root 'sce_sys\param.sfo')) {
        $saves = @(Get-Item -LiteralPath $root)
    } else {
        $saves = @(Get-ChildItem -LiteralPath $root -Directory |
            Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'sce_sys\param.sfo') } |
            Sort-Object Name)
    }
    if ($saves.Count -eq 0) { throw "No save folders (with sce_sys\param.sfo) found in $root" }

    Write-Host ("Found {0} save folder(s) in {1}" -f $saves.Count, $root)
    Write-Host ''
    foreach ($s in $saves) {
        $js = Join-Path $s.FullName 'chives.json'
        if (Test-Path -LiteralPath $js) { $jsIds = (Get-JsonIds $js) -join ', ' } else { $jsIds = '(no chives.json)' }
        try { $sfoIds = (Get-SfoIds (Join-Path $s.FullName 'sce_sys\param.sfo')) -join ', ' }
        catch { $sfoIds = "UNREADABLE: $($_.Exception.Message)" }
        if (-not $sfoIds) { $sfoIds = 'no ID found' }
        Write-Host ("  {0}" -f $s.Name)
        Write-Host ("      chives.json: {0}" -f $jsIds)
        Write-Host ("      param.sfo:   {0}" -f $sfoIds)
    }

    $newId = Select-TitleId
    Write-Host ''
    Write-Host "Will set every title ID above to $newId."
    if ((Read-Host 'Make a backup and apply? (y/n)').Trim().ToLower() -ne 'y') {
        Write-Host 'Cancelled. Nothing changed.'
        return
    }

    $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
    $parent = Split-Path -Parent $root
    $leaf = Split-Path -Leaf $root
    $backupRoot = Join-Path $parent ("_backup_{0}_{1}" -f $leaf, $stamp)
    New-Item -ItemType Directory -Path $backupRoot | Out-Null
    foreach ($s in $saves) { Copy-Item -LiteralPath $s.FullName -Destination (Join-Path $backupRoot $s.Name) -Recurse }
    Write-Host "Backup saved to: $backupRoot"
    Write-Host ''

    foreach ($s in $saves) {
        $js = Join-Path $s.FullName 'chives.json'
        $nJs = 0
        if (Test-Path -LiteralPath $js) { $nJs = Update-Json $js $newId }
        $nSfo = 0
        try { $nSfo = Update-Sfo (Join-Path $s.FullName 'sce_sys\param.sfo') $newId }
        catch { Write-Host ("  {0}: param.sfo problem: {1}" -f $s.Name, $_.Exception.Message) }
        Write-Host ("  {0}: chives.json fields changed={1}, param.sfo fields changed={2}" -f $s.Name, $nJs, $nSfo)
    }
    Write-Host ''
    Write-Host 'Done. If anything looks wrong, restore from the backup folder above.'
} catch {
    Write-Host ''
    Write-Host ('ERROR: ' + $_.Exception.Message) -ForegroundColor Red
} finally {
    Write-Host ''
    Read-Host 'Press Enter to close this window' | Out-Null
}
