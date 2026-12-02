# Base paths
# Working folder for DCU logs and reports. Change this to suit your environment.
$DcuWorkingPath = "C:\ProgramData\EndpointEngineering\DCU"
$DCU_logs = "$DcuWorkingPath\Logs"
$DCU_reports = "$DcuWorkingPath\Reports"
$DCU_exe = "C:\Program Files\Dell\CommandUpdate\dcu-cli.exe"
$DCU_category = "bios,firmware,driver"
$skipReasonFile = "$DCU_reports\DCU_skip_reason.txt"
$updateLog = "$DCU_reports\update.log"

# Time config
$now = Get-Date
$time = $now.TimeOfDay
$startTime = [TimeSpan]::FromHours(20)  # 8 PM
$endTime   = [TimeSpan]::FromHours(5)   # 5 AM
$withinWindow = ($time -ge $startTime -or $time -lt $endTime)

# Ensure directories exist
foreach ($path in @($DcuWorkingPath, $DCU_logs, $DCU_reports)) {
    if (!(Test-Path $path)) {
        New-Item -ItemType Directory -Force -Path $path | Out-Null
    }
}

# Log cleanup (older than 30 days)
Get-ChildItem $DCU_logs -Filter "DCU_*.log" -ErrorAction SilentlyContinue |
    Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-30) } |
    Remove-Item -Force -ErrorAction SilentlyContinue

# One log per day
$logFile = "$DCU_logs\DCU_$($now.ToString('yyyyMMdd')).log"
Start-Transcript -Path $logFile -Append

# Session check
function IsSessionInactive {
    $sessions = query user 2>$null
    if (-not $sessions) { return $true }
    foreach ($line in $sessions) {
        if ($line -match "Active") { return $false }
    }
    return $true
}

# Determine eligibility to run
if ($withinWindow -and (IsSessionInactive)) {
    Write-Output "[$($now)] Running DCU remediation - device inactive, within window."

    Start-Process $DCU_exe -ArgumentList "/configure -silent -autoSuspendBitLocker=enable -userConsent=disable" -Wait
    Start-Process $DCU_exe -ArgumentList "/applyUpdates -silent -reboot=disable -updateType=$DCU_category -outputlog=$updateLog" -Wait

    Write-Output "[$($now)] Updates applied. Restart scheduled in 5 minutes."
    shutdown.exe /r /t 300

    if (Test-Path $skipReasonFile) { Remove-Item $skipReasonFile -Force -ErrorAction SilentlyContinue }
}
else {
    $reason = if (-not $withinWindow) {
        "Outside maintenance window (Current time: $($now.ToString('HH:mm')))"
    } elseif (-not (IsSessionInactive)) {
        "User session active (Current time: $($now.ToString('HH:mm')))"
    } else {
        "Unknown condition"
    }

    Write-Output "[$($now)] Remediation skipped: $reason"
    $reason | Out-File $skipReasonFile -Force -Encoding UTF8
}

Stop-Transcript
Exit 0
