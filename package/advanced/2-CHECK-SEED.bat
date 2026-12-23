@echo off
rem v40 portable: chain folder from the one resolver (KAT_DATADIR > pointer
rem file > default). Invalid pointer/drive = plain message, stop.
set "DATADIR="
set "KAT_RESOLVER=%~dp0..\app\resolve-datadir.ps1"
for /f "usebackq delims=" %%D in (`powershell -NoProfile -ExecutionPolicy Bypass -Command "Unblock-File -LiteralPath $env:KAT_RESOLVER -ErrorAction SilentlyContinue; & $env:KAT_RESOLVER"`) do set "DATADIR=%%D"
if not defined DATADIR (
  echo Could not work out where your KAT chain folder is - see the message above. Nothing was started.
  pause
  exit /b 1
)
set "CONF=%~dp0..\node\kat.conf"
set "CLI=%~dp0..\node\kat-cli.exe"
set ARGS=-chain=test -datadir="%DATADIR%" -conf="%CONF%" -rpcconnect=127.0.0.1 -rpcport=19332
echo === CHAIN ===
"%CLI%" %ARGS% getblockchaininfo
echo === PEERS ===
"%CLI%" %ARGS% getconnectioncount
echo === YOUR LAN IP (router forwards to this) ===
powershell -NoProfile -Command "Get-NetIPAddress -AddressFamily IPv4 | Where-Object {$_.IPAddress -notlike '127.*' -and $_.IPAddress -notlike '169.254*'} | Select-Object -ExpandProperty IPAddress"
echo === YOUR PUBLIC IP ===
powershell -NoProfile -Command "(Invoke-RestMethod https://api.ipify.org)"
echo.
echo Public IP + chain/blocks/peers above are for your own
echo router/port-forward check (P2P 19333 only).
pause
