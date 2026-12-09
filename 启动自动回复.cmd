@echo off
setlocal
cd /d "%~dp0"

echo Starting automatic reply workflow...
echo Keep the target page and recognizer windows open and logged in.
echo.

"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0Program\auto-reply.ps1" %*
set "EXIT_CODE=%ERRORLEVEL%"

echo.
echo Workflow finished. Exit code: %EXIT_CODE%
pause
exit /b %EXIT_CODE%
