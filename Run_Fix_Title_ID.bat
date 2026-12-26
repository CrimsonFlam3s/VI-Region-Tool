@echo off
title Fix GTA VI save title ID
echo Starting... (this window stays open so you can read any messages)
echo.
powershell -NoProfile -Command "Get-ChildItem -LiteralPath '%~dp0.' -Filter *.ps1 | Unblock-File" >nul 2>&1
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0fix_title_id.ps1"
echo.
echo Finished. Press any key to close.
pause >nul
