<#  CPC Storage Proactive Remediation - REMEDIATION (SYSTEM context)
    ALWAYS RUN:
      - DISM component cleanup (NO /ResetBase)
      - Clear Windows Update cache
      - Clear Delivery Optimization cache
      - Temp cleanup (temp only)
      - Disable hibernation (remove hiberfil.sys)
      - OneDrive cleanup: dehydrate files not used in 30 days (online-only)
          -> Uses BOTH LastWriteTime AND LastAccessTime when Last Access updates are enabled
          -> If Last Access updates are disabled/unknown, dehydration is skipped (conservative to preserve frequently used files)
    CONDITIONAL:
      - If user NOT actively connected: Full Teams cache wipe
      - Restart device (only if no active session)

    Logging: configured log folder, daily + latest, 30-day retention
#>

$ProjectName = "CPC_Storage_ProactiveRemediation"
# Configurable log location. Change this to suit your environment.
$LogPath     = "C:\ProgramData\EndpointEngineering"
$LogRoot     = Join-Path $LogPath $ProjectName
$DateStamp   = (Get-Date).ToString("yyyy-MM-dd")
$DailyLog    = Join-Path $LogRoot "$ProjectName`_$DateStamp.log"
$LatestLog   = Join-Path $LogRoot "0_$ProjectName`_LATEST.log"

# Configurable registry location for the remediation marker.
$MarkerRoot  = "HKLM:\Software\EndpointEngineering\$ProjectName"
$MarkerName  = "LastRemediationUtc"

function Initialize-Log {
    if (!(Test-Path $LogRoot)) { New-Item -Path $LogRoot -ItemType Directory -Force | Out-Null }

    # Retention: delete logs older than 30 days
    Get-ChildItem -Path $LogRoot -File -ErrorAction SilentlyContinue |
        Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-30) } |
        ForEach-Object { Remove-Item $_.FullName -Force -ErrorAction SilentlyContinue }
}

function Write-Log([string]$Message) {
    $line = "[{0}] {1}" -f (Get-Date).ToString("yyyy-MM-dd HH:mm:ss"), $Message
    $line | Out-File -FilePath $DailyLog -Append -Encoding utf8
    $line | Out-File -FilePath $LatestLog -Force  -Encoding utf8
    Write-Output $line
}

function Ensure-Markers {
    if (!(Test-Path $MarkerRoot)) { New-Item -Path $MarkerRoot -Force | Out-Null }
    if (!(Get-ItemProperty -Path $MarkerRoot -Name $MarkerName -ErrorAction SilentlyContinue)) {
        New-ItemProperty -Path $MarkerRoot -Name $MarkerName -Value "" -PropertyType String -Force | Out-Null
    }
}

function Get-DiskUsedPercent {
    $c = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'"
    return [math]::Round(((($c.Size - $c.FreeSpace) / $c.Size) * 100), 2)
}

function Test-ActiveUserSession {
    # Returns $true if any session is "Active" in quser output.
    # If uncertain, return $true (safe default) to avoid disruptive actions.
    try {
        $out = (quser 2>$null)
        if (!$out) { return $false }
        foreach ($line in $out) {
            if ($line -match " Active ") { return $true }
        }
        return $false
    }
    catch { return $true }
}

function Remove-ContentsSafe([string]$Path) {
    if (Test-Path $Path) {
        Remove-Item -Path (Join-Path $Path "*") -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Stop-ServiceSafe([string]$Name) { Stop-Service -Name $Name -Force -ErrorAction SilentlyContinue }
function Start-ServiceSafe([string]$Name) { Start-Service -Name $Name -ErrorAction SilentlyContinue }

function Get-NtfsLastAccessMode {
    # Returns integer 0/1/2/3 if parsed, else $null
    # 0 = User Managed, Enabled
    # 1 = User Managed, Disabled
    # 2 = System Managed, Enabled (default)
    # 3 = System Managed, Disabled
    try {
        $raw = (fsutil behavior query disablelastaccess 2>&1 | Out-String)
        Write-Log "fsutil behavior query disablelastaccess output: $($raw -replace '\s+',' ')"  # compact
        if ($raw -match "=\s*(\d+)") { return [int]$Matches[1] }
        if ($raw -match ":\s*(\d+)") { return [int]$Matches[1] }
        return $null
    }
    catch {
        Write-Log "WARN: Failed to query disablelastaccess via fsutil: $($_.Exception.Message)"
        return $null
    }
}

Initialize-Log
Ensure-Markers

Write-Log "=== REMEDIATION START ==="
$usedBefore = Get-DiskUsedPercent
Write-Log "Disk usage BEFORE: $usedBefore%"

$activeSession = Test-ActiveUserSession
Write-Log "Active user session detected: $activeSession"

# ALWAYS: Disable hibernation (removes hiberfil.sys)
try {
    Write-Log "Disabling hibernation: powercfg.exe /hibernate off"
    Start-Process -FilePath "powercfg.exe" -ArgumentList "/hibernate off" -Wait -NoNewWindow
}
catch { Write-Log "WARN: Failed to disable hibernation: $($_.Exception.Message)" }

# ALWAYS: DISM component cleanup (NO /ResetBase)
try {
    Write-Log "Running DISM: /Online /Cleanup-Image /StartComponentCleanup"
    Start-Process -FilePath "dism.exe" -ArgumentList "/Online /Cleanup-Image /StartComponentCleanup" -Wait -NoNewWindow
}
catch { Write-Log "WARN: DISM cleanup failed: $($_.Exception.Message)" }

# ALWAYS: Clear Windows Update cache
try {
    Write-Log "Clearing Windows Update cache: stopping wuauserv/bits"
    Stop-ServiceSafe "wuauserv"
    Stop-ServiceSafe "bits"

    $wuPath = "C:\Windows\SoftwareDistribution\Download"
    Write-Log "Deleting: $wuPath\*"
    Remove-ContentsSafe $wuPath

    Write-Log "Starting wuauserv/bits"
    Start-ServiceSafe "wuauserv"
    Start-ServiceSafe "bits"
}
catch {
    Write-Log "WARN: Windows Update cache cleanup failed: $($_.Exception.Message)"
    Start-ServiceSafe "wuauserv"
    Start-ServiceSafe "bits"
}

# ALWAYS: Clear Delivery Optimization cache
try {
    $doPath = "C:\Windows\SoftwareDistribution\DeliveryOptimization"
    Write-Log "Deleting: $doPath\*"
    Remove-ContentsSafe $doPath
}
catch { Write-Log "WARN: Delivery Optimization cleanup failed: $($_.Exception.Message)" }

# ALWAYS: Temp cleanup (temp only; no Downloads; no browser cache)
try {
    Write-Log "Temp cleanup: C:\Windows\Temp"
    Remove-ContentsSafe "C:\Windows\Temp"

    if ($env:TEMP) {
        Write-Log "Temp cleanup: SYSTEM TEMP=$($env:TEMP)"
        Remove-ContentsSafe $env:TEMP
    }

    Write-Log "Temp cleanup: Per-user AppData\Local\Temp"
    Get-ChildItem "C:\Users" -Directory -ErrorAction SilentlyContinue | ForEach-Object {
        if ($_.Name -in @("Default","Public","All Users")) { return }
        $tempPath = Join-Path $_.FullName "AppData\Local\Temp"
        Write-Log "Deleting: $tempPath\*"
        Remove-ContentsSafe $tempPath
    }
}
catch { Write-Log "WARN: Temp cleanup failed: $($_.Exception.Message)" }

# ALWAYS: OneDrive cleanup - dehydrate files "not used" in 30 days (online-only)
# Interpretation for "not used": not modified AND not accessed in last 30 days, WHEN NTFS access timestamps are enabled.
try {
    $days = 30
    $cutoff = (Get-Date).AddDays(-$days)

    Write-Log "OneDrive dehydration cutoff: $($cutoff.ToString('yyyy-MM-dd'))"
    $mode = Get-NtfsLastAccessMode

    $lastAccessEnabled = $false
    if ($mode -in @(0,2)) { $lastAccessEnabled = $true }
    if ($mode -in @(1,3)) { $lastAccessEnabled = $false }

    Write-Log "NTFS LastAccess update mode parsed: $mode ; LastAccessEnabled=$lastAccessEnabled"

    if (-not $lastAccessEnabled) {
        Write-Log "Skipping OneDrive dehydration: LastAccessTime updates appear disabled/unknown (conservative to preserve frequently used read-only files)."
    }
    else {
        Write-Log "Proceeding with OneDrive dehydration using BOTH LastWriteTime AND LastAccessTime (< cutoff)."

        Get-ChildItem "C:\Users" -Directory -ErrorAction SilentlyContinue | ForEach-Object {
            if ($_.Name -in @("Default","Public","All Users")) { return }

            # Detect OneDrive roots (OneDrive, OneDrive - Org, etc.)
            $roots = Get-ChildItem -Path $_.FullName -Directory -ErrorAction SilentlyContinue |
                     Where-Object { $_.Name -like "OneDrive*" } |
                     Select-Object -ExpandProperty FullName -Unique

            foreach ($root in $roots) {
                if (!(Test-Path $root)) { continue }
                Write-Log "Scanning OneDrive root: $root"

                $targets = Get-ChildItem -Path $root -Recurse -File -ErrorAction SilentlyContinue |
                           Where-Object {
                               ($_.LastWriteTime  -lt $cutoff) -and
                               ($_.LastAccessTime -lt $cutoff)
                           }

                $count = ($targets | Measure-Object).Count
                Write-Log "Eligible files for dehydration: $count"

                foreach ($t in $targets) {
                    Write-Log "Dehydrating (online-only): $($t.FullName)"
                    Start-Process -FilePath "attrib.exe" -ArgumentList "+U -P `"$($t.FullName)`"" -Wait -NoNewWindow
                }
            }
        }
    }
}
catch { Write-Log "WARN: OneDrive dehydration step failed: $($_.Exception.Message)" }

# CONDITIONAL: If user NOT actively connected -> Full Teams cache wipe
if (-not $activeSession) {
    try {
        Write-Log "No active session: performing full Teams cache wipe for all user profiles"

        Get-ChildItem "C:\Users" -Directory -ErrorAction SilentlyContinue | ForEach-Object {
            if ($_.Name -in @("Default","Public","All Users")) { return }

            # Classic Teams
            $teamsRoam  = Join-Path $_.FullName "AppData\Roaming\Microsoft\Teams"
            $teamsLocal = Join-Path $_.FullName "AppData\Local\Microsoft\Teams"

            Write-Log "Deleting: $teamsRoam\*"
            Remove-ContentsSafe $teamsRoam

            Write-Log "Deleting: $teamsLocal\*"
            Remove-ContentsSafe $teamsLocal

            # New Teams (best-effort common cache locations)
            $newTeamsPkg = Join-Path $_.FullName "AppData\Local\Packages\MSTeams_8wekyb3d8bbwe"
            if (Test-Path $newTeamsPkg) {
                $newTeamsCache1 = Join-Path $newTeamsPkg "LocalCache"
                $newTeamsCache2 = Join-Path $newTeamsPkg "TempState"
                $newTeamsCache3 = Join-Path $newTeamsPkg "LocalState"

                Write-Log "Deleting: $newTeamsCache1\*"
                Remove-ContentsSafe $newTeamsCache1

                Write-Log "Deleting: $newTeamsCache2\*"
                Remove-ContentsSafe $newTeamsCache2

                Write-Log "Deleting: $newTeamsCache3\*"
                Remove-ContentsSafe $newTeamsCache3
            }
        }
    }
    catch { Write-Log "WARN: Teams cache wipe failed: $($_.Exception.Message)" }
}
else {
    Write-Log "Active session present: skipping Teams cache wipe"
}

# Marker
try {
    $nowUtc = (Get-Date).ToUniversalTime().ToString("o")
    Set-ItemProperty -Path $MarkerRoot -Name $MarkerName -Value $nowUtc -Force
    Write-Log "Marker set: $MarkerName=$nowUtc"
}
catch { Write-Log "WARN: Failed to set registry marker: $($_.Exception.Message)" }

$usedAfter = Get-DiskUsedPercent
Write-Log "Disk usage AFTER: $usedAfter%"

# CONDITIONAL: Restart only if no active session
if (-not $activeSession) {
    try {
        Write-Log "Restarting device in 60 seconds (no active session detected)"
        Start-Process -FilePath "shutdown.exe" -ArgumentList "/r /t 60 /c `"CPC storage remediation completed`"" -NoNewWindow
    }
    catch { Write-Log "WARN: Failed to initiate restart: $($_.Exception.Message)" }
}
else {
    Write-Log "Active session present: skipping restart"
}

Write-Log "=== REMEDIATION END ==="
exit 0