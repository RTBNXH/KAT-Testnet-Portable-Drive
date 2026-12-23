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
echo ==========================================================
echo  KAT MINER - RandomX CPU mining on your testnet node
echo  Real proof-of-work. Reward 12.375 KAT per block,
echo  spendable after 100 confirmations. Testnet = NO value.
echo ==========================================================
echo.
"%CLI%" %ARGS% getblockcount >nul 2>&1
if errorlevel 1 (
  echo ERROR: seed node not answering on RPC 127.0.0.1:19332.
  echo Run 1-START-SEED.bat first, wait for SUCCESS, run this again.
  pause
  exit /b 1
)
echo NOTE: do not run this AND 3-MINE at the same time - they
echo compete for the same blocks. This miner replaces 3-MINE.
echo To fund the faucet, pick destination 1 below.
echo.
set /a DEFTHREADS=%NUMBER_OF_PROCESSORS%-1
if %DEFTHREADS% LSS 1 set DEFTHREADS=1
echo Your CPU reports %NUMBER_OF_PROCESSORS% threads.
echo Recommended mining threads: %DEFTHREADS% (leaves 1 core free
echo for Windows + the node). More threads = more heat/fan noise.
set /p THREADS=Threads to use [Enter = %DEFTHREADS%]:
if "%THREADS%"=="" set THREADS=%DEFTHREADS%
echo.
echo Mine rewards to:
echo   1 = Faucet wallet   (funds the faucet - height 101 goal)
echo   2 = Miner wallet    (your mining earnings wallet)
echo   3 = Paste a tkat1 address (e.g. your KATORDINALS wallet)
set /p DEST=Pick 1, 2 or 3 [Enter = 1]:
if "%DEST%"=="" set DEST=1
if "%DEST%"=="3" goto custom
if "%DEST%"=="2" set WALLET=miner
if "%DEST%"=="1" set WALLET=faucet
if not "%DEST%"=="1" if not "%DEST%"=="2" (
  echo ERROR: pick 1, 2 or 3. Nothing started.
  pause
  exit /b 1
)
"%CLI%" %ARGS% createwallet %WALLET% >nul 2>&1
"%CLI%" %ARGS% loadwallet %WALLET% >nul 2>&1
for /f %%a in ('""%CLI%" %ARGS% -rpcwallet^=%WALLET% getnewaddress"') do set ADDR=%%a
if "%ADDR%"=="" (
  echo ERROR: could not get %WALLET% wallet address. Check the node window / logs folder.
  pause
  exit /b 1
)
goto mode
:custom
set /p ADDR=Paste your tkat1 address:
if not "%ADDR:~0,5%"=="tkat1" (
  echo ERROR: testnet addresses start with tkat1. Got: %ADDR%
  echo Nothing started. Check the address and run again.
  pause
  exit /b 1
)
:mode
echo.
echo Mining mode:
echo   1 = LIGHT  256 MB RAM, slower, safe on any PC [recommended first]
echo   2 = FULL   about 2.1 GB RAM, much faster per thread
set /p MODEPICK=Pick 1 or 2 [Enter = 1]:
if "%MODEPICK%"=="2" set MODE=--full
if not "%MODEPICK%"=="2" set MODE=--light
echo.
echo Mining to : %ADDR%
echo Threads   : %THREADS%   Mode: %MODE%
echo Ctrl+C stops mining ONLY - your node keeps running.
echo Leave seed + this window open. Watch for BLOCK FOUND lines.
echo.
pause
"%~dp0..\miner\kat-miner.exe" --address "%ADDR%" --threads %THREADS% %MODE% --rpcport 19332 --cookie "%DATADIR%\testnet3\.cookie"
echo.
echo Mining stopped. Node is still running.
echo Check earnings: 9-CHECK-EARNINGS.bat
pause
