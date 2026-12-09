@echo off
setlocal
cd /d "%~dp0"

echo Testing the configured image-recognition AI...
echo The test will read a CAPTCHA but will not publish a reply.
echo.

"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0Program\auto-reply.ps1" -TestRecognizer
set "EXIT_CODE=%ERRORLEVEL%"

echo.
echo Test finished. Exit code: %EXIT_CODE%
pause
exit /b %EXIT_CODE%
