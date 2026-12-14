@echo off
setlocal
cd /d "%~dp0.."

if exist "%~dp0..\Records\progress.json" (
    del /q "%~dp0..\Records\progress.json"
    echo Progress has been reset.
) else (
    echo No saved progress was found.
)

echo The next run will use StartNumber from config.json.
endlocal
