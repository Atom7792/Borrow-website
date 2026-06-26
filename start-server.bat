@echo off
setlocal
cd /d "%~dp0"

set "PORT=8080"
echo Checking for an existing server on port %PORT%...
for /f "tokens=5" %%P in ('netstat -aon ^| findstr /R /C:":%PORT% .*LISTENING"') do (
  echo Stopping process %%P...
  taskkill /PID %%P /F >nul 2>&1
)

echo Starting server...
powershell -NoProfile -ExecutionPolicy Bypass -File ".\server.ps1"

endlocal
