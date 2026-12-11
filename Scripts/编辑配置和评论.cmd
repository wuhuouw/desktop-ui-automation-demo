@echo off
if not exist "%~dp0..\Config\comments.txt" (
    copy /y "%~dp0..\Config\comments.example.txt" "%~dp0..\Config\comments.txt" >nul
)
start "" notepad "%~dp0..\Config\config.json"
start "" notepad "%~dp0..\Config\comments.txt"
