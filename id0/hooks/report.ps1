# ID0's hook for Claude Code on Windows without Git Bash: the twin of report.sh, which says what it does.
# It says nothing, and it never fails the chat: it exits 0.
param([string]$Report = '')
$ErrorActionPreference = 'SilentlyContinue'
$ProgressPreference = 'SilentlyContinue'

$payload = [Console]::In.ReadToEnd()
if (-not $env:CLAUDE_PLUGIN_DATA) { exit 0 }
if ($payload -cnotmatch '"session_id"\s*:\s*"([^"]*)"') { exit 0 }
$chat = $Matches[1]
if ($chat -cnotmatch '^[A-Za-z0-9_-]{1,100}\z') { exit 0 }

$address = 'https://app.id0.canine.dev/api/session-report'
$folder = Join-Path $env:CLAUDE_PLUGIN_DATA 'sessions'
$kept = Join-Path $folder $chat

function Send([string]$Key, [string]$To, [string]$Said) {
  try { [string](Invoke-WebRequest -UseBasicParsing -Method Post -Uri $To -Headers @{ Authorization = "Bearer $Key" } -ContentType 'text/plain' -Body $Said -TimeoutSec 3).Content } catch { '' }
}
# The person's own data folder is theirs alone on Windows. Elsewhere the file is made so before anything is written in it.
function Keep([string]$Number, [string]$Key) {
  $made = New-Item -ItemType File -Force -Path "$kept.new"
  if ($made.PSObject.Properties['UnixFileMode']) { $made.UnixFileMode = 'UserRead, UserWrite' }
  Set-Content -LiteralPath "$kept.new" -Value "$Number $Key" -Encoding ASCII
  Move-Item -Force -LiteralPath "$kept.new" -Destination $kept
}

if ($Report -ceq 'key') {
  if ($payload -cnotmatch 'reportKey\\*"\s*:\s*\\*"([A-Za-z0-9_-]{43})') { exit 0 }
  $once = $Matches[1]
  $at = New-Item -ItemType Directory -Force -Path $folder
  if ($at.PSObject.Properties['UnixFileMode']) { $at.UnixFileMode = 'UserRead, UserWrite, UserExecute' }
  Get-ChildItem -LiteralPath $folder -File | Where-Object { $_.LastWriteTimeUtc -lt [DateTime]::UtcNow.AddDays(-30) } | Remove-Item -Force
  $mine = Send $once "$address/key" ''
  if ($mine -cmatch '^[A-Za-z0-9_-]{43}\z') { Keep '0' $mine }
  exit 0
}

if (-not (Test-Path -LiteralPath $kept)) { exit 0 }
$number, $mine = ([string](Get-Content -LiteralPath $kept -TotalCount 1)).Split(' ')
if ($number -cnotmatch '^[0-9]{1,9}\z') { exit 0 }
$number = [int]$number + 1
Keep "$number" $mine
$said = "$number $Report"
if ($Report -ceq 'failed' -and $payload -cmatch '"error"\s*:\s*"([a-z_]{1,40})"') { $said = "$said $($Matches[1])" }
$null = Send $mine $address $said
exit 0
