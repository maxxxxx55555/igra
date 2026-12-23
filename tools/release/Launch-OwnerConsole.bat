@echo off
setlocal
cd /d "%~dp0..\.."
where python >nul 2>nul
if %errorlevel%==0 (
  python tools\release\OwnerReleaseConsole.py %*
) else (
  py -3 tools\release\OwnerReleaseConsole.py %*
)
exit /b %errorlevel%
