# Vivo Announcer - Piper TTS server installer (Windows)  0.1.0.0
# Installs the free, offline Piper text-to-speech server used by the Q-SYS Vivo~Announcer plugin.
#
# Run in an elevated (Run as Administrator) PowerShell on the always-on PC / NUC:
#   powershell -ExecutionPolicy Bypass -File .\install.ps1
#
# What it does:
#   1. Checks for Python 3.9+ (install from python.org first if missing; tick "Add to PATH")
#   2. Makes C:\VivoAnnouncer with a Python venv and installs piper-tts + numpy
#   3. Downloads the voices below from the official Piper voice library (huggingface.co/rhasspy/piper-voices)
#   4. Opens TCP port 5050 inbound in Windows Firewall
#   5. Adds a "Vivo Announcer TTS" scheduled task that starts the server at boot (runs as SYSTEM)
#   6. Starts it and runs a self-test (writes test.wav)

param(
  [string]$InstallDir = "C:\VivoAnnouncer",
  [int]$Port = 5050,
  [string[]]$Voices = @(
    "en_US-lessac-medium",
    "en_US-amy-medium",
    "en_US-ryan-medium",
    "en_US-joe-medium",
    "en_GB-alan-medium",
    "en_GB-alba-medium"
  )
)

$ErrorActionPreference = "Stop"
$TaskName = "Vivo Announcer TTS"
$VoiceBase = "https://huggingface.co/rhasspy/piper-voices/resolve/main"

function Write-Step($msg) { Write-Host "`n== $msg" -ForegroundColor Cyan }

$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
  [Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $admin) { throw "Run this script in an elevated PowerShell (Run as Administrator)." }

Write-Step "Python"
$py = $null
foreach ($cand in @("py", "python")) {
  try {
    $v = & $cand -c "import sys;print('%d.%d' % sys.version_info[:2])" 2>$null
    if ($LASTEXITCODE -eq 0 -and $v) { $py = $cand; break }
  } catch { }
}
if (-not $py) { throw "Python 3.9+ not found. Install it from https://www.python.org/downloads/ (tick 'Add python.exe to PATH') and run again." }
$parts = $v.Split(".")
if ([int]$parts[0] -lt 3 -or ([int]$parts[0] -eq 3 -and [int]$parts[1] -lt 9)) { throw "Python $v is too old; need 3.9+." }
Write-Host "Using $py (Python $v)"

Write-Step "Install folder $InstallDir"
New-Item -ItemType Directory -Force -Path $InstallDir, "$InstallDir\voices" | Out-Null
Copy-Item -Force (Join-Path $PSScriptRoot "announce_server.py") $InstallDir
if (-not (Test-Path "$InstallDir\venv\Scripts\python.exe")) {
  & $py -m venv "$InstallDir\venv"
}
$vpy = "$InstallDir\venv\Scripts\python.exe"
& $vpy -m pip install --upgrade pip | Out-Null
& $vpy -m pip install --upgrade piper-tts numpy
if ($LASTEXITCODE -ne 0) { throw "pip install piper-tts failed (see above)." }

Write-Step "Voices"
foreach ($id in $Voices) {
  if ($id -notmatch '^(([a-z]{2})_[A-Z]{2})-(.+)-(x_low|low|medium|high)$') { Write-Warning "Skipping bad voice id $id"; continue }
  $locale = $Matches[1]; $lang = $Matches[2]; $name = $Matches[3]; $quality = $Matches[4]
  foreach ($ext in @(".onnx", ".onnx.json")) {
    $dest = "$InstallDir\voices\$id$ext"
    if (Test-Path $dest) { continue }
    try {
      Invoke-WebRequest -UseBasicParsing -Uri "$VoiceBase/$lang/$locale/$name/$quality/$id$ext" -OutFile $dest
    } catch {
      Write-Warning "Could not download $id$ext ($($_.Exception.Message)); skipping this voice."
      Remove-Item -ErrorAction SilentlyContinue "$InstallDir\voices\$id.onnx", "$InstallDir\voices\$id.onnx.json"
      break
    }
  }
  if (Test-Path "$InstallDir\voices\$id.onnx.json") { Write-Host "  $id" }
}

Write-Step "Firewall: allow TCP $Port inbound"
if (-not (Get-NetFirewallRule -DisplayName $TaskName -ErrorAction SilentlyContinue)) {
  New-NetFirewallRule -DisplayName $TaskName -Direction Inbound -Protocol TCP -LocalPort $Port -Action Allow | Out-Null
}

Write-Step "Start at boot: scheduled task '$TaskName'"
$action = New-ScheduledTaskAction -Execute $vpy -Argument "-u `"$InstallDir\announce_server.py`" --port $Port --voices `"$InstallDir\voices`"" -WorkingDirectory $InstallDir
$trigger = New-ScheduledTaskTrigger -AtStartup
$settings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1) -StartWhenAvailable
$principal = New-ScheduledTaskPrincipal -UserId "SYSTEM" -LogonType ServiceAccount -RunLevel Highest
Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Settings $settings -Principal $principal | Out-Null
Start-ScheduledTask -TaskName $TaskName

Write-Step "Self-test"
$ok = $false
for ($i = 0; $i -lt 20 -and -not $ok; $i++) {
  Start-Sleep -Seconds 1
  try { $h = Invoke-RestMethod -Uri "http://127.0.0.1:$Port/health" -TimeoutSec 2; $ok = $h.ok } catch { }
}
if (-not $ok) { throw "Server did not answer on port $Port. Run it by hand to see the error: & `"$vpy`" `"$InstallDir\announce_server.py`"" }
$list = Invoke-RestMethod -Uri "http://127.0.0.1:$Port/voices"
Write-Host "Voices installed: $(@($list).Count)"
$body = @{ text = "Vivo Announcer is ready."; voice = @($list)[0].id; rate = 100 } | ConvertTo-Json
Invoke-WebRequest -UseBasicParsing -Method Post -Uri "http://127.0.0.1:$Port/tts" -ContentType "application/json" -Body $body -OutFile "$InstallDir\test.wav"
Write-Host "Wrote $InstallDir\test.wav - play it to hear the voice."

$ips = (Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.IPAddress -notlike "127.*" -and $_.IPAddress -notlike "169.254.*" }).IPAddress -join ", "
Write-Host "`nDone. In the Q-SYS plugin Setup page set Piper Server IP to one of: $ips  (Port $Port)" -ForegroundColor Green
