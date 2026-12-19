@echo off
setlocal EnableExtensions
cd /d "%~dp0"
set "FV_INJECTOR_DIR=%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0inject.ps1"
endlocal
