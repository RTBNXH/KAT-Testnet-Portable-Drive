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
echo === CHAIN HEIGHT ===
"%CLI%" %ARGS% getblockcount
echo.
echo === FAUCET WALLET BALANCE ===
"%CLI%" %ARGS% loadwallet faucet >nul 2>&1
"%CLI%" %ARGS% -rpcwallet=faucet getbalances
echo.
echo === MINER WALLET BALANCE ===
"%CLI%" %ARGS% loadwallet miner >nul 2>&1
"%CLI%" %ARGS% -rpcwallet=miner getbalances
echo.
echo Reading it: "immature" = mined rewards still maturing
echo (spendable after 100 confirmations). "trusted" = spendable.
echo Each block pays 12.375 KAT. Testnet coins have NO value.
echo Mined to a pasted tkat1 address instead? Its balance shows
echo in that wallet, or via the gateway /address/YOURADDRESS.
pause
