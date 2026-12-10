@echo off
setlocal
cd /d "%~dp0"

echo Testing simulated click failure recovery...
echo This test does not control a browser or move the mouse.
echo.

"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0Program\auto-reply.ps1" -TestFailureInjection -SimulatedClickMissPercent 35 -RandomSeed 1
set "EXIT_CODE=%ERRORLEVEL%"

echo.
echo Test finished. Exit code: %EXIT_CODE%
pause
exit /b %EXIT_CODE%
