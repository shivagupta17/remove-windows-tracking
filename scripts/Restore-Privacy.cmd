@echo off
:: Double-click to UNDO the privacy settings (restores original values). Asks for administrator permission.
net session >nul 2>&1
if %errorlevel% neq 0 (
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0restore-privacy.ps1"
echo.
pause
