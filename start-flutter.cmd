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
if exist "firebase-web.json" (
  call flutter run -d edge --web-hostname=localhost --web-port=3100 --dart-define-from-file=firebase-web.json
) else (
  call flutter run -d edge --web-hostname=localhost --web-port=3100
)
set "HOMEGUARD_EXIT=%ERRORLEVEL%"
if not "%HOMEGUARD_EXIT%"=="0" pause
exit /b %HOMEGUARD_EXIT%
