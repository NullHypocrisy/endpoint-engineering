# DCU Detection Script for Intune Proactive Remediation
# Run as Admin

$DCUExe       = "C:\Program Files\Dell\CommandUpdate\dcu-cli.exe"
# Working folder for DCU reports and output. Change this to suit your environment.
$DcuWorkingPath = "C:\ProgramData\EndpointEngineering\DCU"
$ReportFile   = Join-Path $DcuWorkingPath "DCUApplicableUpdates.xml"
$OutputFile   = Join-Path $DcuWorkingPath "dcu_output.txt"
$UpdateCategories = "bios,firmware,driver"
$SkipReasonFile = Join-Path $DcuWorkingPath "DCU_skip_reason.txt"

# Ensure directories exist
if (-not (Test-Path $DcuWorkingPath)) { New-Item -ItemType Directory -Force -Path $DcuWorkingPath | Out-Null }

# Clean up previous files
if (Test-Path $ReportFile) { Remove-Item $ReportFile -Force }
if (Test-Path $OutputFile) { Remove-Item $OutputFile -Force }

# Run DCU scan and capture output
$Arguments = "/scan -updateType=$UpdateCategories -report=`"$DcuWorkingPath`""
Start-Process -FilePath $DCUExe -ArgumentList $Arguments -NoNewWindow -RedirectStandardOutput $OutputFile -Wait

# Wait a bit to ensure XML is written
Start-Sleep -Seconds 30

# Capture number of updates from DCU output
$NumUpdates = 0
if (Test-Path $OutputFile) {
    $OutputLines = Get-Content $OutputFile
    $NumLine = $OutputLines | Where-Object { $_ -match "Number of applicable updates" } | Select-Object -Last 1
    if ($NumLine -match 'Number of applicable updates.*:\s*(\d+)') {
        $NumUpdates = [int]$Matches[1]
    }
}

# Determine output and exit code
if ($NumUpdates -gt 0) {
    # Load update names from XML if available
    $UpdateNames = ""
    if (Test-Path $ReportFile) {
        try {
            [xml]$ReportXML = Get-Content $ReportFile -ErrorAction Stop
            if ($ReportXML.updates.update) {
                $UpdateNames = ($ReportXML.updates.update.name -join ", ")
            }
        } catch { $UpdateNames = "" }
    }

    # Check for skip reason from previous remediation
    if (Test-Path $SkipReasonFile) {
        $Reason = Get-Content $SkipReasonFile -ErrorAction SilentlyContinue
        Remove-Item $SkipReasonFile -Force -ErrorAction SilentlyContinue
        Write-Output "Updates detected ($NumUpdates): $UpdateNames. Previous remediation skipped due to: $Reason"
    } else {
        Write-Output "Updates detected ($NumUpdates): $UpdateNames"
    }

    exit 1  # Non-compliant
} else {
    Write-Output "No updates available."
    exit 0  # Compliant
}
