@echo off
rem Starts Betelgeuse bel-server.exe with Qwen4-35B-A3B-abliterated-UD-Q4_K_M (stock 8 experts),
rem waits for the API, then opens DeepSeek Harness on it.
rem Default model (betelgeuse / qwen4-35b-a3b-abliterated) lives in
rem %USERPROFILE%\.dsh\profiles\desktop\cordis.patch.yml, read at boot.
setlocal
cd /d "%~dp0"

set "PROFILE_FILE=%TEMP%\betelgeuse-active-profile.txt"
set "TARGET_PROFILE=qwen4-35b-a3b-abliterated:8exp"

set "DSH_EXE=%LOCALAPPDATA%\Programs\DeepSeek Harness\DeepSeek Harness.exe"
if not exist "%DSH_EXE%" set "DSH_EXE=%ProgramFiles%\DeepSeek Harness\DeepSeek Harness.exe"
if not exist "%DSH_EXE%" (
    echo DeepSeek Harness was not found in the usual install locations.
    echo Edit DSH_EXE in this file to point at "DeepSeek Harness.exe".
    pause
    exit /b 1
)

rem Check if port 8080 is already serving qwen4-35b-a3b-abliterated with 8 experts (or another Betelgeuse server/profile).
curl.exe -s --max-time 2 http://127.0.0.1:8080/v1/models > "%TEMP%\betelgeuse-models-check.json" 2>nul
if not errorlevel 1 (
    findstr /c:"qwen4-35b-a3b-abliterated" "%TEMP%\betelgeuse-models-check.json" >nul 2>nul
    if not errorlevel 1 (
        if exist "%PROFILE_FILE%" (
            findstr /x /c:"%TARGET_PROFILE%" "%PROFILE_FILE%" >nul 2>nul
            if not errorlevel 1 (
                del /q "%TEMP%\betelgeuse-models-check.json" 2>nul
                echo Server already running with qwen4-35b-a3b-abliterated [8 experts].
                goto ready
            )
        )
    )
    del /q "%TEMP%\betelgeuse-models-check.json" 2>nul
    echo Stopping the other Betelgeuse server currently using port 8080 ...
    powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0stop-betelgeuse.ps1"
)
del /q "%TEMP%\betelgeuse-models-check.json" 2>nul

echo Starting Betelgeuse with Qwen4-35B-A3B-abliterated-UD-Q4_K_M (150K context, 8 experts stock) ...
start "" /min powershell -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "%~dp0prefault-ple.ps1"
start "betelgeuse server (qwen4-35b-a3b, 8 experts)" /min cmd /k ""%~dp0run-server-8exp.bat""

set /a tries=0
:wait
set /a tries+=1
curl.exe -sf -o NUL --max-time 2 http://127.0.0.1:8080/health
if not errorlevel 1 goto ready
if %tries% geq 120 goto timeout
ping -n 4 127.0.0.1 >nul
goto wait

:ready
echo Server ready at http://127.0.0.1:8080/v1 (model: qwen4-35b-a3b-abliterated, 8 experts)
echo.
echo Opening DeepSeek Harness (default: betelgeuse / qwen4-35b-a3b-abliterated).
echo If it is already open, quit it and run this again so the new default loads.
echo Stop the server later with stop-betelgeuse.bat
echo.
start "" "%DSH_EXE%"
exit /b 0

:timeout
echo.
echo The server did not answer within ~6 minutes.
echo Look at the minimized "betelgeuse server (qwen4-35b-a3b, 8 experts)" window for the error.
pause
exit /b 1
