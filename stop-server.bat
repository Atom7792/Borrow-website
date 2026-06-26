@echo off
setlocal
cd /d "%~dp0"

set "PORT=8080"
echo Stopping any process listening on port %PORT%...
set "FOUND=0"
for /f "tokens=5" %%P in ('netstat -aon ^| findstr /R ":%PORT% .*LISTENING"') do (
  set "FOUND=1"
  echo Stopping process %%P...
  taskkill /PID %%P /F >nul 2>&1
)

if "%FOUND%"=="0" (
  echo No process is listening on port %PORT%.
) else (
  echo Done.
)

endlocal
