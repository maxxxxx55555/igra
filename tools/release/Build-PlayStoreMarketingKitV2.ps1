[CmdletBinding()]
param(
    [string]$ShotsRu = 'C:\Users\Maxsim\Desktop\TLS_v2_release_out\screenshots_ru',
    [string]$ShotsEn = 'C:\Users\Maxsim\Desktop\TLS_v2_release_out\screenshots_en',
    [string]$IconMaster,
    [string]$FeatureMaster,
    [string]$OutDir,
    [string]$Python
)
$ErrorActionPreference = 'Stop'
$arguments = @((Join-Path $PSScriptRoot 'compose_store_kit_v2.py'),
               '--shots-ru', $ShotsRu, '--shots-en', $ShotsEn)
if ($IconMaster) { $arguments += @('--icon-master', $IconMaster) }
if ($FeatureMaster) { $arguments += @('--feature-master', $FeatureMaster) }
if ($OutDir) { $arguments += @('--out', $OutDir) }
if (!$Python) {
    if (Get-Command python -ErrorAction SilentlyContinue) { $Python = 'python' }
    else { $Python = 'py'; $arguments = @('-3') + $arguments }
}
& $Python @arguments
exit $LASTEXITCODE
