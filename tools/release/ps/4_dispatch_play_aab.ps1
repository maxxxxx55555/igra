<#
Starts the signed Play AAB build on GitHub, after checking that it can succeed. The release it makes stays a draft.
#>
param(
    [string]$Repo = '',
    [string]$Out = "$env:USERPROFILE\Desktop\TLS_v2_release_out",
    [string]$Slug = 'maxxxxx55555/igra'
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
$gh = Find-Tool 'gh' @("$env:ProgramFiles\GitHub CLI\gh.exe", "$env:LOCALAPPDATA\Programs\GitHub CLI\gh.exe", "$env:USERPROFILE\scoop\shims\gh.exe")
if (-not $Repo) {
    foreach ($place in (Join-Path $PSScriptRoot '..\..\..'), "$env:USERPROFILE\Desktop\TLS_c48_release") {
        if (Test-Path -LiteralPath (Join-Path $place 'project.godot')) { $Repo = (Resolve-Path -LiteralPath $place).Path; break }
    }
    if (-not $Repo) { throw 'Release folder not found. Pass -Repo <path>.' }
}
Set-Location -LiteralPath $Repo

$head = Invoke-Native $git @('rev-parse', 'HEAD')
$refs = @{}
foreach ($line in (Invoke-Native $git @('ls-remote', 'origin', 'refs/heads/main', 'refs/tags/v2.0.0', 'refs/tags/v2.0.0^{}'))) {
    $sha, $ref = $line -split "`t"
    $refs[$ref -replace '\^\{\}$', ''] = $sha  # The commit of an annotated tag comes after the tag itself.
}
foreach ($ref in 'refs/heads/main', 'refs/tags/v2.0.0') {
    if ($refs[$ref] -ne $head) { throw "$ref is $($refs[$ref]), not $head. Run 1_merge_and_tag_v2.ps1 first." }
}

$desktop = Join-Path $Out 'desktop.json'
$mobile = Join-Path $Out 'mobile.json'
foreach ($file in $desktop, $mobile) { if (-not (Test-Path -LiteralPath $file)) { throw "$file is missing. Run scripts 2 and 3 first." } }
Invoke-Native $python @('scripts/ci/perf_gate.py', '--desktop', $desktop, '--mobile', $mobile, '--commit', $head)

$names = @(Invoke-Native $gh @('secret', 'list', '-R', $Slug, '--json', 'name', '--jq', '.[].name')) +
    @(Invoke-Native $gh @('variable', 'list', '-R', $Slug, '--json', 'name', '--jq', '.[].name'))
$missing = @('ADMOB_APP_ID', 'ADMOB_REWARDED_UNIT_ID', 'ANDROID_KEYSTORE_B64', 'ANDROID_KEYSTORE_USER', 'ANDROID_KEYSTORE_PASSWORD',
    'TLS_PLAY_SIGNING_SHA256' | Where-Object { $names -notcontains $_ })
if ($missing.Count -gt 0) { throw "Not set on GitHub: $($missing -join ', '). 0_check_release_env.ps1 prints the commands." }

$started = [DateTime]::UtcNow.AddSeconds(-30)
Invoke-Native $gh @('workflow', 'run', 'release-build.yml', '-R', $Slug, '--ref', 'main', '-f', 'tag=v2.0.0', '-f', 'draft=true',
    '-F', "desktop_perf_report=@$desktop", '-F', "mobile_perf_report=@$mobile")
foreach ($try in 1..12) {
    Start-Sleep -Seconds 5
    $runs = (Invoke-Native $gh @('run', 'list', '-R', $Slug, '--workflow', 'release-build.yml', '--event', 'workflow_dispatch', '--limit', '1',
        '--json', 'url,createdAt')) -join '' | ConvertFrom-Json
    if ($runs -and ([DateTime]$runs[0].createdAt).ToUniversalTime() -ge $started) {
        Write-Host "The build is running. The signed AAB will be on this page: $($runs[0].url)"
        exit 0
    }
}
Write-Host "Started. Look for the run here: https://github.com/$Slug/actions/workflows/release-build.yml"
