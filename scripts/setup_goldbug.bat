@echo off
REM Double-click to install or update GoldBug Trading (runs setup_goldbug.ps1).
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0setup_goldbug.ps1"
pause
