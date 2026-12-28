<#
Measures the real frame rate on this PC's graphics chip and writes desktop.json for HEAD. A window opens twice, for about a minute each:
the first run only fills the empty shader cache, as the first start of the game does, and its numbers are shown but not used.
Keep the charger in and leave the window alone while it runs.
#>
param(
    [string]$Repo = '',
    [string]$Out = "$env:USERPROFILE\Desktop\TLS_v2_release_out",
    [int]$TimeoutSec = 180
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

$git = Find-Tool 'git' @("$env:ProgramFiles\Git\cmd\git.exe", "$env:LOCALAPPDATA\Programs\Git\cmd\git.exe")
$python = Find-Tool 'python' @("$env:ProgramFiles\Python3*\python.exe", "$env:LOCALAPPDATA\Programs\Python\Python3*\python.exe")
$godot = Find-Tool 'godot' @("$env:USERPROFILE\Desktop\TLS_Build\godot_extracted\Godot*console.exe", "$env:USERPROFILE\Downloads\Godot_v4.7*.exe")
if (-not $Repo) {
    foreach ($place in (Join-Path $PSScriptRoot '..\..\..'), "$env:USERPROFILE\Desktop\TLS_c48_release") {
        if (Test-Path -LiteralPath (Join-Path $place 'project.godot')) { $Repo = (Resolve-Path -LiteralPath $place).Path; break }
    }
    if (-not $Repo) { throw 'Release folder not found. Pass -Repo <path>.' }
}
Set-Location -LiteralPath $Repo

if (Invoke-Native $git @('status', '--porcelain')) { throw 'The tree has uncommitted changes, so the numbers would belong to no commit.' }
$head = Invoke-Native $git @('rev-parse', 'HEAD')
if (Get-Process -Name 'godot*' -ErrorAction SilentlyContinue) { throw 'Another Godot is running. Close it first: it would share the graphics chip.' }
Add-Type -AssemblyName System.Windows.Forms
if ([System.Windows.Forms.SystemInformation]::PowerStatus.PowerLineStatus -eq 'Offline') {
    Write-Warning 'This PC runs on its battery, which slows the graphics chip down.'
}

$null = New-Item -ItemType Directory -Force -Path $Out
$log = Join-Path $Out 'desktop.log'
$errors = Join-Path $Out 'desktop.err.log'
$json = Join-Path $Out 'desktop.json'
Remove-Item -LiteralPath $log, $errors, $json -ErrorAction SilentlyContinue

# An empty profile of its own, so the owner's saves are never touched.
$userData = Join-Path ([IO.Path]::GetTempPath()) "tls-perf-$PID"
$null = New-Item -ItemType Directory -Force -Path $userData
$before = $env:APPDATA
$env:APPDATA = $userData
$env:TLS_BUILD_SHA = $head.Trim().ToLower()
try {
    foreach ($pass in 'Warm-up', 'Measurement') {
        $run = Start-Process -FilePath $godot -PassThru -WorkingDirectory $Repo -RedirectStandardOutput $log -RedirectStandardError $errors -ArgumentList @(
            '--path', '.', '--windowed', '--rendering-method', 'gl_compatibility', '--resolution', '1600x720', 'res://scripts/ci/tools/perf_capture.tscn')
        $null = $run.Handle  # Windows PowerShell only knows the exit code of a process whose handle was read.
        if (-not $run.WaitForExit($TimeoutSec * 1000)) {
            & "$env:SystemRoot\System32\taskkill.exe" /F /T /PID $run.Id
            throw "The measurement did not end within $TimeoutSec seconds."
        }
        $run.WaitForExit()
        if ($run.ExitCode -ne 0) { throw "$pass ended with $($run.ExitCode). See $log and $errors" }
        if ($pass -eq 'Warm-up') {
            $first = [regex]::Match([IO.File]::ReadAllText($log), '\[block11\] (\{.*\})').Groups[1].Value | ConvertFrom-Json
            foreach ($district in 'suburbs', 'power_station') {
                Write-Host ("Warm-up, empty shader cache: {0} {1:N1} FPS, p95 {2:N1} ms" -f $district, $first.districts.$district.fps, $first.districts.$district.p95_ms)
            }
        }
    }
} finally {
    $env:APPDATA = $before
    Remove-Item -LiteralPath $userData -Recurse -Force -ErrorAction SilentlyContinue
}
# The engine writes its errors to the second stream: the gate has to see them too.
$text = [IO.File]::ReadAllText($log) + [IO.File]::ReadAllText($errors)
[IO.File]::WriteAllText($log, $text)
Remove-Item -LiteralPath $errors

Invoke-Native $python @('scripts/ci/perf_gate.py', '--capture', $log, '--commit', $head, '--out', $json)
$report = [IO.File]::ReadAllText($json) | ConvertFrom-Json
Write-Host "GPU: $($report.gpu)   commit: $($report.commit)   resolution: $($report.resolution -join 'x')"
$over = @()
$rows = foreach ($district in 'suburbs', 'power_station') {
    $m = $report.districts.$district
    if ($m.fps -lt 60) { $over += "$district fps $($m.fps) < 60" }
    foreach ($limit in @(('p95_ms', 20), ('draw_calls', 250), ('lights', 8), ('vram_mb', 512), ('voices', 48))) {
        if ($m.($limit[0]) -gt $limit[1]) { $over += "$district $($limit[0]) $($m.($limit[0])) > $($limit[1])" }
    }
    [pscustomobject]@{
        District = $district; FPS = [math]::Round($m.fps, 1); 'p95 ms' = [math]::Round($m.p95_ms, 1); Draws = $m.draw_calls
        Lights = $m.lights; 'VRAM MB' = [math]::Round($m.vram_mb, 1); Voices = $m.voices
    }
}
$rows | Format-Table -AutoSize | Out-String | Write-Host
if ($over.Count -gt 0) { throw "Over the desktop budget: $($over -join '; ')" }
Write-Host "Desktop budgets passed: $json"
