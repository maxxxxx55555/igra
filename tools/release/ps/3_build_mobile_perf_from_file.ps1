<#
Turns the result the phone sent back (a file or copied text, no cable) into mobile.json and checks it together with desktop.json.
  .\3_build_mobile_perf_from_file.ps1                      takes TLS_mobile_perf.log, mobile.log or mobile.txt from the output folder
  .\3_build_mobile_perf_from_file.ps1 -InputFile <path>
  .\3_build_mobile_perf_from_file.ps1 -FromClipboard       takes the "[block11] ..." message copied on this PC
#>
param(
    [string]$InputFile = '',
    [switch]$FromClipboard,
    [string]$Repo = '',
    [string]$Out = "$env:USERPROFILE\Desktop\TLS_v2_release_out"
)
$ErrorActionPreference = 'Stop'

function Find-Tool([string]$Name, [string[]]$Also = @()) {
    $hit = Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($hit) { return $hit.Source }
    foreach ($pattern in $Also) {
        $file = Get-Item -Path $pattern -ErrorAction SilentlyContinue | Sort-Object FullName -Descending | Select-Object -First 1
        if ($file) { return $file.FullName }
    }
    throw "$Name was not found. Install it or add it to PATH."
}
function Invoke-Native([string]$Exe, [string[]]$Arguments) {
    & $Exe @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$(Split-Path -Leaf $Exe) $($Arguments -join ' ') ended with $LASTEXITCODE" }
}

if ($FromClipboard) {
    if ($InputFile) { throw 'Use either -InputFile or -FromClipboard.' }
    $text = Get-Clipboard -Raw
    if (-not $text) { throw 'The clipboard holds no text. Copy the "[block11] ..." message first.' }
} else {
    if (-not $InputFile) {
        $InputFile = 'TLS_mobile_perf.log', 'mobile.log', 'mobile.txt' | ForEach-Object { Join-Path $Out $_ } |
            Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
        if (-not $InputFile) { throw "Put TLS_mobile_perf.log into $Out, or copy the message and use -FromClipboard." }
    }
    Write-Host "Reading $InputFile"
    $text = [IO.File]::ReadAllText((Resolve-Path -LiteralPath $InputFile).ProviderPath)
}
if (-not $text.Contains('[block11] {')) { throw 'There is no "[block11] {...}" result in this text. Run the speed test again and send its whole text.' }

$git = Find-Tool 'git' @("$env:ProgramFiles\Git\cmd\git.exe", "$env:LOCALAPPDATA\Programs\Git\cmd\git.exe")
$python = Find-Tool 'python' @("$env:ProgramFiles\Python3*\python.exe", "$env:LOCALAPPDATA\Programs\Python\Python3*\python.exe")
if (-not $Repo) {
    foreach ($place in (Join-Path $PSScriptRoot '..\..\..'), "$env:USERPROFILE\Desktop\TLS_c48_release") {
        if (Test-Path -LiteralPath (Join-Path $place 'project.godot')) { $Repo = (Resolve-Path -LiteralPath $place).Path; break }
    }
    if (-not $Repo) { throw 'Release folder not found. Pass -Repo <path>.' }
}
Set-Location -LiteralPath $Repo
$head = Invoke-Native $git @('rev-parse', 'HEAD')
$log = Join-Path $Out 'mobile.log'
$mobile = Join-Path $Out 'mobile.json'
$desktop = Join-Path $Out 'desktop.json'
[IO.File]::WriteAllText($log, $text)  # UTF-8 without a byte order mark
Remove-Item -LiteralPath $mobile -ErrorAction SilentlyContinue
Invoke-Native $python @('scripts/ci/perf_gate.py', '--capture', $log, '--commit', $head, '--out', $mobile)

$report = [IO.File]::ReadAllText($mobile) | ConvertFrom-Json
if ($report.profile -ne 'mobile' -or $report.gpu -notmatch 'adreno|mali|powervr|xclipse|immortalis|maleoon') {
    Remove-Item -LiteralPath $mobile
    throw "This was not measured on the graphics chip of a phone: $($report.os), $($report.gpu)"
}
if (-not $report.source_commit -or $report.source_commit.ToLower() -ne $head.ToLower()) {
    Remove-Item -LiteralPath $mobile
    throw "Embedded source_commit '$($report.source_commit)' does not match HEAD '$head'. Rebuild and capture on the matching Bench APK."
}
if (-not (Test-Path -LiteralPath $desktop)) { throw "$desktop is missing. Run 2_capture_desktop_perf.ps1 first." }
Invoke-Native $python @('scripts/ci/perf_gate.py', '--desktop', $desktop, '--mobile', $mobile, '--commit', $head)
Write-Host "Phone: $($report.device_model) $($report.gpu)"
Write-Host "Ready for 4_dispatch_play_aab.ps1: $mobile"
