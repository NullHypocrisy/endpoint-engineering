# ====================================================================================
# DCU-AfterHours_Detection.ps1
#
# Purpose:
# Determine whether Dell Command Update remediation should run.
#
# Detection Criteria:
# - Current time must be within the maintenance window (8:00 PM to 5:00 AM)
# - Device must not have an active unlocked user session
# - Dell Command Update CLI must be present
# - Remediation must not have already completed for the current maintenance window
#
# Behavior:
# - Exit 0 = Do not run remediation
# - Exit 1 = Run remediation
#
# Additional Behavior:
# - Maintains latest run log in root folder
# - Stores daily logs in Logs subfolder
# - Retains 7 days of daily logs
# - Performs cleanup on every execution
# - Reads remediation state file but does not write state
#
# Execution Context:
# - SYSTEM (Intune Proactive Remediation Detection Script)
# ====================================================================================

# ------------------------------
# Paths and configuration
# ------------------------------
# Working folder for DCU logs and state files. Change this to suit your environment.
$DcuWorkingPath = "C:\ProgramData\EndpointEngineering\DCU"
$LogFolder = Join-Path $DcuWorkingPath "Logs"
$Date = Get-Date -Format "yyyy-MM-dd"
$DailyLog = Join-Path $LogFolder "DCU_Detection_$Date.log"
$LatestLog = Join-Path $DcuWorkingPath "0_DCU_Detection_LATEST.log"
$StateFile = Join-Path $DcuWorkingPath "DCU-AfterHours_State.json"
$RetentionDays = 7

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
    Get-ChildItem -Path $LogFolder -Filter "DCU_Detection_*.log" -ErrorAction SilentlyContinue |
        Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-$RetentionDays) } |
        Remove-Item -Force -ErrorAction SilentlyContinue
}
catch {
    # Do not fail detection because of log cleanup
}

# ------------------------------
# Initialize latest log
# ------------------------------
try {
    "" | Set-Content -Path $LatestLog -Force
}
catch {
    # Do not fail detection because latest log could not be initialized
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
# Helper: get maintenance window bucket
# Bucket represents the maintenance window date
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
# Helper: read remediation state file
# ------------------------------
function Read-StateFile {
    if (-not (Test-Path -Path $StateFile)) {
        return $null
    }

    try {
        return Get-Content -Path $StateFile -Raw | ConvertFrom-Json
    }
    catch {
        return $null
    }
}

Write-Log "===== Detection Script Started ====="

# ------------------------------
# Step 1: Check maintenance window
# Allowed window: 8:00 PM to 5:00 AM
# ------------------------------
$CurrentTime = Get-Date
$Hour = $CurrentTime.Hour

if ($Hour -ge 20 -or $Hour -lt 5) {
    $WithinTimeWindow = $true
    Write-Log "Time check: PASS (Hour: $Hour)"
}
else {
    $WithinTimeWindow = $false
    Write-Log "Time check: FAIL (Hour: $Hour)"
}

if (-not $WithinTimeWindow) {
    Write-Log "DCU update skipped: outside maintenance window"
    Write-Log "===== Detection Script Complete ====="
    exit 0
}

# ------------------------------
# Step 2: Check device lock / sign-in state
# Logic:
# - LogonUI present = locked or sign-in screen
# - LogonUI absent = unlocked / active user session
# ------------------------------
try {
    $LogonUI = Get-Process -Name "LogonUI" -ErrorAction SilentlyContinue

    if ($LogonUI) {
        Write-Log "Session check: PASS (LogonUI detected, device is locked or at sign-in screen)"
        $UserActive = $false
    }
    else {
        Write-Log "Session check: FAIL (LogonUI not detected, active unlocked session assumed)"
        $UserActive = $true
    }
}
catch {
    Write-Log "Session check: ERROR detecting lock state, defaulting to active"
    $UserActive = $true
}

if ($UserActive) {
    Write-Log "DCU update skipped: device is actively in use"
    Write-Log "===== Detection Script Complete ====="
    exit 0
}

# ------------------------------
# Step 3: Check DCU CLI presence
# ------------------------------
$CandidatePaths = @(
    "C:\Program Files (x86)\Dell\CommandUpdate\dcu-cli.exe",
    "C:\Program Files\Dell\CommandUpdate\dcu-cli.exe"
)

$DcuCli = $CandidatePaths | Where-Object { Test-Path -Path $_ } | Select-Object -First 1

if (-not $DcuCli) {
    Write-Log "DCU CLI check: FAIL (dcu-cli.exe not found)"
    Write-Log "DCU update skipped: dcu-cli.exe not found"
    Write-Log "===== Detection Script Complete ====="
    exit 0
}

Write-Log "DCU CLI check: PASS ($DcuCli)"

# ------------------------------
# Step 4: Check remediation state for current maintenance window
# Detection reads state written by remediation
# Suppress remediation if a successful terminal outcome already exists
# ------------------------------
$WindowBucket = Get-MaintenanceWindowBucket
Write-Log "Current window bucket: $WindowBucket"

$ExistingState = Read-StateFile
$SuppressOutcomes = @(
    "NoUpdatesFound",
    "UpdatesApplied",
    "UpdatesAppliedRebootRequired",
    "PendingRebootScheduled"
)

if ($null -ne $ExistingState) {
    Write-Log "State file found"

    $StateWindowBucket = [string]$ExistingState.WindowBucket
    $StateOutcome = [string]$ExistingState.Outcome

    Write-Log "State file values: WindowBucket='$StateWindowBucket', Outcome='$StateOutcome'"

    if (
        $StateWindowBucket -eq $WindowBucket -and
        $SuppressOutcomes -contains $StateOutcome
    ) {
        Write-Log "State check: FAIL (remediation already completed for current maintenance window)"
        Write-Log "DCU update skipped: updates already processed during this maintenance window"
        Write-Log "===== Detection Script Complete ====="
        exit 0
    }
    else {
        Write-Log "State check: PASS (no completed remediation found for current maintenance window)"
    }
}
else {
    Write-Log "State check: PASS (no state file found)"
}

# ------------------------------
# Final decision
# All conditions satisfied
# ------------------------------
Write-Log "DCU update required: all conditions satisfied, remediation will run"
Write-Log "===== Detection Script Complete ====="
exit 1