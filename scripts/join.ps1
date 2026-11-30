<#
  PassPad friend side (Windows). Run it through JOIN-PassPad.cmd.
  Installs and starts Tailscale if needed, shows your Tailscale address (send it to the host once),
  waits for the host's PassPad and opens the page. Nothing here closes the window silently: every
  problem says what to do, retries, and can be reported.
#>
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$Root = Split-Path -Parent $PSScriptRoot
$Saved = Join-Path $Root 'join.txt'
$LogDir = Join-Path $Root 'logs'
$LogFile = Join-Path $LogDir 'join.log'
. (Join-Path $PSScriptRoot 'ui.ps1')

$Version = ''
try { $Version = (Get-Content (Join-Path $Root 'package.json') -Raw | ConvertFrom-Json).version } catch { }

function Fail([string]$Text) {
  Bad $Text
  Write-Host ''
  try { Stop-Transcript | Out-Null } catch { }
  Send-ProblemReport $Text $LogFile 'join'
  Close-Window
  exit 1
}

try { New-Item -ItemType Directory -Force $LogDir | Out-Null; Start-Transcript -Path $LogFile -Append | Out-Null } catch { }
trap {
  Fail "Unexpected error: $($_.Exception.Message) (line $($_.InvocationInfo.ScriptLineNumber))"
}

Banner 'join a friend' $Version

Step 'Tailscale (the private link to the host)'
$ts = Connect-Tailscale 'Use the account the host invited you with.'
Card 'Your Tailscale address' @($ts.Ip, 'Send it to the host once; they type it in.')

Step 'The host'
$hostIp = ''
if (Test-Path $Saved) { $hostIp = "$(Get-Content $Saved -Raw)".Trim() }
if ($hostIp -notmatch '^\d{1,3}(\.\d{1,3}){3}$') {
  do { $hostIp = (Ask "Host's Tailscale address (starts with 100.):").Trim() } until ($hostIp -match '^\d{1,3}(\.\d{1,3}){3}$')
  Set-Content $Saved $hostIp -Encoding ASCII
} else {
  Good "Saved host: $hostIp"
  Hint 'Wrong host? Delete join.txt next to this file and run again.'
}

$url = "http://$($hostIp):3000"
<# 200 = ready, 403 = the host has not added this laptop's address, 0 = not reachable. #>
function Get-HostStatus {
  try { return [int](Invoke-WebRequest $url -UseBasicParsing -TimeoutSec 4).StatusCode } catch {
    if ($_.Exception.Response) { return [int]$_.Exception.Response.StatusCode }
    return 0
  }
}
if ((Get-HostStatus) -eq 403) {
  $ok = Wait-Until { (Get-HostStatus) -ne 403 } "The host's PassPad is running but has not added you yet." @(
    "Send the host your address: $($ts.Ip)",
    'They run START-PassPad.cmd setup and add it. This window carries on by itself.'
  ) 40 5
  if (-not $ok) { Fail 'The host has not added this laptop yet.' }
}
$ok = Wait-Until { (Get-HostStatus) -eq 200 } "The host's PassPad is not answering yet." @(
  'Ask the host to start START-PassPad.cmd and keep its window open.',
  'Both laptops need Tailscale connected (icon by the clock).'
) 20 3
if (-not $ok) { Fail "Could not reach the host's PassPad at $url." }

$ping = (Invoke-Native $ts.Exe @('ping', '--c', '3', $hostIp)).Out
if ($ping -match 'via DERP') {
  Warn 'Connected, but through a relay: expect extra delay.'
  Hint 'Restarting Tailscale on both laptops often fixes it.'
} else { Good 'Direct connection to the host' }

Step 'Opening PassPad'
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
try { Stop-Transcript | Out-Null } catch { }
Start-Sleep 5
