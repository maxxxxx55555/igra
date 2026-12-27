<#
Moves main, release/v2.0.0-final and the tag v2.0.0 to HEAD, fast-forward only, and checks that all three are the same commit.
main is protected: GitHub takes the push once HEAD belongs to an open pull request and its check "static" is green.
#>
param(
    [string]$Repo = '',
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

if (Invoke-Native $git @('status', '--porcelain')) { throw 'The tree has uncommitted changes. Nothing was pushed.' }
Invoke-Native $python @('tools/gen_integrity_manifest.py', '--check')
$head = Invoke-Native $git @('rev-parse', 'HEAD')
Invoke-Native $git @('fetch', 'origin', 'main', 'release/v2.0.0-final')
foreach ($branch in 'main', 'release/v2.0.0-final') {
    & $git merge-base --is-ancestor "refs/remotes/origin/$branch" $head
    if ($LASTEXITCODE -ne 0) { throw "origin/$branch has commits that HEAD does not have. Nothing was pushed." }
}

# The branch without protection goes first: its push starts the check that main asks for.
Invoke-Native $git @('push', 'origin', "${head}:refs/heads/release/v2.0.0-final")
$main = (Invoke-Native $git @('ls-remote', 'origin', 'refs/heads/main')) -split "`t" | Select-Object -First 1
if ($main -ne $head) {
    $static = & $gh api "repos/$Slug/commits/$head/check-runs?check_name=static" --jq '[.check_runs[] | select(.conclusion == \"success\")] | length'
    if ($LASTEXITCODE -ne 0) { throw 'Could not read the check "static" from GitHub.' }
    if ([int]$static -lt 1) { throw "The check `"static`" is not green on $head yet. Open a pull request for it, wait for the check, run this again." }
    Invoke-Native $git @('push', 'origin', "${head}:refs/heads/main")
}
Invoke-Native $git @('tag', '-f', 'v2.0.0', $head)
Invoke-Native $git @('push', '-f', 'origin', 'refs/tags/v2.0.0')

$lines = Invoke-Native $git @('ls-remote', 'origin', 'refs/heads/main', 'refs/heads/release/v2.0.0-final', 'refs/tags/v2.0.0')
$lines | ForEach-Object { Write-Host $_ }
$other = @($lines | Where-Object { ($_ -split "`t")[0] -ne $head })
if (@($lines).Count -ne 3 -or $other.Count -ne 0) { throw "The three refs are not all $head" }
Write-Host "main, release/v2.0.0-final and v2.0.0 are all $head"
