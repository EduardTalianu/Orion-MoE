@echo off
rem Stops the Betelgeuse server started by run-server.bat / run-betelgeuse-dsh.bat.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0stop-betelgeuse.ps1"
pause
