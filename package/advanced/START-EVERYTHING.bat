@echo off
title KAT TESTNET - ONE CLICK
echo Starting KAT testnet: node + miner + faucet + gateway + tunnel.
echo One dashboard window. Everything else minimized.
echo Safe: RPC and faucet stay on 127.0.0.1, tunnel is read-only only.
rem v40 portable: any drive/USB, paths via environment variables,
rem every script unblocked, result stays on screen (pause).
set "KAT_ROOT=%~dp0..\"
set "KAT_PS1=%~dp0..\launcher\start-everything.ps1"
if not exist "%KAT_PS1%" (
  echo KAT package is incomplete - missing launcher\start-everything.ps1. Re-unzip the full v40 package.
  pause
  exit /b 1
)
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-ChildItem -LiteralPath $env:KAT_ROOT -Recurse -Include *.ps1,*.exe,*.dll,*.bat -ErrorAction SilentlyContinue | Unblock-File -ErrorAction SilentlyContinue; & $env:KAT_PS1"
echo.
echo KAT finished with code %ERRORLEVEL%. If something above says FAILED or DEGRADED,
echo that line says what to do - the node/miner state is also in logs\app-start.log.
pause
