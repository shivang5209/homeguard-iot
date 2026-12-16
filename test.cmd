@echo off
setlocal
cd /d "%~dp0"
call npm test
set "HOMEGUARD_EXIT=%ERRORLEVEL%"
pause
exit /b %HOMEGUARD_EXIT%
