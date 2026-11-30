<#
  PassPad friend side (Windows). Run it through JOIN-PassPad.cmd.
  Installs Tailscale if needed, shows your Tailscale address (send it to the host once),
  checks the link to the host and opens the PassPad page.
#>
$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
$Saved = Join-Path $Root 'join.txt'
. (Join-Path $PSScriptRoot 'ui.ps1')

function Fail([string]$Text) { Bad $Text; Close-Window; exit 1 }

$Version = ''
try { $Version = (Get-Content (Join-Path $Root 'package.json') -Raw | ConvertFrom-Json).version } catch { }
Banner 'join a friend' $Version

Step 'Tailscale (the private link to the host)'
$ts = (Get-Command tailscale.exe -ErrorAction SilentlyContinue).Source
if (-not $ts) { $ts = Join-Path $env:ProgramFiles 'Tailscale\tailscale.exe' }
if (-not (Test-Path $ts)) {
  if (Get-Command winget.exe -ErrorAction SilentlyContinue) {
    Warn 'Installing Tailscale. Windows may ask for permission: click Yes.'
    winget install --id Tailscale.Tailscale -e --silent --accept-package-agreements --accept-source-agreements | Out-Host
  }
  if (-not (Test-Path $ts)) { Start-Process 'https://tailscale.com/download/windows'; Fail 'Install Tailscale from the page that opened, then run this again.' }
}
$me = (& $ts ip -4 2>$null | Select-Object -First 1)
if (-not $me) {
  Warn 'Sign in to Tailscale in the browser window that opens.'
  Start-Process $ts -ArgumentList 'up' -WindowStyle Hidden
  for ($i = 0; $i -lt 120 -and -not $me; $i++) { Start-Sleep 2; $me = (& $ts ip -4 2>$null | Select-Object -First 1) }
  if (-not $me) { Fail 'Tailscale is not signed in yet.' }
}
Good 'Signed in'
Card 'Your Tailscale address' @($me, 'Send it to the host once; they type it in.')

Step 'The host'
$hostIp = ''
if (Test-Path $Saved) { $hostIp = "$(Get-Content $Saved -Raw)".Trim() }
if (-not $hostIp) {
  do { $hostIp = (Ask "Host's Tailscale address (starts with 100.):").Trim() } until ($hostIp -match '^\d{1,3}(\.\d{1,3}){3}$')
  Set-Content $Saved $hostIp -Encoding ASCII
} else {
  Good "Saved host: $hostIp"
  Hint 'Wrong host? Delete join.txt next to this file and run again.'
}

$ping = (& $ts ping --c 3 $hostIp 2>&1) -join ' '
if ($ping -match 'via DERP') {
  Warn 'Connected, but through a relay: expect extra delay.'
  Hint 'Restarting Tailscale on both laptops often fixes it.'
} elseif ($ping -match 'pong') { Good 'Direct connection to the host' }
else { Warn 'The host is not reachable yet. Is PassPad running on their side?' }

Step 'Opening PassPad'
$url = "http://$($hostIp):3000"
# Chrome or Edge first: they can vibrate the controller (rumble); Firefox mostly cannot.
$browsers = @(
  "$env:ProgramFiles\Google\Chrome\Application\chrome.exe",
  "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe",
  "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe",
  "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe",
  "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe",
  "$env:ProgramFiles\Mozilla Firefox\firefox.exe",
  "${env:ProgramFiles(x86)}\Mozilla Firefox\firefox.exe"
)
$browser = $browsers | Where-Object { Test-Path $_ } | Select-Object -First 1
if ($browser) { Start-Process $browser $url } else { Start-Process $url }
Card 'Ready' @($url, 'Plug in your controller and press a button on it.')
Start-Sleep 5
