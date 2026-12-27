<#
Checks everything the release needs and changes nothing. Prints names only, never a secret value.
Exit 0: all set. Exit 1: something is missing, with the command that fixes it.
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
    return $null
}

$todo = New-Object System.Collections.Generic.List[string]
$sdk = @($env:ANDROID_HOME, $env:ANDROID_SDK_ROOT, 'C:\Android\Sdk', "$env:LOCALAPPDATA\Android\Sdk") | Where-Object { $_ }
$jbr = @("$env:JAVA_HOME\bin", "$env:ProgramFiles\Android\Android Studio\jbr\bin")
$places = [ordered]@{
    git       = @("$env:ProgramFiles\Git\cmd\git.exe", "$env:LOCALAPPDATA\Programs\Git\cmd\git.exe")
    python    = @("$env:ProgramFiles\Python3*\python.exe", "$env:LOCALAPPDATA\Programs\Python\Python3*\python.exe")
    godot     = @("$env:USERPROFILE\Desktop\TLS_Build\godot_extracted\Godot*console.exe", "$env:USERPROFILE\Downloads\Godot_v4.7*.exe")
    gh        = @("$env:ProgramFiles\GitHub CLI\gh.exe", "$env:LOCALAPPDATA\Programs\GitHub CLI\gh.exe", "$env:USERPROFILE\scoop\shims\gh.exe")
    java      = @($jbr | ForEach-Object { "$_\java.exe" })
    jarsigner = @($jbr | ForEach-Object { "$_\jarsigner.exe" })
    apksigner = @($sdk | ForEach-Object { "$_\build-tools\*\apksigner.bat" })
}
Write-Host '== Tools'
$tool = @{}
foreach ($name in $places.Keys) {
    $tool[$name] = Find-Tool $name $places[$name]
    if ($tool[$name]) { Write-Host ("  OK       {0,-10} {1}" -f $name, $tool[$name]) }
    else { Write-Host ("  MISSING  {0}" -f $name); $todo.Add("Install $name or add it to PATH.") }
}
if (-not $tool.git -or -not $tool.gh) { throw 'git and gh are needed for the remaining checks.' }

Write-Host '== GitHub login'
& $tool.gh auth status
if ($LASTEXITCODE -ne 0) { throw 'Not logged in. Run: gh auth login' }

if (-not $Repo) {
    foreach ($place in (Join-Path $PSScriptRoot '..\..\..'), "$env:USERPROFILE\Desktop\TLS_c48_release") {
        if (Test-Path -LiteralPath (Join-Path $place 'project.godot')) { $Repo = (Resolve-Path -LiteralPath $place).Path; break }
    }
    if (-not $Repo) { throw 'Release folder not found. Pass -Repo <path>.' }
}
$head = & $tool.git -C $Repo rev-parse HEAD
if ($LASTEXITCODE -ne 0) { throw "git failed in $Repo" }

Write-Host "== One commit everywhere (HEAD of $Repo)"
Write-Host "  HEAD                         $head"
$lines = & $tool.git -C $Repo ls-remote origin 'refs/heads/main' 'refs/heads/release/v2.0.0-final' 'refs/tags/v2.0.0' 'refs/tags/v2.0.0^{}'
if ($LASTEXITCODE -ne 0) { throw 'git ls-remote failed' }
$refs = @{}
foreach ($line in $lines) { $sha, $ref = $line -split "`t"; $refs[$ref] = $sha }
if ($refs.ContainsKey('refs/tags/v2.0.0^{}')) { $refs['refs/tags/v2.0.0'] = $refs['refs/tags/v2.0.0^{}'] }
foreach ($ref in 'refs/heads/main', 'refs/heads/release/v2.0.0-final', 'refs/tags/v2.0.0') {
    $same = $refs[$ref] -eq $head
    Write-Host ("  {0,-8} {1,-31} {2}" -f $(if ($same) { 'OK' } else { 'DIFFERS' }), $ref, $refs[$ref])
    if (-not $same) { $todo.Add("$ref is not HEAD. Run 1_merge_and_tag_v2.ps1.") }
}

Write-Host "== GitHub secrets and variables of $Slug (names only)"
$secrets = @(& $tool.gh secret list -R $Slug --json name --jq '.[].name')
if ($LASTEXITCODE -ne 0) { throw 'gh secret list failed' }
$variables = @(& $tool.gh variable list -R $Slug --json name --jq '.[].name')
if ($LASTEXITCODE -ne 0) { throw 'gh variable list failed' }
$fix = [ordered]@{
    ADMOB_APP_ID              = "gh secret set ADMOB_APP_ID -R $Slug"
    ADMOB_REWARDED_UNIT_ID    = "gh secret set ADMOB_REWARDED_UNIT_ID -R $Slug"
    ANDROID_KEYSTORE_B64      = "[Convert]::ToBase64String([IO.File]::ReadAllBytes('<path of the upload keystore>')) | gh secret set ANDROID_KEYSTORE_B64 -R $Slug"
    ANDROID_KEYSTORE_USER     = "gh secret set ANDROID_KEYSTORE_USER -R $Slug"
    ANDROID_KEYSTORE_PASSWORD = "gh secret set ANDROID_KEYSTORE_PASSWORD -R $Slug"
    TLS_PLAY_SIGNING_SHA256   = "gh variable set TLS_PLAY_SIGNING_SHA256 -R $Slug"
}
foreach ($name in $fix.Keys) {
    $have = if ($name -eq 'TLS_PLAY_SIGNING_SHA256') { $variables } else { $secrets }
    if ($have -contains $name) { Write-Host "  SET      $name" }
    else { Write-Host "  MISSING  $name"; $todo.Add($fix[$name]) }
}

if ($todo.Count -eq 0) { Write-Host 'Everything is set.'; exit 0 }
Write-Host '== To do (gh asks for each value; it does not show in the command)'
$todo | ForEach-Object { Write-Host "  $_" }
exit 1
