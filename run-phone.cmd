@echo off
setlocal
cd /d "%~dp0flutter_app"
where flutter >nul 2>nul
if errorlevel 1 (
  echo Flutter is missing from PATH. Reopen the terminal after configuring the SDK.
  pause
  exit /b 1
)
if not defined PUB_CACHE set "PUB_CACHE=%LOCALAPPDATA%\Pub\Cache"
if "%~1"=="" (
  call flutter run
) else (
  call flutter run -d "%~1"
)
set "HOMEGUARD_EXIT=%ERRORLEVEL%"
if not "%HOMEGUARD_EXIT%"=="0" pause
exit /b %HOMEGUARD_EXIT%
