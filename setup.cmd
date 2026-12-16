@echo off
setlocal
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\setup.ps1" %*
set "HOMEGUARD_EXIT=%ERRORLEVEL%"
if not "%HOMEGUARD_EXIT%"=="0" pause
exit /b %HOMEGUARD_EXIT%
