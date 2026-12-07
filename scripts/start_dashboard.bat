@echo off
REM Start the GoldBug dashboard against live MT5 files. Use --source demo to try it without MT5.
cd /d "%~dp0\.."
python -m gbsystem %*
