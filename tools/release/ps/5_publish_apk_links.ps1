<#
Puts both test APKs on the GitHub pre-release v2.0.0-android-test and prints their links for the phone. It never touches the release v2.0.0.
#>
param(
    [string]$Repo = '',
    [string]$Out = "$env:USERPROFILE\Desktop\TLS_v2_release_out",
    [string]$Slug = 'maxxxxx55555/igra'
)
$ErrorActionPreference = 'Stop'
$tag = 'v2.0.0-android-test'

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
$gh = Find-Tool 'gh' @("$env:ProgramFiles\GitHub CLI\gh.exe", "$env:LOCALAPPDATA\Programs\GitHub CLI\gh.exe", "$env:USERPROFILE\scoop\shims\gh.exe")
$apksigner = Find-Tool 'apksigner' @(
    "$env:ANDROID_HOME\build-tools\*\apksigner.bat",
    "C:\Android\Sdk\build-tools\*\apksigner.bat",
    "$env:LOCALAPPDATA\Android\Sdk\build-tools\*\apksigner.bat",
    "$env:ProgramFiles\Android\Android Studio\*\build-tools\*\apksigner.bat"
)
Add-Type -AssemblyName System.IO.Compression.FileSystem
if (-not $Repo) {
    foreach ($place in (Join-Path $PSScriptRoot '..\..\..'), "$env:USERPROFILE\Desktop\TLS_c48_release") {
        if (Test-Path -LiteralPath (Join-Path $place 'project.godot')) { $Repo = (Resolve-Path -LiteralPath $place).Path; break }
    }
    if (-not $Repo) { throw 'Release folder not found. Pass -Repo <path>.' }
}
Set-Location -LiteralPath $Repo

$apks = [ordered]@{
    'TLS_v2.0.0_ANDROID_FINAL.apk'     = 'The game (test build with test ads)'
    'TLS_v2.0.0_MOBILE_BENCH_ONLY.apk' = 'Speed test for the phone, installs beside the game'
}
foreach ($name in $apks.Keys) { if (-not (Test-Path -LiteralPath (Join-Path $Out $name))) { throw "$name is not in $Out" } }

& $gh auth status
if ($LASTEXITCODE -ne 0) { throw 'Not logged in. Run: gh auth login' }
$head = Invoke-Native $git @('rev-parse', 'HEAD')
$null = Invoke-Native $gh @('api', "repos/$Slug/commits/$head", '--jq', '.sha')  # The commit has to be on GitHub first.

# Independent byte-level APK provenance & certificate verification directly from BOTH APKs BEFORE ANY remote tag/release mutation!
function Read-ApkEmbeddedCommit([string]$ApkPath) {
    $zip = [IO.Compression.ZipFile]::OpenRead($ApkPath)
    try {
        $entry = $zip.GetEntry('assets/data/build_provenance.json')
        if (-not $entry) {
            throw "A07: APK '$ApkPath' is missing embedded assets/data/build_provenance.json"
        }
        $reader = New-Object IO.StreamReader($entry.Open(), [Text.Encoding]::UTF8)
        try {
            $jsonText = $reader.ReadToEnd()
        } finally {
            $reader.Dispose()
        }
    } finally {
        $zip.Dispose()
    }
    $parsed = $jsonText | ConvertFrom-Json
    $sha = ''
    if ($parsed -and $parsed.source_commit) { $sha = [string]$parsed.source_commit.Trim().ToLower() }
    if ($sha -notmatch '^[0-9a-f]{40}$') {
        throw "A07: Invalid embedded source_commit '$sha' inside '$ApkPath'"
    }
    return $sha
}

function Verify-ApkSignatureAndCert([string]$ApkPath) {
    $sigOut = & $apksigner verify --verbose --print-certs $ApkPath 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "A07: apksigner verify failed on '$ApkPath':`n$($sigOut -join "`n")"
    }
    $joined = $sigOut -join "`n"
    $m = [regex]::Match($joined, 'Signer #1 certificate SHA-256 digest:\s*([0-9a-fA-F]{64})')
    if (-not $m.Success) {
        throw "A07: Could not extract Signer #1 SHA-256 cert digest from '$ApkPath'"
    }
    return $m.Groups[1].Value.ToLower()
}

$provFile = Join-Path $Out 'build_provenance_stamped.json'
if (-not (Test-Path -LiteralPath $provFile)) {
    throw "A07: Missing mandatory stamped build provenance file: $provFile"
}
$prov = [IO.File]::ReadAllText($provFile) | ConvertFrom-Json
if (-not $prov.source_commit -or $prov.source_commit.ToLower() -ne $head.ToLower()) {
    throw "A07: Stamped build provenance '$($prov.source_commit)' != HEAD '$head'."
}
$exportReceiptPath = Join-Path $Out 'TLS_EXPORT_RECEIPT.json'
if (-not (Test-Path -LiteralPath $exportReceiptPath)) {
    throw "A07: Missing mandatory export receipt: $exportReceiptPath"
}
$exportReceipt = [IO.File]::ReadAllText($exportReceiptPath) | ConvertFrom-Json
if (-not $exportReceipt.source_commit -or $exportReceipt.source_commit.ToLower() -ne $head.ToLower()) {
    throw "A07: Export receipt commit '$($exportReceipt.source_commit)' != HEAD '$head'."
}
$receiptPath = Join-Path $Out 'TLS_RELEASE_SHA256.json'
$receipt = [ordered]@{ source_commit = $head; tag = $tag; artifacts = @{} }
$sharedCert = ''
foreach ($name in $apks.Keys) {
    $file = Join-Path $Out $name
    $digest = (Get-FileHash -Algorithm SHA256 -LiteralPath $file).Hash.ToLower()
    $size = (Get-Item -LiteralPath $file).Length
    $apkCommit = Read-ApkEmbeddedCommit -ApkPath $file
    if ($apkCommit -ne $head.ToLower()) {
        throw "A07: Byte-level APK embedded commit '$apkCommit' in '$name' != HEAD '$head'."
    }
    $certSha = Verify-ApkSignatureAndCert -ApkPath $file
    if (-not $sharedCert) {
        $sharedCert = $certSha
    } elseif ($sharedCert -ne $certSha) {
        throw "A07: APK signing cert mismatch on '$name': $certSha != $sharedCert"
    }
    $rec = $exportReceipt.artifacts.$name
    if (-not $rec -or $rec.sha256.ToLower() -ne $digest -or [long]$rec.bytes -ne $size -or $rec.embedded_commit.ToLower() -ne $apkCommit) {
        throw "A07: Artifact '$name' failed pre-publish receipt verification (sha=$digest size=$size embedded=$apkCommit)."
    }
    Write-Host "[A07] Verified APK bytes: $name commit=$apkCommit cert=$certSha sha256=$digest"
    $receipt.artifacts[$name] = @{
        sha256 = $digest
        bytes = $size
        source_commit = $head
        embedded_commit = $apkCommit
        apk_signer_sha256 = $certSha
    }
}
[IO.File]::WriteAllText($receiptPath, ($receipt | ConvertTo-Json -Depth 4))

$notes = Join-Path ([IO.Path]::GetTempPath()) "tls-notes-$PID.md"
[IO.File]::WriteAllText($notes, @"
Test build of commit $head for Android phones (arm64, Android 10 or newer). Not for the store: it is signed with a debug key and shows Google's test ads.

- **TLS_v2.0.0_ANDROID_FINAL.apk**: the game.
- **TLS_v2.0.0_MOBILE_BENCH_ONLY.apk**: "TLS Perf Bench", a speed test that installs beside the game. Open it, wait until it says DONE, quit, open it once more (the first start also builds the shaders) and send the text it copied the second time, or TLS_mobile_perf.log from Downloads, back to the PC.
"@)
$title = 'Android test build v2.0.0 (no cable needed)'
try {
    Invoke-Native $git @('tag', '-f', $tag, $head)
    Invoke-Native $git @('push', '-f', 'origin', "refs/tags/$tag")
    $known = @(Invoke-Native $gh @('release', 'list', '-R', $Slug, '--limit', '100', '--json', 'tagName', '--jq', '.[].tagName'))
    if ($known -contains $tag) {
        Invoke-Native $gh @('release', 'edit', $tag, '-R', $Slug, '--prerelease', '--title', $title, '--notes-file', $notes)
    } else {
        Invoke-Native $gh @('release', 'create', $tag, '-R', $Slug, '--prerelease', '--verify-tag', '--title', $title, '--notes-file', $notes)
    }
} finally {
    Remove-Item -LiteralPath $notes -ErrorAction SilentlyContinue
}
foreach ($name in $apks.Keys) {
    Invoke-Native $gh @('release', 'upload', $tag, "$(Join-Path $Out $name)#$($apks[$name])", '-R', $Slug, '--clobber')
}
Invoke-Native $gh @('release', 'upload', $tag, "$receiptPath#SHA-256 verification receipt", '-R', $Slug, '--clobber')

[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
Write-Host 'Open these links on the phone:'
foreach ($name in $apks.Keys) {
    $url = "https://github.com/$Slug/releases/download/$tag/$name"
    $answer = Invoke-WebRequest -Uri $url -Method Head -UseBasicParsing
    $size = (Get-Item -LiteralPath (Join-Path $Out $name)).Length
    if ([int]$answer.StatusCode -ne 200 -or [long]"$($answer.Headers['Content-Length'])" -ne $size) { throw "$url does not serve the $size bytes of $name" }
    Write-Host ("  {0}  ({1}, {2:N1} MB, SHA256 {3}, HTTP {4})" -f $url, $apks[$name], ($size / 1MB), $receipt.artifacts[$name].sha256, [int]$answer.StatusCode)
}
