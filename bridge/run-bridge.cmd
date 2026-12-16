@echo off
rem HomeGuard laptop agent: creates a local virtual environment on first run, then starts the bridge.
setlocal
cd /d "%~dp0"

where py >nul 2>nul
if %errorlevel%==0 (set "PY=py -3") else (set "PY=python")

if not exist ".venv\Scripts\python.exe" (
  echo Creating Python virtual environment in bridge\.venv ...
  %PY% -m venv .venv || goto :fail
  ".venv\Scripts\python.exe" -m pip install --upgrade pip >nul
  ".venv\Scripts\python.exe" -m pip install -r requirements.txt || goto :fail
)

if not exist ".env" (
  echo bridge\.env not found. Copy bridge\.env.example to bridge\.env and set HOMEGUARD_FIREBASE_CREDENTIALS.
  goto :fail
)

".venv\Scripts\python.exe" homeguard_bridge.py %*
exit /b %errorlevel%

:fail
echo Bridge did not start.
exit /b 1
