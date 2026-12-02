<#
.SYNOPSIS
    Safe bulk-add of Entra ID devices to a group from a TXT (or CSV) list.

.DESCRIPTION
    Safety-first workflow:
      1) DryRun by default: resolves what WOULD be added
      2) Shows stats: Ready / Omitted (NotFound / Ambiguous)
      3) Writes an omitted output file: <InputFileName>_Omitted.txt
      4) Prompts to proceed
      5) If approved, adds ONLY the "Ready" devices to the group

    Matching rules (important):
      - EXACT match only (case-insensitive) against displayName
      - 0 matches => Omitted (NotFound)
      - >1 matches => Omitted (Ambiguous)
      - 1 match => Ready

.PREREQ
    Install-Module Microsoft.Graph -Scope CurrentUser

AUTH
    Connect-MgGraph -Scopes "Group.ReadWrite.All","Device.Read.All"
    Optional device code flow if interactive auth is problematic. [2](https://digitalgeekery.com/bulk-add-windows-autopilot-devices-to-entra-id-groups-using-only-serial-numbers/)

INPUT
    TXT (preferred): one device name per line
    CSV (optional): header DeviceName

#>

# Set the target Entra ID group before running this script.
param([string]$GroupId = "YOUR-GROUP-ID-HERE")

# ==============================
# CONFIGURATION
# ==============================

# (Target group ID is set via the param block at the top of this script.)

# DryRun is DEFAULT. Set $Commit = $true only when you're ready to add.
$Commit = $false

# If interactive auth in elevated PowerShell is problematic, set $UseDeviceCodeAuth = $true. [2](https://digitalgeekery.com/bulk-add-windows-autopilot-devices-to-entra-id-groups-using-only-serial-numbers/)
$UseDeviceCodeAuth = $false

# Default folder for file picker
$DefaultFolder = "C:\Temp"

# ==============================
# FILE PICKER
# ==============================

Add-Type -AssemblyName System.Windows.Forms  # OpenFileDialog lives here [3](https://www.reddit.com/r/PowerShell/comments/ke9ue0/adding_devices_to_add_group_using_azure_ad/)[4](https://learn.microsoft.com/en-us/powershell/module/microsoft.graph.groups/new-mggroupmemberbyref?view=graph-powershell-1.0)
[System.Windows.Forms.Application]::EnableVisualStyles()

$FileBrowser = New-Object System.Windows.Forms.OpenFileDialog -Property @{
    InitialDirectory = $DefaultFolder
    Filter           = "Text files (*.txt)|*.txt|CSV files (*.csv)|*.csv|All files (*.*)|*.*"
    Title            = "Select device list (TXT preferred)"
    Multiselect      = $false
}

$null = $FileBrowser.ShowDialog((New-Object System.Windows.Forms.Form -Property @{ TopMost = $true }))
$DeviceListPath = $FileBrowser.FileName

if (-not $DeviceListPath) {
    Write-Host "No file selected. Exiting." -ForegroundColor Yellow
    return
}

Write-Host "Selected file: $DeviceListPath" -ForegroundColor Cyan

# Build output file paths
$baseName = [System.IO.Path]::GetFileNameWithoutExtension($DeviceListPath)
$dirName  = [System.IO.Path]::GetDirectoryName($DeviceListPath)
$omittedPath = Join-Path $dirName "${baseName}_Omitted.txt"
$readyPath   = Join-Path $dirName "${baseName}_Ready.txt"

# ==============================
# AUTHENTICATE TO GRAPH
# ==============================

$Scopes = @("Group.ReadWrite.All","Device.Read.All")

if ($UseDeviceCodeAuth) {
    Connect-MgGraph -Scopes $Scopes -UseDeviceAuthentication | Out-Null  # device code supported [2](https://digitalgeekery.com/bulk-add-windows-autopilot-devices-to-entra-id-groups-using-only-serial-numbers/)
} else {
    Connect-MgGraph -Scopes $Scopes | Out-Null
}

# ==============================
# READ INPUT (TXT default, CSV optional)
# ==============================

$ext = [System.IO.Path]::GetExtension($DeviceListPath).ToLowerInvariant()

if ($ext -eq ".csv") {
    $InputNames = (Import-Csv $DeviceListPath).DeviceName | ForEach-Object { $_.Trim() } | Where-Object { $_ }
} else {
    $InputNames = Get-Content $DeviceListPath | ForEach-Object { $_.Trim() } | Where-Object { $_ }
}

if (-not $InputNames -or $InputNames.Count -eq 0) {
    Write-Host "No device names found in file. Exiting." -ForegroundColor Yellow
    return
}

# De-dupe input (case-insensitive) to avoid repeats
$InputNames = $InputNames | Sort-Object -Unique

# ==============================
# RESOLVE DEVICES (DRYRUN PHASE)
# ==============================

$Ready = New-Object System.Collections.Generic.List[object]
$Omitted = New-Object System.Collections.Generic.List[string]

foreach ($name in $InputNames) {

    Write-Host "Processing device: $name" -ForegroundColor Cyan

    # STRICT matching: exact displayName eq '<name>' only
    # Escape single quotes for OData
    $safeName = $name.Replace("'", "''")

    $matches = Get-MgDevice -Filter "displayName eq '$safeName'"

    if (-not $matches) {
        Write-Host "  ❌ Not found (exact match) in Entra ID: $name" -ForegroundColor Yellow
        $Omitted.Add("$name`tNOT_FOUND")
        continue
    }

    if (@($matches).Count -gt 1) {
        Write-Host "  ⚠️ Ambiguous: multiple exact matches for: $name" -ForegroundColor Yellow
        foreach ($m in @($matches)) {
            Write-Host "     - $($m.DisplayName) ($($m.Id))" -ForegroundColor DarkYellow
        }
        $Omitted.Add("$name`tAMBIGUOUS_EXACT_MATCHES=$(@($matches).Count)")
        continue
    }

    $device = @($matches)[0]
    Write-Host "  🔎 DryRun: would add $($device.DisplayName) ($($device.Id))" -ForegroundColor DarkGray

    $Ready.Add([pscustomobject]@{
        InputName   = $name
        DisplayName = $device.DisplayName
        DeviceId    = $device.Id
        OdataId     = "https://graph.microsoft.com/v1.0/directoryObjects/$($device.Id)"
    })
}

# ==============================
# STATS + OUTPUT FILES
# ==============================

$total = $InputNames.Count
$readyCount = $Ready.Count
$omittedCount = $Omitted.Count

Write-Host ""
Write-Host "======== Review Summary ========" -ForegroundColor White
Write-Host "Total input devices:  $total" -ForegroundColor White
Write-Host "Ready to add:         $readyCount" -ForegroundColor Green
Write-Host "Omitted:              $omittedCount" -ForegroundColor Yellow
Write-Host "DryRun mode:          $(-not $Commit)" -ForegroundColor DarkGray
Write-Host "================================" -ForegroundColor White
Write-Host ""

# Write omitted list (always)
$Omitted | Set-Content -Path $omittedPath -Encoding UTF8
Write-Host "Omitted list written to: $omittedPath" -ForegroundColor Yellow

# Write ready list (helpful for review)
$Ready | ForEach-Object { "$($_.DisplayName)`t$($_.DeviceId)" } | Set-Content -Path $readyPath -Encoding UTF8
Write-Host "Ready list written to:   $readyPath" -ForegroundColor Green

# ==============================
# PROMPT TO COMMIT
# ==============================

if (-not $Commit) {
    $answer = Read-Host "Proceed to ADD the 'Ready' devices to the group? (Y/N)"

    if ($answer -notin @("Y","y","YES","yes")) {
        Write-Host "No changes made (DryRun complete)." -ForegroundColor Cyan
        return
    }
}

# ==============================
# COMMIT PHASE (ADD MEMBERS)
# ==============================

Write-Host ""
Write-Host "Adding $readyCount devices to group $GroupId ..." -ForegroundColor Cyan

$added = 0
$failed = 0

foreach ($r in $Ready) {
    try {
        # Adds a member to a group via reference. [1](https://teams.microsoft.com/l/message/19:meeting_ZGM4MjU4ZWMtMDJmZS00ODMyLTllMTctOGI4NDUwMjQzNzBm@thread.v2/1715344500805?context=%7B%22contextType%22:%22chat%22%7D)
        New-MgGroupMemberByRef -GroupId $GroupId -OdataId $r.OdataId
        Write-Host "  ✅ Added: $($r.DisplayName)" -ForegroundColor Green
        $added++
    }
    catch {
        Write-Host "  ❌ Failed: $($r.DisplayName) — $($_.Exception.Message)" -ForegroundColor Red
        $failed++
    }
}

Write-Host ""
Write-Host "======== Commit Summary ========" -ForegroundColor White
Write-Host "Added:   $added" -ForegroundColor Green
Write-Host "Failed:  $failed" -ForegroundColor Red
Write-Host "Omitted: $omittedCount (see omitted file)" -ForegroundColor Yellow
Write-Host "================================" -ForegroundColor White