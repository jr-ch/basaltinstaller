@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Installer.ps1" -Mode RestoreDefaults
set "RC=%ERRORLEVEL%"
pause
exit /b %RC%
