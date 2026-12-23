[CmdletBinding()]
param(
    [string]$ShotsRu = (Join-Path ([Environment]::GetFolderPath('DesktopDirectory')) 'TLS_v2_release_out\screenshots_ru'),
    [string]$ShotsEn = (Join-Path ([Environment]::GetFolderPath('DesktopDirectory')) 'TLS_v2_release_out\screenshots_en'),
    [string]$IconMaster,
    [string]$FeatureMaster,
    [string]$OutDir,
    [string]$Python
)
$ErrorActionPreference = 'Stop'
$releaseRoot = Join-Path ([Environment]::GetFolderPath('DesktopDirectory')) 'TLS_v2_release_out'
if (!$IconMaster) { $IconMaster = Join-Path $releaseRoot 'store_art_final\play_icon_master.jpg' }
if (!$FeatureMaster) { $FeatureMaster = Join-Path $releaseRoot 'store_art_final\feature_graphic_master.jpg' }
if (!$OutDir) { $OutDir = Join-Path $releaseRoot 'marketing_kit_v2' }
$arguments = @((Join-Path $PSScriptRoot 'compose_store_kit_v2.py'),
               '--shots-ru', $ShotsRu, '--shots-en', $ShotsEn)
if ($IconMaster) { $arguments += @('--icon-master', $IconMaster) }
if ($FeatureMaster) { $arguments += @('--feature-master', $FeatureMaster) }
if ($OutDir) { $arguments += @('--out', $OutDir) }
if (!$Python) {
    if (Get-Command python -ErrorAction SilentlyContinue) { $Python = 'python' }
    else { $Python = 'py'; $releaseRoot = Join-Path ([Environment]::GetFolderPath('DesktopDirectory')) 'TLS_v2_release_out'
if (!$IconMaster) { $IconMaster = Join-Path $releaseRoot 'store_art_final\play_icon_master.jpg' }
if (!$FeatureMaster) { $FeatureMaster = Join-Path $releaseRoot 'store_art_final\feature_graphic_master.jpg' }
if (!$OutDir) { $OutDir = Join-Path $releaseRoot 'marketing_kit_v2' }
$arguments = @('-3') + $arguments }
}
& $Python @arguments
exit $LASTEXITCODE
