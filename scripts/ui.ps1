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

# ---------------------------------------------------------------- running other programs safely

<#
  Runs a program and returns @{ Out; Code }. Windows PowerShell 5.1 turns any stderr line from a
  program into a fatal error under $ErrorActionPreference = 'Stop' (that is what closed the window
  when Tailscale was not running), so the preference is relaxed for the call and stderr is kept.
#>
function Invoke-Native([string]$Exe, [string[]]$Arguments = @()) {
  $old = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try {
    $out = & $Exe @Arguments 2>&1 | ForEach-Object { "$_" }
    return @{ Out = ($out -join "`n"); Code = $LASTEXITCODE }
  } catch {
    return @{ Out = "$($_.Exception.Message)"; Code = -1 }
  } finally {
    $ErrorActionPreference = $old
  }
}

<#
  Waits for something to be ready instead of giving up: says what is wrong and how to fix it, then
  retries on its own. After $Tries attempts it asks whether to keep trying. $true once ready,
  $false if the person chose to quit.
#>
function Wait-Until([scriptblock]$Check, [string]$Problem, [string[]]$Fix = @(), [int]$Tries = 10, [int]$Delay = 3) {
  $told = $false
  while ($true) {
    for ($i = 1; $i -le $Tries; $i++) {
      $ready = $false
      try { $ready = [bool](& $Check) } catch { $ready = $false }
      if ($ready) {
        if ($told) { Write-Host '' }
        return $true
      }
      if (-not $told) {
        Warn $Problem
        foreach ($line in $Fix) { if ($line) { Hint $line } }
        $told = $true
      }
      Paint "`r         checking again in $Delay s  ($i/$Tries)   " Muted -NoNewline
      Start-Sleep -Seconds $Delay
    }
    Write-Host ''
    $answer = Ask 'Still not ready. Press Enter to keep trying, or type q to quit:'
    if ($answer -match '^[qQ]') { return $false }
  }
}

<# Runs a network step up to $Tries times with a growing pause, for flaky Wi-Fi or a GitHub hiccup. #>
function Invoke-WithRetry([scriptblock]$Action, [string]$What, [int]$Tries = 4) {
  for ($i = 1; $i -le $Tries; $i++) {
    try { return (& $Action) } catch {
      if ($i -eq $Tries) { throw }
      Warn "$What did not work ($($_.Exception.Message.Trim())). Trying again ($($i + 1)/$Tries)..."
      Start-Sleep -Seconds (3 * $i)
    }
  }
}

# ---------------------------------------------------------------- Tailscale

function Find-Tailscale {
  $cmd = Get-Command tailscale.exe -ErrorAction SilentlyContinue
  if ($cmd) { return $cmd.Source }
  $default = Join-Path $env:ProgramFiles 'Tailscale\tailscale.exe'
  if (Test-Path $default) { return $default }
  return $null
}

<# Running, NeedsLogin, Stopped, Starting, NoState, NeedsMachineAuth, or NotRunning (no service). #>
function Get-TailscaleState([string]$Ts) {
  $r = Invoke-Native $Ts @('status', '--json')
  $start = $r.Out.IndexOf('{')
  if ($start -lt 0) { return 'NotRunning' }
  try { return [string](($r.Out.Substring($start) | ConvertFrom-Json).BackendState) } catch { return 'NotRunning' }
}

function Get-TailscaleIp([string]$Ts) {
  $r = Invoke-Native $Ts @('ip', '-4')
  foreach ($line in ($r.Out -split "`n")) { if ($line.Trim() -match '^100\.\d+\.\d+\.\d+$') { return $line.Trim() } }
  return ''
}

<#
  Downloads the official Tailscale installer and runs it with its own window, so the person sees
  the installer and the Windows "Yes" prompt. (The old silent winget install showed nothing and
  could sit waiting behind the console.) The file must carry a valid Tailscale signature.
#>
function Install-Tailscale {
  Warn 'Tailscale is not installed. Downloading the installer...'
  $exe = Join-Path $env:TEMP 'tailscale-setup-latest.exe'
  try {
    Invoke-WithRetry { Invoke-WebRequest -Uri 'https://pkgs.tailscale.com/stable/tailscale-setup-latest.exe' -OutFile $exe -UseBasicParsing -TimeoutSec 300 } 'Downloading Tailscale' | Out-Null
    $sig = Get-AuthenticodeSignature $exe
    if ($sig.Status -ne 'Valid' -or "$($sig.SignerCertificate.Subject)" -notmatch 'Tailscale') {
      Warn 'The Tailscale download is not signed by Tailscale, so it was not run.'
      Remove-Item $exe -Force -ErrorAction SilentlyContinue
      return
    }
    Good 'Downloaded.'
    Paint '      >> ' Accent -NoNewline
    Paint 'The Tailscale installer is opening. Click Yes on the Windows prompt, then Install.' Fg -Bold
    Hint 'If you do not see it, look for a shield or Tailscale icon on the taskbar.'
    $p = Start-Process $exe -PassThru
    $p.WaitForExit()
    Start-Sleep -Seconds 2
  } catch {
    Warn "Automatic install did not work ($($_.Exception.Message.Trim()))."
  }
}

<#
  Signs in or reconnects. "tailscale up" prints the sign-in link instead of reliably opening it,
  and a hidden window swallowed that link, so it is read from the output, opened and shown here.
#>
function Start-TailscaleLogin([string]$Ts) {
  $app = Join-Path (Split-Path $Ts) 'tailscale-ipn.exe'
  if ((Test-Path $app) -and -not (Get-Process tailscale-ipn -ErrorAction SilentlyContinue)) { Start-Process $app }
  $out = Join-Path $env:TEMP 'passpad-ts-up.out'
  $err = Join-Path $env:TEMP 'passpad-ts-up.err'
  Remove-Item $out, $err -Force -ErrorAction SilentlyContinue
  try {
    Start-Process $Ts -ArgumentList 'up' -WindowStyle Hidden -RedirectStandardOutput $out -RedirectStandardError $err | Out-Null
  } catch { return }
  for ($i = 0; $i -lt 15; $i++) {
    Start-Sleep -Seconds 1
    $text = ''
    foreach ($f in @($out, $err)) { if (Test-Path $f) { $text += (Get-Content $f -Raw -ErrorAction SilentlyContinue) } }
    if ($text -match '(https://login\.tailscale\.com/\S+)') {
      $url = $Matches[1]
      Start-Process $url
      Paint '      >> ' Accent -NoNewline
      Paint 'Sign in to Tailscale on the page that just opened in your browser.' Fg -Bold
      Hint "No page? Open this link yourself: $url"
      return
    }
    if ((Get-TailscaleState $Ts) -eq 'Running') { return }
  }
}

<#
  Makes sure Tailscale is installed, running and signed in: starts it or opens its sign-in page
  when it is not, and waits with clear instructions. Returns @{ Exe; Ip }.
#>
function Connect-Tailscale([string]$AccountHint = '') {
  $ts = Find-Tailscale
  if (-not $ts) {
    Install-Tailscale
    $ts = Find-Tailscale
    if (-not $ts) {
      Start-Process 'https://tailscale.com/download/windows'
      $ok = Wait-Until { Find-Tailscale } 'Tailscale is not installed.' @('Install it from the page that just opened; this window carries on by itself.') 40 5
      if (-not $ok) { Fail 'Tailscale is needed. Install it, then run this again.' }
      $ts = Find-Tailscale
    }
  }

  $state = Get-TailscaleState $ts
  if ($state -eq 'NotRunning') {
    $app = Join-Path (Split-Path $ts) 'tailscale-ipn.exe'
    if (Test-Path $app) { Start-Process $app }
    $ok = Wait-Until { (Get-TailscaleState $ts) -ne 'NotRunning' } 'Tailscale is not running.' @(
      'Starting it for you. If nothing happens, open Tailscale from the Start menu.',
      'Still stuck? Restart the laptop: Tailscale starts with Windows.'
    ) 20 3
    if (-not $ok) { Fail 'Tailscale is not running. Open it from the Start menu, then run this again.' }
    $state = Get-TailscaleState $ts
  }

  if ($state -ne 'Running') {
    Start-TailscaleLogin $ts
    $why = 'Tailscale is switched off (not connected).'
    if ($state -match 'NeedsLogin|NeedsMachineAuth') { $why = 'Tailscale is not signed in.' }
    $ok = Wait-Until { (Get-TailscaleState $ts) -eq 'Running' } $why @(
      'Sign in on the page that opens, or click the Tailscale icon by the clock and choose Connect.',
      $AccountHint
    ) 40 3
    if (-not $ok) { Fail 'Tailscale is not connected. Connect it from the icon by the clock, then run this again.' }
  }

  $script:TsIp = ''
  [void](Wait-Until { $script:TsIp = Get-TailscaleIp $ts; [bool]$script:TsIp } 'Waiting for a Tailscale address...' @() 10 2)
  if (-not $script:TsIp) { Fail 'Tailscale is connected but has no address yet. Restart Tailscale, then run this again.' }
  Good "Tailscale connected ($($script:TsIp))"
  return @{ Exe = $ts; Ip = $script:TsIp }
}

# ---------------------------------------------------------------- problem reports

<# The report relay's address lives in the repo, so it can be switched on or moved without a release. #>
$script:ReportRelayList = 'https://raw.githubusercontent.com/ianmadez/passpad/main/report-relay.txt'
$script:IssuesUrl = 'https://github.com/ianmadez/passpad/issues/new'

<# Reports end up public on GitHub: strip passwords, login URLs and the Windows user and PC names. #>
function Protect-Report([string]$Text) {
  $t = $Text -replace '([a-z]+://)[^@\s/]+@', '$1***@'
  $t = $t -replace '(PASS[A-Z_]*\s*[=:]\s*)\S+', '$1***'
  $t = $t -replace '(?i)(\\Users\\)[^\\\s]+', '$1***'
  if ($env:USERNAME) { $t = $t -replace [regex]::Escape($env:USERNAME), '***' }
  if ($env:COMPUTERNAME) { $t = $t -replace [regex]::Escape($env:COMPUTERNAME), '***' }
  return $t
}

function Get-WebText([string]$Url) {
  # GitHub release assets come back as octet-stream; PS 5.1 then gives .Content as byte[].
  $c = (Invoke-WebRequest -Uri $Url -UseBasicParsing -TimeoutSec 30).Content
  if ($c -is [byte[]]) { return [Text.Encoding]::UTF8.GetString($c) }
  return [string]$c
}

<#
  Something failed: build a report from the log, copy it, and (unless they say no) send it straight
  to the PassPad issue tracker through the relay. If the relay is not set up or is down, the
  pre-filled GitHub issue page opens instead (that one needs a GitHub account).
#>
function Send-ProblemReport([string]$Problem, [string]$LogFile, [string]$Source) {
  $log = ''
  if ($LogFile -and (Test-Path $LogFile)) { $log = (Get-Content $LogFile -Tail 80) -join "`n" }
  $ver = "$Version"
  $report = Protect-Report "PassPad $Source problem: $Problem`nPassPad: $ver`nWindows: $([Environment]::OSVersion.VersionString)`nPowerShell: $($PSVersionTable.PSVersion)`n`n$log"
  try { Set-Clipboard -Value $report; Hint 'The details are copied, in case someone asks for them.' } catch { }
  $answer = Ask 'Send a problem report to the PassPad developer? (Y/n)'
  if ($answer -match '^[nN]') { return }
  $title = "[$Source] $Problem"
  if ($title.Length -gt 110) { $title = $title.Substring(0, 110) }

  $relay = ''
  try { $relay = (Get-WebText $script:ReportRelayList).Trim() } catch { }
  if ($relay -match '^https://\S+$') {
    try {
      $json = @{ title = $title; body = $report; source = $Source; version = $ver } | ConvertTo-Json -Compress
      $res = Invoke-RestMethod -Uri $relay -Method Post -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($json)) -TimeoutSec 20
      if ($res.url) {
        Good "Report sent, thank you. It is here: $($res.url)"
        return
      }
    } catch { }
  }
  Warn 'Could not send it automatically. Opening a pre-filled report on GitHub instead (needs a GitHub account).'
  Add-Type -AssemblyName System.Web
  $fence = '```'
  $body = "**What happened?**`n`n`n**Details**`n$fence`n$($report.Substring(0, [Math]::Min(5000, $report.Length)))`n$fence"
  Start-Process "$($script:IssuesUrl)?title=$([Web.HttpUtility]::UrlEncode($title))&labels=bug&body=$([Web.HttpUtility]::UrlEncode($body))"
}
