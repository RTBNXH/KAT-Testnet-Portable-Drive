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
set TARGET=%1
if "%TARGET%"=="" set TARGET=101
echo Mining to height %TARGET% so faucet coinbase matures (100 confirmations).
echo Resumable: Ctrl+C anytime, run again, it continues from current height.
"%CLI%" %ARGS% getblockcount >nul 2>&1
if errorlevel 1 (
  echo ERROR: seed node not answering on RPC 127.0.0.1:19332.
  echo Run 1-START-SEED.bat first, wait 15 seconds, then run this again.
  pause
  exit /b 1
)
echo Creating/loading miner + faucet wallets if needed...
"%CLI%" %ARGS% createwallet miner >nul 2>&1
"%CLI%" %ARGS% createwallet faucet >nul 2>&1
"%CLI%" %ARGS% loadwallet miner >nul 2>&1
"%CLI%" %ARGS% loadwallet faucet >nul 2>&1
for /f %%a in ('""%CLI%" %ARGS% -rpcwallet^=faucet getnewaddress"') do set FAUCET=%%a
if "%FAUCET%"=="" (
  echo ERROR: could not get faucet address. Check the node window / logs folder.
  pause
  exit /b 1
)
echo Faucet address: %FAUCET%
:loop
for /f %%h in ('""%CLI%" %ARGS% getblockcount"') do set HEIGHT=%%h
echo Height %HEIGHT% / %TARGET%
if %HEIGHT% GEQ %TARGET% goto done
echo Mining 1 RandomX block to faucet (seconds to minutes)...
"%CLI%" %ARGS% generatetoaddress 1 "%FAUCET%" 100000000
if errorlevel 1 (
  echo Mining call failed - see error above. Fix, then run again to resume.
  pause
  exit /b 1
)
goto loop
:done
echo DONE: height %HEIGHT%. Faucet mature balance:
"%CLI%" %ARGS% -rpcwallet=faucet getbalance
echo Next: 4-START-FAUCET.bat
pause
