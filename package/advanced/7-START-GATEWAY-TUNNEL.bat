@echo off
title KAT TESTNET - 7 GATEWAY TUNNEL
rem v40: manual step delegates to the SAME backend as the app START
rem (app\start-all.ps1 -Only tunnel) so manual and one-click can never
rem diverge. It unblocks the binaries, repairs stale KAT pieces,
rem starts in dependency order and PRINTS the plain reason here if
rem anything fails - no log digging. The service keeps running in
rem the background after this window closes; STOP in the app (or
rem STOP-EVERYTHING.bat) stops it cleanly.
set "KAT_ROOT=%~dp0..\"
set "KAT_BACKEND=%~dp0..\app\start-all.ps1"
if not exist "%KAT_BACKEND%" (
  echo KAT package is incomplete - missing app\start-all.ps1. Re-unzip the full v40 package into a new folder.
  pause
  exit /b 1
)
echo Starting node + faucet + gateway + public link (gateway ONLY, never RPC/faucet).
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-ChildItem -LiteralPath $env:KAT_ROOT -Recurse -Include *.ps1,*.exe,*.dll,*.bat -ErrorAction SilentlyContinue | Unblock-File -ErrorAction SilentlyContinue; & $env:KAT_BACKEND -Only tunnel; exit $LASTEXITCODE"
set "CODE=%ERRORLEVEL%"
echo.
if "%CODE%"=="0" echo DONE - it is running. The app Plugins tab shows the same state.
if "%CODE%"=="2" echo RUNNING WITH A PROBLEM - the DEGRADED line above names the piece and the reason.
if "%CODE%"=="3" echo Another START/STOP is already running - wait for it, then run this again.
if "%CODE%"=="5" echo Node is still loading - wait a minute, then press START in the app; KAT adopts it.
if "%CODE%"=="1" echo FAILED - the plain reason is printed above. Fix that one thing, then run this again.
pause
exit /b %CODE%
