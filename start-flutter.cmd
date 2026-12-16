@echo off
setlocal
cd /d "%~dp0flutter_app"
where flutter >nul 2>nul
if errorlevel 1 (
  echo Flutter is missing from PATH. Add the Flutter SDK bin folder and reopen the terminal.
  pause
  exit /b 1
)
if not defined PUB_CACHE set "PUB_CACHE=%LOCALAPPDATA%\Pub\Cache"
call flutter run -d edge --web-hostname=127.0.0.1 --web-port=3100
set "HOMEGUARD_EXIT=%ERRORLEVEL%"
if not "%HOMEGUARD_EXIT%"=="0" pause
exit /b %HOMEGUARD_EXIT%
