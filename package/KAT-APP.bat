@echo off
title KAT
rem v41 portable launch: works from any drive (internal, extra, USB),
rem any folder name. Paths go through environment variables so spaces
rem and & in the folder name cannot break the launch. A failed launch
rem shows a message and stays on screen - never a silent close.
set "KAT_ROOT=%~dp0"
set "KAT_APP=%~dp0app\kat-app.ps1"
if not exist "%KAT_APP%" goto incomplete
if not exist "%~dp0app\start-all.ps1" goto incomplete
if not exist "%~dp0app\resolve-datadir.ps1" goto incomplete
if not exist "%~dp0node\katd.exe" goto incomplete
if not exist "%~dp0miner\kat-miner.exe" goto incomplete
powershell -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -Command "Get-ChildItem -LiteralPath $env:KAT_ROOT -Recurse -Include *.ps1,*.exe,*.dll,*.bat -ErrorAction SilentlyContinue | Unblock-File -ErrorAction SilentlyContinue; try { & $env:KAT_APP } catch { Add-Type -AssemblyName System.Windows.Forms; [System.Windows.Forms.MessageBox]::Show(('KAT could not start: ' + $_.Exception.Message + [Environment]::NewLine + [Environment]::NewLine + 'Your chain and wallets were NOT touched. Re-unzip the full v41 package into a new folder on any drive and run KAT-APP.bat from there.'), 'KAT - launch problem') | Out-Null }"
exit /b %ERRORLEVEL%
:incomplete
echo KAT package is incomplete - a required file is missing from this folder.
echo Re-unzip the FULL v41 package into a new folder (any drive, USB is OK),
echo then double-click KAT-APP.bat in that folder. Do not run it from inside the zip.
echo Your chain and wallets were NOT touched.
pause
exit /b 1
