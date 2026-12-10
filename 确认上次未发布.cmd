@echo off
setlocal
cd /d "%~dp0"

echo Confirming that the last uncertain submission was NOT published...
echo Only use this after checking the target page yourself.
echo.

"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0Program\auto-reply.ps1" -AssumeLastSubmissionFailed
set "EXIT_CODE=%ERRORLEVEL%"

echo.
echo Workflow finished. Exit code: %EXIT_CODE%
pause
exit /b %EXIT_CODE%
