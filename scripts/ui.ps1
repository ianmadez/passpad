<#
  PassPad console look, shared by start-host.ps1 and join.ps1 (dot-sourced).
  "Night Drive" like the page: near-black, one coral accent, quiet grey for detail.
  Uses 24-bit colour where the console supports it (Windows 10+), else the nearest of the 16
  classic colours. Source stays ASCII: Windows PowerShell 5.1 misreads UTF-8 files without a BOM,
  so every symbol is built from its code point.
#>

try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }
$script:Esc = [char]27
$script:Vt = $false
try { $script:Vt = [bool]$Host.UI.SupportsVirtualTerminal } catch { }

$script:Sym = @{
  Bar   = [string][char]0x258C   # left half block
  Line  = [string][char]0x2500
  Dot   = [string][char]0x25C6   # diamond
  Ok    = [string][char]0x2713
  Warn  = '!'
  Bad   = [string][char]0x2715
  Arrow = [string][char]0x203A
  TL    = [string][char]0x256D; TR = [string][char]0x256E; BL = [string][char]0x2570; BR = [string][char]0x256F
  V     = [string][char]0x2502
}

# Name -> 24-bit colour and the classic fallback.
$script:Palette = @{
  Accent = @(255, 90, 60, 'Red')
  Fg     = @(242, 239, 233, 'White')
  Muted  = @(154, 151, 163, 'DarkGray')
  Ok     = @(67, 217, 163, 'Green')
  Warn   = @(255, 194, 75, 'Yellow')
  Bad    = @(255, 59, 92, 'Red')
  Info   = @(120, 190, 255, 'Cyan')
}

$script:ClassicNames = @('Black', 'DarkBlue', 'DarkGreen', 'DarkCyan', 'DarkRed', 'DarkMagenta', 'DarkYellow', 'Gray', 'DarkGray', 'Blue', 'Green', 'Cyan', 'Red', 'Magenta', 'Yellow', 'White')

<# Writes one piece of text in a palette colour (or a classic console colour name). #>
function Paint([string]$Text, [string]$Color = 'Fg', [switch]$NoNewline, [switch]$Bold) {
  $p = $script:Palette[$Color]
  if ($p -and $script:Vt) {
    $b = ''
    if ($Bold) { $b = "$($script:Esc)[1m" }
    Write-Host "$b$($script:Esc)[38;2;$($p[0]);$($p[1]);$($p[2])m$Text$($script:Esc)[0m" -NoNewline:$NoNewline
    return
  }
  $fallback = 'Gray'
  if ($p) { $fallback = $p[3] } elseif ($script:ClassicNames -contains $Color) { $fallback = $Color }
  Write-Host $Text -ForegroundColor $fallback -NoNewline:$NoNewline
}

$script:StepCount = 0

<# Title card: brand, what this window does, and the version. #>
function Banner([string]$Subtitle = 'share your PS5 with friends, from the browser', [string]$Version = '') {
  if (-not $Subtitle) { $Subtitle = 'share your PS5 with friends, from the browser' }
  Clear-Host
  $script:StepCount = 0
  Write-Host ''
  Paint "  $($script:Sym.Bar) " Accent -NoNewline
  Paint 'PASS' Fg -NoNewline -Bold
  Paint 'PAD' Accent -NoNewline -Bold
  if ($Version) { Paint "   v$Version" Muted } else { Write-Host '' }
  Paint "  $($script:Sym.Bar) " Accent -NoNewline
  Paint $Subtitle Muted
  Paint ('  ' + ($script:Sym.Line * 58)) Muted
}

# Same names the scripts always used, so every call site keeps working.
function Say([string]$Text, [string]$Color = 'Gray') {
  $map = @{ Gray = 'Muted'; DarkGray = 'Muted'; White = 'Fg'; Green = 'Ok'; Yellow = 'Warn'; Red = 'Bad'; Cyan = 'Info' }
  $c = $Color
  if ($map.ContainsKey($Color)) { $c = $map[$Color] }
  Paint $Text $c
}

<# A numbered section heading: 01  Getting Bun. #>
function Step([string]$Text) {
  $script:StepCount++
  Write-Host ''
  Paint ('  ' + $script:StepCount.ToString('00') + '  ') Accent -NoNewline -Bold
  Paint $Text Fg -Bold
}

function Good([string]$Text) { Paint "      $($script:Sym.Ok)  " Ok -NoNewline; Paint $Text Fg }
function Warn([string]$Text) { Paint "      $($script:Sym.Warn)  " Warn -NoNewline; Paint $Text Warn }
function Hint([string]$Text) { Paint "         $Text" Muted }

<# A prompt in the theme; returns what was typed. #>
function Ask([string]$Prompt) {
  Paint "      $($script:Sym.Arrow) " Accent -NoNewline
  Paint "$Prompt " Fg -NoNewline
  return (Read-Host)
}

function Close-Window {
  Write-Host ''
  Paint '  Press Enter to close' Muted -NoNewline
  [void](Read-Host)
}

<# A boxed card for the one thing to remember (the address friends open, your own address). #>
function Card([string]$Title, [string[]]$Lines, [string]$Color = 'Ok') {
  $width = [Math]::Max($Title.Length, ($Lines | Measure-Object -Property Length -Maximum).Maximum) + 4
  Write-Host ''
  Paint ("  $($script:Sym.TL)" + ($script:Sym.Line * $width) + $script:Sym.TR) $Color
  Paint "  $($script:Sym.V)  " $Color -NoNewline; Paint $Title.PadRight($width - 2) $Color -NoNewline -Bold; Paint $script:Sym.V $Color
  foreach ($l in $Lines) {
    Paint "  $($script:Sym.V)  " $Color -NoNewline; Paint $l.PadRight($width - 2) Fg -NoNewline; Paint $script:Sym.V $Color
  }
  Paint ("  $($script:Sym.BL)" + ($script:Sym.Line * $width) + $script:Sym.BR) $Color
}

<# The red line used before a failure report. #>
function Bad([string]$Text) { Write-Host ''; Paint "  $($script:Sym.Bad)  " Bad -NoNewline -Bold; Paint $Text Bad }
