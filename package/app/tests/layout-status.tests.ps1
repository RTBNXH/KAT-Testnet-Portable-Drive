# Offline tests for app\layout-status.ps1 - pure math, no window.
# Run on Windows:  powershell -File package\app\tests\layout-status.tests.ps1
# Regression for KAT-2026-068: fullscreen tiny top-left, empty right,
# "13,946.625 KA" clipped T, immature 532.125, resize clipping.
# Sizes mirror the Pi-wallet layout lessons (small, design, fullscreen,
# ultrawide) so desktop and Pi share the same regression set.
$ErrorActionPreference = 'Stop'
. (Join-Path (Split-Path $PSScriptRoot -Parent) 'layout-status.ps1')
$script:n = 0
function Assert([string]$Name, [bool]$Cond) {
  if (-not $Cond) { throw "FAIL: $Name" }
  $script:n++; Write-Host "ok $Name"
}
function Near([double]$A, [double]$B) { return ([Math]::Abs($A - $B) -lt 0.01) }

# design size: scale 1, no offset
$s = Get-KatLayoutScale 1100 800
Assert 'design 1100x800 scale 1 centered' ((Near $s.Scale 1.0) -and $s.OffsetX -eq 0 -and $s.OffsetY -eq 0)
# fullscreen 1920x1080: fills height, centered horizontally (no tiny top-left)
$s = Get-KatLayoutScale 1920 1080
Assert 'fullscreen 1920x1080 scale 1.35' (Near $s.Scale 1.35)
Assert 'fullscreen centered, not top-left' ($s.OffsetX -gt 200 -and $s.OffsetY -eq 0)
Assert 'fullscreen content fills height' (Near (800 * $s.Scale) 1080)
# 2560x1440 + ultrawide 3440x1440
$s = Get-KatLayoutScale 2560 1440
Assert '1440p scale 1.8 centered' ((Near $s.Scale 1.8) -and $s.OffsetX -gt 0)
$s = Get-KatLayoutScale 3440 1440
Assert 'ultrawide scale by height, centered' ((Near $s.Scale 1.8) -and $s.OffsetX -gt 700)
# minimum window + small/Pi-class sizes shrink, never negative/clipped math
$s = Get-KatLayoutScale 1040 780
Assert 'minimum 1040x780 scales down slightly' ($s.Scale -lt 1.0 -and $s.Scale -gt 0.9)
$s = Get-KatLayoutScale 800 480
Assert 'small 800x480 (Pi class) clamped readable' ($s.Scale -ge 0.65 -and $s.OffsetX -ge 0 -and $s.OffsetY -ge 0)
$s = Get-KatLayoutScale 0 0
Assert 'degenerate size falls back to scale 1' ($s.Scale -eq 1.0)

# scaled bounds: top-level gets offset, nested scales in place
$b = Get-KatScaledBounds @{ X = 378; Y = 354; Width = 698; Height = 234 } 1.35 218 0 $true
Assert 'top-level card scaled + centered offset' ($b.X -eq 728 -and $b.Width -eq 942 -and $b.Height -eq 316)
$b = Get-KatScaledBounds @{ X = 152; Y = 48; Width = 200; Height = 34 } 1.35 218 0 $false
Assert 'nested stat scaled in place, no offset' ($b.X -eq 205 -and $b.Width -eq 270)
$b = Get-KatScaledBounds @{ X = 0; Y = 0; Width = 1; Height = 1 } 0.65 0 0 $false
Assert 'tiny control never zero-size' ($b.Width -ge 1 -and $b.Height -ge 1)

# balance fit: Ivan's exact values, full KAT visible in 196px stat
Assert 'balance format keeps full KAT unit' ((Format-KatBalance 13946.625) -eq '13,946.625 KAT')
Assert 'immature format keeps full KAT unit' ((Format-KatBalance 532.125) -eq '532.125 KAT')
$fit = Get-KatFitFontSize '13,946.625 KAT' 196 20
Assert 'spendable shrinks below 20pt to fit 196px (no clipped T)' ($fit -lt 20 -and $fit -ge 10)
Assert 'fitted estimate actually fits' ((14 * 0.72 * $fit) -le 196)
Assert 'short value keeps base size' ((Get-KatFitFontSize '12.2 H/s' 170 20) -eq 20)
Assert 'mempool stat fits its 200px box' ((Get-KatFitFontSize '3 tx - 1.5 KB' 200 20) -le 20)
Assert 'huge balance still floors at readable 10pt' ((Get-KatFitFontSize '1,234,567.890 KAT' 120 20) -ge 10)

Write-Host "ALL $script:n layout-status tests passed"
