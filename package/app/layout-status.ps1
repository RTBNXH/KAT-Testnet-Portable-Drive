# KAT responsive layout math (KAT-2026-068). Pure functions, dot-sourced
# by kat-app.ps1; the WinForms scaler there applies these to every
# control from its captured design bounds.
#
# Root cause fixed: the app was a fixed 1100x800 design with no resize
# handling, so fullscreen/maximize left it tiny in the top-left with
# empty space right/bottom, and fixed-width 20pt stat values clipped
# ("13,946.625 KA" - the T cut off). Same lesson as the Pi wallet:
# design once, scale uniformly to the window, center, never clip a
# balance - shrink the font to fit instead.
# Testnet only - display layout, no chain/wallet behavior.

$script:KatDesignWidth = 1100
$script:KatDesignHeight = 800

# Uniform scale to fit the client area, centered. Clamped so a tiny
# window stays readable (scroll/min-size handles the rest) and a huge
# monitor does not blow text past usefulness.
function Get-KatLayoutScale([double]$ClientWidth, [double]$ClientHeight) {
  if ($ClientWidth -le 0 -or $ClientHeight -le 0) {
    return @{ Scale = 1.0; OffsetX = 0; OffsetY = 0 }
  }
  $scale = [Math]::Min($ClientWidth / $script:KatDesignWidth,
                       $ClientHeight / $script:KatDesignHeight)
  $scale = [Math]::Max(0.65, [Math]::Min(2.5, $scale))
  return @{
    Scale = $scale
    OffsetX = [int][Math]::Max(0, ($ClientWidth - $script:KatDesignWidth * $scale) / 2)
    OffsetY = [int][Math]::Max(0, ($ClientHeight - $script:KatDesignHeight * $scale) / 2)
  }
}

# Scaled bounds for one control from its DESIGN bounds. Top-level
# controls also get the centering offset; nested controls scale in
# place inside their (already scaled) parent.
function Get-KatScaledBounds($Orig, [double]$Scale, [int]$OffsetX, [int]$OffsetY, [bool]$TopLevel) {
  $ox = if ($TopLevel) { $OffsetX } else { 0 }
  $oy = if ($TopLevel) { $OffsetY } else { 0 }
  return @{
    X = [int][Math]::Round($Orig.X * $Scale) + $ox
    Y = [int][Math]::Round($Orig.Y * $Scale) + $oy
    Width = [Math]::Max(1, [int][Math]::Round($Orig.Width * $Scale))
    Height = [Math]::Max(1, [int][Math]::Round($Orig.Height * $Scale))
  }
}

# Font size that fits $Text in $WidthPx at design scale, estimated from
# Segoe UI bold advance (~0.72em average for Segoe UI bold digits/KAT (Ivan's clipped
# 13,946.625 KAT in 196px at 20pt proves narrower estimates wrong)). The UI also
# measures with TextRenderer and only ever shrinks further, so a
# balance is never clipped - worst case it renders smaller.
function Get-KatFitFontSize([string]$Text, [double]$WidthPx, [double]$BaseSize) {
  if (-not $Text -or $WidthPx -le 0) { return $BaseSize }
  $estWidth = $Text.Length * 0.72 * $BaseSize
  if ($estWidth -le $WidthPx) { return $BaseSize }
  $fit = $BaseSize * $WidthPx / $estWidth
  return [Math]::Max(10.0, [Math]::Floor($fit * 2) / 2)
}

# Balance text: full KAT unit always present; grouping kept. Fitting
# is the font's job (above), never truncation of the unit.
function Format-KatBalance([double]$Kat) {
  return ('{0:N3} KAT' -f $Kat)
}
