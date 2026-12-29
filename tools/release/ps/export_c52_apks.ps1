<#
Clean, tracked end-to-end Android APK export with immutable build provenance (G8-P1-02).
Copies frozen HEAD into a disposable staging directory outside the git repo, stamps
data/build_provenance.json with the exact 40-hex HEAD SHA, regenerates and checks
data/integrity_manifest.json inside the staging copy, prepares the rewarded/billing
Gradle template, and exports both test-ad APKs:
  1. TLS_v2.0.0_ANDROID_FINAL.apk
  2. TLS_v2.0.0_MOBILE_BENCH_ONLY.apk (package com.maxsimkasky.laststreetlight.bench)
#>
param(
    [string]$Repo = '',
    [string]$Out = "$env:USERPROFILE\Desktop\TLS_v2_release_out",
    [int]$TimeoutSec = 360
)
$ErrorActionPreference = 'Stop'

function Find-Tool([string]$Name, [string[]]$Also = @()) {
    $hit = Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($hit) { return $hit.Source }
    foreach ($pattern in $Also) {
        $file = Get-Item -Path $pattern -ErrorAction SilentlyContinue | Sort-Object FullName -Descending | Select-Object -First 1
        if ($file) { return $file.FullName }
    }
    throw "$Name was not found."
}

function Invoke-Native([string]$Exe, [string[]]$Arguments) {
    $out = & $Exe @Arguments 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "$(Split-Path -Leaf $Exe) failed ($LASTEXITCODE):`n$($out -join "`n")"
    }
    return ($out -join "`n").Trim()
}

$git = Find-Tool 'git' @("$env:ProgramFiles\Git\cmd\git.exe")
$python = Find-Tool 'python' @("$env:ProgramFiles\Python3*\python.exe", "$env:LOCALAPPDATA\Programs\Python\Python3*\python.exe")
$godot = Find-Tool 'godot' @("$env:USERPROFILE\Desktop\TLS_Build\godot_extracted\Godot*console.exe")
$apksigner = Find-Tool 'apksigner' @(
    "$env:ANDROID_HOME\build-tools\*\apksigner.bat",
    "C:\Android\Sdk\build-tools\*\apksigner.bat",
    "$env:LOCALAPPDATA\Android\Sdk\build-tools\*\apksigner.bat",
    "$env:ProgramFiles\Android\Android Studio\*\build-tools\*\apksigner.bat"
)
$aapt = Find-Tool 'aapt2' @(
    "$env:ANDROID_HOME\build-tools\*\aapt2.exe",
    "C:\Android\Sdk\build-tools\*\aapt2.exe",
    "$env:LOCALAPPDATA\Android\Sdk\build-tools\*\aapt2.exe"
)

if (-not $Repo) {
    $Repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path
}
Set-Location -LiteralPath $Repo

$dirty = & $git status --porcelain
if ($dirty) {
    throw "Refusing to export APKs from a dirty working tree.`n$($dirty -join "`n")"
}
$head = (Invoke-Native $git @('rev-parse', 'HEAD')).ToLower()
if ($head -notmatch '^[0-9a-f]{40}$') {
    throw "Invalid HEAD SHA: $head"
}
$templateZip = Join-Path $env:APPDATA 'Godot\export_templates\4.7.stable\android_source.zip'
if (-not (Test-Path -LiteralPath $templateZip)) {
    throw "Godot 4.7.stable android_source.zip missing at $templateZip"
}

$null = New-Item -ItemType Directory -Force -Path $Out
$stage = Join-Path $Out "_staging_apk_$($head.Substring(0, 8))"
if (Test-Path -LiteralPath $stage) {
    Remove-Item -LiteralPath $stage -Recurse -Force
}

Write-Host "[G8-P1-02] Cloning frozen $head into disposable staging dir $stage"
Invoke-Native $git @('clone', '--local', '--no-hardlinks', $Repo, $stage) | Out-Null
Invoke-Native $git @('-C', $stage, 'checkout', '--detach', $head) | Out-Null

# Reuse pre-imported .godot cache if present so Gradle export starts cleanly & quickly
$srcCache = Join-Path $Repo '.godot'
$dstCache = Join-Path $stage '.godot'
if (Test-Path -LiteralPath $srcCache) {
    robocopy $srcCache $dstCache /MIR /NFL /NDL /NJH /NJS /NC /NS | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "robocopy .godot failed with $LASTEXITCODE" }
}

# Stamp exact frozen HEAD SHA into staged data/build_provenance.json (never tracked repo)
$prov = [ordered]@{
    schema = 1
    source_commit = $head
    note = 'Immutable frozen build provenance stamped at APK export time.'
}
$provPath = Join-Path $stage 'data\build_provenance.json'
$provJson = ($prov | ConvertTo-Json -Depth 4) + "`n"
[IO.File]::WriteAllText($provPath, $provJson, (New-Object Text.UTF8Encoding($false)))
$stampedOut = Join-Path $Out 'build_provenance_stamped.json'
[IO.File]::WriteAllText($stampedOut, $provJson, (New-Object Text.UTF8Encoding($false)))

# Regenerate & verify integrity_manifest.json inside staging copy
Set-Location -LiteralPath $stage
$adsCfg = [IO.File]::ReadAllText((Join-Path $stage 'data\config\ads_config.json')) | ConvertFrom-Json
if ($adsCfg.test_mode -ne $true) {
    throw 'Safety stop: test APK exporter requires data/config/ads_config.json test_mode=true.'
}
Invoke-Native $python @('tools/gen_integrity_manifest.py') | Out-Null
Invoke-Native $python @('tools/gen_integrity_manifest.py', '--check') | Out-Null
Invoke-Native $python @('tools/release/prepare_rewarded_android.py', $templateZip) | Out-Null

function Export-Apk([string]$TargetPath, [string]$Label) {
    Remove-Item -LiteralPath $TargetPath -ErrorAction SilentlyContinue
    Write-Host "[EXPORT] $Label -> $TargetPath"
    $logFile = Join-Path $Out "$Label.export.log"
    $errFile = Join-Path $Out "$Label.export.err.log"
    $proc = Start-Process -FilePath $godot -PassThru -WorkingDirectory $stage -RedirectStandardOutput $logFile -RedirectStandardError $errFile -ArgumentList @(
        '--headless', '--path', $stage, '--export-release', 'Release APK', $TargetPath
    )
    $null = $proc.Handle
    if (-not $proc.WaitForExit($TimeoutSec * 1000)) {
        & "$env:SystemRoot\System32\taskkill.exe" /F /T /PID $proc.Id | Out-Null
        throw "$Label timed out after $TimeoutSec seconds."
    }
    $proc.WaitForExit()
    if ($proc.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $TargetPath)) {
        throw "$Label failed (exit=$($proc.ExitCode)). See $logFile and $errFile"
    }
    Invoke-Native $apksigner @('verify', '--verbose', $TargetPath) | Out-Null
    Invoke-Native $python @('tools/release/check_16kb_alignment.py', $TargetPath) | Out-Null
    $perms = Invoke-Native $aapt @('dump', 'permissions', $TargetPath)
    if ($perms -match 'com\.google\.android\.gms\.permission\.AD_ID') {
        throw "$Label unexpectedly declares AD_ID permission!"
    }
    $sha = (Get-FileHash -Algorithm SHA256 -LiteralPath $TargetPath).Hash.ToLower()
    $bytes = (Get-Item -LiteralPath $TargetPath).Length
    Write-Host "[OK] $Label bytes=$bytes sha256=$sha apksigner=PASS 16KB=PASS NO_AD_ID=PASS"
}

$gameApk = Join-Path $Out 'TLS_v2.0.0_ANDROID_FINAL.apk'
$benchApk = Join-Path $Out 'TLS_v2.0.0_MOBILE_BENCH_ONLY.apk'
Export-Apk -TargetPath $gameApk -Label 'ANDROID_FINAL'

# Configure disposable Bench APK copy (side-by-side package, perf_capture main scene, keep scripts/ci)
$pgPath = Join-Path $stage 'project.godot'
$pgText = [IO.File]::ReadAllText($pgPath)
$pgText = [regex]::Replace($pgText, '(?m)^run/main_scene=.*$', 'run/main_scene="res://scripts/ci/tools/perf_capture.tscn"')
$pgText = [regex]::Replace($pgText, '(?m)^config/name=.*$', 'config/name="TLS Perf Bench"')
[IO.File]::WriteAllText($pgPath, $pgText, (New-Object Text.UTF8Encoding($false)))

$epPath = Join-Path $stage 'export_presets.cfg'
$epText = [IO.File]::ReadAllText($epPath)
$idx = $epText.IndexOf('[preset.3]')
if ($idx -lt 0) { throw 'preset.3 (Release APK) not found in export_presets.cfg' }
$headPart = $epText.Substring(0, $idx)
$p3 = $epText.Substring($idx)
$p3 = $p3 -replace 'scripts/ci/\*,scripts/ci/\*\*,', ''
$p3 = $p3 -replace 'package/unique_name="com\.maxsimkasky\.laststreetlight"', 'package/unique_name="com.maxsimkasky.laststreetlight.bench"'
$p3 = $p3 -replace 'package/name="Last Streetlight"', 'package/name="TLS Perf Bench"'
[IO.File]::WriteAllText($epPath, $headPart + $p3, (New-Object Text.UTF8Encoding($false)))

Export-Apk -TargetPath $benchApk -Label 'MOBILE_BENCH_ONLY'

# A07: Emit durable per-artifact SHA-256 + embedded-stamp receipt required BEFORE remote publish.
$exportReceipt = [ordered]@{
    schema = 1
    source_commit = $head
    artifacts = @{}
}
foreach ($pair in @(@('TLS_v2.0.0_ANDROID_FINAL.apk', $gameApk), @('TLS_v2.0.0_MOBILE_BENCH_ONLY.apk', $benchApk))) {
    $aName = $pair[0]
    $aPath = $pair[1]
    $aSha = (Get-FileHash -Algorithm SHA256 -LiteralPath $aPath).Hash.ToLower()
    $aBytes = (Get-Item -LiteralPath $aPath).Length
    $exportReceipt.artifacts[$aName] = @{
        sha256 = $aSha
        bytes = $aBytes
        embedded_commit = $head
    }
}
$exportReceiptPath = Join-Path $Out 'TLS_EXPORT_RECEIPT.json'
[IO.File]::WriteAllText($exportReceiptPath, ($exportReceipt | ConvertTo-Json -Depth 4) + "`n", (New-Object Text.UTF8Encoding($false)))
Write-Host "[A07] Wrote export receipt -> $exportReceiptPath"

Set-Location -LiteralPath $Repo
Remove-Item -LiteralPath $stage -Recurse -Force
Write-Host "[G8-P1-02] DONE source_commit=$head"
