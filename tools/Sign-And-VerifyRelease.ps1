#requires -Version 5.1
<#
.SYNOPSIS
    Signs and strictly verifies an Android App Bundle, and verifies an optional APK.
.DESCRIPTION
    Set TLS_STORE_PASS, TLS_KEY_PASS and TLS_KEY_ALIAS in the process environment.
    Requires jarsigner and, when -ApkPath is supplied, Android SDK build-tools.
    Replaces the AAB after all requested verification checks pass and prints SHA-256 hashes.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$AabPath,
    [string]$ApkPath,
    [string]$KeystorePath = 'C:\Users\Maxsim\keys\laststreetlight-release.keystore',
    [string]$MergedManifestPath,
    [int]$ExportTimeoutMinutes = 15,
    [int]$LogStallMinutes = 8,
    [string]$WatchLogPath
)

$ErrorActionPreference = 'Stop'

function Find-ApkSigner {
    $command = Get-Command apksigner -CommandType Application -ErrorAction SilentlyContinue
    if ($command) { return $command.Source }

    $sdkRoots = @($env:ANDROID_HOME, $env:ANDROID_SDK_ROOT)
    if ($env:LOCALAPPDATA) { $sdkRoots += Join-Path $env:LOCALAPPDATA 'Android\Sdk' }
    foreach ($root in ($sdkRoots | Where-Object { $_ } | Select-Object -Unique)) {
        $buildTools = Join-Path $root 'build-tools'
        if (!(Test-Path -LiteralPath $buildTools -PathType Container)) { continue }
        $versions = Get-ChildItem -LiteralPath $buildTools -Directory |
            Where-Object { $_.Name -match '^\d+\.\d+\.\d+$' } |
            Sort-Object { [version]$_.Name } -Descending
        foreach ($version in $versions) {
            foreach ($file in @('apksigner.bat', 'apksigner')) {
                $candidate = Join-Path $version.FullName $file
                if (Test-Path -LiteralPath $candidate -PathType Leaf) { return $candidate }
            }
        }
    }
    throw 'apksigner is unavailable'
}

function Find-Aapt {
    $sdkRoots = @($env:ANDROID_HOME, $env:ANDROID_SDK_ROOT)
    foreach ($root in ($sdkRoots | Where-Object { $_ } | Select-Object -Unique)) {
        $buildTools = Join-Path $root 'build-tools'
        if (!(Test-Path -LiteralPath $buildTools -PathType Container)) { continue }
        $versions = Get-ChildItem -LiteralPath $buildTools -Directory |
            Sort-Object { [version]$_.Name } -Descending
        foreach ($version in $versions) {
            $candidate = Join-Path $version.FullName 'aapt.exe'
            if (Test-Path -LiteralPath $candidate -PathType Leaf) { return $candidate }
        }
    }
    return $null
}

function Test-MergedPermissions {
    param([string]$Text)

    $required = @('android.permission.INTERNET', 'android.permission.ACCESS_NETWORK_STATE',
        'android.permission.VIBRATE', 'com.android.vending.BILLING')
    $missing = @($required | Where-Object { $Text -notmatch [regex]::Escape($_) })
    if ($missing.Count -gt 0) {
        throw ('Merged manifest is missing: ' + ($missing -join ', '))
    }
    $forbidden = @('com.google.android.gms.permission.AD_ID',
        'android.permission.ACCESS_ADSERVICES_AD_ID',
        'android.permission.ACCESS_FINE_LOCATION', 'android.permission.READ_SMS')
    $leaked = @($forbidden | Where-Object { $Text -match [regex]::Escape($_) })
    if ($leaked.Count -gt 0) {
        throw ('Merged manifest contains disallowed permissions: ' + ($leaked -join ', '))
    }
}

function Invoke-WatchedProcess {
    param([string]$Executable, [string[]]$Arguments, [string]$LogPath)

    # Bounded Gradle/export runner: a hard timeout plus a no-log-progress watchdog.
    $process = Start-Process -FilePath $Executable -ArgumentList $Arguments -PassThru -NoNewWindow
    $deadline = [DateTime]::UtcNow.AddMinutes($ExportTimeoutMinutes)
    $lastProgress = [DateTime]::UtcNow
    $lastLength = -1L
    while (!$process.HasExited) {
        if ([DateTime]::UtcNow -gt $deadline) {
            $process.Kill()
            throw "Export exceeded the $ExportTimeoutMinutes minute timeout"
        }
        if ($LogPath -and (Test-Path -LiteralPath $LogPath -PathType Leaf)) {
            $length = (Get-Item -LiteralPath $LogPath).Length
            if ($length -ne $lastLength) {
                $lastLength = $length
                $lastProgress = [DateTime]::UtcNow
            } elseif (([DateTime]::UtcNow - $lastProgress).TotalMinutes -ge $LogStallMinutes) {
                $process.Kill()
                throw "Export log stalled for $LogStallMinutes minutes"
            }
        }
        Start-Sleep -Seconds 2
    }
    if ($process.ExitCode -ne 0) { throw "Export exited with code $($process.ExitCode)" }
}

function Invoke-QuietNative {
    param([string]$Executable, [string[]]$Arguments)

    # Native diagnostics can expose a keystore alias. Report only the exit code.
    $ErrorActionPreference = 'Continue'
    $PSNativeCommandUseErrorActionPreference = $false
    $global:LASTEXITCODE = 1
    & $Executable @Arguments *> $null
    return $LASTEXITCODE
}

if ([string]::IsNullOrWhiteSpace($env:TLS_STORE_PASS) -or
    [string]::IsNullOrWhiteSpace($env:TLS_KEY_PASS) -or
    [string]::IsNullOrWhiteSpace($env:TLS_KEY_ALIAS)) {
    [Console]::Error.WriteLine('TLS_STORE_PASS, TLS_KEY_PASS and TLS_KEY_ALIAS must be set.')
    exit 1
}

$stage = 'Checking inputs and tools'
$stagedAab = $null
$exitCode = 0
try {
    $aab = Get-Item -LiteralPath $AabPath
    $keystore = Get-Item -LiteralPath $KeystorePath
    if ($aab -isnot [System.IO.FileInfo] -or $keystore -isnot [System.IO.FileInfo] -or
        $aab.Extension -ine '.aab' -or
        $aab.FullName -eq $keystore.FullName -or
        ($aab.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) {
        throw 'Invalid signing inputs'
    }
    $jarsigner = (Get-Command jarsigner -CommandType Application).Source
    if ($ApkPath) {
        $apk = Get-Item -LiteralPath $ApkPath
        if ($apk -isnot [System.IO.FileInfo] -or $apk.FullName -eq $aab.FullName) {
            throw 'Invalid APK input'
        }
        $apksigner = Find-ApkSigner
    }

    $stagedAab = Join-Path $aab.DirectoryName ('.sign-release-' + [guid]::NewGuid() + '.tmp')
    $stage = 'AAB signing'
    $exitCode = Invoke-QuietNative $jarsigner @(
        '-sigalg', 'SHA256withRSA', '-digestalg', 'SHA-256',
        '-keystore', $keystore.FullName, '-storepass:env', 'TLS_STORE_PASS',
        '-keypass:env', 'TLS_KEY_PASS', '-signedjar', $stagedAab,
        $aab.FullName, $env:TLS_KEY_ALIAS
    )
    if ($exitCode -ne 0) { throw 'Signing failed' }

    $stage = 'Strict AAB verification'
    $exitCode = Invoke-QuietNative $jarsigner @(
        '-verify', '-strict', '-keystore', $keystore.FullName, '-storepass:env',
        'TLS_STORE_PASS', $stagedAab, $env:TLS_KEY_ALIAS
    )
    if ($exitCode -ne 0) { throw 'AAB verification failed' }

    if ($ApkPath) {
        $stage = 'APK verification'
        $exitCode = Invoke-QuietNative $apksigner @('verify', '--verbose', $apk.FullName)
        if ($exitCode -ne 0) { throw 'APK verification failed' }
    }

    $stage = 'Merged manifest verification'
    if ($MergedManifestPath) {
        $manifestText = Get-Content -LiteralPath $MergedManifestPath -Raw -Encoding UTF8
        Test-MergedPermissions $manifestText
    } elseif ($ApkPath) {
        $aapt = Find-Aapt
        if ($aapt) {
            $badging = (& $aapt dump badging $apk.FullName 2>$null | Out-String)
            Test-MergedPermissions $badging
        }
    }

    $stage = 'Hashing and replacing the verified AAB'
    $hashes = [ordered]@{
        aab_sha256 = (Get-FileHash -LiteralPath $stagedAab -Algorithm SHA256).Hash.ToLowerInvariant()
    }
    if ($ApkPath) {
        $hashes.apk_sha256 = (Get-FileHash -LiteralPath $apk.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
    }
    [System.IO.File]::Replace($stagedAab, $aab.FullName, [NullString]::Value)
    $hashes | ConvertTo-Json -Compress
} catch {
    if ($exitCode -eq 0) { $exitCode = 1 }
    [Console]::Error.WriteLine("$stage failed (exit $exitCode).")
} finally {
    if ($stagedAab) {
        try {
            [System.IO.File]::Delete($stagedAab)
        } catch {
            if ($exitCode -eq 0) { $exitCode = 1 }
            [Console]::Error.WriteLine('Could not remove the staged AAB.')
        }
    }
}
exit $exitCode
