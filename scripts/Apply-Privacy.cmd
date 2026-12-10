@echo off
:: Double-click to interactively choose and apply privacy settings. Asks for administrator permission.
net session >nul 2>&1
if %errorlevel% neq 0 (
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0apply-privacy.ps1" -Interactive
echo.
pause
