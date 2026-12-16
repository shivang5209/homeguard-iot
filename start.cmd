@echo off
setlocal
cd /d "%~dp0"
where node >nul 2>nul
if errorlevel 1 (
  echo Node.js is missing. Run setup.cmd first.
  pause
  exit /b 1
)
node server.mjs
set "HOMEGUARD_EXIT=%ERRORLEVEL%"
if not "%HOMEGUARD_EXIT%"=="0" pause
exit /b %HOMEGUARD_EXIT%
