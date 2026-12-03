# Desktop + browser MCP servers for Antigravity agents (listen on 127.0.0.1 only)
#   Windows-MCP    -> http://127.0.0.1:8765/mcp (next free port if taken)   (screenshot/click/type on the main desktop)
#   Playwright MCP -> http://127.0.0.1:8931/mcp   (Edge browser)
# Usage (normal PowerShell, no admin needed):
#   irm https://raw.githubusercontent.com/cdh66666/agent-mcp-setup/main/install-mcp.ps1 | iex
$ErrorActionPreference = 'Continue'
function Step($m) { Write-Host "==> $m" -ForegroundColor Cyan }
# pick a port: keep the default unless another program (not our server) already listens on it
function Pick-Port($default, $ours) {
  for ($p = $default; $p -lt $default + 20; $p++) {
    $c = Get-NetTCPConnection -LocalPort $p -State Listen -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $c) { return $p }
    $cl = (Get-CimInstance Win32_Process -Filter "ProcessId=$($c.OwningProcess)" -ErrorAction SilentlyContinue).CommandLine
    if ($cl -match $ours) { return $p }
    Write-Host "port $p is used by another program, trying next"
  }
  throw "no free port near $default"
}
function Refresh-Path { $env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User') + ";$HOME\.local\bin" }
Refresh-Path

# 1. uv
if (-not (Get-Command uv -ErrorAction SilentlyContinue)) {
  Step 'Installing uv'
  powershell -ExecutionPolicy Bypass -c "irm https://astral.sh/uv/install.ps1 | iex"
  Refresh-Path
}

# 2. Windows-MCP (scheduled task windows-mcp-server, starts at logon)
Step 'Installing Windows-MCP'
uv tool install windows-mcp 2>&1 | Out-Null
uv tool upgrade windows-mcp 2>&1 | Out-Null
Refresh-Path
$wm = Join-Path $HOME '.local\bin\windows-mcp.exe'
$WinPort = Pick-Port 8765 'windows_mcp'
try { & $wm install --port $WinPort --force 2>&1 | Out-Null } catch {}
$t = Get-ScheduledTask -TaskName windows-mcp-server -ErrorAction SilentlyContinue
if ($t) { $s = $t.Settings; $s.ExecutionTimeLimit = 'PT0S'; Set-ScheduledTask -TaskName windows-mcp-server -Settings $s | Out-Null }

# 3. Node.js + Playwright MCP (scheduled task playwright-mcp-server)
if (-not (Get-Command node -ErrorAction SilentlyContinue)) {
  Step 'Installing Node.js LTS'
  winget install -e --id OpenJS.NodeJS.LTS --accept-source-agreements --accept-package-agreements --silent | Out-Null
  Refresh-Path
}
Step 'Installing Playwright MCP'
npm i -g @playwright/mcp@latest 2>&1 | Out-Null
$PwPort = Pick-Port 8931 'playwright.mcp.cli'
$root = (npm root -g).Trim()
$cli = Join-Path $root '@playwright\mcp\cli.js'
$node = (Get-Command node).Source
$dir = Join-Path $HOME '.playwright-mcp'
New-Item -ItemType Directory -Force $dir | Out-Null
$cmd = Join-Path $dir 'start-server.cmd'
@"
@echo off
"$node" "$cli" --host 127.0.0.1 --port $PwPort --browser msedge --shared-browser-context --user-data-dir "$dir\profile" 1>>"$dir\server.log" 2>&1
"@ | Set-Content -Encoding ascii $cmd
$a  = New-ScheduledTaskAction -Execute $cmd
$tr = New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME
$st = New-ScheduledTaskSettingsSet -ExecutionTimeLimit 0 -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1)
$p  = New-ScheduledTaskPrincipal -UserId $env:USERNAME -LogonType Interactive
Register-ScheduledTask -TaskName playwright-mcp-server -Action $a -Trigger $tr -Settings $st -Principal $p -Force | Out-Null
# run both servers without a visible console window (conhost --headless), then (re)start them cleanly
foreach ($n in 'windows-mcp-server','playwright-mcp-server') {
  $task = Get-ScheduledTask -TaskName $n -ErrorAction SilentlyContinue
  if (-not $task) { continue }
  $act = $task.Actions[0]
  if ($act.Execute -notmatch 'conhost') {
    $inner = '"' + $act.Execute + '"' + $(if ($act.Arguments) { ' ' + $act.Arguments } else { '' })
    Set-ScheduledTask -TaskName $n -Action (New-ScheduledTaskAction -Execute 'conhost.exe' -Argument ('--headless ' + $inner)) | Out-Null
  }
  Stop-ScheduledTask -TaskName $n -ErrorAction SilentlyContinue
}
Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -match 'windows_mcp serve|playwright.mcp.cli.js' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Start-Sleep 3
foreach ($n in 'windows-mcp-server','playwright-mcp-server') { Start-ScheduledTask -TaskName $n -ErrorAction SilentlyContinue }

# 4. Antigravity global MCP config (merge, keep existing entries)
Step 'Writing ~/.gemini/config/mcp_config.json'
$cfgDir = Join-Path $HOME '.gemini\config'
New-Item -ItemType Directory -Force $cfgDir | Out-Null
$cfg = Join-Path $cfgDir 'mcp_config.json'
$obj = $null
if ((Test-Path $cfg) -and (Get-Item $cfg).Length -gt 0) {
  Copy-Item $cfg "$cfg.bak-$(Get-Date -Format yyyyMMddHHmmss)"
  try { $obj = Get-Content $cfg -Raw | ConvertFrom-Json } catch { $obj = $null }
}
if (-not $obj) { $obj = [pscustomobject]@{} }
if (-not $obj.PSObject.Properties['mcpServers']) { $obj | Add-Member mcpServers ([pscustomobject]@{}) }
$obj.mcpServers | Add-Member -Force 'windows-desktop' ([pscustomobject]@{ serverUrl = "http://127.0.0.1:$WinPort/mcp" })
$obj.mcpServers | Add-Member -Force 'playwright' ([pscustomobject]@{ serverUrl = "http://127.0.0.1:$PwPort/mcp" })
[IO.File]::WriteAllText($cfg, ($obj | ConvertTo-Json -Depth 10), (New-Object Text.UTF8Encoding $false))

# 5. Self check
Step 'Self check'
Start-Sleep 8
$body = '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26","capabilities":{},"clientInfo":{"name":"check","version":"1"}}}'
foreach ($u in "http://127.0.0.1:$WinPort/mcp","http://127.0.0.1:$PwPort/mcp") {
  $ok = $false
  for ($i = 0; $i -lt 12 -and -not $ok; $i++) {
    try { $r = Invoke-WebRequest -UseBasicParsing -Method Post -Uri $u -Body $body -ContentType 'application/json' -Headers @{Accept='application/json, text/event-stream'} -TimeoutSec 10; $ok = $r.StatusCode -eq 200 } catch { Start-Sleep 5 }
  }
  Write-Host ("{0}  {1}" -f ($(if ($ok) {'OK  '} else {'FAIL'})), $u)
}
Write-Host 'Done. Restart the Antigravity agent on this computer in Raft so it reloads the MCP config.'
