# KAT TESTNET STOP-EVERYTHING (v22) - same safe stop as the app.
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path (Split-Path $PSScriptRoot -Parent) 'app\stop-all.ps1')
exit $LASTEXITCODE
