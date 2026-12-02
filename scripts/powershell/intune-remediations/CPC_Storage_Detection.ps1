<#  CPC Storage Proactive Remediation - DETECTION
    Detect: C: UsedPercent > 85 => exit 1 (NON-COMPLIANT)
    Exit 0 => COMPLIANT
    No system-state changes. Logging to the configured log folder.
#>

$ProjectName = "CPC_Storage_ProactiveRemediation"
# Configurable log location. Change this to suit your environment.
$LogPath     = "C:\ProgramData\EndpointEngineering"
$LogRoot     = Join-Path $LogPath $ProjectName
$DateStamp   = (Get-Date).ToString("yyyy-MM-dd")
$DailyLog    = Join-Path $LogRoot "$ProjectName`_$DateStamp.log"
$LatestLog   = Join-Path $LogRoot "0_$ProjectName`_LATEST.log"

function Initialize-Log {
    if (!(Test-Path $LogRoot)) { New-Item -Path $LogRoot -ItemType Directory -Force | Out-Null }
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

Initialize-Log
Write-Log "=== DETECTION START ==="

try {
    $thresholdPercent = 85

    $c = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'"
    $usedPercent = [math]::Round((($c.Size - $c.FreeSpace) / $c.Size) * 100, 2)

    Write-Log "C: UsedPercent=$usedPercent Threshold=$thresholdPercent"

    if ($usedPercent -gt $thresholdPercent) {
        Write-Log "NON-COMPLIANT: Usage exceeds threshold. (exit 1)"
        Write-Log "=== DETECTION END ==="
        exit 1
    }

    Write-Log "COMPLIANT: Usage within threshold. (exit 0)"
    Write-Log "=== DETECTION END ==="
    exit 0
}
catch {
    Write-Log "ERROR: Detection failure: $($_.Exception.Message) -> Treating as NON-COMPLIANT (exit 1)"
    Write-Log "=== DETECTION END ==="
    exit 1
}