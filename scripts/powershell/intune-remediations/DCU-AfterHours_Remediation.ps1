# ====================================================================================
# DCU-AfterHours_Remediation.ps1
#
# Purpose:
# Execute Dell Command Update scan and apply approved updates when triggered by the
# paired detection script.
#
# Behavior:
# - Assumes detection has already determined remediation should run
# - Scans for updates
# - Applies updates when available
# - Schedules a reboot 5 minutes after any successful update application
# - Writes remediation state after execution
# - Logs all major actions and outcomes
#
# Additional Behavior:
# - Maintains latest run log in root folder
# - Stores daily logs and helper files in Logs subfolder
# - Retains 7 days of daily logs
# - Performs cleanup on every execution
#
# Execution Context:
# - SYSTEM (Intune Proactive Remediation Remediation Script)
# ====================================================================================

# ------------------------------
# Paths and configuration
# ------------------------------
# Working folder for DCU logs and state files. Change this to suit your environment.
$DcuWorkingPath = "C:\ProgramData\EndpointEngineering\DCU"
$LogFolder = Join-Path $DcuWorkingPath "Logs"
$Date = Get-Date -Format "yyyy-MM-dd"
$DailyLog = Join-Path $LogFolder "DCU_Remediation_$Date.log"
$LatestLog = Join-Path $DcuWorkingPath "0_DCU_Remediation_LATEST.log"
$StateFile = Join-Path $DcuWorkingPath "DCU-AfterHours_State.json"
$ScanOutputLog = Join-Path $LogFolder "0_DCU_ScanOutput_LATEST.log"
$ApplyOutputLog = Join-Path $LogFolder "0_DCU_ApplyOutput_LATEST.log"
$RetentionDays = 7
$RebootDelaySeconds = 300

# ------------------------------
# Ensure folders exist
# ------------------------------
if (-not (Test-Path -Path $DcuWorkingPath)) {
    New-Item -Path $DcuWorkingPath -ItemType Directory -Force | Out-Null
}

if (-not (Test-Path -Path $LogFolder)) {
    New-Item -Path $LogFolder -ItemType Directory -Force | Out-Null
}

# ------------------------------
# Cleanup old daily logs
# ------------------------------
try {
    Get-ChildItem -Path $LogFolder -Filter "DCU_Remediation_*.log" -ErrorAction SilentlyContinue |
        Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-$RetentionDays) } |
        Remove-Item -Force -ErrorAction SilentlyContinue
}
catch {
    # Do not fail remediation because of log cleanup
}

# ------------------------------
# Initialize latest log
# ------------------------------
try {
    "" | Set-Content -Path $LatestLog -Force
}
catch {
    # Do not fail remediation because latest log could not be initialized
}

# ------------------------------
# Logging function
# ------------------------------
function Write-Log {
    param (
        [Parameter(Mandatory = $true)]
        [string]$Message
    )

    $Timestamp = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
    $Entry = "$Timestamp - $Message"

    try {
        Add-Content -Path $DailyLog -Value $Entry -Force
    }
    catch {
    }

    try {
        Add-Content -Path $LatestLog -Value $Entry -Force
    }
    catch {
    }
}

# ------------------------------
# Window bucket helper
# Used only for state writing
# Example:
# - 2026-06-17 21:00 => 2026-06-17
# - 2026-06-18 02:00 => 2026-06-17
# ------------------------------
function Get-MaintenanceWindowBucket {
    $Now = Get-Date

    if ($Now.Hour -lt 5) {
        return (Get-Date -Date $Now.Date).AddDays(-1).ToString("yyyy-MM-dd")
    }
    else {
        return (Get-Date -Date $Now.Date).ToString("yyyy-MM-dd")
    }
}

# ------------------------------
# State writer
# Remediation writes state after execution
# ------------------------------
function Write-StateFile {
    param (
        [Parameter(Mandatory = $true)]
        [string]$WindowBucket,
        [Parameter(Mandatory = $true)]
        [string]$Outcome,
        [int]$ScanExitCode = -9999,
        [int]$ApplyExitCode = -9999
    )

    $StateObject = [pscustomobject]@{
        WindowBucket   = $WindowBucket
        LastRunTimeUtc = (Get-Date).ToUniversalTime().ToString("o")
        Outcome        = $Outcome
        ScanExitCode   = $ScanExitCode
        ApplyExitCode  = $ApplyExitCode
    }

    try {
        $StateObject | ConvertTo-Json -Depth 3 | Set-Content -Path $StateFile -Force
        Write-Log "State file written: Outcome='$Outcome', WindowBucket='$WindowBucket', ScanExitCode='$ScanExitCode', ApplyExitCode='$ApplyExitCode'"
    }
    catch {
        Write-Log "State file write failed: $($_.Exception.Message)"
    }
}

# ------------------------------
# Locate DCU CLI
# This is not an eligibility check.
# This is required so remediation can execute the DCU commands.
# ------------------------------
function Get-DcuCliPath {
    $CandidatePaths = @(
        "C:\Program Files (x86)\Dell\CommandUpdate\dcu-cli.exe",
        "C:\Program Files\Dell\CommandUpdate\dcu-cli.exe"
    )

    return $CandidatePaths | Where-Object { Test-Path -Path $_ } | Select-Object -First 1
}

# ------------------------------
# DCU command runner
# ------------------------------
function Invoke-DcuCommand {
    param (
        [Parameter(Mandatory = $true)]
        [string]$ExePath,
        [Parameter(Mandatory = $true)]
        [string]$Arguments
    )

    Write-Log "Executing: `"$ExePath`" $Arguments"

    try {
        $Process = Start-Process -FilePath $ExePath -ArgumentList $Arguments -Wait -PassThru -WindowStyle Hidden
        $ExitCode = $Process.ExitCode
        Write-Log "Exit code: $ExitCode"
        return $ExitCode
    }
    catch {
        Write-Log "Command execution failed: $($_.Exception.Message)"
        return 9999
    }
}

# ------------------------------
# Reboot scheduler
# ------------------------------
function Schedule-Reboot {
    param (
        [int]$DelaySeconds = 300
    )

    $Message = "Dell Command Update installed updates. Automatic restart in 5 minutes."
    Write-Log "Scheduling reboot in $DelaySeconds seconds"

    try {
        shutdown.exe /r /t $DelaySeconds /c "$Message" | Out-Null
        Write-Log "Reboot command issued successfully"
    }
    catch {
        Write-Log "Failed to schedule reboot: $($_.Exception.Message)"
    }
}

Write-Log "===== Remediation Script Started ====="

# ------------------------------
# Resolve state bucket for this execution
# Used only for writing state after remediation activity
# ------------------------------
$WindowBucket = Get-MaintenanceWindowBucket
Write-Log "Current window bucket: $WindowBucket"

# ------------------------------
# Locate DCU CLI
# ------------------------------
$DcuCli = Get-DcuCliPath

if (-not $DcuCli) {
    Write-Log "DCU update failed: dcu-cli.exe not found at runtime"
    Write-StateFile -WindowBucket $WindowBucket -Outcome "DcuCliNotFound"
    Write-Log "===== Remediation Script Complete ====="
    exit 0
}

Write-Log "DCU CLI found: $DcuCli"

# ------------------------------
# Clear latest DCU output logs for this run
# ------------------------------
try {
    "" | Set-Content -Path $ScanOutputLog -Force
}
catch {
}

try {
    "" | Set-Content -Path $ApplyOutputLog -Force
}
catch {
}

# ------------------------------
# Run scan
# Uses existing DCU policy/settings on device
# ------------------------------
$ScanArgs = "/scan -silent -outputLog=`"$ScanOutputLog`""
$ScanExitCode = Invoke-DcuCommand -ExePath $DcuCli -Arguments $ScanArgs

switch ($ScanExitCode) {
    500 {
        Write-Log "DCU scan complete: no applicable updates found"
        Write-StateFile -WindowBucket $WindowBucket -Outcome "NoUpdatesFound" -ScanExitCode $ScanExitCode
        Write-Log "===== Remediation Script Complete ====="
        exit 0
    }
    0 {
        Write-Log "DCU scan complete: updates may be available, proceeding to apply updates"
    }
    1 {
        Write-Log "DCU scan complete: exit code 1 received, proceeding to apply updates by design"
    }
    5 {
        Write-Log "DCU scan complete: pending reboot already exists, scheduling reboot"
        Write-StateFile -WindowBucket $WindowBucket -Outcome "PendingRebootScheduled" -ScanExitCode $ScanExitCode
        Schedule-Reboot -DelaySeconds $RebootDelaySeconds
        Write-Log "===== Remediation Script Complete ====="
        exit 0
    }
    3000 {
        Write-Log "DCU scan failed: Dell Client Management Service is not running"
        Write-StateFile -WindowBucket $WindowBucket -Outcome "ServiceNotRunning" -ScanExitCode $ScanExitCode
        Write-Log "===== Remediation Script Complete ====="
        exit 0
    }
    3001 {
        Write-Log "DCU scan failed: Dell Client Management Service is not installed"
        Write-StateFile -WindowBucket $WindowBucket -Outcome "ServiceNotInstalled" -ScanExitCode $ScanExitCode
        Write-Log "===== Remediation Script Complete ====="
        exit 0
    }
    3002 {
        Write-Log "DCU scan failed: Dell Client Management Service is disabled"
        Write-StateFile -WindowBucket $WindowBucket -Outcome "ServiceDisabled" -ScanExitCode $ScanExitCode
        Write-Log "===== Remediation Script Complete ====="
        exit 0
    }
    3003 {
        Write-Log "DCU scan failed: Dell Client Management Service is busy"
        Write-StateFile -WindowBucket $WindowBucket -Outcome "ServiceBusy" -ScanExitCode $ScanExitCode
        Write-Log "===== Remediation Script Complete ====="
        exit 0
    }
    3004 {
        Write-Log "DCU scan failed: Dell Client Management Service is self-updating"
        Write-StateFile -WindowBucket $WindowBucket -Outcome "ServiceSelfUpdating" -ScanExitCode $ScanExitCode
        Write-Log "===== Remediation Script Complete ====="
        exit 0
    }
    3005 {
        Write-Log "DCU scan complete: Dell Client Management Service is already installing pending updates, scheduling reboot"
        Write-StateFile -WindowBucket $WindowBucket -Outcome "PendingRebootScheduled" -ScanExitCode $ScanExitCode
        Schedule-Reboot -DelaySeconds $RebootDelaySeconds
        Write-Log "===== Remediation Script Complete ====="
        exit 0
    }
    default {
        Write-Log "DCU scan failed: unhandled exit code $ScanExitCode"
        Write-StateFile -WindowBucket $WindowBucket -Outcome "ScanUnhandledExitCode" -ScanExitCode $ScanExitCode
        Write-Log "===== Remediation Script Complete ====="
        exit 0
    }
}

# ------------------------------
# Apply updates
# Uses existing DCU policy/settings on device
# Reboot is handled by script after successful apply
# ------------------------------
$ApplyArgs = "/applyUpdates -silent -outputLog=`"$ApplyOutputLog`""
$ApplyExitCode = Invoke-DcuCommand -ExePath $DcuCli -Arguments $ApplyArgs

switch ($ApplyExitCode) {
    0 {
        Write-Log "DCU apply complete: updates installed successfully"
        Write-StateFile -WindowBucket $WindowBucket -Outcome "UpdatesApplied" -ScanExitCode $ScanExitCode -ApplyExitCode $ApplyExitCode
        Schedule-Reboot -DelaySeconds $RebootDelaySeconds
    }
    1 {
        Write-Log "DCU apply complete: updates installed successfully and reboot is required"
        Write-StateFile -WindowBucket $WindowBucket -Outcome "UpdatesAppliedRebootRequired" -ScanExitCode $ScanExitCode -ApplyExitCode $ApplyExitCode
        Schedule-Reboot -DelaySeconds $RebootDelaySeconds
    }
    5 {
        Write-Log "DCU apply complete: pending reboot already exists, scheduling reboot"
        Write-StateFile -WindowBucket $WindowBucket -Outcome "PendingRebootScheduled" -ScanExitCode $ScanExitCode -ApplyExitCode $ApplyExitCode
        Schedule-Reboot -DelaySeconds $RebootDelaySeconds
    }
    3000 {
        Write-Log "DCU apply failed: Dell Client Management Service is not running"
        Write-StateFile -WindowBucket $WindowBucket -Outcome "ServiceNotRunning" -ScanExitCode $ScanExitCode -ApplyExitCode $ApplyExitCode
    }
    3001 {
        Write-Log "DCU apply failed: Dell Client Management Service is not installed"
        Write-StateFile -WindowBucket $WindowBucket -Outcome "ServiceNotInstalled" -ScanExitCode $ScanExitCode -ApplyExitCode $ApplyExitCode
    }
    3002 {
        Write-Log "DCU apply failed: Dell Client Management Service is disabled"
        Write-StateFile -WindowBucket $WindowBucket -Outcome "ServiceDisabled" -ScanExitCode $ScanExitCode -ApplyExitCode $ApplyExitCode
    }
    3003 {
        Write-Log "DCU apply failed: Dell Client Management Service is busy"
        Write-StateFile -WindowBucket $WindowBucket -Outcome "ServiceBusy" -ScanExitCode $ScanExitCode -ApplyExitCode $ApplyExitCode
    }
    3004 {
        Write-Log "DCU apply failed: Dell Client Management Service is self-updating"
        Write-StateFile -WindowBucket $WindowBucket -Outcome "ServiceSelfUpdating" -ScanExitCode $ScanExitCode -ApplyExitCode $ApplyExitCode
    }
    3005 {
        Write-Log "DCU apply complete: Dell Client Management Service is already installing pending updates, scheduling reboot"
        Write-StateFile -WindowBucket $WindowBucket -Outcome "PendingRebootScheduled" -ScanExitCode $ScanExitCode -ApplyExitCode $ApplyExitCode
        Schedule-Reboot -DelaySeconds $RebootDelaySeconds
    }
    1000 {
        Write-Log "DCU apply failed: error retrieving apply results"
        Write-StateFile -WindowBucket $WindowBucket -Outcome "ApplyError" -ScanExitCode $ScanExitCode -ApplyExitCode $ApplyExitCode
    }
    1001 {
        Write-Log "DCU apply failed: apply operation cancelled"
        Write-StateFile -WindowBucket $WindowBucket -Outcome "ApplyCancelled" -ScanExitCode $ScanExitCode -ApplyExitCode $ApplyExitCode
    }
    1002 {
        Write-Log "DCU apply failed: download error during apply"
        Write-StateFile -WindowBucket $WindowBucket -Outcome "ApplyDownloadError" -ScanExitCode $ScanExitCode -ApplyExitCode $ApplyExitCode
    }
    default {
        Write-Log "DCU apply failed: unhandled exit code $ApplyExitCode"
        Write-StateFile -WindowBucket $WindowBucket -Outcome "ApplyUnhandledExitCode" -ScanExitCode $ScanExitCode -ApplyExitCode $ApplyExitCode
    }
}

Write-Log "===== Remediation Script Complete ====="
exit 0