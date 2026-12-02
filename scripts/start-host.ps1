<#
  PassPad host starter (Windows 10/11, Windows PowerShell 5.1). Run it through START-PassPad.cmd.

    START-PassPad.cmd            first run: guided setup, then start everything
    START-PassPad.cmd doctor     check Tailscale, the PS5, the firewall and the downloads
    START-PassPad.cmd setup      run the setup questions again
    START-PassPad.cmd update     download the newest PassPad release
    START-PassPad.cmd autostart  start PassPad when Windows starts (run again to turn it off)

  Every download is checked against its published SHA-256 before it is used.
#>
param([string]$Command = 'start')

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'   # Invoke-WebRequest is 10x slower with the progress bar
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$Root = Split-Path -Parent $PSScriptRoot
$Vendor = Join-Path $Root 'vendor'
$ConfigDir = Join-Path $Root 'config'
$EnvFile = Join-Path $ConfigDir 'host.env'
$PresetFile = Join-Path $Root 'passpad.env'
$Port = 3000
$Repo = 'ianmadez/passpad'
$BunVersion = '1.4.5'
$MediamtxVersion = 'v1.21.4'
$TailnetRange = '100.64.0.0/10'

# ---------------------------------------------------------------- output helpers

. (Join-Path $PSScriptRoot 'ui.ps1')
$Version = ''
try { $Version = (Get-Content (Join-Path $Root 'package.json') -Raw | ConvertFrom-Json).version } catch { }
$LogDir = Join-Path $Root 'logs'

function Fail([string]$Text) {
  Bad $Text
  Write-Host ''
  # Everything this window printed is in logs\starter.log: it goes into the report.
  try { Stop-Transcript | Out-Null } catch { }
  Send-ProblemReport $Text (Join-Path $LogDir 'starter.log') 'starter'
  Close-Window
  exit 1
}

# ---------------------------------------------------------------- settings file

function Read-EnvFile([string]$Path) {
  $values = @{}
  if (Test-Path $Path) {
    foreach ($line in Get-Content $Path) {
      if ($line -match '^\s*([A-Z0-9_]+)\s*=\s*(.*?)\s*$') { $values[$Matches[1]] = $Matches[2] }
    }
  }
  return $values
}

function Write-EnvFile([string]$Path, [hashtable]$Values) {
  New-Item -ItemType Directory -Force (Split-Path $Path) | Out-Null
  $lines = @('# PassPad settings, written by START-PassPad.cmd. Keep this file private.')
  foreach ($key in ($Values.Keys | Sort-Object)) { $lines += "$key=$($Values[$key])" }
  Set-Content -Path $Path -Value $lines -Encoding ASCII
  # Only this Windows user may read it (it holds the video publisher password).
  icacls $Path /inheritance:r /grant:r "$($env:USERNAME):(R,W)" | Out-Null
}

function New-Secret {
  $bytes = New-Object byte[] 24
  [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
  return ([Convert]::ToBase64String($bytes) -replace '[+/=]', 'x')
}

# ---------------------------------------------------------------- downloads

function Get-Verified([string]$Url, [string]$Dest, [string]$ExpectedSha) {
  $file = Split-Path $Url -Leaf
  Say "     downloading $file ..." DarkGray
  try {
    Invoke-WithRetry { Invoke-WebRequest -Uri $Url -OutFile $Dest -UseBasicParsing -TimeoutSec 600 } "Downloading $file" | Out-Null
  } catch {
    Fail "Could not download $file. Check this laptop's internet connection, then run START-PassPad.cmd again."
  }
  $actual = (Get-FileHash -Algorithm SHA256 $Dest).Hash.ToLower()
  if ($actual -ne $ExpectedSha.ToLower()) {
    Remove-Item $Dest -Force
    Fail "Download check failed for $file (the file did not match its published fingerprint). Try again later."
  }
}

function Get-Text([string]$Url) {
  try { return (Invoke-WithRetry { Get-WebText $Url } "Reading $(Split-Path $Url -Leaf)") }
  catch { Fail "Could not reach GitHub to read $(Split-Path $Url -Leaf). Check the internet connection, then run again." }
}

function Find-Sha([string]$SumsText, [string]$FileName) {
  foreach ($line in ($SumsText -split "`n")) {
    if ($line -match '^([0-9a-fA-F]{64})\s+\*?(.+?)\s*$' -and $Matches[2] -eq $FileName) { return $Matches[1] }
  }
  Fail "No published fingerprint for $FileName."
}

function Install-Bun {
  $exe = Join-Path $Vendor 'bun\bun.exe'
  if (Test-Path $exe) { return $exe }
  Step 'Getting Bun (runs the PassPad server)'
  $base = "https://github.com/oven-sh/bun/releases/download/bun-v$BunVersion"
  $sums = Get-Text "$base/SHASUMS256.txt"
  $zip = Join-Path $env:TEMP 'passpad-bun.zip'
  Get-Verified "$base/bun-windows-x64.zip" $zip (Find-Sha $sums 'bun-windows-x64.zip')
  $tmp = Join-Path $env:TEMP 'passpad-bun'
  Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
  Expand-Archive $zip $tmp -Force
  New-Item -ItemType Directory -Force (Split-Path $exe) | Out-Null
  Copy-Item (Get-ChildItem $tmp -Recurse -Filter bun.exe | Select-Object -First 1).FullName $exe
  Remove-Item $zip, $tmp -Recurse -Force
  Good 'Bun ready'
  return $exe
}

function Install-Mediamtx {
  $exe = Join-Path $Vendor 'mediamtx\mediamtx.exe'
  if (Test-Path $exe) { return $exe }
  Step 'Getting MediaMTX (sends the video to your friends)'
  $base = "https://github.com/bluenviron/mediamtx/releases/download/$MediamtxVersion"
  $name = "mediamtx_$($MediamtxVersion)_windows_amd64.zip"
  $sums = Get-Text "$base/checksums.sha256"
  $zip = Join-Path $env:TEMP $name
  Get-Verified "$base/$name" $zip (Find-Sha $sums $name)
  New-Item -ItemType Directory -Force (Split-Path $exe) | Out-Null
  Expand-Archive $zip (Split-Path $exe) -Force
  Remove-Item $zip -Force
  Good 'MediaMTX ready'
  return $exe
}

function Install-Chiaki {
  $exe = Join-Path $Vendor 'chiaki\chiaki.exe'
  if (Test-Path $exe) { return $exe }
  Step 'Getting chiaki-ng (talks to the PS5; PassPad build)'
  $base = "https://github.com/$Repo/releases/latest/download"
  $name = 'chiaki-ng-passpad-win64.zip'
  try { $sha = ((Get-Text "$base/$name.sha256") -split '\s+')[0] }
  catch { Fail "Could not find the chiaki-ng download on GitHub ($Repo releases). Ask whoever sent you PassPad to publish a release." }
  $zip = Join-Path $env:TEMP $name
  Get-Verified "$base/$name" $zip $sha
  $dir = Split-Path $exe
  New-Item -ItemType Directory -Force $dir | Out-Null
  Expand-Archive $zip $dir -Force
  Remove-Item $zip -Force
  $found = Get-ChildItem $dir -Recurse -Filter chiaki.exe | Select-Object -First 1
  if (-not $found) { Fail 'The chiaki-ng download did not contain chiaki.exe.' }
  if ($found.DirectoryName -ne $dir) {
    Get-ChildItem $found.DirectoryName | Move-Item -Destination $dir -Force
  }
  Good 'chiaki-ng ready'
  return $exe
}

# ---------------------------------------------------------------- Tailscale

function Ensure-Tailscale {
  Step 'Tailscale (the private link between you and your friends)'
  return (Connect-Tailscale 'Use the account your friends were invited to.')
}

# ---------------------------------------------------------------- PS5

function Find-PS5([string]$Target = '') {
  # PlayStation discovery: a "SRCH" on UDP 9302 makes a PS5 answer, awake or in rest mode.
  # Broadcast finds any PS5 on the network; a target address asks just that one.
  $udp = New-Object Net.Sockets.UdpClient
  try {
    $udp.EnableBroadcast = $true
    $udp.Client.ReceiveTimeout = 2500
    $msg = [Text.Encoding]::ASCII.GetBytes("SRCH * HTTP/1.1`ndevice-discovery-protocol-version:00030010`n")
    $to = [Net.IPAddress]::Broadcast
    if ($Target) { $to = [Net.IPAddress]::Parse($Target) }
    [void]$udp.Send($msg, $msg.Length, (New-Object Net.IPEndPoint $to, 9302))
    $from = New-Object Net.IPEndPoint ([Net.IPAddress]::Any), 0
    $reply = [Text.Encoding]::ASCII.GetString($udp.Receive([ref]$from))
    $name = if ($reply -match 'host-name:(.+)') { $Matches[1].Trim() } else { 'PS5' }
    return @{ Ip = $from.Address.ToString(); Name = $name; Awake = ($reply -match '200 Ok') }
  } catch {
    return $null
  } finally {
    $udp.Close()
  }
}

function Test-Ipv4([string]$Text) { return $Text -match '^\d{1,3}(\.\d{1,3}){3}$' }

<# Before starting: is the PS5 there? Follows it if the router gave it a new address. #>
function Ensure-PS5([hashtable]$Cfg) {
  $ip = $Cfg['PS5_HOST_IP']
  if (Find-PS5 $ip) { Good "PS5 answers at $ip"; return }
  $script:Ps5 = Find-PS5
  if (-not $script:Ps5) {
    $ok = Wait-Until { $script:Ps5 = Find-PS5; [bool]$script:Ps5 } 'The PS5 is not answering on the network.' @(
      'Turn it on, or use rest mode with "Stay connected to the internet" on',
      '(PS5: Settings > System > Power Saving > Features Available in Rest Mode).',
      'The PS5 and this laptop must be on the same home network.'
    ) 10 3
    if (-not $ok) { Warn 'Starting anyway. Press "Connect PS5" on the page once the PS5 is on.'; return }
  }
  if ($script:Ps5.Ip -ne $ip) {
    $Cfg['PS5_HOST_IP'] = $script:Ps5.Ip
    Write-EnvFile $EnvFile $Cfg
    Good "The PS5 moved to $($script:Ps5.Ip); settings updated"
  } else { Good "PS5 answers at $ip" }
}

<# Ports PassPad needs: the page (3000), and MediaMTX's RTSP, WebRTC, API and video ports. #>
function Get-BusyPorts {
  $busy = @()
  foreach ($p in @($Port, 8554, 8889, 9997)) {
    $c = Get-NetTCPConnection -LocalPort $p -State Listen -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($c) { $busy += [pscustomobject]@{ Port = $p; Proc = (Get-Process -Id $c.OwningProcess -ErrorAction SilentlyContinue) } }
  }
  $u = Get-NetUDPEndpoint -LocalPort 8189 -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($u) { $busy += [pscustomobject]@{ Port = 8189; Proc = (Get-Process -Id $u.OwningProcess -ErrorAction SilentlyContinue) } }
  return , $busy
}

function Ensure-PortsFree {
  $busy = Get-BusyPorts
  if ($busy.Count -eq 0) { return }
  $ours = @($busy | Where-Object { $_.Proc -and $_.Proc.Path -and $_.Proc.Path.StartsWith($Vendor, [StringComparison]::OrdinalIgnoreCase) })
  if ($ours.Count -gt 0) {
    Warn 'PassPad is already running (another window, or one that did not close properly).'
    $answer = Ask 'Close that one and start fresh? (Y/n)'
    if ($answer -match '^[nN]') { Fail 'PassPad is already running. Close the other PassPad window, then try again.' }
    $ours | ForEach-Object { Stop-Process -Id $_.Proc.Id -Force -ErrorAction SilentlyContinue }
    Start-Sleep -Seconds 2
  }
  $others = @(Get-BusyPorts)
  if ($others.Count -eq 0) { Good 'Ports free'; return }
  $names = ($others | ForEach-Object { "$($_.Port) ($(if ($_.Proc) { $_.Proc.ProcessName } else { 'unknown' }))" }) -join ', '
  $ok = Wait-Until { (Get-BusyPorts).Count -eq 0 } "Another program is using ports PassPad needs: $names." @(
    'Close that program; this window carries on by itself once the ports are free.'
  ) 10 3
  if (-not $ok) { Fail "Ports in use by another program: $names." }
  Good 'Ports free'
}

# ---------------------------------------------------------------- setup questions

function Run-Setup([hashtable]$Cfg, [hashtable]$Ts) {
  Step 'A few questions (only the first time)'
  $preset = Read-EnvFile $PresetFile
  foreach ($key in $preset.Keys) { if (-not $Cfg[$key]) { $Cfg[$key] = $preset[$key] } }

  # Friends
  if (-not $Cfg['GUESTS']) {
    Say ''
    Say '     Which friends may join? Each friend opens the Tailscale app and reads their address' White
    Say '     (it starts with 100.). Type one address, press Enter, repeat. Empty line when done (max 4).' White
    $list = @()
    while ($list.Count -lt 4) {
      $entry = (Ask "Friend $($list.Count + 1) Tailscale address:").Trim()
      if (-not $entry) { break }
      if (Test-Ipv4 $entry) { $list += $entry } else { Warn 'That does not look like an address like 100.101.102.103' }
    }
    if ($list.Count -eq 0) { Fail 'PassPad needs at least one friend address.' }
    $Cfg['GUESTS'] = ($list -join ',')
  }
  Good "Friends allowed: $($Cfg['GUESTS'])"

  # PS5
  if (-not $Cfg['PS5_HOST_IP']) {
    Say '     Looking for the PS5 on your network (turn it on if it is off) ...' DarkGray
    $ps5 = Find-PS5
    if ($ps5) {
      $Cfg['PS5_HOST_IP'] = $ps5.Ip
      Good "Found $($ps5.Name) at $($ps5.Ip)"
    } else {
      Say '     Could not find it automatically. On the PS5: Settings > Network > View Connection Status > IPv4 Address.' White
      do { $ip = (Ask 'PS5 IP address:').Trim() } until (Test-Ipv4 $ip)
      $Cfg['PS5_HOST_IP'] = $ip
    }
  }

  $Cfg['HOST_TAILSCALE_IP'] = $Ts.Ip
  if (-not $Cfg['CONSOLE']) { $Cfg['CONSOLE'] = 'chiaki' }
  if (-not $Cfg['TURN_MINUTES']) { $Cfg['TURN_MINUTES'] = '15' }
  if (-not $Cfg['STREAM_RESOLUTION']) { $Cfg['STREAM_RESOLUTION'] = '1080p' }
  if (-not $Cfg['MEDIAMTX_API_USER']) { $Cfg['MEDIAMTX_API_USER'] = 'passpad-api' }
  if (-not $Cfg['MEDIAMTX_API_PASS']) { $Cfg['MEDIAMTX_API_PASS'] = New-Secret }
  Write-EnvFile $EnvFile $Cfg

  $answer = Ask 'Put a PassPad shortcut on the desktop? (Y/n)'
  if ($answer -notmatch '^[nN]') { New-Shortcut ([Environment]::GetFolderPath('Desktop')) }
  return $Cfg
}

function New-Shortcut([string]$Folder) {
  $shell = New-Object -ComObject WScript.Shell
  $link = $shell.CreateShortcut((Join-Path $Folder 'PassPad.lnk'))
  $link.TargetPath = Join-Path $Root 'START-PassPad.cmd'
  $link.WorkingDirectory = $Root
  $link.IconLocation = "$env:SystemRoot\System32\joy.cpl,0"
  $link.Description = 'Share the PS5 with friends'
  $link.Save()
  Good "Shortcut added: $Folder\PassPad.lnk"
}

# ---------------------------------------------------------------- firewall

$RuleGroup = 'PassPad'

function Test-Firewall {
  $found = $false
  try { $found = [bool](Get-NetFirewallRule -Group $RuleGroup -ErrorAction SilentlyContinue) } catch { }
  if ($found) { return $true }
  # Fallback: the NetSecurity cmdlets fail on some PCs (broken WMI, antivirus-managed firewall)
  # even when the rules exist, which made the starter stop with rules already in place.
  $r = Invoke-Native 'netsh.exe' @('advfirewall', 'firewall', 'show', 'rule', 'name=PassPad page (Tailscale only)')
  return ($r.Code -eq 0 -and $r.Out -match 'PassPad page')
}

function Ensure-Firewall([string]$BunExe, [string]$MediamtxExe) {
  if (Test-Firewall) { return }
  Step 'Firewall: letting only Tailscale friends in'
  Say '     Windows will ask for permission once: click Yes.' Yellow
  # Allow the two ports from the tailnet only, and block both programs from everything else
  # (a block rule wins over any "allow" someone clicks in a Windows prompt later).
  # The elevated window is hidden, so its errors go to a file and are shown here. Paths are quoted
  # with '' doubling: a ' in the Windows user name used to break the whole script silently.
  $errFile = Join-Path $env:TEMP 'passpad-firewall-error.txt'
  Remove-Item $errFile -Force -ErrorAction SilentlyContinue
  $BunExe = $BunExe -replace "'", "''"
  $MediamtxExe = $MediamtxExe -replace "'", "''"
  $script = @"
`$ErrorActionPreference = 'Stop'
try {
`$g = '$RuleGroup'
New-NetFirewallRule -Group `$g -DisplayName 'PassPad page (Tailscale only)' -Direction Inbound -Protocol TCP -LocalPort $Port -RemoteAddress $TailnetRange -Action Allow | Out-Null
New-NetFirewallRule -Group `$g -DisplayName 'PassPad video (Tailscale only)' -Direction Inbound -Protocol UDP -LocalPort 8189 -RemoteAddress $TailnetRange -Action Allow | Out-Null
foreach (`$p in @('$BunExe', '$MediamtxExe')) {
  New-NetFirewallRule -Group `$g -DisplayName "PassPad block non-Tailscale (`$([IO.Path]::GetFileName(`$p)))" -Direction Inbound -Program `$p -RemoteAddress @('0.0.0.0-100.63.255.255', '100.128.0.0-255.255.255.255') -Action Block | Out-Null
}
} catch { Set-Content -Path '$($errFile -replace "'", "''")' -Value "`$(`$_.Exception.Message)" -Encoding UTF8 }
"@
  $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($script))
  try {
    Start-Process powershell.exe -Verb RunAs -Wait -WindowStyle Hidden -ArgumentList "-NoProfile -EncodedCommand $encoded"
  } catch {
    Fail 'The firewall step needs permission. Run START-PassPad.cmd again and click Yes.'
  }
  if (Test-Firewall) { Good 'Firewall rules added'; return }
  $why = 'no error was reported'
  if (Test-Path $errFile) { $why = (Get-Content $errFile -Raw).Trim() }
  Warn "Could not add the firewall rules. Windows said: $why"
  Hint 'Friends may not reach you until these exist. Fix: open PowerShell as administrator and run'
  Hint "New-NetFirewallRule -Group PassPad -DisplayName 'PassPad page (Tailscale only)' -Direction Inbound -Protocol TCP -LocalPort $Port -RemoteAddress $TailnetRange -Action Allow"
  Hint "New-NetFirewallRule -Group PassPad -DisplayName 'PassPad video (Tailscale only)' -Direction Inbound -Protocol UDP -LocalPort 8189 -RemoteAddress $TailnetRange -Action Allow"
  Hint 'PassPad carries on now.'
}

# ---------------------------------------------------------------- chiaki-ng pairing

function Ensure-Paired([string]$ChiakiExe) {
  $hosts = ((Invoke-Native $ChiakiExe @('list')).Out -split "`n") | Where-Object { $_ -match '^Host:' }
  if ($hosts) { Good "PS5 paired ($(($hosts | Select-Object -First 1) -replace '^Host:\s*', ''))"; return }
  Step 'Pair the PS5 (one time, about 2 minutes)'
  Say '     1. On the PS5: Settings > System > Remote Play > turn on Enable Remote Play.' White
  Say '     2. Same screen: Link Device. The PS5 shows an 8-digit code.' White
  Say '     3. In the chiaki-ng window that opens now: click your PS5 (or the + button),' White
  Say '        sign in with PSN when it asks (that fills in the Account ID), type the 8-digit code.' White
  Say '        Tip: use a free second PSN account so your friends never touch your saves.' DarkGray
  Say '     4. When it says it is registered, close the chiaki-ng window.' White
  Start-Process $ChiakiExe -Wait
  $hosts = ((Invoke-Native $ChiakiExe @('list')).Out -split "`n") | Where-Object { $_ -match '^Host:' }
  if (-not $hosts) { Fail 'The PS5 is not paired yet. Run START-PassPad.cmd again to retry.' }
  Good 'PS5 paired'
}

# ---------------------------------------------------------------- run

function Start-Supervised([string]$Name, [string]$Exe, [string[]]$Arguments, [hashtable]$Env, [string]$Priority) {
  foreach ($key in $Env.Keys) { [Environment]::SetEnvironmentVariable($key, $Env[$key], 'Process') }
  $p = Start-Process -FilePath $Exe -ArgumentList $Arguments -WorkingDirectory $Root -NoNewWindow -PassThru
  if ($Priority) { try { $p.PriorityClass = $Priority } catch { } }
  foreach ($key in $Env.Keys) { [Environment]::SetEnvironmentVariable($key, $null, 'Process') }
  return $p
}

function Get-MediamtxHash([string]$Pass) {
  $sha = [Security.Cryptography.SHA256]::Create()
  return 'sha256:' + [Convert]::ToBase64String($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Pass)))
}

function Run-PassPad {
  Banner '' $Version
  $ts = Ensure-Tailscale
  $bun = Install-Bun
  $mtx = Install-Mediamtx
  $chiaki = Install-Chiaki

  $cfg = Read-EnvFile $EnvFile
  if (-not $cfg['GUESTS'] -or -not $cfg['PS5_HOST_IP'] -or $Command -eq 'setup') { $cfg = Run-Setup $cfg $ts }
  elseif ($cfg['HOST_TAILSCALE_IP'] -ne $ts.Ip) { $cfg['HOST_TAILSCALE_IP'] = $ts.Ip; Write-EnvFile $EnvFile $cfg }

  Ensure-Firewall $bun $mtx
  Ensure-Paired $chiaki

  if (-not (Test-Path (Join-Path $Root 'node_modules\ws'))) {
    Step 'Installing the server'
    Push-Location $Root
    try {
      Invoke-WithRetry {
        $r = Invoke-Native $bun @('install', '--frozen-lockfile', '--production')
        if ($r.Code -ne 0) { throw "bun install exited with $($r.Code): $($r.Out)" }
      } 'Installing the server' | Out-Null
    } catch { Fail "Could not install the server: $($_.Exception.Message)" } finally { Pop-Location }
    Good 'Server installed'
  }

  Step 'Checking the PS5 and this laptop'
  Ensure-PS5 $cfg
  Ensure-PortsFree

  Step 'Starting PassPad'
  $mtxEnv = @{
    MTX_AUTHINTERNALUSERS_1_USER = $cfg['MEDIAMTX_API_USER']
    MTX_AUTHINTERNALUSERS_1_PASS = (Get-MediamtxHash $cfg['MEDIAMTX_API_PASS'])
    MTX_WEBRTCADDITIONALHOSTS = "$($ts.Ip),127.0.0.1"
  }
  $serverEnv = @{ CHIAKI_EXE = $chiaki }
  foreach ($key in $cfg.Keys) { $serverEnv[$key] = $cfg[$key] }

  $mtxProc = Start-Supervised 'video' $mtx @("`"$(Join-Path $Root 'mediamtx\mediamtx.yml')`"") $mtxEnv 'AboveNormal'
  $srvProc = Start-Supervised 'server' $bun @('src/main.ts') $serverEnv 'AboveNormal'
  $up = Wait-Until { try { (Invoke-WebRequest "http://127.0.0.1:$Port/" -UseBasicParsing -TimeoutSec 2).StatusCode -eq 200 } catch { $false } } 'The PassPad server is slow to start...' @() 15 1
  if (-not $up -or $srvProc.HasExited) { Fail 'The PassPad server did not start. The report has its log.' }
  Start-Process "http://127.0.0.1:$Port/#watch"

  Card 'PassPad is running' @("Friends open   http://$($ts.Ip):$Port", "This laptop    http://127.0.0.1:$Port")
  Hint 'Keep this window open while you play. Close it (or press Ctrl+C) to stop.'
  Write-Host ''

  # Restart anything that stops; if it keeps crashing (5 times in 2 minutes), stop and report instead.
  $crashes = New-Object System.Collections.Generic.List[datetime]
  $tsWarned = $false
  $tick = 0
  try {
    while ($true) {
      Start-Sleep 3
      $died = ''
      if ($mtxProc.HasExited) { $died = 'video service'; $mtxProc = Start-Supervised 'video' $mtx @("`"$(Join-Path $Root 'mediamtx\mediamtx.yml')`"") $mtxEnv 'AboveNormal' }
      if ($srvProc.HasExited) { $died = 'server'; $srvProc = Start-Supervised 'server' $bun @('src/main.ts') $serverEnv 'AboveNormal' }
      if ($died) {
        Warn "The $died stopped; restarted it."
        $crashes.Add((Get-Date))
        $recent = @($crashes | Where-Object { $_ -gt (Get-Date).AddMinutes(-2) })
        if ($recent.Count -ge 5) { Fail "The $died keeps crashing (5 times in 2 minutes)." }
      }
      # Tailscale switched off or signed out mid-session: friends drop off, so say so once.
      $tick++
      if ($tick % 5 -ne 0) { continue }
      $state = Get-TailscaleState $ts.Exe
      if ($state -ne 'Running' -and -not $tsWarned) {
        Warn 'Tailscale disconnected: your friends cannot reach you. Reconnect it from the icon by the clock.'
        $tsWarned = $true
      } elseif ($state -eq 'Running' -and $tsWarned) {
        Good 'Tailscale is back.'
        $tsWarned = $false
      }
    }
  } finally {
    foreach ($p in @($srvProc, $mtxProc)) { if ($p -and -not $p.HasExited) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue } }
    Get-Process chiaki -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $chiaki } | Stop-Process -Force -ErrorAction SilentlyContinue
  }
}

# ---------------------------------------------------------------- doctor

function Run-Doctor {
  Banner 'health check: Tailscale, PS5, firewall, downloads' $Version
  Step 'Checking everything'
  $cfg = Read-EnvFile $EnvFile
  $ts = Find-Tailscale
  if (-not $ts) { Warn 'Tailscale is not installed.' } else {
    $state = Get-TailscaleState $ts
    $ip = Get-TailscaleIp $ts
    if ($state -eq 'Running') { Good "Tailscale connected ($ip)" }
    elseif ($state -eq 'NotRunning') { Warn 'Tailscale is not running. Open it from the Start menu.' }
    else { Warn "Tailscale is not connected ($state). Click the icon by the clock and Connect." }
    foreach ($guest in (($cfg['GUESTS'] -split ',') | Where-Object { $_ })) {
      $addr = ($guest -split '=')[-1].Trim()
      $ping = (Invoke-Native $ts @('ping', '--c', '3', $addr)).Out
      if ($ping -match 'via DERP') { Warn "$addr reachable but through a relay (slower). Restart Tailscale on both laptops; check the router allows UDP." }
      elseif ($ping -match 'pong') { Good "$addr reachable directly" }
      else { Warn "$addr not reachable. Is your friend's laptop on with Tailscale running?" }
    }
  }
  if ($cfg['PS5_HOST_IP']) {
    if (Find-PS5 $cfg['PS5_HOST_IP']) { Good "PS5 answers at $($cfg['PS5_HOST_IP'])" }
    else {
      $found = Find-PS5
      if ($found) { Warn "The PS5 moved to $($found.Ip). Run: START-PassPad.cmd setup" } else { Warn 'PS5 not found. Is it on (or in rest mode with network enabled)?' }
    }
  } else { Warn 'Setup not finished yet.' }
  if (Test-Firewall) { Good 'Firewall rules present' } else { Warn 'Firewall rules missing (START-PassPad.cmd adds them).' }
  foreach ($f in @('bun\bun.exe', 'mediamtx\mediamtx.exe', 'chiaki\chiaki.exe')) {
    if (Test-Path (Join-Path $Vendor $f)) { Good "$f present" } else { Warn "$f missing (START-PassPad.cmd downloads it)." }
  }
  $plan = (powercfg /getactivescheme) -join ''
  if ($plan -notmatch 'High performance|Ultimate') { Say '     Tip: plug the laptop in and pick "Best performance" in Windows power settings.' DarkGray }
  Say '     Tip: a network cable from the PS5 to the router makes the stream much smoother.' DarkGray
  Write-Host ''
  Close-Window
}

# ---------------------------------------------------------------- update / autostart

function Run-Update {
  Banner 'update to the newest release' $Version
  Step 'Checking for a newer PassPad'
  try {
    $api = Invoke-WithRetry { Invoke-RestMethod "https://api.github.com/repos/$Repo/releases/latest" -UseBasicParsing -TimeoutSec 30 } 'Checking GitHub'
  } catch { Fail 'Could not reach GitHub to check for updates. Check the internet connection, then try again.' }
  $current = (Get-Content (Join-Path $Root 'package.json') -Raw | ConvertFrom-Json).version
  $latest = $api.tag_name -replace '^v', ''
  $asset = $api.assets | Where-Object { $_.name -eq 'passpad-windows.zip' }
  $sum = $api.assets | Where-Object { $_.name -eq 'passpad-windows.zip.sha256' }
  if (-not $asset -or -not $sum) { Fail 'The newest release has no Windows package yet. Try again in a few minutes.' }
  $sha = ((Get-Text $sum.browser_download_url) -split '\s+')[0].ToLower()
  # A release can be rebuilt under the same version: the package fingerprint tells them apart.
  $stamp = Join-Path $Vendor 'passpad-package.sha256'
  $installed = ''
  if (Test-Path $stamp) { $installed = "$(Get-Content $stamp -Raw)".Trim().ToLower() }
  if ($latest -eq $current -and $installed -eq $sha) { Good "You have the newest version ($current)"; Close-Window; return }

  $zip = Join-Path $env:TEMP 'passpad-update.zip'
  Get-Verified $asset.browser_download_url $zip $sha
  # A running PassPad holds its files open (chiaki-ng, MediaMTX, Bun): close it so nothing is half-replaced.
  $running = Get-Process | Where-Object { $_.Path -and $_.Path.StartsWith($Vendor, [StringComparison]::OrdinalIgnoreCase) }
  if ($running) {
    Step 'Closing the running PassPad'
    $running | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 2
  }
  Step 'Installing the update'
  $tmp = Join-Path $env:TEMP 'passpad-update'
  Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
  Expand-Archive $zip $tmp -Force
  # Settings, downloads and the PS5 pairing (stored by chiaki-ng in the registry) are kept.
  Get-ChildItem $tmp | Where-Object { $_.Name -notin @('config', 'vendor', 'passpad.env') } | Copy-Item -Destination $Root -Recurse -Force
  Remove-Item (Join-Path $Vendor 'chiaki') -Recurse -Force -ErrorAction SilentlyContinue  # re-downloaded to match
  New-Item -ItemType Directory -Force $Vendor | Out-Null
  Set-Content $stamp $sha -Encoding ASCII
  Remove-Item $zip, $tmp -Recurse -Force
  if ($latest -eq $current) { Good "Updated to the newest build of $current" } else { Good "Updated $current -> $latest" }
  Hint 'Start it again with START-PassPad.cmd (the new chiaki-ng downloads on first start).'
  Close-Window
}

function Toggle-Autostart {
  $startup = [Environment]::GetFolderPath('Startup')
  $link = Join-Path $startup 'PassPad.lnk'
  if (Test-Path $link) { Remove-Item $link; Good 'PassPad will no longer start with Windows.' }
  else { New-Shortcut $startup; Good 'PassPad will start when you sign in to Windows.' }
  Close-Window
}

New-Item -ItemType Directory -Force $LogDir | Out-Null
try { Start-Transcript -Path (Join-Path $LogDir 'starter.log') -Append | Out-Null } catch { }
trap {
  Fail "Unexpected error: $($_.Exception.Message) (line $($_.InvocationInfo.ScriptLineNumber))"
}

switch ($Command.ToLower()) {
  'doctor' { Run-Doctor }
  'update' { Run-Update }
  'autostart' { Toggle-Autostart }
  default { Run-PassPad }
}
