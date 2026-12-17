@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Installer.ps1" -Mode Setup
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" pause
exit /b %RC%
